//! Thread + chat API routes.
//!
//! A thread maps to a devin-cli session. The first `send` starts the session
//! (`provider.start`); subsequent sends continue it (`provider.send`). Every
//! user message and assistant reply is persisted in the `messages` table.

pub(crate) mod context;
pub(crate) mod context_refs;
pub(crate) mod git_refs;
pub(crate) mod machine_refs;
pub(crate) mod permissions;
pub(crate) mod persistence;
pub(crate) mod plan;
pub(crate) mod rate_limit;
pub(crate) mod resend;
pub(crate) mod routes;
pub(crate) mod runs;
pub(crate) mod send;
pub(crate) mod share;
pub(crate) mod skills;
pub(crate) mod stream;
pub(crate) mod thread_refs;
pub(crate) mod worktree;

use axum::routing::{get, post, Router};
use serde::{Deserialize, Serialize};

use crate::db::messages::{MESSAGE_CHAR_BUDGET, MESSAGE_PARTS_BUDGET};
use crate::db::{MessageRow, ThreadRow};
use crate::git::LinkedMergeRequest;
use crate::providers::{collect_text, collect_thinking, MessagePart};
use crate::AppState;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/api/threads", get(routes::list).post(routes::create))
        .route("/api/threads/runs", get(runs::list_runs))
        .route("/api/threads/runs/events", get(runs::runs_events))
        .route(
            "/api/threads/{id}",
            get(routes::get_one)
                .patch(routes::rename)
                .delete(routes::delete),
        )
        .route("/api/threads/{id}/pin", post(routes::pin))
        .route(
            "/api/threads/{id}/worktree",
            axum::routing::delete(routes::delete_worktree),
        )
        .route(
            "/api/threads/{id}/share",
            post(share::share).delete(share::unshare),
        )
        .route("/api/threads/{id}/viewed", post(routes::mark_viewed))
        .route("/api/threads/{id}/context", get(context::get_context))
        .route(
            "/api/threads/{id}/context/reset",
            post(context::reset_context),
        )
        .route("/api/threads/{id}/messages", get(routes::list_messages))
        .route(
            "/api/threads/{id}/messages/stream",
            get(stream::message_stream),
        )
        .route(
            "/api/threads/{id}/messages/{message_id}",
            get(routes::get_message),
        )
        .route(
            "/api/threads/{id}/messages/{message_id}/full",
            get(routes::get_message_full),
        )
        .route(
            "/api/threads/{id}/messages/{message_id}/attachments/{idx}",
            get(routes::get_message_attachment),
        )
        .route("/api/threads/{id}/run", get(runs::get_run))
        .route("/api/threads/{id}/stop", post(runs::stop))
        .route("/api/threads/{id}/events", get(runs::events))
        .route(
            "/api/threads/{id}/permission/{request_id}",
            post(permissions::respond_permission),
        )
        .route(
            "/api/threads/{id}/ask/{request_id}",
            post(permissions::respond_ask),
        )
        .route("/api/threads/{id}/project", get(plan::get_project_path))
        .route("/api/threads/{id}/plan", get(plan::get_plan))
        .route("/api/threads/{id}/skills", get(skills::list_skills))
}

/// Send and resend routes, kept apart from [`router`] so the app can exempt
/// them from the generic request body cap. Message bodies are unbounded:
/// pasting a huge log or document should just work.
pub fn send_router() -> Router<AppState> {
    Router::new()
        .route(
            "/api/threads/{id}/messages/{message_id}/resend",
            post(resend::resend),
        )
        .route("/api/threads/{id}/send/stream", post(send::send_stream))
}

#[derive(Debug, Clone, Serialize)]
pub struct ThreadOrchestrationOut {
    pub parent_thread_id: String,
    pub relationship_type: String,
    pub status: String,
    pub result_delivery_state: String,
}

#[derive(Debug, Serialize)]
pub struct ThreadOut {
    pub id: String,
    pub title: String,
    pub project_id: i64,
    pub thread_group_id: Option<i64>,
    pub devin_session_id: Option<String>,
    pub provider_id: String,
    pub model: String,
    pub permission_mode: String,
    pub reasoning_effort: String,
    pub permissions: Option<String>,
    pub branch: Option<String>,
    pub worktree_path: Option<String>,
    pub worktree_state: String,
    pub worktree_deleted_at: Option<String>,
    pub worktree_cleanup_warning: Option<String>,
    pub env_mode: String,
    pub isolation: String,
    pub workspace_state: String,
    pub node_id: Option<String>,
    pub pinned: bool,
    pub created_at: String,
    pub updated_at: String,
    pub linked_mr: Option<LinkedMergeRequest>,
    /// The thread's output token cap; `None` means the model default.
    pub max_output_tokens: Option<u64>,
    /// Role of the newest persisted message. The sidebar uses it to show a
    /// status tag for threads that have no live run event to go by.
    pub last_message_role: Option<String>,
    /// True while the thread holds a result the user has not opened yet.
    /// The sidebar shows the "done" tag only for unread threads, so opening
    /// one clears the badge until new output arrives.
    pub unread: bool,
    /// Public share id when the thread is published at `/shared/<id>`.
    pub share_id: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub orchestration: Option<ThreadOrchestrationOut>,
}

