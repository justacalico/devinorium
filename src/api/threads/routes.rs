//! Thread CRUD and message listing routes.

use std::path::PathBuf;

use axum::extract::{Path, Query, State};
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::Json;
use serde::Deserialize;
use uuid::Uuid;

use crate::api::map_err_internal;
use crate::api::pagination::Pagination;
use crate::auth::session::CurrentUser;
use crate::db::{NewThread, ThreadSettingsUpdate};
use crate::AppState;

use super::persistence::active_run_plan;
use super::worktree::{cleanup_thread_worktree, env_mode_for_project};
use super::{
    CreateThread, GetThread, ListMessages, MessageOut, PinThread, ThreadOut, UpdateThread,
};
use crate::db::messages::TURN_LIMIT_DEFAULT;

pub(super) async fn list(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Query(pagination): Query<Pagination>,
) -> Response {
    let (limit, offset) = pagination.bounds();
    match state.db.list_threads(user.id, limit, offset).await {
        Ok(rows) => {
            let ids = rows
                .iter()
                .map(|thread| thread.id.clone())
                .collect::<Vec<_>>();
            let tasks = match state
                .db
                .orchestration_tasks_for_threads(user.id, &ids)
                .await
            {
                Ok(tasks) => tasks,
                Err(e) => return map_err_internal(e).into_response(),
            };
            let out = rows
                .into_iter()
                .map(|row| {
                    let mut thread = ThreadOut::from(row);
                    if let Some(task) = tasks.get(&thread.id) {
                        thread.orchestration = Some(crate::api::threads::ThreadOrchestrationOut {
                            parent_thread_id: task.parent_thread_id.clone(),
                            relationship_type: task.relationship_type.clone(),
                            status: task.status.clone(),
                            result_delivery_state: task.result_delivery_state.clone(),
                        });
                    }
                    thread
                })
                .collect::<Vec<_>>();
            Json(out).into_response()
        }
        Err(e) => map_err_internal(e).into_response(),
    }
}

pub(super) async fn create(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Json(req): Json<CreateThread>,
) -> Response {
    match create_thread_for_user(&state, &user, req).await {
        Ok(thread) => (StatusCode::CREATED, Json(ThreadOut::from(thread))).into_response(),
        Err(resp) => *resp,
    }
}

async fn validate_thread_machine(
    state: &AppState,
    user: &crate::db::UserRow,
    selection: &str,
) -> Result<String, Box<Response>> {
    let selection = selection.trim();
    if !crate::thread_machines::valid_thread_node_selection(selection) {
        return Err(Box::new(
            (
                StatusCode::BAD_REQUEST,
                Json(crate::api::ApiError::new("invalid machine")),
            )
                .into_response(),
        ));
    }
    if selection != crate::thread_machines::THREAD_NODE_LOCAL {
        if !user.is_owner {
            return Err(Box::new(
                (
                    StatusCode::FORBIDDEN,
                    Json(crate::api::ApiError::new("paired machines are owner-only")),
                )
                    .into_response(),
            ));
        }
        match state.db.get_federation_node(selection).await {
            Ok(Some(_)) => {}
            Ok(None) => {
                return Err(Box::new(
                    (
                        StatusCode::BAD_REQUEST,
                        Json(crate::api::ApiError::new("unknown machine")),
                    )
                        .into_response(),
                ));
            }
            Err(e) => return Err(Box::new(map_err_internal(e).into_response())),
        }
    }
    Ok(selection.to_string())
}

#[derive(Debug, Clone)]
pub(crate) struct ThreadDefaults {
    pub provider_id: String,
    pub model: String,
}

pub(crate) async fn create_thread_for_user(
    state: &AppState,
    user: &crate::db::UserRow,
    req: CreateThread,
) -> Result<crate::db::ThreadRow, Box<Response>> {
    let defaults = ThreadDefaults {
        provider_id: user.provider_id.clone(),
        model: state.config.default_model.clone(),
    };
    create_thread_for_user_with_id(state, user, req, None, &defaults).await
}

