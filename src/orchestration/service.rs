use serde_json::Value;

use crate::api::threads::MessageOut;
use crate::db::{ThreadRow, UserRow};
use crate::orchestration_grants::OrchestrationGrantInfo;
use crate::thread_runner::RunStatus;
use crate::AppState;

use super::types::{
    BrowserCloseTabArgs, BrowserOpenTabArgs, CapabilitiesArgs, DelegateTaskArgs, ProjectGetArgs,
    ProjectListArgs, TaskArgs, TaskListArgs, ThreadCreateBatchArgs, ThreadLaunchArgs,
    ThreadListArgs, ThreadReadArgs, ThreadSearchArgs, ThreadSendArgs, ThreadStopArgs,
    ThreadWaitArgs, UsageSummaryArgs, UsageThreadArgs,
};

#[derive(Debug, Clone)]
pub struct OrchestrationError {
    pub status: u16,
    pub code: &'static str,
    pub message: String,
}

impl OrchestrationError {
    pub fn bad_request(message: impl Into<String>) -> Self {
        Self {
            status: 400,
            code: "bad_request",
            message: message.into(),
        }
    }

    pub fn unauthorized(message: impl Into<String>) -> Self {
        Self {
            status: 401,
            code: "unauthorized",
            message: message.into(),
        }
    }

    pub fn forbidden(message: impl Into<String>) -> Self {
        Self {
            status: 403,
            code: "forbidden",
            message: message.into(),
        }
    }

    pub fn not_found(message: impl Into<String>) -> Self {
        Self {
            status: 404,
            code: "not_found",
            message: message.into(),
        }
    }

    pub fn conflict(message: impl Into<String>) -> Self {
        Self {
            status: 409,
            code: "conflict",
            message: message.into(),
        }
    }

    pub fn internal(message: impl Into<String>) -> Self {
        Self {
            status: 500,
            code: "internal_error",
            message: message.into(),
        }
    }

    pub fn to_json(&self) -> Value {
        serde_json::json!({
            "error": {
                "code": self.code,
                "message": self.message,
            }
        })
    }
}

pub type ToolResult<T> = Result<T, OrchestrationError>;

pub struct OrchestrationContext {
    pub state: AppState,
    pub user: UserRow,
    pub grant: OrchestrationGrantInfo,
    pub parent_thread: ThreadRow,
}

