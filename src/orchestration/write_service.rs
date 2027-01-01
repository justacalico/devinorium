use serde_json::Value;
use sha2::Digest;

use crate::api::threads::send::{start_send, SendInput};
use crate::api::threads::{routes, CreateThread};
use crate::db::messages::MAX_CLIENT_MESSAGE_ID_LEN;
use crate::orchestration::policy;
use crate::orchestration::service::{
    deep_link, response_error, run_snapshot_json, thread_json, timeout_ms, ToolResult,
};
use crate::orchestration::service::{OrchestrationContext, OrchestrationError};
use crate::orchestration::types::{
    DelegateTaskArgs, TaskArgs, ThreadCreateBatchArgs, ThreadLaunchArgs, ThreadSendArgs,
    ThreadStopArgs, ThreadWaitArgs,
};

pub async fn thread_launch(
    ctx: &OrchestrationContext,
    args: ThreadLaunchArgs,
) -> ToolResult<Value> {
    let key = validate_idempotency_key(args.idempotency_key.as_deref())?;
    if let Some(key) = key.as_deref() {
        if let Some(mut replay) = ctx
            .state
            .db
            .orchestration_idempotent_response(ctx.user.id, "devinorium_thread_launch", key)
            .await
            .map_err(internal)?
        {
            replay["idempotent_replay"] = Value::Bool(true);
            return Ok(replay);
        }
    }
    let permission_mode = args
        .permission_mode
        .unwrap_or_else(|| ctx.grant.permission_mode.clone());
    let interaction_mode = args
        .interaction_mode
        .unwrap_or_else(|| ctx.grant.interaction_mode.clone());
    validate_modes(ctx, &permission_mode, &interaction_mode)?;

    let deterministic_id = key.as_deref().map(|key| {
        deterministic_uuid(&format!(
            "{}:{}:{key}",
            ctx.user.id, "devinorium_thread_launch"
        ))
    });
    if let Some(id) = deterministic_id.as_deref() {
        if let Some(existing) = ctx
            .state
            .db
            .get_thread(id, ctx.user.id)
            .await
            .map_err(internal)?
        {
            let response = launch_response(ctx, &existing, false, None).await?;
            if let Some(key) = key.as_deref() {
                let _ = ctx
                    .state
                    .db
                    .store_orchestration_idempotent_response(
                        ctx.user.id,
                        key,
                        "devinorium_thread_launch",
                        &response,
                    )
                    .await;
            }
            return Ok(response);
        }
    }

    let project_id = match args.project_id {
        Some(id) => id,
        None => ctx
            .parent_thread
            .project_id
            .ok_or_else(|| OrchestrationError::bad_request("project_id is required"))?,
    };
    if args.worktree_path.is_some() && args.worktree_path != ctx.parent_thread.worktree_path {
        return Err(OrchestrationError::bad_request(
            "worktree_path may only reuse the parent thread checkout",
        ));
    }
    let create = CreateThread {
        project_id,
        title: args.title.clone(),
        thread_group_id: None,
        provider: args.provider_id.clone(),
        model: args.model.clone(),
        permission_mode: Some(permission_mode),
        reasoning_effort: args.reasoning_effort.clone(),
        permissions: ctx.parent_thread.permissions.clone(),
        branch: args.branch.clone(),
        worktree_path: args.worktree_path.clone(),
        env_mode: None,
        node_id: None,
        isolation: None,
    };
    let defaults = routes::ThreadDefaults {
        provider_id: ctx.parent_thread.provider_id.clone(),
        model: ctx.parent_thread.model.clone(),
    };
    let thread = match routes::create_thread_for_user_with_id(
        &ctx.state,
        &ctx.user,
        create,
        deterministic_id,
        &defaults,
    )
    .await
    {
        Ok(thread) => thread,
        Err(resp) => return Err(response_error(*resp).await),
    };

    let client_message_id = key
        .as_deref()
        .map(|key| deterministic_client_message_id("launch", key));
    let input = send_input(args.prompt.clone(), interaction_mode, client_message_id);
    let run = match start_send(&ctx.state, ctx.user.clone(), thread.id.clone(), input).await {
        Ok(run) => run,
        Err(resp) => return Err(response_error(*resp).await),
    };

    let mut wait_outcome = None;
    if args.wait.unwrap_or(false) {
        wait_outcome = Some(wait_for_thread(ctx, &thread.id, args.timeout_ms).await?);
    }
    let response = launch_response(ctx, &thread, true, wait_outcome).await?;
    if let Some(key) = key.as_deref() {
        ctx.state
            .db
            .store_orchestration_idempotent_response(
                ctx.user.id,
                key,
                "devinorium_thread_launch",
                &response,
            )
            .await
            .map_err(internal)?;
    }
    drop(run);
    Ok(response)
}

