use futures::StreamExt;
use serde_json::Value;

const CAPABILITY_MODELS_TIMEOUT: std::time::Duration = std::time::Duration::from_secs(20);

use crate::orchestration::service::{
    cursor_offset, deep_link, limit, message_json, next_cursor, redacted_json, run_snapshot_json,
    thread_json, thread_status, OrchestrationContext, OrchestrationError, ToolResult,
};
use crate::orchestration::store::{OrchestrationTaskRow, OrchestrationThreadPage};
use crate::orchestration::types::{
    CapabilitiesArgs, ProjectGetArgs, ProjectListArgs, TaskArgs, TaskListArgs, ThreadListArgs,
    ThreadReadArgs, ThreadSearchArgs, UsageSummaryArgs, UsageThreadArgs,
};

pub async fn capabilities(ctx: &OrchestrationContext, args: CapabilitiesArgs) -> ToolResult<Value> {
    let rows = ctx
        .state
        .db
        .list_provider_instances()
        .await
        .map_err(internal)?;
    let mut instances = Vec::new();
    for row in rows {
        if (!args.include_disabled || !ctx.user.is_owner) && !row.enabled {
            continue;
        }
        if args
            .provider_id
            .as_deref()
            .is_some_and(|wanted| wanted != row.id)
        {
            continue;
        }
        instances.push(
            crate::providers::instances::ProviderInstance::from_row(&row)
                .map_err(|e| OrchestrationError::internal(e.to_string()))?,
        );
    }
    let providers = futures::stream::iter(instances.into_iter().map(|instance| {
        let state = &ctx.state;
        async move {
            let status = state
                .provider_status
                .cached_status_for_instance(&instance)
                .map(|status| {
                    serde_json::json!({
                        "installed": status.installed,
                        "version": status.version,
                        "status": status.status,
                    })
                })
                .unwrap_or_else(|| serde_json::json!({"status": "not_probed"}));
            let (models, models_source) = capability_models(&instance).await;
            serde_json::json!({
                "id": instance.id,
                "driver": instance.driver,
                "display_name": instance.display_name,
                "enabled": instance.enabled,
                "builtin": instance.builtin,
                "capabilities": instance.capabilities(),
                "status": status,
                "models": models,
                "models_source": models_source,
            })
        }
    }))
    .buffered(4)
    .collect::<Vec<_>>()
    .await;
    Ok(serde_json::json!({
        "providers": providers,
        "permission_modes": ["normal", "accept-edits", "smart", "bypass"],
        "interaction_modes": ["ask", "plan", "code"],
        "grant": {
            "thread_id": ctx.grant.thread_id,
            "run_id": ctx.grant.run_id,
            "permission_mode_ceiling": ctx.grant.permission_mode,
            "interaction_mode_ceiling": ctx.grant.interaction_mode,
        },
    }))
}

pub async fn project_list(ctx: &OrchestrationContext, args: ProjectListArgs) -> ToolResult<Value> {
    let limit = limit(args.limit, 20, 100);
    let offset = cursor_offset(args.cursor.as_deref())?;
    let rows = ctx
        .state
        .db
        .orchestration_project_page(ctx.user.id, args.query.as_deref(), limit, offset)
        .await
        .map_err(internal)?;
    let mut projects = Vec::with_capacity(rows.len());
    for project in rows {
        projects.push(project_json(ctx, &project).await);
    }
    Ok(serde_json::json!({
        "projects": projects,
        "next_cursor": next_cursor(offset, projects.len(), limit),
    }))
}

pub async fn project_get(ctx: &OrchestrationContext, args: ProjectGetArgs) -> ToolResult<Value> {
    let project = if let Some(id) = args.project_id {
        ctx.state.db.get_project(id, ctx.user.id).await
    } else if let Some(name) = args
        .name
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        ctx.state.db.get_project_by_name(ctx.user.id, name).await
    } else {
        return Err(OrchestrationError::bad_request(
            "project_id or name is required",
        ));
    }
    .map_err(internal)?
    .ok_or_else(|| OrchestrationError::not_found("project not found"))?;
    Ok(serde_json::json!({"project": project_json(ctx, &project).await}))
}