pub(crate) async fn create_thread_for_user_with_id(
    state: &AppState,
    user: &crate::db::UserRow,
    req: CreateThread,
    thread_id: Option<String>,
    defaults: &ThreadDefaults,
) -> Result<crate::db::ThreadRow, Box<Response>> {
    let project = match state.db.get_project(req.project_id, user.id).await {
        Ok(Some(p)) => p,
        _ => {
            return Err(Box::new(
                (
                    StatusCode::BAD_REQUEST,
                    Json(crate::api::ApiError::new("invalid project_id")),
                )
                    .into_response(),
            ));
        }
    };

    // Remove empty threads for this user+project before creating a new one,
    // cleaning up any managed worktrees they still reference.
    if let Ok(empties) = state.db.delete_empty_threads(user.id, req.project_id).await {
        for thread in &empties {
            cleanup_thread_worktree(state, thread, None, None).await;
        }
    }

    // Validate group ownership if provided.
    if let Some(gid) = req.thread_group_id {
        match state.db.get_thread_group(gid, user.id).await {
            Ok(Some(_)) => {}
            _ => {
                return Err(Box::new(
                    (
                        StatusCode::BAD_REQUEST,
                        Json(crate::api::ApiError::new("invalid thread_group_id")),
                    )
                        .into_response(),
                ));
            }
        }
    }
    // The thread's provider falls back to the caller-supplied default.
    let provider_id = req
        .provider
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(defaults.provider_id.as_str());
    match crate::providers::instances::enabled_instance_exists(&state.db, provider_id).await {
        Ok(true) => {}
        Ok(false) => {
            return Err(Box::new(
                (
                    StatusCode::BAD_REQUEST,
                    Json(crate::api::ApiError::new(
                        "unknown or disabled provider instance",
                    )),
                )
                    .into_response(),
            ))
        }
        Err(e) => return Err(Box::new(crate::api::map_err_internal(e).into_response())),
    }
    let provider_id = provider_id.to_string();

    let permission_mode = req.permission_mode.unwrap_or_else(|| "normal".into());
    if !is_valid_permission_mode(&permission_mode) {
        return Err(Box::new(
            (
                StatusCode::BAD_REQUEST,
                Json(crate::api::ApiError::new("invalid permission_mode")),
            )
                .into_response(),
        ));
    }
    // Models are provider-specific, so a fallback only applies to its own provider.
    let model = req
        .model
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(String::from)
        .unwrap_or_else(|| {
            if provider_id == defaults.provider_id {
                defaults.model.clone()
            } else if provider_id == user.provider_id {
                state.config.default_model.clone()
            } else {
                String::new()
            }
        });
    if model.len() > 100 {
        return Err(Box::new(
            (
                StatusCode::BAD_REQUEST,
                Json(crate::api::ApiError::new("model must be 1-100 chars")),
            )
                .into_response(),
        ));
    }
    let reasoning_effort = req
        .reasoning_effort
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or("")
        .to_string();
    let node_id = match req
        .node_id
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        Some(selection) => Some(validate_thread_machine(state, user, selection).await?),
        None => None,
    };
    let env_mode = env_mode_for_project(state, &project).await;
    let node_incus = if user.isolated_workspaces_enabled {
        crate::api::isolated::execution_has_incus(
            state,
            project.node_id.as_deref(),
            node_id.as_deref(),
        )
        .await
    } else {
        false
    };
    let isolation = match crate::isolated_workspace::resolve_create_isolation(
        user.isolated_workspaces_enabled,
        &user.default_thread_isolation,
        req.isolation.as_deref(),
        node_incus,
    ) {
        Ok(isolation) => isolation,
        Err(message) => {
            return Err(Box::new(
                (
                    StatusCode::BAD_REQUEST,
                    Json(crate::api::ApiError::new(message)),
                )
                    .into_response(),
            ));
        }
    };
    let title = req.title.unwrap_or_else(|| "New thread".into());
    let title_user_set = title != "New thread";
    let new = NewThread {
        id: thread_id.unwrap_or_else(|| Uuid::new_v4().to_string()),
        user_id: user.id,
        project_id: req.project_id,
        thread_group_id: req.thread_group_id,
        title,
        title_user_set,
        provider_id,
        model,
        permission_mode,
        reasoning_effort,
        permissions: req.permissions,
        branch: req.branch,
        worktree_path: req.worktree_path,
        env_mode,
        linked_mr: None,
        node_id,
    };
    let thread = state
        .db
        .create_thread(new)
        .await
        .map_err(|e| Box::new(map_err_internal(e).into_response()))?;
    if isolation == crate::isolated_workspace::ISOLATED {
        state
            .db
            .set_thread_isolation(&thread.id, user.id, isolation)
            .await
            .map_err(|e| Box::new(map_err_internal(e).into_response()))?;
        let thread = state
            .db
            .get_thread(&thread.id, user.id)
            .await
            .map_err(|e| Box::new(map_err_internal(e).into_response()))?
            .unwrap_or(thread);
        if let Some(path) = thread.worktree_path.clone() {
            crate::isolated_workspace::register_isolated_cwd(std::path::Path::new(&path));
        }
        return Ok(thread);
    }
    Ok(thread)
}

