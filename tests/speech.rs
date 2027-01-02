#![cfg(test)]

use std::collections::HashMap;
use std::path::Path;
use std::sync::Arc;

use async_trait::async_trait;
use axum::http::Request;
use axum::Router;
use futures_util::{SinkExt, StreamExt};
use tokio_tungstenite::tungstenite::protocol::Message;

use devinorium::git::{GitRemoteService, GitService};
use devinorium::providers::{
    ModelInfo, Provider, SendRequest, SendResponse, StartRequest, StartResponse,
};
use devinorium::speech::catalog;
use devinorium::speech::catalog::SpeechCatalogModel;
use devinorium::speech::runtime::{
    SpeechRuntime, SpeechStreamSession, SpeechStreamUpdate, SpeechTranscriptionOptions,
};
use devinorium::speech::service::SpeechSettings;
use devinorium::{auth, config::Config, db, AppState};

struct StubProvider;

#[async_trait]
impl Provider for StubProvider {
    fn id(&self) -> &str {
        "stub"
    }

    fn name(&self) -> &str {
        "Stub"
    }

    async fn list_models(&self) -> anyhow::Result<Vec<ModelInfo>> {
        Ok(vec![])
    }

    async fn start(&self, _req: StartRequest) -> anyhow::Result<StartResponse> {
        anyhow::bail!("provider unavailable in speech tests")
    }

    async fn send(&self, _req: SendRequest) -> anyhow::Result<SendResponse> {
        anyhow::bail!("provider unavailable in speech tests")
    }

    async fn health_check(&self) -> anyhow::Result<()> {
        Ok(())
    }
}

struct CleanupProvider {
    prompts: Arc<std::sync::Mutex<Vec<String>>>,
}

#[async_trait]
impl Provider for CleanupProvider {
    fn id(&self) -> &str {
        "cleanup-stub"
    }

    fn name(&self) -> &str {
        "Cleanup Stub"
    }

    async fn list_models(&self) -> anyhow::Result<Vec<ModelInfo>> {
        Ok(vec![])
    }

    async fn start(&self, req: StartRequest) -> anyhow::Result<StartResponse> {
        self.prompts.lock().unwrap().push(req.prompt);
        Ok(StartResponse {
            session_id: "cleanup-session".into(),
            reply: "cleaned hello".into(),
            thinking: String::new(),
            parts: vec![],
            title: String::new(),
            usage: None,
        })
    }

    async fn send(&self, _req: SendRequest) -> anyhow::Result<SendResponse> {
        anyhow::bail!("send is unused in speech tests")
    }

    async fn health_check(&self) -> anyhow::Result<()> {
        Ok(())
    }
}

struct FakeStream;

#[async_trait]
impl SpeechStreamSession for FakeStream {
    async fn feed(&mut self, _samples: Vec<f32>) -> anyhow::Result<SpeechStreamUpdate> {
        Ok(SpeechStreamUpdate {
            revision: 1,
            committed: "um hello".into(),
            tentative: " there".into(),
        })
    }

    async fn finish(&mut self) -> anyhow::Result<String> {
        Ok("um hello there".into())
    }
}

struct FakeRuntime;

#[async_trait]
impl SpeechRuntime for FakeRuntime {
    async fn start_stream(
        &self,
        _model: &SpeechCatalogModel,
        _path: std::path::PathBuf,
        _options: SpeechTranscriptionOptions,
    ) -> anyhow::Result<Box<dyn SpeechStreamSession>> {
        Ok(Box::new(FakeStream))
    }

    async fn transcribe_batch(
        &self,
        _model: &SpeechCatalogModel,
        _path: std::path::PathBuf,
        _samples: Vec<f32>,
        _options: SpeechTranscriptionOptions,
    ) -> anyhow::Result<String> {
        Ok("um hello there".into())
    }

    async fn loaded_backend(&self, _model_id: &str) -> Option<String> {
        Some("cpu".into())
    }

    async fn preload_model(
        &self,
        _model: &SpeechCatalogModel,
        _path: std::path::PathBuf,
    ) -> anyhow::Result<()> {
        Ok(())
    }

    async fn unload_model(&self, _model_id: &str) {}
}

async fn speech_state(install_model: bool) -> (AppState, db::Db) {
    speech_state_with_provider(install_model, Arc::new(StubProvider)).await
}

