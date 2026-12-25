//! Thread sharing endpoints.
//!
//! `POST` publishes a point-in-time snapshot of the thread's transcript at a
//! public `/shared/<id>` URL; `DELETE` revokes it. Re-sharing refreshes the
//! snapshot in place so the link stays stable — matching how `/share` and
//! `/unshare` behave in the provider CLIs that offer them (OpenCode,
//! Devin CLI).

use axum::extract::{Path, State};
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::Json;
use uuid::Uuid;

use crate::api::map_err_internal;
use crate::auth::session::CurrentUser;
use crate::db::thread_shares::SharedMessage;
use crate::db::ThreadRow;
use crate::AppState;

use super::{MessageOut, ThreadOut};

fn redact_tokens(text: &str) -> String {
    crate::orchestration_grants::redact_tokens(&crate::machine_grants::redact_tokens(text))
}

fn redact_value(value: &mut serde_json::Value) {
    crate::machine_grants::redact_value(value);
    crate::orchestration_grants::redact_value(value);
}

/// Build the frozen transcript stored with a share. Machine-grant tokens
/// are scrubbed: the public page must never publish a live credential,
/// even one that expires.
fn snapshot_messages(rows: Vec<crate::db::MessageRow>) -> Vec<SharedMessage> {
    rows.into_iter()
        .map(|row| {
            let out = MessageOut::with_thinking(row);
            SharedMessage {
                role: out.role,
                content: redact_tokens(&out.content),
                thinking: out.thinking.map(|t| redact_tokens(&t)),
                parts: out
                    .parts
                    .into_iter()
                    .filter_map(redact_part)
                    .collect::<Vec<_>>(),
                attachments: {
                    let mut a = out.attachments;
                    redact_value(&mut a);
                    a
                },
                model: out.model,
                truncated: out.truncated,
                created_at: out.created_at,
            }
        })
        .collect()
}

/// Scrub grant tokens out of a transcript part by round-tripping through
/// JSON, so every current and future string field is covered. A part that
/// cannot be faithfully rebuilt is dropped rather than risk leaking a
/// live token.
fn redact_part(part: crate::providers::MessagePart) -> Option<crate::providers::MessagePart> {
    let mut v = serde_json::to_value(&part).ok()?;
    redact_value(&mut v);
    match serde_json::from_value(v) {
        Ok(p) => Some(p),
        Err(e) => {
            tracing::warn!("share snapshot dropped a message part it could not rebuild: {e}");
            None
        }
    }
}

async fn owned_thread(
    state: &AppState,
    id: &str,
    user_id: i64,
) -> Result<Option<ThreadRow>, Box<Response>> {
    state
        .db
        .get_thread(id, user_id)
        .await
        .map_err(|e| Box::new(map_err_internal(e).into_response()))
}

pub(super) async fn share(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
) -> Response {
    let thread = match owned_thread(&state, &id, user.id).await {
        Ok(Some(t)) => t,
        Ok(None) => {
            return (
                StatusCode::NOT_FOUND,
                Json(crate::api::ApiError::new("not found")),
            )
                .into_response();
        }
        Err(resp) => return *resp,
    };

    let rows = match state.db.list_messages(&id).await {
        Ok(rows) => rows,
        Err(e) => return map_err_internal(e).into_response(),
    };
    let snapshot = match serde_json::to_string(&snapshot_messages(rows)) {
        Ok(s) => s,
        Err(e) => return map_err_internal(e).into_response(),
    };

    // Reuse the live share's id on a re-share; only mint a new one for a
    // first publish so existing links keep working.
    let share_id = match state.db.share_id_for_thread(&id).await {
        Ok(existing) => existing.unwrap_or_else(|| format!("sh-{}", Uuid::new_v4().simple())),
        Err(e) => return map_err_internal(e).into_response(),
    };

    if let Err(e) = state
        .db
        .upsert_thread_share(
            &share_id,
            &id,
            user.id,
            &redact_tokens(&thread.title),
            &thread.provider_id,
            &snapshot,
        )
        .await
    {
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

pub(super) async fn unshare(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
) -> Response {
    match owned_thread(&state, &id, user.id).await {
        Ok(Some(_)) => {}
        Ok(None) => {
            return (
                StatusCode::NOT_FOUND,
                Json(crate::api::ApiError::new("not found")),
            )
                .into_response();
        }
        Err(resp) => return *resp,
    }

    if let Err(e) = state.db.delete_thread_share(&id, user.id).await {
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

#[cfg(test)]
mod tests {
    use super::snapshot_messages;
    use crate::db::MessageRow;
    use crate::providers::{MessagePart, ToolCallEvent};

    #[test]
    fn snapshot_keeps_renderable_fields_only() {
        let row = MessageRow {
            id: 7,
            thread_id: "th".into(),
            role: "assistant".into(),
            content: "hello".into(),
            thinking: Some("hmm".into()),
            parts: None,
            attachments: "[]".into(),
            model: "m".into(),
            client_message_id: Some("secret-client-id".into()),
            created_at: "2024-01-01T00:00:00Z".into(),
            turn_id: 3,
            seq: 9,
            content_length: 5,
            parts_length: None,
        };
        let msgs = snapshot_messages(vec![row]);
        assert_eq!(msgs.len(), 1);
        let json = serde_json::to_value(&msgs[0]).unwrap();
        assert_eq!(json["role"], "assistant");
        assert_eq!(json["content"], "hello");
        assert!(json.get("client_message_id").is_none());
        assert!(json.get("thread_id").is_none());
        assert!(json.get("seq").is_none());
    }

    #[test]
    fn snapshot_scrubs_machine_grant_tokens() {
        let token = format!("mc_{}", "ab12".repeat(16));
        let row = MessageRow {
            id: 1,
            thread_id: "th".into(),
            role: "assistant".into(),
            content: String::new(),
            thinking: None,
            parts: Some(
                serde_json::to_string(&[MessagePart::tool_call(ToolCallEvent {
                    id: "t1".into(),
                    title: "Run".into(),
                    kind: "shell".into(),
                    status: "completed".into(),
                    command: Some(format!("curl -H 'Authorization: Bearer {token}' http://x")),
                    output: Some(format!("used {token}")),
                    output_delta: None,
                    output_truncated: false,
                    output_preview: None,
                    changed_files: vec![],
                    diffs: vec![],
                })])
                .unwrap(),
            ),
            attachments: "[]".into(),
            model: "m".into(),
            client_message_id: None,
            created_at: "2024-01-01T00:00:00Z".into(),
            turn_id: 1,
            seq: 1,
            content_length: 0,
            parts_length: None,
        };
        let msgs = snapshot_messages(vec![row]);
        let json = serde_json::to_string(&msgs).unwrap();
        assert!(!json.contains(&token), "snapshot leaked grant token");
        assert!(json.contains("mc_[redacted]"));
    }
}