impl From<ThreadRow> for ThreadOut {
    fn from(t: ThreadRow) -> Self {
        let linked_mr = t
            .linked_mr
            .and_then(|s| serde_json::from_str::<LinkedMergeRequest>(&s).ok());
        Self {
            id: t.id,
            title: t.title,
            project_id: t.project_id.unwrap_or(0),
            thread_group_id: t.thread_group_id,
            devin_session_id: t.devin_session_id,
            provider_id: t.provider_id,
            model: t.model,
            permission_mode: t.permission_mode,
            reasoning_effort: t.reasoning_effort,
            permissions: t.permissions,
            branch: t.branch,
            worktree_path: t.worktree_path,
            worktree_state: t.worktree_state,
            worktree_deleted_at: t.worktree_deleted_at,
            worktree_cleanup_warning: t.worktree_cleanup_warning,
            env_mode: t.env_mode,
            isolation: t.isolation,
            workspace_state: t.workspace_state,
            node_id: t.node_id,
            pinned: t.pinned,
            created_at: t.created_at,
            updated_at: t.updated_at,
            linked_mr,
            max_output_tokens: t.max_output_tokens.and_then(|v| u64::try_from(v).ok()),
            last_message_role: t.last_message_role,
            unread: t.unread,
            share_id: t.share_id,
            orchestration: None,
        }
    }
}

#[derive(Debug, Serialize)]
pub struct MessageOut {
    pub id: i64,
    pub role: String,
    pub content: String,
    pub thinking: Option<String>,
    pub parts: Vec<MessagePart>,
    pub attachments: serde_json::Value,
    pub model: String,
    pub client_message_id: Option<String>,
    pub created_at: String,
    pub turn_id: i64,
    pub seq: i64,
    pub truncated: bool,
    pub total_chars: Option<usize>,
    pub truncated_at: Option<usize>,
}

impl MessageOut {
    pub fn with_thinking(m: MessageRow) -> Self {
        Self::from_row(m, true)
    }

    fn from_row(m: MessageRow, include_thinking: bool) -> Self {
        let mut attachments: serde_json::Value =
            serde_json::from_str(&m.attachments).unwrap_or(serde_json::json!([]));
        crate::orchestration_grants::redact_value(&mut attachments);

        let content_truncated = m.content_length > MESSAGE_CHAR_BUDGET;

        let parts: Vec<MessagePart> = m
            .parts
            .as_deref()
            .and_then(|s| serde_json::from_str::<Vec<MessagePart>>(s).ok())
            .unwrap_or_default()
            .into_iter()
            .filter(|p| {
                (!content_truncated || matches!(p, MessagePart::ToolCall { .. }))
                    && (include_thinking || !matches!(p, MessagePart::Thinking { .. }))
            })
            .map(redact_orchestration_part)
            .collect();

        let (content, thinking) = if content_truncated || parts.is_empty() {
            (
                m.content.clone(),
                m.thinking.clone().filter(|s| !s.is_empty()),
            )
        } else {
            let content = collect_text(&parts);
            let thinking = collect_thinking(&parts);
            let thinking = (!thinking.is_empty()).then_some(thinking);
            (content, thinking)
        };
        let thinking = thinking
            .filter(|_| include_thinking)
            .map(|text| crate::orchestration_grants::redact_tokens(&text));
        let content = crate::orchestration_grants::redact_tokens(&content);

        let content_chars = content.chars().count() as i64;
        let truncated = content_chars < m.content_length
            || (m.parts.is_none() && m.parts_length.is_some_and(|l| l > MESSAGE_PARTS_BUDGET));
        let (total_chars, truncated_at) = if truncated {
            let total = (m.content_length + m.parts_length.unwrap_or(0)) as usize;
            (Some(total), Some(content_chars as usize))
        } else {
            (None, None)
        };

        Self {
            id: m.id,
            role: m.role,
            content,
            thinking,
            parts,
            attachments,
            model: m.model,
            client_message_id: m.client_message_id,
            created_at: m.created_at,
            turn_id: m.turn_id,
            seq: m.seq,
            truncated,
            total_chars,
            truncated_at,
        }
    }
}

fn redact_orchestration_part(part: MessagePart) -> MessagePart {
    let Ok(mut value) = serde_json::to_value(&part) else {
        return part;
    };
    crate::orchestration_grants::redact_value(&mut value);
    serde_json::from_value(value).unwrap_or(part)
}

