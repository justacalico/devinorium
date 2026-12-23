use std::time::Duration;

use axum::extract::{Path, State, WebSocketUpgrade};
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::routing::{delete, get, post};
use axum::{Json, Router};
use serde::Deserialize;
use serde_json::json;

use crate::api::{map_err_internal, ApiError};
use crate::auth::session::CurrentUser;
use crate::speech::runtime::{SpeechStreamSession, SpeechTranscriptionOptions};
use crate::speech::service::SpeechSettings;
use crate::speech::text;
use crate::AppState;

const MAX_START_BYTES: usize = 300_000;
const MAX_CHUNK_BYTES: usize = 16_000 * 4;
const MAX_TOTAL_AUDIO_BYTES: usize = 32 * 1024 * 1024;
const SOCKET_IDLE_TIMEOUT: Duration = Duration::from_secs(15);

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/api/speech/models", get(models))
        .route("/api/speech/models/:id/download", post(download))
        .route(
            "/api/speech/models/:id/download/cancel",
            post(cancel_download),
        )
        .route("/api/speech/models/:id/select", post(select))
        .route("/api/speech/models/:id", delete(delete_model))
        .route("/api/speech/status", get(status))
        .route("/api/speech/settings", get(get_settings).put(save_settings))
        .route("/ws/voice", get(voice_ws))
}

fn forbidden() -> Response {
    (StatusCode::FORBIDDEN, Json(ApiError::new("forbidden"))).into_response()
}

fn owner_only(user: &crate::db::UserRow) -> bool {
    user.is_owner || user.role == "owner"
}

async fn models(State(state): State<AppState>, CurrentUser(_user): CurrentUser) -> Response {
    match state.speech.models().await {
        Ok(models) => Json(models).into_response(),
        Err(e) => map_err_internal(e).into_response(),
    }
}

async fn status(State(state): State<AppState>, CurrentUser(_user): CurrentUser) -> Response {
    match state.speech.status().await {
        Ok(status) => Json(status).into_response(),
        Err(e) => map_err_internal(e).into_response(),
    }
}

async fn download(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
) -> Response {
    if !owner_only(&user) {
        return forbidden();
    }
    match state.speech.start_download(&id).await {
        Ok(models) => Json(models).into_response(),
        Err(e) => (StatusCode::BAD_REQUEST, Json(ApiError::new(e.to_string()))).into_response(),
    }
}

async fn cancel_download(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
) -> Response {
    if !owner_only(&user) {
        return forbidden();
    }
    match state.speech.cancel_download(&id).await {
        Ok(models) => Json(models).into_response(),
        Err(e) => map_err_internal(e).into_response(),
    }
}

async fn select(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
) -> Response {
    if !owner_only(&user) {
        return forbidden();
    }
    match state.speech.select_model(&id).await {
        Ok(models) => Json(models).into_response(),
        Err(e) => (StatusCode::BAD_REQUEST, Json(ApiError::new(e.to_string()))).into_response(),
    }
}

async fn delete_model(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
) -> Response {
    if !owner_only(&user) {
        return forbidden();
    }
    match state.speech.delete_model(&id).await {
        Ok(models) => Json(models).into_response(),
        Err(e) => map_err_internal(e).into_response(),
    }
}

async fn get_settings(State(state): State<AppState>, CurrentUser(user): CurrentUser) -> Response {
    if !owner_only(&user) {
        return forbidden();
    }
    match state.speech.settings().await {
        Ok(settings) => Json(settings).into_response(),
        Err(e) => map_err_internal(e).into_response(),
    }
}

async fn save_settings(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Json(settings): Json<SpeechSettings>,
) -> Response {
    if !owner_only(&user) {
        return forbidden();
    }
    match state.speech.save_settings(&settings).await {
        Ok(settings) => Json(settings).into_response(),
        Err(e) => map_err_internal(e).into_response(),
    }
}

#[derive(Debug, Deserialize)]
struct DraftSnapshot {
    text: String,
    selection: DraftSelection,
}