pub async fn invoke(
    state: &AppState,
    token: &str,
    tool: &str,
    arguments: Value,
) -> ToolResult<Value> {
    let ctx = context(state, token).await?;
    let audit_arguments = arguments.clone();
    let result = match tool {
        "devinorium_capabilities" => {
            let args: CapabilitiesArgs = super::types::parse_args(arguments)?;
            super::read_service::capabilities(&ctx, args).await
        }
        "devinorium_project_list" => {
            let args: ProjectListArgs = super::types::parse_args(arguments)?;
            super::read_service::project_list(&ctx, args).await
        }
        "devinorium_project_get" => {
            let args: ProjectGetArgs = super::types::parse_args(arguments)?;
            super::read_service::project_get(&ctx, args).await
        }
        "devinorium_thread_list" => {
            let args: ThreadListArgs = super::types::parse_args(arguments)?;
            super::read_service::thread_list(&ctx, args).await
        }
        "devinorium_thread_search" => {
            let args: ThreadSearchArgs = super::types::parse_args(arguments)?;
            super::read_service::thread_search(&ctx, args).await
        }
        "devinorium_thread_read" => {
            let args: ThreadReadArgs = super::types::parse_args(arguments)?;
            super::read_service::thread_read(&ctx, args).await
        }
        "devinorium_usage_summary" => {
            let args: UsageSummaryArgs = super::types::parse_args(arguments)?;
            super::read_service::usage_summary(&ctx, args).await
        }
        "devinorium_usage_thread" => {
            let args: UsageThreadArgs = super::types::parse_args(arguments)?;
            super::read_service::usage_thread(&ctx, args).await
        }
        "devinorium_thread_launch" => {
            let args: ThreadLaunchArgs = super::types::parse_args(arguments)?;
            super::write_service::thread_launch(&ctx, args).await
        }
        "devinorium_thread_create_batch" => {
            let args: ThreadCreateBatchArgs = super::types::parse_args(arguments)?;
            super::write_service::thread_create_batch(&ctx, args).await
        }
        "devinorium_thread_send" => {
            let args: ThreadSendArgs = super::types::parse_args(arguments)?;
            super::write_service::thread_send(&ctx, args).await
        }
        "devinorium_thread_wait" => {
            let args: ThreadWaitArgs = super::types::parse_args(arguments)?;
            super::write_service::thread_wait(&ctx, args).await
        }
        "devinorium_thread_stop" => {
            let args: ThreadStopArgs = super::types::parse_args(arguments)?;
            super::write_service::thread_stop(&ctx, args).await
        }
        "devinorium_delegate_task" => {
            let args: DelegateTaskArgs = super::types::parse_args(arguments)?;
            super::write_service::delegate_task(&ctx, args).await
        }
        "devinorium_task_list" => {
            let args: TaskListArgs = super::types::parse_args(arguments)?;
            super::read_service::task_list(&ctx, args).await
        }
        "devinorium_task_status" => {
            let args: TaskArgs = super::types::parse_args(arguments)?;
            super::read_service::task_status(&ctx, args).await
        }
        "devinorium_task_cancel" => {
            let args: TaskArgs = super::types::parse_args(arguments)?;
            super::write_service::task_cancel(&ctx, args).await
        }
        "devinorium_browser_open_tab" => {
            let args: BrowserOpenTabArgs = super::types::parse_args(arguments)?;
            super::browser::open_tab(&ctx, args)
        }
        "devinorium_browser_close_tab" => {
            let args: BrowserCloseTabArgs = super::types::parse_args(arguments)?;
            super::browser::close_tab(&ctx, args)
        }
        _ if crate::computer::orchestration::is_computer_tool(tool) => {
            super::computer::invoke(&ctx, tool, arguments).await
        }
        _ => Err(OrchestrationError::bad_request(format!(
            "unknown orchestration tool: {tool}"
        ))),
    };
    match result {
        Ok(mut value) => {
            super::redaction::redact_output(state, ctx.user.id, &mut value).await;
            audit_tool_use(&ctx, tool, audit_arguments, Ok(&value)).await;
            Ok(value)
        }
        Err(mut error) => {
            let redaction = super::redaction::RedactionSet::load(state, ctx.user.id).await;
            error.message = redaction.redact_text(&crate::orchestration_grants::redact_tokens(
                &crate::machine_grants::redact_tokens(&error.message),
            ));
            audit_tool_use(&ctx, tool, audit_arguments, Err(&error)).await;
            Err(error)
        }
    }
}

async fn context(state: &AppState, token: &str) -> ToolResult<OrchestrationContext> {
    if !token.starts_with("dorc_") {
        return Err(OrchestrationError::unauthorized(
            "invalid orchestration token",
        ));
    }
    let grant = state.orchestration_grants.lookup(token).ok_or_else(|| {
        OrchestrationError::unauthorized("invalid or expired orchestration token")
    })?;
    let user = state
        .db
        .get_user_by_id(grant.user_id)
        .await
        .map_err(|e| {
            tracing::error!(error = %e, "orchestration user lookup failed");
            OrchestrationError::internal("internal error")
        })?
        .filter(|user| !user.disabled)
        .ok_or_else(|| OrchestrationError::unauthorized("orchestration user is unavailable"))?;
    let parent_thread = state
        .db
        .get_thread(&grant.thread_id, user.id)
        .await
        .map_err(|e| {
            tracing::error!(error = %e, "orchestration parent thread lookup failed");
            OrchestrationError::internal("internal error")
        })?
        .ok_or_else(|| {
            OrchestrationError::forbidden("orchestration grant parent thread is gone")
        })?;
    Ok(OrchestrationContext {
        state: state.clone(),
        user,
        grant,
        parent_thread,
    })
}

pub fn remote_invoker(state: &AppState) -> crate::providers::remote::OrchestrationInvoker {
    let state = state.clone();
    std::sync::Arc::new(move |token, tool, arguments| {
        let state = state.clone();
        Box::pin(async move {
            invoke(&state, &token, &tool, arguments)
                .await
                .map_err(|error| crate::providers::remote::RemoteOrchestrationError {
                    status: error.status,
                    message: error.message,
                })
        })
    })
}