pub async fn thread_list(ctx: &OrchestrationContext, args: ThreadListArgs) -> ToolResult<Value> {
    let limit = limit(args.limit, 20, 100);
    let offset = cursor_offset(args.cursor.as_deref())?;
    if args
        .status
        .as_deref()
        .is_some_and(|wanted| normalize_status_filter(wanted).is_none())
    {
        return Err(OrchestrationError::bad_request("invalid status filter"));
    }
    if let Some(updated_since) = args.updated_since.as_deref() {
        if chrono::DateTime::parse_from_rfc3339(updated_since).is_err() {
            return Err(OrchestrationError::bad_request(
                "updated_since must be an RFC 3339 timestamp",
            ));
        }
    }
    let rows = ctx
        .state
        .db
        .orchestration_thread_page(
            ctx.user.id,
            OrchestrationThreadPage {
                project_id: args.project_id,
                provider_id: args.provider_id.as_deref(),
                title_contains: args.title_contains.as_deref(),
                updated_since: args.updated_since.as_deref(),
                limit,
                offset,
            },
        )
        .await
        .map_err(internal)?;
    let row_count = rows.len();
    let mut threads = Vec::new();
    for row in rows {
        let (status, _) = thread_status(&ctx.state, &row).await;
        if args.status.as_deref().is_some_and(|wanted| {
            normalize_status_filter(wanted).is_some_and(|wanted| wanted != status)
        }) {
            continue;
        }
        threads.push(thread_json(&ctx.state, &row).await);
    }
    Ok(serde_json::json!({
        "threads": threads,
        "next_cursor": next_cursor(offset, row_count, limit),
    }))
}

pub async fn thread_search(
    ctx: &OrchestrationContext,
    args: ThreadSearchArgs,
) -> ToolResult<Value> {
    if args.query.trim().is_empty() || args.query.len() > 500 {
        return Err(OrchestrationError::bad_request(
            "query must be 1-500 characters",
        ));
    }
    let limit = limit(args.limit, 10, 50);
    let offset = cursor_offset(args.cursor.as_deref())?;
    let rows = ctx
        .state
        .db
        .orchestration_search_threads(
            ctx.user.id,
            args.query.trim(),
            args.project_id,
            limit,
            offset,
        )
        .await
        .map_err(internal)?;
    let mut results = Vec::with_capacity(rows.len());
    for (thread, excerpt) in rows {
        let mut value = thread_json(&ctx.state, &thread).await;
        if let Some(excerpt) = excerpt {
            value["excerpt"] = Value::String(excerpt);
        }
        results.push(value);
    }
    Ok(redacted_json(serde_json::json!({
        "results": results,
        "next_cursor": next_cursor(offset, results.len(), limit),
    })))
}

