use axum::extract::{Extension, State};
use axum::http::{header, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::routing::{post, Router};
use axum::Json;

use crate::api::ApiError;
use crate::orchestration::types::OrchestrationCall;
use crate::security::ip::ClientIp;
use crate::security::rate_limit::{charge_auth_failure, EndpointClass};
use crate::AppState;

const MAX_TOOL_NAME_CHARS: usize = 128;
const MAX_ARGUMENTS_BYTES: usize = 256 * 1024;

pub fn router() -> Router<AppState> {
    Router::new().route("/api/internal/orchestration/call", post(call))
}

async fn call(
    State(state): State<AppState>,
    Extension(client_ip): Extension<ClientIp>,
    headers: axum::http::HeaderMap,
    Json(call): Json<OrchestrationCall>,
) -> Response {
    let token = headers
        .get(header::AUTHORIZATION)
        .and_then(|h| h.to_str().ok())
        .and_then(|s| s.trim().strip_prefix("Bearer "))
        .unwrap_or("");
    if !token.starts_with("dorc_") || state.orchestration_grants.lookup(token).is_none() {
        if !charge_auth_failure(
            &state.rate_limiter,
            &client_ip.0,
            EndpointClass::AuthWrite.cost(),
        )
        .await
        {
            return (StatusCode::TOO_MANY_REQUESTS, "rate limited").into_response();
        }
        return (
            StatusCode::UNAUTHORIZED,
            Json(ApiError::new("invalid orchestration token")),
        )
            .into_response();
    }
    if call.tool.len() > MAX_TOOL_NAME_CHARS || !call.tool.starts_with("devinorium_") {
        return (
            StatusCode::BAD_REQUEST,
            Json(ApiError::new("invalid orchestration tool")),
        )
            .into_response();
    }
    let arguments_size = serde_json::to_vec(&call.arguments)
        .map(|v| v.len())
        .unwrap_or(MAX_ARGUMENTS_BYTES + 1);
    if arguments_size > MAX_ARGUMENTS_BYTES {
        return (
            StatusCode::PAYLOAD_TOO_LARGE,
            Json(ApiError::new("orchestration arguments too large")),
        )
            .into_response();
    }
    match crate::orchestration::service::invoke(&state, token, &call.tool, call.arguments).await {
        Ok(result) => Json(result).into_response(),
        Err(err) => (
            StatusCode::from_u16(err.status).unwrap_or(StatusCode::INTERNAL_SERVER_ERROR),
            Json(err.to_json()),
        )
            .into_response(),
    }
}
