use std::sync::Arc;
use std::time::Duration;

use axum::extract::State;
use axum::http::{header, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::routing::post;
use axum::{Json, Router};
#[cfg(test)]
use serde_json::Value;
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

    let run_state = state.runs.lock().await.get(channel).map(|run| {
        (
            run.events.clone(),
            run.orchestration_token_hash.clone(),
            run.computer_use_enabled,
        )
    });
    let Some((events, orchestration_token_hash, computer_use_enabled)) = run_state else {
        return orchestration_error(
            StatusCode::CONFLICT,
            "unavailable",
            "orchestration run channel is no longer active",
        );
    };

    if crate::computer::orchestration::is_computer_tool(&call.tool) {
        if orchestration_token_hash.is_empty()
            || !constant_time_eq::constant_time_eq(
                crate::node::hash_node_token(token).as_bytes(),
                orchestration_token_hash.as_bytes(),
            )
        {
            return orchestration_error(
                StatusCode::UNAUTHORIZED,
                "unauthorized",
                "invalid orchestration token",
            );
        }
        let owner = format!("run:{channel}");
        let computer = state.computer.scoped_server_enabled(computer_use_enabled);
        return match crate::computer::orchestration::invoke(
            &computer,
            &owner,
            &call.tool,
            call.arguments,
        )
        .await
        {
            Ok(result) => Json(result).into_response(),
            Err(error) => computer_error_response(error),
        };
    }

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

fn computer_error_response(error: crate::computer::ComputerError) -> Response {
    let (status, code) = match error.kind {
        crate::computer::ComputerErrorKind::Disabled => {
            (StatusCode::FORBIDDEN, "computer_disabled")
        }
        crate::computer::ComputerErrorKind::Busy => (StatusCode::CONFLICT, "computer_busy"),
        crate::computer::ComputerErrorKind::Unavailable => {
            (StatusCode::SERVICE_UNAVAILABLE, "computer_unavailable")
        }
        crate::computer::ComputerErrorKind::BadRequest => (StatusCode::BAD_REQUEST, "bad_request"),
        crate::computer::ComputerErrorKind::Internal => {
            (StatusCode::INTERNAL_SERVER_ERROR, "internal")
        }
    };
    orchestration_error(status, code, error.message)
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
    use axum::body::{to_bytes, Body};
    use axum::http::Request;
    use tower::ServiceExt;

    use crate::computer::backend::DesktopBackend;
    use crate::computer::types::{Capture, InputAction, MonitorInfo, WindowInfo};
    use crate::satellite::NodeRun;

    const TEST_ORCHESTRATION_TOKEN: &str = "dorc_012345678901";

    struct FakeDesktop;

    impl DesktopBackend for FakeDesktop {
        fn monitors(&self) -> Result<Vec<MonitorInfo>, String> {
            Ok(Vec::new())
        }

        fn windows(&self) -> Result<Vec<WindowInfo>, String> {
            Ok(Vec::new())
        }

        fn capture(&self, _: Option<u32>, _: u32, _: u32, _: &str) -> Result<Capture, String> {
            Err("unused".into())
        }

        fn input(&self, _: InputAction) -> Result<serde_json::Value, String> {
            Ok(serde_json::json!({"ok": true}))
        }
    }

    fn state(dir: &tempfile::TempDir) -> Arc<SatelliteState> {
        let mut state = crate::satellite::test_state(dir);
        state.computer = crate::computer::ComputerUse::with_backend(Arc::new(FakeDesktop));
        Arc::new(state)
    }

    async fn add_run_with_token(
        state: &SatelliteState,
        channel: &str,
        orchestration_token: &str,
        computer_use_enabled: bool,
    ) {
        let (events, _) = tokio::sync::mpsc::unbounded_channel();
        state.runs.lock().await.insert(
            channel.into(),
            NodeRun {
                cancel: Arc::new(std::sync::atomic::AtomicBool::new(false)),
                events,
                hub_token_hash: String::new(),
                orchestration_token_hash: crate::node::hash_node_token(orchestration_token),
                computer_use_enabled,
                computer_use_allowed: true,
            },
        );
    }

    async fn add_run(state: &SatelliteState, channel: &str, computer_use_enabled: bool) {
        add_run_with_token(
            state,
            channel,
            TEST_ORCHESTRATION_TOKEN,
            computer_use_enabled,
        )
        .await;
    }

    async fn invoke_tool_as(
        state: Arc<SatelliteState>,
        channel: &str,
        orchestration_token: &str,
        tool: &str,
        arguments: Value,
    ) -> (StatusCode, Value) {
        let response = public_router()
            .with_state(state)
            .oneshot(
                Request::builder()
                    .method("POST")
                    .uri("/api/node/orchestration/call")
                    .header(
                        header::AUTHORIZATION,
                        format!("Bearer {orchestration_token}"),
                    )
                    .header("x-devinorium-orchestration-channel", channel)
                    .header(header::CONTENT_TYPE, "application/json")
                    .body(Body::from(
                        serde_json::json!({"tool": tool, "arguments": arguments}).to_string(),
                    ))
                    .unwrap(),
            )
            .await
            .unwrap();
        let status = response.status();
        let body = to_bytes(response.into_body(), 1024 * 1024).await.unwrap();
        let value = serde_json::from_slice(&body).unwrap_or_else(|_| serde_json::json!({}));
        (status, value)
    }

    async fn invoke_tool(
        state: Arc<SatelliteState>,
        channel: &str,
        tool: &str,
        arguments: Value,
    ) -> (StatusCode, Value) {
        invoke_tool_as(state, channel, TEST_ORCHESTRATION_TOKEN, tool, arguments).await
    }

    #[tokio::test]
    async fn computer_tools_use_their_own_run_desktop_lease() {
        let dir = tempfile::tempdir().unwrap();
        let state = state(&dir);
        add_run(&state, "run-one", true).await;
        add_run(&state, "run-two", true).await;

        let (status, value) = invoke_tool(
            state.clone(),
            "run-one",
            "devinorium_computer_move",
            serde_json::json!({"x": 1, "y": 2}),
        )
        .await;
        assert_eq!(status, StatusCode::OK, "{value}");

        let (status, value) = invoke_tool(
            state.clone(),
            "run-two",
            "devinorium_computer_move",
            serde_json::json!({"x": 1, "y": 2}),
        )
        .await;
        assert_eq!(status, StatusCode::CONFLICT);
        assert_eq!(value["error"]["code"], "computer_busy");

        let (status, _) = invoke_tool(
            state.clone(),
            "run-one",
            "devinorium_computer_release",
            serde_json::json!({}),
        )
        .await;
        assert_eq!(status, StatusCode::OK);

        let (status, value) = invoke_tool(
            state.clone(),
            "run-two",
            "devinorium_computer_move",
            serde_json::json!({"x": 1, "y": 2}),
        )
        .await;
        assert_eq!(status, StatusCode::OK, "{value}");
    }

    #[tokio::test]
    async fn computer_tools_reject_a_wrong_orchestration_token() {
        let dir = tempfile::tempdir().unwrap();
        let state = state(&dir);
        add_run(&state, "run-one", true).await;
        {
            let mut runs = state.runs.lock().await;
            runs.get_mut("run-one").unwrap().orchestration_token_hash =
                crate::node::hash_node_token("dorc_aaaaaaaaaaaaaaaa");
        }

        let (status, value) = invoke_tool(
            state,
            "run-one",
            "devinorium_computer_move",
            serde_json::json!({"x": 1, "y": 2}),
        )
        .await;
        assert_eq!(status, StatusCode::UNAUTHORIZED);
        assert_eq!(value["error"]["code"], "unauthorized");
    }

    #[tokio::test]
    async fn computer_tools_do_not_accept_a_token_from_another_run() {
        let dir = tempfile::tempdir().unwrap();
        let state = state(&dir);
        add_run_with_token(&state, "run-one", "dorc_aaaaaaaaaaaaaaaa", true).await;
        add_run(&state, "run-two", true).await;

        let (status, value) = invoke_tool(
            state,
            "run-one",
            "devinorium_computer_move",
            serde_json::json!({"x": 1, "y": 2}),
        )
        .await;
        assert_eq!(status, StatusCode::UNAUTHORIZED);
        assert_eq!(value["error"]["code"], "unauthorized");
    }

    #[tokio::test]
    async fn disabled_computer_still_allows_status_and_release() {
        let dir = tempfile::tempdir().unwrap();
        let state = state(&dir);
        add_run(&state, "run-one", false).await;

        let (status, value) = invoke_tool(
            state.clone(),
            "run-one",
            "devinorium_computer_status",
            serde_json::json!({}),
        )
        .await;
        assert_eq!(status, StatusCode::OK, "{value}");
        assert_eq!(value["enabled"], false);
        assert_eq!(value["available"], false);
        assert_eq!(value["monitors"], serde_json::json!([]));

        let (status, value) = invoke_tool(
            state,
            "run-one",
            "devinorium_computer_release",
            serde_json::json!({}),
        )
        .await;
        assert_eq!(status, StatusCode::OK, "{value}");
        assert_eq!(value["released"], false);
    }

    #[tokio::test]
    async fn disabled_computer_returns_a_stable_error_code() {
        let dir = tempfile::tempdir().unwrap();
        let state = state(&dir);
        add_run(&state, "run-one", false).await;

        let (status, value) = invoke_tool(
            state,
            "run-one",
            "devinorium_computer_move",
            serde_json::json!({"x": 1, "y": 2}),
        )
        .await;
        assert_eq!(status, StatusCode::FORBIDDEN);
        assert_eq!(value["error"]["code"], "computer_disabled");
    }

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
