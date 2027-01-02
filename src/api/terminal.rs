//! Terminal WebSocket API.
//!
//! Spawns persistent backend PTY sessions and streams their I/O to the
//! Flutter frontend over a WebSocket. Terminal access is restricted to the
//! owner account because a PTY is full RCE on the backend host.

use std::time::Duration;

use axum::extract::{Path, State, WebSocketUpgrade};
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::routing::{delete, get, post};
use axum::{Json, Router};
use serde::{Deserialize, Serialize};

use crate::auth::session::CurrentUser;
use crate::terminal::session::{TerminalEvent, TerminalSession};
use crate::AppState;
use anyhow::Context as _;

#[derive(Debug, Deserialize)]
pub struct CreateTerminal {
    /// Optional thread the session is associated with. Terminals are global
    /// in the UI, so a session may be created without an active thread.
    #[serde(default)]
    pub thread_id: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct TerminalCreated {
    pub id: String,
}

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/api/terminal/sessions", post(create))
        .route("/api/terminal/sessions/{id}", delete(kill))
        .route("/api/terminal/sessions/{id}/ws", get(ws_handler))
}

fn forbidden() -> Response {
    (
        StatusCode::FORBIDDEN,
        Json(crate::api::ApiError::new("terminal access denied")),
    )
        .into_response()
}

fn owner_only(user: &crate::db::UserRow) -> bool {
    user.is_owner || user.role == "owner"
}

/// Look up the node hosting a remote session plus the user who created it.
/// Keys are `node_id:session_id` so ids from different satellites cannot
/// collide; lookup is by suffix since the client only carries the session id.
fn remote_node_for(
    state: &AppState,
    session_id: &str,
) -> Option<(i64, crate::db::federation_nodes::FederationNodeRow)> {
    let suffix = format!(":{session_id}");
    state
        .remote_terminals
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .iter()
        .find(|(k, _)| k.ends_with(&suffix))
        .map(|(_, v)| v.clone())
}

async fn ensure_terminal_workspace(
    state: &AppState,
    thread: &crate::db::ThreadRow,
    host_path: &std::path::Path,
    remote: bool,
) -> anyhow::Result<()> {
    let instance = crate::providers::instances::resolve(&state.db, &thread.provider_id)
        .await?
        .ok_or_else(|| {
            anyhow::anyhow!(
                "provider instance `{}` no longer exists",
                thread.provider_id
            )
        })?;
    let base = state.agent_base_url();
    crate::isolated_workspace::lifecycle::ensure_thread(
        state,
        thread,
        host_path,
        &thread.provider_id,
        &crate::api::isolated::provider_bin(&instance.command_path),
        crate::api::isolated::orch_listen(&base),
        if remote {
            "/api/node/orchestration/call"
        } else {
            "/api/internal/orchestration/call"
        },
    )
    .await?;
    Ok(())
}

fn drop_remote_node(state: &AppState, node_id: &str, session_id: &str) {
    state
        .remote_terminals
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .remove(&format!("{node_id}:{session_id}"));
}