impl From<MessageRow> for MessageOut {
    fn from(m: MessageRow) -> Self {
        Self::from_row(m, false)
    }
}

#[derive(Debug, Deserialize)]
pub struct CreateThread {
    pub project_id: i64,
    pub title: Option<String>,
    pub thread_group_id: Option<i64>,
    /// Provider the thread runs on. Defaults to the user's configured provider.
    pub provider: Option<String>,
    pub model: Option<String>,
    pub permission_mode: Option<String>,
    pub reasoning_effort: Option<String>,
    pub permissions: Option<String>,
    pub branch: Option<String>,
    pub worktree_path: Option<String>,
    /// Accepted for older clients. The server derives env mode from the project.
    pub env_mode: Option<String>,
    /// `local` pins this server, a node id pins a paired machine, absent follows the project.
    pub node_id: Option<String>,
    /// `host` or `isolated`. Absent follows the user's default when the feature is on.
    pub isolation: Option<String>,
}

#[derive(Debug, Deserialize)]
#[serde(default)]
pub struct GetThread {
    pub include_messages: Option<String>,
    pub limit: Option<i64>,
    pub turn_limit: Option<i64>,
    pub before_cursor: Option<String>,
}

impl Default for GetThread {
    fn default() -> Self {
        Self {
            include_messages: None,
            limit: Some(50),
            turn_limit: None,
            before_cursor: None,
        }
    }
}

#[derive(Debug, Deserialize)]
#[serde(default)]
pub struct ListMessages {
    pub before_id: Option<i64>,
    pub after_id: Option<i64>,
    pub limit: Option<i64>,
    pub turn_limit: Option<i64>,
    pub before_cursor: Option<String>,
}

impl Default for ListMessages {
    fn default() -> Self {
        Self {
            before_id: None,
            after_id: None,
            limit: Some(50),
            turn_limit: None,
            before_cursor: None,
        }
    }
}

#[derive(Debug, Deserialize)]
#[serde(default)]
pub struct MessageChunkQuery {
    pub offset: Option<i64>,
    pub limit: Option<i64>,
}

impl Default for MessageChunkQuery {
    fn default() -> Self {
        Self {
            offset: Some(0),
            limit: Some(crate::db::messages::MESSAGE_CHAR_BUDGET),
        }
    }
}

#[derive(Debug, Deserialize)]
pub struct PinThread {
    pub pinned: bool,
}

#[derive(Debug, Deserialize)]
pub struct UpdateThread {
    pub title: Option<String>,
    /// Distinguish between:
    ///   - field absent: don't change group
    ///   - field null: ungroup (set thread_group_id to NULL)
    ///   - field is a number: move to that group
    #[serde(default, deserialize_with = "deserialize_optional_field")]
    pub thread_group_id: Option<Option<i64>>,
    /// Move the thread to another provider. Only allowed before the thread
    /// has started a provider session.
    pub provider: Option<String>,
    pub model: Option<String>,
    pub permission_mode: Option<String>,
    /// Reasoning effort the provider should use. Empty string clears it.
    pub reasoning_effort: Option<String>,
    /// Distinguish between:
    ///   - field absent: don't change permissions
    ///   - field null: clear permissions
    ///   - field string: set permissions
    #[serde(default, deserialize_with = "deserialize_optional_string")]
    pub permissions: Option<Option<String>>,
    /// Distinguish between absent and null for optional Git context.
    #[serde(default, deserialize_with = "deserialize_optional_string")]
    pub branch: Option<Option<String>>,
    #[serde(default, deserialize_with = "deserialize_optional_string")]
    pub worktree_path: Option<Option<String>>,
    /// Accepted for older clients. The server derives env mode from the project.
    pub env_mode: Option<String>,
    /// Distinguish between absent, null (clear), and a string (set URL).
    #[serde(default, deserialize_with = "deserialize_optional_string")]
    pub linked_mr: Option<Option<String>>,
    /// Distinguish between:
    ///   - field absent: don't change the output cap
    ///   - field null: clear the override
    ///   - field is a number: set the output token cap
    #[serde(default, deserialize_with = "deserialize_optional_field")]
    pub max_output_tokens: Option<Option<i64>>,
    /// Absent leaves the machine unchanged, null follows the project machine,
    /// `local` pins this server, and a node id pins a paired machine.
    #[serde(default, deserialize_with = "deserialize_optional_string")]
    pub node_id: Option<Option<String>>,
    pub isolation: Option<String>,
}

/// Custom deserializer that maps `null` -> `Some(None)` and a number -> `Some(Some(n))`.
/// With `#[serde(default)]`, an absent field -> `None` (outer).
fn deserialize_optional_field<'de, D>(deserializer: D) -> Result<Option<Option<i64>>, D::Error>
where
    D: serde::Deserializer<'de>,
{
    let opt = Option::<i64>::deserialize(deserializer)?;
    Ok(Some(opt))
}