pub async fn thread_create_batch(
    ctx: &OrchestrationContext,
    args: ThreadCreateBatchArgs,
) -> ToolResult<Value> {
    if args.threads.is_empty() || args.threads.len() > 4 {
        return Err(OrchestrationError::bad_request(
            "threads must contain 1-4 independent launches",
        ));
    }
    let key = validate_idempotency_key(args.idempotency_key.as_deref())?;
    if let Some(key) = key.as_deref() {
        if let Some(mut replay) = ctx
            .state
            .db
            .orchestration_idempotent_response(ctx.user.id, "devinorium_thread_create_batch", key)
            .await
            .map_err(internal)?
        {
            replay["idempotent_replay"] = Value::Bool(true);
            return Ok(replay);
        }
    }

    for launch in &args.threads {
        let permission_mode = launch
            .permission_mode
            .clone()
            .unwrap_or_else(|| ctx.grant.permission_mode.clone());
        let interaction_mode = launch
            .interaction_mode
            .clone()
            .unwrap_or_else(|| ctx.grant.interaction_mode.clone());
        validate_modes(ctx, &permission_mode, &interaction_mode)?;
    }

    let mut results = Vec::with_capacity(args.threads.len());
    let mut failures = 0usize;
    for (index, mut launch_args) in args.threads.into_iter().enumerate() {
        let wait_requested = args.wait.unwrap_or(false) || launch_args.wait.unwrap_or(false);
        let wait_timeout = if args.wait.unwrap_or(false) {
            launch_args.timeout_ms.or(args.timeout_ms)
        } else {
            launch_args.timeout_ms
        };
        launch_args.wait = Some(false);
        if launch_args.idempotency_key.is_none() {
            if let Some(key) = key.as_deref() {
                launch_args.idempotency_key =
                    Some(derived_idempotency_key(&format!("batch-{index}"), key));
            }
        }
        match thread_launch(ctx, launch_args).await {
            Ok(mut result) => {
                if wait_requested {
                    if let Some(thread_id) = result
                        .get("thread")
                        .and_then(|thread| thread.get("id"))
                        .and_then(Value::as_str)
                    {
                        match wait_for_thread(ctx, thread_id, wait_timeout).await {
                            Ok(wait) => result["wait"] = wait,
                            Err(error) => {
                                result["wait_error"] = serde_json::json!({
                                    "code": error.code,
                                    "message": error.message,
                                })
                            }
                        }
                    }
                }
                results.push(serde_json::json!({
                    "index": index,
                    "ok": true,
                    "result": result,
                }));
            }
            Err(error) => {
                failures += 1;
                results.push(serde_json::json!({
                    "index": index,
                    "ok": false,
                    "error": {
                        "code": error.code,
                        "message": error.message,
                    },
                }));
            }
        }
    }

    let response = serde_json::json!({
        "accepted": failures == 0,
        "failures": failures,
        "results": results,
    });
    if let Some(key) = key.as_deref() {
        ctx.state
            .db
            .store_orchestration_idempotent_response(
                ctx.user.id,
                key,
                "devinorium_thread_create_batch",
                &response,
            )
            .await
            .map_err(internal)?;
    }
    Ok(response)
}