pub(super) async fn get_one(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
    Query(query): Query<GetThread>,
) -> Response {
    // Fetching the detail means the user is looking at the thread, so the
    // seen watermark moves first: the response already reports read, and
    // output landing between the mark and the read still counts as unread.
    let _ = state.db.mark_thread_viewed(&id, user.id).await;
    match state.db.get_thread(&id, user.id).await {
        Ok(Some(t)) => {
            let total = state.db.count_messages(&id).await.unwrap_or(0);
            let mut messages = Vec::new();
            let mut page_meta = None;
            if query.include_messages.as_deref().is_some_and(truthy) {
                if query.turn_limit.is_some() || query.before_cursor.is_some() {
                    let turn_limit = query.turn_limit.unwrap_or(TURN_LIMIT_DEFAULT).clamp(1, 200);
                    let before_cursor = query
                        .before_cursor
                        .as_deref()
                        .and_then(crate::db::messages::TurnCursor::decode);
                    match state
                        .db
                        .list_messages_turn_windowed(&id, before_cursor, turn_limit)
                        .await
                    {
                        Ok((rows, _total, before_cursor, has_more)) => {
                            let raw_count = rows.len();
                            messages = rows.into_iter().map(MessageOut::from).collect::<Vec<_>>();
                            page_meta = Some((before_cursor, has_more, turn_limit, raw_count));
                        }
                        Err(e) => return map_err_internal(e).into_response(),
                    }
                } else {
                    let limit = query.limit.unwrap_or(50).clamp(1, 200);
                    match state
                        .db
                        .list_messages_paginated(&id, None, None, limit)
                        .await
                    {
                        Ok(rows) => {
                            messages = rows.into_iter().map(MessageOut::from).collect::<Vec<_>>();
                        }
                        Err(e) => return map_err_internal(e).into_response(),
                    }
                }
            }
            let db_plan = match state.db.get_latest_plan(&id).await {
                Ok(Some(row)) => row.to_plan().ok(),
                _ => None,
            };
            let (has_active_run, active_plan) = active_run_plan(&state.thread_runner, &id).await;
            let plan = if has_active_run { active_plan } else { db_plan };
            let mut thread_out = ThreadOut::from(t);
            if let Ok(Some(task)) = state
                .db
                .orchestration_task_for_thread(&thread_out.id, user.id)
                .await
            {
                thread_out.orchestration = Some(crate::api::threads::ThreadOrchestrationOut {
                    parent_thread_id: task.parent_thread_id,
                    relationship_type: task.relationship_type,
                    status: task.status,
                    result_delivery_state: task.result_delivery_state,
                });
            }
            let mut body = serde_json::json!({
                "thread": thread_out,
                "total_messages": total,
                "messages": messages,
                "plan": plan,
            });
            if let Some((before_cursor, has_more, turn_limit, raw_count)) = page_meta {
                let before_cursor = before_cursor.map(|c| c.encode());
                body["before_cursor"] = before_cursor.into();
                body["has_more"] = has_more.into();
                body["turn_limit"] = turn_limit.into();
                body["raw_count"] = raw_count.into();
            }
            Json(body).into_response()
        }
        Ok(None) => (
            StatusCode::NOT_FOUND,
            Json(crate::api::ApiError::new("not found")),
        )
            .into_response(),
        Err(e) => map_err_internal(e).into_response(),
    }
}