#[derive(Debug, Deserialize)]
struct DraftSelection {
    start: usize,
    end: usize,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct StartCommand {
    #[serde(default)]
    options: SpeechTranscriptionOptions,
    #[serde(default = "float32_encoding")]
    audio_encoding: String,
    #[serde(default = "default_true")]
    partial_text: bool,
    #[serde(default)]
    draft: Option<DraftSnapshot>,
}

#[derive(Debug, Default, Deserialize)]
struct FinishCommand {
    #[serde(default)]
    draft: Option<DraftSnapshot>,
}

fn float32_encoding() -> String {
    "float32".to_string()
}

fn default_true() -> bool {
    true
}

async fn voice_ws(
    ws: WebSocketUpgrade,
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
) -> Response {
    ws.on_upgrade(move |socket| serve_voice(socket, state, user))
}

async fn send_event(socket: &mut axum::extract::ws::WebSocket, value: serde_json::Value) -> bool {
    socket
        .send(axum::extract::ws::Message::Text(value.to_string()))
        .await
        .is_ok()
}

async fn send_error(socket: &mut axum::extract::ws::WebSocket, message: &str) {
    let _ = send_event(socket, json!({"type":"error","message":message})).await;
}

async fn fail_protocol(socket: &mut axum::extract::ws::WebSocket, message: &'static str) {
    send_error(socket, message).await;
    let _ = socket
        .send(axum::extract::ws::Message::Close(Some(
            axum::extract::ws::CloseFrame {
                code: 1008,
                reason: message.into(),
            },
        )))
        .await;
}

fn pcm16_to_float(bytes: &[u8]) -> Vec<f32> {
    bytes
        .as_chunks::<2>()
        .0
        .iter()
        .map(|chunk| i16::from_le_bytes(*chunk) as f32 / 32768.0)
        .collect()
}

fn float32_audio(bytes: &[u8]) -> Vec<f32> {
    bytes
        .as_chunks::<4>()
        .0
        .iter()
        .map(|chunk| f32::from_le_bytes(*chunk))
        .collect()
}

async fn cleanup_transcript(
    state: &AppState,
    user: &crate::db::UserRow,
    transcript: String,
    draft: Option<DraftSnapshot>,
    settings: &SpeechSettings,
) -> String {
    let trimmed = transcript.trim();
    if trimmed.is_empty() {
        return String::new();
    }
    if !settings.llm_cleanup {
        return trimmed.to_string();
    }
    let Some(draft) = draft else {
        return trimmed.to_string();
    };
    let provider = match state.provider_for_user(user).await {
        Ok(provider) => provider,
        Err(error) => {
            tracing::warn!(error = %error, "speech cleanup provider unavailable");
            return trimmed.to_string();
        }
    };
    let working_dir = match tempfile::tempdir() {
        Ok(dir) => dir,
        Err(error) => {
            tracing::warn!(error = %error, "speech cleanup tempdir failed");
            return trimmed.to_string();
        }
    };
    let prompt = text::post_processing_prompt(
        trimmed,
        &draft.text,
        draft.selection.start,
        draft.selection.end,
    );
    let options = crate::providers::SendOptions {
        model: state.config.default_model.clone(),
        reasoning_effort: None,
        working_dir: working_dir.path().to_path_buf(),
        permission_mode: "normal".to_string(),
        permissions: None,
        attachments: Vec::new(),
        permission_callback: None,
        ask_callback: None,
        part_callback: None,
        session_callback: None,
        interaction_mode: "ask".to_string(),
        cancel_signal: None,
        max_output_tokens: Some(4096),
        mcp_servers: Vec::new(),
        browser_feed_token: None,
    };
    let started = provider
        .start(crate::providers::StartRequest { prompt, options })
        .await;
    match started {
        Ok(response) => {
            let cleaned = response.reply.trim();
            if cleaned.is_empty() {
                trimmed.to_string()
            } else {
                cleaned.to_string()
            }
        }
        Err(error) => {
            tracing::warn!(error = %error, "speech cleanup failed");
            trimmed.to_string()
        }
    }
}

async fn serve_voice(
    mut socket: axum::extract::ws::WebSocket,
    state: AppState,
    user: crate::db::UserRow,
) {
    let mut session: Option<Box<dyn SpeechStreamSession>> = None;
    let mut permit = None;
    let mut started = false;
    let mut partial_text = true;
    let mut language = None;
    let mut audio_encoding = String::new();
    let mut draft = None;
    let mut total_audio_bytes = 0usize;

    loop {
        let received = match tokio::time::timeout(SOCKET_IDLE_TIMEOUT, socket.recv()).await {
            Ok(received) => received,
            Err(_) => {
                send_error(&mut socket, "voice input timed out").await;
                break;
            }
        };
        let message = match received {
            Some(Ok(message)) => message,
            Some(Err(error)) => {
                tracing::debug!(error = %error, "voice websocket error");
                break;
            }
            None => break,
        };
        match message {
            axum::extract::ws::Message::Text(payload) => {
                if payload.len() > MAX_START_BYTES {
                    fail_protocol(&mut socket, "voice command is too large").await;
                    break;
                }
                let value: serde_json::Value = match serde_json::from_str(&payload) {
                    Ok(value) => value,
                    Err(_) => {
                        fail_protocol(&mut socket, "invalid voice command").await;
                        break;
                    }
                };
                match value.get("type").and_then(|v| v.as_str()) {
                    Some("start") => {
                        if started {
                            fail_protocol(&mut socket, "voice input already started").await;
                            break;
                        }
                        started = true;
                        let command: StartCommand = match serde_json::from_value(value) {
                            Ok(command) => command,
                            Err(_) => {
                                fail_protocol(&mut socket, "invalid voice start command").await;
                                break;
                            }
                        };
                        if command.audio_encoding != "pcm16" && command.audio_encoding != "float32"
                        {
                            fail_protocol(&mut socket, "unsupported audio encoding").await;
                            break;
                        }
                        let lock = state.speech.transcription_lock();
                        let acquired = match lock.try_lock_owned() {
                            Ok(permit) => permit,
                            Err(_) => {
                                send_error(&mut socket, "another voice transcription is active")
                                    .await;
                                let _ = socket
                                    .send(axum::extract::ws::Message::Close(Some(
                                        axum::extract::ws::CloseFrame {
                                            code: 1000,
                                            reason: "busy".into(),
                                        },
                                    )))
                                    .await;
                                break;
                            }
                        };
                        match state
                            .speech
                            .start_transcription(command.options.clone())
                            .await
                        {
                            Ok(active) => {
                                permit = Some(acquired);
                                session = Some(active);
                                partial_text = command.partial_text;
                                language = command.options.language.clone();
                                audio_encoding = command.audio_encoding.clone();
                                draft = command.draft;
                                if !send_event(&mut socket, json!({"type":"ready"})).await {
                                    break;
                                }
                            }
                            Err(error) => {
                                send_error(&mut socket, &error.to_string()).await;
                                let _ = socket
                                    .send(axum::extract::ws::Message::Close(Some(
                                        axum::extract::ws::CloseFrame {
                                            code: 1000,
                                            reason: "unavailable".into(),
                                        },
                                    )))
                                    .await;
                                break;
                            }
                        }
                    }
                    Some("finish") => {
                        if session.is_none() {
                            fail_protocol(&mut socket, "voice input has not started").await;
                            break;
                        }
                        let command: FinishCommand =
                            serde_json::from_value(value.clone()).unwrap_or_default();
                        if let Some(finish_draft) = command.draft {
                            draft = Some(finish_draft);
                        }
                        let mut active = session.take().unwrap();
                        let finished_transcript = active.finish().await;
                        drop(active);
                        drop(permit.take());
                        match finished_transcript {
                            Ok(mut transcript) => {
                                let settings = state.speech.settings().await.unwrap_or_default();
                                if settings.remove_fillers {
                                    let effective_language = language.as_deref().or_else(|| {
                                        (settings.language != "auto")
                                            .then_some(settings.language.as_str())
                                    });
                                    transcript =
                                        text::remove_filler_words(&transcript, effective_language);
                                }
                                if settings.llm_cleanup
                                    && draft.is_some()
                                    && !transcript.trim().is_empty()
                                    && !send_event(&mut socket, json!({"type":"postprocessing"}))
                                        .await
                                {
                                    break;
                                }
                                transcript = cleanup_transcript(
                                    &state,
                                    &user,
                                    transcript,
                                    draft.take(),
                                    &settings,
                                )
                                .await;
                                if !send_event(
                                    &mut socket,
                                    json!({"type":"finished","text":transcript}),
                                )
                                .await
                                {
                                    break;
                                }
                                let _ = socket
                                    .send(axum::extract::ws::Message::Close(Some(
                                        axum::extract::ws::CloseFrame {
                                            code: 1000,
                                            reason: "finished".into(),
                                        },
                                    )))
                                    .await;
                            }
                            Err(error) => {
                                send_error(&mut socket, &error.to_string()).await;
                            }
                        }
                        break;
                    }
                    _ => {
                        fail_protocol(&mut socket, "unknown voice command").await;
                        break;
                    }
                }
            }
            axum::extract::ws::Message::Binary(bytes) => {
                let Some(active) = session.as_mut() else {
                    fail_protocol(&mut socket, "audio received before voice input started").await;
                    break;
                };
                if bytes.len() > MAX_CHUNK_BYTES {
                    fail_protocol(&mut socket, "audio chunk is too large").await;
                    break;
                }
                let sample_bytes = if audio_encoding == "pcm16" { 2 } else { 4 };
                if bytes.len() % sample_bytes != 0 {
                    fail_protocol(&mut socket, "audio must be sample-aligned").await;
                    break;
                }
                total_audio_bytes += bytes.len();
                if total_audio_bytes > MAX_TOTAL_AUDIO_BYTES {
                    fail_protocol(&mut socket, "voice input is too long").await;
                    break;
                }
                let samples = if audio_encoding == "pcm16" {
                    pcm16_to_float(&bytes)
                } else {
                    float32_audio(&bytes)
                };
                match active.feed(samples).await {
                    Ok(update) => {
                        let event = if partial_text {
                            json!({
                                "type":"update",
                                "revision":update.revision,
                                "text":{"committed":update.committed,"tentative":update.tentative}
                            })
                        } else {
                            json!({"type":"update","revision":update.revision,"text":null})
                        };
                        if !send_event(&mut socket, event).await {
                            break;
                        }
                    }
                    Err(error) => {
                        send_error(&mut socket, &error.to_string()).await;
                        break;
                    }
                }
            }
            axum::extract::ws::Message::Close(_) => break,
            axum::extract::ws::Message::Ping(_) | axum::extract::ws::Message::Pong(_) => {}
        }
    }
    drop(session);
    drop(permit);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn float32_conversion_reads_little_endian_samples() {
        let pcm = [0.0f32, 0.5, -1.0]
            .into_iter()
            .flat_map(|sample| sample.to_le_bytes())
            .collect::<Vec<_>>();
        assert_eq!(float32_audio(&pcm), vec![0.0, 0.5, -1.0]);
    }

    #[test]
    fn start_command_uses_wire_field_names() {
        let command: StartCommand =
            serde_json::from_str(r#"{"type":"start","audioEncoding":"pcm16","partialText":false}"#)
                .unwrap();
        assert_eq!(command.audio_encoding, "pcm16");
        assert!(!command.partial_text);
    }

    #[test]
    fn pcm16_conversion_normalizes_samples() {
        let pcm = [0i16, 32767, -32768]
            .into_iter()
            .flat_map(|sample| sample.to_le_bytes())
            .collect::<Vec<_>>();
        let samples = pcm16_to_float(&pcm);
        assert_eq!(samples[0], 0.0);
        assert!((samples[1] - 0.9999695).abs() < 0.00001);
        assert_eq!(samples[2], -1.0);
    }
}