pub async fn thread_send(ctx: &OrchestrationContext, args: ThreadSendArgs) -> ToolResult<Value> {
    if args.prompt.trim().is_empty() {
        return Err(OrchestrationError::bad_request("prompt is required"));
    }
    let thread = load_thread(ctx, &args.thread_id).await?;
    let interaction_mode = args
        .interaction_mode
        .unwrap_or_else(|| ctx.grant.interaction_mode.clone());
    if !policy::valid_interaction_mode(&interaction_mode)
        || !policy::interaction_allowed(&ctx.grant.interaction_mode, &interaction_mode)
    {
        return Err(OrchestrationError::forbidden(format!(
            "interaction mode `{interaction_mode}` exceeds the parent run ceiling `{}`",
            ctx.grant.interaction_mode
        )));
    }
    if let Some(client_id) = args.client_message_id.as_deref() {
        if client_id.is_empty() || client_id.len() > MAX_CLIENT_MESSAGE_ID_LEN {
            return Err(OrchestrationError::bad_request(
                "client_message_id must be 1-64 characters",
            ));
        }
    }
    ensure_control_allowed(ctx, &thread)?;
    let client_message_id = args.client_message_id.clone();
    let input = send_input(args.prompt.clone(), interaction_mode, client_message_id);
    match start_send(&ctx.state, ctx.user.clone(), thread.id.clone(), input).await {
        Ok(_) => {}
        Err(resp) => return Err(response_error(*resp).await),
    }

    let mut outcome = serde_json::json!({
        "accepted": true,
        "thread": thread_json(&ctx.state, &thread).await,
        "run": run_snapshot_json(&ctx.state, &thread.id).await,
    });
    if args.wait.unwrap_or(false) {
        outcome["wait"] = wait_for_thread(ctx, &thread.id, args.timeout_ms).await?;
    }
    Ok(outcome)
}

pub async fn thread_wait(ctx: &OrchestrationContext, args: ThreadWaitArgs) -> ToolResult<Value> {
    load_thread(ctx, &args.thread_id).await?;
    wait_for_thread(ctx, &args.thread_id, args.timeout_ms).await
}

pub async fn thread_stop(ctx: &OrchestrationContext, args: ThreadStopArgs) -> ToolResult<Value> {
    let thread = load_thread(ctx, &args.thread_id).await?;
    ensure_control_allowed(ctx, &thread)?;
    let Some(snapshot) = ctx.state.thread_runner.stop(&thread.id).await else {
        return Err(OrchestrationError::conflict("no active run"));
    };
    crate::orchestration::cancellation::stop_running_children(&ctx.state, ctx.user.id, &thread.id)
        .await;

    ctx.state
        .thread_runner
        .wait_finished(
            &thread.id,
            std::time::Duration::from_millis(timeout_ms(args.timeout_ms).min(15_000)),
        )
        .await;
    update_task_from_thread(ctx, &thread.id).await;
    Ok(serde_json::json!({
        "stopped": true,
        "initial_snapshot": snapshot,
        "thread": thread_json(&ctx.state, &thread).await,
        "run": run_snapshot_json(&ctx.state, &thread.id).await,
    }))
}