async fn create(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Json(req): Json<CreateTerminal>,
) -> Response {
    if !owner_only(&user) {
        return forbidden();
    }

    let requested = req.thread_id.as_deref().filter(|id| !id.is_empty());
    let loaded = match requested {
        Some(thread_id) => match state.db.get_thread(thread_id, user.id).await {
            Ok(Some(thread)) => Some(thread),
            Ok(None) => {
                return (
                    StatusCode::BAD_REQUEST,
                    Json(crate::api::ApiError::new("invalid thread_id")),
                )
                    .into_response();
            }
            Err(e) => return crate::api::map_err_internal(e).into_response(),
        },
        None => None,
    };

    let (thread_id, cwd, remote, isolated) = if let Some(thread) = &loaded {
        // Open the shell where the thread's files are: its managed
        // worktree when it runs in one, else the project checkout.
        // A node-bound thread keeps the PTY on the satellite.
        let target = match super::threads::plan::thread_target(&state, thread).await {
            Ok(target) => target,
            Err(e) => return crate::api::map_err_internal(e).into_response(),
        };
        let remote = match &target.node {
            Some(node) => match crate::node_client::NodeClient::for_node(&state, node) {
                Some(client) => Some((client.with_proxy_user(&user.username), node.clone())),
                None => return crate::node_client::node_bad_gateway("node unreachable"),
            },
            None => None,
        };
        let isolated = thread.isolation == crate::isolated_workspace::ISOLATED;
        if isolated {
            if let Err(err) =
                ensure_terminal_workspace(&state, thread, &target.dir, target.node.is_some()).await
            {
                return (
                    StatusCode::BAD_REQUEST,
                    Json(crate::api::ApiError::new(err.to_string())),
                )
                    .into_response();
            }
        }
        let cwd = if isolated {
            std::path::PathBuf::from("/work")
        } else {
            target.dir
        };
        (thread.id.clone(), cwd, remote, isolated)
    } else {
        (String::new(), state.config.home_dir.clone(), None, false)
    };

    if let Some((client, node)) = remote {
        // The PTY lives on the node; the hub remembers which node owns the
        // session so the WS route below can tunnel into it. The key is
        // node-scoped so ids from different satellites cannot collide.
        let isolation = if isolated {
            crate::isolated_workspace::ISOLATED
        } else {
            crate::isolated_workspace::HOST
        };
        return match client.create_terminal(&cwd, &thread_id, isolation).await {
            Ok(id) => {
                state
                    .remote_terminals
                    .lock()
                    .unwrap_or_else(|e| e.into_inner())
                    .insert(format!("{}:{}", node.id, id), (user.id, node));
                (StatusCode::CREATED, Json(TerminalCreated { id })).into_response()
            }
            Err(e) => crate::node_client::node_bad_gateway(e.to_string()),
        };
    }

    let spawned = if isolated {
        let (program, args) = crate::isolated_workspace::shell_command(&thread_id).await;
        state
            .terminal_manager
            .spawn_argv(
                user.id,
                thread_id.clone(),
                &program,
                &args,
                None,
                &["DISPLAY", "WAYLAND_DISPLAY"],
            )
            .await
    } else {
        state
            .terminal_manager
            .spawn(user.id, thread_id.clone(), None, Some(cwd))
            .await
    };
    match spawned {
        Ok(session) => {
            let _ = state
                .db
                .audit(
                    Some(user.id),
                    "terminal.create",
                    &serde_json::json!({
                        "thread_id": thread_id,
                        "terminal_id": session.id,
                    }),
                    None,
                )
                .await;
            (
                StatusCode::CREATED,
                Json(TerminalCreated {
                    id: session.id.clone(),
                }),
            )
                .into_response()
        }
        Err(e) => crate::api::map_err_internal(e).into_response(),
    }
}

async fn kill(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
) -> Response {
    if !owner_only(&user) {
        return forbidden();
    }

    // A session the node created gets killed on the node.
    let remote_node = remote_node_for(&state, &id);
    if let Some((owner_id, node)) = remote_node {
        if owner_id != user.id {
            return forbidden();
        }
        let Some(client) = crate::node_client::NodeClient::for_node(&state, &node) else {
            return crate::node_client::node_bad_gateway("node unreachable");
        };
        match client
            .with_proxy_user(&user.username)
            .delete_terminal(&id)
            .await
        {
            Ok(()) => {
                drop_remote_node(&state, &node.id, &id);
                return Json(serde_json::json!({"ok": true})).into_response();
            }
            // Already dead on the satellite: clear the local record so the
            // id stops 502ing.
            Err(crate::node_client::NodeCallError::Remote { ref kind, .. })
                if kind == "not_found" || kind == "404" =>
            {
                drop_remote_node(&state, &node.id, &id);
                return Json(serde_json::json!({"ok": true})).into_response();
            }
            Err(e) => return crate::node_client::node_bad_gateway(e.to_string()),
        }
    }
    let session = match state.terminal_manager.get(&id).await {
        Some(s) => s,
        None => {
            return (
                StatusCode::NOT_FOUND,
                Json(crate::api::ApiError::new("not found")),
            )
                .into_response();
        }
    };

    if session.user_id != user.id {
        return forbidden();
    }

    match state.terminal_manager.kill(&id).await {
        Ok(()) => {
            let _ = state
                .db
                .audit(
                    Some(user.id),
                    "terminal.kill",
                    &serde_json::json!({
                        "terminal_id": id,
                    }),
                    None,
                )
                .await;
            Json(serde_json::json!({"ok": true})).into_response()
        }
        Err(e) => crate::api::map_err_internal(e).into_response(),
    }
}