/// Resolve and validate a linked merge request URL against a thread's project
/// remote. Returns the JSON string to store, `None` to clear, or an HTTP
/// response if the URL is invalid or does not match the remote.
async fn resolve_linked_mr(
    state: &AppState,
    thread: &crate::db::ThreadRow,
    url: &str,
    user_id: i64,
) -> Result<Option<String>, Box<Response>> {
    let url = url.trim();
    if url.is_empty() {
        return Ok(None);
    }

    let linked = match crate::git::parse_gitlab_merge_request_url(url)
        .or_else(|| crate::git::parse_github_pull_request_url(url))
    {
        Some(l) => l,
        None => {
            return Err(Box::new(
                (
                    StatusCode::BAD_REQUEST,
                    Json(crate::api::ApiError::new("not a valid merge request URL")),
                )
                    .into_response(),
            ));
        }
    };

    let project_id = match thread.project_id {
        Some(pid) => pid,
        None => {
            return Err(Box::new(
                (
                    StatusCode::BAD_REQUEST,
                    Json(crate::api::ApiError::new("thread has no project")),
                )
                    .into_response(),
            ));
        }
    };

    let project = match state.db.get_project(project_id, user_id).await {
        Ok(Some(p)) => p,
        _ => {
            return Err(Box::new(
                (
                    StatusCode::NOT_FOUND,
                    Json(crate::api::ApiError::new("project not found")),
                )
                    .into_response(),
            ));
        }
    };

    let git = match crate::node_client::git_backend_for_project(state, &project).await {
        Ok(g) => g,
        Err(e) => {
            tracing::warn!(error = %e, "failed to resolve git backend for mr link");
            return Err(Box::new(
                (
                    StatusCode::BAD_GATEWAY,
                    Json(crate::api::ApiError::new("node unreachable")),
                )
                    .into_response(),
            ));
        }
    };
    let remote_url = match git.remote_url(PathBuf::from(&project.path).as_path()).await {
        Ok(u) => u,
        Err(crate::git::GitError::NotEnabled) => {
            return Err(Box::new(
                (
                    StatusCode::BAD_REQUEST,
                    Json(crate::api::ApiError::new(
                        "git support is not enabled on this backend",
                    )),
                )
                    .into_response(),
            ));
        }
        Err(crate::git::GitError::NotRepo) => {
            return Err(Box::new(
                (
                    StatusCode::BAD_REQUEST,
                    Json(crate::api::ApiError::new("project is not a git repository")),
                )
                    .into_response(),
            ));
        }
        Err(e) => {
            return Err(Box::new(
                (
                    e.status_code(),
                    Json(crate::api::ApiError::new(e.to_string())),
                )
                    .into_response(),
            ));
        }
    };

    let (host, remote) = match crate::git::detect_remote(&remote_url) {
        Some(r) => r,
        None => {
            return Err(Box::new(
                (
                    StatusCode::BAD_REQUEST,
                    Json(crate::api::ApiError::new(
                        "project remote is not a supported git host",
                    )),
                )
                    .into_response(),
            ));
        }
    };

    if linked.provider != host
        || linked.hostname != remote.hostname
        || linked.project_path != remote.project_path
    {
        return Err(Box::new(
            (
                StatusCode::BAD_REQUEST,
                Json(crate::api::ApiError::new(
                    "merge request URL does not match project remote",
                )),
            )
                .into_response(),
        ));
    }

    Ok(Some(serde_json::to_string(&linked).unwrap()))
}

async fn apply_isolation(
    state: &AppState,
    user: &crate::db::UserRow,
    thread: &crate::db::ThreadRow,
    isolation: &str,
) -> Result<(), Box<Response>> {
    use crate::isolated_workspace::{
        register_isolated_cwd, unregister_isolated_cwd, CANNOT_RUN, DISABLED, HOST, ISOLATED,
        START_NEW_THREAD,
    };
    if isolation != HOST && isolation != ISOLATED {
        return Err(Box::new(
            (
                StatusCode::BAD_REQUEST,
                Json(crate::api::ApiError::new("invalid isolation")),
            )
                .into_response(),
        ));
    }
    if isolation == thread.isolation {
        return Ok(());
    }
    if state.thread_runner.is_running(&thread.id).await {
        return Err(Box::new(
            (
                StatusCode::CONFLICT,
                Json(crate::api::ApiError::new("thread is already running")),
            )
                .into_response(),
        ));
    }
    if isolation == ISOLATED && !user.isolated_workspaces_enabled {
        return Err(Box::new(
            (
                StatusCode::BAD_REQUEST,
                Json(crate::api::ApiError::new(DISABLED)),
            )
                .into_response(),
        ));
    }
    if isolation == ISOLATED {
        let project_node = match thread.project_id {
            Some(project_id) => state
                .db
                .get_project(project_id, user.id)
                .await
                .ok()
                .flatten()
                .and_then(|project| project.node_id),
            None => None,
        };
        let can_run = crate::api::isolated::execution_has_incus(
            state,
            project_node.as_deref(),
            thread.node_id.as_deref(),
        )
        .await;
        let started = thread.devin_session_id.is_some()
            || state.db.count_messages(&thread.id).await.unwrap_or(0) > 0;
        if !can_run {
            let (status, message) = if started {
                (StatusCode::CONFLICT, START_NEW_THREAD)
            } else {
                (StatusCode::BAD_REQUEST, CANNOT_RUN)
            };
            return Err(Box::new(
                (status, Json(crate::api::ApiError::new(message))).into_response(),
            ));
        }
        if let Err(err) = state
            .db
            .set_thread_isolation(&thread.id, user.id, ISOLATED)
            .await
        {
            return Err(Box::new(map_err_internal(err).into_response()));
        }
        if started {
            let _ = state.db.reset_thread_context(&thread.id, user.id).await;
        }
        if let Some(path) = thread.worktree_path.as_deref() {
            register_isolated_cwd(std::path::Path::new(path));
        }
        return Ok(());
    }
    crate::isolated_workspace::lifecycle::destroy_thread_workspace(
        state,
        thread,
        crate::isolated_workspace::DestroyReason::SwitchHost,
    )
    .await;
    if let Err(err) = state
        .db
        .set_thread_isolation(&thread.id, user.id, HOST)
        .await
    {
        return Err(Box::new(map_err_internal(err).into_response()));
    }
    let _ = state.db.reset_thread_context(&thread.id, user.id).await;
    if let Some(path) = thread.worktree_path.as_deref() {
        unregister_isolated_cwd(std::path::Path::new(path));
    }
    Ok(())
}

