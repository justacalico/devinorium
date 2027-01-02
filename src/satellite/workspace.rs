use std::sync::Arc;

use axum::extract::{Path, State};
use axum::http::{header, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::routing::{get, post};
use axum::{Json, Router};
use serde::Deserialize;

use crate::isolated_workspace::incus::{self, EnsureRequest};
use crate::isolated_workspace::local_client;
use crate::node::{
    EnsureWorkspaceRequest, NodeError, WorkspaceLimitsRequest, WorkspacePrepareResponse,
};
use crate::satellite::SatelliteState;

pub fn router() -> Router<Arc<SatelliteState>> {
    Router::new()
        .route("/api/node/workspace/ensure", post(ensure))
        .route("/api/node/workspace/destroy", post(destroy))
        .route("/api/node/workspace/stop", post(stop))
        .route("/api/node/workspace/limits", post(limits))
        .route("/api/node/workspace/prepare", post(prepare_incus))
        .route("/api/node/workspace/{id}/activity", get(activity))
        .route("/api/node/workspace/{id}/display", get(display))
}

fn fail(status: StatusCode, message: impl Into<String>) -> Response {
    (status, Json(NodeError::new("workspace", message.into()))).into_response()
}

fn workspace_status(message: &str) -> StatusCode {
    if message.contains("at capacity") {
        StatusCode::SERVICE_UNAVAILABLE
    } else if message.contains("cannot") {
        StatusCode::BAD_REQUEST
    } else {
        StatusCode::INTERNAL_SERVER_ERROR
    }
}

#[derive(Deserialize)]
struct ThreadBody {
    thread_id: String,
}

async fn ensure(
    State(state): State<Arc<SatelliteState>>,
    Json(req): Json<EnsureWorkspaceRequest>,
) -> Response {
    let mut provider_bin = req.provider_bin;
    if !provider_bin.is_file() {
        if let Ok(found) = which::which(&provider_bin) {
            provider_bin = found;
        }
    }
    let incus_req = EnsureRequest {
        thread_id: req.thread_id,
        host_path: req.host_path,
        provider_id: req.provider_id,
        provider_bin,
        orch_connect_port: state.local_tcp_addr().port(),
        orchestration_path: "/api/node/orchestration/call".into(),
    };
    match incus::ensure(&local_client(), &incus_req).await {
        Ok(_) => {
            crate::isolated_workspace::register_thread_cwd(
                &incus_req.thread_id,
                &incus_req.host_path,
            );
            Json(serde_json::json!({"ok": true})).into_response()
        }
        Err(err) => fail(workspace_status(&err.message), err.message),
    }
}

async fn destroy(Json(body): Json<ThreadBody>) -> Response {
    match incus::destroy(&local_client(), &body.thread_id).await {
        Ok(()) => {
            crate::isolated_workspace::unregister_thread_cwd(&body.thread_id);
            crate::isolated_workspace::forget_vnc(&body.thread_id);
            Json(serde_json::json!({"ok": true})).into_response()
        }
        Err(err) => fail(workspace_status(&err.message), err.message),
    }
}

async fn stop(Json(body): Json<ThreadBody>) -> Response {
    match incus::stop(&local_client(), &body.thread_id).await {
        Ok(()) => Json(serde_json::json!({"ok": true})).into_response(),
        Err(err) => fail(workspace_status(&err.message), err.message),
    }
}

async fn limits(Json(req): Json<WorkspaceLimitsRequest>) -> Response {
    match incus::set_limits(&local_client(), &req.thread_id, req.cpu, req.memory).await {
        Ok(()) => Json(serde_json::json!({"ok": true})).into_response(),
        Err(err) => fail(workspace_status(&err.message), err.message),
    }
}

async fn prepare_incus() -> Response {
    match crate::isolated_workspace::prepare("sqlite:satellite").await {
        Ok(probe) => Json(WorkspacePrepareResponse {
            incus: probe.incus,
            version: probe.version,
            os: probe.os,
            arch: probe.arch,
        })
        .into_response(),
        Err(err) => fail(StatusCode::BAD_REQUEST, err.message),
    }
}

async fn activity(State(state): State<Arc<SatelliteState>>, Path(id): Path<String>) -> Response {
    let terminals = state.terminal_manager.list_for_thread(&id).await.len();
    Json(serde_json::json!({ "terminals": terminals })).into_response()
}

async fn display(Path(id): Path<String>) -> Response {
    match crate::isolated_workspace::lifecycle::screenshot(&id).await {
        Ok(png) => ([(header::CONTENT_TYPE, "image/png")], png).into_response(),
        Err(_) => (
            StatusCode::NOT_FOUND,
            Json(NodeError::new("not_found", "no display yet")),
        )
            .into_response(),
    }
}