async fn speech_state_with_provider(
    install_model: bool,
    provider: Arc<dyn Provider>,
) -> (AppState, db::Db) {
    let dir = tempfile::tempdir().unwrap().keep();
    let db_url = format!("sqlite:{}?mode=rwc", dir.join("speech.db").display());
    let database = db::Db::connect(&db_url).await.unwrap();
    auth::bootstrap::run(&database, "owner", "supersecret123")
        .await
        .unwrap();
    sqlx::query("UPDATE users SET provider_command = '' WHERE username = 'owner'")
        .execute(database.pool())
        .await
        .unwrap();

    let home_dir = dir.join("files");
    std::fs::create_dir_all(&home_dir).unwrap();
    let cfg = Config {
        host: "127.0.0.1".into(),
        port: 0,
        session_key: b"test-key-test-key-test-key-test-key".to_vec(),
        db_url,
        bootstrap_username: "owner".into(),
        bootstrap_password: "supersecret123".into(),
        home_dir: home_dir.clone(),
        trust_proxy: false,
        max_body_bytes: 20 * 1024 * 1024,
        secure_cookie: false,
        allowed_origin: None,
        local_token: None,
        tailscale_bin: "tailscale".into(),
        dev_mode: false,
        push_contact: "mailto:test@localhost".into(),
        satellite: false,
        node_name: String::new(),
        stdin_eof_wait_for_runs: false,
    };
    let speech = devinorium::speech::SpeechService::with_runtime(
        &cfg,
        database.clone(),
        reqwest::Client::new(),
        Arc::new(FakeRuntime),
    );
    if install_model {
        install_sparse_model(speech.root());
        speech
            .select_model(catalog::QUICK_START_SPEECH_MODEL_ID)
            .await
            .unwrap();
    }

    let state = AppState {
        config: Arc::new(cfg.clone()),
        db: database.clone(),
        provider,
        provider_status: devinorium::providers::ProviderStatusCache::new(),
        pending_permission_requests: Arc::new(tokio::sync::Mutex::new(HashMap::new())),
        pending_ask_requests: Arc::new(tokio::sync::Mutex::new(HashMap::new())),
        thread_runner: devinorium::thread_runner::ThreadRunner::new(),
        terminal_manager: devinorium::terminal::manager::TerminalManager::new(
            std::time::Duration::from_secs(30 * 60),
            std::time::Duration::from_secs(60),
        ),
        git: Arc::new(GitService::new()),
        git_remote: Arc::new(GitRemoteService::new(cfg.home_dir.clone())),
        tailscale: devinorium::tailscale::Tailscale::new("tailscale"),
        machine_grants: devinorium::machine_grants::MachineGrants::new(),
        orchestration_grants: devinorium::orchestration_grants::OrchestrationGrants::new(),
        push: devinorium::push::PushService::disabled(),
        bound_addr: Arc::new(std::sync::OnceLock::new()),
        http_client: reqwest::Client::new(),
        remote_terminals: Arc::new(std::sync::Mutex::new(HashMap::new())),
        rate_limiter: devinorium::security::RateLimiter::new(500, 2.0),
        speech,
        browser_sessions: devinorium::browser_sessions::BrowserSessions::default(),
        computer: devinorium::computer::ComputerUse::new(),
        tunnels: devinorium::federation_tunnel::TunnelRegistry::default(),
        ssh_transports: devinorium::ssh_transport::SshTransportRegistry::default(),
        machine_sharing: devinorium::machine_sharing::MachineSharing::default(),
        local_webui: devinorium::local_webui::LocalWebuiControl::default(),
    };
    (state, database)
}

fn install_sparse_model(root: &Path) {
    let model = catalog::model(catalog::QUICK_START_SPEECH_MODEL_ID).unwrap();
    let dir = root.join(model.id.replace('/', "__"));
    std::fs::create_dir_all(&dir).unwrap();
    let file = std::fs::File::create(dir.join(model.filename)).unwrap();
    file.set_len(model.size).unwrap();
    std::fs::write(dir.join(format!("{}.verified", model.filename)), "verified").unwrap();
}

async fn spawn_router(app: Router) -> (u16, tokio::sync::oneshot::Sender<()>) {
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let port = listener.local_addr().unwrap().port();
    let (tx, rx) = tokio::sync::oneshot::channel();
    let server = axum::serve(
        listener,
        app.into_make_service_with_connect_info::<std::net::SocketAddr>(),
    )
    .with_graceful_shutdown(async move {
        let _ = rx.await;
    });
    tokio::spawn(async move { server.await });
    (port, tx)
}