pub async fn thread_read(ctx: &OrchestrationContext, args: ThreadReadArgs) -> ToolResult<Value> {
    let thread = ctx
        .state
        .db
        .get_thread(&args.thread_id, ctx.user.id)
        .await
        .map_err(internal)?
        .ok_or_else(|| OrchestrationError::not_found("thread not found"))?;
    if args.before_message_id.is_some() && args.after_message_id.is_some() {
        return Err(OrchestrationError::bad_request(
            "before_message_id and after_message_id cannot both be set",
        ));
    }
    let limit = limit(args.limit, 20, 100);
    let messages = ctx
        .state
        .db
        .list_messages_paginated(
            &thread.id,
            args.before_message_id,
            args.after_message_id,
            limit,
        )
        .await
        .map_err(internal)?;
    let first_id = messages.first().map(|m| m.id);
    let last_id = messages.last().map(|m| m.id);
    let total = ctx.state.db.count_messages(&thread.id).await.unwrap_or(0);
    let has_more_before = match first_id {
        Some(id) => ctx
            .state
            .db
            .has_message_before(&thread.id, id)
            .await
            .unwrap_or(false),
        None => false,
    };
    let has_more_after = match last_id {
        Some(id) => ctx
            .state
            .db
            .has_message_after(&thread.id, id)
            .await
            .unwrap_or(false),
        None => false,
    };
    let messages = messages
        .into_iter()
        .map(|m| message_json(m, args.include_parts))
        .collect::<Vec<_>>();
    Ok(serde_json::json!({
        "thread": thread_json(&ctx.state, &thread).await,
        "run": run_snapshot_json(&ctx.state, &thread.id).await,
        "messages": messages,
        "message_count": total,
        "page": {
            "first_message_id": first_id,
            "last_message_id": last_id,
            "has_more_before": has_more_before,
            "has_more_after": has_more_after,
        },
    }))
}

pub async fn usage_summary(
    ctx: &OrchestrationContext,
    args: UsageSummaryArgs,
) -> ToolResult<Value> {
    if let Some(thread_id) = args.thread_id.as_deref() {
        ensure_thread_access(ctx, thread_id).await?;
    }
    if let Some(project_id) = args.project_id {
        ctx.state
            .db
            .get_project(project_id, ctx.user.id)
            .await
            .map_err(internal)?
            .ok_or_else(|| OrchestrationError::not_found("project not found"))?;
    }
    let totals = ctx
        .state
        .db
        .usage_totals_for_scope(ctx.user.id, args.project_id, args.thread_id.as_deref())
        .await
        .map_err(internal)?;
    let since_day = args.since_day.unwrap_or_else(|| "1970-01-01".into());
    if chrono::NaiveDate::parse_from_str(&since_day, "%Y-%m-%d").is_err() {
        return Err(OrchestrationError::bad_request(
            "since_day must use YYYY-MM-DD",
        ));
    }
    let tz = args.tz_offset_minutes.unwrap_or(0).clamp(-14 * 60, 14 * 60);
    let (buckets, window_totals) = ctx
        .state
        .db
        .orchestration_usage_summary(
            ctx.user.id,
            &since_day,
            tz,
            args.project_id,
            args.thread_id.as_deref(),
        )
        .await
        .map_err(internal)?;
    let breakdown = ctx
        .state
        .db
        .orchestration_usage_breakdown(
            ctx.user.id,
            &since_day,
            tz,
            args.project_id,
            args.thread_id.as_deref(),
        )
        .await
        .map_err(internal)?;
    Ok(serde_json::json!({
        "totals": totals,
        "window": {
            "since_day": since_day,
            "tz_offset_minutes": tz,
            "totals": window_totals,
            "buckets": buckets,
        },
        "breakdown": breakdown,
    }))
}

pub async fn usage_thread(ctx: &OrchestrationContext, args: UsageThreadArgs) -> ToolResult<Value> {
    ensure_thread_access(ctx, &args.thread_id).await?;
    let totals = ctx
        .state
        .db
        .thread_usage_totals(ctx.user.id, &args.thread_id)
        .await
        .map_err(internal)?;
    Ok(serde_json::json!({
        "thread_id": args.thread_id,
        "totals": totals,
    }))
}

pub async fn task_list(ctx: &OrchestrationContext, args: TaskListArgs) -> ToolResult<Value> {
    let limit = limit(args.limit, 20, 100);
    let offset = cursor_offset(args.cursor.as_deref())?;
    let rows = ctx
        .state
        .db
        .list_orchestration_tasks(ctx.user.id, args.parent_thread_id.as_deref(), limit, offset)
        .await
        .map_err(internal)?;
    let mut tasks = Vec::with_capacity(rows.len());
    for row in rows {
        let task = task_json(ctx, row).await?;
        if args
            .status
            .as_deref()
            .is_some_and(|wanted| task.get("status").and_then(Value::as_str) != Some(wanted))
        {
            continue;
        }
        tasks.push(task);
    }
    Ok(serde_json::json!({
        "tasks": tasks,
        "next_cursor": next_cursor(offset, tasks.len(), limit),
    }))
}

