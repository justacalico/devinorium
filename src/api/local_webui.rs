use axum::extract::State;
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::routing::{get, Router};
use axum::Json;
use serde::{Deserialize, Serialize};

use crate::api::{map_err_internal, ApiError};
use crate::auth::session::CurrentUser;
use crate::AppState;

pub fn router() -> Router<AppState> {
    Router::new().route(
        "/api/local-webui",
        get(get_local_webui).put(update_local_webui),
    )
}

#[derive(Debug, Serialize)]
pub struct LocalWebuiResponse {
    pub enabled: bool,
    pub running: bool,
    pub port: u16,
    pub password_set: bool,
    pub totp_enabled: bool,
}

#[derive(Debug, Deserialize)]
pub struct UpdateLocalWebuiRequest {
    pub enabled: bool,
    pub port: Option<u16>,
}

static WRITE_LOCK: tokio::sync::Mutex<()> = tokio::sync::Mutex::const_new(());

fn unavailable() -> Response {
    (StatusCode::NOT_FOUND, Json(ApiError::new("not found"))).into_response()
}

fn forbidden() -> Response {
    (StatusCode::FORBIDDEN, Json(ApiError::new("forbidden"))).into_response()
}

async fn response(state: &AppState) -> anyhow::Result<LocalWebuiResponse> {
    let (enabled, port) = state.db.get_local_webui().await?;
    let user = state
        .db
        .get_user_by_username(crate::auth::bootstrap::LOCAL_USERNAME)
        .await?
        .ok_or_else(|| anyhow::anyhow!("local user missing"))?;
    Ok(LocalWebuiResponse {
        enabled,
        running: state.local_webui.running_port().await.is_some(),
        port,
        password_set: user.password_hash != crate::auth::bootstrap::LOCAL_PASSWORD_SENTINEL,
        totp_enabled: user.totp_enabled,
    })
}

async fn get_local_webui(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
) -> Response {
    if !state.config.is_local_mode() {
        return unavailable();
    }
    if !user.is_owner {
        return forbidden();
    }
    match response(&state).await {
        Ok(resp) => Json(resp).into_response(),
        Err(e) => map_err_internal(e).into_response(),
    }
}

async fn update_local_webui(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Json(req): Json<UpdateLocalWebuiRequest>,
) -> Response {
    if !state.config.is_local_mode() {
        return unavailable();
    }
    if !user.is_owner {
        return forbidden();
    }
    let _guard = WRITE_LOCK.lock().await;
    let (_, stored_port) = match state.db.get_local_webui().await {
        Ok(v) => v,
        Err(e) => return map_err_internal(e).into_response(),
    };
    let port = req.port.unwrap_or(stored_port);
    if port == 0 {
        return (
            StatusCode::BAD_REQUEST,
            Json(ApiError::new("port must be between 1 and 65535")),
        )
            .into_response();
    }

    if req.enabled {
        let local = match state
            .db
            .get_user_by_username(crate::auth::bootstrap::LOCAL_USERNAME)
            .await
        {
            Ok(Some(user)) => user,
            Ok(None) => {
                return (
                    StatusCode::CONFLICT,
                    Json(ApiError::new("local account is missing")),
                )
                    .into_response()
            }
            Err(e) => return map_err_internal(e).into_response(),
        };
        if local.password_hash == crate::auth::bootstrap::LOCAL_PASSWORD_SENTINEL
            || !local.totp_enabled
        {
            return (
                StatusCode::CONFLICT,
                Json(ApiError::new(
                    "set a web UI password and enable two-factor authentication first",
                )),
            )
                .into_response();
        }
        if state.local_webui.running_port().await != Some(port) {
            if let Err(e) = state.local_webui.start(&state, port).await {
                tracing::warn!("failed to start bundled web UI: {e}");
                return (
                    StatusCode::CONFLICT,
                    Json(ApiError::new("could not bind the web UI port")),
                )
                    .into_response();
            }
        }
        if let Err(e) = state.db.set_local_webui(true, Some(port)).await {
            state.local_webui.stop().await;
            return map_err_internal(e).into_response();
        }
    } else {
        state.local_webui.stop().await;
        if let Err(e) = state.db.set_local_webui(false, req.port).await {
            return map_err_internal(e).into_response();
        }
    }

    let _ = state
        .db
        .audit(
            Some(user.id),
            "local_webui.configured",
            &serde_json::json!({"enabled": req.enabled, "port": port}),
            None,
        )
        .await;
    match response(&state).await {
        Ok(resp) => Json(resp).into_response(),
        Err(e) => map_err_internal(e).into_response(),
    }
}