pub(super) async fn rename(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
    Json(req): Json<UpdateThread>,
) -> Response {
    // Verify ownership up front so every field update is gated on the
    // thread actually belonging to the caller.
    let thread = match state.db.get_thread(&id, user.id).await {
        Ok(Some(t)) => t,
        Ok(None) => {
            return (
                StatusCode::NOT_FOUND,
                Json(crate::api::ApiError::new("not found")),
            )
                .into_response();
        }
        Err(e) => return map_err_internal(e).into_response(),
    };

    // Validate all inputs before touching the database.
    if let Some(isolation) = req
        .isolation
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        if let Err(resp) = apply_isolation(&state, &user, &thread, isolation).await {
            return *resp;
        }
    }
    if let Some(provider) = &req.provider {
        let provider = provider.trim();
        match crate::providers::instances::enabled_instance_exists(&state.db, provider).await {
            Ok(true) => {}
            Ok(false) => {
                return (
                    StatusCode::BAD_REQUEST,
                    Json(crate::api::ApiError::new(
                        "unknown or disabled provider instance",
                    )),
                )
                    .into_response()
            }
            Err(e) => return crate::api::map_err_internal(e).into_response(),
        }
        // A stored session id only means something to the provider that
        // created it, so the provider is locked once the conversation has
        // started. Start a new thread to switch providers.
        if provider != thread.provider_id && thread.devin_session_id.is_some() {
            return (
                StatusCode::BAD_REQUEST,
                Json(crate::api::ApiError::new(
                    "provider cannot be changed once the conversation has started",
                )),
            )
                .into_response();
        }
    }
    if let Some(title) = &req.title {
        if title.trim().is_empty() || title.len() > 200 {
            return (
                StatusCode::BAD_REQUEST,
                Json(crate::api::ApiError::new("title must be 1-200 chars")),
            )
                .into_response();
        }
    }
    if let Some(mode) = &req.permission_mode {
        if !is_valid_permission_mode(mode) {
            return (
                StatusCode::BAD_REQUEST,
                Json(crate::api::ApiError::new("invalid permission_mode")),
            )
                .into_response();
        }
    }
    if let Some(model) = &req.model {
        if model.trim().is_empty() || model.len() > 100 {
            return (
                StatusCode::BAD_REQUEST,
                Json(crate::api::ApiError::new("model must be 1-100 chars")),
            )
                .into_response();
        }
    }
    if let Some(Some(cap)) = req.max_output_tokens {
        if !(1..=4_000_000).contains(&cap) {
            return (
                StatusCode::BAD_REQUEST,
                Json(crate::api::ApiError::new(
                    "max_output_tokens must be between 1 and 4000000",
                )),
            )
                .into_response();
        }
    }

    let node_update = match &req.node_id {
        None => None,
        Some(None) if thread.node_id.is_none() => None,
        Some(None) => Some(None),
        Some(Some(selection)) => {
            let selection = selection.trim();
            if thread.node_id.as_deref() == Some(selection) {
                None
            } else {
                match validate_thread_machine(&state, &user, selection).await {
                    Ok(selection) => Some(Some(selection)),
                    Err(resp) => return *resp,
                }
            }
        }
    };

    if node_update.is_some() && thread.devin_session_id.is_some() {
        return (
            StatusCode::CONFLICT,
            Json(crate::api::ApiError::new(
                "machine cannot be changed once the conversation has started",
            )),
        )
            .into_response();
    }

    // Resolve and validate a linked merge request URL against the thread's
    // project remote. An empty string or JSON null clears the stored link.
    let linked_mr_json = match &req.linked_mr {
        None => None,
        Some(None) => Some(None),
        Some(Some(url)) => match resolve_linked_mr(&state, &thread, url, user.id).await {
            Ok(Some(json)) => Some(Some(json)),
            Ok(None) => Some(None),
            Err(resp) => return *resp,
        },
    };

    // Apply updates.
    if let Some(title) = &req.title {
        if let Err(e) = state.db.rename_thread(&id, user.id, title).await {
            return map_err_internal(e).into_response();
        }
    }
    if let Some(group_id) = req.thread_group_id {
        if let Err(e) = state.db.move_thread_to_group(&id, user.id, group_id).await {
            return (
                StatusCode::BAD_REQUEST,
                Json(crate::api::ApiError::new(e.to_string())),
            )
                .into_response();
        }
    }
    // A redundant provider write would trip the no-session guard needlessly.
    let provider_update = req
        .provider
        .as_deref()
        .map(str::trim)
        .filter(|p| *p != thread.provider_id);

    if provider_update.is_some()
        || req.model.is_some()
        || req.permission_mode.is_some()
        || req.reasoning_effort.is_some()
        || req.permissions.is_some()
        || linked_mr_json.is_some()
        || req.max_output_tokens.is_some()
        || node_update.is_some()
    {
        // Treat an empty permissions string as a request to clear the field.
        let permissions = req
            .permissions
            .as_ref()
            .map(|opt| opt.as_deref().filter(|s| !s.trim().is_empty()));
        let update = ThreadSettingsUpdate {
            provider: provider_update.map(str::to_string),
            model: req
                .model
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_string),
            permission_mode: req.permission_mode,
            reasoning_effort: req
                .reasoning_effort
                .as_deref()
                .map(str::trim)
                .map(str::to_string),
            permissions: permissions.map(|opt| opt.map(str::to_string)),
            env_mode: None,
            linked_mr: linked_mr_json,
            max_output_tokens: req.max_output_tokens,
            node_id: node_update,
        };
        if let Err(e) = state.db.update_thread_settings(&id, user.id, update).await {
            if e.to_string() == "machine cannot be changed once the conversation has started" {
                return (
                    StatusCode::CONFLICT,
                    Json(crate::api::ApiError::new(e.to_string())),
                )
                    .into_response();
            }
            return map_err_internal(e).into_response();
        }
    }

    if req.branch.is_some() || req.worktree_path.is_some() {
        let branch = req
            .branch
            .as_ref()
            .and_then(|opt| opt.as_deref().filter(|s| !s.trim().is_empty()));
        let worktree_path = req
            .worktree_path
            .as_ref()
            .and_then(|opt| opt.as_deref().filter(|s| !s.trim().is_empty()));
        if let Err(e) = state
            .db
            .update_thread_git(&id, user.id, branch, worktree_path)
            .await
        {
            return map_err_internal(e).into_response();
        }
    }

    Json(serde_json::json!({"ok": true})).into_response()
}