pub async fn delegate_task(
    ctx: &OrchestrationContext,
    args: DelegateTaskArgs,
) -> ToolResult<Value> {
    if args.objective.trim().is_empty() || args.objective.len() > 100_000 {
        return Err(OrchestrationError::bad_request(
            "objective must be 1-100000 characters",
        ));
    }
    if args.role.as_deref().is_some_and(|role| role.len() > 2_000) {
        return Err(OrchestrationError::bad_request(
            "role must be at most 2000 characters",
        ));
    }
    if args
        .checkout
        .as_deref()
        .is_some_and(|checkout| !matches!(checkout, "shared" | "isolated"))
    {
        return Err(OrchestrationError::bad_request(
            "checkout must be `shared` or `isolated`",
        ));
    }
    if args
        .mode
        .as_deref()
        .is_some_and(|mode| !matches!(mode, "async" | "wait"))
    {
        return Err(OrchestrationError::bad_request(
            "mode must be `async` or `wait`",
        ));
    }
    let project_id = match args.project_id {
        Some(id) => id,
        None => ctx
            .parent_thread
            .project_id
            .ok_or_else(|| OrchestrationError::bad_request("project_id is required"))?,
    };
    let key = validate_idempotency_key(args.idempotency_key.as_deref())?;
    if let Some(key) = key.as_deref() {
        if let Some(mut replay) = ctx
            .state
            .db
            .orchestration_idempotent_response(ctx.user.id, "devinorium_delegate_task", key)
            .await
            .map_err(internal)?
        {
            replay["idempotent_replay"] = Value::Bool(true);
            return Ok(replay);
        }
    }
    let launch_key = key
        .as_deref()
        .map(|key| derived_idempotency_key("delegate-launch", key));
    let prompt = match args
        .role
        .as_deref()
        .map(str::trim)
        .filter(|role| !role.is_empty())
    {
        Some(role) => format!("Role: {role}\n\nObjective:\n{}", args.objective),
        None => args.objective.clone(),
    };
    let launch = thread_launch(
        ctx,
        ThreadLaunchArgs {
            project_id: Some(project_id),
            prompt,
            title: args.title.clone().or_else(|| Some("Delegated task".into())),
            provider_id: args.provider_id.clone(),
            model: args.model.clone(),
            reasoning_effort: args.reasoning_effort.clone(),
            permission_mode: args.permission_mode.clone(),
            interaction_mode: args.interaction_mode.clone(),
            branch: if args.checkout.as_deref() == Some("shared") {
                ctx.parent_thread.branch.clone()
            } else {
                None
            },
            worktree_path: if args.checkout.as_deref() == Some("shared") {
                ctx.parent_thread.worktree_path.clone()
            } else {
                None
            },
            wait: Some(false),
            timeout_ms: None,
            idempotency_key: launch_key,
        },
    )
    .await?;
    let thread_id = launch
        .get("thread")
        .and_then(|v| v.get("id"))
        .and_then(Value::as_str)
        .ok_or_else(|| OrchestrationError::internal("delegated thread missing"))?
        .to_string();
    let task_id = key.as_deref().map_or_else(
        || uuid::Uuid::new_v4().to_string(),
        |key| deterministic_uuid(&format!("{}:delegate:{key}", ctx.user.id)),
    );
    let row = match ctx
        .state
        .db
        .orchestration_task(&task_id, ctx.user.id)
        .await
        .map_err(internal)?
    {
        Some(existing) if existing.thread_id == thread_id => existing,
        Some(_) => {
            return Err(OrchestrationError::conflict(
                "idempotency key is already bound to another delegated task",
            ))
        }
        None => ctx
            .state
            .db
            .create_orchestration_task(&task_id, ctx.user.id, &ctx.grant.thread_id, &thread_id)
            .await
            .map_err(internal)?,
    };
    deliver_terminal_delegation_if_needed(ctx, &thread_id).await;

    let wait_requested = args.mode.as_deref().unwrap_or("async") == "wait";
    let mut task = crate::orchestration::read_service::task_json(ctx, row).await?;
    if wait_requested {
        let wait = wait_for_thread(ctx, &thread_id, args.timeout_ms).await?;
        deliver_terminal_delegation_if_needed(ctx, &thread_id).await;
        task = crate::orchestration::read_service::task_status(
            ctx,
            crate::orchestration::types::TaskArgs {
                task_id: task["id"].as_str().unwrap_or_default().to_string(),
            },
        )
        .await?;
        task["wait"] = wait;
    }
    let response = serde_json::json!({"task": task});
    if let Some(key) = key.as_deref() {
        ctx.state
            .db
            .store_orchestration_idempotent_response(
                ctx.user.id,
                key,
                "devinorium_delegate_task",
                &response,
            )
            .await
            .map_err(internal)?;
    }
    Ok(response)
}

pub async fn task_cancel(ctx: &OrchestrationContext, args: TaskArgs) -> ToolResult<Value> {
    let row = ctx
        .state
        .db
        .orchestration_task(&args.task_id, ctx.user.id)
        .await
        .map_err(internal)?
        .ok_or_else(|| OrchestrationError::not_found("delegated task not found"))?;
    let thread = load_thread(ctx, &row.thread_id).await?;
    ensure_control_allowed(ctx, &thread)?;
    match ctx.state.thread_runner.stop(&row.thread_id).await {
        Some(_) => {
            ctx.state
                .thread_runner
                .wait_finished(&row.thread_id, std::time::Duration::from_secs(10))
                .await;
            ctx.state
                .db
                .update_orchestration_task(&row.id, "stopped", Some("available"), None)
                .await
                .map_err(internal)?;
        }
        None => {
            ctx.state
                .db
                .update_orchestration_task(&row.id, "stopped", Some("available"), None)
                .await
                .map_err(internal)?;
        }
    }

    crate::orchestration::read_service::task_status(ctx, args).await
}

