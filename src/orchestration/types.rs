use serde::Deserialize;
use serde_json::Value;

#[derive(Debug, Deserialize)]
pub struct OrchestrationCall {
    pub tool: String,
    #[serde(default)]
    pub arguments: Value,
}

#[derive(Debug, Deserialize)]
pub struct CapabilitiesArgs {
    pub provider_id: Option<String>,
    #[serde(default)]
    pub include_disabled: bool,
}

#[derive(Debug, Deserialize)]
pub struct ProjectListArgs {
    pub query: Option<String>,
    pub limit: Option<i64>,
    pub cursor: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct ProjectGetArgs {
    pub project_id: Option<i64>,
    pub name: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct ThreadListArgs {
    pub project_id: Option<i64>,
    pub provider_id: Option<String>,
    pub status: Option<String>,
    pub title_contains: Option<String>,
    pub updated_since: Option<String>,
    pub limit: Option<i64>,
    pub cursor: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct ThreadSearchArgs {
    pub query: String,
    pub project_id: Option<i64>,
    pub limit: Option<i64>,
    pub cursor: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct ThreadReadArgs {
    pub thread_id: String,
    pub before_message_id: Option<i64>,
    pub after_message_id: Option<i64>,
    pub limit: Option<i64>,
    #[serde(default)]
    pub include_parts: bool,
}

#[derive(Debug, Deserialize)]
pub struct ThreadLaunchArgs {
    pub project_id: Option<i64>,
    pub prompt: String,
    pub title: Option<String>,
    pub provider_id: Option<String>,
    pub model: Option<String>,
    pub reasoning_effort: Option<String>,
    pub permission_mode: Option<String>,
    pub interaction_mode: Option<String>,
    pub branch: Option<String>,
    pub worktree_path: Option<String>,
    pub wait: Option<bool>,
    pub timeout_ms: Option<u64>,
    pub idempotency_key: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct ThreadCreateBatchArgs {
    pub threads: Vec<ThreadLaunchArgs>,
    pub wait: Option<bool>,
    pub timeout_ms: Option<u64>,
    pub idempotency_key: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct ThreadSendArgs {
    pub thread_id: String,
    pub prompt: String,
    pub interaction_mode: Option<String>,
    pub wait: Option<bool>,
    pub timeout_ms: Option<u64>,
    pub client_message_id: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct ThreadWaitArgs {
    pub thread_id: String,
    pub timeout_ms: Option<u64>,
}

#[derive(Debug, Deserialize)]
pub struct ThreadStopArgs {
    pub thread_id: String,
    pub timeout_ms: Option<u64>,
}

#[derive(Debug, Deserialize)]
pub struct UsageSummaryArgs {
    pub since_day: Option<String>,
    pub tz_offset_minutes: Option<i64>,
    pub project_id: Option<i64>,
    pub thread_id: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct UsageThreadArgs {
    pub thread_id: String,
}

#[derive(Debug, Deserialize)]
pub struct DelegateTaskArgs {
    pub objective: String,
    pub role: Option<String>,
    pub checkout: Option<String>,
    pub project_id: Option<i64>,
    pub title: Option<String>,
    pub provider_id: Option<String>,
    pub model: Option<String>,
    pub reasoning_effort: Option<String>,
    pub permission_mode: Option<String>,
    pub interaction_mode: Option<String>,
    pub mode: Option<String>,
    pub timeout_ms: Option<u64>,
    pub idempotency_key: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct TaskListArgs {
    pub parent_thread_id: Option<String>,
    pub status: Option<String>,
    pub limit: Option<i64>,
    pub cursor: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct BrowserOpenTabArgs {
    pub url: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct BrowserCloseTabArgs {
    pub tab_id: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct TaskArgs {
    pub task_id: String,
}

pub fn parse_args<T: for<'de> Deserialize<'de>>(value: Value) -> Result<T, String> {
    serde_json::from_value(value).map_err(|e| format!("invalid arguments: {e}"))
}