#[derive(Debug, Deserialize)]
pub(super) struct DeleteWorktree {
    force: Option<bool>,
}

pub(super) async fn delete_worktree(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
    Query(req): Query<DeleteWorktree>,
) -> Response {
    match crate::worktree_cleanup::delete_thread_worktree(
        &state,
        &user,
        &id,
        req.force.unwrap_or(false),
    )
    .await
    {
        Ok(true) => match state.db.get_thread(&id, user.id).await {
            Ok(Some(thread)) => Json(ThreadOut::from(thread)).into_response(),
            Ok(None) => (
                StatusCode::NOT_FOUND,
                Json(crate::api::ApiError::new("not found")),
            )
                .into_response(),
            Err(e) => map_err_internal(e).into_response(),
        },
        Ok(false) => (
            StatusCode::CONFLICT,
            Json(crate::api::ApiError::new("worktree changed while deleting")),
        )
            .into_response(),
        Err(crate::worktree_cleanup::ManualDeleteError::NotFound) => (
            StatusCode::NOT_FOUND,
            Json(crate::api::ApiError::new("not found")),
        )
            .into_response(),
        Err(crate::worktree_cleanup::ManualDeleteError::NoWorktree) => (
            StatusCode::NOT_FOUND,
            Json(crate::api::ApiError::new("thread has no worktree")),
        )
            .into_response(),
        Err(crate::worktree_cleanup::ManualDeleteError::NotManaged) => (
            StatusCode::BAD_REQUEST,
            Json(crate::api::ApiError::new(
                "worktree is not managed by this server",
            )),
        )
            .into_response(),
        Err(crate::worktree_cleanup::ManualDeleteError::ActiveRun) => (
            StatusCode::CONFLICT,
            Json(crate::api::ApiError::new("thread is running")),
        )
            .into_response(),
        Err(crate::worktree_cleanup::ManualDeleteError::Unsafe(warning)) => (
            StatusCode::CONFLICT,
            Json(serde_json::json!({
                "error": "worktree has unsafe changes",
                "warning": warning,
            })),
        )
            .into_response(),
        Err(crate::worktree_cleanup::ManualDeleteError::Internal) => {
            map_err_internal("worktree deletion failed").into_response()
        }
    }
}