pub async fn task_status(ctx: &OrchestrationContext, args: TaskArgs) -> ToolResult<Value> {
    let row = ctx
        .state
        .db
        .orchestration_task(&args.task_id, ctx.user.id)
        .await
        .map_err(internal)?
        .ok_or_else(|| OrchestrationError::not_found("delegated task not found"))?;
    task_json(ctx, row).await
}

pub async fn task_json(ctx: &OrchestrationContext, row: OrchestrationTaskRow) -> ToolResult<Value> {
    let thread = ctx
        .state
        .db
        .get_thread(&row.thread_id, ctx.user.id)
        .await
        .map_err(internal)?
        .ok_or_else(|| OrchestrationError::not_found("delegated task thread not found"))?;
    let (status, attention) = thread_status(&ctx.state, &thread).await;
    let latest = ctx
        .state
        .db
        .list_recent_message_excerpts(&thread.id, 3, 4_000)
        .await
        .map_err(internal)?;
    let latest_result = latest
        .iter()
        .rev()
        .find(|m| m.role == "assistant")
        .map(|m| m.content.clone());
    let stored_status = if status == "working" {
        "running"
    } else {
        &status
    };
    let mut row = row;
    if stored_status != "running"
        && row.relationship_type == "delegation"
        && row.result_message_id.is_none()
    {
        let terminal = latest.iter().rev().find(|message| {
            matches!(message.role.as_str(), "assistant" | "error")
                || (message.role == "system" && message.content.trim() == "stopped by user")
        });
        if let Some(terminal) = terminal {
            let delivery_status = if terminal.role == "assistant" {
                "completed"
            } else if terminal.role == "system" {
                "stopped"
            } else {
                "failed"
            };
            crate::orchestration::delivery::deliver_delegation_result(
                &ctx.state,
                &thread,
                delivery_status,
                &terminal.content,
            )
            .await;
            if let Ok(Some(fresh)) = ctx.state.db.orchestration_task(&row.id, ctx.user.id).await {
                row = fresh;
            }
        }
    }
    let mut delivery_state = row.result_delivery_state.clone();
    if stored_status != "running" && delivery_state == "pending" {
        delivery_state = "available".into();
    }
    if stored_status != row.status || delivery_state != row.result_delivery_state {
        let delivery =
            (delivery_state != row.result_delivery_state).then_some(delivery_state.as_str());
        let _ = ctx
            .state
            .db
            .update_orchestration_task(&row.id, stored_status, delivery, None)
            .await;
    }
    Ok(redacted_json(serde_json::json!({
        "id": row.id,
        "parent_thread_id": row.parent_thread_id,
        "thread_id": row.thread_id,
        "relationship_type": row.relationship_type,
        "status": stored_status,
        "attention": attention,
        "result_delivery_state": delivery_state,
        "result_message_id": row.result_message_id,
        "created_at": row.created_at,
        "updated_at": row.updated_at,
        "title": thread.title,
        "deep_link": deep_link(&ctx.state, &thread.id),
        "latest_result": latest_result,
    })))
}

async fn ensure_thread_access(ctx: &OrchestrationContext, thread_id: &str) -> ToolResult<()> {
    ctx.state
        .db
        .get_thread(thread_id, ctx.user.id)
        .await
        .map_err(internal)?
        .ok_or_else(|| OrchestrationError::not_found("thread not found"))?;
    Ok(())
}