fn ensure_control_allowed(
    ctx: &OrchestrationContext,
    thread: &crate::db::ThreadRow,
) -> ToolResult<()> {
    if !policy::permission_allowed(&ctx.grant.permission_mode, &thread.permission_mode)
        || thread.permissions != ctx.parent_thread.permissions
    {
        return Err(OrchestrationError::forbidden(
            "target thread permissions exceed the parent run ceiling",
        ));
    }
    Ok(())
}

async fn wait_for_thread(
    ctx: &OrchestrationContext,
    thread_id: &str,
    timeout: Option<u64>,
) -> ToolResult<Value> {
    if thread_id == ctx.grant.thread_id {
        return Err(OrchestrationError::conflict(
            "the current run cannot wait for itself; wait on a child or another thread",
        ));
    }
    let timeout = timeout_ms(timeout);
    let had_unfinished_run = match ctx.state.thread_runner.get(thread_id).await {
        Some(run) => !run.task_finished(),
        None => false,
    };
    if had_unfinished_run {
        ctx.state
            .thread_runner
            .wait_finished(thread_id, std::time::Duration::from_millis(timeout))
            .await;
    }
    let thread = load_thread(ctx, thread_id).await?;
    let run = run_snapshot_json(&ctx.state, thread_id).await;
    let status = run
        .as_ref()
        .and_then(|v| v.get("status"))
        .and_then(Value::as_str)
        .map(str::to_string);
    let run_unfinished = ctx
        .state
        .thread_runner
        .get(thread_id)
        .await
        .is_some_and(|run| !run.task_finished());
    let messages = ctx
        .state
        .db
        .list_recent_message_excerpts(thread_id, 5, 8_000)
        .await
        .map_err(internal)?;
    let latest_result = messages
        .iter()
        .rev()
        .find(|m| m.role == "assistant")
        .map(|m| m.content.clone());
    let latest_error = messages
        .iter()
        .rev()
        .find(|m| m.role == "error")
        .map(|m| m.content.clone());
    let final_status = status.unwrap_or_else(|| match thread.last_message_role.as_deref() {
        Some("assistant") => "completed".into(),
        Some("error") => "failed".into(),
        Some("user") => "working".into(),
        _ => "idle".into(),
    });
    update_task_from_thread(ctx, thread_id).await;
    Ok(crate::orchestration::service::redacted_json(
        serde_json::json!({
            "thread_id": thread_id,
            "status": final_status,
            "timed_out": run_unfinished,
            "run": run,
            "latest_result": latest_result,
            "latest_error": latest_error,
            "deep_link": deep_link(&ctx.state, thread_id),
        }),
    ))
}

async fn launch_response(
    ctx: &OrchestrationContext,
    thread: &crate::db::ThreadRow,
    launched: bool,
    wait: Option<Value>,
) -> ToolResult<Value> {
    let fresh = ctx
        .state
        .db
        .get_thread(&thread.id, ctx.user.id)
        .await
        .map_err(internal)?
        .unwrap_or_else(|| thread.clone());
    let mut out = serde_json::json!({
        "accepted": launched,
        "thread": thread_json(&ctx.state, &fresh).await,
        "run": run_snapshot_json(&ctx.state, &thread.id).await,
    });
    if let Some(wait) = wait {
        out["wait"] = wait;
    }
    Ok(out)
}

async fn load_thread(
    ctx: &OrchestrationContext,
    thread_id: &str,
) -> ToolResult<crate::db::ThreadRow> {
    ctx.state
        .db
        .get_thread(thread_id, ctx.user.id)
        .await
        .map_err(internal)?
        .ok_or_else(|| OrchestrationError::not_found("thread not found"))
}

fn validate_modes(
    ctx: &OrchestrationContext,
    permission_mode: &str,
    interaction_mode: &str,
) -> ToolResult<()> {
    if !policy::valid_permission_mode(permission_mode)
        || !policy::permission_allowed(&ctx.grant.permission_mode, permission_mode)
    {
        return Err(OrchestrationError::forbidden(format!(
            "permission mode `{permission_mode}` exceeds the parent run ceiling `{}`",
            ctx.grant.permission_mode
        )));
    }
    if !policy::valid_interaction_mode(interaction_mode)
        || !policy::interaction_allowed(&ctx.grant.interaction_mode, interaction_mode)
    {
        return Err(OrchestrationError::forbidden(format!(
            "interaction mode `{interaction_mode}` exceeds the parent run ceiling `{}`",
            ctx.grant.interaction_mode
        )));
    }
    Ok(())
}