pub(super) async fn pin(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
    Json(req): Json<PinThread>,
) -> Response {
    match state.db.get_thread(&id, user.id).await {
        Ok(Some(_)) => {}
        Ok(None) => {
            return (
                StatusCode::NOT_FOUND,
                Json(crate::api::ApiError::new("not found")),
            )
                .into_response();
        }
        Err(e) => return map_err_internal(e).into_response(),
    }

    if let Err(e) = state.db.set_thread_pinned(&id, user.id, req.pinned).await {
        return map_err_internal(e).into_response();
    }

    match state.db.get_thread(&id, user.id).await {
        Ok(Some(t)) => Json(ThreadOut::from(t)).into_response(),
        Ok(None) => (
            StatusCode::NOT_FOUND,
            Json(crate::api::ApiError::new("not found")),
        )
            .into_response(),
        Err(e) => map_err_internal(e).into_response(),
    }
}

/// Watermark the thread as seen: the "done" tag clears until new output
/// arrives. Rows-matched doubles as the ownership check.
pub(super) async fn mark_viewed(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
) -> Response {
    match state.db.mark_thread_viewed(&id, user.id).await {
        Ok(0) => (
            StatusCode::NOT_FOUND,
            Json(crate::api::ApiError::new("not found")),
        )
            .into_response(),
        Ok(_) => Json(serde_json::json!({"ok": true})).into_response(),
        Err(e) => map_err_internal(e).into_response(),
    }
}

pub(super) async fn delete(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
) -> Response {
    // The row goes first: a worktree creation still in flight rolls back
    // when its update hits zero rows, and no new run can attach once the
    // thread is gone.
    match state.db.delete_thread(&id, user.id).await {
        Ok(Some(thread)) => {
            // Stop the current run and wait for the task to actually end so
            // the agent is not left writing inside the removed worktree.
            let _ = state.thread_runner.stop(&id).await;
            state
                .thread_runner
                .wait_finished(&id, std::time::Duration::from_secs(15))
                .await;
            crate::isolated_workspace::lifecycle::destroy_thread_workspace(
                &state,
                &thread,
                crate::isolated_workspace::DestroyReason::ThreadDelete,
            )
            .await;
            cleanup_thread_worktree(&state, &thread, None, None).await;
            state.browser_sessions.remove(&id);
            state.orchestration_grants.revoke_thread(&id);
            Json(serde_json::json!({"ok": true})).into_response()
        }
        Ok(None) => Json(serde_json::json!({"ok": true})).into_response(),
        Err(e) => map_err_internal(e).into_response(),
    }
}

pub(super) async fn list_messages(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
    Query(query): Query<ListMessages>,
) -> Response {
    // Ensure the thread belongs to the user.
    match state.db.get_thread(&id, user.id).await {
        Ok(Some(_)) => {}
        _ => {
            return (
                StatusCode::NOT_FOUND,
                Json(crate::api::ApiError::new("not found")),
            )
                .into_response()
        }
    }

    let turn_based = query.turn_limit.is_some() || query.before_cursor.is_some();

    if !turn_based && query.before_id.is_some() && query.after_id.is_some() {
        return (
            StatusCode::BAD_REQUEST,
            Json(crate::api::ApiError::new(
                "before_id and after_id cannot both be set",
            )),
        )
            .into_response();
    }

    if turn_based {
        let turn_limit = query.turn_limit.unwrap_or(TURN_LIMIT_DEFAULT).clamp(1, 200);
        let before_cursor = query
            .before_cursor
            .as_deref()
            .and_then(crate::db::messages::TurnCursor::decode);
        match state
            .db
            .list_messages_turn_windowed(&id, before_cursor, turn_limit)
            .await
        {
            Ok((rows, total, before_cursor, has_more)) => {
                let raw_count = rows.len();
                let before_cursor = before_cursor.map(|c| c.encode());
                return Json(serde_json::json!({
                    "messages": rows.into_iter().map(MessageOut::from).collect::<Vec<_>>(),
                    "total": total,
                    "turn_limit": turn_limit,
                    "raw_count": raw_count,
                    "before_cursor": before_cursor,
                    "has_more": has_more,
                }))
                .into_response();
            }
            Err(e) => return map_err_internal(e).into_response(),
        }
    }

    let limit = query.limit.unwrap_or(50).clamp(1, 200);
    match state
        .db
        .list_messages_paginated(&id, query.before_id, query.after_id, limit)
        .await
    {
        Ok(rows) => Json(serde_json::json!({
            "messages": rows.into_iter().map(MessageOut::from).collect::<Vec<_>>(),
            "total": state.db.count_messages(&id).await.unwrap_or(0),
            "limit": limit,
        }))
        .into_response(),
        Err(e) => map_err_internal(e).into_response(),
    }
}