fn session_cookie(resp: &reqwest::Response) -> String {
    resp.headers()
        .get_all(axum::http::header::SET_COOKIE)
        .iter()
        .find_map(|header| header.to_str().ok()?.split(';').next().map(str::to_string))
        .unwrap()
}

async fn login_as(base: &str, username: &str, password: &str) -> String {
    let login = reqwest::Client::new()
        .post(format!("{base}/api/auth/login"))
        .header(axum::http::header::ORIGIN, base)
        .json(&serde_json::json!({
            "username": username,
            "password": password,
        }))
        .send()
        .await
        .unwrap();
    assert!(login.status().is_success());
    session_cookie(&login)
}

async fn login(base: &str) -> String {
    login_as(base, "owner", "supersecret123").await
}

async fn connect_voice(
    port: u16,
    cookie: &str,
) -> tokio_tungstenite::WebSocketStream<tokio_tungstenite::MaybeTlsStream<tokio::net::TcpStream>> {
    let url = format!("ws://127.0.0.1:{port}/ws/voice");
    let host = format!("127.0.0.1:{port}");
    let key = tokio_tungstenite::tungstenite::handshake::client::generate_key();
    let request = Request::builder()
        .uri(url)
        .header("Host", host)
        .header("Connection", "Upgrade")
        .header("Upgrade", "websocket")
        .header("Sec-WebSocket-Version", "13")
        .header("Sec-WebSocket-Key", key)
        .header("Cookie", cookie)
        .header("Origin", format!("http://127.0.0.1:{port}"))
        .body(())
        .unwrap();
    tokio_tungstenite::connect_async(request).await.unwrap().0
}

async fn next_json(
    socket: &mut tokio_tungstenite::WebSocketStream<
        tokio_tungstenite::MaybeTlsStream<tokio::net::TcpStream>,
    >,
) -> serde_json::Value {
    loop {
        match socket.next().await {
            Some(Ok(Message::Text(text))) => return serde_json::from_str(&text).unwrap(),
            Some(Ok(Message::Close(frame))) => panic!("voice socket closed early: {frame:?}"),
            Some(Ok(_)) => {}
            other => panic!("voice socket receive failed: {other:?}"),
        }
    }
}

async fn start_voice(
    socket: &mut tokio_tungstenite::WebSocketStream<
        tokio_tungstenite::MaybeTlsStream<tokio::net::TcpStream>,
    >,
) {
    socket
        .send(Message::Text(
            serde_json::json!({
                "type": "start",
                "options": {"language": "en", "remove_fillers": true},
                "audioEncoding": "pcm16",
                "partialText": true,
            })
            .to_string()
            .into(),
        ))
        .await
        .unwrap();
    assert_eq!(next_json(socket).await["type"], "ready");
}

#[tokio::test]
async fn speech_rest_catalog_status_and_encoded_model_id() {
    let (state, _db) = speech_state(true).await;
    let app = devinorium::build_app(state);
    let (port, shutdown) = spawn_router(app).await;
    let base = format!("http://127.0.0.1:{port}");
    let cookie = login(&base).await;
    let client = reqwest::Client::new();

    let models: serde_json::Value = client
        .get(format!("{base}/api/speech/models"))
        .header(axum::http::header::COOKIE, &cookie)
        .send()
        .await
        .unwrap()
        .json()
        .await
        .unwrap();
    assert_eq!(models["models"].as_array().unwrap().len(), 3);
    assert!(models["models"].as_array().unwrap().iter().any(|model| {
        model["id"].as_str() == Some(catalog::QUICK_START_SPEECH_MODEL_ID)
            && model["state"].as_str() == Some("installed")
    }));

    let status: serde_json::Value = client
        .get(format!("{base}/api/speech/status"))
        .header(axum::http::header::COOKIE, &cookie)
        .send()
        .await
        .unwrap()
        .json()
        .await
        .unwrap();
    assert_eq!(status["ready"], true);
    assert_eq!(status["installed"], true);

    let encoded = catalog::QUICK_START_SPEECH_MODEL_ID.replace('/', "%2F");
    let delete = client
        .delete(format!("{base}/api/speech/models/{encoded}"))
        .header(axum::http::header::ORIGIN, &base)
        .header(axum::http::header::COOKIE, &cookie)
        .send()
        .await
        .unwrap();
    assert!(
        delete.status().is_success(),
        "delete status: {}",
        delete.status()
    );

    let unknown = client
        .post(format!("{base}/api/speech/models/unknown/select"))
        .header(axum::http::header::ORIGIN, &base)
        .header(axum::http::header::COOKIE, &cookie)
        .send()
        .await
        .unwrap();
    assert_eq!(unknown.status(), axum::http::StatusCode::BAD_REQUEST);
    let _ = shutdown.send(());
}

