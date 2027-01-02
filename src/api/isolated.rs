use std::path::PathBuf;

use axum::extract::{Path, State};
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::routing::get;
use axum::{Json, Router};
use serde::Serialize;

use crate::auth::session::CurrentUser;
use crate::db::federation_nodes::FederationNodeRow;
use crate::db::UserRow;
use crate::isolated_workspace::{local_incus, NEEDS_LINUX};
use crate::thread_machines::THREAD_NODE_LOCAL;
use crate::AppState;

use super::{bad_request, map_err_internal, not_found, ApiError};

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/api/isolated-workspaces/status", get(status))
        .route("/api/threads/{id}/workspace", get(workspace))
        .route("/api/threads/{id}/workspace/display", get(display))
}

#[derive(Serialize)]
struct StatusBody {
    user_enabled: bool,
    default_isolation: String,
    can_enable: bool,
    reason: String,
    nodes: Vec<NodeStatus>,
}

#[derive(Serialize)]
struct NodeStatus {
    id: String,
    name: String,
    os: String,
    arch: String,
    incus: bool,
    incus_version: Option<String>,
    local: bool,
}

#[derive(Serialize)]
struct WorkspaceBody {
    isolation: String,
    workspace_state: String,
    display: bool,
}

async fn status(State(state): State<AppState>, CurrentUser(user): CurrentUser) -> Response {
    let local = crate::isolated_workspace::local_probe().await;
    let nodes = if user.is_owner {
        state.db.list_federation_nodes().await.unwrap_or_default()
    } else {
        Vec::new()
    };
    let paired = nodes.iter().any(|node| node.incus);
    let can_enable = local.incus || (user.is_owner && paired);
    let mut listed = vec![NodeStatus {
        id: "local".into(),
        name: "This machine".into(),
        os: local.os.clone(),
        arch: local.arch.clone(),
        incus: local.incus,
        incus_version: (!local.version.is_empty()).then_some(local.version.clone()),
        local: true,
    }];
    if user.is_owner {
        listed.extend(nodes.into_iter().map(node_status));
    }
    Json(StatusBody {
        user_enabled: user.isolated_workspaces_enabled,
        default_isolation: user.default_thread_isolation,
        can_enable,
        reason: if can_enable {
            String::new()
        } else {
            NEEDS_LINUX.to_string()
        },
        nodes: listed,
    })
    .into_response()
}

fn node_status(node: FederationNodeRow) -> NodeStatus {
    NodeStatus {
        id: node.id,
        name: node.name,
        os: node.os,
        arch: node.arch,
        incus: node.incus,
        incus_version: node.incus_version,
        local: false,
    }
}

pub async fn can_enable(state: &AppState, user: &UserRow) -> bool {
    if local_incus().await {
        return true;
    }
    if !user.is_owner {
        return false;
    }
    state
        .db
        .list_federation_nodes()
        .await
        .unwrap_or_default()
        .iter()
        .any(|node| node.incus)
}

pub async fn prepare_enable(state: &AppState, user: &UserRow) -> Result<(), String> {
    if crate::isolated_workspace::prepare(&state.config.db_url)
        .await
        .ok()
        .is_some_and(|probe| probe.incus)
    {
        return Ok(());
    }
    if user.is_owner {
        let nodes = state.db.list_federation_nodes().await.unwrap_or_default();
        for node in nodes {
            let Some(client) = crate::node_client::NodeClient::for_node_stream(state, &node) else {
                continue;
            };
            if let Ok(prepared) = client.prepare_workspace().await {
                let _ = state
                    .db
                    .set_federation_node_platform(
                        &node.id,
                        &prepared.os,
                        &prepared.arch,
                        prepared.incus,
                        (!prepared.version.is_empty()).then_some(prepared.version.as_str()),
                    )
                    .await;
            }
        }
    }
    if can_enable(state, user).await {
        Ok(())
    } else {
        Err(NEEDS_LINUX.to_string())
    }
}

async fn workspace(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
) -> Response {
    let thread = match state.db.get_thread(&id, user.id).await {
        Ok(Some(thread)) => thread,
        Ok(None) => return not_found(),
        Err(err) => return map_err_internal(err).into_response(),
    };
    let display = thread.isolation == crate::isolated_workspace::ISOLATED
        && (crate::isolated_workspace::vnc_port(&thread.id).is_some() || thread.node_id.is_some());
    Json(WorkspaceBody {
        isolation: thread.isolation,
        workspace_state: thread.workspace_state,
        display,
    })
    .into_response()
}

async fn display(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
) -> Response {
    let thread = match state.db.get_thread(&id, user.id).await {
        Ok(Some(thread)) => thread,
        Ok(None) => return not_found(),
        Err(err) => return map_err_internal(err).into_response(),
    };
    if thread.isolation != crate::isolated_workspace::ISOLATED {
        return not_found();
    }
    let node = match super::threads::plan::thread_target(&state, &thread).await {
        Ok(target) => target.node,
        Err(err) => return map_err_internal(err).into_response(),
    };
    let png = if let Some(node) = node {
        let Some(client) = crate::node_client::NodeClient::for_node(&state, &node) else {
            return (
                StatusCode::BAD_GATEWAY,
                Json(ApiError::new("node unreachable")),
            )
                .into_response();
        };
        match client.workspace_display(&thread.id).await {
            Ok(png) => png,
            Err(_) => return not_found(),
        }
    } else {
        match crate::isolated_workspace::lifecycle::screenshot(&thread.id).await {
            Ok(png) => png,
            Err(_) => return not_found(),
        }
    };
    crate::isolated_workspace::note_display_view(&thread.id);
    use base64::Engine;
    let png_base64 = base64::engine::general_purpose::STANDARD.encode(png);
    Json(serde_json::json!({ "png_base64": png_base64 })).into_response()
}

pub async fn execution_has_incus(
    state: &AppState,
    project_node: Option<&str>,
    thread_node: Option<&str>,
) -> bool {
    let selected = thread_node.or(project_node).unwrap_or(THREAD_NODE_LOCAL);
    if selected.is_empty() || selected == THREAD_NODE_LOCAL {
        return local_incus().await;
    }
    state
        .db
        .get_federation_node(selected)
        .await
        .ok()
        .flatten()
        .is_some_and(|node| node.incus)
}

pub fn orch_listen(base: &str) -> u16 {
    let Ok(url) = reqwest::Url::parse(base) else {
        return 80;
    };
    url.port()
        .unwrap_or(if url.scheme() == "https" { 443 } else { 80 })
}

pub fn provider_bin(command: &str) -> PathBuf {
    let path = PathBuf::from(command);
    if path.is_file() {
        return path;
    }
    which::which(command).unwrap_or(path)
}

pub fn bad(msg: impl Into<String>) -> Response {
    bad_request(msg)
}
