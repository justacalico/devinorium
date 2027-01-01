//! HTTP API routes.

pub mod accounts;
pub mod audit;
pub mod auth;
pub mod browser;
pub mod clones;
pub mod federation;
pub mod files;
pub mod git;
pub mod isolated;
pub mod git_connections;
pub mod link_metadata;
pub mod local_webui;
pub mod machine_control;
pub mod machine_sharing;
pub mod machines;
pub mod models;
pub mod orchestration;
pub mod pagination;
pub mod plugins;
pub mod project_groups;
pub mod projects;
pub mod provider_instances;
pub mod providers;
pub mod push;
pub(crate) mod scope;
pub mod server;
pub mod settings;
pub mod setup;
pub mod shared;
pub mod speech;
pub mod tailscale;
pub mod terminal;
pub mod thread_groups;
pub mod threads;
pub mod update;
pub mod usage;

use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::Json;
use serde::Serialize;

/// A standard JSON error response.
#[derive(Debug, Serialize)]
pub struct ApiError {
    pub error: String,
}

impl ApiError {
    pub fn new(msg: impl Into<String>) -> Self {
        Self { error: msg.into() }
    }
}

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        (StatusCode::BAD_REQUEST, Json(self)).into_response()
    }
}

pub(crate) fn bad_request(msg: impl Into<String>) -> Response {
    (StatusCode::BAD_REQUEST, Json(ApiError::new(msg))).into_response()
}

pub(crate) fn forbidden() -> Response {
    (StatusCode::FORBIDDEN, Json(ApiError::new("forbidden"))).into_response()
}

pub(crate) fn not_found() -> Response {
    (StatusCode::NOT_FOUND, Json(ApiError::new("not found"))).into_response()
}

/// Convenience: map an anyhow error to an ApiError with a generic message
/// that does not leak internals.
pub fn map_err_internal<E: std::fmt::Display>(e: E) -> (StatusCode, Json<ApiError>) {
    tracing::error!("internal error: {e}");
    (
        StatusCode::INTERNAL_SERVER_ERROR,
        Json(ApiError::new("internal error")),
    )
}