impl From<String> for OrchestrationError {
    fn from(message: String) -> Self {
        OrchestrationError::bad_request(message)
    }
}

pub fn limit(value: Option<i64>, default: i64, max: i64) -> i64 {
    value.unwrap_or(default).clamp(1, max)
}

pub fn cursor_offset(cursor: Option<&str>) -> ToolResult<i64> {
    match cursor {
        None => Ok(0),
        Some("") => Ok(0),
        Some(raw) => raw
            .parse::<i64>()
            .ok()
            .filter(|v| *v >= 0)
            .ok_or_else(|| OrchestrationError::bad_request("invalid cursor")),
    }
}

pub fn next_cursor(offset: i64, len: usize, limit: i64) -> Option<String> {
    (len as i64 == limit).then(|| (offset + limit).to_string())
}

pub fn deep_link(state: &AppState, thread_id: &str) -> String {
    format!("{}/?thread={}", state.agent_base_url(), thread_id)
}

pub async fn run_snapshot_json(state: &AppState, thread_id: &str) -> Option<Value> {
    let run = state.thread_runner.get(thread_id).await?;
    serde_json::to_value(run.snapshot().await).ok()
}

pub async fn thread_status(state: &AppState, thread: &ThreadRow) -> (String, Option<String>) {
    if let Some(run) = state.thread_runner.get(&thread.id).await {
        let status = *run.status.read().await;
        if status == RunStatus::Running {
            return (
                "running".into(),
                run.current_attention().map(str::to_string),
            );
        }
        return match status {
            RunStatus::Completed => ("completed".into(), None),
            RunStatus::Failed => ("failed".into(), None),
            RunStatus::Stopped => ("stopped".into(), None),
            RunStatus::Idle | RunStatus::Running => unreachable!(),
        };
    }
    match thread.last_message_role.as_deref() {
        Some("assistant") => ("completed".into(), None),
        Some("error") => ("failed".into(), None),
        Some("user") => ("working".into(), None),
        _ => ("idle".into(), None),
    }
}

pub async fn thread_json(state: &AppState, thread: &ThreadRow) -> Value {
    let (status, attention) = thread_status(state, thread).await;
    serde_json::json!({
        "id": thread.id,
        "title": thread.title,
        "project_id": thread.project_id,
        "thread_group_id": thread.thread_group_id,
        "provider_id": thread.provider_id,
        "model": thread.model,
        "permission_mode": thread.permission_mode,
        "reasoning_effort": thread.reasoning_effort,
        "branch": thread.branch,
        "worktree_path": thread.worktree_path,
        "env_mode": thread.env_mode,
        "pinned": thread.pinned,
        "created_at": thread.created_at,
        "updated_at": thread.updated_at,
        "status": status,
        "attention": attention,
        "last_message_role": thread.last_message_role,
        "unread": thread.unread,
        "share_id": thread.share_id,
        "deep_link": deep_link(state, &thread.id),
    })
}

pub fn redacted_json(mut value: Value) -> Value {
    crate::machine_grants::redact_value(&mut value);
    crate::orchestration_grants::redact_value(&mut value);
    value
}

pub fn message_json(message: crate::db::MessageRow, include_parts: bool) -> Value {
    let mut out = MessageOut::from(message);
    if !include_parts {
        out.parts.clear();
    }
    redacted_json(serde_json::to_value(out).unwrap_or_else(|_| serde_json::json!({})))
}

pub async fn response_error(resp: axum::response::Response) -> OrchestrationError {
    let status = resp.status().as_u16();
    let bytes = axum::body::to_bytes(resp.into_body(), 64 * 1024)
        .await
        .unwrap_or_default();
    let parsed = serde_json::from_slice::<Value>(&bytes).ok();
    let message = parsed
        .as_ref()
        .and_then(|v| v.get("error"))
        .and_then(Value::as_str)
        .unwrap_or("request failed")
        .to_string();
    let code = match status {
        400 => "bad_request",
        401 => "unauthorized",
        403 => "forbidden",
        404 => "not_found",
        409 => "conflict",
        _ => "internal_error",
    };
    OrchestrationError {
        status,
        code,
        message,
    }
}