async fn project_json(ctx: &OrchestrationContext, project: &crate::db::ProjectRow) -> Value {
    let node = match project.node_id.as_deref().filter(|_| ctx.user.is_owner) {
        Some(id) => ctx
            .state
            .db
            .get_federation_node(id)
            .await
            .ok()
            .flatten()
            .map(|node| {
                serde_json::json!({
                    "id": node.id,
                    "name": node.name,
                    "version": node.version,
                    "last_seen_at": node.last_seen_at,
                })
            }),
        None => None,
    };
    serde_json::json!({
        "id": project.id,
        "name": project.name,
        "path": project.path,
        "project_type": project.project_type,
        "pinned": project.pinned,
        "group_id": project.group_id,
        "node_id": project.node_id,
        "environment": if project.node_id.is_some() { "satellite" } else { "hub" },
        "node": node,
        "created_at": project.created_at,
        "updated_at": project.updated_at,
    })
}

async fn capability_models(
    instance: &crate::providers::instances::ProviderInstance,
) -> (Vec<crate::providers::ModelInfo>, &'static str) {
    // Custom ACP instances can supply their catalog in customModels without
    // executing an unknown agent launcher from a read-oriented discovery call.
    if !instance.enabled || instance.driver == crate::providers::drivers::DRIVER_ACP {
        return (configured_models(instance), "static_and_configured");
    }
    let launch = crate::providers::ProviderLaunch::from_instance(instance);
    let provider = match crate::providers::build_launch_provider(launch) {
        Ok(provider) => provider,
        Err(_) => return (configured_models(instance), "static_and_configured"),
    };
    match tokio::time::timeout(CAPABILITY_MODELS_TIMEOUT, provider.list_models()).await {
        Ok(Ok(models)) if !models.is_empty() => (models, "live_or_configured"),
        _ => (configured_models(instance), "static_and_configured"),
    }
}

fn configured_models(
    instance: &crate::providers::instances::ProviderInstance,
) -> Vec<crate::providers::ModelInfo> {
    let mut models = match instance.driver.as_str() {
        crate::providers::drivers::DRIVER_DEVIN => {
            crate::providers::acp::models::static_models(crate::providers::acp::AgentKind::Devin)
        }
        crate::providers::drivers::DRIVER_OPENCODE => {
            crate::providers::acp::models::static_models(crate::providers::acp::AgentKind::Opencode)
        }
        crate::providers::drivers::DRIVER_GROK => {
            crate::providers::acp::models::static_models(crate::providers::acp::AgentKind::Grok)
        }
        crate::providers::drivers::DRIVER_GEMINI => {
            crate::providers::acp::models::static_models(crate::providers::acp::AgentKind::Gemini)
        }
        crate::providers::drivers::DRIVER_AGY => crate::providers::acp::models::static_models(
            crate::providers::acp::AgentKind::Antigravity,
        ),
        crate::providers::drivers::DRIVER_CODEX => crate::providers::codex::models::static_models(),
        _ => Vec::new(),
    };
    let mut seen: std::collections::HashSet<String> =
        models.iter().map(|model| model.id.clone()).collect();
    models.extend(
        instance
            .custom_models
            .iter()
            .filter(|model| seen.insert(model.id.clone()))
            .cloned(),
    );
    models
}

fn normalize_status_filter(status: &str) -> Option<String> {
    match status {
        "done" | "completed" => Some("completed".into()),
        "running" | "working" => Some("running".into()),
        "failed" | "stopped" | "idle" | "attention" => Some(status.into()),
        _ => None,
    }
}

fn internal(error: anyhow::Error) -> OrchestrationError {
    tracing::error!(error = %error, "orchestration read failed");
    OrchestrationError::internal("internal error")
}

#[cfg(test)]
mod tests {
    use super::normalize_status_filter;

    #[test]
    fn status_filter_aliases_normalize() {
        assert_eq!(
            normalize_status_filter("done").as_deref(),
            Some("completed")
        );
        assert_eq!(
            normalize_status_filter("working").as_deref(),
            Some("running")
        );
        assert_eq!(normalize_status_filter("bogus"), None);
    }
}
