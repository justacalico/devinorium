use axum::extract::State;
use axum::response::{IntoResponse, Response};
use axum::routing::{get, post, Router};
use axum::Json;
use serde::Deserialize;

use crate::api::{forbidden, map_err_internal};
use crate::auth::session::CurrentUser;
use crate::AppState;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/api/machine-sharing", get(status).post(set_enabled))
        .route("/api/machine-sharing/repair", post(repair))
        .route("/api/machine-sharing/pairing-code", post(pairing_code))
        .route(
            "/api/machine-sharing/startup",
            get(startup_status).post(set_startup),
        )
}

async fn status(State(state): State<AppState>, CurrentUser(user): CurrentUser) -> Response {
    if !user.is_owner {
        return forbidden();
    }
    Json(state.machine_sharing.status().await).into_response()
}

#[derive(Debug, Deserialize)]
struct SharingRequest {
    enabled: bool,
}

async fn set_enabled(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Json(req): Json<SharingRequest>,
) -> Response {
    if !user.is_owner {
        return forbidden();
    }
    let result = if req.enabled {
        state.machine_sharing.enable(&state.config).await
    } else {
        state.machine_sharing.disable().await;
        Ok(())
    };
    match result {
        Ok(()) => {
            if let Err(e) = state.db.set_machine_sharing_enabled(req.enabled).await {
                return map_err_internal(e).into_response();
            }
            Json(state.machine_sharing.status().await).into_response()
        }
        Err(e) => {
            state
                .machine_sharing
                .record(format!("machine sharing failed: {e}"))
                .await;
            (
                axum::http::StatusCode::INTERNAL_SERVER_ERROR,
                Json(crate::api::ApiError::new(format!(
                    "machine sharing failed: {e}"
                ))),
            )
                .into_response()
        }
    }
}

async fn pairing_code(State(state): State<AppState>, CurrentUser(user): CurrentUser) -> Response {
    if !user.is_owner {
        return forbidden();
    }
    if !state.machine_sharing.status().await.running {
        if let Err(e) = state.machine_sharing.enable(&state.config).await {
            return (
                axum::http::StatusCode::INTERNAL_SERVER_ERROR,
                Json(crate::api::ApiError::new(format!(
                    "machine sharing failed: {e}"
                ))),
            )
                .into_response();
        }
        if let Err(e) = state.db.set_machine_sharing_enabled(true).await {
            return map_err_internal(e).into_response();
        }
    }
    match state.machine_sharing.reissue_pairing_code().await {
        Ok(_) => Json(state.machine_sharing.status().await).into_response(),
        Err(e) => (
            axum::http::StatusCode::INTERNAL_SERVER_ERROR,
            Json(crate::api::ApiError::new(format!(
                "could not issue a pairing code: {e}"
            ))),
        )
            .into_response(),
    }
}

async fn repair(State(state): State<AppState>, CurrentUser(user): CurrentUser) -> Response {
    if !user.is_owner {
        return forbidden();
    }
    match state.machine_sharing.repair(&state.config).await {
        Ok(()) => Json(state.machine_sharing.status().await).into_response(),
        Err(e) => (
            axum::http::StatusCode::INTERNAL_SERVER_ERROR,
            Json(crate::api::ApiError::new(format!("repair failed: {e}"))),
        )
            .into_response(),
    }
}

async fn startup_status(CurrentUser(user): CurrentUser) -> Response {
    if !user.is_owner {
        return forbidden();
    }
    Json(serde_json::json!({
        "enabled": crate::machine_sharing::startup_enabled().await,
        "supported": cfg!(any(target_os = "linux", target_os = "macos", windows)),
    }))
    .into_response()
}

async fn set_startup(CurrentUser(user): CurrentUser, Json(req): Json<SharingRequest>) -> Response {
    if !user.is_owner {
        return forbidden();
    }
    match crate::machine_sharing::set_startup_enabled(req.enabled).await {
        Ok(()) => Json(serde_json::json!({
            "enabled": crate::machine_sharing::startup_enabled().await,
            "supported": cfg!(any(target_os = "linux", target_os = "macos", windows)),
        }))
        .into_response(),
        Err(e) => (
            axum::http::StatusCode::INTERNAL_SERVER_ERROR,
            Json(crate::api::ApiError::new(format!(
                "startup setup failed: {e}"
            ))),
        )
            .into_response(),
    }
}