async fn ws_handler(
    ws: WebSocketUpgrade,
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
) -> Response {
    if !owner_only(&user) {
        return forbidden();
    }

    // A session the node created is tunneled through to it, authenticating
    // with the node token the same way the HTTP calls do.
    let remote_node = remote_node_for(&state, &id);
    if let Some((owner_id, node)) = remote_node {
        if owner_id != user.id {
            return forbidden();
        }
        let Some(client) = crate::node_client::NodeClient::for_node(&state, &node) else {
            return crate::node_client::node_bad_gateway("node unreachable");
        };
        return ws.on_upgrade(move |socket| {
            tunnel_remote(socket, client.with_proxy_user(&user.username), id)
        });
    }
    let session = match state.terminal_manager.get(&id).await {
        Some(s) => s,
        None => {
            return (
                StatusCode::NOT_FOUND,
                Json(crate::api::ApiError::new("not found")),
            )
                .into_response();
        }
    };

    if session.user_id != user.id {
        return forbidden();
    }

    let _ = state
        .db
        .audit(
            Some(user.id),
            "terminal.connect",
            &serde_json::json!({
                "terminal_id": id,
                "thread_id": session.thread_id,
            }),
            None,
        )
        .await;

    ws.on_upgrade(move |socket| handle_socket(socket, state, session))
}

async fn handle_socket(
    mut socket: axum::extract::ws::WebSocket,
    state: AppState,
    session: std::sync::Arc<TerminalSession>,
) {
    let mut rx = session.subscribe();

    // Send an initial resize so the PTY matches a default TerminalView size.
    let _ = session.resize(80, 24);

    let mut ping_interval = tokio::time::interval(Duration::from_secs(30));

    loop {
        tokio::select! {
            msg = socket.recv() => {
                match msg {
                    Some(Ok(axum::extract::ws::Message::Text(text))) => {
                        if let Err(e) = handle_client_message(&session, &text).await {
                            tracing::debug!(error = %e, "terminal message error");
                        }
                    }
                    Some(Ok(axum::extract::ws::Message::Binary(_))) => {
                        // Binary frames from the client are reserved for future use.
                    }
                    Some(Ok(axum::extract::ws::Message::Close(_))) | None => break,
                    Some(Err(e)) => {
                        tracing::debug!(error = %e, "websocket error");
                        break;
                    }
                    _ => {}
                }
            }
            event = rx.recv() => {
                match event {
                    Ok(TerminalEvent::Output(bytes)) => {
                        if socket
                            .send(axum::extract::ws::Message::Binary(bytes.into()))
                            .await
                            .is_err()
                        {
                            break;
                        }
                    }
                    Ok(TerminalEvent::Exited(code)) => {
                        let payload = serde_json::json!({"type": "exited", "code": code});
                        let _ = socket
                            .send(axum::extract::ws::Message::Text(payload.to_string().into()))
                            .await;
                        break;
                    }
                    // A slow reader drops output but the session lives on;
                    // only a closed channel ends the socket.
                    Err(tokio::sync::broadcast::error::RecvError::Lagged(_)) => continue,
                    Err(_) => break,
                }
            }
            _ = ping_interval.tick() => {
                if socket
                    .send(axum::extract::ws::Message::Ping(vec![].into()))
                    .await
                    .is_err()
                {
                    break;
                }
            }
        }
    }

    let _ = state
        .db
        .audit(
            Some(session.user_id),
            "terminal.disconnect",
            &serde_json::json!({
                "terminal_id": session.id,
                "thread_id": session.thread_id,
            }),
            None,
        )
        .await;
}