fn deserialize_optional_string<'de, D>(deserializer: D) -> Result<Option<Option<String>>, D::Error>
where
    D: serde::Deserializer<'de>,
{
    let opt = Option::<String>::deserialize(deserializer)?;
    Ok(Some(opt))
}

#[cfg(test)]
mod tests {
    use super::{MessageOut, ThreadOut};
    use crate::db::{MessageRow, ThreadRow};
    use crate::providers::MessagePart;

    #[test]
    fn thread_out_preserves_thread_fields() {
        let row = ThreadRow {
            id: "th-1".into(),
            user_id: 1,
            title: "My thread".into(),
            devin_session_id: None,
            provider_id: "devin-cli".into(),
            model: "glm-5-2".into(),
            permission_mode: "normal".into(),
            reasoning_effort: "".into(),
            permissions: None,
            created_at: "2024-01-01T00:00:00Z".into(),
            updated_at: "2024-01-01T00:00:00Z".into(),
            thread_group_id: None,
            project_id: Some(7),
            branch: None,
            worktree_path: None,
            worktree_state: "active".into(),
            worktree_deleted_at: None,
            worktree_merged_at: None,
            worktree_cleanup_warning: None,
            last_activity_at: "2024-01-01T00:00:00Z".into(),
            env_mode: "local".into(),
            isolation: "host".into(),
            workspace_state: "absent".into(),
            pinned: true,
            title_user_set: true,
            linked_mr: None,
            node_id: None,
            mirror_path: None,
            viewed_message_id: 0,
            max_output_tokens: None,
            context_cleared_seq: 0,
            last_message_role: Some("assistant".into()),
            unread: true,
            share_id: None,
        };
        let out = ThreadOut::from(row);
        assert_eq!(out.id, "th-1");
        assert_eq!(out.title, "My thread");
        assert_eq!(out.project_id, 7);
        assert!(out.pinned);
    }

    #[test]
    fn message_out_omits_thinking_for_clients() {
        let row = message_row_with_thinking();
        let out = MessageOut::from(row);
        assert_eq!(out.content, "hello world");
        assert_eq!(out.thinking, None);
        assert_eq!(out.parts.len(), 2);
        assert!(out
            .parts
            .iter()
            .all(|p| !matches!(p, MessagePart::Thinking { .. })));
    }

    #[test]
    fn message_out_with_thinking_preserves_reasoning_parts() {
        let row = message_row_with_thinking();
        let out = MessageOut::with_thinking(row);
        assert_eq!(out.content, "hello world");
        assert_eq!(out.thinking, Some("hmm".into()));
        assert_eq!(out.parts.len(), 3);
    }

    fn message_row_with_thinking() -> MessageRow {
        let parts_json = serde_json::to_string(&[
            MessagePart::text("hello "),
            MessagePart::thinking("hmm"),
            MessagePart::text("world"),
        ])
        .unwrap();
        MessageRow {
            id: 1,
            thread_id: "th-1".into(),
            role: "assistant".into(),
            content: "ignored".into(),
            thinking: Some("ignored".into()),
            parts: Some(parts_json.clone()),
            attachments: "[]".into(),
            model: "glm-5-2".into(),
            client_message_id: None,
            created_at: "2024-01-01T00:00:00Z".into(),
            turn_id: 1,
            seq: 1,
            content_length: 7,
            parts_length: Some(parts_json.len() as i64),
        }
    }

    #[test]
    fn message_out_redacts_orchestration_tokens() {
        let token = format!("dorc_{}", "a".repeat(64));
        let mut row = message_row_with_thinking();
        row.content = format!("token {token}");
        row.thinking = Some(format!("thinking {token}"));
        row.parts =
            Some(serde_json::to_string(&[MessagePart::text(format!("token {token}"))]).unwrap());
        row.attachments = serde_json::json!([{"name": token}]).to_string();
        let out = MessageOut::with_thinking(row);
        let json = serde_json::to_value(out).unwrap();
        assert!(!json.to_string().contains(&token));
        assert!(json.to_string().contains("dorc_[redacted]"));
    }

    #[test]
    fn message_out_serializes_client_message_id() {
        let row = MessageRow {
            id: 1,
            thread_id: "th-1".into(),
            role: "user".into(),
            content: "hello".into(),
            thinking: None,
            parts: None,
            attachments: "[]".into(),
            model: "glm-5-2".into(),
            client_message_id: Some("cm-123".into()),
            created_at: "2024-01-01T00:00:00Z".into(),
            turn_id: 1,
            seq: 1,
            content_length: 5,
            parts_length: None,
        };
        let out = MessageOut::from(row);
        let json = serde_json::to_value(out).unwrap();
        assert_eq!(json["client_message_id"], "cm-123");
    }
}
