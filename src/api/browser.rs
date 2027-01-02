use std::time::Duration;

use axum::extract::{Path, State, WebSocketUpgrade};
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::routing::get;
use axum::{Json, Router};
use serde::Deserialize;

use crate::auth::session::CurrentUser;
use crate::browser_sessions::BrowserTabMetadata;
use crate::AppState;

use super::{map_err_internal, ApiError};

pub fn ws_router() -> Router<AppState> {
    Router::new().route("/api/threads/{id}/browser/ws", get(ws_handler))
}

const PING_INTERVAL: Duration = Duration::from_secs(30);
const MAX_COMMAND_BYTES: usize = 64 * 1024;

#[derive(Debug, Deserialize)]
struct BrowserCommand {
    action: String,
    #[serde(default)]
    tab_id: Option<String>,
    #[serde(default)]
    url: Option<String>,
    #[serde(flatten)]
    metadata: BrowserTabMetadata,
}

async fn ws_handler(
    ws: WebSocketUpgrade,
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(thread_id): Path<String>,
) -> Response {
    match state.db.get_thread(&thread_id, user.id).await {
        Ok(Some(_)) => {}
        Ok(None) => {
            return (StatusCode::NOT_FOUND, Json(ApiError::new("not found"))).into_response()
        }
        Err(e) => return map_err_internal(e).into_response(),
    }

    let session = state.browser_sessions.for_thread(&thread_id);
    ws.on_upgrade(move |socket| serve(socket, session))
}

async fn serve(
    mut socket: axum::extract::ws::WebSocket,
    session: std::sync::Arc<crate::browser_sessions::BrowserSession>,
) {
    let mut rx = session.subscribe();
    if send_text(&mut socket, session.snapshot_message())
        .await
        .is_err()
    {
        return;
    }
    let mut ping = tokio::time::interval(PING_INTERVAL);
    ping.tick().await;
    loop {
        tokio::select! {
            msg = socket.recv() => {
                match msg {
                    Some(Ok(axum::extract::ws::Message::Text(text))) => {
                        if text.len() <= MAX_COMMAND_BYTES {
                            handle_command(&session, &text);
                        }
                    }
                    Some(Ok(axum::extract::ws::Message::Close(_))) | None => return,
                    Some(Err(_)) => return,
                    _ => continue,
                }
            }
            update = rx.recv() => {
                match update {
                    Ok(text) => {
                        if send_text(&mut socket, text).await.is_err() {
                            return;
                        }
                    }
                    Err(tokio::sync::broadcast::error::RecvError::Lagged(_)) => {
                        if send_text(&mut socket, session.snapshot_message()).await.is_err() {
                            return;
                        }
                    }
                    Err(_) => return,
                }
            }
            _ = ping.tick() => {
                if socket
                    .send(axum::extract::ws::Message::Ping(vec![].into()))
                    .await
                    .is_err()
                {
                    return;
                }
            }
        }
    }
}

fn handle_command(session: &crate::browser_sessions::BrowserSession, text: &str) {
    let Ok(command) = serde_json::from_str::<BrowserCommand>(text) else {
        return;
    };
    if command.action.is_empty() || command.action.len() > 32 {
        return;
    }
    match command.action.as_str() {
        "open_tab" => {
            let _ = session.open_tab(command.url.as_deref().unwrap_or(""));
        }
        "close_tab" => {
            let _ = session.close_tab(command.tab_id.as_deref());
        }
        "select_tab" => {
            if let Some(tab_id) = command.tab_id.as_deref() {
                let _ = session.select_tab(tab_id);
            }
        }
        "navigate" => {
            if let (Some(tab_id), Some(url)) = (command.tab_id.as_deref(), command.url.as_deref()) {
                let _ = session.navigate(tab_id, url);
            }
        }
        "metadata" => {
            if let Some(tab_id) = command.tab_id.as_deref() {
                session.update_metadata(tab_id, command.metadata);
            }
        }
        _ => {}
    }
}

async fn send_text(
    socket: &mut axum::extract::ws::WebSocket,
    text: String,
) -> Result<(), axum::Error> {
    use axum::extract::ws::Message;
    socket.send(Message::Text(text.into())).await
}