fn truthy(value: &str) -> bool {
    matches!(value, "true" | "1" | "yes" | "on")
}

pub(super) async fn get_message(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path((thread_id, message_id)): Path<(String, i64)>,
    Query(query): Query<super::MessageChunkQuery>,
) -> Response {
    match state.db.get_thread(&thread_id, user.id).await {
        Ok(Some(_)) => {}
        _ => {
            return (
                StatusCode::NOT_FOUND,
                Json(crate::api::ApiError::new("not found")),
            )
                .into_response();
        }
    }

    let offset = query.offset.unwrap_or(0).max(0);
    let limit = query
        .limit
        .unwrap_or(crate::db::messages::MESSAGE_CHAR_BUDGET)
        .clamp(1, crate::db::messages::MESSAGE_CHAR_BUDGET);

    match state
        .db
        .get_message_chunk(&thread_id, message_id, offset, limit)
        .await
    {
        Ok(Some((row, total))) => Json(serde_json::json!({
            "message": MessageOut::from(row),
            "offset": offset,
            "limit": limit,
            "total_chars": total,
        }))
        .into_response(),
        Ok(None) => (
            StatusCode::NOT_FOUND,
            Json(crate::api::ApiError::new("not found")),
        )
            .into_response(),
        Err(e) => map_err_internal(e).into_response(),
    }
}

pub(super) async fn get_message_attachment(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path((thread_id, message_id, idx)): Path<(String, i64, i64)>,
) -> Response {
    match state.db.get_thread(&thread_id, user.id).await {
        Ok(Some(_)) => {}
        _ => {
            return (
                StatusCode::NOT_FOUND,
                Json(crate::api::ApiError::new("not found")),
            )
                .into_response();
        }
    }

    match state
        .db
        .get_message_attachment(&thread_id, message_id, idx)
        .await
    {
        Ok(Some(att)) => {
            use base64::Engine;
            Json(serde_json::json!({
                "filename": att.filename,
                "mime": att.mime,
                "size": att.data.len(),
                "base64": base64::engine::general_purpose::STANDARD.encode(&att.data),
            }))
            .into_response()
        }
        Ok(None) => (
            StatusCode::NOT_FOUND,
            Json(crate::api::ApiError::new("not found")),
        )
            .into_response(),
        Err(e) => map_err_internal(e).into_response(),
    }
}

pub(super) async fn get_message_full(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path((thread_id, message_id)): Path<(String, i64)>,
) -> Response {
    match state.db.get_thread(&thread_id, user.id).await {
        Ok(Some(_)) => {}
        _ => {
            return (
                StatusCode::NOT_FOUND,
                Json(crate::api::ApiError::new("not found")),
            )
                .into_response();
        }
    }

    match state.db.get_message_full(&thread_id, message_id).await {
        Ok(Some(row)) => {
            let mut out = MessageOut::from(row);
            out.truncated = false;
            out.total_chars = None;
            out.truncated_at = None;
            Json(serde_json::json!({"message": out})).into_response()
        }
        Ok(None) => (
            StatusCode::NOT_FOUND,
            Json(crate::api::ApiError::new("not found")),
        )
            .into_response(),
        Err(e) => map_err_internal(e).into_response(),
    }
}

fn is_valid_permission_mode(mode: &str) -> bool {
    ["normal", "accept-edits", "smart", "bypass"].contains(&mode)
}

#[cfg(test)]
mod tests {
    use super::{is_valid_permission_mode, truthy};

    #[test]
    fn truthy_recognizes_common_boolean_strings() {
        assert!(truthy("true"));
        assert!(truthy("1"));
        assert!(truthy("yes"));
        assert!(truthy("on"));
        assert!(!truthy("false"));
        assert!(!truthy(""));
        assert!(!truthy("no"));
    }

    #[test]
    fn valid_permission_modes() {
        assert!(is_valid_permission_mode("normal"));
        assert!(is_valid_permission_mode("accept-edits"));
        assert!(is_valid_permission_mode("smart"));
        assert!(is_valid_permission_mode("bypass"));
        assert!(!is_valid_permission_mode("unknown"));
        assert!(!is_valid_permission_mode(""));
    }
}