#[tokio::test]
async fn speech_management_endpoints_are_owner_only() {
    let (state, _db) = speech_state(true).await;
    let app = devinorium::build_app(state);
    let (port, shutdown) = spawn_router(app).await;
    let base = format!("http://127.0.0.1:{port}");
    let owner_cookie = login(&base).await;
    let client = reqwest::Client::new();

    let created = client
        .post(format!("{base}/api/users"))
        .header(axum::http::header::ORIGIN, &base)
        .header(axum::http::header::COOKIE, &owner_cookie)
        .json(&serde_json::json!({
            "username": "member",
            "password": "memberpass123",
        }))
        .send()
        .await
        .unwrap();
    assert_eq!(created.status(), axum::http::StatusCode::CREATED);
    let member_cookie = login_as(&base, "member", "memberpass123").await;
    let encoded = catalog::QUICK_START_SPEECH_MODEL_ID.replace('/', "%2F");

    for (method, path, body) in [
        (
            reqwest::Method::POST,
            format!("/api/speech/models/{encoded}/select"),
            None,
        ),
        (
            reqwest::Method::DELETE,
            format!("/api/speech/models/{encoded}"),
            None,
        ),
        (
            reqwest::Method::POST,
            "/api/speech/models/unknown/download".to_string(),
            None,
        ),
        (
            reqwest::Method::POST,
            "/api/speech/models/unknown/download/cancel".to_string(),
            None,
        ),
        (
            reqwest::Method::GET,
            "/api/speech/settings".to_string(),
            None,
        ),
        (
            reqwest::Method::PUT,
            "/api/speech/settings".to_string(),
            Some(serde_json::json!({
                "language": "en",
                "remove_fillers": false,
                "custom_vocabulary": [],
                "llm_cleanup": false,
            })),
        ),
    ] {
        let mut request = client
            .request(method, format!("{base}{path}"))
            .header(axum::http::header::ORIGIN, &base)
            .header(axum::http::header::COOKIE, &member_cookie);
        if let Some(body) = body {
            request = request.json(&body);
        }
        let response = request.send().await.unwrap();
        assert_eq!(
            response.status(),
            axum::http::StatusCode::FORBIDDEN,
            "{path}"
        );
    }

    for path in ["/api/speech/models", "/api/speech/status"] {
        let response = client
            .get(format!("{base}{path}"))
            .header(axum::http::header::COOKIE, &member_cookie)
            .send()
            .await
            .unwrap();
        assert!(response.status().is_success(), "{path}");
    }
    let _ = shutdown.send(());
}