async fn audit_tool_use(
    ctx: &OrchestrationContext,
    tool: &str,
    mut arguments: Value,
    result: Result<&Value, &OrchestrationError>,
) {
    crate::machine_grants::redact_value(&mut arguments);
    crate::orchestration_grants::redact_value(&mut arguments);
    super::redaction::RedactionSet::load(&ctx.state, ctx.user.id)
        .await
        .redact_value(&mut arguments);
    mask_message_arguments(&mut arguments);
    bound_json_strings(&mut arguments, 500);
    let target_thread_id = arguments
        .get("thread_id")
        .and_then(Value::as_str)
        .map(str::to_string);
    let outcome = match result {
        Ok(value) => {
            let mut threads = Vec::new();
            collect_thread_summaries(value, &mut threads);
            let thread_ids: Vec<Value> = threads
                .iter()
                .filter_map(|thread| thread.get("id").cloned())
                .collect();
            serde_json::json!({
                "success": true,
                "thread_ids": thread_ids,
                "threads": threads,
                "task_id": value.get("task").and_then(|task| task.get("id")).or_else(|| value.get("id")),
            })
        }
        Err(error) => serde_json::json!({
            "success": false,
            "code": error.code,
            "message": error.message,
        }),
    };
    let detail = serde_json::json!({
        "actor_user_id": ctx.user.id,
        "parent_thread_id": ctx.grant.thread_id,
        "parent_run_id": ctx.grant.run_id,
        "tool": tool,
        "arguments": arguments,
        "provider_id": ctx.parent_thread.provider_id,
        "model": ctx.parent_thread.model,
        "interaction_mode": ctx.grant.interaction_mode,
        "permission_mode": ctx.grant.permission_mode,
        "tools": ctx.parent_thread.permissions,
        "target_thread_id": target_thread_id,
        "result": outcome,
    });
    let action = format!(
        "orchestration.{}",
        tool.strip_prefix("devinorium_").unwrap_or(tool)
    );
    if let Err(e) = ctx
        .state
        .db
        .audit(Some(ctx.user.id), &action, &detail, None)
        .await
    {
        tracing::warn!(error = %e, action, "failed to write orchestration audit entry");
    }
}

fn mask_message_arguments(value: &mut Value) {
    match value {
        Value::Object(map) => {
            for (key, item) in map.iter_mut() {
                if matches!(key.as_str(), "prompt" | "objective" | "text") {
                    let chars = item.as_str().map(|text| text.chars().count()).unwrap_or(0);
                    *item = serde_json::json!({"chars": chars});
                } else {
                    mask_message_arguments(item);
                }
            }
        }
        Value::Array(items) => items.iter_mut().for_each(mask_message_arguments),
        _ => {}
    }
}

fn bound_json_strings(value: &mut Value, max_chars: usize) {
    match value {
        Value::String(text) if text.chars().count() > max_chars => {
            *text = text.chars().take(max_chars).collect::<String>() + "…";
        }
        Value::Array(items) => items
            .iter_mut()
            .for_each(|item| bound_json_strings(item, max_chars)),
        Value::Object(map) => map
            .values_mut()
            .for_each(|item| bound_json_strings(item, max_chars)),
        _ => {}
    }
}

fn collect_thread_summaries(value: &Value, out: &mut Vec<Value>) {
    match value {
        Value::Object(map) => {
            if map.get("id").and_then(Value::as_str).is_some()
                && map.get("provider_id").is_some()
                && map.get("title").is_some()
            {
                let id = map.get("id").and_then(Value::as_str).unwrap_or_default();
                if !out
                    .iter()
                    .any(|existing| existing.get("id").and_then(Value::as_str) == Some(id))
                {
                    out.push(serde_json::json!({
                        "id": id,
                        "provider_id": map.get("provider_id"),
                        "model": map.get("model"),
                        "permission_mode": map.get("permission_mode"),
                    }));
                }
            }
            map.values()
                .for_each(|value| collect_thread_summaries(value, out));
        }
        Value::Array(items) => items
            .iter()
            .for_each(|value| collect_thread_summaries(value, out)),
        _ => {}
    }
}

pub fn timeout_ms(value: Option<u64>) -> u64 {
    value.unwrap_or(30_000).clamp(1, 300_000)
}