async fn handle_client_message(
    session: &std::sync::Arc<TerminalSession>,
    text: &str,
) -> anyhow::Result<()> {
    let msg: ClientMessage = serde_json::from_str(text)?;
    match msg {
        ClientMessage::Input { data } => {
            // PTY writes can block on backpressure (XOFF, a stopped
            // shell); keep that wait off the async worker.
            let session = session.clone();
            tokio::task::spawn_blocking(move || session.write_input(&data))
                .await
                .context("pty writer task")?
        }
        ClientMessage::Resize { cols, rows } => session.resize(cols, rows),
        ClientMessage::Signal { sig } => {
            let session = session.clone();
            tokio::task::spawn_blocking(move || session.send_signal(&sig))
                .await
                .context("pty signal task")?
        }
    }
}

#[derive(Debug, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
enum ClientMessage {
    Input { data: String },
    Resize { cols: u16, rows: u16 },
    Signal { sig: String },
}

/// Relay a hub WebSocket onto the node's terminal WS. Protocol frames
/// pass through verbatim — the node speaks the same binary-output /
/// JSON-input protocol as the local terminal.
async fn tunnel_remote(
    mut socket: axum::extract::ws::WebSocket,
    client: crate::node_client::NodeClient,
    session_id: String,
) {
    use futures::{SinkExt, StreamExt};

    let url = client.terminal_ws_url(&session_id);
    let mut request =
        match tokio_tungstenite::tungstenite::client::IntoClientRequest::into_client_request(&url) {
            Ok(r) => r,
            Err(e) => {
                tracing::warn!(error = %e, "invalid node ws url");
                return;
            }
        };
    request.headers_mut().insert(
        axum::http::header::AUTHORIZATION,
        match format!("Bearer {}", client.token()).parse() {
            Ok(v) => v,
            Err(_) => return,
        },
    );
    let (upstream, _) = match tokio_tungstenite::connect_async(request).await {
        Ok(u) => u,
        Err(e) => {
            tracing::warn!(error = %e, "node terminal ws dial failed");
            let _ = socket
                .send(axum::extract::ws::Message::Text(
                    serde_json::json!({"type": "exited", "code": 1})
                        .to_string()
                        .into(),
                ))
                .await;
            return;
        }
    };
    let (mut up_tx, mut up_rx) = upstream.split();

    loop {
        tokio::select! {
            msg = socket.recv() => {
                let Some(msg) = msg else { break };
                let Ok(msg) = msg else { break };
                let out = match msg {
                    axum::extract::ws::Message::Text(t) => {
                        tokio_tungstenite::tungstenite::Message::Text(t.as_str().into())
                    }
                    axum::extract::ws::Message::Binary(b) => {
                        tokio_tungstenite::tungstenite::Message::Binary(b)
                    }
                    axum::extract::ws::Message::Ping(p) => {
                        tokio_tungstenite::tungstenite::Message::Ping(p)
                    }
                    axum::extract::ws::Message::Pong(p) => {
                        tokio_tungstenite::tungstenite::Message::Pong(p)
                    }
                    axum::extract::ws::Message::Close(_) => {
                        let _ = up_tx
                            .send(tokio_tungstenite::tungstenite::Message::Close(None))
                            .await;
                        break;
                    }
                };
                if up_tx.send(out).await.is_err() {
                    break;
                }
            }
            msg = up_rx.next() => {
                let Some(msg) = msg else { break };
                let Ok(msg) = msg else { break };
                let out = match msg {
                    tokio_tungstenite::tungstenite::Message::Text(t) => {
                        axum::extract::ws::Message::Text(t.as_str().into())
                    }
                    tokio_tungstenite::tungstenite::Message::Binary(b) => {
                        axum::extract::ws::Message::Binary(b)
                    }
                    tokio_tungstenite::tungstenite::Message::Ping(p) => {
                        axum::extract::ws::Message::Ping(p)
                    }
                    tokio_tungstenite::tungstenite::Message::Pong(p) => {
                        axum::extract::ws::Message::Pong(p)
                    }
                    tokio_tungstenite::tungstenite::Message::Close(_) => {
                        let _ = socket
                            .send(axum::extract::ws::Message::Close(None))
                            .await;
                        break;
                    }
                    _ => continue,
                };
                if socket.send(out).await.is_err() {
                    break;
                }
            }
        }
    }
}
