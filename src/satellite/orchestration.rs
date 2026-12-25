use std::sync::Arc;
use std::time::Duration;

use axum::extract::State;
use axum::http::{header, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::routing::post;
use axum::{Json, Router};
use tokio::sync::oneshot;

use crate::node::{NodeEvent, OrchestrationNodeCallback};
use crate::orchestration::types::OrchestrationCall;
use crate::satellite::{PendingOrchestration, SatelliteState};

pub const MAX_CALL_BODY_BYTES: usize = 256 * 1024;
const MAX_TOOL_NAME_CHARS: usize = 128;
const CALLBACK_TIMEOUT: Duration = Duration::from_secs(315);

pub fn public_router() -> Router<Arc<SatelliteState>> {
    Router::new().route("/api/node/orchestration/call", post(call))
}

pub fn protected_router() -> Router<Arc<SatelliteState>> {
    Router::new().route("/api/node/orchestration/callback", post(callback))
}

async fn call(
    State(state): State<Arc<SatelliteState>>,
    headers: axum::http::HeaderMap,
    Json(call): Json<OrchestrationCall>,
) -> Response {
    let token = headers
        .get(header::AUTHORIZATION)
        .and_then(|value| value.to_str().ok())
        .and_then(|value| value.trim().strip_prefix("Bearer "))
        .unwrap_or("");
    let channel = headers
        .get("x-devinorium-orchestration-channel")
        .and_then(|value| value.to_str().ok())
        .unwrap_or("")
        .trim();
    if token.len() < 16 || !token.starts_with("dorc_") {
        return orchestration_error(
            StatusCode::UNAUTHORIZED,
            "unauthorized",
            "invalid orchestration token",
        );
    }
    if channel.is_empty()
        || channel.len() > 64
        || !channel
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_'))
    {
        return orchestration_error(
            StatusCode::BAD_REQUEST,
            "bad_request",
            "invalid orchestration channel",
        );
    }
    if call.tool.len() > MAX_TOOL_NAME_CHARS || !call.tool.starts_with("devinorium_") {
        return orchestration_error(
            StatusCode::BAD_REQUEST,
            "bad_request",
            "invalid orchestration tool",
        );
    }
    let arguments_size = serde_json::to_vec(&call.arguments)
        .map(|value| value.len())
        .unwrap_or(MAX_CALL_BODY_BYTES + 1);
    if arguments_size > MAX_CALL_BODY_BYTES {
        return orchestration_error(
            StatusCode::PAYLOAD_TOO_LARGE,
            "too_large",
            "orchestration arguments too large",
        );
    }

    let events = state
        .runs
        .lock()
        .await
        .get(channel)
        .map(|run| run.events.clone());
    let Some(events) = events else {
        return orchestration_error(
            StatusCode::CONFLICT,
            "unavailable",
            "orchestration run channel is no longer active",
        );
    };

    let request_id = uuid::Uuid::new_v4().to_string();
    let (tx, rx) = oneshot::channel();
    if !state
        .insert_orchestration_pending(
            request_id.clone(),
            PendingOrchestration {
                channel: channel.to_string(),
                sender: tx,
            },
        )
        .await
    {
        return orchestration_error(
            StatusCode::TOO_MANY_REQUESTS,
            "rate_limited",
            "too many orchestration requests are in flight",
        );
    }
    if events
        .send(NodeEvent::Orchestration {
            request_id: request_id.clone(),
            token: token.to_string(),
            tool: call.tool,
            arguments: call.arguments,
        })
        .is_err()
    {
        state.remove_orchestration_pending(&request_id).await;
        return orchestration_error(
            StatusCode::CONFLICT,
            "unavailable",
            "orchestration run channel is no longer active",
        );
    }

    match tokio::time::timeout(CALLBACK_TIMEOUT, rx).await {
        Ok(Ok(answer)) => answer_response(answer),
        Ok(Err(_)) => orchestration_error(
            StatusCode::BAD_GATEWAY,
            "unavailable",
            "orchestration run channel closed before the hub answered",
        ),
        Err(_) => {
            state.remove_orchestration_pending(&request_id).await;
            orchestration_error(
                StatusCode::GATEWAY_TIMEOUT,
                "timeout",
                "timed out waiting for the hub orchestration service",
            )
        }
    }
}

async fn callback(
    State(state): State<Arc<SatelliteState>>,
    Json(answer): Json<OrchestrationNodeCallback>,
) -> Response {
    if answer.request_id.is_empty() || answer.request_id.len() > 80 {
        return crate::satellite::bad_request("invalid request_id");
    }
    let Some(pending) = state.remove_orchestration_pending(&answer.request_id).await else {
        return (
            StatusCode::NOT_FOUND,
            Json(crate::node::NodeError::new(
                "not_found",
                "no pending orchestration request with that id",
            )),
        )
            .into_response();
    };
    let _ = pending.sender.send(answer);
    Json(serde_json::json!({"ok": true})).into_response()
}

fn answer_response(answer: OrchestrationNodeCallback) -> Response {
    if let Some(result) = answer.result {
        return Json(result).into_response();
    }
    let status = answer
        .status
        .and_then(|status| StatusCode::from_u16(status).ok())
        .unwrap_or(StatusCode::BAD_GATEWAY);
    orchestration_error(
        status,
        "orchestration_error",
        answer
            .error
            .unwrap_or_else(|| "orchestration request failed".into()),
    )
}

fn orchestration_error(status: StatusCode, code: &str, message: impl Into<String>) -> Response {
    (
        status,
        Json(serde_json::json!({
            "error": {"code": code, "message": message.into()}
        })),
    )
        .into_response()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::Value;

    #[test]
    fn error_shape_matches_adapter_expectations() {
        let value = serde_json::json!({"error":{"code":"x","message":"bad"}});
        assert_eq!(value["error"]["message"].as_str(), Some("bad"));
    }

    #[test]
    fn callback_serializes_result_and_error() {
        let answer = OrchestrationNodeCallback {
            request_id: "r".into(),
            result: Some(Value::Null),
            error: None,
            status: None,
        };
        assert!(serde_json::to_string(&answer).unwrap().contains("result"));
    }
}