fn validate_idempotency_key(key: Option<&str>) -> ToolResult<Option<String>> {
    match key {
        None => Ok(None),
        Some(key) if policy::valid_idempotency_key(key) => Ok(Some(key.to_string())),
        Some(_) => Err(OrchestrationError::bad_request(
            "idempotency_key must be 1-128 letters, digits, dashes, underscores, dots, or colons",
        )),
    }
}

fn derived_idempotency_key(namespace: &str, key: &str) -> String {
    let digest = hex::encode(sha2::Sha256::digest(key.as_bytes()));
    format!("{namespace}:{digest}")
}

fn deterministic_uuid(input: &str) -> String {
    let digest = sha2::Sha256::digest(input.as_bytes());
    let mut bytes = [0u8; 16];
    bytes.copy_from_slice(&digest[..16]);
    bytes[6] = (bytes[6] & 0x0f) | 0x50;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    uuid::Uuid::from_bytes(bytes).to_string()
}

fn deterministic_client_message_id(prefix: &str, key: &str) -> String {
    let digest = hex::encode(sha2::Sha256::digest(key.as_bytes()));
    format!("orc-{prefix}-{}", &digest[..48])
}

fn send_input(prompt: String, mode: String, client_message_id: Option<String>) -> SendInput {
    SendInput {
        prompt,
        mode,
        attachments: Vec::new(),
        att_meta: Vec::new(),
        client_message_id,
        context_paths: Vec::new(),
        context_refs: Vec::new(),
        referenced_thread_ids: Vec::new(),
        thread_refs: Vec::new(),
        git_ref_inputs: Vec::new(),
        git_refs: Vec::new(),
        machine_ids: Vec::new(),
        machine_refs: Vec::new(),
        machine_token: None,
    }
}

async fn deliver_terminal_delegation_if_needed(ctx: &OrchestrationContext, thread_id: &str) {
    if ctx
        .state
        .thread_runner
        .get(thread_id)
        .await
        .is_some_and(|run| !run.task_finished())
    {
        return;
    }
    let Ok(thread) = load_thread(ctx, thread_id).await else {
        return;
    };
    let (status, fallback) = match thread.last_message_role.as_deref() {
        Some("assistant") => ("completed", ""),
        Some("error") => ("failed", "provider error"),
        _ => return,
    };
    let result = ctx
        .state
        .db
        .list_recent_message_excerpts(thread_id, 3, 8_000)
        .await
        .ok()
        .and_then(|messages| {
            messages
                .iter()
                .rev()
                .find(|message| matches!(message.role.as_str(), "assistant" | "error"))
                .map(|message| message.content.clone())
        })
        .unwrap_or_else(|| fallback.to_string());
    crate::orchestration::delivery::deliver_delegation_result(&ctx.state, &thread, status, &result)
        .await;
}

async fn update_task_from_thread(ctx: &OrchestrationContext, thread_id: &str) {
    let Ok(Some(row)) = ctx
        .state
        .db
        .orchestration_task_for_thread(thread_id, ctx.user.id)
        .await
    else {
        return;
    };
    let _ =
        crate::orchestration::read_service::task_status(ctx, TaskArgs { task_id: row.id }).await;
}

fn internal(error: anyhow::Error) -> OrchestrationError {
    tracing::error!(error = %error, "orchestration write failed");
    OrchestrationError::internal("internal error")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn deterministic_uuid_is_stable_and_shaped() {
        let one = deterministic_uuid("a");
        assert_eq!(one, deterministic_uuid("a"));
        assert_ne!(one, deterministic_uuid("b"));
        assert_eq!(one.len(), 36);
    }

    #[test]
    fn deterministic_client_message_id_fits_limit() {
        let id = deterministic_client_message_id("launch", &"x".repeat(128));
        assert!(id.len() <= MAX_CLIENT_MESSAGE_ID_LEN);
        assert!(id.starts_with("orc-launch-"));
    }

    #[test]
    fn derived_idempotency_keys_fit_their_bound() {
        let key = derived_idempotency_key("delegate-launch", "user-key");
        assert!(key.len() <= 128);
        assert!(crate::orchestration::policy::valid_idempotency_key(&key));
    }
}