#[tokio::test]
async fn voice_websocket_streams_updates_and_finishes_cleaned_text() {
    let (state, _db) = speech_state(true).await;
    state
        .speech
        .save_settings(&SpeechSettings {
            remove_fillers: true,
            ..SpeechSettings::default()
        })
        .await
        .unwrap();
    let app = devinorium::build_app(state);
    let (port, shutdown) = spawn_router(app).await;
    let base = format!("http://127.0.0.1:{port}");
    let cookie = login(&base).await;
    let mut socket = connect_voice(port, &cookie).await;
    start_voice(&mut socket).await;

    socket
        .send(Message::Binary(vec![0u8, 0, 255, 127].into()))
        .await
        .unwrap();
    let update = next_json(&mut socket).await;
    assert_eq!(update["type"], "update");
    assert_eq!(update["revision"], 1);
    assert_eq!(update["text"]["committed"], "um hello");
    assert_eq!(update["text"]["tentative"], " there");

    socket
        .send(Message::Text(r#"{"type":"finish"}"#.into()))
        .await
        .unwrap();
    let finished = next_json(&mut socket).await;
    assert_eq!(finished["type"], "finished");
    assert_eq!(finished["text"], "hello there");
    let _ = shutdown.send(());
}

#[tokio::test]
async fn voice_websocket_postprocesses_with_finish_draft_context() {
    let prompts = Arc::new(std::sync::Mutex::new(Vec::new()));
    let provider = CleanupProvider {
        prompts: prompts.clone(),
    };
    let (state, _db) = speech_state_with_provider(true, Arc::new(provider)).await;
    state
        .speech
        .save_settings(&SpeechSettings {
            language: "en".into(),
            remove_fillers: true,
            llm_cleanup: true,
            ..SpeechSettings::default()
        })
        .await
        .unwrap();
    let app = devinorium::build_app(state);
    let (port, shutdown) = spawn_router(app).await;
    let base = format!("http://127.0.0.1:{port}");
    let cookie = login(&base).await;
    let mut socket = connect_voice(port, &cookie).await;
    socket
        .send(Message::Text(
            serde_json::json!({
                "type": "start",
                "options": {"language": "en", "remove_fillers": false},
                "audioEncoding": "pcm16",
                "partialText": true,
                "draft": {
                    "text": "initial draft",
                    "selection": {"start": 0, "end": 0},
                },
            })
            .to_string()
            .into(),
        ))
        .await
        .unwrap();
    assert_eq!(next_json(&mut socket).await["type"], "ready");

    socket
        .send(Message::Binary(vec![0u8, 0, 255, 127].into()))
        .await
        .unwrap();
    assert_eq!(next_json(&mut socket).await["type"], "update");
    socket
        .send(Message::Text(
            serde_json::json!({
                "type": "finish",
                "draft": {
                    "text": "current draft",
                    "selection": {"start": 13, "end": 13},
                },
            })
            .to_string()
            .into(),
        ))
        .await
        .unwrap();

    let postprocessing = next_json(&mut socket).await;
    assert_eq!(postprocessing["type"], "postprocessing");
    let finished = next_json(&mut socket).await;
    assert_eq!(finished["type"], "finished");
    assert_eq!(finished["text"], "cleaned hello");

    let prompts = prompts.lock().unwrap();
    assert_eq!(prompts.len(), 1);
    assert!(prompts[0].contains(
        "<transcript>
hello there"
    ));
    assert!(prompts[0].contains(
        "<composer_before>
current draft"
    ));
    assert!(!prompts[0].contains("initial draft"));
    drop(prompts);
    let _ = shutdown.send(());
}

#[tokio::test]
async fn voice_websocket_rejects_audio_before_start_and_bad_alignment() {
    let (state, _db) = speech_state(true).await;
    let app = devinorium::build_app(state);
    let (port, shutdown) = spawn_router(app).await;
    let base = format!("http://127.0.0.1:{port}");
    let cookie = login(&base).await;

    let mut early = connect_voice(port, &cookie).await;
    early
        .send(Message::Binary(vec![0u8, 0].into()))
        .await
        .unwrap();
    let error = next_json(&mut early).await;
    assert_eq!(error["type"], "error");
    assert!(error["message"]
        .as_str()
        .unwrap()
        .contains("before voice input started"));

    let mut socket = connect_voice(port, &cookie).await;
    start_voice(&mut socket).await;
    socket
        .send(Message::Binary(vec![1u8].into()))
        .await
        .unwrap();
    let error = next_json(&mut socket).await;
    assert_eq!(error["type"], "error");
    assert!(error["message"]
        .as_str()
        .unwrap()
        .contains("sample-aligned"));
    let _ = shutdown.send(());
}

#[tokio::test]
async fn voice_websocket_serializes_transcription_sessions() {
    let (state, _db) = speech_state(true).await;
    let app = devinorium::build_app(state);
    let (port, shutdown) = spawn_router(app).await;
    let base = format!("http://127.0.0.1:{port}");
    let cookie = login(&base).await;

    let mut first = connect_voice(port, &cookie).await;
    start_voice(&mut first).await;
    let mut second = connect_voice(port, &cookie).await;
    second
        .send(Message::Text(
            serde_json::json!({
                "type": "start",
                "options": {},
                "audioEncoding": "pcm16",
            })
            .to_string()
            .into(),
        ))
        .await
        .unwrap();
    let error = next_json(&mut second).await;
    assert_eq!(error["type"], "error");
    assert!(error["message"]
        .as_str()
        .unwrap()
        .contains("another voice transcription is active"));
    let _ = first.close(None).await;
    let _ = shutdown.send(());
}
