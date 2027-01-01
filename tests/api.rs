//! Integration tests for the core API: threads CRUD, thread groups, file
//! manager, accounts, and models — using a stub provider so no devin CLI is
//! required.

#![cfg(test)]

use std::os::unix::fs::PermissionsExt;
use std::path::Path;
use std::sync::Arc;

use async_trait::async_trait;
use axum::body::{to_bytes, Body};
use axum::http::{header, Request, StatusCode};
use axum::Router;

use tower::ServiceExt;
use uuid::Uuid;

use devinorium::{
    auth,
    config::Config,
    db,
    git::{GitRemoteService, GitService},
    plan::{Plan, PlanStep},
    providers::{
        MessagePart, ModelInfo, PartEvent, Provider, SendRequest, SendResponse, StartRequest,
        StartResponse, ToolCallEvent,
    },
    AppState,
};

/// A stub provider that echoes the prompt back, for deterministic tests.
/// `delay_ms` sleeps before returning, letting tests simulate long runs.
struct StubProvider {
    delay_ms: u64,
}

/// Resolves when the cancellation flag is set.
async fn wait_cancelled(flag: std::sync::Arc<std::sync::atomic::AtomicBool>) {
    while !flag.load(std::sync::atomic::Ordering::SeqCst) {
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
    }
}

#[async_trait]
impl Provider for StubProvider {
    fn id(&self) -> &str {
        "stub"
    }
    fn name(&self) -> &str {
        "Stub"
    }
    async fn list_models(&self) -> anyhow::Result<Vec<ModelInfo>> {
        Ok(vec![
            ModelInfo {
                id: "stub-1".into(),
                label: "Stub One".into(),
                cost_tier: "free".into(),
                family: "stub".into(),
                cost_summary: "Free".into(),
                max_context_tokens: 200_000,
                max_output_tokens: 32_000,
                is_new: false,
                is_beta: false,
                default_reasoning_effort: None,
                supported_reasoning_efforts: vec![],
            },
            ModelInfo {
                id: "stub-2".into(),
                label: "Stub Two".into(),
                cost_tier: "free".into(),
                family: "stub".into(),
                cost_summary: "Free".into(),
                max_context_tokens: 200_000,
                max_output_tokens: 32_000,
                is_new: false,
                is_beta: false,
                default_reasoning_effort: None,
                supported_reasoning_efforts: vec![],
            },
        ])
    }
    async fn start(&self, req: StartRequest) -> anyhow::Result<StartResponse> {
        if self.delay_ms > 0 {
            let dur = std::time::Duration::from_millis(self.delay_ms);
            if let Some(ref cancel) = req.options.cancel_signal {
                let cancelled = tokio::select! {
                    _ = tokio::time::sleep(dur) => false,
                    _ = wait_cancelled(cancel.clone()) => true,
                };
                if cancelled {
                    anyhow::bail!("stopped by user");
                }
            } else {
                tokio::time::sleep(dur).await;
            }
        }
        let session_id = format!("stub-session-{}", req.prompt.len());
        if let Some(cb) = &req.options.session_callback {
            cb(session_id.clone()).await;
        }
        let mode = req.options.interaction_mode.clone();
        let reply = format!("echo: {} ({})", req.prompt, mode);
        let thinking = format!("reasoning about the prompt in {mode} mode");
        let parts = vec![
            MessagePart::thinking(thinking.clone()),
            MessagePart::tool_call(ToolCallEvent {
                id: "stub-tool-1".into(),
                title: "Stub tool".into(),
                kind: "execute".into(),
                status: "completed".into(),
                command: Some(format!("echo {}", req.prompt)),
                output: Some("stub output".into()),
                output_delta: None,
                output_truncated: false,
                output_preview: Some("stub output".into()),
                changed_files: vec![],
                diffs: vec![],
            }),
            MessagePart::text(reply.clone()),
        ];
        if let Some(cb) = &req.options.part_callback {
            for part in &parts {
                cb(PartEvent::New(part.clone()));
            }
        }
        Ok(StartResponse {
            session_id,
            reply,
            thinking,
            parts,
            title: "Stub Thread".into(),
            usage: None,
        })
    }
    async fn send(&self, req: SendRequest) -> anyhow::Result<SendResponse> {
        if self.delay_ms > 0 {
            let dur = std::time::Duration::from_millis(self.delay_ms);
            if let Some(ref cancel) = req.options.cancel_signal {
                let cancelled = tokio::select! {
                    _ = tokio::time::sleep(dur) => false,
                    _ = wait_cancelled(cancel.clone()) => true,
                };
                if cancelled {
                    anyhow::bail!("stopped by user");
                }
            } else {
                tokio::time::sleep(dur).await;
            }
        }
        let mode = req.options.interaction_mode.clone();
        let reply = format!("echo: {} ({})", req.prompt, mode);
        let thinking = format!("reasoning about the prompt in {mode} mode");
        let parts = vec![
            MessagePart::thinking(thinking.clone()),
            MessagePart::tool_call(ToolCallEvent {
                id: "stub-tool-1".into(),
                title: "Stub tool".into(),
                kind: "execute".into(),
                status: "completed".into(),
                command: Some(format!("echo {}", req.prompt)),
                output: Some("stub output".into()),
                output_delta: None,
                output_truncated: false,
                output_preview: Some("stub output".into()),
                changed_files: vec![],
                diffs: vec![],
            }),
            MessagePart::text(reply.clone()),
        ];
        if let Some(cb) = &req.options.part_callback {
            for part in &parts {
                cb(PartEvent::New(part.clone()));
            }
        }
        Ok(SendResponse {
            reply,
            thinking,
            parts,
            usage: None,
        })
    }

    async fn health_check(&self) -> anyhow::Result<()> {
        Ok(())
    }
}

/// A stub provider that replies with a GitLab merge request URL so the
/// automatic link path can be exercised end-to-end.
struct LinkingStubProvider;

#[async_trait]
impl Provider for LinkingStubProvider {
    fn id(&self) -> &str {
        "stub"
    }
    fn name(&self) -> &str {
        "Stub"
    }
    async fn list_models(&self) -> anyhow::Result<Vec<ModelInfo>> {
        Ok(vec![ModelInfo {
            id: "stub-1".into(),
            label: "Stub One".into(),
            cost_tier: "free".into(),
            family: "stub".into(),
            cost_summary: "Free".into(),
            max_context_tokens: 200_000,
            max_output_tokens: 32_000,
            is_new: false,
            is_beta: false,
            default_reasoning_effort: None,
            supported_reasoning_efforts: vec![],
        }])
    }
    async fn start(&self, _req: StartRequest) -> anyhow::Result<StartResponse> {
        let reply = "Done: https://gitlab.example.com/group/project/-/merge_requests/42";
        let parts = vec![MessagePart::text(reply)];
        Ok(StartResponse {
            session_id: "linking-session".into(),
            reply: reply.into(),
            thinking: "".into(),
            parts,
            title: "Linking Thread".into(),
            usage: None,
        })
    }
    async fn send(&self, _req: SendRequest) -> anyhow::Result<SendResponse> {
        let reply = "Done: https://gitlab.example.com/group/project/-/merge_requests/42";
        let parts = vec![MessagePart::text(reply)];
        Ok(SendResponse {
            reply: reply.into(),
            thinking: "".into(),
            parts,
            usage: None,
        })
    }
    async fn health_check(&self) -> anyhow::Result<()> {
        Ok(())
    }
}

/// A provider that emits parts incrementally with delays so a stop
/// mid-generation leaves partial output in the run state.
struct StreamingStubProvider;

#[async_trait]
impl Provider for StreamingStubProvider {
    fn id(&self) -> &str {
        "streaming-stub"
    }
    fn name(&self) -> &str {
        "Streaming Stub"
    }
    async fn list_models(&self) -> anyhow::Result<Vec<ModelInfo>> {
        Ok(vec![ModelInfo {
            id: "streaming-1".into(),
            label: "Streaming One".into(),
            cost_tier: "free".into(),
            family: "stub".into(),
            cost_summary: "Free".into(),
            max_context_tokens: 200_000,
            max_output_tokens: 32_000,
            is_new: false,
            is_beta: false,
            default_reasoning_effort: None,
            supported_reasoning_efforts: vec![],
        }])
    }
    async fn start(&self, req: StartRequest) -> anyhow::Result<StartResponse> {
        let parts = vec![
            MessagePart::thinking("thinking about it"),
            MessagePart::text("partial reply"),
        ];
        if let Some(cb) = &req.options.part_callback {
            for part in &parts {
                cb(PartEvent::New(part.clone()));
                tokio::time::sleep(std::time::Duration::from_millis(100)).await;
            }
        }
        // Wait until cancelled, then return the partial parts.
        if let Some(ref cancel) = req.options.cancel_signal {
            while !cancel.load(std::sync::atomic::Ordering::SeqCst) {
                tokio::time::sleep(std::time::Duration::from_millis(50)).await;
            }
        } else {
            tokio::time::sleep(std::time::Duration::from_secs(10)).await;
        }
        Ok(StartResponse {
            session_id: "streaming-session".into(),
            reply: "partial reply".into(),
            thinking: "thinking about it".into(),
            parts,
            title: "Streaming Thread".into(),
            usage: None,
        })
    }
    async fn send(&self, req: SendRequest) -> anyhow::Result<SendResponse> {
        let parts = vec![
            MessagePart::thinking("thinking about it"),
            MessagePart::text("partial reply"),
        ];
        if let Some(cb) = &req.options.part_callback {
            for part in &parts {
                cb(PartEvent::New(part.clone()));
                tokio::time::sleep(std::time::Duration::from_millis(100)).await;
            }
        }
        if let Some(ref cancel) = req.options.cancel_signal {
            while !cancel.load(std::sync::atomic::Ordering::SeqCst) {
                tokio::time::sleep(std::time::Duration::from_millis(50)).await;
            }
        } else {
            tokio::time::sleep(std::time::Duration::from_secs(10)).await;
        }
        Ok(SendResponse {
            reply: "partial reply".into(),
            thinking: "thinking about it".into(),
            parts,
            usage: None,
        })
    }
    async fn health_check(&self) -> anyhow::Result<()> {
        Ok(())
    }
}

/// A provider that emits a partial response and then fails, simulating a
/// provider crash or rate-limit mid-generation.
struct FailingProvider;

#[async_trait]
impl Provider for FailingProvider {
    fn id(&self) -> &str {
        "failing-stub"
    }
    fn name(&self) -> &str {
        "Failing Stub"
    }
    async fn list_models(&self) -> anyhow::Result<Vec<ModelInfo>> {
        Ok(vec![ModelInfo {
            id: "stub-1".into(),
            label: "Stub One".into(),
            cost_tier: "free".into(),
            family: "stub".into(),
            cost_summary: "Free".into(),
            max_context_tokens: 200_000,
            max_output_tokens: 32_000,
            is_new: false,
            is_beta: false,
            default_reasoning_effort: None,
            supported_reasoning_efforts: vec![],
        }])
    }
    async fn start(&self, req: StartRequest) -> anyhow::Result<StartResponse> {
        if let Some(cb) = &req.options.session_callback {
            cb(format!("failing-session-{}", req.prompt.chars().count())).await;
        }
        let parts = vec![
            MessagePart::thinking("thinking about it"),
            MessagePart::text("partial reply"),
        ];
        if let Some(cb) = &req.options.part_callback {
            for part in &parts {
                cb(PartEvent::New(part.clone()));
            }
        }
        anyhow::bail!("provider crashed")
    }
    async fn send(&self, req: SendRequest) -> anyhow::Result<SendResponse> {
        let parts = vec![
            MessagePart::thinking("thinking about it"),
            MessagePart::text("partial reply"),
        ];
        if let Some(cb) = &req.options.part_callback {
            for part in &parts {
                cb(PartEvent::New(part.clone()));
            }
        }
        anyhow::bail!("provider crashed")
    }
    async fn health_check(&self) -> anyhow::Result<()> {
        Ok(())
    }
}

/// A provider that ignores the cancel signal and never returns, simulating a
/// wedged agent process. The runner's hard-abort deadline is the only way the
/// run task ends.
struct UncancellableStubProvider;

#[async_trait]
impl Provider for UncancellableStubProvider {
    fn id(&self) -> &str {
        "uncancellable-stub"
    }
    fn name(&self) -> &str {
        "Uncancellable Stub"
    }
    async fn list_models(&self) -> anyhow::Result<Vec<ModelInfo>> {
        Ok(vec![ModelInfo {
            id: "stub-1".into(),
            label: "Stub One".into(),
            cost_tier: "free".into(),
            family: "stub".into(),
            cost_summary: "Free".into(),
            max_context_tokens: 200_000,
            max_output_tokens: 32_000,
            is_new: false,
            is_beta: false,
            default_reasoning_effort: None,
            supported_reasoning_efforts: vec![],
        }])
    }
    async fn start(&self, _req: StartRequest) -> anyhow::Result<StartResponse> {
        std::future::pending().await
    }
    async fn send(&self, _req: SendRequest) -> anyhow::Result<SendResponse> {
        std::future::pending().await
    }
    async fn health_check(&self) -> anyhow::Result<()> {
        Ok(())
    }
}

async fn app_state() -> (AppState, db::Db) {
    let dir = tempfile::tempdir().unwrap().keep();
    let db_url = format!("sqlite:{}?mode=rwc", dir.join("api.db").display());
    let database = db::Db::connect(&db_url).await.unwrap();
    auth::bootstrap::run(&database, "owner", "supersecret123")
        .await
        .unwrap();

    // Tests use the fallback provider; clear the default command so
    // provider_for_user does not try to spawn the real devin binary.
    sqlx::query("UPDATE users SET provider_command = '' WHERE username = 'owner'")
        .execute(database.pool())
        .await
        .unwrap();

    // A home directory under the temp dir.
    let home_dir = dir.join("files");
    std::fs::create_dir_all(&home_dir).unwrap();

    let cfg = Config {
        host: "127.0.0.1".into(),
        port: 0,
        session_key: b"test-key-test-key-test-key-test-key".to_vec(),
        db_url,
        bootstrap_username: "owner".into(),
        bootstrap_password: "supersecret123".into(),
        home_dir,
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

    let state = AppState {
        config: Arc::new(cfg.clone()),
        db: database.clone(),
        provider: Arc::new(StubProvider { delay_ms: 0 }) as Arc<dyn Provider>,
        provider_status: devinorium::providers::ProviderStatusCache::new(),
        pending_permission_requests: Arc::new(tokio::sync::Mutex::new(
            std::collections::HashMap::new(),
        )),
        pending_ask_requests: Arc::new(tokio::sync::Mutex::new(std::collections::HashMap::new())),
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
        bound_addr: std::sync::Arc::new(std::sync::OnceLock::new()),
        http_client: reqwest::Client::new(),
        remote_terminals: std::sync::Arc::new(std::sync::Mutex::new(
            std::collections::HashMap::new(),
        )),
        rate_limiter: devinorium::security::RateLimiter::new(500, 2.0),
        speech: devinorium::speech::SpeechService::production(
            &cfg,
            database.clone(),
            reqwest::Client::new(),
        ),
        browser_sessions: devinorium::browser_sessions::BrowserSessions::default(),
        computer: devinorium::computer::ComputerUse::new(),
        tunnels: devinorium::federation_tunnel::TunnelRegistry::default(),
        ssh_transports: devinorium::ssh_transport::SshTransportRegistry::default(),
        machine_sharing: devinorium::machine_sharing::MachineSharing::default(),
        local_webui: devinorium::local_webui::LocalWebuiControl::default(),
    };
    (state, database)
}

async fn make_app() -> (Router, db::Db) {
    let (state, database) = app_state().await;
    (devinorium::build_app(state), database)
}

/// Seed a batch of messages for a thread in a single transaction so the tests
/// do not pay the cost of a separate SQLite fsync for every insert.
async fn seed_messages(db: &db::Db, thread_id: &str, count: usize, content_prefix: &str) {
    let mut conn = db.pool().acquire().await.expect("acquire db connection");
    sqlx::query("BEGIN")
        .execute(&mut *conn)
        .await
        .expect("begin transaction");

    for i in 0..count {
        let role = if i % 2 == 0 { "user" } else { "assistant" };
        let turn_id = (i / 2 + 1) as i64;
        sqlx::query(
            "INSERT INTO messages (thread_id, role, content, thinking, parts, attachments, model, turn_id, seq)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
        )
        .bind(thread_id)
        .bind(role)
        .bind(format!("{content_prefix}{i}"))
        .bind::<Option<String>>(None)
        .bind("[]")
        .bind("[]")
        .bind("")
        .bind(turn_id)
        .bind((i + 1) as i64)
        .execute(&mut *conn)
        .await
        .expect("insert message");
    }

    sqlx::query("COMMIT")
        .execute(&mut *conn)
        .await
        .expect("commit transaction");

    if count >= 1000 {
        let _ = sqlx::query("PRAGMA wal_checkpoint(PASSIVE)")
            .execute(&mut *conn)
            .await;
    }
}

async fn make_app_with_delay(delay_ms: u64) -> (Router, db::Db) {
    let (mut state, database) = app_state().await;
    state.provider = Arc::new(StubProvider { delay_ms }) as Arc<dyn Provider>;
    (devinorium::build_app(state), database)
}

async fn login_as(app: &Router, username: &str, password: &str) -> String {
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/auth/login")
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("content-type", "application/json")
                .body(Body::from(format!(
                    r#"{{"username":"{username}","password":"{password}"}}"#
                )))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let sc = resp.headers().get("set-cookie").unwrap().to_str().unwrap();
    sc.split(';').next().unwrap().to_string()
}

async fn login(app: &Router) -> String {
    login_as(app, "owner", "supersecret123").await
}

async fn create_user(app: &Router, owner_cookie: &str, username: &str, password: &str) -> i64 {
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/users",
            owner_cookie,
            &format!(r#"{{"username":"{username}","password":"{password}"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    serde_json::from_str::<serde_json::Value>(&body).unwrap()["id"]
        .as_i64()
        .unwrap()
}

fn authed(method: &str, uri: &str, cookie: &str, body: &str) -> Request<Body> {
    let mut b = Request::builder()
        .method(method)
        .uri(uri)
        .header(header::HOST, "localhost")
        .header(header::ORIGIN, "http://localhost")
        .header("cookie", cookie);
    if !body.is_empty() {
        b = b.header("content-type", "application/json");
    }
    b.body(Body::from(body.to_string())).unwrap()
}

async fn body_str(b: Body) -> String {
    let bytes = to_bytes(b, 1024 * 1024).await.unwrap();
    String::from_utf8(bytes.to_vec()).unwrap()
}

async fn request_status(
    app: Router,
    cookie: &str,
    method: &str,
    uri: &str,
    body: &str,
) -> StatusCode {
    app.oneshot(authed(method, uri, cookie, body))
        .await
        .unwrap()
        .status()
}

async fn create_project(app: &Router, cookie: &str) -> i64 {
    let suffix = Uuid::new_v4();
    let body = format!(r#"{{"name":"test-project-{suffix}","path":"test-project-{suffix}"}}"#);
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/projects", cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    serde_json::from_str::<serde_json::Value>(&body).unwrap()["id"]
        .as_i64()
        .unwrap()
}

async fn make_thread(app: &Router, cookie: &str, project_id: i64, title: &str) -> String {
    make_thread_with_model(app, cookie, project_id, title, None).await
}

async fn make_thread_with_model(
    app: &Router,
    cookie: &str,
    project_id: i64,
    title: &str,
    model: Option<&str>,
) -> String {
    let mut payload = serde_json::json!({"project_id": project_id, "title": title});
    if let Some(model) = model {
        payload["model"] = model.into();
    }
    let body = payload.to_string();
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/threads", cookie, &body))
        .await
        .unwrap();
    assert_eq!(
        resp.status(),
        StatusCode::CREATED,
        "make_thread failed: {}",
        body_str(resp.into_body()).await
    );
    let body = body_str(resp.into_body()).await;
    serde_json::from_str::<serde_json::Value>(&body).unwrap()["id"]
        .as_str()
        .unwrap()
        .to_string()
}

/// Poll `GET /api/threads/{tid}/run` until `pred` matches the response body.
/// Runs are registered asynchronously once the send request reaches the
/// runner, so fixed sleeps can lose the race on a slow or loaded machine.
/// Panics after ~10s with the last observed body instead of letting a later
/// assertion fail on a stale state.
async fn wait_for_run(
    app: &Router,
    cookie: &str,
    tid: &str,
    pred: impl Fn(&str) -> bool,
) -> String {
    let mut body = String::new();
    for _ in 0..200 {
        let resp = app
            .clone()
            .oneshot(authed(
                "GET",
                &format!("/api/threads/{tid}/run"),
                cookie,
                "",
            ))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::OK);
        body = body_str(resp.into_body()).await;
        if pred(&body) {
            return body;
        }
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
    }
    panic!("run for thread {tid} never reached the expected state; last body: {body}");
}

#[tokio::test]
async fn models_list() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/models", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("stub-1"), "body: {body}");
    assert!(body.contains("Stub Two"), "body: {body}");
}

#[tokio::test]
async fn thread_create_get_list_delete() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;

    // Create a thread.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"title":"My Thread"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(
        resp.status(),
        StatusCode::CREATED,
        "thread create failed: {}",
        body_str(resp.into_body()).await
    );
    let body = body_str(resp.into_body()).await;
    let created: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert_eq!(created["model"], "");
    let tid = created["id"].as_str().unwrap().to_string();

    // Get it back.
    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("My Thread"), "body: {body}");

    // List.
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/threads", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(
        !body.contains("\"tags\""),
        "list should not include tags: {body}"
    );

    // Rename.
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            r#"{"title":"Renamed"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    // Delete.
    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            &format!("/api/threads/{tid}"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
}

#[tokio::test]
async fn thread_permissions_crud() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;

    // Create with a permission allowlist.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"permission_mode":"bypass","permissions":"Exec(curl), Fetch(**)"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let tid: String = serde_json::from_str::<serde_json::Value>(&body).unwrap()["id"]
        .as_str()
        .unwrap()
        .to_string();
    assert!(
        body.contains("Exec(curl)"),
        "created thread should expose permissions: {body}"
    );

    // Update and clear.
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            r#"{"permissions":""}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(
        !body.contains("Exec(curl)"),
        "cleared permissions should not appear: {body}"
    );
}

#[tokio::test]
async fn thread_model_update() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"model":"glm-5-2"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let tid: String = serde_json::from_str::<serde_json::Value>(&body).unwrap()["id"]
        .as_str()
        .unwrap()
        .to_string();
    assert!(body.contains("glm-5-2"), "body: {body}");

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            r#"{"model":"swe-1-7"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(
        body.contains("swe-1-7"),
        "updated model should persist: {body}"
    );
}

#[tokio::test]
async fn thread_reasoning_effort_round_trips() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"model":"gpt-test","reasoning_effort":"high"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let tid: String = serde_json::from_str::<serde_json::Value>(&body).unwrap()["id"]
        .as_str()
        .unwrap()
        .to_string();
    assert!(
        body.contains(r#""reasoning_effort":"high""#),
        "created thread should carry the effort: {body}"
    );

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            r#"{"reasoning_effort":"low"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(
        body.contains(r#""reasoning_effort":"low""#),
        "updated effort should persist: {body}"
    );

    // An empty string clears the stored effort.
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            r#"{"reasoning_effort":""}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    assert!(
        body.contains(r#""reasoning_effort":""#),
        "cleared effort should persist: {body}"
    );
}

#[tokio::test]
async fn assistant_message_inherits_updated_model() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            r#"{"model":"swe-1-7"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let boundary = "----modelboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\nHello\r\n--{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    // The SSE stream ends when the run closes, so draining it waits for the
    // provider turn to finish before we check persisted state.
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("event: done"), "body: {body}");

    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(msgs.len(), 2);
    assert_eq!(msgs[1].role, "assistant");
    assert_eq!(msgs[1].model, "swe-1-7");
}

#[tokio::test]
async fn thread_pin_success_and_sorts_first() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;

    let tid_a = make_thread(&app, &cookie, pid, "Thread A").await;
    // Give the first thread a message so creating the second one does not
    // delete the empty draft.
    seed_messages(&db, &tid_a, 1, "msg-a").await;
    let _tid_b = make_thread(&app, &cookie, pid, "Thread B").await;

    // Pin the first thread.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/threads/{tid_a}/pin"),
            &cookie,
            r#"{"pinned":true}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    // The thread detail reflects the pin.
    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid_a}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains(r#""pinned":true"#), "body: {body}");

    // Listing all threads puts the pinned one first.
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/threads", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let list: Vec<serde_json::Value> = serde_json::from_str(&body).unwrap();
    assert_eq!(list.len(), 2);
    assert!(list[0]["pinned"].as_bool().unwrap());
    assert_eq!(list[0]["id"].as_str().unwrap(), tid_a);

    // Listing the project's threads also puts the pinned one first.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/threads"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let list: Vec<serde_json::Value> = serde_json::from_str(&body).unwrap();
    assert!(list[0]["pinned"].as_bool().unwrap());
    assert_eq!(list[0]["id"].as_str().unwrap(), tid_a);
}

#[tokio::test]
async fn thread_unpin_success() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/threads/{tid}/pin"),
            &cookie,
            r#"{"pinned":true}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/threads/{tid}/pin"),
            &cookie,
            r#"{"pinned":false}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains(r#""pinned":false"#), "body: {body}");
}

/// Insert one message with the given role directly into the database.
async fn seed_message(db: &db::Db, thread_id: &str, role: &str) {
    sqlx::query(
        "INSERT INTO messages (thread_id, role, content, thinking, parts, attachments, model, turn_id, seq)
         VALUES (?, ?, 'm', NULL, '[]', '[]', '', 1, 1)",
    )
    .bind(thread_id)
    .bind(role)
    .execute(db.pool())
    .await
    .expect("insert message");
}

/// Read the `unread` flag off the thread list payload. The detail endpoint
/// watermarks a thread as seen on fetch, so it cannot be used to observe
/// the flag.
async fn thread_unread(app: &Router, cookie: &str, tid: &str) -> bool {
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/threads", cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let list: Vec<serde_json::Value> = serde_json::from_str(&body).unwrap();
    list.iter().find(|t| t["id"] == tid).unwrap()["unread"]
        .as_bool()
        .unwrap()
}

#[tokio::test]
async fn thread_viewed_watermark_tracks_unread_output() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    // An empty thread, and one holding only a user prompt, are not unread.
    assert!(!thread_unread(&app, &cookie, &tid).await);
    seed_message(&db, &tid, "user").await;
    assert!(!thread_unread(&app, &cookie, &tid).await);

    // An assistant reply flags the thread as unread.
    seed_message(&db, &tid, "assistant").await;
    assert!(thread_unread(&app, &cookie, &tid).await);

    // Marking the thread viewed clears the flag.
    let status = request_status(
        app.clone(),
        &cookie,
        "POST",
        &format!("/api/threads/{tid}/viewed"),
        "",
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert!(!thread_unread(&app, &cookie, &tid).await);

    // Fetching the thread detail (what the UI does when a thread is opened)
    // clears it too: the response reports read and the flag stays down.
    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    assert_eq!(
        serde_json::from_str::<serde_json::Value>(&body).unwrap()["thread"]["unread"],
        serde_json::Value::Bool(false),
        "body: {body}"
    );

    // Output landing after the watermark flags it again.
    seed_message(&db, &tid, "assistant").await;
    assert!(thread_unread(&app, &cookie, &tid).await);
}

#[tokio::test]
async fn thread_viewed_requires_an_existing_owned_thread() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    // An unknown thread id is a 404.
    let status = request_status(
        app.clone(),
        &cookie,
        "POST",
        "/api/threads/does-not-exist/viewed",
        "",
    )
    .await;
    assert_eq!(status, StatusCode::NOT_FOUND);

    // Another user's thread is a 404 as well.
    create_user(&app, &cookie, "other", "otherpass123").await;
    let other = login_as(&app, "other", "otherpass123").await;
    let status = request_status(
        app.clone(),
        &other,
        "POST",
        &format!("/api/threads/{tid}/viewed"),
        "",
    )
    .await;
    assert_eq!(status, StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn thread_no_op_pin_does_not_update_updated_at() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let first = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/threads/{tid}/pin"),
            &cookie,
            r#"{"pinned":true}"#,
        ))
        .await
        .unwrap();
    assert_eq!(first.status(), StatusCode::OK);
    let body = body_str(first.into_body()).await;
    let first_v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let first_updated = first_v["updated_at"].as_str().unwrap();

    let second = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/threads/{tid}/pin"),
            &cookie,
            r#"{"pinned":true}"#,
        ))
        .await
        .unwrap();
    assert_eq!(second.status(), StatusCode::OK);
    let body = body_str(second.into_body()).await;
    let second_v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let second_updated = second_v["updated_at"].as_str().unwrap();

    assert_eq!(first_updated, second_updated);
}

#[tokio::test]
async fn thread_pin_is_isolated_between_users() {
    let (app, _db) = make_app().await;
    let owner_cookie = login(&app).await;
    create_user(&app, &owner_cookie, "alice", "alicepass123").await;
    let pid = create_project(&app, &owner_cookie).await;
    let tid = make_thread(&app, &owner_cookie, pid, "T").await;

    let alice_cookie = login_as(&app, "alice", "alicepass123").await;
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/threads/{tid}/pin"),
            &alice_cookie,
            r#"{"pinned":true}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn thread_send_uses_stub_provider_and_persists_messages() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread_with_model(&app, &cookie, pid, "T", Some("stub-1")).await;

    // Send a message (multipart).
    let boundary = "----testboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\nHello world\r\n--{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("echo: Hello world (code)"), "body: {body}");
    assert!(
        !body.contains("reasoning about the prompt in code mode"),
        "body: {body}"
    );

    // Verify messages persisted in DB.
    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(msgs.len(), 2);
    assert_eq!(msgs[0].role, "user");
    assert_eq!(msgs[0].content, "Hello world");
    assert_eq!(msgs[1].role, "assistant");
    assert_eq!(msgs[1].content, "echo: Hello world (code)");
    assert_eq!(
        msgs[1].model, "stub-1",
        "assistant message should store thread model"
    );
    assert!(msgs[1]
        .thinking
        .as_ref()
        .is_some_and(|s| s == "reasoning about the prompt in code mode"));

    // Thread now has a session id.
    let thread = db.get_thread(&tid, 1).await.unwrap().unwrap();
    assert!(thread.devin_session_id.is_some());
}

#[tokio::test]
async fn send_accepts_an_attachment_without_prompt_text() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "image only").await;

    let png = [137, 80, 78, 71, 13, 10, 26, 10];
    let resp = send_with_file(&app, &cookie, &tid, "", "shot.png", "image/png", &png).await;
    assert_eq!(resp.status(), StatusCode::OK);
    body_str(resp.into_body()).await;

    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(msgs[0].content, "");
    let atts: serde_json::Value = serde_json::from_str(&msgs[0].attachments).unwrap();
    assert_eq!(atts[0]["filename"], "shot.png");
    assert_eq!(atts[0]["mime"], "image/png");
}

#[tokio::test]
async fn message_attachments_are_stored_and_served() {
    use base64::Engine;

    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let png: &[u8] = &[137, 80, 78, 71, 13, 10, 26, 10, 1, 2, 3];
    let boundary = "----attachmentboundary";
    let mut body: Vec<u8> = Vec::new();
    body.extend_from_slice(
        format!(
            "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\nwith image\r\n"
        )
        .as_bytes(),
    );
    body.extend_from_slice(
        format!(
            "--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"shot.png\"\r\nContent-Type: image/png\r\n\r\n"
        )
        .as_bytes(),
    );
    body.extend_from_slice(png);
    body.extend_from_slice(
        format!(
            "\r\n--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"note.txt\"\r\nContent-Type: text/plain\r\n\r\nhello note\r\n"
        )
        .as_bytes(),
    );
    body.extend_from_slice(format!("--{boundary}--\r\n").as_bytes());

    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    // The user message metadata carries filename, mime, and blob index for
    // each uploaded file, in upload order.
    let msgs = db.list_messages(&tid).await.unwrap();
    let atts: serde_json::Value = serde_json::from_str(&msgs[0].attachments).unwrap();
    assert_eq!(atts[0]["filename"], "shot.png");
    assert_eq!(atts[0]["mime"], "image/png");
    assert_eq!(atts[0]["index"], 0);
    assert_eq!(atts[1]["filename"], "note.txt");
    assert_eq!(atts[1]["index"], 1);
    let mid = msgs[0].id;

    // The attachment endpoint returns the stored bytes as base64.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/messages/{mid}/attachments/0"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let j: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert_eq!(j["filename"], "shot.png");
    assert_eq!(j["mime"], "image/png");
    let decoded = base64::engine::general_purpose::STANDARD
        .decode(j["base64"].as_str().unwrap())
        .unwrap();
    assert_eq!(decoded, png);

    // Index 1 serves the second upload's bytes.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/messages/{mid}/attachments/1"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let j: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert_eq!(j["filename"], "note.txt");
    assert_eq!(
        base64::engine::general_purpose::STANDARD
            .decode(j["base64"].as_str().unwrap())
            .unwrap(),
        b"hello note"
    );

    // Unknown index, unknown message, and another thread all 404.
    for uri in [
        format!("/api/threads/{tid}/messages/{mid}/attachments/9"),
        format!("/api/threads/{tid}/messages/999999/attachments/0"),
        format!("/api/threads/other/messages/{mid}/attachments/0"),
    ] {
        let resp = app
            .clone()
            .oneshot(authed("GET", &uri, &cookie, ""))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::NOT_FOUND, "uri: {uri}");
    }

    // Another user cannot read the blob even with a valid thread/message.
    create_user(&app, &cookie, "bob", "bobpass12345").await;
    let bob_cookie = login_as(&app, "bob", "bobpass12345").await;
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/messages/{mid}/attachments/0"),
            &bob_cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);

    // Deleting the message cascades the blob away.
    db.delete_message(mid).await.unwrap();
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/messages/{mid}/attachments/0"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn thread_send_persists_partial_output_on_provider_error() {
    let (app, db) = make_app_with_provider(Arc::new(FailingProvider) as Arc<dyn Provider>).await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "F").await;

    let boundary = "----failboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\nHello world\r\n--{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    // A mid-run provider failure surfaces as an error event on the stream.
    assert!(body.contains("event: error"), "body: {body}");
    assert!(body.contains("provider crashed"), "body: {body}");

    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(
        msgs.len(),
        3,
        "expected user, partial assistant, and error messages"
    );
    assert_eq!(msgs[0].role, "user");
    assert_eq!(msgs[0].content, "Hello world");
    assert_eq!(msgs[1].role, "assistant");
    assert_eq!(msgs[1].content, "partial reply");
    assert!(msgs[1]
        .thinking
        .as_ref()
        .is_some_and(|s| s == "thinking about it"));
    assert_eq!(msgs[2].role, "error");
    assert!(msgs[2].content.contains("provider crashed"));

    let thread = db.get_thread(&tid, 1).await.unwrap().unwrap();
    assert_eq!(
        thread.devin_session_id.as_deref(),
        Some("failing-session-11"),
        "session id should be persisted before prompt fails"
    );
}

#[tokio::test]
async fn thread_send_streams_reply_as_sse() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread_with_model(&app, &cookie, pid, "T", Some("stub-1")).await;

    let boundary = "----streamboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\nHello world\r\n--{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    assert_eq!(
        resp.headers()
            .get("content-type")
            .unwrap()
            .to_str()
            .unwrap(),
        "text/event-stream"
    );

    let body = body_str(resp.into_body()).await;
    assert!(body.contains("event: user_message"), "body: {body}");
    assert!(body.contains("event: part"), "body: {body}");
    assert!(body.contains("event: done"), "body: {body}");

    let part_positions: Vec<usize> = body.match_indices("event: part").map(|(i, _)| i).collect();
    assert_eq!(part_positions.len(), 2, "expected two visible part events");
    let done_pos = body.find("event: done").expect("done event");
    assert!(
        part_positions.last().unwrap() < &done_pos,
        "parts should come before done"
    );

    let part_blocks = body
        .split("\n\n")
        .filter(|b| b.contains("event: part"))
        .collect::<Vec<_>>();
    assert_eq!(part_blocks.len(), 2);
    let part_types: Vec<String> = part_blocks
        .iter()
        .map(|b| {
            let data = b
                .lines()
                .find(|l| l.starts_with("data: "))
                .expect("part data");
            let json: serde_json::Value =
                serde_json::from_str(&data[6..]).expect("valid part json");
            json["type"].as_str().unwrap_or("").to_string()
        })
        .collect();
    assert_eq!(part_types, vec!["tool_call", "text"]);

    assert!(
        !body.contains("reasoning about the prompt"),
        "thinking content should not stream to the client: {body}"
    );
    let thinking_states: Vec<&str> = body
        .split("\n\n")
        .filter(|b| b.contains("event: thinking_active"))
        .map(|b| {
            b.lines()
                .find(|l| l.starts_with("data: "))
                .map(|l| &l[6..])
                .expect("thinking_active data")
        })
        .collect();
    assert_eq!(thinking_states, vec!["true", "false"]);

    let tool_call_block = part_blocks
        .iter()
        .find(|b| b.contains("\"type\":\"tool_call"))
        .expect("tool_call block");
    let tool_call_data = tool_call_block
        .lines()
        .find(|l| l.starts_with("data: "))
        .expect("tool_call data");
    let tool_call_json: serde_json::Value =
        serde_json::from_str(&tool_call_data[6..]).expect("valid tool_call json");
    assert_eq!(tool_call_json["title"], "Stub tool");
    assert_eq!(tool_call_json["kind"], "execute");
    assert_eq!(tool_call_json["status"], "completed");

    let done_block = body
        .split("\n\n")
        .find(|b| b.contains("event: done"))
        .expect("done block");
    let done_data = done_block
        .lines()
        .find(|l| l.starts_with("data: "))
        .expect("done data");
    let done_json: serde_json::Value =
        serde_json::from_str(&done_data[6..]).expect("valid done json");
    assert_eq!(done_json["role"], "assistant");
    assert_eq!(done_json["content"], "echo: Hello world (code)");
    assert_eq!(done_json["model"], "stub-1");
    assert!(done_json["thinking"].is_null());
    assert!(done_json["parts"]
        .as_array()
        .unwrap()
        .iter()
        .all(|p| p["type"] != "thinking"));

    // Verify messages persisted in DB.
    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(msgs.len(), 2);
    assert_eq!(msgs[0].role, "user");
    assert_eq!(msgs[0].content, "Hello world");
    assert_eq!(msgs[1].role, "assistant");
    assert_eq!(msgs[1].content, "echo: Hello world (code)");
    assert_eq!(msgs[1].model, "stub-1");
    assert!(msgs[1]
        .thinking
        .as_ref()
        .is_some_and(|s| s == "reasoning about the prompt in code mode"));
}

#[tokio::test]
async fn thread_send_stream_echoes_client_message_id() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let boundary = "----clientidboundary";
    let body = format!(
        "--{boundary}\r\n\
        Content-Disposition: form-data; name=\"prompt\"\r\n\r\n\
        Hello world\r\n\
        --{boundary}\r\n\
        Content-Disposition: form-data; name=\"client_message_id\"\r\n\r\n\
        cm-abc-123\r\n\
        --{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let body = body_str(resp.into_body()).await;
    let user_block = body
        .split("\n\n")
        .find(|b| b.contains("event: user_message"))
        .expect("user_message block");
    let user_data = user_block
        .lines()
        .find(|l| l.starts_with("data: "))
        .expect("user_message data");
    let user_json: serde_json::Value =
        serde_json::from_str(&user_data[6..]).expect("valid user json");
    assert_eq!(user_json["role"], "user");
    assert_eq!(user_json["client_message_id"], "cm-abc-123");

    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(msgs.len(), 2);
    assert_eq!(msgs[0].role, "user");
    assert_eq!(msgs[0].client_message_id.as_deref(), Some("cm-abc-123"));
}

#[tokio::test]
async fn thread_send_context_paths_resolve_and_augment_prompt() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    // Find the project's on-disk root and put a file in it.
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/projects", &cookie, ""))
        .await
        .unwrap();
    let projects: serde_json::Value =
        serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    let project_path = projects
        .as_array()
        .unwrap()
        .iter()
        .find(|p| p["id"].as_i64() == Some(pid))
        .unwrap()["path"]
        .as_str()
        .unwrap()
        .to_string();
    std::fs::create_dir_all(format!("{project_path}/docs")).unwrap();
    std::fs::write(format!("{project_path}/note.txt"), "hi").unwrap();

    let context_paths = serde_json::json!([
        {"path": "note.txt", "is_dir": false},
        {"path": "docs", "is_dir": true},
        // Traversal is dropped, not rejected.
        {"path": "../outside.txt", "is_dir": false},
    ]);
    let boundary = "----ctxboundary";
    let body = format!(
        "--{boundary}\r\n\
        Content-Disposition: form-data; name=\"prompt\"\r\n\r\n\
        Hello world\r\n\
        --{boundary}\r\n\
        Content-Disposition: form-data; name=\"context_paths\"\r\n\r\n\
        {context_paths}\r\n\
        --{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let body = body_str(resp.into_body()).await;
    let done_block = body
        .split("\n\n")
        .find(|b| b.contains("event: done"))
        .expect("done block");
    let done_data = done_block
        .lines()
        .find(|l| l.starts_with("data: "))
        .expect("done data");
    let done_json: serde_json::Value =
        serde_json::from_str(&done_data[6..]).expect("valid done json");
    let reply = done_json["content"].as_str().unwrap();

    // The stub echoes the effective prompt: it must list the resolved
    // absolute paths, and must not mention the traversal attempt.
    let note_abs = format!("{project_path}/note.txt");
    let docs_abs = format!("{project_path}/docs");
    let canonical_note = std::fs::canonicalize(&note_abs).unwrap();
    let canonical_docs = std::fs::canonicalize(&docs_abs).unwrap();
    assert!(
        reply.contains(&format!("note.txt: {} (file)", canonical_note.display())),
        "reply: {reply}"
    );
    assert!(
        reply.contains(&format!("docs: {} (directory)", canonical_docs.display())),
        "reply: {reply}"
    );
    assert!(!reply.contains("outside.txt"), "reply: {reply}");

    wait_for_run(&app, &cookie, &tid, |body| {
        body.contains(r#""status":"completed""#)
            || body.contains(r#""status":"failed""#)
            || body.contains(r#""status":"stopped""#)
    })
    .await;

    // The user message persists path refs as attachment metadata chips.
    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(msgs.len(), 2);
    let atts: serde_json::Value = serde_json::from_str(&msgs[0].attachments).unwrap();
    let atts = atts.as_array().unwrap();
    assert_eq!(atts.len(), 2);
    assert_eq!(atts[0]["kind"], "path");
    assert_eq!(atts[0]["filename"], "note.txt");
    assert_eq!(atts[0]["is_dir"], false);
    assert_eq!(atts[1]["filename"], "docs");
    assert_eq!(atts[1]["is_dir"], true);
}

#[tokio::test]
async fn thread_send_context_paths_only_is_a_valid_message() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    // "New thread" keeps title_user_set = 0 so auto-titling applies.
    let tid = make_thread(&app, &cookie, pid, "New thread").await;

    let boundary = "----ctxonlyboundary";
    let context_paths = serde_json::json!([{"path": "src", "is_dir": true}]);
    let body = format!(
        "--{boundary}\r\n\
        Content-Disposition: form-data; name=\"context_paths\"\r\n\r\n\
        {context_paths}\r\n\
        --{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    // Draining the SSE body waits for the run to close; done proves the
    // provider turn succeeded rather than failing into an error message.
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("event: done"), "body: {body}");

    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(msgs.len(), 2);
    assert_eq!(msgs[0].content, "");
    assert_eq!(msgs[1].role, "assistant");
    let atts: serde_json::Value = serde_json::from_str(&msgs[0].attachments).unwrap();
    assert_eq!(atts[0]["filename"], "src");

    // The thread is titled after the first referenced path.
    let thread = db.get_thread(&tid, 1).await.unwrap().unwrap();
    assert_eq!(thread.title, "src");
}

#[tokio::test]
async fn thread_send_all_dropped_context_paths_is_rejected() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    // Only traversal attempts: everything is dropped, leaving an empty
    // prompt, so the send must be rejected rather than run a blank turn.
    let boundary = "----ctxdropboundary";
    let context_paths = serde_json::json!([
        {"path": "../outside.txt", "is_dir": false},
        {"path": ".git/config", "is_dir": false}
    ]);
    let body = format!(
        "--{boundary}\r\n\
        Content-Disposition: form-data; name=\"context_paths\"\r\n\r\n\
        {context_paths}\r\n\
        --{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

    let msgs = db.list_messages(&tid).await.unwrap();
    assert!(msgs.is_empty());
}

#[tokio::test]
async fn thread_send_rejects_invalid_context_paths() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let boundary = "----ctxbadboundary";
    let body = format!(
        "--{boundary}\r\n\
        Content-Disposition: form-data; name=\"prompt\"\r\n\r\n\
        Hi\r\n\
        --{boundary}\r\n\
        Content-Disposition: form-data; name=\"context_paths\"\r\n\r\n\
        not json\r\n\
        --{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn thread_send_referenced_thread_adds_transcript_context() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let ref_tid = make_thread(&app, &cookie, pid, "Design notes").await;
    seed_messages(&db, &ref_tid, 4, "design fact ").await;
    sqlx::query("UPDATE messages SET thinking = 'design reasoning' WHERE thread_id = ? AND role = 'assistant'")
        .bind(&ref_tid)
        .execute(db.pool())
        .await
        .expect("seed thinking");
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let boundary = "----trefboundary";
    // The target thread's own id is included on purpose: a self-reference
    // must be dropped, not echoed back as context.
    let body = format!(
        "--{boundary}\r\n\
        Content-Disposition: form-data; name=\"prompt\"\r\n\r\n\
        Summarize\r\n\
        --{boundary}\r\n\
        Content-Disposition: form-data; name=\"referenced_thread_ids\"\r\n\r\n\
        [\"{ref_tid}\",\"{tid}\"]\r\n\
        --{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let body = body_str(resp.into_body()).await;
    let done_block = body
        .split("\n\n")
        .find(|b| b.contains("event: done"))
        .expect("done block");
    let done_data = done_block
        .lines()
        .find(|l| l.starts_with("data: "))
        .expect("done data");
    let done_json: serde_json::Value =
        serde_json::from_str(&done_data[6..]).expect("valid done json");
    let reply = done_json["content"].as_str().unwrap();

    // The stub echoes the effective prompt: the referenced thread's title
    // and transcript must be in there.
    assert!(reply.contains("Thread \"Design notes\""), "reply: {reply}");
    assert!(reply.contains("user: design fact 0"), "reply: {reply}");
    assert!(reply.contains("assistant: design fact 1"), "reply: {reply}");
    assert!(
        reply.contains("assistant thinking: design reasoning"),
        "reply: {reply}"
    );

    wait_for_run(&app, &cookie, &tid, |body| {
        body.contains(r#""status":"completed""#)
            || body.contains(r#""status":"failed""#)
            || body.contains(r#""status":"stopped""#)
    })
    .await;

    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(msgs.len(), 2);
    // The stored user message keeps only the original prompt.
    assert_eq!(msgs[0].content, "Summarize");
    let atts: serde_json::Value = serde_json::from_str(&msgs[0].attachments).unwrap();
    let atts = atts.as_array().unwrap();
    // Only the real reference survives; the self-reference was dropped.
    assert_eq!(atts.len(), 1);
    assert_eq!(atts[0]["kind"], "thread");
    assert_eq!(atts[0]["filename"], "Design notes");
    assert_eq!(atts[0]["thread_id"], ref_tid);
}

#[tokio::test]
async fn thread_send_referenced_thread_of_other_user_is_dropped() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    create_user(&app, &cookie, "alice", "alice-secret-123").await;
    let alice_cookie = login_as(&app, "alice", "alice-secret-123").await;
    let alice_pid = create_project(&app, &alice_cookie).await;
    let alice_tid = make_thread(&app, &alice_cookie, alice_pid, "Alice secret").await;
    seed_messages(&db, &alice_tid, 2, "secret payload ").await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let boundary = "----trefotherboundary";
    let body = format!(
        "--{boundary}\r\n\
        Content-Disposition: form-data; name=\"prompt\"\r\n\r\n\
        Hello\r\n\
        --{boundary}\r\n\
        Content-Disposition: form-data; name=\"referenced_thread_ids\"\r\n\r\n\
        [\"{alice_tid}\"]\r\n\
        --{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let body = body_str(resp.into_body()).await;
    let done_block = body
        .split("\n\n")
        .find(|b| b.contains("event: done"))
        .expect("done block");
    let done_data = done_block
        .lines()
        .find(|l| l.starts_with("data: "))
        .expect("done data");
    let done_json: serde_json::Value =
        serde_json::from_str(&done_data[6..]).expect("valid done json");
    let reply = done_json["content"].as_str().unwrap();

    // Nothing from the other user's thread may leak into the prompt.
    assert!(!reply.contains("secret"), "reply: {reply}");
    assert!(
        !reply.contains("referenced these threads"),
        "reply: {reply}"
    );

    wait_for_run(&app, &cookie, &tid, |body| {
        body.contains(r#""status":"completed""#)
            || body.contains(r#""status":"failed""#)
            || body.contains(r#""status":"stopped""#)
    })
    .await;

    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(msgs.len(), 2);
    let atts: serde_json::Value = serde_json::from_str(&msgs[0].attachments).unwrap();
    assert!(atts
        .as_array()
        .unwrap()
        .iter()
        .all(|a| a["kind"] != "thread"));
}

#[tokio::test]
async fn thread_send_referenced_thread_caps_context_budget() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let ref_tid = make_thread(&app, &cookie, pid, "Verbose").await;

    // Ten ~600-char messages: ~6k of context, over the 4000-char budget.
    // The tail must survive while the oldest messages are cut.
    let mut conn = db.pool().acquire().await.unwrap();
    for i in 0..10 {
        let role = if i % 2 == 0 { "user" } else { "assistant" };
        sqlx::query(
            "INSERT INTO messages (thread_id, role, content, thinking, parts, attachments, model, turn_id, seq)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
        )
        .bind(&ref_tid)
        .bind(role)
        .bind(format!("msg{i}-{}", "b".repeat(600)))
        .bind::<Option<String>>(None)
        .bind("[]")
        .bind("[]")
        .bind("")
        .bind(i as i64 + 1)
        .bind(i as i64 + 1)
        .execute(&mut *conn)
        .await
        .unwrap();
    }
    drop(conn);

    let tid = make_thread(&app, &cookie, pid, "T").await;

    let boundary = "----trefcapboundary";
    let body = format!(
        "--{boundary}\r\n\
        Content-Disposition: form-data; name=\"prompt\"\r\n\r\n\
        Summarize\r\n\
        --{boundary}\r\n\
        Content-Disposition: form-data; name=\"referenced_thread_ids\"\r\n\r\n\
        [\"{ref_tid}\"]\r\n\
        --{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let body = body_str(resp.into_body()).await;
    let done_block = body
        .split("\n\n")
        .find(|b| b.contains("event: done"))
        .expect("done block");
    let done_data = done_block
        .lines()
        .find(|l| l.starts_with("data: "))
        .expect("done data");
    let done_json: serde_json::Value =
        serde_json::from_str(&done_data[6..]).expect("valid done json");
    let reply = done_json["content"].as_str().unwrap();

    assert!(reply.contains("msg9-"), "reply tail lost: {reply}");
    assert!(!reply.contains("msg0-"), "budget not applied: {reply}");

    wait_for_run(&app, &cookie, &tid, |body| {
        body.contains(r#""status":"completed""#)
            || body.contains(r#""status":"failed""#)
            || body.contains(r#""status":"stopped""#)
    })
    .await;
}

#[tokio::test]
async fn thread_send_rejects_invalid_referenced_thread_ids() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let boundary = "----trefbadboundary";
    let body = format!(
        "--{boundary}\r\n\
        Content-Disposition: form-data; name=\"prompt\"\r\n\r\n\
        Hi\r\n\
        --{boundary}\r\n\
        Content-Disposition: form-data; name=\"referenced_thread_ids\"\r\n\r\n\
        not json\r\n\
        --{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn thread_send_referenced_thread_only_is_a_valid_message() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let ref_tid = make_thread(&app, &cookie, pid, "Prior work").await;
    seed_messages(&db, &ref_tid, 2, "earlier ").await;
    let tid = make_thread(&app, &cookie, pid, "New thread").await;

    let boundary = "----trefonlyboundary";
    let body = format!(
        "--{boundary}\r\n\
        Content-Disposition: form-data; name=\"referenced_thread_ids\"\r\n\r\n\
        [\"{ref_tid}\"]\r\n\
        --{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("event: done"), "body: {body}");

    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(msgs.len(), 2);
    assert_eq!(msgs[0].content, "");
    assert_eq!(msgs[1].role, "assistant");
    let atts: serde_json::Value = serde_json::from_str(&msgs[0].attachments).unwrap();
    assert_eq!(atts[0]["kind"], "thread");

    // The thread is titled after the referenced thread.
    let thread = db.get_thread(&tid, 1).await.unwrap().unwrap();
    assert_eq!(thread.title, "Prior work");
}

#[tokio::test]
async fn thread_send_all_dropped_thread_refs_is_rejected() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    // No prompt and the only reference is a thread that does not exist:
    // everything is dropped, so the send is rejected rather than running a
    // blank turn.
    let boundary = "----trefdropboundary";
    let body = format!(
        "--{boundary}\r\n\
        Content-Disposition: form-data; name=\"referenced_thread_ids\"\r\n\r\n\
        [\"does-not-exist\"]\r\n\
        --{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

    let msgs = db.list_messages(&tid).await.unwrap();
    assert!(msgs.is_empty());
}

#[tokio::test]
async fn thread_send_includes_client_message_id() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let boundary = "----clientidboundary2";
    let body = format!(
        "--{boundary}\r\n\
        Content-Disposition: form-data; name=\"prompt\"\r\n\r\n\
        Hello world\r\n\
        --{boundary}\r\n\
        Content-Disposition: form-data; name=\"client_message_id\"\r\n\r\n\
        cm-abc-456\r\n\
        --{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("event: done"), "body: {body}");

    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(msgs[0].client_message_id.as_deref(), Some("cm-abc-456"));
    assert_eq!(msgs[1].role, "assistant");
}

#[tokio::test]
async fn thread_send_stream_rejects_duplicate_client_message_id() {
    let (app, _db) = make_app_with_delay(5000).await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    fn send_body(client_id: &str) -> (String, String) {
        let boundary = "----dupstreamboundary";
        let body = format!(
            "--{boundary}\r\n\
            Content-Disposition: form-data; name=\"prompt\"\r\n\r\n\
            Hello world\r\n\
            --{boundary}\r\n\
            Content-Disposition: form-data; name=\"client_message_id\"\r\n\r\n\
            {client_id}\r\n\
            --{boundary}--\r\n"
        );
        (boundary.to_string(), body)
    }

    let (boundary, body) = send_body("cm-stream-dup-1");
    let first = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(first.status(), StatusCode::OK);

    // Wait for the first run to be registered so the duplicate is rejected.
    wait_for_run(&app, &cookie, &tid, |b| b.contains(r#""status":"running""#)).await;

    let (boundary, body) = send_body("cm-stream-dup-1");
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CONFLICT);
}

#[tokio::test]
async fn thread_send_stream_rolls_back_user_message_on_already_running() {
    let (app, db) = make_app_with_delay(5000).await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let first_cookie = cookie.clone();
    let first_tid = tid.clone();
    let first_app = app.clone();
    let first = tokio::spawn(async move {
        let boundary = "----firststreamboundary";
        let body = format!(
            "--{boundary}\r\n\
            Content-Disposition: form-data; name=\"prompt\"\r\n\r\n\
            First stream\r\n\
            --{boundary}--\r\n"
        );
        first_app
            .clone()
            .oneshot(
                Request::builder()
                    .method("POST")
                    .uri(format!("/api/threads/{first_tid}/send/stream"))
                    .header(header::HOST, "localhost")
                    .header(header::ORIGIN, "http://localhost")
                    .header("cookie", &first_cookie)
                    .header(
                        "content-type",
                        format!("multipart/form-data; boundary={boundary}"),
                    )
                    .body(Body::from(body))
                    .unwrap(),
            )
            .await
    });

    // Wait for the first stream to start and persist its user message.
    wait_for_run(&app, &cookie, &tid, |b| b.contains(r#""status":"running""#)).await;

    let boundary = "----secondstreamboundary";
    let body = format!(
        "--{boundary}\r\n\
        Content-Disposition: form-data; name=\"prompt\"\r\n\r\n\
        Second stream\r\n\
        --{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CONFLICT);

    // Only the first user message should be persisted; the second was rolled back.
    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(msgs.len(), 1);
    assert_eq!(msgs[0].content, "First stream");

    first.abort();
}

#[tokio::test]
async fn thread_stop_ends_active_run() {
    let (app, _db) = make_app_with_delay(5000).await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let boundary = "----stopboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\nHello world\r\n--{boundary}--\r\n"
    );

    let send_app = app.clone();
    let send_cookie = cookie.clone();
    let send_tid = tid.clone();
    let send_body = body.clone();
    let send_boundary = boundary.to_string();
    let send_task = tokio::spawn(async move {
        send_app
            .clone()
            .oneshot(
                Request::builder()
                    .method("POST")
                    .uri(format!("/api/threads/{send_tid}/send/stream"))
                    .header(header::HOST, "localhost")
                    .header(header::ORIGIN, "http://localhost")
                    .header("cookie", &send_cookie)
                    .header(
                        "content-type",
                        format!("multipart/form-data; boundary={send_boundary}"),
                    )
                    .body(Body::from(send_body))
                    .unwrap(),
            )
            .await
            .unwrap()
    });

    // Wait for the run to start.
    wait_for_run(&app, &cookie, &tid, |b| b.contains(r#""status":"running""#)).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/threads/{tid}/stop"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains(r#""status":"stopped""#), "body: {body}");

    let resp = send_task.await.unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("event: stopped"), "body: {body}");

    // The thread should still show a stopped run for a while.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/run"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains(r#""status":"stopped""#), "body: {body}");

    // No assistant message should have been persisted.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/messages"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains(r#""role":"user""#), "body: {body}");
    assert!(!body.contains(r#""role":"assistant""#), "body: {body}");

    // The turn is still closed out: a system marker keeps the trailing user
    // message from reading as "working" once the run record is gone, and
    // keeps the next boot's interrupted-run reconcile from mislabeling the
    // stop as a crash. It is written by the run task, so poll for it.
    let mut found = false;
    for _ in 0..200 {
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
        let resp = app
            .clone()
            .oneshot(authed(
                "GET",
                &format!("/api/threads/{tid}/messages"),
                &cookie,
                "",
            ))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::OK);
        let body = body_str(resp.into_body()).await;
        if body.contains(r#""role":"system""#) && body.contains("stopped by user") {
            found = true;
            break;
        }
    }
    assert!(
        found,
        "stopped run left the turn without a terminal message"
    );
}

#[tokio::test]
async fn thread_stop_closes_turn_when_provider_ignores_cancel() {
    let (mut state, _database) = app_state().await;
    state.provider = Arc::new(UncancellableStubProvider) as Arc<dyn Provider>;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let boundary = "----wedgedboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\nHello world\r\n--{boundary}--\r\n"
    );

    let send_app = app.clone();
    let send_cookie = cookie.clone();
    let send_tid = tid.clone();
    let send_task = tokio::spawn(async move {
        send_app
            .clone()
            .oneshot(
                Request::builder()
                    .method("POST")
                    .uri(format!("/api/threads/{send_tid}/send/stream"))
                    .header(header::HOST, "localhost")
                    .header(header::ORIGIN, "http://localhost")
                    .header("cookie", &send_cookie)
                    .header(
                        "content-type",
                        format!("multipart/form-data; boundary={boundary}"),
                    )
                    .body(Body::from(body))
                    .unwrap(),
            )
            .await
            .unwrap()
    });

    // Wait for the run to start, then stop it. The provider never answers
    // the cancel, so the runner hard-aborts the task ~10s later — before it
    // could persist a terminal row.
    wait_for_run(&app, &cookie, &tid, |b| b.contains(r#""status":"running""#)).await;
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/threads/{tid}/stop"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let resp = send_task.await.unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    // The stop watchdog notices the task died with the turn still open and
    // writes the stopped marker itself. Without it the trailing user
    // message would read as "working" forever. The abort deadline makes
    // this slow: allow ~30s.
    let mut found = false;
    for _ in 0..600 {
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
        let resp = app
            .clone()
            .oneshot(authed(
                "GET",
                &format!("/api/threads/{tid}/messages"),
                &cookie,
                "",
            ))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::OK);
        let body = body_str(resp.into_body()).await;
        if body.contains(r#""role":"system""#) && body.contains("stopped by user") {
            found = true;
            break;
        }
    }
    assert!(
        found,
        "hard-aborted run left the turn without a terminal message"
    );
}

#[tokio::test]
async fn thread_stop_persists_partial_output() {
    let (mut state, database) = app_state().await;
    state.provider = Arc::new(StreamingStubProvider) as Arc<dyn Provider>;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let boundary = "----stopboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\nHello world\r\n--{boundary}--\r\n"
    );

    let send_app = app.clone();
    let send_cookie = cookie.clone();
    let send_tid = tid.clone();
    let send_body = body.clone();
    let send_boundary = boundary.to_string();
    let _send_task = tokio::spawn(async move {
        send_app
            .clone()
            .oneshot(
                Request::builder()
                    .method("POST")
                    .uri(format!("/api/threads/{send_tid}/send/stream"))
                    .header(header::HOST, "localhost")
                    .header(header::ORIGIN, "http://localhost")
                    .header("cookie", &send_cookie)
                    .header(
                        "content-type",
                        format!("multipart/form-data; boundary={send_boundary}"),
                    )
                    .body(Body::from(send_body))
                    .unwrap(),
            )
            .await
            .unwrap()
    });

    // Wait for parts to appear in the run state.
    wait_for_run(&app, &cookie, &tid, |b| b.contains("partial reply")).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/threads/{tid}/stop"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    // The partial assistant message is persisted asynchronously after
    // the provider returns from graceful cancellation. Poll for it.
    let mut found = false;
    for _ in 0..200 {
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
        let resp = app
            .clone()
            .oneshot(authed(
                "GET",
                &format!("/api/threads/{tid}/messages"),
                &cookie,
                "",
            ))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::OK);
        let body = body_str(resp.into_body()).await;
        if body.contains(r#""role":"assistant""#) && body.contains("partial reply") {
            assert!(body.contains(r#""role":"user""#), "body: {body}");
            assert!(!body.contains("thinking about it"), "body: {body}");
            found = true;
            break;
        }
    }
    assert!(
        found,
        "partial assistant message was not persisted after stop"
    );

    drop(database);
}

#[tokio::test]
async fn thread_send_stream_uses_interaction_mode() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let boundary = "----modeboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\nHello world\r\n--{boundary}\r\nContent-Disposition: form-data; name=\"mode\"\r\n\r\nplan\r\n--{boundary}--\r\n"
    );

    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let body = body_str(resp.into_body()).await;
    let done_block = body
        .split("\n\n")
        .find(|b| b.contains("event: done"))
        .expect("done block");
    let done_data = done_block
        .lines()
        .find(|l| l.starts_with("data: "))
        .expect("done data");
    let done_json: serde_json::Value =
        serde_json::from_str(&done_data[6..]).expect("valid done json");
    assert_eq!(done_json["content"], "echo: Hello world (plan)");
}

#[tokio::test]
async fn thread_send_stream_defaults_interaction_mode_to_code() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let boundary = "----modeboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\nHello world\r\n--{boundary}--\r\n"
    );

    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let body = body_str(resp.into_body()).await;
    let done_block = body
        .split("\n\n")
        .find(|b| b.contains("event: done"))
        .expect("done block");
    let done_data = done_block
        .lines()
        .find(|l| l.starts_with("data: "))
        .expect("done data");
    let done_json: serde_json::Value =
        serde_json::from_str(&done_data[6..]).expect("valid done json");
    assert_eq!(done_json["content"], "echo: Hello world (code)");
}

#[tokio::test]
async fn thread_send_stream_normalizes_unknown_interaction_mode() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let boundary = "----modeboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\nHello world\r\n--{boundary}\r\nContent-Disposition: form-data; name=\"mode\"\r\n\r\nunknown\r\n--{boundary}--\r\n"
    );

    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let body = body_str(resp.into_body()).await;
    let done_block = body
        .split("\n\n")
        .find(|b| b.contains("event: done"))
        .expect("done block");
    let done_data = done_block
        .lines()
        .find(|l| l.starts_with("data: "))
        .expect("done data");
    let done_json: serde_json::Value =
        serde_json::from_str(&done_data[6..]).expect("valid done json");
    assert_eq!(done_json["content"], "echo: Hello world (code)");
}

/// POST a multipart body to a message's resend endpoint. `fields` are the
/// form fields; an empty slice still posts a valid empty multipart body.
async fn resend_message(
    app: &Router,
    cookie: &str,
    tid: &str,
    message_id: i64,
    fields: &[(&str, &str)],
) -> axum::response::Response {
    let boundary = "----resendboundary";
    let mut body = String::new();
    for (name, value) in fields {
        body.push_str(&format!(
            "--{boundary}\r\nContent-Disposition: form-data; name=\"{name}\"\r\n\r\n{value}\r\n"
        ));
    }
    body.push_str(&format!("--{boundary}--\r\n"));
    app.clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/messages/{message_id}/resend"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap()
}

/// Send a prompt through the SSE endpoint and wait for the run to finish.
async fn send_and_wait(app: &Router, cookie: &str, tid: &str, prompt: &str) -> String {
    send_fields_and_wait(app, cookie, tid, &[("prompt", prompt)]).await
}

/// POST arbitrary form fields to the send stream endpoint.
async fn send_fields(
    app: &Router,
    cookie: &str,
    tid: &str,
    fields: &[(&str, &str)],
) -> axum::response::Response {
    let boundary = "----sendwaitboundary";
    let mut body = String::new();
    for (name, value) in fields {
        body.push_str(&format!(
            "--{boundary}\r\nContent-Disposition: form-data; name=\"{name}\"\r\n\r\n{value}\r\n"
        ));
    }
    body.push_str(&format!("--{boundary}--\r\n"));
    app.clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap()
}

async fn send_fields_and_wait(
    app: &Router,
    cookie: &str,
    tid: &str,
    fields: &[(&str, &str)],
) -> String {
    let resp = send_fields(app, cookie, tid, fields).await;
    assert_eq!(resp.status(), StatusCode::OK);
    body_str(resp.into_body()).await
}

fn sse_block<'a>(body: &'a str, event: &str) -> &'a str {
    body.split("\n\n")
        .find(|b| b.contains(&format!("event: {event}")))
        .unwrap_or_else(|| panic!("missing {event} event; body: {body}"))
}

fn sse_json(body: &str, event: &str) -> serde_json::Value {
    let data = sse_block(body, event)
        .lines()
        .find(|l| l.starts_with("data: "))
        .expect("event data");
    serde_json::from_str(&data[6..]).expect("valid event json")
}

#[tokio::test]
async fn resend_edit_replaces_user_message_and_tail() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    send_and_wait(&app, &cookie, &tid, "first").await;
    send_and_wait(&app, &cookie, &tid, "second").await;

    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(msgs.len(), 4);
    let first_user = msgs[0].id;
    assert_eq!(msgs[0].role, "user");

    let resp = resend_message(
        &app,
        &cookie,
        &tid,
        first_user,
        &[("prompt", "edited first")],
    )
    .await;
    assert_eq!(resp.status(), StatusCode::OK);
    assert_eq!(
        resp.headers()["content-type"].to_str().unwrap(),
        "text/event-stream"
    );

    let body = body_str(resp.into_body()).await;
    let user_json = sse_json(&body, "user_message");
    assert_eq!(user_json["role"], "user");
    assert_eq!(user_json["content"], "edited first");
    assert_ne!(user_json["id"].as_i64().unwrap(), first_user);
    let done_json = sse_json(&body, "done");
    assert_eq!(done_json["content"], "echo: edited first (code)");

    // The old turn and everything after it are gone; only the edited
    // message and its fresh reply remain.
    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(
        msgs.len(),
        2,
        "messages: {:?}",
        msgs.iter().map(|m| (m.id, &m.role)).collect::<Vec<_>>()
    );
    assert_eq!(msgs[0].role, "user");
    assert_eq!(msgs[0].content, "edited first");
    assert_eq!(msgs[1].role, "assistant");
}

#[tokio::test]
async fn resend_regenerate_keeps_user_message() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    send_and_wait(&app, &cookie, &tid, "hello").await;
    send_and_wait(&app, &cookie, &tid, "again").await;

    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(msgs.len(), 4);
    let last_user = msgs[2].clone();
    let old_assistant = msgs[3].id;
    assert_eq!(last_user.role, "user");
    assert_eq!(msgs[3].role, "assistant");

    // No prompt field: regenerate the reply for the last user message.
    let resp = resend_message(&app, &cookie, &tid, msgs[3].id, &[]).await;
    assert_eq!(resp.status(), StatusCode::OK);

    let body = body_str(resp.into_body()).await;
    let user_json = sse_json(&body, "user_message");
    assert_eq!(user_json["id"].as_i64().unwrap(), last_user.id);
    let done_json = sse_json(&body, "done");
    assert_eq!(done_json["content"], "echo: again (code)");

    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(msgs.len(), 4);
    assert_eq!(msgs[2].id, last_user.id);
    assert_eq!(msgs[2].content, "again");
    assert_ne!(msgs[3].id, old_assistant);
    assert_eq!(msgs[3].role, "assistant");
}

#[tokio::test]
async fn resend_edit_rejects_non_user_message() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    send_and_wait(&app, &cookie, &tid, "hello").await;
    let msgs = db.list_messages(&tid).await.unwrap();
    let assistant_id = msgs[1].id;
    assert_eq!(msgs[1].role, "assistant");

    let resp = resend_message(
        &app,
        &cookie,
        &tid,
        assistant_id,
        &[("prompt", "edit the reply")],
    )
    .await;
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(msgs.len(), 2);
}

#[tokio::test]
async fn resend_returns_not_found_for_unknown_message() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let resp = resend_message(&app, &cookie, &tid, 999999, &[]).await;
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);

    // A message id belonging to another thread is also a 404.
    let tid2 = make_thread(&app, &cookie, pid, "T2").await;
    send_and_wait(&app, &cookie, &tid2, "other").await;
    let resp = resend_message(&app, &cookie, &tid, 1, &[]).await;
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn resend_edit_preserves_stored_path_refs() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    // Give the project a real file so the path ref resolves.
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/projects", &cookie, ""))
        .await
        .unwrap();
    let projects: serde_json::Value =
        serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    let project_path = projects
        .as_array()
        .unwrap()
        .iter()
        .find(|p| p["id"].as_i64() == Some(pid))
        .unwrap()["path"]
        .as_str()
        .unwrap()
        .to_string();
    std::fs::create_dir_all(&project_path).unwrap();
    std::fs::write(format!("{project_path}/note.txt"), "hi").unwrap();

    let context_paths = serde_json::json!([{"path": "note.txt", "is_dir": false}]);
    send_fields_and_wait(
        &app,
        &cookie,
        &tid,
        &[
            ("prompt", "read the note"),
            ("context_paths", &context_paths.to_string()),
        ],
    )
    .await;

    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(msgs.len(), 2);
    let user_id = msgs[0].id;
    let atts: serde_json::Value = serde_json::from_str(&msgs[0].attachments).unwrap();
    assert_eq!(atts[0]["filename"], "note.txt");

    let resp = resend_message(&app, &cookie, &tid, user_id, &[("prompt", "edited")]).await;
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let done_json = sse_json(&body, "done");
    // The provider prompt still carries the resolved context block.
    let reply = done_json["content"].as_str().unwrap();
    let canonical = std::fs::canonicalize(format!("{project_path}/note.txt")).unwrap();
    assert!(
        reply.contains(&format!("note.txt: {} (file)", canonical.display())),
        "reply: {reply}"
    );

    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(msgs.len(), 2);
    assert_eq!(msgs[0].content, "edited");
    let atts: serde_json::Value = serde_json::from_str(&msgs[0].attachments).unwrap();
    assert_eq!(atts[0]["kind"], "path");
    assert_eq!(atts[0]["filename"], "note.txt");
}

#[tokio::test]
async fn resend_edit_keeps_file_attachments() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    // A message carrying one uploaded file.
    let png: &[u8] = &[137, 80, 78, 71, 13, 10, 26, 10];
    let boundary = "----resendfile";
    let mut body: Vec<u8> = Vec::new();
    body.extend_from_slice(
        format!(
            "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\nwith file\r\n"
        )
        .as_bytes(),
    );
    body.extend_from_slice(
        format!(
            "--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"shot.png\"\r\nContent-Type: image/png\r\n\r\n"
        )
        .as_bytes(),
    );
    body.extend_from_slice(png);
    body.extend_from_slice(format!("\r\n--{boundary}--\r\n").as_bytes());
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    body_str(resp.into_body()).await;

    let msgs = db.list_messages(&tid).await.unwrap();
    let old_id = msgs[0].id;

    let resp = resend_message(&app, &cookie, &tid, old_id, &[("prompt", "edited")]).await;
    assert_eq!(resp.status(), StatusCode::OK);
    body_str(resp.into_body()).await;

    // The rewritten row is new but keeps the chip metadata.
    let msgs = db.list_messages(&tid).await.unwrap();
    let new_id = msgs[0].id;
    assert_ne!(new_id, old_id);
    let atts: serde_json::Value = serde_json::from_str(&msgs[0].attachments).unwrap();
    assert_eq!(atts[0]["filename"], "shot.png");
    assert_eq!(atts[0]["mime"], "image/png");
    assert_eq!(atts[0]["index"], 0);

    // The blob moved to the new message and is still fetchable.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/messages/{new_id}/attachments/0"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let j: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(j["filename"], "shot.png");

    // Nothing lingers under the deleted row's id.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/messages/{old_id}/attachments/0"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn resend_new_rows_get_fresh_seq() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    send_and_wait(&app, &cookie, &tid, "first").await;
    send_and_wait(&app, &cookie, &tid, "second").await;
    let msgs = db.list_messages(&tid).await.unwrap();
    let max_seq = msgs.iter().map(|m| m.seq).max().unwrap();

    let resp = resend_message(&app, &cookie, &tid, msgs[0].id, &[("prompt", "edited")]).await;
    assert_eq!(resp.status(), StatusCode::OK);
    body_str(resp.into_body()).await;

    // Rewritten rows must not reuse the deleted rows' sequence numbers,
    // or since_seq consumers would miss them.
    let msgs = db.list_messages(&tid).await.unwrap();
    for m in &msgs {
        assert!(m.seq > max_seq, "seq {} reused after truncation", m.seq);
        assert_eq!(m.seq, m.id);
    }
}

#[tokio::test]
async fn resend_rejects_while_run_active_and_keeps_messages() {
    let (app, db) = make_app_with_delay(5000).await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    seed_messages(&db, &tid, 2, "seed ").await;
    let msgs = db.list_messages(&tid).await.unwrap();
    let user_id = msgs[0].id;

    // Occupy the runner with a slow turn.
    let running_app = app.clone();
    let running_cookie = cookie.clone();
    let running_tid = tid.clone();
    tokio::spawn(async move {
        send_and_wait(&running_app, &running_cookie, &running_tid, "slow").await
    });
    wait_for_run(&app, &cookie, &tid, |b| b.contains(r#""status":"running""#)).await;

    let resp = resend_message(
        &app,
        &cookie,
        &tid,
        user_id,
        &[("prompt", "should not apply")],
    )
    .await;
    assert_eq!(resp.status(), StatusCode::CONFLICT);

    // The conflict must not have deleted the tail.
    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(msgs.len(), 3, "tail deleted despite 409");
    assert_eq!(msgs[0].id, user_id);
}

#[tokio::test]
async fn thread_runs_in_backend_with_zero_frontends() {
    let (app, db) = make_app_with_delay(300).await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let boundary = "----zeroboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\nHello world\r\n--{boundary}--\r\n"
    );

    // Start a stream but immediately drop the response without reading the
    // body, simulating a client that closes the app.
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(
        resp.status(),
        StatusCode::OK,
        "send/stream should start a run"
    );

    // Poll the run status until it completes or times out.
    let mut status = String::new();
    for _ in 0..50 {
        let resp = app
            .clone()
            .oneshot(authed(
                "GET",
                &format!("/api/threads/{tid}/run"),
                &cookie,
                "",
            ))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::OK);
        let body = body_str(resp.into_body()).await;
        let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
        status = v["status"].as_str().unwrap_or("idle").to_string();
        if status == "completed" {
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
    }
    assert_eq!(
        status, "completed",
        "run should complete without a frontend"
    );

    // Verify messages persisted in DB.
    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(msgs.len(), 2);
    assert_eq!(msgs[0].role, "user");
    assert_eq!(msgs[0].content, "Hello world");
    assert_eq!(msgs[1].role, "assistant");
    assert_eq!(msgs[1].content, "echo: Hello world (code)");
}

#[tokio::test]
async fn thread_run_snapshot_includes_accumulated_output() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let boundary = "----snapshotboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\nHello world\r\n--{boundary}--\r\n"
    );

    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    // Collect the stream so the run completes and the snapshot is populated.
    let _ = to_bytes(resp.into_body(), 100_000).await.unwrap();

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/run"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["status"], "completed");
    assert_eq!(v["thinking_active"], false);
    let parts = v["parts"].as_array().unwrap();
    assert_eq!(parts.len(), 2);
    assert!(
        parts.iter().all(|p| p["type"] != "thinking"),
        "run snapshots should omit thinking parts"
    );
    assert_eq!(
        parts.iter().filter(|p| p["type"] == "tool_call").count(),
        1,
        "parts should include the tool call"
    );
}

#[tokio::test]
async fn thread_run_idle_snapshot_uses_compact_parts_shape() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/run"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["status"], "idle");
    assert!(v["text"].is_null(), "idle run should not derive text");
    assert!(
        v["thinking"].is_null(),
        "idle run should not derive thinking"
    );
    assert!(
        v["tool_calls"].is_null(),
        "idle run should not derive tool_calls"
    );
    assert!(v["parts"].as_array().unwrap().is_empty());
    assert_eq!(v["thinking_active"], false);
}

#[tokio::test]
async fn thread_events_can_be_resumed_by_reconnecting_client() {
    let (app, _db) = make_app_with_delay(100).await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let boundary = "----reconnectboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\nHello\r\n--{boundary}--\r\n"
    );

    // Start a stream and immediately drop it.
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    // Subscribe to the active run's events before it completes.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/events"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    // Collect the SSE events from the response stream.
    let events = to_bytes(resp.into_body(), 10_000).await.unwrap();
    let text = String::from_utf8_lossy(&events);
    assert!(
        text.contains("event: state"),
        "reconnected client should first receive the current run state"
    );
    assert!(
        text.contains("event: done"),
        "reconnected client should receive the done event"
    );

    // The state event should contain the accumulated snapshot.
    let state_block = text
        .split("\n\n")
        .find(|b| b.contains("event: state"))
        .expect("state block");
    let state_data = state_block
        .lines()
        .find(|l| l.starts_with("data: "))
        .expect("state data");
    let state_json: serde_json::Value =
        serde_json::from_str(&state_data[6..]).expect("valid state json");
    assert_eq!(state_json["status"], "running");
    assert!(
        state_json["parts"].is_array(),
        "state should include the parts array"
    );
}

#[tokio::test]
async fn thread_events_seeds_terminal_state_after_run_completes() {
    let (app, _db) = make_app_with_delay(100).await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let boundary = "----terminalboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\nHello\r\n--{boundary}--\r\n"
    );

    // Start and fully collect the stream so the run finishes.
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let _ = to_bytes(resp.into_body(), 100_000).await.unwrap();

    // Reconnect to the completed run.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/events"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let events = to_bytes(resp.into_body(), 10_000).await.unwrap();
    let text = String::from_utf8_lossy(&events);
    let state_block = text
        .split("\n\n")
        .find(|b| b.contains("event: state"))
        .expect("state block");
    let state_data = state_block
        .lines()
        .find(|l| l.starts_with("data: "))
        .expect("state data");
    let state_json: serde_json::Value =
        serde_json::from_str(&state_data[6..]).expect("valid state json");
    assert_eq!(state_json["status"], "completed");
    assert!(
        state_json["parts"].is_array(),
        "terminal state should include the parts array"
    );
}

#[tokio::test]
async fn accounts_owner_create_and_list() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/users",
            &cookie,
            r#"{"username":"alice","password":"alicepass123"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["ok"], true);
    assert_eq!(v["username"], "alice");

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/users", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let users = serde_json::from_str::<Vec<serde_json::Value>>(&body).unwrap();
    assert!(users
        .iter()
        .any(|u| u["username"] == "alice" && u["is_owner"] == false));
}

#[tokio::test]
async fn audit_owner_can_list_entries() {
    let (app, _db) = make_app().await;
    // Logging in writes a "login" audit row.
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/audit", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let entries = serde_json::from_str::<Vec<serde_json::Value>>(&body).unwrap();
    let login_entry = entries
        .iter()
        .find(|e| e["action"] == "login")
        .expect("login audit entry");
    assert_eq!(login_entry["username"], "owner");
    assert!(login_entry["detail"].is_object(), "entry: {login_entry}");
    assert!(login_entry["created_at"].is_string());
}

#[tokio::test]
async fn audit_non_owner_forbidden() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    create_user(&app, &cookie, "bob", "bobpass12345").await;
    let bob_cookie = login_as(&app, "bob", "bobpass12345").await;

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/audit", &bob_cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::FORBIDDEN);
}

#[tokio::test]
async fn audit_requires_auth() {
    let (app, _db) = make_app().await;
    let resp = app
        .oneshot(
            Request::builder()
                .method("GET")
                .uri("/api/audit")
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn audit_paginates_newest_first() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    for i in 0..5 {
        db.audit(None, "test.action", &serde_json::json!({"i": i}), None)
            .await
            .unwrap();
    }

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/audit?limit=2", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let page1 =
        serde_json::from_str::<Vec<serde_json::Value>>(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(page1.len(), 2);
    assert_eq!(page1[0]["detail"]["i"], 4);
    assert_eq!(page1[1]["detail"]["i"], 3);

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/audit?limit=2&offset=2", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let page2 =
        serde_json::from_str::<Vec<serde_json::Value>>(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(page2.len(), 2);
    assert_eq!(page2[0]["detail"]["i"], 2);
    assert_eq!(page2[1]["detail"]["i"], 1);
}

#[tokio::test]
async fn file_manager_list_upload_read_delete() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    // Upload a file to the global file root.
    let boundary = "----fmboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"hello.txt\"\r\nContent-Type: text/plain\r\n\r\nhi there\r\n--{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/files")
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    // List dir.
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/files", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("hello.txt"), "body: {body}");

    // Read file content.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/files/content?path=hello.txt",
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("base64"), "body: {body}");

    // Delete file.
    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            "/api/files/delete?path=hello.txt",
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
}

#[tokio::test]
async fn file_manager_rejects_traversal() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    // Attempt traversal via ..
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/files?path=../../etc", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[cfg(unix)]
#[tokio::test]
async fn file_manager_delete_removes_symlink_not_target() {
    let (state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let real_dir = home.join("real_dir");
    std::fs::create_dir_all(&real_dir).unwrap();
    std::fs::write(real_dir.join("keep.txt"), "keep").unwrap();
    std::os::unix::fs::symlink(&real_dir, home.join("link")).unwrap();

    for path in ["link", "link/"] {
        let resp = app
            .clone()
            .oneshot(authed(
                "DELETE",
                &format!("/api/files/delete?path={path}"),
                &cookie,
                "",
            ))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::OK, "path: {path}");
        assert!(!home.join("link").exists(), "link should be gone");
        assert!(
            real_dir.join("keep.txt").exists(),
            "target contents must survive"
        );
        std::os::unix::fs::symlink(&real_dir, home.join("link")).unwrap();
    }

    // The browse root itself and `.`/`..` final components are refused.
    for path in ["", ".", "..", "real_dir/.", "real_dir/.."] {
        let uri = if path.is_empty() {
            "/api/files/delete".to_string()
        } else {
            format!("/api/files/delete?path={path}")
        };
        let resp = app
            .clone()
            .oneshot(authed("DELETE", &uri, &cookie, ""))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::BAD_REQUEST, "path: {path}");
    }
    assert!(real_dir.join("keep.txt").exists());
}

#[tokio::test]
async fn file_manager_list_paginates() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let body = r#"{"name":"files","path":"files-dir"}"#;
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/projects", &cookie, body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let pid = v["id"].as_i64().unwrap();
    let path = v["path"].as_str().unwrap();

    std::fs::create_dir_all(path).unwrap();
    for i in 0..3 {
        std::fs::write(format!("{path}/file{i}.txt"), "x").unwrap();
    }

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/files?project_id={pid}&path=.&limit=2&offset=0"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v.as_array().unwrap().len(), 2);

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/files?project_id={pid}&path=.&limit=2&offset=2"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v.as_array().unwrap().len(), 1);
}

#[tokio::test]
async fn file_manager_includes_git_status() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/projects",
            &cookie,
            r#"{"name":"git-status","path":"git-status"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let pid = v["id"].as_i64().unwrap();
    let path = v["path"].as_str().unwrap();

    std::fs::create_dir_all(path).unwrap();
    std::fs::write(format!("{path}/tracked.txt"), "tracked").unwrap();
    std::fs::create_dir_all(format!("{path}/sub")).unwrap();
    std::fs::write(format!("{path}/sub/nested.txt"), "nested").unwrap();

    let run_git = |args: &[&str]| {
        let out = std::process::Command::new("git")
            .current_dir(path)
            .args(args)
            .output()
            .expect("git command");
        assert!(out.status.success(), "git {args:?} failed: {out:?}");
    };
    run_git(&["init", "-q"]);
    run_git(&["config", "user.email", "test@example.com"]);
    run_git(&["config", "user.name", "Test"]);
    run_git(&["add", "."]);
    run_git(&["commit", "-q", "-m", "init"]);

    // Modify tracked, delete tracked, add new, and modify nested.
    std::fs::write(format!("{path}/tracked.txt"), "changed").unwrap();
    std::fs::remove_file(format!("{path}/tracked.txt")).unwrap();
    std::fs::write(format!("{path}/new.txt"), "new").unwrap();
    std::fs::write(format!("{path}/sub/nested.txt"), "changed").unwrap();

    let find_in = |body: &str, name: &str| {
        let entries: Vec<serde_json::Value> = serde_json::from_str(body).unwrap();
        entries
            .into_iter()
            .find(|e| e["name"].as_str() == Some(name))
            .map(|e| e["git_status"].clone())
    };

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/files?project_id={pid}&path=."),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;

    assert_eq!(find_in(&body, "new.txt"), Some("untracked".into()));
    assert_eq!(find_in(&body, "sub"), Some("descendant".into()));
    // tracked.txt was deleted and removed from disk, so it is not in the listing.
    assert_eq!(find_in(&body, "tracked.txt"), None);

    // Listing a subdirectory should map statuses relative to that path.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/files?project_id={pid}&path=sub"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert_eq!(find_in(&body, "nested.txt"), Some("modified".into()));
}

#[tokio::test]
async fn file_manager_read_returns_git_diff_when_requested() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/projects",
            &cookie,
            r#"{"name":"git-diff","path":"git-diff"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let pid = v["id"].as_i64().unwrap();
    let path = v["path"].as_str().unwrap();

    std::fs::create_dir_all(path).unwrap();
    std::fs::write(format!("{path}/hello.txt"), "hello\n").unwrap();

    let run_git = |args: &[&str]| {
        let out = std::process::Command::new("git")
            .current_dir(path)
            .args(args)
            .output()
            .expect("git command");
        assert!(out.status.success(), "git {args:?} failed: {out:?}");
    };
    run_git(&["init", "-q"]);
    run_git(&["config", "user.email", "test@example.com"]);
    run_git(&["config", "user.name", "Test"]);
    run_git(&["add", "."]);
    run_git(&["commit", "-q", "-m", "init"]);

    std::fs::write(format!("{path}/hello.txt"), "world\n").unwrap();

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/files/content?project_id={pid}&path=hello.txt&diff=true"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(
        v["text"],
        serde_json::Value::Null,
        "text should be omitted when diff is present"
    );
    assert_eq!(v["diff"]["old_text"], "hello\n");
    assert_eq!(v["diff"]["new_text"], "world\n");

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/files/content?project_id={pid}&path=hello.txt"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert!(v.get("diff").is_none() || v["diff"].is_null());
    assert_eq!(v["text"], "world\n");
}

#[tokio::test]
async fn file_manager_write_replaces_and_detects_conflicts() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/projects",
            &cookie,
            r#"{"name":"write","path":"write"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let pid = v["id"].as_i64().unwrap();
    let path = v["path"].as_str().unwrap();
    std::fs::create_dir_all(path).unwrap();
    std::fs::write(format!("{path}/hello.txt"), "hello\n").unwrap();

    // Read the initial content and capture its hash.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/files/content?project_id={pid}&path=hello.txt"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let initial = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let original_hash = initial["sha256"].as_str().unwrap();
    assert!(!original_hash.is_empty());
    assert_eq!(initial["text"], "hello\n");

    // Write with the correct expected hash.
    let write_body = format!(
        r#"{{"path":"hello.txt","project_id":{pid},"content":"world\n","expected_sha256":"{original_hash}"}}"#,
    );
    let resp = app
        .clone()
        .oneshot(authed("PUT", "/api/files/content", &cookie, &write_body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let updated = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(updated["text"], "world\n");
    assert_ne!(updated["sha256"].as_str().unwrap(), original_hash);

    // Re-read to confirm the file changed.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/files/content?project_id={pid}&path=hello.txt"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["text"], "world\n");

    // Write with the stale hash; should conflict.
    let resp = app
        .clone()
        .oneshot(authed(
            "PUT",
            "/api/files/content",
            &cookie,
            &format!(
                r#"{{"path":"hello.txt","project_id":{pid},"content":"stale\n","expected_sha256":"{original_hash}"}}"#
            ),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CONFLICT);
    let body = body_str(resp.into_body()).await;
    let conflict = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(conflict["error"], "file changed on disk");
    assert_eq!(conflict["current"]["text"], "world\n");

    // Write a new file without an expected hash.
    let resp = app
        .clone()
        .oneshot(authed(
            "PUT",
            "/api/files/content",
            &cookie,
            &format!(r#"{{"path":"new.txt","project_id":{pid},"content":"new file\n"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["text"], "new file\n");
    assert!(std::path::Path::new(&format!("{path}/new.txt")).exists());
}

#[tokio::test]
async fn file_manager_omits_git_status_outside_git_repo() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/projects",
            &cookie,
            r#"{"name":"nogit","path":"nogit"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let pid = v["id"].as_i64().unwrap();
    let path = v["path"].as_str().unwrap();
    std::fs::write(format!("{path}/readme.txt"), "hi").unwrap();

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/files?project_id={pid}&path=."),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let entries: Vec<serde_json::Value> = serde_json::from_str(&body).unwrap();
    for e in entries {
        assert!(e.get("git_status").is_none());
    }
}

/// Create a project backed by a fresh git repo and return (project id, path).
async fn make_git_project(app: &Router, cookie: &str, name: &str) -> (i64, String) {
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/projects",
            cookie,
            &format!(r#"{{"name":"{name}","path":"{name}"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let pid = v["id"].as_i64().unwrap();
    let path = v["path"].as_str().unwrap().to_string();

    std::fs::create_dir_all(&path).unwrap();
    std::fs::write(format!("{path}/tracked.txt"), "tracked\n").unwrap();
    let run_git = |args: &[&str]| {
        let out = std::process::Command::new("git")
            .current_dir(&path)
            .args(args)
            .output()
            .expect("git command");
        assert!(out.status.success(), "git {args:?} failed: {out:?}");
    };
    run_git(&["init", "-q"]);
    run_git(&["config", "user.email", "test@example.com"]);
    run_git(&["config", "user.name", "Test"]);
    run_git(&["add", "."]);
    run_git(&["commit", "-q", "-m", "init"]);
    (pid, path)
}

#[tokio::test]
async fn git_changes_stage_unstage_commit() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let (pid, path) = make_git_project(&app, &cookie, "git-panel").await;

    std::fs::write(format!("{path}/tracked.txt"), "changed\n").unwrap();
    std::fs::write(format!("{path}/untracked.txt"), "new\n").unwrap();

    // The changes endpoint splits staged and unstaged entries. `force` is
    // needed here because project creation cached a stale is_repo=false.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/changes?force=true"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let v: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert!(!v["branch"].as_str().unwrap().is_empty());
    assert_eq!(v["staged"].as_array().unwrap().len(), 0);
    let unstaged = v["unstaged"].as_array().unwrap();
    assert_eq!(unstaged.len(), 2);
    assert!(unstaged.iter().any(|e| e["path"] == "tracked.txt"));

    // Stage a single path.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/projects/{pid}/git/stage"),
            &cookie,
            r#"{"paths":["tracked.txt"]}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NO_CONTENT);

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/changes"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    let v: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(v["staged"].as_array().unwrap().len(), 1);
    assert_eq!(v["staged"][0]["path"], "tracked.txt");
    assert_eq!(v["unstaged"].as_array().unwrap().len(), 1);

    // Unstage it again.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/projects/{pid}/git/unstage"),
            &cookie,
            r#"{"paths":["tracked.txt"]}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NO_CONTENT);

    // Committing everything via `all` stages untracked files too.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/projects/{pid}/git/commit"),
            &cookie,
            r#"{"message":"wip","all":true}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let v: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(v["subject"], "wip");
    assert_eq!(v["sha"].as_str().unwrap().len(), 40);

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/changes"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    let v: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(v["staged"].as_array().unwrap().len(), 0);
    assert_eq!(v["unstaged"].as_array().unwrap().len(), 0);

    // Committing with nothing to commit is an error.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/projects/{pid}/git/commit"),
            &cookie,
            r#"{"message":"nope"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

    // An empty message is rejected before touching git.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/projects/{pid}/git/commit"),
            &cookie,
            r#"{"message":"  "}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn git_changes_scopes_to_thread_worktree() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let (pid, path) = make_git_project(&app, &cookie, "git-wt").await;

    // Create a worktree attached to a thread, placed next to the project so
    // the worktree itself does not appear as an untracked directory.
    let wt_path = format!("{path}-wt");
    let out = std::process::Command::new("git")
        .current_dir(&path)
        .args(["worktree", "add", "-b", "wt-branch", &wt_path, "HEAD"])
        .output()
        .expect("git worktree add");
    assert!(out.status.success(), "{out:?}");

    let body = format!(
        r#"{{"project_id":{pid},"title":"wt thread","env_mode":"worktree","worktree_path":"{wt_path}"}}"#
    );
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/threads", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let tid = serde_json::from_str::<serde_json::Value>(&body_str(resp.into_body()).await).unwrap()
        ["id"]
        .as_str()
        .unwrap()
        .to_string();

    // A change inside the worktree is invisible at project scope. `force`
    // clears the is_repo=false cached when the project was created before
    // `git init` ran.
    std::fs::write(format!("{wt_path}/wt-only.txt"), "w\n").unwrap();

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/changes?force=true"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    let v: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(v["unstaged"].as_array().unwrap().len(), 0);

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/changes?thread_id={tid}"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let v: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(v["branch"], "wt-branch");
    let unstaged = v["unstaged"].as_array().unwrap();
    assert_eq!(unstaged.len(), 1);
    assert_eq!(unstaged[0]["path"], "wt-only.txt");

    // Stage and commit inside the worktree via thread_id.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/projects/{pid}/git/commit"),
            &cookie,
            &format!(r#"{{"message":"wt commit","all":true,"thread_id":"{tid}"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    // The commit landed on the worktree branch only.
    let out = std::process::Command::new("git")
        .current_dir(&path)
        .args(["log", "--format=%s", "-1"])
        .output()
        .unwrap();
    assert_eq!(String::from_utf8_lossy(&out.stdout).trim(), "init");

    // The repo status endpoint also resolves the worktree branch.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git?thread_id={tid}"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    let v: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(v["branch"], "wt-branch");
}

#[tokio::test]
async fn git_changes_404_for_non_repo() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/projects",
            &cookie,
            r#"{"name":"plain","path":"plain"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let v: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    let pid = v["id"].as_i64().unwrap();
    std::fs::create_dir_all(v["path"].as_str().unwrap()).unwrap();

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/changes"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn git_diff_returns_unstaged_and_staged_content() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let (pid, path) = make_git_project(&app, &cookie, "git-diff").await;

    std::fs::write(format!("{path}/tracked.txt"), "changed\n").unwrap();
    std::fs::write(format!("{path}/new.txt"), "added\n").unwrap();

    // Unstaged: worktree vs index. `force` re-detects the repo, which was
    // cached as absent when the project row was created before `git init`.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/diff?path=tracked.txt&force=true"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let v: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(v["diff"]["old_text"], "tracked\n");
    assert_eq!(v["diff"]["new_text"], "changed\n");

    // An untracked file is all-added with no old side.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/diff?path=new.txt"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    let v: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert!(v["diff"]["old_text"].is_null());
    assert_eq!(v["diff"]["new_text"], "added\n");

    // Stage the change; the staged diff compares index vs HEAD.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/projects/{pid}/git/stage"),
            &cookie,
            r#"{"paths":["tracked.txt"]}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NO_CONTENT);

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/diff?path=tracked.txt&staged=true"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    let v: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(v["diff"]["old_text"], "tracked\n");
    assert_eq!(v["diff"]["new_text"], "changed\n");

    // Traversal and hidden metadata paths are rejected.
    for bad in ["../x", ".git/config", ".devinorium-attachments/a.png"] {
        let resp = app
            .clone()
            .oneshot(authed(
                "GET",
                &format!("/api/projects/{pid}/git/diff?path={bad}"),
                &cookie,
                "",
            ))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::BAD_REQUEST, "{bad}");
    }
}

#[tokio::test]
async fn git_discard_restores_tracked_and_removes_untracked() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let (pid, path) = make_git_project(&app, &cookie, "git-discard").await;

    std::fs::write(format!("{path}/tracked.txt"), "changed\n").unwrap();
    std::fs::write(format!("{path}/scratch.txt"), "temp\n").unwrap();

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/projects/{pid}/git/discard"),
            &cookie,
            r#"{"paths":["tracked.txt","scratch.txt"]}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NO_CONTENT);

    assert_eq!(
        std::fs::read_to_string(format!("{path}/tracked.txt")).unwrap(),
        "tracked\n"
    );
    assert!(!Path::new(&format!("{path}/scratch.txt")).exists());

    // A follow-up changes call shows a clean tree.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/changes?force=true"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    let v: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(v["staged"].as_array().unwrap().len(), 0);
    assert_eq!(v["unstaged"].as_array().unwrap().len(), 0);

    // Staged entries take the staged flag: a staged add is dropped from
    // the index and the worktree.
    std::fs::write(format!("{path}/added.txt"), "new\n").unwrap();
    let out = std::process::Command::new("git")
        .current_dir(&path)
        .args(["add", "added.txt"])
        .output()
        .expect("git add");
    assert!(out.status.success());
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/projects/{pid}/git/discard"),
            &cookie,
            r#"{"paths":["added.txt"],"staged":true}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NO_CONTENT);
    assert!(!Path::new(&format!("{path}/added.txt")).exists());
}

#[tokio::test]
async fn git_discard_rejects_bad_paths() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let (pid, _path) = make_git_project(&app, &cookie, "git-discard-bad").await;

    for body in [
        r#"{"paths":["../escape.txt"]}"#,
        r#"{"paths":[".git/config"]}"#,
        r#"{"paths":[]}"#,
    ] {
        let resp = app
            .clone()
            .oneshot(authed(
                "POST",
                &format!("/api/projects/{pid}/git/discard"),
                &cookie,
                body,
            ))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::BAD_REQUEST, "{body}");
    }
}

#[tokio::test]
async fn git_log_paginates_and_reports_fields() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let (pid, path) = make_git_project(&app, &cookie, "git-log").await;

    std::fs::write(format!("{path}/tracked.txt"), "second\n").unwrap();
    let run_git = |args: &[&str]| {
        let out = std::process::Command::new("git")
            .current_dir(&path)
            .args(args)
            .output()
            .expect("git command");
        assert!(out.status.success(), "git {args:?} failed: {out:?}");
    };
    run_git(&["add", "."]);
    run_git(&["commit", "-q", "-m", "second commit"]);

    // Newest first; the second commit leads. `force` re-detects the repo,
    // which was cached as absent at project creation.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/log?limit=1&force=true"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let v: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(v["has_more"], true);
    let commits = v["commits"].as_array().unwrap();
    assert_eq!(commits.len(), 1);
    assert_eq!(commits[0]["subject"], "second commit");
    assert_eq!(commits[0]["sha"].as_str().unwrap().len(), 40);
    assert_eq!(commits[0]["author"], "Test");
    assert!(commits[0]["timestamp"].as_i64().unwrap() > 0);

    // The second page reaches the initial commit.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/log?limit=1&offset=1"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    let v: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(v["has_more"], false);
    let commits = v["commits"].as_array().unwrap();
    assert_eq!(commits.len(), 1);
    assert_eq!(commits[0]["subject"], "init");
}

#[tokio::test]
async fn git_diff_log_discard_scope_to_thread_worktree() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let (pid, path) = make_git_project(&app, &cookie, "git-wt-scope").await;

    let wt_path = format!("{path}-wt");
    let out = std::process::Command::new("git")
        .current_dir(&path)
        .args(["worktree", "add", "-b", "wt-branch", &wt_path, "HEAD"])
        .output()
        .expect("git worktree add");
    assert!(out.status.success(), "{out:?}");

    let body = format!(
        r#"{{"project_id":{pid},"title":"wt thread","env_mode":"worktree","worktree_path":"{wt_path}"}}"#
    );
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/threads", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let tid = serde_json::from_str::<serde_json::Value>(&body_str(resp.into_body()).await).unwrap()
        ["id"]
        .as_str()
        .unwrap()
        .to_string();

    // Warm the repo-detection cache under thread scope; the project row was
    // created before `git init` ran inside `make_git_project`.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/changes?thread_id={tid}&force=true"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    // A file that exists only inside the worktree diffs under thread scope.
    std::fs::write(format!("{wt_path}/wt.txt"), "worktree\n").unwrap();
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/diff?path=wt.txt&thread_id={tid}"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let v: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(v["diff"]["new_text"], "worktree\n");

    // History under thread scope lands on the worktree branch.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/log?thread_id={tid}"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let v: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    let commits = v["commits"].as_array().unwrap();
    assert_eq!(commits.len(), 1);
    assert!(commits[0]["refs"].as_str().unwrap().contains("wt-branch"));

    // Discard removes the worktree file through thread scope.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/projects/{pid}/git/discard"),
            &cookie,
            &format!(r#"{{"paths":["wt.txt"],"thread_id":"{tid}"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NO_CONTENT);
    assert!(!Path::new(&format!("{wt_path}/wt.txt")).exists());
}

#[tokio::test]
async fn file_manager_hides_hidden_names() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/projects",
            &cookie,
            r#"{"name":"gitmeta","path":"gitmeta"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let pid = v["id"].as_i64().unwrap();
    let path = v["path"].as_str().unwrap();

    std::fs::create_dir_all(format!("{path}/.git")).unwrap();
    std::fs::create_dir_all(format!("{path}/.devinorium-attachments")).unwrap();
    std::fs::write(format!("{path}/readme.txt"), "hi").unwrap();
    std::fs::create_dir_all(format!("{path}/sub")).unwrap();
    std::fs::write(format!("{path}/sub/.git"), "gitdir: /somewhere").unwrap();
    std::fs::write(format!("{path}/sub/inner.txt"), "inner").unwrap();

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/files?project_id={pid}&path=."),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let names: Vec<String> = serde_json::from_str::<Vec<serde_json::Value>>(&body)
        .unwrap()
        .into_iter()
        .map(|e| e["name"].as_str().unwrap().to_string())
        .collect();
    assert!(!names.iter().any(|n| n == ".git"));
    assert!(!names.iter().any(|n| n == ".devinorium-attachments"));
    assert!(names.iter().any(|n| n == "sub"));
    assert!(names.iter().any(|n| n == "readme.txt"));

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/files?project_id={pid}&path=sub"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let names: Vec<String> = serde_json::from_str::<Vec<serde_json::Value>>(&body)
        .unwrap()
        .into_iter()
        .map(|e| e["name"].as_str().unwrap().to_string())
        .collect();
    assert!(!names.iter().any(|n| n == ".git"));
    assert!(names.iter().any(|n| n == "inner.txt"));
}

#[tokio::test]
async fn file_manager_rejects_hidden_paths() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/projects",
            &cookie,
            r#"{"name":"gitguard","path":"gitguard"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let pid = v["id"].as_i64().unwrap();
    let path = v["path"].as_str().unwrap();

    std::fs::create_dir_all(format!("{path}/.git")).unwrap();
    std::fs::create_dir_all(format!("{path}/.devinorium-attachments")).unwrap();
    std::fs::write(format!("{path}/.git/HEAD"), "ref: refs/heads/main\n").unwrap();
    std::fs::write(format!("{path}/readme.txt"), "hi").unwrap();

    assert_eq!(
        request_status(
            app.clone(),
            &cookie,
            "GET",
            &format!("/api/files?project_id={pid}&path=.git"),
            "",
        )
        .await,
        StatusCode::BAD_REQUEST,
    );
    assert_eq!(
        request_status(
            app.clone(),
            &cookie,
            "GET",
            &format!("/api/files/content?project_id={pid}&path=.git/HEAD"),
            "",
        )
        .await,
        StatusCode::BAD_REQUEST,
    );
    assert_eq!(
        request_status(
            app.clone(),
            &cookie,
            "PUT",
            "/api/files/content",
            &format!(r#"{{"path":".git/config","project_id":{pid},"content":"[core]\n"}}"#),
        )
        .await,
        StatusCode::BAD_REQUEST,
    );
    assert_eq!(
        request_status(
            app.clone(),
            &cookie,
            "DELETE",
            &format!("/api/files/delete?project_id={pid}&path=.git"),
            "",
        )
        .await,
        StatusCode::BAD_REQUEST,
    );
    assert_eq!(
        request_status(
            app.clone(),
            &cookie,
            "POST",
            "/api/files/dir",
            &format!(r#"{{"path":".git/objects","project_id":{pid}}}"#),
        )
        .await,
        StatusCode::BAD_REQUEST,
    );

    assert_eq!(
        request_status(
            app.clone(),
            &cookie,
            "GET",
            &format!("/api/files?project_id={pid}&path=.devinorium-attachments"),
            "",
        )
        .await,
        StatusCode::BAD_REQUEST,
    );
    assert_eq!(
        request_status(
            app.clone(),
            &cookie,
            "GET",
            &format!("/api/files/content?project_id={pid}&path=.devinorium-attachments/info"),
            "",
        )
        .await,
        StatusCode::BAD_REQUEST,
    );

    // Uploading into .git should also be rejected.
    let boundary = "----fmboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"project_id\"\r\n\r\n{pid}\r\n--{boundary}\r\nContent-Disposition: form-data; name=\"path\"\r\n\r\n.git\r\n--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"config\"\r\nContent-Type: text/plain\r\n\r\n[core]\r\n--{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/files")
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

    // Uploading a file literally named .git should be rejected.
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"project_id\"\r\n\r\n{pid}\r\n--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\".git\"\r\nContent-Type: text/plain\r\n\r\n[core]\r\n--{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/files")
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

fn git_add_worktree(repo: &std::path::Path, path: &std::path::Path, branch: &str) {
    let out = std::process::Command::new("git")
        .args(["worktree", "add", "-b", branch])
        .arg(path)
        .current_dir(repo)
        .output()
        .unwrap();
    assert!(out.status.success(), "git worktree add failed: {out:?}");
}

async fn patch_thread_git(app: &Router, cookie: &str, tid: &str, wt: &std::path::Path) {
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            cookie,
            &format!(
                r#"{{"env_mode":"worktree","branch":"wt-branch","worktree_path":"{}"}}"#,
                wt.display()
            ),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
}

#[tokio::test]
async fn file_manager_thread_scope_uses_worktree_root() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let wt = tmp.path().join("wt");
    git_add_worktree(&repo, &wt, "wt-branch");
    std::fs::write(wt.join("worktree-only.txt"), "wt content").unwrap();

    let tid = make_thread(&app, &cookie, pid, "wt-thread").await;
    patch_thread_git(&app, &cookie, &tid, &wt).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/files?thread_id={tid}&path=."),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("worktree-only.txt"), "body: {body}");

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/files/content?thread_id={tid}&path=worktree-only.txt"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let v: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(v["text"], "wt content");
    assert_eq!(
        v["path"].as_str().unwrap(),
        wt.canonicalize()
            .unwrap()
            .join("worktree-only.txt")
            .to_string_lossy()
    );

    let resp = app
        .clone()
        .oneshot(authed(
            "PUT",
            "/api/files/content",
            &cookie,
            &format!(r#"{{"path":"from-editor.txt","content":"hi","thread_id":"{tid}"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    assert!(wt.join("from-editor.txt").exists());
    assert!(!repo.join("from-editor.txt").exists());
}

#[tokio::test]
async fn file_manager_thread_scope_falls_back_to_project() {
    // A worktree-mode thread that has not run yet has no worktree_path; the
    // file APIs fall back to the project root until one is created.
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let tid = make_thread(&app, &cookie, pid, "pending-wt").await;
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            r#"{"env_mode":"worktree"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    std::fs::write(repo.join("project-only.txt"), "project content").unwrap();

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/files/content?thread_id={tid}&path=project-only.txt"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let v: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(v["text"], "project content");
}

#[tokio::test]
async fn file_manager_thread_scope_rejects_unknown_thread() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;

    assert_eq!(
        request_status(
            app.clone(),
            &cookie,
            "GET",
            &format!("/api/files?project_id={pid}&thread_id=nope&path=."),
            "",
        )
        .await,
        StatusCode::BAD_REQUEST,
    );
    assert_eq!(
        request_status(
            app.clone(),
            &cookie,
            "GET",
            "/api/files/content?thread_id=nope&path=x.txt",
            "",
        )
        .await,
        StatusCode::BAD_REQUEST,
    );
}

#[tokio::test]
async fn file_manager_thread_scope_confines_traversal_to_worktree() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let wt = tmp.path().join("wt");
    git_add_worktree(&repo, &wt, "wt-branch");
    let tid = make_thread(&app, &cookie, pid, "wt-thread").await;
    patch_thread_git(&app, &cookie, &tid, &wt).await;

    // ".." escapes are confined to the worktree root even though the project
    // root sits next to it on disk.
    assert_eq!(
        request_status(
            app.clone(),
            &cookie,
            "GET",
            &format!("/api/files?thread_id={tid}&path=../repo"),
            "",
        )
        .await,
        StatusCode::BAD_REQUEST,
    );
    assert_eq!(
        request_status(
            app.clone(),
            &cookie,
            "GET",
            &format!("/api/files?thread_id={tid}&path=.."),
            "",
        )
        .await,
        StatusCode::BAD_REQUEST,
    );
}

#[tokio::test]
async fn thread_send_context_paths_resolve_in_worktree() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"title":"wt-ctx","env_mode":"worktree"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let v = serde_json::from_str::<serde_json::Value>(&body_str(resp.into_body()).await).unwrap();
    let tid = v["id"].as_str().unwrap();

    // init_git_repo commits file.txt; the send auto-creates the worktree and
    // the context path must resolve inside it, not the project root.
    let context_paths = serde_json::json!([{"path": "file.txt", "is_dir": false}]);
    let boundary = "----wtctxboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"context_paths\"\r\n\r\n{context_paths}\r\n--{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("event: done"), "body: {body}");

    let msgs = db.list_messages(tid).await.unwrap();
    let reply = msgs.last().unwrap().content.as_str();

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    let thread = serde_json::from_str::<serde_json::Value>(&body_str(resp.into_body()).await)
        .unwrap()["thread"]
        .clone();
    let wt = std::path::PathBuf::from(thread["worktree_path"].as_str().unwrap());
    let expected = format!("file.txt: {} (file)", wt.join("file.txt").display());
    assert!(reply.contains(&expected), "reply: {reply}");
    assert!(!reply.contains(repo.join("file.txt").to_string_lossy().as_ref()));
}

#[tokio::test]
async fn file_manager_thread_scope_rejects_other_users_thread() {
    let (app, _db) = make_app().await;
    let owner_cookie = login(&app).await;
    create_user(&app, &owner_cookie, "alice", "alicepass123").await;
    let pid = create_project(&app, &owner_cookie).await;
    let tid = make_thread(&app, &owner_cookie, pid, "owner-thread").await;

    let alice_cookie = login_as(&app, "alice", "alicepass123").await;
    assert_eq!(
        request_status(
            app.clone(),
            &alice_cookie,
            "GET",
            &format!("/api/files?thread_id={tid}&path=."),
            "",
        )
        .await,
        StatusCode::BAD_REQUEST,
    );
}

#[tokio::test]
async fn file_manager_thread_scope_rejects_orphaned_thread() {
    // Deleting a project leaves threads.project_id dangling; the file API
    // must not silently fall back to the home directory for such threads.
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "orphan").await;

    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            &format!("/api/projects/{pid}"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NO_CONTENT);

    assert_eq!(
        request_status(
            app.clone(),
            &cookie,
            "GET",
            &format!("/api/files?thread_id={tid}&path=."),
            "",
        )
        .await,
        StatusCode::BAD_REQUEST,
    );
}

#[tokio::test]
async fn file_manager_thread_scope_upload_lands_in_worktree() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let wt = tmp.path().join("wt");
    git_add_worktree(&repo, &wt, "wt-branch");
    let tid = make_thread(&app, &cookie, pid, "wt-thread").await;
    patch_thread_git(&app, &cookie, &tid, &wt).await;

    let boundary = "----wtuploadboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"thread_id\"\r\n\r\n{tid}\r\n--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"up.txt\"\r\nContent-Type: text/plain\r\n\r\nuploaded\r\n--{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/files")
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    assert!(wt.join("up.txt").exists());
    assert!(!repo.join("up.txt").exists());
}

#[tokio::test]
async fn project_accepts_absolute_path_with_spaces() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let outside = tempfile::tempdir().unwrap().keep();
    let project_path = outside.join("my drive").join("my app");

    let body = format!(r#"{{"name":"spaced","path":"{}"}}"#, project_path.display());
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/projects", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(
        resp.status(),
        StatusCode::CREATED,
        "body: {}",
        body_str(resp.into_body()).await
    );
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert!(v["path"].as_str().unwrap().contains("my drive"));
    assert!(v["path"].as_str().unwrap().contains("my app"));
}

#[tokio::test]
async fn project_accepts_existing_home_subdir() {
    let (state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    // Create a subdir inside the configured home dir before creating the project.
    let sub = home.join("devinorium");
    std::fs::create_dir_all(&sub).unwrap();

    let body = r#"{"name":"devin","path":"devinorium"}"#;
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/projects", &cookie, body))
        .await
        .unwrap();
    assert_eq!(
        resp.status(),
        StatusCode::CREATED,
        "body: {}",
        body_str(resp.into_body()).await
    );
}

#[tokio::test]
async fn project_accepts_tilde_subdir() {
    let (state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let sub = home.join("devin");
    std::fs::create_dir_all(&sub).unwrap();

    let body = r#"{"name":"devin","path":"~/devin"}"#;
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/projects", &cookie, body))
        .await
        .unwrap();
    assert_eq!(
        resp.status(),
        StatusCode::CREATED,
        "body: {}",
        body_str(resp.into_body()).await
    );
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert!(v["path"].as_str().unwrap().contains("devin"));
}

#[tokio::test]
async fn project_accepts_home_root_with_tilde() {
    let (state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let body = r#"{"name":"home","path":"~"}"#;
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/projects", &cookie, body))
        .await
        .unwrap();
    assert_eq!(
        resp.status(),
        StatusCode::CREATED,
        "body: {}",
        body_str(resp.into_body()).await
    );
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["path"].as_str().unwrap(), home.to_str().unwrap());
}

#[tokio::test]
async fn project_accepts_existing_home_subdir_symlink() {
    let (state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    // Create a real dir outside the home and a symlink inside home.
    let real = tempfile::tempdir().unwrap().keep().join("real-dev");
    std::fs::create_dir_all(&real).unwrap();
    let link = home.join("devin-link");
    std::os::unix::fs::symlink(&real, &link).unwrap();

    let body = r#"{"name":"devin","path":"devin-link"}"#;
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/projects", &cookie, body))
        .await
        .unwrap();
    assert_eq!(
        resp.status(),
        StatusCode::CREATED,
        "body: {}",
        body_str(resp.into_body()).await
    );
}

#[tokio::test]
async fn project_accepts_home_root_with_dot() {
    let (state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let body = r#"{"name":"home","path":"."}"#;
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/projects", &cookie, body))
        .await
        .unwrap();
    assert_eq!(
        resp.status(),
        StatusCode::CREATED,
        "body: {}",
        body_str(resp.into_body()).await
    );
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["path"].as_str().unwrap(), home.to_str().unwrap());
}

#[tokio::test]
async fn project_accepts_home_root_with_empty_path() {
    let (state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let body = r#"{"name":"home","path":""}"#;
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/projects", &cookie, body))
        .await
        .unwrap();
    assert_eq!(
        resp.status(),
        StatusCode::CREATED,
        "body: {}",
        body_str(resp.into_body()).await
    );
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["path"].as_str().unwrap(), home.to_str().unwrap());
}

#[tokio::test]
async fn project_icon_returns_resolved_icon() {
    use base64::Engine;
    let (state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let dir = home.join("iconned");
    std::fs::create_dir_all(dir.join("public")).unwrap();
    std::fs::write(dir.join("public/favicon.svg"), "<svg>icon</svg>").unwrap();

    let body = r#"{"name":"iconned","path":"iconned"}"#;
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/projects", &cookie, body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let pid = serde_json::from_str::<serde_json::Value>(&body).unwrap()["id"]
        .as_i64()
        .unwrap();

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/icon"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let j = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(j["mime"].as_str().unwrap(), "image/svg+xml");
    let decoded = base64::engine::general_purpose::STANDARD
        .decode(j["base64"].as_str().unwrap())
        .unwrap();
    assert_eq!(decoded, b"<svg>icon</svg>");
}

#[tokio::test]
async fn project_icon_prefers_devinorium_json_icon_path() {
    use base64::Engine;
    let (state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let dir = home.join("configured");
    std::fs::create_dir_all(dir.join("assets")).unwrap();
    std::fs::write(dir.join("favicon.svg"), "<svg>auto</svg>").unwrap();
    std::fs::write(dir.join("assets/logo.png"), b"png-bytes").unwrap();
    std::fs::write(
        dir.join("devinorium.json"),
        r#"{"iconPath": "assets/logo.png"}"#,
    )
    .unwrap();

    let body = r#"{"name":"configured","path":"configured"}"#;
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/projects", &cookie, body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let pid = serde_json::from_str::<serde_json::Value>(&body).unwrap()["id"]
        .as_i64()
        .unwrap();

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/icon"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let j = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(j["mime"].as_str().unwrap(), "image/png");
    let decoded = base64::engine::general_purpose::STANDARD
        .decode(j["base64"].as_str().unwrap())
        .unwrap();
    assert_eq!(decoded, b"png-bytes");
}

#[tokio::test]
async fn project_icon_404_when_no_icon() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/icon"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn project_icon_scoped_to_owner() {
    let (state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let dir = home.join("mine");
    std::fs::create_dir_all(&dir).unwrap();
    std::fs::write(dir.join("favicon.png"), b"png").unwrap();

    let body = r#"{"name":"mine","path":"mine"}"#;
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/projects", &cookie, body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let pid = serde_json::from_str::<serde_json::Value>(&body).unwrap()["id"]
        .as_i64()
        .unwrap();

    create_user(&app, &cookie, "alice", "alicepass123").await;
    let alice = login_as(&app, "alice", "alicepass123").await;
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/icon"),
            &alice,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn project_rejects_traversal() {
    let (state, _db) = app_state().await;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let body = r#"{"name":"devin","path":"devin/../etc"}"#;
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/projects", &cookie, body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("invalid"), "body: {body}");
}

#[tokio::test]
async fn project_rejects_windows_style_traversal() {
    let (state, _db) = app_state().await;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let body = r#"{"name":"devin","path":"devin\\..\\etc"}"#;
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/projects", &cookie, body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("invalid"), "body: {body}");
}

#[tokio::test]
async fn project_rejects_duplicate_path() {
    let (state, _db) = app_state().await;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let body = r#"{"name":"first","path":"dup"}"#;
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/projects", &cookie, body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED, "first project");

    let body = r#"{"name":"second","path":"dup"}"#;
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/projects", &cookie, body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CONFLICT);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("path"), "body: {body}");
}

#[tokio::test]
async fn project_rejects_duplicate_name() {
    let (state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let first_dir = home.join("first_dir");
    let second_dir = home.join("second_dir");

    let body = format!(r#"{{"name":"dup","path":"{}"}}"#, first_dir.display());
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/projects", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED, "first project");

    let body = format!(r#"{{"name":"dup","path":"{}"}}"#, second_dir.display());
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/projects", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CONFLICT);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("name"), "body: {body}");
}

#[tokio::test]
async fn project_rejects_duplicate_path_with_tilde() {
    let (state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let body = r#"{"name":"tilde","path":"~/dup2"}"#;
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/projects", &cookie, body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED, "first project");

    let body = format!(
        r#"{{"name":"abs","path":"{}"}}"#,
        home.join("dup2").display()
    );
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/projects", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CONFLICT);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("path"), "body: {body}");
}

#[tokio::test]
async fn project_delete_cascades_threads() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            &format!("/api/projects/{pid}"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NO_CONTENT);

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/project"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn project_reorder_updates_list() {
    let (state, _db) = app_state().await;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let id1 = create_project(&app, &cookie).await;
    let id2 = create_project(&app, &cookie).await;
    let id3 = create_project(&app, &cookie).await;

    let body = format!(r#"{{"project_ids":[{id3},{id1},{id2}]}}"#);
    let resp = app
        .clone()
        .oneshot(authed("PATCH", "/api/projects/reorder", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/projects", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let list: serde_json::Value = serde_json::from_str(&body).unwrap();
    let ids: Vec<i64> = list
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v["id"].as_i64().unwrap())
        .collect();
    assert_eq!(ids, vec![id3, id1, id2]);

    // Missing a project is rejected.
    let body = format!(r#"{{"project_ids":[{id3},{id1}]}}"#);
    let resp = app
        .clone()
        .oneshot(authed("PATCH", "/api/projects/reorder", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

    // Duplicate project ids are rejected.
    let body = format!(r#"{{"project_ids":[{id3},{id3},{id1}]}}"#);
    let resp = app
        .clone()
        .oneshot(authed("PATCH", "/api/projects/reorder", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn project_reorder_keeps_pinned_projects_first() {
    let (state, _db) = app_state().await;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let id1 = create_project(&app, &cookie).await;
    let id2 = create_project(&app, &cookie).await;

    // Pin the second project.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/projects/{id2}/pin"),
            &cookie,
            r#"{"pinned":true}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    // Reorder with the unpinned project first; pinned should still float to top.
    let body = format!(r#"{{"project_ids":[{id1},{id2}]}}"#);
    let resp = app
        .clone()
        .oneshot(authed("PATCH", "/api/projects/reorder", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/projects", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let list: serde_json::Value = serde_json::from_str(&body).unwrap();
    let ids: Vec<i64> = list
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v["id"].as_i64().unwrap())
        .collect();
    assert_eq!(ids, vec![id2, id1]);
}

#[tokio::test]
async fn project_rename_updates_name() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/projects/{pid}"),
            &cookie,
            r#"{"name":"Renamed"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["name"].as_str().unwrap(), "Renamed");
    assert_eq!(v["id"].as_i64().unwrap(), pid);

    // The list reflects the new name.
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/projects", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let list: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert_eq!(list.as_array().unwrap().len(), 1);
    assert!(list[0]["name"].as_str().unwrap().contains("Renamed"));
}

#[tokio::test]
async fn project_rename_rejects_empty_name() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/projects/{pid}"),
            &cookie,
            r#"{"name":"   "}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn project_rename_is_isolated_between_users() {
    let (app, _db) = make_app().await;
    let owner_cookie = login(&app).await;

    create_user(&app, &owner_cookie, "alice", "alicepass123").await;
    let owner_pid = create_project(&app, &owner_cookie).await;

    let alice_cookie = login_as(&app, "alice", "alicepass123").await;
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/projects/{owner_pid}"),
            &alice_cookie,
            r#"{"name":"Stolen"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn project_pin_success_and_sorts_first() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let _pid_a = create_project(&app, &cookie).await;
    let pid_b = create_project(&app, &cookie).await;

    // Pin the second project.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/projects/{pid_b}/pin"),
            &cookie,
            r#"{"pinned":true}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert!(v["pinned"].as_bool().unwrap());
    assert_eq!(v["id"].as_i64().unwrap(), pid_b);

    // Listing projects puts the pinned one first.
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/projects", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let list: Vec<serde_json::Value> = serde_json::from_str(&body).unwrap();
    assert_eq!(list.len(), 2);
    assert!(list[0]["pinned"].as_bool().unwrap());
    assert_eq!(list[0]["id"].as_i64().unwrap(), pid_b);
}

#[tokio::test]
async fn project_unpin_success() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/projects/{pid}/pin"),
            &cookie,
            r#"{"pinned":true}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/projects/{pid}/pin"),
            &cookie,
            r#"{"pinned":false}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/projects", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let list: Vec<serde_json::Value> = serde_json::from_str(&body).unwrap();
    assert!(!list[0]["pinned"].as_bool().unwrap());
}

#[tokio::test]
async fn project_no_op_pin_does_not_update_updated_at() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;

    let first = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/projects/{pid}/pin"),
            &cookie,
            r#"{"pinned":true}"#,
        ))
        .await
        .unwrap();
    assert_eq!(first.status(), StatusCode::OK);
    let body = body_str(first.into_body()).await;
    let first_v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let first_updated = first_v["updated_at"].as_str().unwrap();

    let second = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/projects/{pid}/pin"),
            &cookie,
            r#"{"pinned":true}"#,
        ))
        .await
        .unwrap();
    assert_eq!(second.status(), StatusCode::OK);
    let body = body_str(second.into_body()).await;
    let second_v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let second_updated = second_v["updated_at"].as_str().unwrap();

    assert_eq!(first_updated, second_updated);
}

#[tokio::test]
async fn project_pin_is_isolated_between_users() {
    let (app, _db) = make_app().await;
    let owner_cookie = login(&app).await;
    create_user(&app, &owner_cookie, "alice", "alicepass123").await;
    let owner_pid = create_project(&app, &owner_cookie).await;

    let alice_cookie = login_as(&app, "alice", "alicepass123").await;
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/projects/{owner_pid}/pin"),
            &alice_cookie,
            r#"{"pinned":true}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn project_accepts_tilde_with_trailing_slash() {
    let (state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let body = r#"{"name":"home","path":"~/"}"#;
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/projects", &cookie, body))
        .await
        .unwrap();
    assert_eq!(
        resp.status(),
        StatusCode::CREATED,
        "body: {}",
        body_str(resp.into_body()).await
    );
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["path"].as_str().unwrap(), home.to_str().unwrap());
}

#[tokio::test]
async fn file_manager_lists_absolute_path_with_spaces() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let outside = tempfile::tempdir().unwrap().keep();
    let target = outside.join("my drive").join("my app");
    std::fs::create_dir_all(&target).unwrap();

    let encoded = target.to_string_lossy().replace(' ', "%20");
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/files?path={encoded}"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
}

#[tokio::test]
async fn file_manager_confines_non_owner_to_project_roots() {
    let (state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let app = devinorium::build_app(state);
    let owner_cookie = login(&app).await;
    create_user(&app, &owner_cookie, "alice", "alicepass123").await;
    let alice_cookie = login_as(&app, "alice", "alicepass123").await;

    // The managed project root defaults to the server home dir.
    let inside = home.join("scratch.txt");
    std::fs::write(&inside, "hello").unwrap();
    let creds = home.join(".ssh");
    std::fs::create_dir_all(&creds).unwrap();
    std::fs::write(creds.join("id_rsa"), "secret").unwrap();

    // Absolute path outside every authorized root -> rejected.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/files/content?path=/etc/hostname",
            &alice_cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

    // Credential locations are rejected even inside an authorized root.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/files/content?path={}", creds.join("id_rsa").display()),
            &alice_cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

    // Absolute path inside the managed root -> allowed.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/files/content?path={}", inside.display()),
            &alice_cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    // The owner is unaffected.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/files/content?path=/etc/hostname",
            &owner_cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
}

#[tokio::test]
async fn file_manager_non_owner_listing_hides_credentials() {
    let (state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let app = devinorium::build_app(state);
    let owner_cookie = login(&app).await;
    create_user(&app, &owner_cookie, "alice", "alicepass123").await;
    let alice_cookie = login_as(&app, "alice", "alicepass123").await;

    std::fs::create_dir_all(home.join(".ssh")).unwrap();
    std::fs::write(home.join(".env"), "SECRET=1").unwrap();
    std::fs::write(home.join("notes.txt"), "hi").unwrap();

    // Non-owner listing of the managed root hides credential entries.
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/files", &alice_cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("notes.txt"), "body: {body}");
    assert!(!body.contains(".ssh"), "body: {body}");
    assert!(!body.contains(".env"), "body: {body}");

    // The owner still sees them.
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/files", &owner_cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    assert!(body.contains(".ssh"), "body: {body}");
    assert!(body.contains(".env"), "body: {body}");
}

#[tokio::test]
async fn file_manager_non_owner_write_outside_roots_rejected() {
    let (state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let app = devinorium::build_app(state);
    let owner_cookie = login(&app).await;
    create_user(&app, &owner_cookie, "alice", "alicepass123").await;
    let alice_cookie = login_as(&app, "alice", "alicepass123").await;

    let outside = tempfile::tempdir().unwrap().keep().join("evil.txt");
    let resp = app
        .clone()
        .oneshot(authed(
            "PUT",
            "/api/files/content",
            &alice_cookie,
            &format!(r#"{{"path":"{}","content":"x"}}"#, outside.display()),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
    assert!(!outside.exists());

    // Inside the managed root works.
    let inside = home.join("ok.txt");
    let resp = app
        .clone()
        .oneshot(authed(
            "PUT",
            "/api/files/content",
            &alice_cookie,
            &format!(r#"{{"path":"{}","content":"x"}}"#, inside.display()),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
}

#[tokio::test]
async fn file_manager_non_owner_upload_outside_roots_rejected() {
    let (app, _db) = make_app().await;
    let owner_cookie = login(&app).await;
    create_user(&app, &owner_cookie, "alice", "alicepass123").await;
    let alice_cookie = login_as(&app, "alice", "alicepass123").await;

    let outside = tempfile::tempdir().unwrap().keep();
    let boundary = "----fmboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"path\"\r\n\r\n{}\r\n--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"evil.txt\"\r\nContent-Type: text/plain\r\n\r\nhi\r\n--{boundary}--\r\n",
        outside.display()
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/files")
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &alice_cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
    assert!(!outside.join("evil.txt").exists());
}

#[tokio::test]
async fn non_owner_project_create_is_confined_to_managed_roots() {
    let (state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let app = devinorium::build_app(state);
    let owner_cookie = login(&app).await;
    create_user(&app, &owner_cookie, "alice", "alicepass123").await;
    let alice_cookie = login_as(&app, "alice", "alicepass123").await;

    // Relative path lands under the managed project root.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/projects",
            &alice_cookie,
            r#"{"name":"mine","path":"mine"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(
        resp.status(),
        StatusCode::CREATED,
        "body: {}",
        body_str(resp.into_body()).await
    );

    // Absolute path outside the managed roots is rejected.
    let outside = tempfile::tempdir().unwrap().keep();
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/projects",
            &alice_cookie,
            &format!(
                r#"{{"name":"escape","path":"{}"}}"#,
                outside.join("x").display()
            ),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

    // The managed root itself and credential locations are rejected.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/projects",
            &alice_cookie,
            &format!(r#"{{"name":"root","path":"{}"}}"#, home.display()),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/projects",
            &alice_cookie,
            &format!(
                r#"{{"name":"ssh","path":"{}"}}"#,
                home.join(".ssh").display()
            ),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

    // The owner can still register an arbitrary directory.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/projects",
            &owner_cookie,
            &format!(r#"{{"name":"anywhere","path":"{}"}}"#, outside.display()),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
}

#[tokio::test]
async fn file_manager_uploads_to_absolute_dir_with_spaces() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let outside = tempfile::tempdir().unwrap().keep();
    let dest_dir = outside.join("my drive").join("my app");
    std::fs::create_dir_all(&dest_dir).unwrap();

    let boundary = "----fmboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"path\"\r\n\r\n{}\r\n--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"hello.txt\"\r\nContent-Type: text/plain\r\n\r\nhi there\r\n--{boundary}--\r\n",
        dest_dir.display()
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/files")
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let file = dest_dir.join("hello.txt");
    assert!(file.exists());
}

#[tokio::test]
async fn thread_group_create_list_rename_delete() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    // Create a group.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/thread-groups",
            &cookie,
            r#"{"name":"My Group"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let gid: i64 = serde_json::from_str::<serde_json::Value>(&body).unwrap()["id"]
        .as_i64()
        .unwrap();

    // List groups.
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/thread-groups", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("My Group"), "body: {body}");

    // Rename.
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/thread-groups/{gid}"),
            &cookie,
            r#"{"name":"Renamed Group"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    // Verify rename.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/thread-groups/{gid}"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("Renamed Group"), "body: {body}");

    // Delete.
    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            &format!("/api/thread-groups/{gid}"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
}

#[tokio::test]
async fn thread_group_missing_id_returns_404_and_rename_trims() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            "/api/thread-groups/999999",
            &cookie,
            r#"{"name":"nope"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);

    let resp = app
        .clone()
        .oneshot(authed("DELETE", "/api/thread-groups/999999", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/thread-groups",
            &cookie,
            r#"{"name":"Pad"}"#,
        ))
        .await
        .unwrap();
    let gid: i64 = serde_json::from_str::<serde_json::Value>(&body_str(resp.into_body()).await)
        .unwrap()["id"]
        .as_i64()
        .unwrap();

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/thread-groups/{gid}"),
            &cookie,
            r#"{"name":"  Trimmed  "}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(
        app.clone()
            .oneshot(authed(
                "GET",
                &format!("/api/thread-groups/{gid}"),
                &cookie,
                "",
            ))
            .await
            .unwrap()
            .into_body(),
    )
    .await;
    assert!(body.contains(r#""name":"Trimmed""#), "body: {body}");
}

#[tokio::test]
async fn thread_group_with_threads() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;

    // Create two threads. Both need messages so they aren't treated as
    // empty drafts and deleted when the next thread is created.
    let tid_a = make_thread(&app, &cookie, pid, "Thread A").await;
    seed_messages(&db, &tid_a, 1, "msg-a").await;
    let tid_b = make_thread(&app, &cookie, pid, "Thread B").await;
    seed_messages(&db, &tid_b, 1, "msg-b").await;

    // Create a group and move both threads into it.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/thread-groups",
            &cookie,
            &format!(r#"{{"name":"Group 1","thread_ids":["{tid_a}","{tid_b}"]}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let gid: i64 = serde_json::from_str::<serde_json::Value>(&body_str(resp.into_body()).await)
        .unwrap()["id"]
        .as_i64()
        .unwrap();

    // Verify thread A has the group id.
    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid_a}"), &cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    assert!(
        body.contains(&format!(r#""thread_group_id":{gid}"#)),
        "body: {body}"
    );

    // Move thread A out of the group (ungroup).
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid_a}"),
            &cookie,
            r#"{"thread_group_id":null}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    // Verify thread A is now ungrouped.
    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid_a}"), &cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    assert!(body.contains(r#""thread_group_id":null"#), "body: {body}");

    // Delete the group — thread B should become ungrouped.
    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            &format!("/api/thread-groups/{gid}"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    // Verify thread B is now ungrouped.
    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid_b}"), &cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    assert!(body.contains(r#""thread_group_id":null"#), "body: {body}");
}

async fn create_project_group(app: &Router, cookie: &str, name: &str) -> i64 {
    let body = format!(r#"{{"name":"{name}"}}"#);
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/project-groups", cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    serde_json::from_str::<serde_json::Value>(&body).unwrap()["id"]
        .as_i64()
        .unwrap()
}

#[tokio::test]
async fn project_group_create_list_rename_delete() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let gid = create_project_group(&app, &cookie, "facebook").await;

    // Duplicate names are rejected.
    let status = request_status(
        app.clone(),
        &cookie,
        "POST",
        "/api/project-groups",
        r#"{"name":"facebook"}"#,
    )
    .await;
    assert_eq!(status, StatusCode::CONFLICT);

    // List groups.
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/project-groups", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("facebook"), "body: {body}");

    // Rename.
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/project-groups/{gid}"),
            &cookie,
            r#"{"name":"meta"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/project-groups/{gid}"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("meta"), "body: {body}");

    // Empty names are rejected.
    let status = request_status(
        app.clone(),
        &cookie,
        "PATCH",
        &format!("/api/project-groups/{gid}"),
        r#"{"name":"  "}"#,
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);

    // Delete.
    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            &format!("/api/project-groups/{gid}"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
}

#[tokio::test]
async fn project_group_assign_and_ungroup() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let gid = create_project_group(&app, &cookie, "work").await;

    // Assign the project to the group.
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/projects/{pid}/group"),
            &cookie,
            &format!(r#"{{"group_id":{gid}}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(
        body.contains(&format!(r#""group_id":{gid}"#)),
        "body: {body}"
    );

    // The list payload carries the assignment too.
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/projects", &cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    assert!(
        body.contains(&format!(r#""group_id":{gid}"#)),
        "body: {body}"
    );

    // Assigning to a group that does not exist fails.
    let status = request_status(
        app.clone(),
        &cookie,
        "PATCH",
        &format!("/api/projects/{pid}/group"),
        r#"{"group_id":99999}"#,
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);

    // Ungroup with null.
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/projects/{pid}/group"),
            &cookie,
            r#"{"group_id":null}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains(r#""group_id":null"#), "body: {body}");
}

#[tokio::test]
async fn project_group_create_with_project_ids() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let pid_a = create_project(&app, &cookie).await;
    let pid_b = create_project(&app, &cookie).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/project-groups",
            &cookie,
            &format!(r#"{{"name":"batch","project_ids":[{pid_a},{pid_b}]}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let gid: i64 = serde_json::from_str::<serde_json::Value>(&body_str(resp.into_body()).await)
        .unwrap()["id"]
        .as_i64()
        .unwrap();

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/projects", &cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    let projects: serde_json::Value = serde_json::from_str(&body).unwrap();
    let projects = projects.as_array().unwrap();
    for pid in [pid_a, pid_b] {
        let p = projects
            .iter()
            .find(|p| p["id"].as_i64().unwrap() == pid)
            .unwrap();
        assert_eq!(p["group_id"].as_i64().unwrap(), gid, "body: {body}");
    }
}

#[tokio::test]
async fn project_group_delete_ungroups_projects() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let gid = create_project_group(&app, &cookie, "temp").await;

    let status = request_status(
        app.clone(),
        &cookie,
        "PATCH",
        &format!("/api/projects/{pid}/group"),
        &format!(r#"{{"group_id":{gid}}}"#),
    )
    .await;
    assert_eq!(status, StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            &format!("/api/project-groups/{gid}"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    // The project survives and is ungrouped.
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/projects", &cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    assert!(body.contains(r#""group_id":null"#), "body: {body}");
}

#[tokio::test]
async fn project_group_is_isolated_between_users() {
    let (app, _db) = make_app().await;
    let owner_cookie = login(&app).await;
    create_user(&app, &owner_cookie, "alice", "password1234").await;
    let alice_cookie = login_as(&app, "alice", "password1234").await;

    // Owner's group must not be listable or assignable by alice.
    let gid = create_project_group(&app, &owner_cookie, "owner-only").await;
    let alice_pid = create_project(&app, &alice_cookie).await;

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/project-groups", &alice_cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    assert!(!body.contains("owner-only"), "body: {body}");

    let status = request_status(
        app.clone(),
        &alice_cookie,
        "PATCH",
        &format!("/api/projects/{alice_pid}/group"),
        &format!(r#"{{"group_id":{gid}}}"#),
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn project_group_rename_conflict_and_missing() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let gid = create_project_group(&app, &cookie, "one").await;
    create_project_group(&app, &cookie, "two").await;

    // Renaming onto an existing name is a conflict.
    let status = request_status(
        app.clone(),
        &cookie,
        "PATCH",
        &format!("/api/project-groups/{gid}"),
        r#"{"name":"two"}"#,
    )
    .await;
    assert_eq!(status, StatusCode::CONFLICT);

    // Renaming a group that does not exist is a 404.
    let status = request_status(
        app.clone(),
        &cookie,
        "PATCH",
        "/api/project-groups/99999",
        r#"{"name":"x"}"#,
    )
    .await;
    assert_eq!(status, StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn project_group_delete_unknown_returns_404() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed("DELETE", "/api/project-groups/99999", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/project-groups/99999", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn project_group_create_rejects_foreign_project_ids() {
    let (app, _db) = make_app().await;
    let owner_cookie = login(&app).await;
    create_user(&app, &owner_cookie, "alice", "password1234").await;
    let alice_cookie = login_as(&app, "alice", "password1234").await;

    let owner_pid = create_project(&app, &owner_cookie).await;
    let alice_pid = create_project(&app, &alice_cookie).await;

    // Another user's project id is rejected outright.
    let status = request_status(
        app.clone(),
        &alice_cookie,
        "POST",
        "/api/project-groups",
        &format!(r#"{{"name":"x","project_ids":[{owner_pid}]}}"#),
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);

    // A mix of own and foreign ids is rejected too, and no group is made.
    let status = request_status(
        app.clone(),
        &alice_cookie,
        "POST",
        "/api/project-groups",
        &format!(r#"{{"name":"y","project_ids":[{alice_pid},{owner_pid}]}}"#),
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/project-groups", &alice_cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    assert!(!body.contains(r#""name":"#), "body: {body}");
}

#[tokio::test]
async fn project_group_cross_user_rename_delete_and_assign() {
    let (app, _db) = make_app().await;
    let owner_cookie = login(&app).await;
    create_user(&app, &owner_cookie, "alice", "password1234").await;
    let alice_cookie = login_as(&app, "alice", "password1234").await;

    let gid = create_project_group(&app, &owner_cookie, "owner-g").await;
    let owner_pid = create_project(&app, &owner_cookie).await;

    // Alice cannot rename, delete, or read the owner's group.
    let status = request_status(
        app.clone(),
        &alice_cookie,
        "PATCH",
        &format!("/api/project-groups/{gid}"),
        r#"{"name":"stolen"}"#,
    )
    .await;
    assert_eq!(status, StatusCode::NOT_FOUND);

    let status = request_status(
        app.clone(),
        &alice_cookie,
        "DELETE",
        &format!("/api/project-groups/{gid}"),
        "",
    )
    .await;
    assert_eq!(status, StatusCode::NOT_FOUND);

    // Alice cannot assign the owner's project into her own group.
    let alice_gid = create_project_group(&app, &alice_cookie, "alice-g").await;
    let status = request_status(
        app.clone(),
        &alice_cookie,
        "PATCH",
        &format!("/api/projects/{owner_pid}/group"),
        &format!(r#"{{"group_id":{alice_gid}}}"#),
    )
    .await;
    assert_eq!(status, StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn thread_isolation_between_users() {
    let (app, db) = make_app().await;
    let owner_cookie = login(&app).await;

    // Owner creates a second user.
    create_user(&app, &owner_cookie, "alice", "alicepass123").await;

    // Owner creates a project and a thread.
    let owner_pid = create_project(&app, &owner_cookie).await;
    let owner_tid = make_thread(&app, &owner_cookie, owner_pid, "owner-thread").await;

    // Alice logs in.
    let alice_cookie = login_as(&app, "alice", "alicepass123").await;

    // Alice cannot see owner's thread.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{owner_tid}"),
            &alice_cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);

    // Alice's thread list is empty.
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/threads", &alice_cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    assert_eq!(body, "[]");

    let _ = db;
}

#[tokio::test]
async fn thread_rejects_invalid_permission_mode() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let resp = app
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"title":"T","permission_mode":"god-mode"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn thread_accepts_each_valid_permission_mode() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    for mode in &["normal", "accept-edits", "smart", "bypass"] {
        let resp = app
            .clone()
            .oneshot(authed(
                "POST",
                "/api/threads",
                &cookie,
                &format!(r#"{{"project_id":{pid},"title":"T-{mode}","permission_mode":"{mode}"}}"#),
            ))
            .await
            .unwrap();
        assert_eq!(
            resp.status(),
            StatusCode::CREATED,
            "mode {mode} should be accepted"
        );
    }
}

#[tokio::test]
async fn permission_response_to_other_thread_keeps_pending_request() {
    let (state, db) = app_state().await;
    let app = devinorium::build_app(state.clone());
    let cookie = login(&app).await;
    let owner_id = db.get_user_by_username("owner").await.unwrap().unwrap().id;
    let pid_a = create_project(&app, &cookie).await;
    let pid_b = create_project(&app, &cookie).await;
    let tid_a = make_thread(&app, &cookie, pid_a, "a").await;
    let tid_b = make_thread(&app, &cookie, pid_b, "b").await;

    let (tx, rx) = tokio::sync::oneshot::channel::<String>();
    state.pending_permission_requests.lock().await.insert(
        (tid_a.clone(), "req-1".to_string()),
        devinorium::PendingPermissionRequest {
            user_id: owner_id,
            nonce: 1,
            sender: tx,
        },
    );

    // A response posted under a different thread must not consume the entry.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/threads/{tid_b}/permission/req-1"),
            &cookie,
            r#"{"option_id":"yes"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);
    assert!(state
        .pending_permission_requests
        .lock()
        .await
        .contains_key(&(tid_a.clone(), "req-1".to_string())));

    // The owning thread consumes it normally.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/threads/{tid_a}/permission/req-1"),
            &cookie,
            r#"{"option_id":"yes"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    assert_eq!(rx.await.unwrap(), "yes");
}

#[tokio::test]
async fn ask_response_to_other_thread_keeps_pending_request() {
    let (state, db) = app_state().await;
    let app = devinorium::build_app(state.clone());
    let cookie = login(&app).await;
    let owner_id = db.get_user_by_username("owner").await.unwrap().unwrap().id;
    let pid_a = create_project(&app, &cookie).await;
    let pid_b = create_project(&app, &cookie).await;
    let tid_a = make_thread(&app, &cookie, pid_a, "a").await;
    let tid_b = make_thread(&app, &cookie, pid_b, "b").await;

    let (tx, rx) = tokio::sync::oneshot::channel();
    state.pending_ask_requests.lock().await.insert(
        (tid_a.clone(), "req-1".to_string()),
        devinorium::PendingAskRequest {
            user_id: owner_id,
            nonce: 1,
            sender: tx,
        },
    );

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/threads/{tid_b}/ask/req-1"),
            &cookie,
            r#"{"answers":{"x":"y"}}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);
    assert!(state
        .pending_ask_requests
        .lock()
        .await
        .contains_key(&(tid_a.clone(), "req-1".to_string())));

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/threads/{tid_a}/ask/req-1"),
            &cookie,
            r#"{"answers":{"x":"y"}}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let answers = rx.await.unwrap().unwrap();
    assert_eq!(answers["x"], "y");
}

/// Fires two requests with the same request id in one run so the second
/// must cancel instead of evicting the first from the map.
struct DupRequestProvider {
    seen: Arc<std::sync::Mutex<Vec<String>>>,
    ask: bool,
}

impl DupRequestProvider {
    async fn drive_ask(&self, cb: &devinorium::providers::AskCallback) {
        let mk = || devinorium::providers::AskRequest {
            request_id: "dup-1".into(),
            message: "need input".into(),
            questions: vec![],
        };
        use devinorium::providers::AskOutcome as Outcome;
        let first = tokio::spawn(cb(mk()));
        tokio::time::sleep(std::time::Duration::from_millis(100)).await;
        let second = match cb(mk()).await {
            Outcome::Cancel => "second:cancel".to_string(),
            Outcome::Answers(_) => "second:answers".into(),
        };
        self.seen.lock().unwrap().push(second);
        let first = match first.await.unwrap() {
            Outcome::Answers(_) => "first:answers".to_string(),
            Outcome::Cancel => "first:cancel".into(),
        };
        self.seen.lock().unwrap().push(first);
    }

    async fn drive(&self, cb: &devinorium::providers::PermissionCallback) {
        let mk = || devinorium::providers::PermissionRequest {
            request_id: "dup-1".into(),
            scope: "exec".into(),
            title: "run thing".into(),
            input: None,
            options: vec![],
        };
        use devinorium::providers::PermissionOutcome as Outcome;
        let first = tokio::spawn(cb(mk()));
        tokio::time::sleep(std::time::Duration::from_millis(100)).await;
        let second = match cb(mk()).await {
            Outcome::Cancel => "second:cancel".to_string(),
            Outcome::Allow { .. } => "second:allow".into(),
        };
        self.seen.lock().unwrap().push(second);
        let first = match first.await.unwrap() {
            Outcome::Allow { option_id } => format!("first:allow:{option_id}"),
            Outcome::Cancel => "first:cancel".into(),
        };
        self.seen.lock().unwrap().push(first);
    }
}

#[async_trait]
impl Provider for DupRequestProvider {
    fn id(&self) -> &str {
        "dup-request"
    }
    fn name(&self) -> &str {
        "DupRequest"
    }
    async fn list_models(&self) -> anyhow::Result<Vec<ModelInfo>> {
        Ok(vec![ModelInfo {
            id: "m".into(),
            label: "m".into(),
            cost_tier: "free".into(),
            family: "m".into(),
            cost_summary: "free".into(),
            max_context_tokens: 1,
            max_output_tokens: 1,
            is_new: false,
            is_beta: false,
            default_reasoning_effort: None,
            supported_reasoning_efforts: vec![],
        }])
    }
    async fn start(&self, req: StartRequest) -> anyhow::Result<StartResponse> {
        if self.ask {
            if let Some(cb) = &req.options.ask_callback {
                self.drive_ask(cb).await;
            }
        } else if let Some(cb) = &req.options.permission_callback {
            self.drive(cb).await;
        }
        Ok(StartResponse {
            session_id: "dup-session".into(),
            reply: "done".into(),
            thinking: String::new(),
            parts: vec![],
            title: "t".into(),
            usage: None,
        })
    }
    async fn send(&self, req: SendRequest) -> anyhow::Result<SendResponse> {
        if self.ask {
            if let Some(cb) = &req.options.ask_callback {
                self.drive_ask(cb).await;
            }
        } else if let Some(cb) = &req.options.permission_callback {
            self.drive(cb).await;
        }
        Ok(SendResponse {
            reply: "done".into(),
            thinking: String::new(),
            parts: vec![],
            usage: None,
        })
    }
    async fn health_check(&self) -> anyhow::Result<()> {
        Ok(())
    }
}

#[tokio::test]
async fn duplicate_permission_request_id_keeps_first_pending() {
    let seen = Arc::new(std::sync::Mutex::new(Vec::<String>::new()));
    let (mut state, _db) = app_state().await;
    state.provider = Arc::new(DupRequestProvider {
        seen: seen.clone(),
        ask: false,
    });
    let app = devinorium::build_app(state.clone());
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "dup").await;

    let app2 = app.clone();
    let cookie2 = cookie.clone();
    let tid2 = tid.clone();
    let send = tokio::spawn(async move {
        let boundary = "----dupboundary";
        let body = format!(
            "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\ngo\r\n--{boundary}--\r\n"
        );
        app2.oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid2}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie2)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
    });

    let key = (tid.clone(), "dup-1".to_string());
    for _ in 0..50 {
        if state
            .pending_permission_requests
            .lock()
            .await
            .contains_key(&key)
        {
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
    }
    assert!(state
        .pending_permission_requests
        .lock()
        .await
        .contains_key(&key));

    // The duplicate must be rejected while the first request is still
    // pending; only then is it safe to answer the first without racing
    // the second insert.
    for _ in 0..50 {
        if seen
            .lock()
            .unwrap()
            .iter()
            .any(|s| s.starts_with("second:"))
        {
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
    }
    assert!(seen.lock().unwrap().contains(&"second:cancel".to_string()));

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/threads/{tid}/permission/dup-1"),
            &cookie,
            r#"{"option_id":"yes"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = tokio::time::timeout(std::time::Duration::from_secs(10), send)
        .await
        .expect("send stream did not finish")
        .unwrap()
        .unwrap();
    body_str(resp.into_body()).await;
    assert!(seen
        .lock()
        .unwrap()
        .contains(&"first:allow:yes".to_string()));
}

#[tokio::test]
async fn duplicate_ask_request_id_keeps_first_pending() {
    let seen = Arc::new(std::sync::Mutex::new(Vec::<String>::new()));
    let (mut state, _db) = app_state().await;
    state.provider = Arc::new(DupRequestProvider {
        seen: seen.clone(),
        ask: true,
    });
    let app = devinorium::build_app(state.clone());
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "dup").await;

    let app2 = app.clone();
    let cookie2 = cookie.clone();
    let tid2 = tid.clone();
    let send = tokio::spawn(async move {
        let boundary = "----dupboundary";
        let body = format!(
            "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\ngo\r\n--{boundary}--\r\n"
        );
        app2.oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid2}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie2)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
    });

    let key = (tid.clone(), "dup-1".to_string());
    for _ in 0..50 {
        if state.pending_ask_requests.lock().await.contains_key(&key) {
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
    }
    assert!(state.pending_ask_requests.lock().await.contains_key(&key));

    for _ in 0..50 {
        if seen
            .lock()
            .unwrap()
            .iter()
            .any(|s| s.starts_with("second:"))
        {
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
    }
    assert!(seen.lock().unwrap().contains(&"second:cancel".to_string()));

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/threads/{tid}/ask/dup-1"),
            &cookie,
            r#"{"answers":{"x":"y"}}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = tokio::time::timeout(std::time::Duration::from_secs(10), send)
        .await
        .expect("send stream did not finish")
        .unwrap()
        .unwrap();
    body_str(resp.into_body()).await;
    assert!(seen.lock().unwrap().contains(&"first:answers".to_string()));
}

#[tokio::test]
async fn zombie_permission_slot_is_taken_over() {
    let seen = Arc::new(std::sync::Mutex::new(Vec::<String>::new()));
    let (mut state, db) = app_state().await;
    state.provider = Arc::new(DupRequestProvider {
        seen: seen.clone(),
        ask: false,
    });
    let app = devinorium::build_app(state.clone());
    let cookie = login(&app).await;
    let owner_id = db.get_user_by_username("owner").await.unwrap().unwrap().id;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "dup").await;

    // A dead waiter still occupies the key; the next request with the same
    // id must reclaim the slot instead of cancelling against a corpse.
    let (dead_tx, dead_rx) = tokio::sync::oneshot::channel::<String>();
    drop(dead_rx);
    state.pending_permission_requests.lock().await.insert(
        (tid.clone(), "dup-1".to_string()),
        devinorium::PendingPermissionRequest {
            user_id: owner_id,
            nonce: 0,
            sender: dead_tx,
        },
    );

    let app2 = app.clone();
    let cookie2 = cookie.clone();
    let tid2 = tid.clone();
    let send = tokio::spawn(async move {
        let boundary = "----dupboundary";
        let body = format!(
            "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\ngo\r\n--{boundary}--\r\n"
        );
        app2.oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid2}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie2)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
    });

    let key = (tid.clone(), "dup-1".to_string());
    for _ in 0..50 {
        let taken = state
            .pending_permission_requests
            .lock()
            .await
            .get(&key)
            .is_some_and(|p| p.nonce != 0);
        if taken {
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
    }
    assert!(state
        .pending_permission_requests
        .lock()
        .await
        .get(&key)
        .is_some_and(|p| p.nonce != 0));

    for _ in 0..50 {
        if seen
            .lock()
            .unwrap()
            .iter()
            .any(|s| s.starts_with("second:"))
        {
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
    }
    assert!(seen.lock().unwrap().contains(&"second:cancel".to_string()));

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/threads/{tid}/permission/dup-1"),
            &cookie,
            r#"{"option_id":"yes"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = tokio::time::timeout(std::time::Duration::from_secs(10), send)
        .await
        .expect("send stream did not finish")
        .unwrap()
        .unwrap();
    body_str(resp.into_body()).await;
    assert!(seen
        .lock()
        .unwrap()
        .contains(&"first:allow:yes".to_string()));
}

#[tokio::test]
async fn disabled_user_cannot_access_protected_routes() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    // Owner creates a second user.
    let bob_id = create_user(&app, &cookie, "bob", "bobpass12345").await;

    // Bob logs in.
    let bob_cookie = login_as(&app, "bob", "bobpass12345").await;

    // Bob can access /me initially.
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/auth/me", &bob_cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    // Owner disables bob via the accounts API.
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/users/{bob_id}"),
            &cookie,
            r#"{"disabled":true}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("\"ok\":true"), "body: {body}");

    // Verify in the DB.
    let bob = db.get_user_by_id(bob_id).await.unwrap().unwrap();
    assert!(bob.disabled);

    // Bob's existing session should now be rejected by the middleware.
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/auth/me", &bob_cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn send_rejects_oversized_attachment() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    // Build a multipart body with a >8 MiB attachment.
    let boundary = "----bigboundary";
    let big = "x".repeat(9 * 1024 * 1024);
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\nhi\r\n--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"big.bin\"\r\nContent-Type: application/octet-stream\r\n\r\n{big}\r\n--{boundary}--\r\n"
    );
    let resp = app
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::PAYLOAD_TOO_LARGE);
}

#[tokio::test]
async fn send_rejects_empty_prompt() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let boundary = "----emptyboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\n   \r\n--{boundary}--\r\n"
    );
    let resp = app
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn provider_list_requires_auth_and_returns_devin_cli() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/providers", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("devin-cli"), "body: {body}");
    assert!(body.contains("Devin CLI"), "body: {body}");
    assert!(body.contains("Antigravity CLI"), "body: {body}");
    // Every entry reports whether its CLI was found on this host.
    assert!(body.contains("\"installed\""), "body: {body}");
    assert!(body.contains("\"status\""), "body: {body}");
}

#[tokio::test]
async fn provider_list_reports_missing_binary() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    // Point the default provider at a binary that does not exist.
    sqlx::query(
        "UPDATE provider_instances SET command_path = '/nonexistent/devin' WHERE id = 'devin-cli'",
    )
    .execute(db.pool())
    .await
    .unwrap();

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/providers", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let entries: Vec<serde_json::Value> = serde_json::from_str(&body).unwrap();
    let devin = entries
        .iter()
        .find(|e| e["id"] == "devin-cli")
        .expect("devin-cli entry");
    assert_eq!(devin["installed"], false, "body: {body}");
    assert_eq!(devin["status"], "error", "body: {body}");
    assert!(
        devin["message"]
            .as_str()
            .unwrap_or_default()
            .contains("not found"),
        "body: {body}"
    );
}

#[cfg(unix)]
#[tokio::test]
async fn provider_list_reports_ready_for_default_command() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    // `true` ignores --version and exits 0 on every supported host, so the
    // entry is ready.
    sqlx::query("UPDATE provider_instances SET command_path = 'true' WHERE id = 'devin-cli'")
        .execute(db.pool())
        .await
        .unwrap();

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/providers", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let entries: Vec<serde_json::Value> = serde_json::from_str(&body).unwrap();
    let devin = entries
        .iter()
        .find(|e| e["id"] == "devin-cli")
        .expect("devin-cli entry");
    assert_eq!(devin["installed"], true, "body: {body}");
    assert_eq!(devin["status"], "ready", "body: {body}");
}

#[cfg(unix)]
#[tokio::test]
async fn provider_list_probes_instances_in_parallel() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    sqlx::query("UPDATE provider_instances SET command_path = 'true'")
        .execute(db.pool())
        .await
        .unwrap();
    let dir = tempfile::tempdir().unwrap();
    let starts = dir.path().join("starts");
    let gate = dir.path().join("gate");

    for (id, name) in [("probe-one", "Probe One"), ("probe-two", "Probe Two")] {
        let script = dir.path().join(id);
        std::fs::write(
            &script,
            format!(
                "#!/bin/sh\necho {id} >> '{}'\ni=0\nwhile [ ! -f '{}' ] && [ \"$i\" -lt 300 ]; do\n  sleep 0.01\n  i=$((i + 1))\ndone\n[ -f '{}' ]\n",
                starts.display(),
                gate.display(),
                gate.display(),
            ),
        )
        .unwrap();
        std::fs::set_permissions(&script, std::fs::Permissions::from_mode(0o755)).unwrap();
        db.create_provider_instance(&db::provider_instances::ProviderInstanceWrite {
            id: id.into(),
            driver: "acp".into(),
            display_name: name.into(),
            enabled: true,
            command_path: script.display().to_string(),
            command_args: "[]".into(),
            environment: "[]".into(),
            config: r#"{"customModels":[]}"#.into(),
            icon: String::new(),
            accent_color: String::new(),
            sort_order: 20,
        })
        .await
        .unwrap();
    }

    let request_app = app.clone();
    let request_cookie = cookie.clone();
    let request = tokio::spawn(async move {
        request_app
            .oneshot(authed(
                "GET",
                "/api/provider-instances",
                &request_cookie,
                "",
            ))
            .await
            .unwrap()
    });

    let mut both_started = false;
    for _ in 0..100 {
        let count = std::fs::read_to_string(&starts)
            .map(|contents| contents.lines().count())
            .unwrap_or(0);
        if count == 2 {
            both_started = true;
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(10)).await;
    }
    std::fs::write(&gate, "go").unwrap();
    assert!(both_started, "provider probes did not overlap");

    let resp = tokio::time::timeout(std::time::Duration::from_secs(5), request)
        .await
        .unwrap()
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let entries: Vec<serde_json::Value> = serde_json::from_str(&body).unwrap();
    assert_eq!(
        entries
            .iter()
            .filter(|entry| entry["id"]
                .as_str()
                .is_some_and(|id| id.starts_with("probe-")))
            .count(),
        2,
        "body: {body}"
    );
}

#[tokio::test]
async fn provider_instance_crud_is_owner_only_and_redacts_secrets() {
    let (app, db) = make_app().await;
    let owner_cookie = login(&app).await;
    create_user(&app, &owner_cookie, "alice", "alicepass123").await;
    let alice_cookie = login_as(&app, "alice", "alicepass123").await;

    let create_body = r#"{
        "driver":"acp",
        "display_name":"My Agent",
        "command_path":"agent",
        "command_args":["--prompt","two words"],
        "environment":[
            {"name":"TOKEN","value":"super-secret","sensitive":true},
            {"name":"REGION","value":"local","sensitive":false}
        ],
        "config":{"customModels":[{"id":"local-model","label":"Local Model"}]}
    }"#;
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/provider-instances",
            &alice_cookie,
            create_body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::FORBIDDEN);

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/provider-instances",
            &owner_cookie,
            create_body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let created: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert_eq!(created["id"], "my-agent");
    assert_eq!(created["driver"], "acp");
    assert_eq!(created["command_args"][1], "two words");
    assert_eq!(created["custom_models"][0]["id"], "local-model");
    let env = created["environment"].as_array().unwrap();
    let token = env.iter().find(|e| e["name"] == "TOKEN").unwrap();
    assert_eq!(token["sensitive"], true);
    assert_eq!(token["redacted"], true);
    assert!(token["value"].is_null(), "body: {body}");
    let region = env.iter().find(|e| e["name"] == "REGION").unwrap();
    assert_eq!(region["value"], "local");

    let stored = db.get_provider_instance("my-agent").await.unwrap().unwrap();
    assert!(stored.environment.contains("super-secret"));
    let audit: Option<(String,)> = sqlx::query_as(
        "SELECT detail FROM audit_logs WHERE action = 'provider_instance.create' ORDER BY id DESC LIMIT 1",
    )
    .fetch_optional(db.pool())
    .await
    .unwrap();
    let detail = audit.expect("create audit entry").0;
    assert!(detail.contains("TOKEN"));
    assert!(!detail.contains("super-secret"), "audit detail: {detail}");

    let patch_body = r#"{
        "display_name":"My Agent Renamed",
        "command_args":["--prompt","three words"],
        "environment":[{"name":"TOKEN","sensitive":true}],
        "config":{"customModels":[{"id":"renamed-model","label":"Renamed Model"}]}
    }"#;
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            "/api/provider-instances/my-agent",
            &alice_cookie,
            patch_body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::FORBIDDEN);

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            "/api/provider-instances/my-agent",
            &owner_cookie,
            patch_body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let updated: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert_eq!(updated["display_name"], "My Agent Renamed");
    assert_eq!(updated["command_args"][1], "three words");
    let stored = db.get_provider_instance("my-agent").await.unwrap().unwrap();
    assert!(
        stored.environment.contains("super-secret"),
        "omitted sensitive values must be preserved"
    );

    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            "/api/provider-instances/my-agent",
            &alice_cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::FORBIDDEN);

    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            "/api/provider-instances/my-agent",
            &owner_cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    assert!(db
        .get_provider_instance("my-agent")
        .await
        .unwrap()
        .is_none());
    let count: (i64,) =
        sqlx::query_as("SELECT COUNT(*) FROM audit_logs WHERE action = 'provider_instance.delete'")
            .fetch_one(db.pool())
            .await
            .unwrap();
    assert_eq!(count.0, 1);
}

#[tokio::test]
async fn first_class_instance_create_applies_driver_default_args() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    let resp = app
        .oneshot(authed(
            "POST",
            "/api/provider-instances",
            &cookie,
            r#"{
                "driver":"devin",
                "display_name":"Devin Work",
                "command_path":"devin",
                "command_args":[]
            }"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let stored = db
        .get_provider_instance("devin-work")
        .await
        .unwrap()
        .unwrap();
    assert_eq!(stored.command_args, r#"["acp"]"#);
}

#[tokio::test]
async fn provider_instance_validation_rejects_bad_input_and_duplicates() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let valid = r#"{
        "driver":"acp",
        "display_name":"My Agent",
        "command_path":"agent"
    }"#;
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/provider-instances", &cookie, valid))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);

    for body in [
        r#"{"id":"BadID","driver":"acp","display_name":"Bad Id","command_path":"agent"}"#,
        r#"{"driver":"not-a-driver","display_name":"Bad Driver","command_path":"agent"}"#,
        r#"{"driver":"acp","display_name":"Bad Config","command_path":"agent","config":{"customModels":{}}}"#,
        r#"{"driver":"acp","display_name":"Unknown Config","command_path":"agent","config":{"bogus":true}}"#,
        r#"{"driver":"acp","display_name":"my agent","command_path":"other-agent"}"#,
        r#"{"id":"my-agent","driver":"acp","display_name":"Other Agent","command_path":"other-agent"}"#,
    ] {
        let resp = app
            .clone()
            .oneshot(authed("POST", "/api/provider-instances", &cookie, body))
            .await
            .unwrap();
        assert_eq!(
            resp.status(),
            StatusCode::BAD_REQUEST,
            "body {body}: {}",
            body_str(resp.into_body()).await
        );
    }
}

#[tokio::test]
async fn disabled_provider_instance_is_hidden_from_non_owners_and_rejected() {
    let (app, _db) = make_app().await;
    let owner_cookie = login(&app).await;
    create_user(&app, &owner_cookie, "alice", "alicepass123").await;
    let alice_cookie = login_as(&app, "alice", "alicepass123").await;

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            "/api/provider-instances/opencode",
            &owner_cookie,
            r#"{"enabled":false}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/provider-instances", &alice_cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let entries: Vec<serde_json::Value> = serde_json::from_str(&body).unwrap();
    assert!(!entries.iter().any(|entry| entry["id"] == "opencode"));

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/models?provider=opencode",
            &alice_cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            "/api/provider-instances/opencode",
            &owner_cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn provider_instance_custom_models_are_listed_when_probe_fails() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/provider-instances",
            &cookie,
            r#"{
                "driver":"acp",
                "display_name":"Offline Agent",
                "command_path":"/nonexistent/agent",
                "config":{"customModels":[{"id":"offline-model","label":"Offline Model"}]}
            }"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/models?provider=offline-agent",
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("offline-model"), "body: {body}");
}

#[cfg(unix)]
#[tokio::test]
async fn custom_acp_instance_completes_a_thread_run() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let dir = tempfile::tempdir().unwrap();
    let script = dir.path().join("fake agent");
    let script_body = r#"#!/bin/sh
while IFS= read -r line; do
  id=$(printf '%s' "$line" | sed -n 's/.*"id":\("[^"]*"\|[0-9][0-9]*\).*/\1/p')
  [ -z "$id" ] && continue
  case "$line" in
    *'"session/new"'*)
      printf '{"jsonrpc":"2.0","id":%s,"result":{"sessionId":"fake-session","configOptions":[]}}\n' "$id" ;;
    *'"session/prompt"'*)
      printf '{"jsonrpc":"2.0","id":%s,"result":{"stopReason":"end_turn"}}\n' "$id" ;;
    *)
      printf '{"jsonrpc":"2.0","id":%s,"result":{"protocolVersion":1}}\n' "$id" ;;
  esac
done
"#;
    std::fs::write(&script, script_body).unwrap();
    std::fs::set_permissions(&script, std::fs::Permissions::from_mode(0o755)).unwrap();

    let create = serde_json::json!({
        "driver": "acp",
        "display_name": "Local Agent",
        "command_path": script,
        "command_args": ["--acp", "two words"],
    });
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/provider-instances",
            &cookie,
            &create.to_string(),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);

    let pid = create_project(&app, &cookie).await;
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"provider":"local-agent"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let tid = serde_json::from_str::<serde_json::Value>(&body).unwrap()["id"]
        .as_str()
        .unwrap()
        .to_string();

    let boundary = "----testboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\nHello custom agent\r\n--{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("event: done"), "body: {body}");
    assert!(!body.contains("event: error"), "body: {body}");

    let thread = db.get_thread(&tid, 1).await.unwrap().unwrap();
    assert_eq!(thread.provider_id, "local-agent");
    assert_eq!(thread.devin_session_id.as_deref(), Some("fake-session"));
}

#[tokio::test]
async fn me_includes_default_provider() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/auth/me", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("provider_id"), "body: {body}");
    assert!(body.contains("devin-cli"), "body: {body}");
}

#[tokio::test]
async fn update_provider_persists_and_validates() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    // Unknown provider is rejected.
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            "/api/auth/me",
            &cookie,
            r#"{"provider_id":"not-real","provider_command":"devin"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

    // Valid provider is accepted.
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            "/api/auth/me",
            &cookie,
            r#"{"provider_id":"devin-cli","provider_command":"devin"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(
        body.contains(r#""provider_id":"devin-cli""#),
        "body: {body}"
    );

    // Confirm it actually persisted.
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/auth/me", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(
        body.contains(r#""provider_id":"devin-cli""#),
        "body: {body}"
    );
}

#[tokio::test]
async fn default_thread_env_mode_round_trip_through_me() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/auth/me", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["default_thread_env_mode"], "worktree");

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            "/api/auth/me",
            &cookie,
            r#"{"default_thread_env_mode":"local"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["default_thread_env_mode"], "local");

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/auth/me", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["default_thread_env_mode"], "local");

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            "/api/auth/me",
            &cookie,
            r#"{"default_thread_env_mode":"cloud"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            "/api/auth/me",
            &cookie,
            r#"{"provider_id":"opencode","default_thread_env_mode":"worktree"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["provider_id"], "opencode");
    assert_eq!(v["default_thread_env_mode"], "worktree");
}

#[tokio::test]
async fn favorite_models_round_trip_through_me() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/auth/me", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["favorite_models"], serde_json::json!([]));

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            "/api/auth/me",
            &cookie,
            r#"{"favorite_models":[" devin-cli:m2 ","devin-cli:m1","devin-cli:m1"]}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(
        v["favorite_models"],
        serde_json::json!(["devin-cli:m1", "devin-cli:m2"])
    );

    create_user(&app, &cookie, "alice", "alicepass123").await;
    let alice_cookie = login_as(&app, "alice", "alicepass123").await;
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            "/api/auth/me",
            &alice_cookie,
            r#"{"favorite_models":["codex:c1"]}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/auth/me", &cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(
        v["favorite_models"],
        serde_json::json!(["devin-cli:m1", "devin-cli:m2"])
    );

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            "/api/auth/me",
            &cookie,
            r#"{"favorite_models":[]}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["favorite_models"], serde_json::json!([]));
}

#[tokio::test]
async fn provider_commands_are_owner_only() {
    let (app, db) = make_app().await;
    let owner_cookie = login(&app).await;
    create_user(&app, &owner_cookie, "alice", "alicepass123").await;
    let alice_cookie = login_as(&app, "alice", "alicepass123").await;

    // A non-owner cannot set a provider command or the per-provider map.
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            "/api/auth/me",
            &alice_cookie,
            r#"{"provider_command":"/tmp/evil"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::FORBIDDEN);

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            "/api/auth/me",
            &alice_cookie,
            r#"{"provider_commands":{"opencode":"/tmp/evil"}}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::FORBIDDEN);

    // Switching providers is still allowed.
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            "/api/auth/me",
            &alice_cookie,
            r#"{"provider_id":"opencode"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(
        resp.status(),
        StatusCode::OK,
        "body: {}",
        body_str(resp.into_body()).await
    );

    // A custom command written directly into a non-owner's row is ignored:
    // the built-in default is used instead.
    sqlx::query(
        "UPDATE users SET provider_commands = '{\"opencode\":\"/nonexistent/evil\"}' WHERE username = 'alice'",
    )
    .execute(db.pool())
    .await
    .unwrap();
    let alice = db.get_user_by_username("alice").await.unwrap().unwrap();
    assert_eq!(
        alice.command_for_provider("opencode"),
        devinorium::providers::default_command("opencode")
    );
}

#[tokio::test]
async fn provider_health_rejects_invalid_input() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    // Missing command.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/providers/health",
            &cookie,
            r#"{"provider_id":"devin-cli"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

    // Unknown provider.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/providers/health",
            &cookie,
            r#"{"provider_id":"not-real","command":"devin"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn provider_health_requires_owner() {
    let (app, _db) = make_app().await;
    let owner_cookie = login(&app).await;
    create_user(&app, &owner_cookie, "alice", "alicepass123").await;
    let alice_cookie = login_as(&app, "alice", "alicepass123").await;

    // A non-owner must not be able to probe (i.e. spawn) a binary. `true`
    // would exit 0 if it ran, so a success-shaped answer proves a spawn.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/providers/health",
            &alice_cookie,
            r#"{"provider_id":"devin-cli","command":"true"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::FORBIDDEN);

    // The owner can still run the check.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/providers/health",
            &owner_cookie,
            r#"{"provider_id":"devin-cli","command":"/nonexistent/devin"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_GATEWAY);
}

#[tokio::test]
async fn provider_health_fails_for_missing_binary() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/providers/health",
            &cookie,
            r#"{"provider_id":"devin-cli","command":"/nonexistent/devin"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_GATEWAY);
}

#[tokio::test]
async fn custom_provider_command_is_used() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let id = make_thread(&app, &cookie, pid, "test").await;

    // Set a non-existent command; the provider should try to use it and fail.
    sqlx::query(
        "UPDATE provider_instances SET command_path = '/nonexistent/devin' WHERE id = 'devin-cli'",
    )
    .execute(db.pool())
    .await
    .unwrap();
    sqlx::query("UPDATE users SET provider_command = 'devin' WHERE username = 'owner'")
        .execute(db.pool())
        .await
        .unwrap();

    let boundary = "----testboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\nHello\r\n--{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{id}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("event: error"), "body: {body}");
}

fn init_git_repo(path: &std::path::Path) {
    std::fs::create_dir_all(path).unwrap();
    let mut cmd = std::process::Command::new("git");
    cmd.arg("init").current_dir(path);
    assert!(cmd.output().unwrap().status.success());
    let mut cfg = std::process::Command::new("git");
    cfg.args(["config", "user.email", "test@example.com"])
        .current_dir(path);
    assert!(cfg.output().unwrap().status.success());
    let mut cfg = std::process::Command::new("git");
    cfg.args(["config", "user.name", "Test"]).current_dir(path);
    assert!(cfg.output().unwrap().status.success());
    std::fs::write(path.join("file.txt"), "hello").unwrap();
    let mut add = std::process::Command::new("git");
    add.args(["add", "file.txt"]).current_dir(path);
    assert!(add.output().unwrap().status.success());
    let mut commit = std::process::Command::new("git");
    commit
        .args(["commit", "-m", "initial"])
        .env("GIT_AUTHOR_EMAIL", "test@example.com")
        .env("GIT_AUTHOR_NAME", "Test")
        .env("GIT_COMMITTER_EMAIL", "test@example.com")
        .env("GIT_COMMITTER_NAME", "Test")
        .current_dir(path);
    assert!(commit.output().unwrap().status.success());
}

async fn create_git_project(app: &Router, cookie: &str, path: &std::path::Path) -> i64 {
    let body = format!(
        r#"{{"name":"git-{}","path":"{}"}}"#,
        Uuid::new_v4(),
        path.display()
    );
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/projects", cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    serde_json::from_str::<serde_json::Value>(&body).unwrap()["id"]
        .as_i64()
        .unwrap()
}

#[tokio::test]
async fn git_status_for_non_git_project() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    let status = resp.status();
    let body = body_str(resp.into_body()).await;
    if status != StatusCode::OK {
        eprintln!("status: {status}, body: {body}");
    }
    assert_eq!(status, StatusCode::OK);
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["is_repo"], false);
}

#[tokio::test]
async fn git_branches_and_checkout() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/branches"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let branches = v["branches"].as_array().unwrap();
    let default = v["default"].as_str().unwrap();
    assert!(!default.is_empty());
    assert!(branches.iter().any(|b| b["name"] == default));

    let body = r#"{"name":"new-feature","switch":true}"#;
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/projects/{pid}/git/branches"),
            &cookie,
            body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);

    let body = format!(r#"{{"ref_name":"{default}"}}"#);
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/projects/{pid}/git/checkout"),
            &cookie,
            &body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
}

#[tokio::test]
async fn git_pull_branch_rejects_untracked_branch() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);

    let mut branch_cmd = std::process::Command::new("git");
    branch_cmd.args(["branch", "untracked"]).current_dir(&repo);
    assert!(branch_cmd.output().unwrap().status.success());

    let pid = create_git_project(&app, &cookie, &repo).await;

    let body = r#"{"name":"untracked"}"#;
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/projects/{pid}/git/branches/pull"),
            &cookie,
            body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
    let text = body_str(resp.into_body()).await;
    assert!(text.to_lowercase().contains("no upstream"));
}

#[tokio::test]
async fn git_worktree_create_delete() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let body = r#"{"name":"wt1","base":"HEAD","new_branch":true}"#;
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/projects/{pid}/git/worktrees"),
            &cookie,
            body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let wt_path = v["path"].as_str().unwrap();

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/worktrees"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let body = format!(r#"{{"worktree_path":"{wt_path}"}}"#);
    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            &format!("/api/projects/{pid}/git/worktrees"),
            &cookie,
            &body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NO_CONTENT);
}

#[tokio::test]
async fn git_rejects_path_traversal_worktree() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let body = r#"{"name":"../escape","base":"HEAD","new_branch":true}"#;
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/projects/{pid}/git/worktrees"),
            &cookie,
            body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn thread_create_with_git_context() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let body = format!(
        r#"{{"project_id":{pid},"title":"git-thread","branch":"main","worktree_path":""}}"#
    );
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/threads", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["branch"], "main");
}

#[tokio::test]
async fn thread_create_uses_local_for_non_git_project() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"title":"default"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["env_mode"], "local");
}

#[tokio::test]
async fn thread_create_uses_worktree_for_git_repo() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"title":"git-default"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["env_mode"], "worktree");
}

#[tokio::test]
async fn worktree_mode_downgrades_to_local_for_non_git_project_on_send() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "default-non-git").await;
    sqlx::query("UPDATE threads SET env_mode = 'worktree' WHERE id = ?")
        .bind(&tid)
        .execute(db.pool())
        .await
        .unwrap();

    let events = send_prompt(&app, &cookie, &tid, "hello").await;
    assert!(events.contains(r#""env_mode":"local""#), "body: {events}");

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["thread"]["env_mode"], "local");
    assert!(v["thread"]["worktree_path"].is_null());
}

#[tokio::test]
async fn rejected_send_does_not_prepare_worktree() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;
    let tid = make_thread(&app, &cookie, pid, "invalid-send").await;

    let resp = send_fields(&app, &cookie, &tid, &[("prompt", "")]).await;
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["thread"]["env_mode"], "worktree");
    assert!(v["thread"]["worktree_path"].is_null());
}

#[tokio::test]
async fn worktree_mode_downgrades_to_local_for_non_git_project_on_resend() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "resend-non-git").await;

    let resp = resend_message(&app, &cookie, &tid, 999999, &[]).await;
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["thread"]["env_mode"], "local");

    send_prompt(&app, &cookie, &tid, "hello").await;
    let msgs = db.list_messages(&tid).await.unwrap();
    let user_id = msgs.iter().find(|m| m.role == "user").unwrap().id;

    sqlx::query("UPDATE threads SET env_mode = 'worktree' WHERE id = ?")
        .bind(&tid)
        .execute(db.pool())
        .await
        .unwrap();

    let resp = resend_message(&app, &cookie, &tid, user_id, &[]).await;
    assert_eq!(resp.status(), StatusCode::OK);
    let events = body_str(resp.into_body()).await;
    assert!(events.contains(r#""env_mode":"local""#), "body: {events}");

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["thread"]["env_mode"], "local");
}

#[tokio::test]
async fn worktree_mode_downgrades_to_local_for_thread_without_project_on_send() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "default-no-project").await;
    sqlx::query("UPDATE threads SET project_id = NULL, env_mode = 'worktree' WHERE id = ?")
        .bind(&tid)
        .execute(db.pool())
        .await
        .unwrap();

    let events = send_prompt(&app, &cookie, &tid, "hello").await;
    assert!(events.contains(r#""env_mode":"local""#), "body: {events}");

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["thread"]["env_mode"], "local");
}

#[tokio::test]
async fn thread_create_ignores_user_default_env_mode() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let git_pid = create_git_project(&app, &cookie, &repo).await;
    let local_pid = create_project(&app, &cookie).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            "/api/auth/me",
            &cookie,
            r#"{"default_thread_env_mode":"local"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{git_pid},"title":"git-ignores-default"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["env_mode"], "worktree");

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            "/api/auth/me",
            &cookie,
            r#"{"default_thread_env_mode":"worktree"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{local_pid},"title":"local-ignores-default"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["env_mode"], "local");
}

#[tokio::test]
async fn thread_create_ignores_client_env_mode() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"title":"wt-thread","env_mode":"worktree"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["env_mode"], "local");
}

#[tokio::test]
async fn thread_create_ignores_invalid_env_mode() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"title":"bad","env_mode":"cloud"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["env_mode"], "local");
}

#[tokio::test]
async fn thread_patch_ignores_env_mode() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "patch-env").await;

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            r#"{"env_mode":"worktree"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["thread"]["env_mode"], "local");
}

#[tokio::test]
async fn thread_patch_ignores_env_mode_on_git_repo() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;
    let tid = make_thread(&app, &cookie, pid, "patch-git-env").await;

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            r#"{"env_mode":"local"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["thread"]["env_mode"], "worktree");
}

#[tokio::test]
async fn thread_send_worktree_mode_creates_auto_worktree() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"title":"auto-wt","env_mode":"worktree"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let tid = v["id"].as_str().unwrap();

    let boundary = "----wtboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\nHello\r\n--{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("event: done"), "body: {body}");

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let thread = &v["thread"];
    let branch = thread["branch"].as_str().unwrap();
    let worktree_path = thread["worktree_path"].as_str().unwrap();

    assert!(
        branch.starts_with("devinorium/"),
        "unexpected branch: {branch}"
    );
    assert!(!worktree_path.is_empty());
    assert!(std::path::Path::new(worktree_path).exists());
}

#[tokio::test]
async fn thread_send_worktree_mode_reuses_existing_worktree() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"title":"reuse-wt","env_mode":"worktree"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let tid = v["id"].as_str().unwrap();

    let boundary = "----wtboundary2";
    let send = || async {
        let body = format!(
            "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\nHi\r\n--{boundary}--\r\n"
        );
        let resp = app
            .clone()
            .oneshot(
                Request::builder()
                    .method("POST")
                    .uri(format!("/api/threads/{tid}/send/stream"))
                    .header(header::HOST, "localhost")
                    .header(header::ORIGIN, "http://localhost")
                    .header("cookie", &cookie)
                    .header(
                        "content-type",
                        format!("multipart/form-data; boundary={boundary}"),
                    )
                    .body(Body::from(body))
                    .unwrap(),
            )
            .await
            .unwrap();
        let status = resp.status();
        let body = body_str(resp.into_body()).await;
        (status, body)
    };

    let (status, body) = send().await;
    assert_eq!(status, StatusCode::OK);
    assert!(body.contains("event: done"), "body: {body}");

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let first = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let first_wt = first["thread"]["worktree_path"].as_str().unwrap();

    let (status, body) = send().await;
    assert_eq!(status, StatusCode::OK);
    assert!(body.contains("event: done"), "body: {body}");

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let second = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(
        second["thread"]["worktree_path"].as_str().unwrap(),
        first_wt
    );
}

fn devinorium_branches(repo: &std::path::Path) -> String {
    let out = std::process::Command::new("git")
        .args(["branch", "--list", "devinorium/*"])
        .current_dir(repo)
        .output()
        .unwrap();
    String::from_utf8(out.stdout).unwrap()
}

fn worktree_count(repo: &std::path::Path) -> usize {
    let out = std::process::Command::new("git")
        .args(["worktree", "list", "--porcelain"])
        .current_dir(repo)
        .output()
        .unwrap();
    String::from_utf8(out.stdout)
        .unwrap()
        .lines()
        .filter(|l| l.starts_with("worktree "))
        .count()
}

async fn get_thread_json(app: &Router, cookie: &str, tid: &str) -> serde_json::Value {
    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    serde_json::from_str::<serde_json::Value>(&body).unwrap()["thread"].clone()
}

#[tokio::test]
async fn thread_delete_removes_managed_worktree_and_branch() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"title":"del-wt","env_mode":"worktree"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let tid = serde_json::from_str::<serde_json::Value>(&body).unwrap()["id"]
        .as_str()
        .unwrap()
        .to_string();

    send_prompt(&app, &cookie, &tid, "hello").await;

    let thread = get_thread_json(&app, &cookie, &tid).await;
    let branch = thread["branch"].as_str().unwrap().to_string();
    let worktree_path = thread["worktree_path"].as_str().unwrap().to_string();
    assert!(branch.starts_with("devinorium/"));
    assert!(std::path::Path::new(&worktree_path).exists());
    assert_eq!(worktree_count(&repo), 2);

    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            &format!("/api/threads/{tid}"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    assert!(!std::path::Path::new(&worktree_path).exists());
    assert_eq!(worktree_count(&repo), 1);
    assert!(
        devinorium_branches(&repo).trim().is_empty(),
        "temp branch leaked: {}",
        devinorium_branches(&repo)
    );
}

#[tokio::test]
async fn thread_delete_leaves_non_managed_worktree() {
    // A worktree the user or agent set up on its own branch is not ours to
    // delete; removing the thread must leave it on disk.
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let wt = tmp.path().join("custom-wt");
    let out = std::process::Command::new("git")
        .args(["worktree", "add", "-b", "custom-branch"])
        .arg(&wt)
        .arg("HEAD")
        .current_dir(&repo)
        .output()
        .unwrap();
    assert!(out.status.success(), "git worktree add failed: {out:?}");

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(
                r#"{{"project_id":{pid},"title":"custom-wt","branch":"custom-branch","worktree_path":"{}"}}"#,
                wt.display()
            ),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let tid = serde_json::from_str::<serde_json::Value>(&body).unwrap()["id"]
        .as_str()
        .unwrap()
        .to_string();

    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            &format!("/api/threads/{tid}"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    assert!(wt.exists());
    assert_eq!(worktree_count(&repo), 2);
    let branches = std::process::Command::new("git")
        .args(["branch", "--list", "custom-branch"])
        .current_dir(&repo)
        .output()
        .unwrap();
    assert!(!String::from_utf8(branches.stdout)
        .unwrap()
        .trim()
        .is_empty());
}

#[tokio::test]
async fn thread_delete_leaves_foreign_branch_worktree() {
    // The row claims a generated branch name but its worktree path points at
    // a worktree checked out on a different branch, even at the managed
    // location. `branch`/`worktree_path` are client-writable, so only a
    // worktree actually on the thread's branch may be removed.
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let wt = tmp.path().join(".repo-worktrees/devinorium-abc12345");
    std::fs::create_dir_all(wt.parent().unwrap()).unwrap();
    let out = std::process::Command::new("git")
        .args(["worktree", "add", "-b", "user-topic"])
        .arg(&wt)
        .arg("HEAD")
        .current_dir(&repo)
        .output()
        .unwrap();
    assert!(out.status.success(), "git worktree add failed: {out:?}");
    let out = std::process::Command::new("git")
        .args(["branch", "devinorium/abc12345"])
        .current_dir(&repo)
        .output()
        .unwrap();
    assert!(out.status.success());

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(
                r#"{{"project_id":{pid},"title":"foreign","branch":"devinorium/abc12345","worktree_path":"{}"}}"#,
                wt.display()
            ),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let tid = serde_json::from_str::<serde_json::Value>(&body).unwrap()["id"]
        .as_str()
        .unwrap()
        .to_string();

    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            &format!("/api/threads/{tid}"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    assert!(wt.exists());
    assert_eq!(worktree_count(&repo), 2);
    let branches = std::process::Command::new("git")
        .args(["branch", "--list", "user-topic"])
        .current_dir(&repo)
        .output()
        .unwrap();
    assert!(!String::from_utf8(branches.stdout)
        .unwrap()
        .trim()
        .is_empty());
    // The generated-name branch is backend namespace and gets removed.
    assert!(devinorium_branches(&repo).trim().is_empty());
}

#[tokio::test]
async fn thread_delete_removes_moved_worktree() {
    // `git worktree move` changes the registered path; cleanup must find the
    // worktree by its branch, not only by the stored path.
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"title":"moved-wt","env_mode":"worktree"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let tid = serde_json::from_str::<serde_json::Value>(&body).unwrap()["id"]
        .as_str()
        .unwrap()
        .to_string();

    send_prompt(&app, &cookie, &tid, "hello").await;

    let thread = get_thread_json(&app, &cookie, &tid).await;
    let worktree_path = thread["worktree_path"].as_str().unwrap().to_string();
    let moved = tmp.path().join("moved-elsewhere");
    let out = std::process::Command::new("git")
        .args(["worktree", "move"])
        .arg(&worktree_path)
        .arg(&moved)
        .current_dir(&repo)
        .output()
        .unwrap();
    assert!(out.status.success(), "git worktree move failed: {out:?}");

    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            &format!("/api/threads/{tid}"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    assert!(!moved.exists());
    assert_eq!(worktree_count(&repo), 1);
    assert!(devinorium_branches(&repo).trim().is_empty());
}

#[tokio::test]
async fn project_delete_leaves_non_managed_worktree() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let wt = tmp.path().join("custom-wt");
    let out = std::process::Command::new("git")
        .args(["worktree", "add", "-b", "custom-branch"])
        .arg(&wt)
        .arg("HEAD")
        .current_dir(&repo)
        .output()
        .unwrap();
    assert!(out.status.success(), "git worktree add failed: {out:?}");

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(
                r#"{{"project_id":{pid},"title":"custom-wt","branch":"custom-branch","worktree_path":"{}"}}"#,
                wt.display()
            ),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);

    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            &format!("/api/projects/{pid}"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NO_CONTENT);

    assert!(wt.exists());
    assert_eq!(worktree_count(&repo), 2);
    let branches = std::process::Command::new("git")
        .args(["branch", "--list", "custom-branch"])
        .current_dir(&repo)
        .output()
        .unwrap();
    assert!(!String::from_utf8(branches.stdout)
        .unwrap()
        .trim()
        .is_empty());
}

#[tokio::test]
async fn thread_create_sweeps_empty_worktree_thread() {
    // An empty thread can still point at a managed worktree through its
    // writable git metadata. The next create sweeps empty threads and must
    // clean the worktree up too.
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"title":"empty-wt","env_mode":"worktree"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let tid = serde_json::from_str::<serde_json::Value>(&body).unwrap()["id"]
        .as_str()
        .unwrap()
        .to_string();

    let worktree_path = tmp.path().join("empty-wt-checkout");
    let add = std::process::Command::new("git")
        .args([
            "worktree",
            "add",
            "-b",
            "devinorium/deadbeef",
            worktree_path.to_str().unwrap(),
            "HEAD",
        ])
        .current_dir(&repo)
        .output()
        .unwrap();
    assert!(add.status.success());

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            &format!(
                r#"{{"branch":"devinorium/deadbeef","worktree_path":"{}"}}"#,
                worktree_path.display()
            ),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    assert!(worktree_path.exists());

    // Creating a new thread sweeps the empty one.
    let _ = make_thread(&app, &cookie, pid, "next").await;

    assert!(!worktree_path.exists());
    assert_eq!(worktree_count(&repo), 1);
    assert!(devinorium_branches(&repo).trim().is_empty());
}

#[tokio::test]
async fn project_delete_removes_thread_worktrees() {
    // Deleting a project cascade-deletes its threads; their managed
    // worktrees and branches must be cleaned up too.
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"title":"proj-wt","env_mode":"worktree"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let tid = serde_json::from_str::<serde_json::Value>(&body).unwrap()["id"]
        .as_str()
        .unwrap()
        .to_string();

    send_prompt(&app, &cookie, &tid, "hello").await;

    let thread = get_thread_json(&app, &cookie, &tid).await;
    let worktree_path = thread["worktree_path"].as_str().unwrap().to_string();
    assert!(std::path::Path::new(&worktree_path).exists());

    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            &format!("/api/projects/{pid}"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NO_CONTENT);

    assert!(!std::path::Path::new(&worktree_path).exists());
    assert_eq!(worktree_count(&repo), 1);
    assert!(devinorium_branches(&repo).trim().is_empty());
}

#[tokio::test]
async fn thread_git_repo_send_creates_worktree_even_when_client_asks_local() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"title":"asked-local","env_mode":"local"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let tid = v["id"].as_str().unwrap().to_string();
    assert_eq!(v["env_mode"], "worktree");

    send_prompt(&app, &cookie, &tid, "hello").await;
    wait_for_run(&app, &cookie, &tid, |b| {
        b.contains(r#""status":"completed""#)
    })
    .await;

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let thread = &v["thread"];
    assert_eq!(thread["env_mode"], "worktree");
    let worktree_path = thread["worktree_path"].as_str().unwrap();
    assert!(!worktree_path.is_empty());
    assert!(std::path::Path::new(worktree_path).exists());
}

#[tokio::test]
async fn thread_existing_worktree_not_overwritten_by_detection() {
    // A thread that already has an explicit worktree_path must not be
    // reassigned to a different worktree the agent creates during the run.
    let (app, _db) = make_app_with_provider(Arc::new(WorktreeCreatingProvider)).await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    // Create a first worktree and assign the thread to it explicitly.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/projects/{pid}/git/worktrees"),
            &cookie,
            r#"{"name":"explicit-wt","base":"HEAD","new_branch":true}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let wt_body = body_str(resp.into_body()).await;
    let wt_v = serde_json::from_str::<serde_json::Value>(&wt_body).unwrap();
    let explicit_wt = wt_v["path"].as_str().unwrap();

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"title":"has-wt","env_mode":"worktree"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let tid = v["id"].as_str().unwrap();

    // Run once so ensure_thread_worktree assigns the thread its own worktree.
    send_prompt(&app, &cookie, tid, "first prompt").await;
    wait_for_run(&app, &cookie, tid, |b| {
        b.contains(r#""status":"completed""#)
    })
    .await;

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let first_wt = v["thread"]["worktree_path"].as_str().unwrap();
    assert!(!first_wt.is_empty());

    // Now the agent creates a second worktree during the next run.
    send_prompt(&app, &cookie, tid, "make another worktree").await;
    wait_for_run(&app, &cookie, tid, |b| {
        b.contains(r#""status":"completed""#)
    })
    .await;

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    // The thread must still point at the original worktree, not the
    // agent-created "agent-wt".
    assert_eq!(v["thread"]["worktree_path"].as_str().unwrap(), first_wt);
    assert_ne!(v["thread"]["worktree_path"].as_str().unwrap(), explicit_wt);
}

/// A stub provider that simulates the agent running `git worktree add` in the
/// project's working directory during a run.
struct WorktreeCreatingProvider;

#[async_trait]
impl Provider for WorktreeCreatingProvider {
    fn id(&self) -> &str {
        "stub"
    }
    fn name(&self) -> &str {
        "Stub"
    }
    async fn list_models(&self) -> anyhow::Result<Vec<ModelInfo>> {
        Ok(vec![ModelInfo {
            id: "stub-1".into(),
            label: "Stub One".into(),
            cost_tier: "free".into(),
            family: "stub".into(),
            cost_summary: "Free".into(),
            max_context_tokens: 200_000,
            max_output_tokens: 32_000,
            is_new: false,
            is_beta: false,
            default_reasoning_effort: None,
            supported_reasoning_efforts: vec![],
        }])
    }
    async fn start(&self, req: StartRequest) -> anyhow::Result<StartResponse> {
        let wt_path = req.options.working_dir.join("agent-wt");
        let output = std::process::Command::new("git")
            .args(["worktree", "add", "-b", "agent-wt"])
            .arg(&wt_path)
            .arg("HEAD")
            .current_dir(&req.options.working_dir)
            .output()
            .map_err(|e| anyhow::anyhow!("git worktree add failed: {e}"))?;
        if !output.status.success() {
            tracing::error!(
                status = ?output.status,
                stderr = %String::from_utf8_lossy(&output.stderr),
                "WorktreeCreatingProvider git worktree add failed",
            );
        }
        let session_id = "stub-session-wt".to_string();
        if let Some(cb) = &req.options.session_callback {
            cb(session_id.clone()).await;
        }
        Ok(StartResponse {
            session_id,
            reply: "created a worktree".into(),
            thinking: String::new(),
            parts: vec![MessagePart::text("created a worktree")],
            title: "agent-wt".into(),
            usage: None,
        })
    }
    async fn send(&self, _req: SendRequest) -> anyhow::Result<SendResponse> {
        Ok(SendResponse {
            reply: "ok".into(),
            thinking: String::new(),
            parts: vec![MessagePart::text("ok")],
            usage: None,
        })
    }
    async fn health_check(&self) -> anyhow::Result<()> {
        Ok(())
    }
}

#[tokio::test]
async fn thread_send_worktree_mode_is_idempotent_under_concurrency() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"title":"concurrent-wt","env_mode":"worktree"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let tid = v["id"].as_str().unwrap();

    let boundary = "----wtboundary3";
    let send = |prompt: &str| {
        let app = app.clone();
        let cookie = cookie.clone();
        let tid = tid.to_string();
        let boundary = boundary.to_string();
        let body = format!(
            "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\n{prompt}\r\n--{boundary}--\r\n"
        );
        async move {
            app.oneshot(
                Request::builder()
                    .method("POST")
                    .uri(format!("/api/threads/{tid}/send/stream"))
                    .header(header::HOST, "localhost")
                    .header(header::ORIGIN, "http://localhost")
                    .header("cookie", &cookie)
                    .header(
                        "content-type",
                        format!("multipart/form-data; boundary={boundary}"),
                    )
                    .body(Body::from(body))
                    .unwrap(),
            )
            .await
            .unwrap()
        }
    };

    let (a, b) = tokio::join!(send("A"), send("B"));
    assert!(
        a.status() == StatusCode::OK || b.status() == StatusCode::OK,
        "expected at least one send to succeed: {:?} {:?}",
        a.status(),
        b.status()
    );
    // Drain the SSE bodies so the winning run finishes before we inspect it.
    let a_body = body_str(a.into_body()).await;
    let b_body = body_str(b.into_body()).await;
    assert!(
        a_body.contains("event: done") || b_body.contains("event: done"),
        "a: {a_body}\nb: {b_body}"
    );

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let branch = v["thread"]["branch"].as_str().unwrap();
    let worktree_path = v["thread"]["worktree_path"].as_str().unwrap();

    assert!(branch.starts_with("devinorium/"));
    assert!(!worktree_path.is_empty());
    assert!(std::path::Path::new(worktree_path).exists());

    // The repository should have exactly one worktree for the generated branch.
    let output = std::process::Command::new("git")
        .args(["worktree", "list"])
        .current_dir(&repo)
        .output()
        .unwrap();
    let listing = std::str::from_utf8(&output.stdout).unwrap();
    assert_eq!(
        listing.lines().filter(|l| l.contains(branch)).count(),
        1,
        "expected exactly one worktree for the thread branch"
    );
}

fn write_fake_glab(dir: &std::path::Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("glab");
    let script = r#"#!/bin/sh
set -e
if [ "$1" = "config" ] && [ "$2" = "set" ]; then
  if [ "$3" = "token" ]; then
    mkdir -p "$XDG_CONFIG_HOME"
    printf '%s' "$4" > "$XDG_CONFIG_HOME/token"
  fi
  exit 0
fi
if [ "$1" = "auth" ] && [ "$2" = "status" ]; then
  host="gitlab.com"
  if [ "$3" = "--hostname" ]; then
    host="$4"
  fi
  if [ -f "$XDG_CONFIG_HOME/token" ] && [ -s "$XDG_CONFIG_HOME/token" ]; then
    echo "$host"
    echo "  Logged in to $host as testuser"
    exit 0
  else
    echo "$host"
    echo "  ! No token found"
    exit 1
  fi
fi
if [ "$1" = "auth" ] && [ "$2" = "logout" ]; then
  rm -f "$XDG_CONFIG_HOME/token"
  echo "Successfully logged out"
  exit 0
fi
if [ "$1" = "api" ]; then
  path="$2"
  host="gitlab.com"
  if [ "$3" = "--hostname" ]; then
    host="$4"
  fi
  printf '{"host":"%s","path":"%s"}\n' "$host" "$path"
  exit 0
fi
echo "unknown glab command: $*" >&2
exit 1
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

fn write_fake_glab_with_pipelines(dir: &std::path::Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("glab");
    let script = r#"#!/bin/sh
set -e
if [ "$1" = "config" ] && [ "$2" = "set" ]; then
  if [ "$3" = "token" ]; then
    mkdir -p "$XDG_CONFIG_HOME"
    printf '%s' "$4" > "$XDG_CONFIG_HOME/token"
  fi
  exit 0
fi
if [ "$1" = "auth" ] && [ "$2" = "status" ]; then
  host="gitlab.com"
  if [ "$3" = "--hostname" ]; then
    host="$4"
  fi
  if [ -f "$XDG_CONFIG_HOME/token" ] && [ -s "$XDG_CONFIG_HOME/token" ]; then
    echo "$host"
    echo "  Logged in to $host as testuser"
    exit 0
  else
    echo "$host"
    echo "  ! No token found"
    exit 1
  fi
fi
if [ "$1" = "auth" ] && [ "$2" = "logout" ]; then
  rm -f "$XDG_CONFIG_HOME/token"
  echo "Successfully logged out"
  exit 0
fi
if [ "$1" = "api" ]; then
  path="$2"
  case "$path" in
    *"/jobs"*)
      printf '[{"id":101,"name":"cargo test","status":"running","stage":"test","web_url":"https://gitlab.example.com/-/jobs/101","started_at":"2026-01-01T00:00:00Z","finished_at":"","duration":0},{"id":102,"name":"flutter test","status":"success","stage":"test","web_url":"https://gitlab.example.com/-/jobs/102","started_at":"2026-01-01T00:00:00Z","finished_at":"2026-01-01T00:01:00Z","duration":60.5}]\n'
      exit 0
      ;;
    *"/pipelines"*)
      if echo "$path" | grep -q "empty"; then
        printf '[]\n'
      else
        printf '[{"id":42,"status":"success","name":"test-and-build","web_url":"https://gitlab.example.com/group/project/-/pipelines/42","ref":"feature"}]\n'
      fi
      exit 0
      ;;
  esac
  host="gitlab.com"
  if [ "$3" = "--hostname" ]; then
    host="$4"
  fi
  printf '{"host":"%s","path":"%s"}\n' "$host" "$path"
  exit 0
fi
echo "unknown glab command: $*" >&2
exit 1
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

fn write_glab_token_file(config_root: &std::path::Path, user_id: i64) {
    let token_file = config_root
        .join("glab")
        .join(user_id.to_string())
        .join(".config")
        .join("token");
    std::fs::create_dir_all(token_file.parent().unwrap()).unwrap();
    std::fs::write(&token_file, "glpat-test").unwrap();
}

#[tokio::test]
async fn git_connections_list_login_logout() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_fake_glab(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home.clone(), Some(glab)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/git-connections", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let list = serde_json::from_str::<Vec<serde_json::Value>>(&body).unwrap();
    assert_eq!(list.len(), 2);
    assert_eq!(list[0]["id"], "gitlab");
    assert!(!list[0]["authed"].as_bool().unwrap());
    assert_eq!(list[1]["id"], "github");
    assert!(!list[1]["coming_soon"].as_bool().unwrap());

    // Simulate glab already being authenticated on the host.
    write_glab_token_file(&home, 1);

    let body = r#"{"hostname":"gitlab.example.com"}"#;
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/git-connections/gitlab", &cookie, body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["account"], "testuser");
    assert_eq!(v["host"], "gitlab.example.com");

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/git-connections", &cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    let list = serde_json::from_str::<Vec<serde_json::Value>>(&body).unwrap();
    let gitlab = list.iter().find(|c| c["id"] == "gitlab").unwrap();
    assert!(gitlab["authed"].as_bool().unwrap());
    assert_eq!(gitlab["account"], "testuser");

    let body = r#"{"hostname":"gitlab.example.com"}"#;
    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            "/api/git-connections/gitlab",
            &cookie,
            body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NO_CONTENT);

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/git-connections", &cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    let list = serde_json::from_str::<Vec<serde_json::Value>>(&body).unwrap();
    let gitlab = list.iter().find(|c| c["id"] == "gitlab").unwrap();
    assert!(!gitlab["authed"].as_bool().unwrap());
}

#[tokio::test]
async fn git_connections_routes_require_owner() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_fake_glab(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));

    let app = devinorium::build_app(state);
    let owner_cookie = login(&app).await;
    create_user(&app, &owner_cookie, "mallory", "mallorypass123").await;
    let cookie = login_as(&app, "mallory", "mallorypass123").await;

    for (method, uri, body) in [
        ("GET", "/api/git-connections", ""),
        ("POST", "/api/git-connections/gitlab", "{}"),
        ("DELETE", "/api/git-connections/gitlab", "{}"),
        (
            "GET",
            "/api/git-connections/gitlab/proxy?path=projects/foo",
            "",
        ),
        (
            "GET",
            "/api/git-connections/gitlab/pipelines?project=g/p&iid=1",
            "",
        ),
        (
            "POST",
            "/api/git-connections/gitlab/pipelines/cancel",
            r#"{"project":"g/p","pipeline_id":42}"#,
        ),
        (
            "POST",
            "/api/git-connections/gitlab/merge-requests/actions",
            r#"{"project":"g/p","iid":1,"action":"merge"}"#,
        ),
        (
            "POST",
            "/api/git-connections/gitlab/issues/actions",
            r#"{"project":"g/p","iid":1,"action":"close"}"#,
        ),
    ] {
        let status = request_status(app.clone(), &cookie, method, uri, body).await;
        assert_eq!(status, StatusCode::FORBIDDEN, "{method} {uri}");
    }

    // The owner is unaffected.
    let status = request_status(app, &owner_cookie, "GET", "/api/git-connections", "").await;
    assert_eq!(status, StatusCode::OK);
}

#[tokio::test]
async fn git_connections_login_fails_when_glab_not_authed() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_fake_glab(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let body = r#"{}"#;
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/git-connections/gitlab", &cookie, body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn git_connections_login_defaults_to_gitlab_com() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_fake_glab(&home);
    write_glab_token_file(&home, 1);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let body = r#"{}"#;
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/git-connections/gitlab", &cookie, body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["host"], "gitlab.com");
    assert!(v["authed"].as_bool().unwrap());
}

#[tokio::test]
async fn git_connections_gitlab_proxy_forwards_api_requests() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_fake_glab(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/git-connections/gitlab/proxy?path=projects/group%252Fproject/merge_requests/1&hostname=gitlab.example.com",
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["host"], "gitlab.example.com");
    assert_eq!(v["path"], "projects/group%2Fproject/merge_requests/1");
}

#[tokio::test]
async fn git_connections_gitlab_pipelines_returns_pipelines_list() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_fake_glab_with_pipelines(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/git-connections/gitlab/pipelines?project=group%2Fproject&iid=1&hostname=gitlab.example.com",
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert!(v.is_array());
    assert_eq!(v.as_array().unwrap().len(), 1);
    assert_eq!(v[0]["status"], "success");
    assert_eq!(v[0]["name"], "test-and-build");
    assert_eq!(
        v[0]["web_url"],
        "https://gitlab.example.com/group/project/-/pipelines/42"
    );
    assert_eq!(v[0]["ref_name"], "feature");
}

#[tokio::test]
async fn git_connections_gitlab_pipelines_returns_empty_list_when_none() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_fake_glab_with_pipelines(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/git-connections/gitlab/pipelines?project=empty%2Fproject&iid=1&hostname=gitlab.example.com",
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert!(v.is_array());
    assert!(v.as_array().unwrap().is_empty());
}

#[tokio::test]
async fn git_connections_gitlab_pipelines_rejects_invalid_iid() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_fake_glab_with_pipelines(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/git-connections/gitlab/pipelines?project=group%2Fproject&iid=0",
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn git_connections_gitlab_cancel_pipeline_accepts_valid_request() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_echoing_glab(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/git-connections/gitlab/pipelines/cancel",
            &cookie,
            r#"{"project":"group/project","pipeline_id":42,"hostname":"gitlab.example.com"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NO_CONTENT);
}

#[tokio::test]
async fn git_connections_gitlab_cancel_pipeline_rejects_invalid_input() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_echoing_glab(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    for body in [
        r#"{"project":"","pipeline_id":42}"#,
        r#"{"project":"group/project","pipeline_id":0}"#,
    ] {
        let resp = app
            .clone()
            .oneshot(authed(
                "POST",
                "/api/git-connections/gitlab/pipelines/cancel",
                &cookie,
                body,
            ))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::BAD_REQUEST, "{body}");
    }
}

#[tokio::test]
async fn git_connections_gitlab_pipeline_jobs_returns_jobs_list() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_fake_glab_with_pipelines(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/git-connections/gitlab/pipelines/jobs?project=group%2Fproject&pipeline_id=42&hostname=gitlab.example.com",
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert!(v.is_array());
    assert_eq!(v.as_array().unwrap().len(), 2);
    assert_eq!(v[0]["name"], "cargo test");
    assert_eq!(v[0]["status"], "running");
    assert_eq!(v[1]["name"], "flutter test");
    assert_eq!(v[1]["status"], "success");
    assert_eq!(v[1]["duration"], 60.5);
}

#[tokio::test]
async fn git_connections_gitlab_pipeline_jobs_rejects_invalid_pipeline_id() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_fake_glab_with_pipelines(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/git-connections/gitlab/pipelines/jobs?project=group%2Fproject&pipeline_id=0&hostname=gitlab.example.com",
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn git_connections_gitlab_pipeline_jobs_rejects_empty_project() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_fake_glab_with_pipelines(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/git-connections/gitlab/pipelines/jobs?project=&pipeline_id=42&hostname=gitlab.example.com",
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

/// Fake `glab` that serves a single job and its trace.
fn write_fake_glab_with_job_logs(dir: &std::path::Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("glab");
    let script = r#"#!/bin/sh
if [ "$1" = "api" ]; then
  path="$2"
  case "$path" in
    *"/trace")
      printf 'line one\nline two\n'
      exit 0
      ;;
    *"/jobs/"*)
      printf '{"id":101,"name":"cargo test","status":"running","stage":"test","web_url":"https://gitlab.example.com/-/jobs/101","started_at":"2026-01-01T00:00:00Z","finished_at":"","duration":0}\n'
      exit 0
      ;;
  esac
fi
echo "unknown glab command: $*" >&2
exit 1
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

#[tokio::test]
async fn git_connections_gitlab_job_log_returns_trace_and_status() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_fake_glab_with_job_logs(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/git-connections/gitlab/pipelines/jobs/logs?project=group%2Fproject&job_id=101&hostname=gitlab.example.com",
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["job"]["id"], 101);
    assert_eq!(v["job"]["status"], "running");
    assert_eq!(v["trace"], "line one\nline two\n");
}

#[tokio::test]
async fn git_connections_gitlab_job_log_rejects_invalid_job_id() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_fake_glab_with_job_logs(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/git-connections/gitlab/pipelines/jobs/logs?project=group%2Fproject&job_id=0&hostname=gitlab.example.com",
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn git_connections_gitlab_job_log_rejects_empty_project() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_fake_glab_with_job_logs(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/git-connections/gitlab/pipelines/jobs/logs?project=&job_id=101&hostname=gitlab.example.com",
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

/// Fake `glab` that echoes the `api` invocation back so tests can assert on
/// the method and fields the backend used.
fn write_echoing_glab(dir: &std::path::Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("glab");
    let script = r#"#!/bin/sh
if [ "$1" = "api" ]; then
  printf '{"args":"%s"}\n' "$*"
  exit 0
fi
echo "unknown glab command: $*" >&2
exit 1
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

#[tokio::test]
async fn git_connections_merge_request_action_closes_merge_request() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_echoing_glab(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let body =
        r#"{"project":"group/project","iid":7,"action":"close","hostname":"gitlab.example.com"}"#;
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/git-connections/gitlab/merge-requests/actions",
            &cookie,
            body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let args = v["args"].as_str().unwrap();
    assert!(args.contains("projects/group%2Fproject/merge_requests/7"));
    assert!(args.contains("--method PUT"));
    assert!(args.contains("--field state_event=close"));
    assert!(args.contains("--hostname gitlab.example.com"));
}

#[tokio::test]
async fn git_connections_merge_request_action_merges_when_pipeline_succeeds() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_echoing_glab(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let body = r#"{"project":"group/project","iid":7,"action":"merge_when_pipeline_succeeds"}"#;
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/git-connections/gitlab/merge-requests/actions",
            &cookie,
            body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let args = v["args"].as_str().unwrap();
    assert!(args.contains("projects/group%2Fproject/merge_requests/7/merge"));
    assert!(args.contains("--field merge_when_pipeline_succeeds=true"));
    assert!(args.contains("--hostname gitlab.com"));
}

#[tokio::test]
async fn git_connections_merge_request_action_reopens_merge_request() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_echoing_glab(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let body = r#"{"project":"group/project","iid":7,"action":"reopen"}"#;
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/git-connections/gitlab/merge-requests/actions",
            &cookie,
            body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert!(v["args"]
        .as_str()
        .unwrap()
        .contains("--field state_event=reopen"));
}

/// Fake `glab` that returns a successful cancel response and logs every
/// `api` invocation to `glab.log` in the temp directory.
fn write_cancelling_glab(dir: &std::path::Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("glab");
    let log_file = dir.join("glab.log");
    let script = format!(
        r#"#!/bin/sh
log_file="{}"
if [ "$1" = "api" ]; then
  echo "$*" >> "$log_file"
  case "$2" in
    *"cancel_merge_when_pipeline_succeeds"*)
      printf '{{"status":"success"}}\n'
      exit 0
      ;;
  esac
fi
echo "unknown glab command: $*" >&2
exit 1
"#,
        log_file.display()
    );
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

#[tokio::test]
async fn git_connections_merge_request_action_cancels_auto_merge() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_cancelling_glab(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home.clone(), Some(glab)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let body = r#"{"project":"group/project","iid":7,"action":"cancel_auto_merge","hostname":"gitlab.example.com"}"#;
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/git-connections/gitlab/merge-requests/actions",
            &cookie,
            body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["status"], "success");

    let log = std::fs::read_to_string(home.join("glab.log")).unwrap();
    let first = log.lines().next().unwrap();
    assert!(first
        .contains("projects/group%2Fproject/merge_requests/7/cancel_merge_when_pipeline_succeeds"));
    assert!(first.contains("--method POST"));
    assert!(first.contains("--hostname gitlab.example.com"));
}

#[tokio::test]
async fn git_connections_issue_action_closes_issue() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_echoing_glab(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let body =
        r#"{"project":"group/project","iid":7,"action":"close","hostname":"gitlab.example.com"}"#;
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/git-connections/gitlab/issues/actions",
            &cookie,
            body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let args = v["args"].as_str().unwrap();
    assert!(args.contains("projects/group%2Fproject/issues/7"));
    assert!(args.contains("--method PUT"));
    assert!(args.contains("--field state_event=close"));
    assert!(args.contains("--hostname gitlab.example.com"));
}

#[tokio::test]
async fn git_connections_issue_action_rejects_invalid_input() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_echoing_glab(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    for (body, status) in [
        (
            r#"{"project":"","iid":7,"action":"close"}"#,
            StatusCode::BAD_REQUEST,
        ),
        (
            r#"{"project":"g/p","iid":0,"action":"close"}"#,
            StatusCode::BAD_REQUEST,
        ),
        (
            r#"{"project":"g/p","iid":7,"action":"delete"}"#,
            StatusCode::UNPROCESSABLE_ENTITY,
        ),
    ] {
        let resp = app
            .clone()
            .oneshot(authed(
                "POST",
                "/api/git-connections/gitlab/issues/actions",
                &cookie,
                body,
            ))
            .await
            .unwrap();
        assert_eq!(resp.status(), status, "{body}");
    }
}

#[tokio::test]
async fn git_connections_merge_request_action_rejects_empty_project() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_echoing_glab(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let body = r#"{"project":"","iid":7,"action":"merge"}"#;
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/git-connections/gitlab/merge-requests/actions",
            &cookie,
            body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn git_connections_merge_request_action_reports_missing_glab() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, None));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let body = r#"{"project":"group/project","iid":7,"action":"merge"}"#;
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/git-connections/gitlab/merge-requests/actions",
            &cookie,
            body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn git_connections_merge_request_action_rejects_cross_origin_post() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_echoing_glab(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/git-connections/gitlab/merge-requests/actions")
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://evil.example.com")
                .header("cookie", cookie)
                .header("content-type", "application/json")
                .body(Body::from(
                    r#"{"project":"group/project","iid":7,"action":"merge"}"#,
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::FORBIDDEN);
}

#[tokio::test]
async fn git_connections_merge_request_action_rejects_unknown_action() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_echoing_glab(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let body = r#"{"project":"group/project","iid":7,"action":"delete"}"#;
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/git-connections/gitlab/merge-requests/actions",
            &cookie,
            body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::UNPROCESSABLE_ENTITY);
}

#[tokio::test]
async fn git_connections_merge_request_action_rejects_invalid_iid() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_echoing_glab(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let body = r#"{"project":"group/project","iid":0,"action":"merge"}"#;
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/git-connections/gitlab/merge-requests/actions",
            &cookie,
            body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn git_connections_merge_request_action_requires_auth() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_echoing_glab(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));

    let app = devinorium::build_app(state);

    let body = r#"{"project":"group/project","iid":7,"action":"merge"}"#;
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/git-connections/gitlab/merge-requests/actions",
            "",
            body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::UNAUTHORIZED);
}

fn git_cli(args: &[&str], cwd: &std::path::Path) {
    let out = std::process::Command::new("git")
        .args(args)
        .current_dir(cwd)
        .env("GIT_AUTHOR_NAME", "Test")
        .env("GIT_AUTHOR_EMAIL", "test@example.com")
        .env("GIT_COMMITTER_NAME", "Test")
        .env("GIT_COMMITTER_EMAIL", "test@example.com")
        .output()
        .expect("git command failed");
    assert!(
        out.status.success(),
        "{}",
        String::from_utf8_lossy(&out.stderr)
    );
}

#[tokio::test]
async fn project_list_includes_git_branch() {
    let (state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let repo_dir = home.join("repo");
    std::fs::create_dir_all(&repo_dir).unwrap();
    git_cli(&["init"], &repo_dir);
    git_cli(&["checkout", "-b", "main"], &repo_dir);

    let body = format!(r#"{{"name":"repo","path":"{}"}}"#, repo_dir.display());
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/projects", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert!(v["is_repo"].as_bool().unwrap());
    assert_eq!(v["branch"].as_str().unwrap(), "main");

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/projects", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let projects = v.as_array().unwrap();
    let project = projects
        .iter()
        .find(|p| p["name"].as_str() == Some("repo"))
        .unwrap();
    assert!(project["is_repo"].as_bool().unwrap());
    assert_eq!(project["branch"].as_str().unwrap(), "main");
}

#[tokio::test]
async fn project_list_paginates() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let mut ids = Vec::new();
    for _ in 0..3 {
        ids.push(create_project(&app, &cookie).await);
    }

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/projects?limit=2&offset=0", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v.as_array().unwrap().len(), 2);

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/projects?limit=2&offset=2", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v.as_array().unwrap().len(), 1);
}

#[tokio::test]
async fn thread_list_paginates() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let mut ids = Vec::new();
    for i in 0..3 {
        let tid = make_thread(&app, &cookie, pid, &format!("T{i}")).await;
        seed_messages(&db, &tid, 1, "msg ").await;
        ids.push(tid);
    }

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/threads?limit=2&offset=0", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v.as_array().unwrap().len(), 2);

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/threads?limit=2&offset=2", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v.as_array().unwrap().len(), 1);
}

#[tokio::test]
async fn list_endpoints_honor_offset_without_limit() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    for i in 0..3 {
        let tid = make_thread(&app, &cookie, pid, &format!("T{i}")).await;
        seed_messages(&db, &tid, 1, "msg ").await;
    }

    // An offset alone must still skip rows; a missing limit previously
    // dropped the OFFSET clause and returned the head of the list again.
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/threads?offset=2", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v.as_array().unwrap().len(), 1);

    // One project exists; offset=1 must skip it rather than return it.
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/projects?offset=1", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v.as_array().unwrap().len(), 0);
}

#[tokio::test]
async fn project_threads_paginate() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    for i in 0..3 {
        let tid = make_thread(&app, &cookie, pid, &format!("T{i}")).await;
        seed_messages(&db, &tid, 1, "msg ").await;
    }

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/threads?limit=2&offset=0"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v.as_array().unwrap().len(), 2);

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/threads?limit=2&offset=2"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v.as_array().unwrap().len(), 1);
}

#[tokio::test]
async fn thread_list_runs_returns_empty_when_idle() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/threads/runs", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let arr = v["running_ids"].as_array().unwrap();
    assert!(arr.is_empty());
}

/// Accumulate SSE text from an open body stream until `pred` matches or the
/// deadline passes. Returns whatever was collected so the caller can assert.
async fn collect_sse_until(
    stream: &mut axum::body::BodyDataStream,
    timeout: std::time::Duration,
    pred: impl Fn(&str) -> bool,
) -> String {
    let mut buf = String::new();
    let sleep = tokio::time::sleep(timeout);
    tokio::pin!(sleep);
    loop {
        tokio::select! {
            _ = &mut sleep => break,
            chunk = futures::StreamExt::next(stream) => {
                match chunk {
                    Some(Ok(bytes)) => {
                        buf.push_str(&String::from_utf8_lossy(&bytes));
                        if pred(&buf) {
                            break;
                        }
                    }
                    _ => break,
                }
            }
        }
    }
    buf
}

/// Extract the `data:` payload of every SSE block named `event_name`.
fn sse_events(text: &str, event_name: &str) -> Vec<serde_json::Value> {
    let needle = format!("event: {event_name}");
    text.split("\n\n")
        .filter(|block| block.contains(&needle))
        .filter_map(|block| {
            block
                .lines()
                .find(|l| l.starts_with("data: "))
                .map(|l| serde_json::from_str(&l[6..]).unwrap())
        })
        .collect()
}

/// POST a prompt through the streaming endpoint and drop the response. The
/// run keeps executing in the background so SSE subscribers can watch it.
async fn start_prompt(app: &Router, cookie: &str, tid: &str, prompt: &str) {
    let boundary = "----runboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\n{prompt}\r\n--{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
}

async fn runs_events_stream(app: &Router, cookie: &str) -> axum::body::BodyDataStream {
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/threads/runs/events", cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    resp.into_body().into_data_stream()
}

#[tokio::test]
async fn runs_events_requires_auth() {
    let (app, _db) = make_app().await;
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("GET")
                .uri("/api/threads/runs/events")
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn runs_events_snapshot_then_status_transitions() {
    let (mut state, _db) = app_state().await;
    state.provider = Arc::new(StubProvider { delay_ms: 80 }) as Arc<dyn Provider>;
    let runner = state.thread_runner.clone();
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let mut stream = runs_events_stream(&app, &cookie).await;
    assert_eq!(runner.run_events_client_count(), 1);
    let snapshot = collect_sse_until(&mut stream, std::time::Duration::from_secs(10), |t| {
        t.contains("event: runs")
    })
    .await;
    let runs = sse_events(&snapshot, "runs");
    assert_eq!(runs.len(), 1);
    assert!(runs[0]["running_ids"].as_array().unwrap().is_empty());

    start_prompt(&app, &cookie, &tid, "hi").await;
    let text = collect_sse_until(&mut stream, std::time::Duration::from_secs(10), |t| {
        sse_events(t, "run_status")
            .iter()
            .any(|e| e["thread_id"] == tid && e["status"] == "completed")
    })
    .await;
    let events = sse_events(&text, "run_status");
    assert!(
        events
            .iter()
            .any(|e| e["thread_id"] == tid && e["status"] == "running"),
        "expected a running transition for {tid}, got {text}"
    );
    assert!(
        events
            .iter()
            .any(|e| e["thread_id"] == tid && e["status"] == "completed"),
        "expected a completed transition for {tid}, got {text}"
    );
    drop(stream);
    for _ in 0..50 {
        if runner.run_events_client_count() == 0 {
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(10)).await;
    }
    assert_eq!(runner.run_events_client_count(), 0);
}

#[tokio::test]
async fn runs_events_tracks_concurrent_threads() {
    let (app, _db) = make_app_with_delay(120).await;
    let cookie = login(&app).await;
    // Separate projects: creating a thread purges empty siblings in the same
    // project, which would delete t1 before its run starts.
    let t1 = make_thread(&app, &cookie, create_project(&app, &cookie).await, "A").await;
    let t2 = make_thread(&app, &cookie, create_project(&app, &cookie).await, "B").await;

    let mut stream = runs_events_stream(&app, &cookie).await;
    let _ = collect_sse_until(&mut stream, std::time::Duration::from_secs(10), |t| {
        t.contains("event: runs")
    })
    .await;

    start_prompt(&app, &cookie, &t1, "one").await;
    start_prompt(&app, &cookie, &t2, "two").await;

    let text = collect_sse_until(&mut stream, std::time::Duration::from_secs(10), |t| {
        let events = sse_events(t, "run_status");
        [&t1, &t2].iter().all(|tid| {
            events
                .iter()
                .any(|e| e["thread_id"] == **tid && e["status"] == "completed")
        })
    })
    .await;
    let events = sse_events(&text, "run_status");
    for tid in [&t1, &t2] {
        assert!(
            events
                .iter()
                .any(|e| e["thread_id"] == *tid && e["status"] == "running"),
            "missing running transition for {tid}: {text}"
        );
        assert!(
            events
                .iter()
                .any(|e| e["thread_id"] == *tid && e["status"] == "completed"),
            "missing completed transition for {tid}: {text}"
        );
    }
}

#[tokio::test]
async fn runs_events_hides_other_users_threads() {
    let (app, db) = make_app_with_delay(80).await;
    let cookie = login(&app).await;
    create_user(&app, &cookie, "bob", "bobpassword123").await;
    // New users inherit the default provider command; clear it so the run
    // uses the stub provider instead of spawning a binary that CI lacks.
    sqlx::query("UPDATE users SET provider_command = '' WHERE username = 'bob'")
        .execute(db.pool())
        .await
        .unwrap();
    let bob_cookie = login_as(&app, "bob", "bobpassword123").await;

    let mut stream = runs_events_stream(&app, &cookie).await;
    let _ = collect_sse_until(&mut stream, std::time::Duration::from_secs(10), |t| {
        t.contains("event: runs")
    })
    .await;

    // Owner's own run is a positive control: the stream must deliver it.
    let pid = create_project(&app, &cookie).await;
    let mine = make_thread(&app, &cookie, pid, "mine").await;
    start_prompt(&app, &cookie, &mine, "hi").await;
    let text = collect_sse_until(&mut stream, std::time::Duration::from_secs(10), |t| {
        sse_events(t, "run_status")
            .iter()
            .any(|e| e["thread_id"] == mine && e["status"] == "completed")
    })
    .await;
    assert!(
        sse_events(&text, "run_status")
            .iter()
            .any(|e| e["thread_id"] == mine && e["status"] == "completed"),
        "own run never arrived: {text}"
    );

    // Bob's run must never reach the owner's stream.
    let bob_pid = create_project(&app, &bob_cookie).await;
    let bob_tid = make_thread(&app, &bob_cookie, bob_pid, "bob's").await;
    start_prompt(&app, &bob_cookie, &bob_tid, "hi").await;
    wait_for_run(&app, &bob_cookie, &bob_tid, |b| {
        b.contains("\"status\":\"completed\"")
    })
    .await;
    let leaked = collect_sse_until(&mut stream, std::time::Duration::from_millis(500), |_| {
        false
    })
    .await;
    assert!(
        !leaked.contains(&bob_tid),
        "foreign thread event leaked into the stream: {leaked}"
    );
}

#[tokio::test]
async fn runs_events_snapshot_lists_active_run() {
    let (app, _db) = make_app_with_delay(400).await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    start_prompt(&app, &cookie, &tid, "hi").await;
    wait_for_run(&app, &cookie, &tid, |b| {
        b.contains("\"status\":\"running\"")
    })
    .await;

    let mut stream = runs_events_stream(&app, &cookie).await;
    let snapshot = collect_sse_until(&mut stream, std::time::Duration::from_secs(10), |t| {
        t.contains("event: runs")
    })
    .await;
    let runs = sse_events(&snapshot, "runs");
    let ids = runs[0]["running_ids"].as_array().unwrap();
    assert!(
        ids.iter().any(|v| v == &tid),
        "snapshot missing {tid}: {snapshot}"
    );
    let entry = runs[0]["runs"]
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["thread_id"] == tid)
        .expect("run entry");
    assert_eq!(entry["status"], "running");
}

#[tokio::test]
async fn runs_events_reports_stopped_run() {
    let (app, _db) = make_app_with_delay(600).await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let mut stream = runs_events_stream(&app, &cookie).await;
    let _ = collect_sse_until(&mut stream, std::time::Duration::from_secs(10), |t| {
        t.contains("event: runs")
    })
    .await;

    start_prompt(&app, &cookie, &tid, "hi").await;
    let running = collect_sse_until(&mut stream, std::time::Duration::from_secs(10), |t| {
        sse_events(t, "run_status")
            .iter()
            .any(|e| e["thread_id"] == tid && e["status"] == "running")
    })
    .await;
    assert!(running.contains("event: run_status"));

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/threads/{tid}/stop"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let text = collect_sse_until(&mut stream, std::time::Duration::from_secs(10), |t| {
        sse_events(t, "run_status")
            .iter()
            .any(|e| e["thread_id"] == tid && e["status"] == "stopped")
    })
    .await;
    assert!(
        sse_events(&text, "run_status")
            .iter()
            .any(|e| e["thread_id"] == tid && e["status"] == "stopped"),
        "expected a stopped transition for {tid}, got {text}"
    );
}

#[tokio::test]
async fn thread_list_includes_last_message_role() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    // Creating a thread deletes empty siblings in the same project, so seed
    // each thread right after creation and keep the empty one for last.
    let t_user = make_thread(&app, &cookie, pid, "user").await;
    seed_messages(&db, &t_user, 1, "m").await;
    let t_assistant = make_thread(&app, &cookie, pid, "assistant").await;
    seed_messages(&db, &t_assistant, 2, "m").await;
    let t_empty = make_thread(&app, &cookie, pid, "empty").await;

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/threads", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let threads = v.as_array().unwrap();
    let role_of = |tid: &str| {
        threads
            .iter()
            .find(|t| t["id"] == tid)
            .unwrap_or_else(|| panic!("thread {tid} missing"))
            .get("last_message_role")
            .expect("last_message_role field")
            .clone()
    };
    assert_eq!(role_of(&t_empty), serde_json::Value::Null);
    assert_eq!(role_of(&t_user), "user");
    assert_eq!(role_of(&t_assistant), "assistant");
}

#[tokio::test]
async fn startup_reconcile_marks_interrupted_runs_failed() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;

    // A run orphaned by a server crash leaves its last persisted message as
    // the user prompt; finished and empty threads must be left alone.
    let crashed = make_thread(&app, &cookie, pid, "crashed").await;
    seed_messages(&db, &crashed, 1, "m").await;
    let finished = make_thread(&app, &cookie, pid, "finished").await;
    seed_messages(&db, &finished, 2, "m").await;
    let empty = make_thread(&app, &cookie, pid, "empty").await;

    let failed = db.fail_interrupted_runs("interrupted").await.unwrap();
    assert_eq!(failed, vec![crashed.clone()]);

    // The reconciled thread now ends in an error row, so the list reports
    // it as failed rather than leaving it stuck on the user prompt.
    let msgs = db.list_messages(&crashed).await.unwrap();
    assert_eq!(msgs.last().unwrap().role, "error");
    assert_eq!(msgs.last().unwrap().content, "interrupted");

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/threads", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let threads = v.as_array().unwrap();
    let role_of = |tid: &str| {
        threads
            .iter()
            .find(|t| t["id"] == tid)
            .unwrap_or_else(|| panic!("thread {tid} missing"))["last_message_role"]
            .clone()
    };
    assert_eq!(role_of(&crashed), "error");
    assert_eq!(role_of(&finished), "assistant");
    assert_eq!(role_of(&empty), serde_json::Value::Null);

    // The failure counts as unseen output so the crashed thread surfaces.
    assert!(thread_unread(&app, &cookie, &crashed).await);
}

#[tokio::test]
async fn project_threads_list_includes_last_message_role() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;
    seed_messages(&db, &tid, 2, "m").await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/threads"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let thread = v
        .as_array()
        .unwrap()
        .iter()
        .find(|t| t["id"] == tid)
        .expect("thread");
    assert_eq!(thread["last_message_role"], "assistant");
}

#[tokio::test]
async fn thread_get_one_returns_total_messages() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["total_messages"], 0);
    assert!(v["messages"].as_array().unwrap().is_empty());
}

#[tokio::test]
async fn thread_get_one_includes_messages() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    seed_messages(&db, &tid, 5, "msg ").await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}?include_messages=1"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["total_messages"], 5);
    let messages = v["messages"].as_array().unwrap();
    assert_eq!(messages.len(), 5);
    assert_eq!(messages[0]["role"], "user");
}

#[tokio::test]
async fn thread_messages_pagination() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    // Seed 120 messages directly to bypass provider streaming.
    seed_messages(&db, &tid, 120, "msg ").await;

    // Default page is the most recent 50.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/messages"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let latest = v["messages"].as_array().unwrap();
    assert_eq!(latest.len(), 50);
    assert!(v["total"].as_i64().unwrap() >= 120);
    let latest_first_id = latest[0]["id"].as_i64().unwrap();
    let latest_last_id = latest[latest.len() - 1]["id"].as_i64().unwrap();

    // Page before the first id gets the next older 50.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/messages?before_id={latest_first_id}&limit=50"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let older = v["messages"].as_array().unwrap();
    assert_eq!(older.len(), 50);
    assert!(older[older.len() - 1]["id"].as_i64().unwrap() < latest_first_id);
    let older_last_id = older[older.len() - 1]["id"].as_i64().unwrap();

    // Page after the older page returns the previously fetched latest 50.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/messages?after_id={older_last_id}&limit=50"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let newer = v["messages"].as_array().unwrap();
    assert_eq!(newer.len(), 50);
    assert_eq!(newer[0]["id"].as_i64().unwrap(), latest_first_id);
    assert_eq!(
        newer[newer.len() - 1]["id"].as_i64().unwrap(),
        latest_last_id
    );
}

#[tokio::test]
async fn thread_messages_pagination_empty_thread() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "Empty").await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/messages"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert!(v["messages"].as_array().unwrap().is_empty());
    assert_eq!(v["total"], 0);
}

#[tokio::test]
async fn thread_messages_rejects_before_and_after_together() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "Bad").await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/messages?before_id=1&after_id=2"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn huge_thread_messages_pagination_is_fast() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "Huge").await;

    // Seed 5,000 messages directly; this should complete quickly.
    seed_messages(&db, &tid, 5000, "message ").await;

    let start = std::time::Instant::now();
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/messages?limit=50"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    let elapsed = start.elapsed();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let msgs = v["messages"].as_array().unwrap();
    assert_eq!(msgs.len(), 50);
    assert!(
        elapsed.as_millis() < 10000,
        "pagination took {} ms",
        elapsed.as_millis()
    );
}

#[tokio::test]
async fn create_thread_deletes_empty_threads() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;

    // Create one empty thread.
    let t1 = make_thread(&app, &cookie, pid, "empty1").await;

    // Verify it exists.
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/threads", &cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    let arr = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let arr = arr.as_array().unwrap();
    assert_eq!(arr.len(), 1);

    // Create a new thread — should delete the empty one.
    let _t2 = make_thread(&app, &cookie, pid, "new thread").await;

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/threads", &cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    let arr = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let arr = arr.as_array().unwrap();
    assert_eq!(arr.len(), 1, "empty thread should have been deleted");
    assert_eq!(arr[0]["title"].as_str().unwrap(), "new thread");

    // The old empty thread ID should no longer be accessible.
    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{t1}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn create_thread_preserves_threads_with_messages() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;

    // Create a thread and add a message to it.
    let t1 = make_thread(&app, &cookie, pid, "has messages").await;
    seed_messages(&db, &t1, 1, "msg").await;

    // Create an empty thread too.
    let _t2 = make_thread(&app, &cookie, pid, "empty").await;

    // Create a new thread — should only delete the empty one.
    let _t3 = make_thread(&app, &cookie, pid, "new thread").await;

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/threads", &cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    let threads = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let arr = threads.as_array().unwrap();
    assert_eq!(arr.len(), 2, "thread with messages should be preserved");
    let titles: Vec<&str> = arr.iter().map(|t| t["title"].as_str().unwrap()).collect();
    assert!(titles.contains(&"has messages"));
    assert!(titles.contains(&"new thread"));
    assert!(!titles.contains(&"empty"));
}

#[tokio::test]
async fn computer_use_settings_are_owner_only() {
    let (app, _db) = make_app().await;
    let owner_cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/settings/computer-use",
            &owner_cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert_eq!(
        serde_json::from_str::<serde_json::Value>(&body).unwrap()["enabled"],
        true
    );

    let resp = app
        .clone()
        .oneshot(authed(
            "PUT",
            "/api/settings/computer-use",
            &owner_cookie,
            r#"{"enabled":false}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/settings/computer-use",
            &owner_cookie,
            "",
        ))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    assert_eq!(
        serde_json::from_str::<serde_json::Value>(&body).unwrap()["enabled"],
        false
    );

    create_user(&app, &owner_cookie, "alice", "alicepass123").await;
    let alice_cookie = login_as(&app, "alice", "alicepass123").await;
    for (method, body) in [("GET", ""), ("PUT", r#"{"enabled":true}"#)] {
        let resp = app
            .clone()
            .oneshot(authed(
                method,
                "/api/settings/computer-use",
                &alice_cookie,
                body,
            ))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::FORBIDDEN, "{method}");
    }
}

async fn get_clone_root_path(app: &axum::Router, cookie: &str) -> String {
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/settings/clone-root", cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    serde_json::from_str::<serde_json::Value>(&body).unwrap()["path"]
        .as_str()
        .unwrap()
        .to_string()
}

#[tokio::test]
async fn clone_root_defaults_to_home() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let stored: (Option<String>,) =
        sqlx::query_as("SELECT clone_root FROM users WHERE is_owner = 1")
            .fetch_one(db.pool())
            .await
            .unwrap();
    assert_eq!(stored.0.as_deref(), Some("~"));

    let path = get_clone_root_path(&app, &cookie).await;
    assert!(std::path::Path::new(&path).is_absolute(), "path: {path}");
    assert!(
        path.ends_with("files"),
        "path should be the test home: {path}"
    );
}

#[tokio::test]
async fn clone_root_owner_can_set_and_create_missing_directory() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let root = tempfile::tempdir().unwrap().keep();
    let clone_dir = root.join("clones");
    assert!(!clone_dir.exists());

    let body = serde_json::json!({"path": clone_dir.to_string_lossy()}).to_string();
    let resp = app
        .clone()
        .oneshot(authed("PUT", "/api/settings/clone-root", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["path"].as_str().unwrap(), clone_dir.to_string_lossy());
    assert!(tokio::fs::try_exists(&clone_dir).await.unwrap());
    assert!(tokio::fs::metadata(&clone_dir).await.unwrap().is_dir());
}

#[tokio::test]
async fn clone_root_clear_resets_to_home() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let root = tempfile::tempdir().unwrap().keep();
    set_clone_root(&app, &cookie, &root).await;
    assert_eq!(
        get_clone_root_path(&app, &cookie).await,
        root.to_string_lossy()
    );

    for clear_body in [r#"{"path":""}"#, r#"{"path":null}"#] {
        let resp = app
            .clone()
            .oneshot(authed(
                "PUT",
                "/api/settings/clone-root",
                &cookie,
                clear_body,
            ))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::OK, "clear body: {clear_body}");

        let stored: (Option<String>,) =
            sqlx::query_as("SELECT clone_root FROM users WHERE is_owner = 1")
                .fetch_one(db.pool())
                .await
                .unwrap();
        assert_eq!(stored.0.as_deref(), Some("~"));

        let path = get_clone_root_path(&app, &cookie).await;
        assert!(
            path.ends_with("files"),
            "path should be the test home: {path}"
        );

        set_clone_root(&app, &cookie, &root).await;
    }
}

#[tokio::test]
async fn clone_root_non_owner_can_get_but_not_set() {
    let (app, _db) = make_app().await;
    let owner_cookie = login(&app).await;

    let root = tempfile::tempdir().unwrap().keep();
    let body = serde_json::json!({"path": root.to_string_lossy()}).to_string();
    let resp = app
        .clone()
        .oneshot(authed(
            "PUT",
            "/api/settings/clone-root",
            &owner_cookie,
            &body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let uid = create_user(&app, &owner_cookie, "member", "supersecret123").await;
    let member_cookie = login_as(&app, "member", "supersecret123").await;

    // Non-owner GET returns the owner's configured clone root.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/settings/clone-root",
            &member_cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["path"].as_str().unwrap(), root.to_string_lossy());

    // Non-owner PUT is forbidden.
    let resp = app
        .clone()
        .oneshot(authed(
            "PUT",
            "/api/settings/clone-root",
            &member_cookie,
            r#"{"path":"/another/path"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::FORBIDDEN);

    // The clone root should be unchanged (the owner value, not the attempted path).
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/settings/clone-root",
            &member_cookie,
            "",
        ))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["path"].as_str().unwrap(), root.to_string_lossy());

    // Sanity: the new user's own clone_root is the `~` default.
    let row: Option<(Option<String>,)> =
        sqlx::query_as("SELECT clone_root FROM users WHERE id = ?")
            .bind(uid)
            .fetch_optional(_db.pool())
            .await
            .unwrap();
    assert_eq!(row.unwrap().0.as_deref(), Some("~"));
}

#[tokio::test]
async fn clone_root_rejects_relative_and_traversal_paths() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let cases = [
        (r#"{"path":"relative/path"}"#, "relative"),
        (r#"{"path":"../escape"}"#, "relative with parent"),
        (r#"{"path":"/tmp/../etc"}"#, "traversal"),
        (r#"{"path":"~/../../etc"}"#, "tilde traversal"),
    ];

    for (body, label) in cases {
        let resp = app
            .clone()
            .oneshot(authed("PUT", "/api/settings/clone-root", &cookie, body))
            .await
            .unwrap();
        assert_eq!(
            resp.status(),
            StatusCode::BAD_REQUEST,
            "{label} should be rejected"
        );
    }
}

#[tokio::test]
async fn clone_root_expands_tilde_path() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "PUT",
            "/api/settings/clone-root",
            &cookie,
            r#"{"path":"~/clones"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let resolved = v["path"].as_str().unwrap();
    assert!(
        resolved.contains("clones"),
        "resolved path should contain 'clones': {resolved}"
    );
    assert!(tokio::fs::try_exists(resolved).await.unwrap());

    // GET returns the expanded absolute path.
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/settings/clone-root", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["path"].as_str().unwrap(), resolved);
}

#[tokio::test]
async fn clone_root_rejects_existing_file() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let root = tempfile::tempdir().unwrap().keep();
    let file = root.join("not-a-dir");
    tokio::fs::write(&file, b"nope").await.unwrap();

    let body = serde_json::json!({"path": file.to_string_lossy()}).to_string();
    let resp = app
        .clone()
        .oneshot(authed("PUT", "/api/settings/clone-root", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

async fn set_worktree_root(app: &axum::Router, cookie: &str, path: &std::path::Path) {
    let body = serde_json::json!({"path": path.to_string_lossy()}).to_string();
    let resp = app
        .clone()
        .oneshot(authed("PUT", "/api/settings/worktree-root", cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
}

async fn get_worktree_root_path(app: &axum::Router, cookie: &str) -> String {
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/settings/worktree-root", cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    serde_json::from_str::<serde_json::Value>(&body).unwrap()["path"]
        .as_str()
        .unwrap()
        .to_string()
}

#[tokio::test]
async fn worktree_root_defaults_to_home() {
    // The migration stores `~`, which the API expands to the server home
    // directory (the `files` dir in test apps).
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let stored: (String,) = sqlx::query_as("SELECT worktree_root FROM users WHERE is_owner = 1")
        .fetch_one(db.pool())
        .await
        .unwrap();
    assert_eq!(stored.0, "~");

    let path = get_worktree_root_path(&app, &cookie).await;
    assert!(std::path::Path::new(&path).is_absolute(), "path: {path}");
    assert!(
        path.ends_with("files"),
        "path should be the test home: {path}"
    );
}

#[tokio::test]
async fn worktree_root_owner_can_set_and_create_missing_directory() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let root = tempfile::tempdir().unwrap().keep();
    let wt_dir = root.join("worktrees");
    assert!(!wt_dir.exists());

    let body = serde_json::json!({"path": wt_dir.to_string_lossy()}).to_string();
    let resp = app
        .clone()
        .oneshot(authed("PUT", "/api/settings/worktree-root", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["path"].as_str().unwrap(), wt_dir.to_string_lossy());
    assert!(tokio::fs::try_exists(&wt_dir).await.unwrap());
    assert!(tokio::fs::metadata(&wt_dir).await.unwrap().is_dir());
}

#[tokio::test]
async fn worktree_root_clear_resets_to_home() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let root = tempfile::tempdir().unwrap().keep();
    set_worktree_root(&app, &cookie, &root).await;
    assert_eq!(
        get_worktree_root_path(&app, &cookie).await,
        root.to_string_lossy()
    );

    // Clearing restores the `~` default instead of NULL.
    for clear_body in [r#"{"path":""}"#, r#"{"path":null}"#] {
        let resp = app
            .clone()
            .oneshot(authed(
                "PUT",
                "/api/settings/worktree-root",
                &cookie,
                clear_body,
            ))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::OK, "clear body: {clear_body}");

        let stored: (String,) =
            sqlx::query_as("SELECT worktree_root FROM users WHERE is_owner = 1")
                .fetch_one(db.pool())
                .await
                .unwrap();
        assert_eq!(stored.0, "~");

        let path = get_worktree_root_path(&app, &cookie).await;
        assert!(
            path.ends_with("files"),
            "path should be the test home: {path}"
        );

        set_worktree_root(&app, &cookie, &root).await;
    }
}

#[tokio::test]
async fn worktree_root_non_owner_can_get_but_not_set() {
    let (app, db) = make_app().await;
    let owner_cookie = login(&app).await;

    let root = tempfile::tempdir().unwrap().keep();
    set_worktree_root(&app, &owner_cookie, &root).await;

    let uid = create_user(&app, &owner_cookie, "member", "supersecret123").await;
    let member_cookie = login_as(&app, "member", "supersecret123").await;

    // Non-owner GET returns the owner's configured worktree root.
    assert_eq!(
        get_worktree_root_path(&app, &member_cookie).await,
        root.to_string_lossy()
    );

    // Non-owner PUT is forbidden.
    let resp = app
        .clone()
        .oneshot(authed(
            "PUT",
            "/api/settings/worktree-root",
            &member_cookie,
            r#"{"path":"/another/path"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::FORBIDDEN);

    // The worktree root is unchanged (the owner value, not the attempted path).
    assert_eq!(
        get_worktree_root_path(&app, &member_cookie).await,
        root.to_string_lossy()
    );

    // Sanity: the new user's own worktree_root is the `~` default.
    let row: Option<(String,)> = sqlx::query_as("SELECT worktree_root FROM users WHERE id = ?")
        .bind(uid)
        .fetch_optional(db.pool())
        .await
        .unwrap();
    assert_eq!(row.unwrap().0, "~");
}

#[tokio::test]
async fn worktree_root_rejects_relative_and_traversal_paths() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let cases = [
        (r#"{"path":"relative/path"}"#, "relative"),
        (r#"{"path":"../escape"}"#, "relative with parent"),
        (r#"{"path":"/tmp/../etc"}"#, "traversal"),
        (r#"{"path":"~/../../etc"}"#, "tilde traversal"),
    ];

    for (body, label) in cases {
        let resp = app
            .clone()
            .oneshot(authed("PUT", "/api/settings/worktree-root", &cookie, body))
            .await
            .unwrap();
        assert_eq!(
            resp.status(),
            StatusCode::BAD_REQUEST,
            "{label} should be rejected"
        );
    }
}

#[tokio::test]
async fn worktree_root_expands_tilde_path() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "PUT",
            "/api/settings/worktree-root",
            &cookie,
            r#"{"path":"~/worktrees"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let resolved = v["path"].as_str().unwrap();
    assert!(
        resolved.contains("worktrees"),
        "resolved path should contain 'worktrees': {resolved}"
    );
    assert!(tokio::fs::try_exists(resolved).await.unwrap());
    assert_eq!(get_worktree_root_path(&app, &cookie).await, resolved);
}

#[tokio::test]
async fn worktree_root_rejects_existing_file() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let root = tempfile::tempdir().unwrap().keep();
    let file = root.join("not-a-dir");
    tokio::fs::write(&file, b"nope").await.unwrap();

    let body = serde_json::json!({"path": file.to_string_lossy()}).to_string();
    let resp = app
        .clone()
        .oneshot(authed("PUT", "/api/settings/worktree-root", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

async fn set_project_root(app: &axum::Router, cookie: &str, path: &std::path::Path) {
    let body = serde_json::json!({"path": path.to_string_lossy()}).to_string();
    let resp = app
        .clone()
        .oneshot(authed("PUT", "/api/settings/project-root", cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
}

async fn get_project_root_path(app: &axum::Router, cookie: &str) -> String {
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/settings/project-root", cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    serde_json::from_str::<serde_json::Value>(&body).unwrap()["path"]
        .as_str()
        .unwrap()
        .to_string()
}

async fn create_new_project(app: &axum::Router, cookie: &str, name: &str) -> (StatusCode, String) {
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/projects/new",
            cookie,
            &serde_json::json!({"name": name}).to_string(),
        ))
        .await
        .unwrap();
    let status = resp.status();
    (status, body_str(resp.into_body()).await)
}

#[tokio::test]
async fn project_root_defaults_to_home() {
    // The migration stores `~`, which the API expands to the server home
    // directory (the `files` dir in test apps).
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let stored: (String,) = sqlx::query_as("SELECT project_root FROM users WHERE is_owner = 1")
        .fetch_one(db.pool())
        .await
        .unwrap();
    assert_eq!(stored.0, "~");

    let path = get_project_root_path(&app, &cookie).await;
    assert!(std::path::Path::new(&path).is_absolute(), "path: {path}");
    assert!(
        path.ends_with("files"),
        "path should be the test home: {path}"
    );
}

#[tokio::test]
async fn project_root_owner_can_set_and_create_missing_directory() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let root = tempfile::tempdir().unwrap().keep();
    let proj_dir = root.join("projects");
    assert!(!proj_dir.exists());

    let body = serde_json::json!({"path": proj_dir.to_string_lossy()}).to_string();
    let resp = app
        .clone()
        .oneshot(authed("PUT", "/api/settings/project-root", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["path"].as_str().unwrap(), proj_dir.to_string_lossy());
    assert!(tokio::fs::try_exists(&proj_dir).await.unwrap());
    assert!(tokio::fs::metadata(&proj_dir).await.unwrap().is_dir());
}

#[tokio::test]
async fn project_root_clear_resets_to_home() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let root = tempfile::tempdir().unwrap().keep();
    set_project_root(&app, &cookie, &root).await;
    assert_eq!(
        get_project_root_path(&app, &cookie).await,
        root.to_string_lossy()
    );

    // Clearing restores the `~` default instead of NULL.
    for clear_body in [r#"{"path":""}"#, r#"{"path":null}"#] {
        let resp = app
            .clone()
            .oneshot(authed(
                "PUT",
                "/api/settings/project-root",
                &cookie,
                clear_body,
            ))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::OK, "clear body: {clear_body}");

        let stored: (String,) = sqlx::query_as("SELECT project_root FROM users WHERE is_owner = 1")
            .fetch_one(db.pool())
            .await
            .unwrap();
        assert_eq!(stored.0, "~");

        let path = get_project_root_path(&app, &cookie).await;
        assert!(
            path.ends_with("files"),
            "path should be the test home: {path}"
        );

        set_project_root(&app, &cookie, &root).await;
    }
}

#[tokio::test]
async fn project_root_non_owner_can_get_but_not_set() {
    let (app, db) = make_app().await;
    let owner_cookie = login(&app).await;

    let root = tempfile::tempdir().unwrap().keep();
    set_project_root(&app, &owner_cookie, &root).await;

    let uid = create_user(&app, &owner_cookie, "member", "supersecret123").await;
    let member_cookie = login_as(&app, "member", "supersecret123").await;

    // Non-owner GET returns the owner's configured project root.
    assert_eq!(
        get_project_root_path(&app, &member_cookie).await,
        root.to_string_lossy()
    );

    // Non-owner PUT is forbidden.
    let resp = app
        .clone()
        .oneshot(authed(
            "PUT",
            "/api/settings/project-root",
            &member_cookie,
            r#"{"path":"/another/path"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::FORBIDDEN);

    // The project root is unchanged (the owner value, not the attempted path).
    assert_eq!(
        get_project_root_path(&app, &member_cookie).await,
        root.to_string_lossy()
    );

    // Sanity: the new user's own project_root is the `~` default.
    let row: Option<(String,)> = sqlx::query_as("SELECT project_root FROM users WHERE id = ?")
        .bind(uid)
        .fetch_optional(db.pool())
        .await
        .unwrap();
    assert_eq!(row.unwrap().0, "~");
}

#[tokio::test]
async fn project_root_rejects_relative_and_traversal_paths() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let cases = [
        (r#"{"path":"relative/path"}"#, "relative"),
        (r#"{"path":"../escape"}"#, "relative with parent"),
        (r#"{"path":"/tmp/../etc"}"#, "traversal"),
        (r#"{"path":"~/../../etc"}"#, "tilde traversal"),
    ];

    for (body, label) in cases {
        let resp = app
            .clone()
            .oneshot(authed("PUT", "/api/settings/project-root", &cookie, body))
            .await
            .unwrap();
        assert_eq!(
            resp.status(),
            StatusCode::BAD_REQUEST,
            "{label} should be rejected"
        );
    }
}

#[tokio::test]
async fn project_root_expands_tilde_path() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "PUT",
            "/api/settings/project-root",
            &cookie,
            r#"{"path":"~/projects"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let resolved = v["path"].as_str().unwrap();
    assert!(
        resolved.contains("projects"),
        "resolved path should contain 'projects': {resolved}"
    );
    assert!(tokio::fs::try_exists(resolved).await.unwrap());
    assert_eq!(get_project_root_path(&app, &cookie).await, resolved);
}

#[tokio::test]
async fn project_root_rejects_existing_file() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let root = tempfile::tempdir().unwrap().keep();
    let file = root.join("not-a-dir");
    tokio::fs::write(&file, b"nope").await.unwrap();

    let body = serde_json::json!({"path": file.to_string_lossy()}).to_string();
    let resp = app
        .clone()
        .oneshot(authed("PUT", "/api/settings/project-root", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn create_new_project_creates_folder_under_default_root() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    // The default project root is the server home directory.
    let root = get_project_root_path(&app, &cookie).await;
    let name = format!("fresh-{}", Uuid::new_v4());
    let (status, body) = create_new_project(&app, &cookie, &name).await;
    assert_eq!(status, StatusCode::CREATED, "body: {body}");

    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["name"].as_str().unwrap(), name);
    let expected = std::path::Path::new(&root).join(&name);
    let expected = expected.canonicalize().unwrap_or(expected);
    assert_eq!(v["path"].as_str().unwrap(), expected.to_string_lossy());
    assert!(tokio::fs::metadata(&expected).await.unwrap().is_dir());
}

#[tokio::test]
async fn create_new_project_uses_configured_project_root() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let root = tempfile::tempdir().unwrap().keep();
    set_project_root(&app, &cookie, &root).await;

    let name = format!("fresh-{}", Uuid::new_v4());
    let (status, body) = create_new_project(&app, &cookie, &name).await;
    assert_eq!(status, StatusCode::CREATED, "body: {body}");

    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let expected = root.join(&name).canonicalize().unwrap();
    assert_eq!(v["path"].as_str().unwrap(), expected.to_string_lossy());
    assert!(tokio::fs::metadata(&expected).await.unwrap().is_dir());
}

#[tokio::test]
async fn create_new_project_rejects_unsafe_names() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    for (name, label) in [
        ("", "empty"),
        ("   ", "blank"),
        ("a/b", "slash"),
        ("a\\b", "backslash"),
        ("..", "parent"),
        (".", "current dir"),
        (".git", "protected git dir"),
        (".devinorium-attachments", "protected attachments dir"),
        ("a\nb", "newline"),
        ("a\tb", "tab"),
    ] {
        let (status, body) = create_new_project(&app, &cookie, name).await;
        assert_eq!(
            status,
            StatusCode::BAD_REQUEST,
            "{label} should be rejected: {body}"
        );
    }
}

#[tokio::test]
async fn create_new_project_conflict_on_duplicate() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let name = format!("fresh-{}", Uuid::new_v4());
    let (status, body) = create_new_project(&app, &cookie, &name).await;
    assert_eq!(status, StatusCode::CREATED, "body: {body}");

    let (status, _body) = create_new_project(&app, &cookie, &name).await;
    assert_eq!(status, StatusCode::CONFLICT);
}

#[tokio::test]
async fn create_new_project_rejects_existing_file() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let root = tempfile::tempdir().unwrap().keep();
    set_project_root(&app, &cookie, &root).await;

    let name = format!("fresh-{}", Uuid::new_v4());
    tokio::fs::write(root.join(&name), b"nope").await.unwrap();

    let (status, body) = create_new_project(&app, &cookie, &name).await;
    assert_eq!(status, StatusCode::BAD_REQUEST, "body: {body}");
}

#[tokio::test]
async fn create_new_project_adds_existing_folder() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let root = tempfile::tempdir().unwrap().keep();
    set_project_root(&app, &cookie, &root).await;

    let name = format!("fresh-{}", Uuid::new_v4());
    tokio::fs::create_dir_all(root.join(&name)).await.unwrap();

    let (status, body) = create_new_project(&app, &cookie, &name).await;
    assert_eq!(status, StatusCode::CREATED, "body: {body}");
}

#[tokio::test]
async fn create_new_project_rejects_symlink_escaping_root() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let root = tempfile::tempdir().unwrap().keep();
    let outside = tempfile::tempdir().unwrap().keep();
    set_project_root(&app, &cookie, &root).await;

    let name = format!("fresh-{}", Uuid::new_v4());
    std::os::unix::fs::symlink(&outside, root.join(&name)).unwrap();

    let (status, body) = create_new_project(&app, &cookie, &name).await;
    assert_eq!(status, StatusCode::BAD_REQUEST, "body: {body}");
}

#[tokio::test]
async fn create_new_project_non_owner_uses_owner_root() {
    let (app, _db) = make_app().await;
    let owner_cookie = login(&app).await;

    let root = tempfile::tempdir().unwrap().keep();
    set_project_root(&app, &owner_cookie, &root).await;

    create_user(&app, &owner_cookie, "member", "supersecret123").await;
    let member_cookie = login_as(&app, "member", "supersecret123").await;

    // Like POST /api/projects, folder creation is open to every user; the
    // folder lands under the owner's configured project root.
    let name = format!("fresh-{}", Uuid::new_v4());
    let (status, body) = create_new_project(&app, &member_cookie, &name).await;
    assert_eq!(status, StatusCode::CREATED, "body: {body}");

    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let expected = root.join(&name).canonicalize().unwrap();
    assert_eq!(v["path"].as_str().unwrap(), expected.to_string_lossy());
    assert!(tokio::fs::metadata(&expected).await.unwrap().is_dir());
}

#[tokio::test]
async fn worktree_root_controls_auto_worktree_location() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let root = tmp.path().join("wt-root");
    set_worktree_root(&app, &cookie, &root).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"title":"wt","env_mode":"worktree"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let tid = serde_json::from_str::<serde_json::Value>(&body).unwrap()["id"]
        .as_str()
        .unwrap()
        .to_string();

    send_prompt(&app, &cookie, &tid, "hello").await;

    let thread = get_thread_json(&app, &cookie, &tid).await;
    let wt_path = thread["worktree_path"].as_str().unwrap();
    let managed_root = root.canonicalize().unwrap().join(".repo-worktrees");
    assert!(
        std::path::Path::new(wt_path).starts_with(&managed_root),
        "worktree should be under {}: {wt_path}",
        managed_root.display()
    );
    assert!(std::path::Path::new(wt_path).exists());
    // Nothing leaked next to the repo.
    assert!(!tmp.path().join(".repo-worktrees").exists());
}

#[tokio::test]
async fn worktree_root_inside_repo_fails_worktree_setup() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    // A root inside the repository would nest managed worktrees in the
    // working tree, so worktree setup must refuse it.
    set_worktree_root(&app, &cookie, &repo.join("nested")).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"title":"wt","env_mode":"worktree"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let tid = serde_json::from_str::<serde_json::Value>(&body).unwrap()["id"]
        .as_str()
        .unwrap()
        .to_string();

    let boundary = "----testboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\nhi\r\n--{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::INTERNAL_SERVER_ERROR);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("worktree setup failed"), "body: {body}");
    assert_eq!(db.count_messages(&tid).await.unwrap(), 0);
}

#[tokio::test]
#[cfg(unix)]
async fn thread_delete_does_not_sweep_through_symlinked_managed_root() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let root = tmp.path().join("wt-root");
    set_worktree_root(&app, &cookie, &root).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"title":"wt","env_mode":"worktree"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let tid = serde_json::from_str::<serde_json::Value>(&body).unwrap()["id"]
        .as_str()
        .unwrap()
        .to_string();
    send_prompt(&app, &cookie, &tid, "hello").await;

    let thread = get_thread_json(&app, &cookie, &tid).await;
    let branch = thread["branch"].as_str().unwrap();
    let sanitized = branch.replace('/', "-");

    // Replace the managed root with a symlink to a victim directory that
    // holds a directory spelled like the thread's worktree. The cleanup
    // sweep must not follow the link and delete it.
    let managed = root.canonicalize().unwrap().join(".repo-worktrees");
    let victim = tmp.path().join("victim");
    let planted = victim.join(&sanitized);
    std::fs::create_dir_all(&planted).unwrap();
    std::fs::write(planted.join("keep.txt"), b"keep").unwrap();
    std::fs::remove_dir_all(&managed).unwrap();
    std::os::unix::fs::symlink(&victim, &managed).unwrap();

    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            &format!("/api/threads/{tid}"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    assert!(
        planted.join("keep.txt").exists(),
        "sweep followed the symlinked managed root"
    );
    assert!(
        managed.is_symlink(),
        "managed root link should be untouched"
    );
}

fn write_fake_glab_with_branch_merge_requests(dir: &std::path::Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("glab");
    let script = r#"#!/bin/sh
set -e
if [ "$1" = "api" ]; then
  path="$2"
  case "$path" in
    *"merge_requests?source_branch=feature%2Fbranch"*"state=opened"*)
      printf '[{"iid":12,"title":"Add feature","state":"opened","source_branch":"feature/branch","target_branch":"main","web_url":"https://gitlab.example.com/group/project/-/merge_requests/12","draft":false}]\n'
      exit 0
      ;;
    *"merge_requests?source_branch=empty"*"state=opened"*)
      printf '[]\n'
      exit 0
      ;;
  esac
  printf '{"host":"%s","path":"%s"}\n' "$3" "$path"
  exit 0
fi
echo "unknown glab command: $*" >&2
exit 1
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

async fn make_gitlab_project(app: &Router, cookie: &str, repo: &std::path::Path) -> i64 {
    let mut remote = std::process::Command::new("git");
    remote
        .args([
            "remote",
            "add",
            "origin",
            "git@gitlab.example.com:group/project.git",
        ])
        .current_dir(repo);
    assert!(remote.output().unwrap().status.success());
    create_git_project(app, cookie, repo).await
}

#[tokio::test]
async fn git_merge_request_for_branch_returns_match() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_fake_glab_with_branch_merge_requests(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));
    let app = devinorium::build_app(state);

    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = make_gitlab_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/merge-request?branch=feature%2Fbranch"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["iid"], 12);
    assert_eq!(v["title"], "Add feature");
    assert_eq!(v["source_branch"], "feature/branch");
    assert_eq!(v["target_branch"], "main");
    assert_eq!(
        v["web_url"],
        "https://gitlab.example.com/group/project/-/merge_requests/12"
    );
}

#[tokio::test]
async fn git_merge_request_for_branch_returns_no_content_when_none() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_fake_glab_with_branch_merge_requests(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));
    let app = devinorium::build_app(state);

    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = make_gitlab_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/merge-request?branch=empty"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NO_CONTENT);
}

#[tokio::test]
async fn git_merge_request_for_branch_rejects_missing_branch() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/merge-request"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn git_merge_request_for_branch_404_when_glab_missing() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    // Force no glab binary so the lookup is deterministic regardless of what
    // is installed on the test machine.
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, None));
    let app = devinorium::build_app(state);

    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = make_gitlab_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/merge-request?branch=feature"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);
}

fn write_fake_glab_with_merge_request_by_iid(dir: &std::path::Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("glab");
    let script = r#"#!/bin/sh
set -e
if [ "$1" = "api" ]; then
  path="$2"
  case "$path" in
    *"merge_requests/7"*)
      printf '{"iid":7,"title":"By IID","state":"merged","source_branch":"feature/branch","target_branch":"main","web_url":"https://gitlab.example.com/group/project/-/merge_requests/7","draft":false}\n'
      exit 0
      ;;
  esac
  printf '{"host":"%s","path":"%s"}\n' "$3" "$path"
  exit 0
fi
echo "unknown glab command: $*" >&2
exit 1
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

#[tokio::test]
async fn git_merge_request_for_iid_returns_match() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_fake_glab_with_merge_request_by_iid(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));
    let app = devinorium::build_app(state);

    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = make_gitlab_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/merge-request?iid=7"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["iid"], 7);
    assert_eq!(v["title"], "By IID");
    assert_eq!(v["state"], "merged");
}

#[tokio::test]
async fn git_merge_request_for_iid_rejects_invalid_iid() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = make_gitlab_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/merge-request?iid=0"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn git_merge_request_requires_branch_or_iid() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = make_gitlab_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/merge-request"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

fn write_fake_glab_with_remote_lists(dir: &std::path::Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("glab");
    let script = r#"#!/bin/sh
set -e
if [ "$1" = "api" ]; then
  path="$2"
  case "$path" in
    *"merge_requests?state=opened"*)
      printf '[{"iid":12,"title":"Add feature","state":"opened","source_branch":"feature/branch","target_branch":"main","web_url":"https://gitlab.example.com/group/project/-/merge_requests/12","draft":false},{"iid":9,"title":"Draft: WIP","state":"opened","source_branch":"wip","target_branch":"main","web_url":"https://gitlab.example.com/group/project/-/merge_requests/9","draft":true}]\n'
      exit 0
      ;;
    *"issues?state=opened"*)
      printf '[{"iid":5,"title":"Something broke","state":"opened","web_url":"https://gitlab.example.com/group/project/-/issues/5","labels":["bug","backend"]}]\n'
      exit 0
      ;;
  esac
  printf '{"host":"%s","path":"%s"}\n' "$3" "$path"
  exit 0
fi
echo "unknown glab command: $*" >&2
exit 1
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

#[tokio::test]
async fn git_remote_returns_gitlab_remote() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = make_gitlab_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/remote"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["provider"], "gitlab");
    assert_eq!(v["hostname"], "gitlab.example.com");
    assert_eq!(v["project_path"], "group/project");
    assert_eq!(v["web_url"], "https://gitlab.example.com/group/project");
}

#[tokio::test]
async fn git_remote_404_when_no_remote_configured() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/remote"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn git_merge_requests_lists_open_merge_requests() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_fake_glab_with_remote_lists(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));
    let app = devinorium::build_app(state);

    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = make_gitlab_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/merge-requests"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let list = serde_json::from_str::<Vec<serde_json::Value>>(&body).unwrap();
    assert_eq!(list.len(), 2);
    assert_eq!(list[0]["iid"], 12);
    assert_eq!(list[0]["title"], "Add feature");
    assert_eq!(list[0]["source_branch"], "feature/branch");
    assert_eq!(list[1]["iid"], 9);
    assert_eq!(list[1]["draft"], true);
}

#[tokio::test]
async fn git_issues_lists_open_issues() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let glab = write_fake_glab_with_remote_lists(&home);
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, Some(glab)));
    let app = devinorium::build_app(state);

    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = make_gitlab_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/issues"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let list = serde_json::from_str::<Vec<serde_json::Value>>(&body).unwrap();
    assert_eq!(list.len(), 1);
    assert_eq!(list[0]["iid"], 5);
    assert_eq!(list[0]["title"], "Something broke");
    assert_eq!(
        list[0]["web_url"],
        "https://gitlab.example.com/group/project/-/issues/5"
    );
    assert_eq!(list[0]["labels"], serde_json::json!(["bug", "backend"]));
}

#[tokio::test]
async fn git_merge_requests_404_when_glab_missing() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    state.git_remote = Arc::new(GitRemoteService::with_glab_bin(home, None));
    let app = devinorium::build_app(state);

    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = make_gitlab_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/merge-requests"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn thread_link_merge_request_validates_and_persists() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = make_gitlab_project(&app, &cookie, &repo).await;
    let tid = make_thread(&app, &cookie, pid, "link test").await;

    let url = "https://gitlab.example.com/group/project/-/merge_requests/12";
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            &format!(r#"{{"linked_mr":"{url}"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let linked = &v["thread"]["linked_mr"];
    assert_eq!(linked["hostname"], "gitlab.example.com");
    assert_eq!(linked["project_path"], "group/project");
    assert_eq!(linked["iid"], 12);
    assert_eq!(linked["web_url"], url);

    // Unlinking clears the stored link.
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            r#"{"linked_mr":null}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert!(v["thread"]["linked_mr"].is_null());
}

#[tokio::test]
async fn thread_link_merge_request_rejects_mismatched_remote() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = make_gitlab_project(&app, &cookie, &repo).await;
    let tid = make_thread(&app, &cookie, pid, "mismatch test").await;

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            r#"{"linked_mr":"https://gitlab.example.com/other/project/-/merge_requests/1"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn thread_link_merge_request_rejects_malformed_url() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = make_gitlab_project(&app, &cookie, &repo).await;
    let tid = make_thread(&app, &cookie, pid, "bad url").await;

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            r#"{"linked_mr":"not-a-url"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn thread_link_merge_request_empty_string_clears() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = make_gitlab_project(&app, &cookie, &repo).await;
    let tid = make_thread(&app, &cookie, pid, "clear test").await;

    let url = "https://gitlab.example.com/group/project/-/merge_requests/1";
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            &format!(r#"{{"linked_mr":"{url}"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            r#"{"linked_mr":""}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert!(v["thread"]["linked_mr"].is_null());
}

#[tokio::test]
async fn thread_link_merge_request_is_case_and_percent_agnostic() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = make_gitlab_project(&app, &cookie, &repo).await;
    let tid = make_thread(&app, &cookie, pid, "case test").await;

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            r#"{"linked_mr":"https://GITLAB.EXAMPLE.COM/group%2Fproject/-/merge_requests/5"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let linked = &v["thread"]["linked_mr"];
    assert_eq!(linked["hostname"], "gitlab.example.com");
    assert_eq!(linked["project_path"], "group/project");
    assert_eq!(linked["iid"], 5);
}

#[tokio::test]
async fn thread_send_auto_links_merge_request_for_project_remote() {
    let (app, _db) =
        make_app_with_provider(Arc::new(LinkingStubProvider) as Arc<dyn Provider>).await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = make_gitlab_project(&app, &cookie, &repo).await;
    let tid = make_thread(&app, &cookie, pid, "auto link").await;

    send_prompt(&app, &cookie, &tid, "make a merge request").await;

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let linked = &v["thread"]["linked_mr"];
    assert_eq!(linked["hostname"], "gitlab.example.com");
    assert_eq!(linked["project_path"], "group/project");
    assert_eq!(linked["iid"], 42);
    assert_eq!(
        linked["web_url"],
        "https://gitlab.example.com/group/project/-/merge_requests/42"
    );
}

#[tokio::test]
async fn thread_send_stream_emits_linked_mr_thread_update() {
    let (app, _db) =
        make_app_with_provider(Arc::new(LinkingStubProvider) as Arc<dyn Provider>).await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = make_gitlab_project(&app, &cookie, &repo).await;
    let tid = make_thread(&app, &cookie, pid, "auto link stream").await;

    let boundary = "----linkstreamboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\nmake a merge request\r\n--{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    assert_eq!(
        resp.headers()
            .get("content-type")
            .unwrap()
            .to_str()
            .unwrap(),
        "text/event-stream"
    );

    let bytes = to_bytes(resp.into_body(), 10_000).await.unwrap();
    let text = String::from_utf8_lossy(&bytes);

    let update_block = text
        .split("\n\n")
        .find(|b| b.contains("event: thread_update") && b.contains("linked_mr"))
        .expect("thread_update with linked_mr should be emitted");
    let data = update_block
        .lines()
        .find(|l| l.starts_with("data: "))
        .expect("data line")
        .strip_prefix("data: ")
        .unwrap();
    let v: serde_json::Value = serde_json::from_str(data).unwrap();
    let linked = &v["linked_mr"];
    assert_eq!(linked["hostname"], "gitlab.example.com");
    assert_eq!(linked["project_path"], "group/project");
    assert_eq!(linked["iid"], 42);
    assert_eq!(
        linked["web_url"],
        "https://gitlab.example.com/group/project/-/merge_requests/42"
    );
    assert!(v["updated_at"].as_str().is_some_and(|s| !s.is_empty()));
}

#[tokio::test]
async fn thread_send_does_not_auto_link_mismatched_remote() {
    let (app, _db) =
        make_app_with_provider(Arc::new(LinkingStubProvider) as Arc<dyn Provider>).await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let mut remote = std::process::Command::new("git");
    remote
        .args([
            "remote",
            "add",
            "origin",
            "git@gitlab.example.com:other/project.git",
        ])
        .current_dir(&repo);
    assert!(remote.output().unwrap().status.success());
    let pid = create_git_project(&app, &cookie, &repo).await;
    let tid = make_thread(&app, &cookie, pid, "no auto link").await;

    send_prompt(&app, &cookie, &tid, "make a merge request").await;

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert!(v["thread"]["linked_mr"].is_null());
}

#[tokio::test]
async fn create_thread_ignores_unsupported_linked_mr() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = make_gitlab_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(
                r#"{{"project_id":{pid},"title":"ignored","linked_mr":"https://gitlab.example.com/group/project/-/merge_requests/1"}}"#
            ),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert!(v["thread"]["linked_mr"].is_null());
}

/// A stub provider that emits a `<proposed_plan>` block in its reply.
struct PlanStubProvider;

#[async_trait]
impl Provider for PlanStubProvider {
    fn id(&self) -> &str {
        "plan-stub"
    }
    fn name(&self) -> &str {
        "Plan Stub"
    }
    async fn list_models(&self) -> anyhow::Result<Vec<ModelInfo>> {
        Ok(vec![ModelInfo {
            id: "plan-stub-1".into(),
            label: "Plan Stub One".into(),
            cost_tier: "free".into(),
            family: "stub".into(),
            cost_summary: "Free".into(),
            max_context_tokens: 200_000,
            max_output_tokens: 32_000,
            is_new: false,
            is_beta: false,
            default_reasoning_effort: None,
            supported_reasoning_efforts: vec![],
        }])
    }
    async fn start(&self, req: StartRequest) -> anyhow::Result<StartResponse> {
        let text = r#"<update_plan explanation="Build the thing"><step status="completed">A</step><step status="in_progress">B</step></update_plan>"#;
        let parts = vec![MessagePart::text(text)];
        if let Some(cb) = &req.options.part_callback {
            for part in &parts {
                cb(PartEvent::New(part.clone()));
            }
        }
        Ok(StartResponse {
            session_id: "plan-stub-session".into(),
            reply: text.into(),
            thinking: "".into(),
            parts,
            title: "Plan Thread".into(),
            usage: None,
        })
    }
    async fn send(&self, req: SendRequest) -> anyhow::Result<SendResponse> {
        let text = r#"<update_plan explanation="Build the thing"><step status="completed">A</step><step status="in_progress">B</step></update_plan>"#;
        let parts = vec![MessagePart::text(text)];
        if let Some(cb) = &req.options.part_callback {
            for part in &parts {
                cb(PartEvent::New(part.clone()));
            }
        }
        Ok(SendResponse {
            reply: text.into(),
            thinking: "".into(),
            parts,
            usage: None,
        })
    }
    async fn health_check(&self) -> anyhow::Result<()> {
        Ok(())
    }
}

async fn make_app_with_provider(provider: Arc<dyn Provider>) -> (Router, db::Db) {
    let (mut state, db) = app_state().await;
    state.provider = provider;
    let router = devinorium::build_app(state);
    (router, db)
}

#[tokio::test]
async fn thread_plan_endpoint_returns_latest_plan() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "Plan test").await;
    db.upsert_latest_plan(
        &tid,
        None,
        &Plan::new(
            Some("Build the thing".into()),
            vec![
                PlanStep::new("Step one", devinorium::plan::PlanStepStatus::Completed),
                PlanStep::new("Step two", devinorium::plan::PlanStepStatus::Pending),
            ],
        ),
    )
    .await
    .unwrap();

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/plan"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let body = body_str(resp.into_body()).await;
    assert!(body.contains(r#""explanation":"Build the thing""#));
    assert!(body.contains(r#""step":"Step one""#));
    assert!(body.contains(r#""status":"completed""#));
    assert!(body.contains(r#""status":"pending""#));
}

#[tokio::test]
async fn thread_get_one_includes_plan() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "Plan detail").await;
    db.upsert_latest_plan(
        &tid,
        None,
        &Plan::new(
            None,
            vec![PlanStep::new(
                "Only step",
                devinorium::plan::PlanStepStatus::InProgress,
            )],
        ),
    )
    .await
    .unwrap();

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let body = body_str(resp.into_body()).await;
    assert!(body.contains(r#""step":"Only step""#));
    assert!(body.contains(r#""status":"in_progress""#));
}

#[tokio::test]
async fn thread_send_stream_emits_plan_update_and_persists_plan() {
    let (app, db) = make_app_with_provider(Arc::new(PlanStubProvider)).await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "Plan stream").await;

    let boundary = "test-boundary";
    let payload = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\nhello\r\n--{boundary}\r\nContent-Disposition: form-data; name=\"mode\"\r\n\r\ncode\r\n--{boundary}\r\nContent-Disposition: form-data; name=\"model\"\r\n\r\nplan-stub-1\r\n--{boundary}--\r\n"
    );
    let req = Request::builder()
        .method("POST")
        .uri(format!("/api/threads/{tid}/send/stream"))
        .header(header::HOST, "localhost")
        .header(header::ORIGIN, "http://localhost")
        .header("cookie", &cookie)
        .header(
            "content-type",
            format!("multipart/form-data; boundary={boundary}"),
        )
        .body(Body::from(payload))
        .unwrap();
    let resp = app.clone().oneshot(req).await.unwrap();
    let status = resp.status();
    let body = body_str(resp.into_body()).await;
    assert_eq!(status, StatusCode::OK, "body: {body}");
    assert!(body.contains(r#"event: plan_update"#), "body: {body}");
    assert!(
        body.contains(r#""explanation":"Build the thing""#),
        "body: {body}"
    );
    assert!(body.contains(r#""step":"A""#), "body: {body}");
    assert!(body.contains(r#""step":"B""#), "body: {body}");

    // The drained stream already closed after persistence completed.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/plan"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let persisted = body_str(resp.into_body()).await;
    assert!(
        persisted.contains(r#""status":"completed""#),
        "persisted: {persisted}"
    );
    assert!(
        persisted.contains(r#""status":"in_progress""#),
        "persisted: {persisted}"
    );

    // The SSE stream and persisted message should not contain raw plan XML.
    assert!(
        !body.contains("<update_plan>"),
        "stream contained raw XML: {body}"
    );
    assert!(
        !body.contains("<proposed_plan>"),
        "stream contained raw XML: {body}"
    );

    let msgs = db.list_messages(&tid).await.unwrap();
    let assistant = msgs.iter().find(|m| m.role == "assistant").unwrap();
    assert_eq!(assistant.content, "");
    assert!(
        !assistant
            .parts
            .as_deref()
            .unwrap_or("")
            .contains("<update_plan>"),
        "parts contained raw XML: {:?}",
        assistant.parts
    );
}

use futures_util::{SinkExt, StreamExt};
use tokio_tungstenite::tungstenite::protocol::Message;

async fn spawn_router(app: Router) -> (u16, tokio::sync::oneshot::Sender<()>) {
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let port = listener.local_addr().unwrap().port();
    let (tx, rx) = tokio::sync::oneshot::channel();
    let shutdown = async move {
        let _ = rx.await;
    };
    let server = axum::serve(
        listener,
        app.into_make_service_with_connect_info::<std::net::SocketAddr>(),
    )
    .with_graceful_shutdown(shutdown);
    tokio::spawn(async move { server.await });
    (port, tx)
}

fn websocket_request(
    uri: &str,
    port: u16,
    origin: Option<&str>,
    cookie: Option<&str>,
    authorization: Option<&str>,
) -> Request<()> {
    let ws_key = tokio_tungstenite::tungstenite::handshake::client::generate_key();
    let mut request = Request::builder()
        .uri(uri)
        .header("Host", format!("127.0.0.1:{port}"))
        .header("Connection", "Upgrade")
        .header("Upgrade", "websocket")
        .header("Sec-WebSocket-Version", "13")
        .header("Sec-WebSocket-Key", ws_key);
    if let Some(origin) = origin {
        request = request.header("Origin", origin);
    }
    if let Some(cookie) = cookie {
        request = request.header("Cookie", cookie);
    }
    if let Some(authorization) = authorization {
        request = request.header("Authorization", authorization);
    }
    request.body(()).unwrap()
}

async fn next_browser_state(
    ws: &mut tokio_tungstenite::WebSocketStream<
        tokio_tungstenite::MaybeTlsStream<tokio::net::TcpStream>,
    >,
) -> serde_json::Value {
    tokio::time::timeout(std::time::Duration::from_secs(3), async {
        loop {
            match ws.next().await {
                Some(Ok(Message::Text(text))) => {
                    let value: serde_json::Value = serde_json::from_str(&text).unwrap();
                    if value["type"] == "state" {
                        break value;
                    }
                }
                Some(Ok(Message::Ping(_))) => continue,
                other => panic!("browser websocket failed: {other:?}"),
            }
        }
    })
    .await
    .expect("browser websocket emits a state")
}

#[tokio::test]
async fn browser_ws_syncs_tab_state_and_commands() {
    let (state, _db) = app_state().await;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;
    let project_id = create_project(&app, &cookie).await;
    let thread_id = make_thread(&app, &cookie, project_id, "browser").await;
    let (port, shutdown) = spawn_router(app).await;
    let origin = format!("http://127.0.0.1:{port}");

    let viewer_url = format!("ws://127.0.0.1:{port}/api/threads/{thread_id}/browser/ws");
    let viewer_req = websocket_request(&viewer_url, port, Some(&origin), Some(&cookie), None);
    let (mut viewer, _) = tokio_tungstenite::connect_async(viewer_req)
        .await
        .expect("browser websocket connects");

    let initial = next_browser_state(&mut viewer).await;
    assert_eq!(initial["browser"]["tabs"].as_array().unwrap().len(), 0);
    assert!(initial["browser"]["active_tab_id"].is_null());

    viewer
        .send(Message::Text(
            r#"{"action":"open_tab","url":"https://example.com"}"#.into(),
        ))
        .await
        .unwrap();
    let opened = next_browser_state(&mut viewer).await;
    let tab_id = opened["browser"]["tabs"][0]["id"]
        .as_str()
        .unwrap()
        .to_string();
    assert_eq!(opened["browser"]["tabs"][0]["url"], "https://example.com/");
    assert_eq!(opened["browser"]["active_tab_id"], tab_id);

    viewer
        .send(Message::Text(
            serde_json::json!({
                "action": "metadata",
                "tab_id": tab_id,
                "title": "Example",
                "can_go_back": true,
                "loading": false
            })
            .to_string(),
        ))
        .await
        .unwrap();
    let metadata = next_browser_state(&mut viewer).await;
    assert_eq!(metadata["browser"]["tabs"][0]["title"], "Example");
    assert_eq!(metadata["browser"]["tabs"][0]["can_go_back"], true);
    assert_eq!(metadata["browser"]["tabs"][0]["loading"], false);

    viewer
        .send(Message::Text(
            serde_json::json!({"action":"close_tab","tab_id":tab_id}).to_string(),
        ))
        .await
        .unwrap();
    let closed = next_browser_state(&mut viewer).await;
    assert_eq!(closed["browser"]["tabs"].as_array().unwrap().len(), 0);
    assert!(closed["browser"]["active_tab_id"].is_null());

    let _ = shutdown.send(());
}

fn session_cookie(resp: &reqwest::Response) -> String {
    let cookie = resp
        .headers()
        .get_all(axum::http::header::SET_COOKIE)
        .iter()
        .find_map(|h| {
            let s = h.to_str().ok()?;
            s.split(';').next().map(str::trim)
        })
        .unwrap();
    cookie.to_string()
}

#[tokio::test]
async fn terminal_create_kill_and_ws_round_trip() {
    // Pin a bare POSIX shell: fancier shells (e.g. fish) run terminal feature
    // negotiation at startup, which delays the prompt and can swallow early
    // input — same reason terminal_pwd_shows pins SHELL.
    std::env::set_var("SHELL", "/bin/sh");
    let (app, _db) = make_app().await;
    let (port, shutdown) = spawn_router(app).await;
    let base = format!("http://127.0.0.1:{port}");
    let origin = base.clone();
    let client = reqwest::Client::new();

    // Login as owner.
    let login = client
        .post(format!("{base}/api/auth/login"))
        .header(axum::http::header::ORIGIN, &origin)
        .json(&serde_json::json!({
            "username": "owner",
            "password": "supersecret123",
        }))
        .send()
        .await
        .unwrap();
    assert!(login.status().is_success());
    let cookie = session_cookie(&login);

    // Create a project.
    let project: serde_json::Value = client
        .post(format!("{base}/api/projects"))
        .header(axum::http::header::ORIGIN, &origin)
        .header(axum::http::header::COOKIE, &cookie)
        .json(&serde_json::json!({
            "name": "term project",
            "path": "term",
        }))
        .send()
        .await
        .unwrap()
        .json()
        .await
        .unwrap();
    let pid = project["id"].as_i64().unwrap();

    // Create a thread.
    let thread: serde_json::Value = client
        .post(format!("{base}/api/threads"))
        .header(axum::http::header::ORIGIN, &origin)
        .header(axum::http::header::COOKIE, &cookie)
        .json(&serde_json::json!({"project_id": pid}))
        .send()
        .await
        .unwrap()
        .json()
        .await
        .unwrap();
    let tid = thread["id"].as_str().unwrap().to_string();

    // Spawn a terminal session for a round-trip echo test.
    let term: serde_json::Value = client
        .post(format!("{base}/api/terminal/sessions"))
        .header(axum::http::header::ORIGIN, &origin)
        .header(axum::http::header::COOKIE, &cookie)
        .json(&serde_json::json!({"thread_id": tid}))
        .send()
        .await
        .unwrap()
        .json()
        .await
        .unwrap();
    let terminal_id = term["id"].as_str().unwrap().to_string();

    // Connect to the WebSocket endpoint.
    let ws_url = format!("ws://127.0.0.1:{port}/api/terminal/sessions/{terminal_id}/ws");
    let host = format!("127.0.0.1:{port}");
    let ws_key = tokio_tungstenite::tungstenite::handshake::client::generate_key();
    let req = Request::builder()
        .uri(&ws_url)
        .header("Host", &host)
        .header("Connection", "Upgrade")
        .header("Upgrade", "websocket")
        .header("Sec-WebSocket-Version", "13")
        .header("Sec-WebSocket-Key", &ws_key)
        .header("Cookie", &cookie)
        .header("Origin", &origin)
        .body(())
        .unwrap();
    let (mut ws, _resp) = tokio_tungstenite::connect_async(req).await.unwrap();

    // Send a resize, then some input that the shell echoes back.
    let _ = ws
        .send(Message::Text(
            r#"{"type":"resize","cols":120,"rows":30}"#.to_string(),
        ))
        .await;
    // Shells that negotiate terminal features at startup can eat input
    // written before their line editor is ready, so keep resending until the
    // echo shows up.
    let mut saw_ping = false;
    let deadline = tokio::time::Instant::now() + tokio::time::Duration::from_secs(10);
    let mut resend_at = tokio::time::Instant::now();
    while tokio::time::Instant::now() < deadline && !saw_ping {
        if tokio::time::Instant::now() >= resend_at {
            let _ = ws
                .send(Message::Text(
                    r#"{"type":"input","data":"ping"}"#.to_string(),
                ))
                .await;
            resend_at = tokio::time::Instant::now() + tokio::time::Duration::from_millis(500);
        }
        match tokio::time::timeout(tokio::time::Duration::from_millis(100), ws.next()).await {
            Ok(Some(Ok(Message::Binary(bytes)))) => {
                let text = String::from_utf8_lossy(&bytes);
                if text.contains("ping") {
                    saw_ping = true;
                    break;
                }
            }
            Ok(Some(Ok(_))) => {}
            Ok(Some(Err(_))) => break,
            Ok(None) => break,
            Err(_) => {}
        }
    }
    assert!(saw_ping, "expected 'ping' echoed by the shell");

    // Kill the terminal via the API.
    let kill = client
        .delete(format!("{base}/api/terminal/sessions/{terminal_id}"))
        .header(axum::http::header::ORIGIN, &origin)
        .header(axum::http::header::COOKIE, &cookie)
        .send()
        .await
        .unwrap();
    assert!(kill.status().is_success());

    // The WebSocket should eventually receive the exited event.
    let mut saw_exited = false;
    let deadline = tokio::time::Instant::now() + tokio::time::Duration::from_secs(5);
    while tokio::time::Instant::now() < deadline {
        match tokio::time::timeout(tokio::time::Duration::from_millis(100), ws.next()).await {
            Ok(Some(Ok(Message::Text(text)))) => {
                if text.contains("exited") {
                    saw_exited = true;
                    break;
                }
            }
            Ok(Some(Ok(_))) => {}
            Ok(Some(Err(_))) => break,
            Ok(None) => break,
            Err(_) => {}
        }
    }
    assert!(saw_exited, "expected exited event after kill");

    let _ = shutdown.send(());
}

#[tokio::test]
async fn terminal_create_without_thread_id_is_allowed() {
    let (app, _db) = make_app().await;
    let (port, shutdown) = spawn_router(app).await;
    let base = format!("http://127.0.0.1:{port}");
    let origin = base.clone();
    let client = reqwest::Client::new();

    let login = client
        .post(format!("{base}/api/auth/login"))
        .header(axum::http::header::ORIGIN, &origin)
        .json(&serde_json::json!({
            "username": "owner",
            "password": "supersecret123",
        }))
        .send()
        .await
        .unwrap();
    let cookie = session_cookie(&login);

    // A global terminal does not require a thread; missing, null, and empty
    // thread_id values are all accepted.
    for body in [
        serde_json::json!({}),
        serde_json::json!({"thread_id": null}),
        serde_json::json!({"thread_id": ""}),
    ] {
        let resp = client
            .post(format!("{base}/api/terminal/sessions"))
            .header(axum::http::header::ORIGIN, &origin)
            .header(axum::http::header::COOKIE, &cookie)
            .json(&body)
            .send()
            .await
            .unwrap();
        assert_eq!(resp.status(), reqwest::StatusCode::CREATED);
        let term: serde_json::Value = resp.json().await.unwrap();
        let terminal_id = term["id"].as_str().unwrap().to_string();
        assert!(!terminal_id.is_empty());

        let kill = client
            .delete(format!("{base}/api/terminal/sessions/{terminal_id}"))
            .header(axum::http::header::ORIGIN, &origin)
            .header(axum::http::header::COOKIE, &cookie)
            .send()
            .await
            .unwrap();
        assert!(kill.status().is_success());
    }

    let _ = shutdown.send(());
}

#[tokio::test]
async fn terminal_create_with_unknown_thread_id_is_rejected() {
    let (app, _db) = make_app().await;
    let (port, shutdown) = spawn_router(app).await;
    let base = format!("http://127.0.0.1:{port}");
    let origin = base.clone();
    let client = reqwest::Client::new();

    let login = client
        .post(format!("{base}/api/auth/login"))
        .header(axum::http::header::ORIGIN, &origin)
        .json(&serde_json::json!({
            "username": "owner",
            "password": "supersecret123",
        }))
        .send()
        .await
        .unwrap();
    let cookie = session_cookie(&login);

    let resp = client
        .post(format!("{base}/api/terminal/sessions"))
        .header(axum::http::header::ORIGIN, &origin)
        .header(axum::http::header::COOKIE, &cookie)
        .json(&serde_json::json!({"thread_id": "no-such-thread"}))
        .send()
        .await
        .unwrap();
    assert_eq!(resp.status(), reqwest::StatusCode::BAD_REQUEST);

    let _ = shutdown.send(());
}

/// Spawn a terminal for `tid`, run `pwd`, and report whether the shell's
/// output ever contained `want`.
async fn terminal_pwd_shows(port: u16, origin: &str, cookie: &str, tid: &str, want: &str) -> bool {
    // Pin a bare POSIX shell: fancier shells (e.g. fish) run terminal feature
    // negotiation at startup, which delays the prompt and can swallow early
    // input, making the cwd check depend on the host's $SHELL.
    std::env::set_var("SHELL", "/bin/sh");
    let client = reqwest::Client::new();
    let resp = client
        .post(format!("http://127.0.0.1:{port}/api/terminal/sessions"))
        .header(axum::http::header::ORIGIN, origin)
        .header(axum::http::header::COOKIE, cookie)
        .json(&serde_json::json!({"thread_id": tid}))
        .send()
        .await
        .unwrap();
    let status = resp.status();
    let term: serde_json::Value = resp.json().await.unwrap();
    assert_eq!(
        status,
        reqwest::StatusCode::CREATED,
        "terminal create failed: {term}"
    );
    let terminal_id = term["id"].as_str().unwrap().to_string();

    let ws_url = format!("ws://127.0.0.1:{port}/api/terminal/sessions/{terminal_id}/ws");
    let ws_key = tokio_tungstenite::tungstenite::handshake::client::generate_key();
    let req = Request::builder()
        .uri(&ws_url)
        .header("Host", format!("127.0.0.1:{port}"))
        .header("Connection", "Upgrade")
        .header("Upgrade", "websocket")
        .header("Sec-WebSocket-Version", "13")
        .header("Sec-WebSocket-Key", &ws_key)
        .header("Cookie", cookie)
        .header("Origin", origin)
        .body(())
        .unwrap();
    let (mut ws, _resp) = tokio_tungstenite::connect_async(req).await.unwrap();

    // Shells that negotiate terminal features at startup (e.g. fish) can eat
    // input written before their line editor is ready, so keep resending pwd
    // until its output shows up.
    let mut out = String::new();
    let deadline = tokio::time::Instant::now() + tokio::time::Duration::from_secs(10);
    let mut resend_at = tokio::time::Instant::now();
    while tokio::time::Instant::now() < deadline && !out.contains(want) {
        if tokio::time::Instant::now() >= resend_at {
            let _ = ws
                .send(Message::Text(
                    r#"{"type":"input","data":"pwd\n"}"#.to_string(),
                ))
                .await;
            resend_at = tokio::time::Instant::now() + tokio::time::Duration::from_millis(500);
        }
        match tokio::time::timeout(tokio::time::Duration::from_millis(200), ws.next()).await {
            Ok(Some(Ok(Message::Binary(bytes)))) => {
                out.push_str(&String::from_utf8_lossy(&bytes));
            }
            Ok(Some(Ok(_))) => {}
            Ok(Some(Err(_))) | Ok(None) => break,
            Err(_) => {}
        }
    }
    let found = out.contains(want);

    let kill = client
        .delete(format!(
            "http://127.0.0.1:{port}/api/terminal/sessions/{terminal_id}"
        ))
        .header(axum::http::header::ORIGIN, origin)
        .header(axum::http::header::COOKIE, cookie)
        .send()
        .await
        .unwrap();
    assert!(kill.status().is_success());

    found
}

#[tokio::test]
async fn terminal_shell_starts_in_thread_working_dir() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    // init before creating the project so the repo_status cache does not
    // memorise is_repo=false for the project path.
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;
    let path = repo.to_string_lossy().to_string();

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"title":"plain"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let tid = serde_json::from_str::<serde_json::Value>(&body_str(resp.into_body()).await).unwrap()
        ["id"]
        .as_str()
        .unwrap()
        .to_string();

    let (port, shutdown) = spawn_router(app.clone()).await;
    let origin = format!("http://127.0.0.1:{port}");

    let project_dir = std::fs::canonicalize(&path).unwrap();
    assert!(
        terminal_pwd_shows(port, &origin, &cookie, &tid, &project_dir.to_string_lossy()).await,
        "expected shell in {}",
        project_dir.display()
    );

    // A worktree in the same repo must resolve to the worktree, not the
    // project root. The same thread is switched in place so creating a second
    // empty thread cannot delete it first.
    let wt_path = format!("{path}-wt");
    let out = std::process::Command::new("git")
        .current_dir(&path)
        .args(["worktree", "add", "-b", "wt-branch", &wt_path, "HEAD"])
        .output()
        .expect("git worktree add");
    assert!(out.status.success(), "{out:?}");
    patch_thread_git(&app, &cookie, &tid, std::path::Path::new(&wt_path)).await;

    let wt_dir = std::fs::canonicalize(&wt_path).unwrap();
    assert!(
        terminal_pwd_shows(port, &origin, &cookie, &tid, &wt_dir.to_string_lossy()).await,
        "expected shell in {}",
        wt_dir.display()
    );

    let _ = shutdown.send(());
}

#[tokio::test]
async fn worktree_cleanup_settings_roundtrip_and_owner_guard() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/settings/worktree-cleanup", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let settings = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(settings["merge_grace_days"], 1);
    assert_eq!(settings["idle_days"], 10);
    assert_eq!(settings["disk_threshold_percent"], 90);
    assert_eq!(settings["disk_target_percent"], 80);

    let body = r#"{"merge_enabled":true,"merge_grace_days":2,"idle_enabled":true,"idle_days":14,"disk_enabled":true,"disk_threshold_percent":95,"disk_target_percent":85}"#;
    let resp = app
        .clone()
        .oneshot(authed(
            "PUT",
            "/api/settings/worktree-cleanup",
            &cookie,
            body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let invalid = r#"{"merge_enabled":true,"merge_grace_days":2,"idle_enabled":true,"idle_days":14,"disk_enabled":true,"disk_threshold_percent":80,"disk_target_percent":85}"#;
    let resp = app
        .clone()
        .oneshot(authed(
            "PUT",
            "/api/settings/worktree-cleanup",
            &cookie,
            invalid,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

    create_user(&app, &cookie, "member", "memberpass123").await;
    let member = login_as(&app, "member", "memberpass123").await;
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/settings/worktree-cleanup", &member, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::FORBIDDEN);
}

async fn managed_thread_worktree_fixture() -> (
    Router,
    String,
    tempfile::TempDir,
    std::path::PathBuf,
    String,
) {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;
    let tid = make_thread(&app, &cookie, pid, "cleanup-worktree").await;

    let root = tmp.path().join("worktree-root");
    std::fs::create_dir_all(&root).unwrap();
    let resp = app
        .clone()
        .oneshot(authed(
            "PUT",
            "/api/settings/worktree-root",
            &cookie,
            &format!(r#"{{"path":"{}"}}"#, root.display()),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let managed = root.join(".repo-worktrees");
    std::fs::create_dir_all(&managed).unwrap();
    let wt = managed.join("devinorium-abcdef12");
    git_add_worktree(&repo, &wt, "devinorium/abcdef12");
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            &format!(
                r#"{{"env_mode":"worktree","branch":"devinorium/abcdef12","worktree_path":"{}"}}"#,
                wt.display()
            ),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    (app, cookie, tmp, wt, tid)
}

#[tokio::test]
async fn delete_thread_worktree_endpoint_deletes_only_the_managed_copy() {
    let (app, cookie, tmp, wt, tid) = managed_thread_worktree_fixture().await;

    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            &format!("/api/threads/{tid}/worktree"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let thread = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(thread["worktree_state"], "deleted");
    assert!(thread["worktree_deleted_at"].is_string());

    assert!(!wt.exists());
    assert!(tmp.path().join("repo").exists());
    run_git_checked(
        &tmp.path().join("repo"),
        &["show-ref", "--verify", "refs/heads/devinorium/abcdef12"],
    );

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
}

#[tokio::test]
async fn delete_thread_worktree_endpoint_requires_force_for_dirty_changes() {
    let (app, cookie, _tmp, wt, tid) = managed_thread_worktree_fixture().await;
    std::fs::write(wt.join("dirty.txt"), "dirty").unwrap();

    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            &format!("/api/threads/{tid}/worktree"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CONFLICT);
    let body = body_str(resp.into_body()).await;
    let error = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(error["warning"], "dirty");
    assert!(wt.exists());

    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            &format!("/api/threads/{tid}/worktree?force=true"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    assert!(!wt.exists());
}

// ---- git clone ----

fn run_git_checked(cwd: &std::path::Path, args: &[&str]) {
    let home = std::env::temp_dir();
    let output = std::process::Command::new("git")
        .current_dir(cwd)
        .env("HOME", &home)
        .env("GIT_AUTHOR_NAME", "test")
        .env("GIT_AUTHOR_EMAIL", "test@test")
        .env("GIT_COMMITTER_NAME", "test")
        .env("GIT_COMMITTER_EMAIL", "test@test")
        .args(args)
        .output()
        .unwrap();
    if !output.status.success() {
        let stderr = String::from_utf8_lossy(&output.stderr);
        panic!("git failed: {stderr}");
    }
}

fn make_bare_repo(base: &std::path::Path) -> std::path::PathBuf {
    let source = base.join("source_repo");
    std::fs::create_dir_all(&source).unwrap();
    run_git_checked(&source, &["init"]);
    std::fs::write(source.join("README.md"), "# hello\n").unwrap();
    run_git_checked(&source, &["add", "README.md"]);
    run_git_checked(&source, &["commit", "-m", "init"]);
    let bare = base.join("source_repo.git");
    run_git_checked(
        base,
        &[
            "clone",
            "--bare",
            source.to_str().unwrap(),
            bare.to_str().unwrap(),
        ],
    );
    bare
}

async fn set_clone_root(app: &axum::Router, cookie: &str, path: &std::path::Path) {
    let body = serde_json::json!({"path": path.to_string_lossy()}).to_string();
    let resp = app
        .clone()
        .oneshot(authed("PUT", "/api/settings/clone-root", cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
}

#[tokio::test]
async fn clone_happy_path() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let root = tempfile::tempdir().unwrap().keep();
    set_clone_root(&app, &cookie, &root).await;

    let fixture = tempfile::tempdir().unwrap().keep();
    let bare = make_bare_repo(&fixture);
    let url = format!("file://{}", bare.to_string_lossy());

    let body = serde_json::json!({"url": url}).to_string();
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/clones", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);

    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let path = v["path"].as_str().unwrap();
    assert!(path.starts_with(root.to_string_lossy().as_ref()));

    let path = std::path::Path::new(path);
    assert!(tokio::fs::try_exists(path).await.unwrap());
    assert!(path.join(".git").exists() || path.join("HEAD").exists());

    // A project row was created for the cloned repository.
    let project = _db
        .get_project_by_path(1, &path.to_string_lossy())
        .await
        .unwrap();
    assert!(project.is_some());
    assert!(project.unwrap().name.contains("repo"));
}

#[tokio::test]
async fn clone_already_exists() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let root = tempfile::tempdir().unwrap().keep();
    set_clone_root(&app, &cookie, &root).await;

    let fixture = tempfile::tempdir().unwrap().keep();
    let bare = make_bare_repo(&fixture);
    let url = format!("file://{}", bare.to_string_lossy());

    let body = serde_json::json!({"url": url}).to_string();
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/clones", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);

    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/clones", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CONFLICT);
}

#[tokio::test]
async fn clone_defaults_to_home_root() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let root = get_clone_root_path(&app, &cookie).await;

    let fixture = tempfile::tempdir().unwrap().keep();
    let bare = make_bare_repo(&fixture);
    let url = format!("file://{}", bare.to_string_lossy());

    let body = serde_json::json!({"url": url}).to_string();
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/clones", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);

    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let path = v["path"].as_str().unwrap();
    assert!(
        path.starts_with(&root),
        "clone should land under the default home root: path={path} root={root}"
    );
}

#[tokio::test]
async fn clone_malformed_url() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let root = tempfile::tempdir().unwrap().keep();
    set_clone_root(&app, &cookie, &root).await;

    for url in ["", "not-a-url", "ftp://host/path/repo.git"] {
        let body = serde_json::json!({"url": url}).to_string();
        let resp = app
            .clone()
            .oneshot(authed("POST", "/api/clones", &cookie, &body))
            .await
            .unwrap();
        assert_eq!(
            resp.status(),
            StatusCode::BAD_REQUEST,
            "url should be rejected: {url}"
        );
    }
}

#[tokio::test]
async fn clone_no_owner() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let root = tempfile::tempdir().unwrap().keep();
    set_clone_root(&app, &cookie, &root).await;

    let body = r#"{"url":"https://gitlab.com/repo.git"}"#;
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/clones", &cookie, body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn clone_path_traversal() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let root = tempfile::tempdir().unwrap().keep();
    set_clone_root(&app, &cookie, &root).await;

    for url in [
        "https://gitlab.com/../owner/repo.git",
        "https://gitlab.com/owner/%2e%2e/repo.git",
    ] {
        let body = serde_json::json!({"url": url}).to_string();
        let resp = app
            .clone()
            .oneshot(authed("POST", "/api/clones", &cookie, &body))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::BAD_REQUEST, "{url}");
    }
}

#[tokio::test]
async fn clone_non_gitlab_host_fails_cleanly() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let root = tempfile::tempdir().unwrap().keep();
    set_clone_root(&app, &cookie, &root).await;

    let body = r#"{"url":"git://127.0.0.1:1/owner/repo.git"}"#;
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/clones", &cookie, body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_GATEWAY);
}

#[tokio::test]
async fn clone_assigns_group() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let root = tempfile::tempdir().unwrap().keep();
    set_clone_root(&app, &cookie, &root).await;

    let gid = create_project_group(&app, &cookie, "work").await;

    let fixture = tempfile::tempdir().unwrap().keep();
    let bare = make_bare_repo(&fixture);
    let url = format!("file://{}", bare.to_string_lossy());

    let body = serde_json::json!({"url": url, "group_id": gid}).to_string();
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/clones", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);

    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let path = v["path"].as_str().unwrap();

    let project = _db.get_project_by_path(1, path).await.unwrap().unwrap();
    assert_eq!(project.group_id, Some(gid));
}

#[tokio::test]
async fn clone_unknown_group_rejected() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let root = tempfile::tempdir().unwrap().keep();
    set_clone_root(&app, &cookie, &root).await;

    let body = r#"{"url":"https://gitlab.com/owner/repo.git","group_id":99999}"#;
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/clones", &cookie, body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn clone_foreign_group_rejected() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    create_user(&app, &cookie, "alice", "alicepass123").await;
    let alice_cookie = login_as(&app, "alice", "alicepass123").await;

    let root = tempfile::tempdir().unwrap().keep();
    set_clone_root(&app, &cookie, &root).await;

    // Alice cannot clone into a group owned by someone else.
    let gid = create_project_group(&app, &cookie, "owner-only").await;
    let body = format!(r#"{{"url":"https://gitlab.com/owner/repo.git","group_id":{gid}}}"#);
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/clones", &alice_cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn thread_messages_turn_windowed_pagination() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "paging").await;

    // Seed 20 messages: 10 user turns with one assistant reply each.
    seed_messages(&_db, &tid, 20, "msg").await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/messages?turn_limit=3"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let json: serde_json::Value = serde_json::from_str(&body).unwrap();
    let messages = json["messages"].as_array().unwrap();
    let has_more = json["has_more"].as_bool().unwrap();
    let before_cursor = json["before_cursor"].as_str();

    // 3 turns = 6 messages (user + assistant each), ordered by id ascending.
    assert_eq!(messages.len(), 6, "body: {body}");
    assert!(has_more);
    assert!(before_cursor.is_some());

    // Fetch the next older page using the cursor.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!(
                "/api/threads/{tid}/messages?turn_limit=3&before_cursor={}",
                before_cursor.unwrap()
            ),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let json: serde_json::Value = serde_json::from_str(&body).unwrap();
    let older = json["messages"].as_array().unwrap();
    assert_eq!(older.len(), 6, "body: {body}");

    // The new oldest ids should be lower than the previous page's oldest id.
    let first_oldest = messages.first().unwrap()["id"].as_i64().unwrap();
    let second_oldest = older.first().unwrap()["id"].as_i64().unwrap();
    assert!(second_oldest < first_oldest);
}

#[tokio::test]
async fn thread_messages_truncates_and_fetches_full_body() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "big").await;

    let big = "x".repeat(250_000);
    let mut conn = _db.pool().acquire().await.unwrap();
    sqlx::query(
        "INSERT INTO messages (thread_id, role, content, thinking, parts, attachments, model, turn_id, seq)
         VALUES (?, 'user', ?, NULL, '[]', '[]', '', 1, 1)",
    )
    .bind(&tid)
    .bind(&big)
    .execute(&mut *conn)
    .await
    .unwrap();

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/messages"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let json: serde_json::Value = serde_json::from_str(&body).unwrap();
    let messages = json["messages"].as_array().unwrap();
    assert_eq!(messages.len(), 1);
    assert!(messages[0]["truncated"].as_bool().unwrap());
    assert!(messages[0]["total_chars"].as_i64().unwrap() >= 250_000);
    assert!(messages[0]["content"].as_str().unwrap().len() <= 100_000);

    let mid = messages[0]["id"].as_i64().unwrap();
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/messages/{mid}/full"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let json: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert_eq!(json["message"]["content"].as_str().unwrap().len(), 250_000);
    assert!(!json["message"]["truncated"].as_bool().unwrap());

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/messages/{mid}?offset=100000&limit=100000"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let json: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert_eq!(json["offset"].as_i64().unwrap(), 100_000);
    assert_eq!(json["total_chars"].as_i64().unwrap(), 250_000);
    assert_eq!(json["message"]["content"].as_str().unwrap().len(), 100_000);
}

#[tokio::test]
async fn thread_messages_truncates_multibyte_content_correctly() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "unicode").await;

    // 120,000 'é' characters = 240,000 bytes, but only 120,000 chars.
    let big = "é".repeat(120_000);
    let mut conn = _db.pool().acquire().await.unwrap();
    sqlx::query(
        "INSERT INTO messages (thread_id, role, content, thinking, parts, attachments, model, turn_id, seq)
         VALUES (?, 'user', ?, NULL, '[]', '[]', '', 1, 1)",
    )
    .bind(&tid)
    .bind(&big)
    .execute(&mut *conn)
    .await
    .unwrap();

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/messages"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let json: serde_json::Value = serde_json::from_str(&body).unwrap();
    let messages = json["messages"].as_array().unwrap();
    assert!(messages[0]["truncated"].as_bool().unwrap());
    assert_eq!(messages[0]["total_chars"].as_i64().unwrap(), 120_002);
    assert!(messages[0]["content"].as_str().unwrap().chars().count() <= 100_000);

    let mid = messages[0]["id"].as_i64().unwrap();
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/messages/{mid}/full"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let json: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert_eq!(
        json["message"]["content"].as_str().unwrap().chars().count(),
        120_000
    );
    assert!(!json["message"]["truncated"].as_bool().unwrap());
}

#[tokio::test]
async fn thread_messages_stream_reconnect_skips_past_gap() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "stream").await;

    // 1005 messages makes the gap from 0 exceed the 1_000 threshold.
    seed_messages(&_db, &tid, 1005, "s").await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/messages/stream?since_seq=0&live=false"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = to_bytes(resp.into_body(), 64 * 1024).await.unwrap();
    let text = String::from_utf8_lossy(&body);
    assert!(text.contains("event: snapshot"), "body: {text}");
    assert!(text.contains("watermark"), "body: {text}");
}

#[tokio::test]
async fn thread_title_derived_from_first_send() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "New thread").await;

    let boundary = "----titleboundary";
    let body = format!(
        "--{boundary}\r\n\
        Content-Disposition: form-data; name=\"prompt\"\r\n\r\n\
        Hello world\r\n\
        --{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("event: done"), "body: {body}");

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let json: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert_eq!(json["thread"]["title"].as_str().unwrap(), "Hello world");
}

#[tokio::test]
async fn thread_title_does_not_overwrite_user_rename() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "New thread").await;

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            r#"{"title":"Keep this"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let boundary = "----titleboundary";
    let body = format!(
        "--{boundary}\r\n\
        Content-Disposition: form-data; name=\"prompt\"\r\n\r\n\
        Hello world\r\n\
        --{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("event: done"), "body: {body}");

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let json: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert_eq!(json["thread"]["title"].as_str().unwrap(), "Keep this");
}

#[tokio::test]
async fn thread_send_stream_emits_thread_update() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "New thread").await;

    let boundary = "----titlestreamboundary";
    let body = format!(
        "--{boundary}\r\n\
        Content-Disposition: form-data; name=\"prompt\"\r\n\r\n\
        Hello world\r\n\
        --{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let bytes = to_bytes(resp.into_body(), 64 * 1024).await.unwrap();
    let text = String::from_utf8_lossy(&bytes);
    assert!(text.contains("event: thread_update"), "body: {text}");

    let update_block = text
        .split("\n\n")
        .find(|b| b.contains("event: thread_update"))
        .expect("thread_update block");
    let data = update_block
        .lines()
        .find(|l| l.starts_with("data: "))
        .expect("thread_update data");
    let json: serde_json::Value =
        serde_json::from_str(&data[6..]).expect("valid thread_update json");
    assert_eq!(json["title"].as_str().unwrap(), "Hello world");
}

#[tokio::test]
async fn thread_title_only_changes_on_first_send() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "New thread").await;

    // First send sets the title.
    let boundary = "----titleboundary";
    let send = |prompt: &str| {
        let body = format!(
            "--{boundary}\r\n\
            Content-Disposition: form-data; name=\"prompt\"\r\n\r\n\
            {prompt}\r\n\
            --{boundary}--\r\n"
        );
        app.clone().oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
    };

    let resp = send("First message").await.unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("event: done"), "body: {body}");

    let resp = send("Second message").await.unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("event: done"), "body: {body}");

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let json: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert_eq!(json["thread"]["title"].as_str().unwrap(), "First message");
}

#[tokio::test]
async fn thread_title_preserves_custom_creation_title() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"title":"Custom"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let tid: String = serde_json::from_str::<serde_json::Value>(&body).unwrap()["id"]
        .as_str()
        .unwrap()
        .to_string();

    let boundary = "----titleboundary";
    let body = format!(
        "--{boundary}\r\n\
        Content-Disposition: form-data; name=\"prompt\"\r\n\r\n\
        Hello world\r\n\
        --{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("event: done"), "body: {body}");

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let json: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert_eq!(json["thread"]["title"].as_str().unwrap(), "Custom");
}

// ---------- per-thread provider selection ----------

#[tokio::test]
async fn thread_create_accepts_provider() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"title":"oc","provider":"opencode"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let json: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert_eq!(json["provider_id"].as_str().unwrap(), "opencode");
}

#[tokio::test]
async fn thread_create_defaults_to_user_provider() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let id = make_thread(&app, &cookie, pid, "default").await;

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{id}"), &cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    let json: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert_eq!(json["thread"]["provider_id"].as_str().unwrap(), "devin-cli");
}

#[tokio::test]
async fn thread_create_rejects_unknown_provider() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"provider":"not-real"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn thread_provider_can_change_before_session() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let id = make_thread(&app, &cookie, pid, "switch").await;

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{id}"),
            &cookie,
            r#"{"provider":"opencode"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{id}"), &cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    let json: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert_eq!(json["thread"]["provider_id"].as_str().unwrap(), "opencode");
}

#[tokio::test]
async fn thread_provider_rejects_unknown_id() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let id = make_thread(&app, &cookie, pid, "switch").await;

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{id}"),
            &cookie,
            r#"{"provider":"not-real"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn thread_provider_is_locked_once_session_exists() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let id = make_thread(&app, &cookie, pid, "locked").await;

    // Simulate a thread that already started a provider session.
    sqlx::query("UPDATE threads SET devin_session_id = 'ses_x' WHERE id = ?")
        .bind(&id)
        .execute(db.pool())
        .await
        .unwrap();

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{id}"),
            &cookie,
            r#"{"provider":"opencode"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

    // Re-asserting the same provider is still allowed.
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{id}"),
            &cookie,
            r#"{"provider":"devin-cli"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
}

#[tokio::test]
async fn thread_list_includes_provider_id() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let id = make_thread(&app, &cookie, pid, "oc").await;

    // Switch the thread to a non-default provider.
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{id}"),
            &cookie,
            r#"{"provider":"opencode"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/threads", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let entry = v
        .as_array()
        .unwrap()
        .iter()
        .find(|t| t["id"].as_str().unwrap() == id)
        .unwrap();
    assert_eq!(entry["provider_id"].as_str().unwrap(), "opencode");
}

#[tokio::test]
async fn models_list_honors_provider_param() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/models?provider=opencode", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    // When the opencode binary is missing the static fallback list still
    // reports the OpenCode Zen model.
    assert!(body.contains("opencode/"), "body: {body}");
}

#[cfg(unix)]
#[tokio::test]
async fn opencode_models_pick_up_models_added_after_server_start() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let dir = tempfile::tempdir().unwrap();
    let models_file = dir.path().join("models");
    let bin = dir.path().join("opencode");
    std::fs::write(&models_file, "opencode/big-pickle\n").unwrap();
    let script = format!(
        r#"#!/bin/sh
if [ "$1" = "--standalone" ] && [ "$2" = "models" ]; then
  cat "{}"
else
  echo "opencode/big-pickle"
fi
"#,
        models_file.display()
    );
    std::fs::write(&bin, script).unwrap();
    std::fs::set_permissions(&bin, std::fs::Permissions::from_mode(0o755)).unwrap();

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            "/api/auth/me",
            &cookie,
            &serde_json::json!({
                "provider_commands": {"opencode": bin.to_str().unwrap()},
            })
            .to_string(),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let list_opencode_models = |app: Router, cookie: String| async move {
        let resp = app
            .clone()
            .oneshot(authed("GET", "/api/models?provider=opencode", &cookie, ""))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::OK);
        let body = body_str(resp.into_body()).await;
        let models: Vec<serde_json::Value> = serde_json::from_str(&body).unwrap();
        models
            .into_iter()
            .map(|m| m["id"].as_str().unwrap().to_string())
            .collect::<Vec<_>>()
    };

    assert_eq!(
        list_opencode_models(app.clone(), cookie.clone()).await,
        vec!["opencode/big-pickle"]
    );

    // The user adds a custom model to their opencode config well after the
    // server started; the next catalog request must pick it up live.
    std::fs::write(
        &models_file,
        "opencode/big-pickle\npolystrata/qwen4-35b-a3b\n",
    )
    .unwrap();
    assert_eq!(
        list_opencode_models(app, cookie).await,
        vec!["opencode/big-pickle", "polystrata/qwen4-35b-a3b"]
    );
}

#[tokio::test]
async fn models_list_rejects_unknown_provider() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/models?provider=not-real", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn provider_version_honors_provider_param() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/providers/version?provider=opencode",
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains(r#""provider_id":"opencode""#), "body: {body}");
    assert!(body.contains("OpenCode"), "body: {body}");
}

#[tokio::test]
async fn provider_commands_round_trip_through_me() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            "/api/auth/me",
            &cookie,
            r#"{"provider_id":"devin-cli","provider_command":"devin","provider_commands":{"opencode":"/opt/opencode"}}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(
        body.contains(r#""opencode":"/opt/opencode""#),
        "body: {body}"
    );

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/auth/me", &cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    assert!(
        body.contains(r#""opencode":"/opt/opencode""#),
        "body: {body}"
    );

    // Unknown provider ids inside the map are rejected.
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            "/api/auth/me",
            &cookie,
            r#"{"provider_id":"devin-cli","provider_command":"devin","provider_commands":{"bogus":"x"}}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn thread_send_uses_thread_provider_command() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;

    // Give opencode a command that cannot run. The default provider keeps the
    // stub fallback via its empty command, so only the opencode thread fails.
    sqlx::query(
        "UPDATE provider_instances SET command_path = '/nonexistent/opencode' WHERE id = 'opencode'",
    )
    .execute(db.pool())
    .await
    .unwrap();

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{pid},"provider":"opencode"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = body_str(resp.into_body()).await;
    let id = serde_json::from_str::<serde_json::Value>(&body).unwrap()["id"]
        .as_str()
        .unwrap()
        .to_string();

    let boundary = "----testboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\nHello\r\n--{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{id}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("event: error"), "body: {body}");
}

/// Provider that reports cumulative token usage growing by
/// 100 input / 50 output tokens per call, so tests can verify per-turn
/// deltas reach the usage API.
struct UsageStubProvider {
    calls: std::sync::atomic::AtomicU64,
}

#[async_trait]
impl Provider for UsageStubProvider {
    fn id(&self) -> &str {
        "stub"
    }
    fn name(&self) -> &str {
        "Stub"
    }
    async fn list_models(&self) -> anyhow::Result<Vec<ModelInfo>> {
        Ok(vec![])
    }
    async fn start(&self, req: StartRequest) -> anyhow::Result<StartResponse> {
        let n = self.calls.fetch_add(1, std::sync::atomic::Ordering::SeqCst) + 1;
        if let Some(cb) = &req.options.session_callback {
            cb("usage-session".to_string()).await;
        }
        Ok(StartResponse {
            session_id: "usage-session".into(),
            reply: format!("echo: {}", req.prompt),
            thinking: String::new(),
            parts: vec![MessagePart::text(format!("echo: {}", req.prompt))],
            title: "Usage Thread".into(),
            usage: Some(devinorium::providers::UsageSnapshot {
                input_tokens: 100 * n,
                output_tokens: 50 * n,
                total_tokens: 150 * n,
                cost_amount: Some(0.5 * n as f64),
                cost_currency: Some("USD".into()),
                ..Default::default()
            }),
        })
    }
    async fn send(&self, req: SendRequest) -> anyhow::Result<SendResponse> {
        let n = self.calls.fetch_add(1, std::sync::atomic::Ordering::SeqCst) + 1;
        Ok(SendResponse {
            reply: format!("echo: {}", req.prompt),
            thinking: String::new(),
            parts: vec![MessagePart::text(format!("echo: {}", req.prompt))],
            usage: Some(devinorium::providers::UsageSnapshot {
                input_tokens: 100 * n,
                output_tokens: 50 * n,
                total_tokens: 150 * n,
                cost_amount: Some(0.5 * n as f64),
                cost_currency: Some("USD".into()),
                ..Default::default()
            }),
        })
    }
    async fn health_check(&self) -> anyhow::Result<()> {
        Ok(())
    }
}

async fn send_prompt(app: &Router, cookie: &str, tid: &str, prompt: &str) -> String {
    let boundary = "----testboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\n{prompt}\r\n--{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    // Drain the SSE stream so the run has finished when this returns.
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("event: done"), "body: {body}");
    body
}

#[tokio::test]
async fn usage_endpoint_reports_per_turn_deltas() {
    let (app, _db) = make_app_with_provider(Arc::new(UsageStubProvider {
        calls: std::sync::atomic::AtomicU64::new(0),
    }))
    .await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread_with_model(&app, &cookie, pid, "Usage", Some("stub-1")).await;

    send_prompt(&app, &cookie, &tid, "first").await;
    send_prompt(&app, &cookie, &tid, "second").await;

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/usage?days=7", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let json: serde_json::Value = serde_json::from_str(&body).unwrap();

    // Two turns: cumulative 150 then 300, so per-turn deltas are 150 + 150.
    assert_eq!(json["totals"]["total_tokens"], 300);
    assert_eq!(json["totals"]["input_tokens"], 200);
    assert_eq!(json["totals"]["output_tokens"], 100);
    assert_eq!(json["totals"]["records"], 2);
    assert_eq!(json["totals"]["costs"][0]["currency"], "USD");
    assert_eq!(json["totals"]["costs"][0]["amount"], 1.0);

    let buckets = json["buckets"].as_array().unwrap();
    assert_eq!(buckets.len(), 1, "one (day, provider, model) bucket");
    assert_eq!(buckets[0]["provider_id"], "devin-cli");
    assert_eq!(buckets[0]["model"], "stub-1");
    assert_eq!(buckets[0]["total_tokens"], 300);
    assert_eq!(buckets[0]["records"], 2);
}

#[tokio::test]
async fn usage_endpoint_requires_auth() {
    let (app, _db) = make_app().await;
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("GET")
                .uri("/api/usage")
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn git_changes_rejects_thread_without_project() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    // A thread whose project row was deleted must not resolve git scope to
    // the home dir, where mutations could hit an unrelated repo.
    let (pid, _path) = make_git_project(&app, &cookie, "git-orphan").await;
    let tid = make_thread(&app, &cookie, pid, "orphan").await;
    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            &format!("/api/projects/{pid}"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert!(resp.status().is_success() || resp.status() == StatusCode::NO_CONTENT);

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/changes?thread_id={tid}"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/projects/{pid}/git/stage"),
            &cookie,
            &format!(r#"{{"all":true,"thread_id":"{tid}"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

// ---- Context usage and output-token caps (work item 56) ----

/// A stub provider that records the `max_output_tokens` it was given for
/// each call, so tests can assert the per-thread cap reaches the provider.
struct RecordingProvider {
    seen: std::sync::Arc<std::sync::Mutex<Vec<Option<u64>>>>,
}

#[async_trait]
impl Provider for RecordingProvider {
    fn id(&self) -> &str {
        "recording-stub"
    }
    fn name(&self) -> &str {
        "Recording Stub"
    }
    async fn list_models(&self) -> anyhow::Result<Vec<ModelInfo>> {
        Ok(vec![ModelInfo {
            id: "stub-1".into(),
            label: "Stub One".into(),
            cost_tier: "free".into(),
            family: "stub".into(),
            cost_summary: "Free".into(),
            max_context_tokens: 200_000,
            max_output_tokens: 32_000,
            is_new: false,
            is_beta: false,
            default_reasoning_effort: None,
            supported_reasoning_efforts: vec![],
        }])
    }
    async fn start(&self, req: StartRequest) -> anyhow::Result<StartResponse> {
        self.seen
            .lock()
            .unwrap()
            .push(req.options.max_output_tokens);
        if let Some(cb) = &req.options.session_callback {
            cb("recording-session".into()).await;
        }
        Ok(StartResponse {
            session_id: "recording-session".into(),
            reply: "ok".into(),
            thinking: String::new(),
            parts: vec![MessagePart::text("ok")],
            title: "T".into(),
            usage: None,
        })
    }
    async fn send(&self, req: SendRequest) -> anyhow::Result<SendResponse> {
        self.seen
            .lock()
            .unwrap()
            .push(req.options.max_output_tokens);
        Ok(SendResponse {
            reply: "ok".into(),
            thinking: String::new(),
            parts: vec![MessagePart::text("ok")],
            usage: None,
        })
    }
    async fn health_check(&self) -> anyhow::Result<()> {
        Ok(())
    }
}

struct AttachmentRecordingProvider {
    seen: std::sync::Arc<std::sync::Mutex<Vec<Vec<String>>>>,
}

#[async_trait]
impl Provider for AttachmentRecordingProvider {
    fn id(&self) -> &str {
        "attachment-stub"
    }
    fn name(&self) -> &str {
        "Attachment Stub"
    }
    async fn list_models(&self) -> anyhow::Result<Vec<ModelInfo>> {
        Ok(vec![ModelInfo {
            id: "stub-1".into(),
            label: "Stub One".into(),
            cost_tier: "free".into(),
            family: "stub".into(),
            cost_summary: "Free".into(),
            max_context_tokens: 200_000,
            max_output_tokens: 32_000,
            is_new: false,
            is_beta: false,
            default_reasoning_effort: None,
            supported_reasoning_efforts: vec![],
        }])
    }
    async fn start(&self, req: StartRequest) -> anyhow::Result<StartResponse> {
        self.seen.lock().unwrap().push(
            req.options
                .attachments
                .iter()
                .map(|a| a.filename.clone())
                .collect(),
        );
        if let Some(cb) = &req.options.session_callback {
            cb("attachment-session".into()).await;
        }
        Ok(StartResponse {
            session_id: "attachment-session".into(),
            reply: "ok".into(),
            thinking: String::new(),
            parts: vec![MessagePart::text("ok")],
            title: "T".into(),
            usage: None,
        })
    }
    async fn send(&self, req: SendRequest) -> anyhow::Result<SendResponse> {
        self.seen.lock().unwrap().push(
            req.options
                .attachments
                .iter()
                .map(|a| a.filename.clone())
                .collect(),
        );
        Ok(SendResponse {
            reply: "ok".into(),
            thinking: String::new(),
            parts: vec![MessagePart::text("ok")],
            usage: None,
        })
    }
    async fn health_check(&self) -> anyhow::Result<()> {
        Ok(())
    }
}

#[tokio::test]
async fn resend_regenerate_keeps_file_attachments() {
    let seen = std::sync::Arc::new(std::sync::Mutex::new(Vec::new()));
    let (mut state, db) = app_state().await;
    state.provider =
        Arc::new(AttachmentRecordingProvider { seen: seen.clone() }) as Arc<dyn Provider>;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let resp = send_with_file(
        &app,
        &cookie,
        &tid,
        "with file",
        "shot.png",
        "image/png",
        &[1, 2, 3],
    )
    .await;
    assert_eq!(resp.status(), StatusCode::OK);
    body_str(resp.into_body()).await;

    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(msgs.len(), 2);
    assert_eq!(
        seen.lock().unwrap().as_slice(),
        &[vec!["shot.png".to_string()]]
    );

    // Regenerate on the assistant row: the replayed turn must carry the
    // original file to the provider again.
    let resp = resend_message(&app, &cookie, &tid, msgs[1].id, &[]).await;
    assert_eq!(resp.status(), StatusCode::OK);
    body_str(resp.into_body()).await;

    assert_eq!(
        seen.lock().unwrap().as_slice(),
        &[vec!["shot.png".to_string()], vec!["shot.png".to_string()],]
    );
}

/// POST a send with one file attachment; returns the raw response so the
/// status can be asserted.
async fn send_with_file(
    app: &Router,
    cookie: &str,
    tid: &str,
    prompt: &str,
    filename: &str,
    mime: &str,
    data: &[u8],
) -> axum::response::Response {
    let boundary = "----sendfileboundary";
    let mut body: Vec<u8> = Vec::new();
    body.extend_from_slice(
        format!(
            "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\n{prompt}\r\n"
        )
        .as_bytes(),
    );
    body.extend_from_slice(
        format!(
            "--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"{filename}\"\r\nContent-Type: {mime}\r\n\r\n"
        )
        .as_bytes(),
    );
    body.extend_from_slice(data);
    body.extend_from_slice(format!("\r\n--{boundary}--\r\n").as_bytes());
    app.clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap()
}

/// Insert one raw message row, bypassing `add_message` so tests can write
/// oversized content the API path would never persist.
async fn seed_raw_message(db: &db::Db, thread_id: &str, role: &str, content: &str) {
    sqlx::query(
        "INSERT INTO messages (thread_id, role, content, thinking, parts, attachments, model, turn_id, seq)
         VALUES (?, ?, ?, NULL, '[]', '[]', '', 1,
                 (SELECT COALESCE(MAX(seq), 0) + 1 FROM messages WHERE thread_id = ?))",
    )
    .bind(thread_id)
    .bind(role)
    .bind(content)
    .bind(thread_id)
    .execute(db.pool())
    .await
    .expect("seed message");
    sqlx::query("UPDATE messages SET seq = id WHERE thread_id = ? AND seq != id")
        .bind(thread_id)
        .execute(db.pool())
        .await
        .expect("fix seq");
}

async fn get_context(app: &Router, cookie: &str, tid: &str) -> serde_json::Value {
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/context"),
            cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    serde_json::from_str(&body_str(resp.into_body()).await).unwrap()
}

#[tokio::test]
async fn context_endpoint_reports_thread_usage() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "ctx").await;

    let ctx = get_context(&app, &cookie, &tid).await;
    assert_eq!(ctx["has_session"], false);
    assert_eq!(ctx["usage"]["records"], 0);
    assert_eq!(ctx["usage"]["total_tokens"], 0);

    send_and_wait(&app, &cookie, &tid, "hello there").await;
    let ctx = get_context(&app, &cookie, &tid).await;
    assert_eq!(ctx["has_session"], true);
    // The default stub reports no usage snapshot, so nothing is recorded.
    assert_eq!(ctx["usage"]["records"], 0);

    // Another user's view of the same id must not leak usage.
    let other = create_user(&app, &cookie, "bob", "bobsecret123").await;
    let _ = other;
    let bob_cookie = login_as(&app, "bob", "bobsecret123").await;
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/threads/{tid}/context"),
            &bob_cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn context_endpoint_reports_recorded_thread_usage() {
    let (app, _db) = make_app_with_provider(Arc::new(UsageStubProvider {
        calls: std::sync::atomic::AtomicU64::new(0),
    }))
    .await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "Usage").await;

    send_prompt(&app, &cookie, &tid, "first").await;
    send_prompt(&app, &cookie, &tid, "second").await;

    // The context endpoint carries the thread's recorded totals: two turns
    // of cumulative 100/50 snapshots diffed per turn.
    let ctx = get_context(&app, &cookie, &tid).await;
    assert_eq!(ctx["usage"]["records"], 2);
    assert_eq!(ctx["usage"]["input_tokens"], 200);
    assert_eq!(ctx["usage"]["output_tokens"], 100);
    assert_eq!(ctx["usage"]["total_tokens"], 300);
    assert_eq!(ctx["usage"]["costs"][0]["currency"], "USD");
    assert_eq!(ctx["usage"]["costs"][0]["amount"], 1.0);

    // Usage never leaks across threads. The sibling is created after the
    // sends: creating a thread sweeps empty threads in the same project,
    // and a thread with messages is no longer empty.
    let tid2 = make_thread(&app, &cookie, pid, "Idle").await;
    let ctx2 = get_context(&app, &cookie, &tid2).await;
    assert_eq!(ctx2["usage"]["records"], 0);
    assert_eq!(ctx2["usage"]["total_tokens"], 0);
}

#[tokio::test]
async fn send_allows_prompt_over_context_limit() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "big").await;

    // Establish a provider session, then inflate the stored rows past the
    // stub's 200k-token window: 900k chars is roughly 225k tokens. Sends go
    // through anyway; the provider compacts its own context.
    send_and_wait(&app, &cookie, &tid, "first").await;
    wait_for_run(&app, &cookie, &tid, |b| {
        !b.contains(r#""status":"running""#)
    })
    .await;
    seed_raw_message(&db, &tid, "user", &"x".repeat(900_000)).await;

    let resp = send_with_file(&app, &cookie, &tid, "hi", "n.txt", "text/plain", b"n").await;
    assert_eq!(resp.status(), StatusCode::OK);
    body_str(resp.into_body()).await;
    wait_for_run(&app, &cookie, &tid, |b| {
        !b.contains(r#""status":"running""#)
    })
    .await;
    let count = db.count_messages(&tid).await.unwrap();
    assert_eq!(count, 5, "the send is persisted like any other turn");

    // A large text attachment under the 8 MiB cap sends fine too.
    let tid2 = make_thread(&app, &cookie, pid, "big2").await;
    let big_text = vec![b'x'; 800_000];
    let resp = send_with_file(
        &app,
        &cookie,
        &tid2,
        "hi",
        "big.txt",
        "text/plain",
        &big_text,
    )
    .await;
    assert_eq!(resp.status(), StatusCode::OK);
    body_str(resp.into_body()).await;
    assert_eq!(db.count_messages(&tid2).await.unwrap(), 2);

    // An output cap larger than the window is a provider concern, not ours.
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid2}"),
            &cookie,
            r#"{"max_output_tokens":400000}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let resp = send_with_file(&app, &cookie, &tid2, "hi", "n.txt", "text/plain", b"n").await;
    assert_eq!(resp.status(), StatusCode::OK);
}

#[tokio::test]
async fn send_allows_prompt_past_body_and_char_limits() {
    // Send/resend endpoints are exempt from the configured body cap so a
    // pasted document of any size goes through.
    let (mut state, db) = app_state().await;
    let mut cfg = (*state.config).clone();
    cfg.max_body_bytes = 4096;
    state.config = Arc::new(cfg);
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "huge").await;

    let prompt = "x".repeat(100_000);
    send_prompt(&app, &cookie, &tid, &prompt).await;
    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(msgs[0].content_length as usize, prompt.len());

    // Resend with an oversized edit goes through the same exemption.
    let edited = "y".repeat(100_000);
    let boundary = "----resendboundary";
    let body = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"prompt\"\r\n\r\n{edited}\r\n--{boundary}--\r\n"
    );
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/messages/{}/resend", msgs[0].id))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", &cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    body_str(resp.into_body()).await;

    // Unauthenticated sends are still rejected before the body is read.
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/api/threads/{tid}/send/stream"))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("content-type", "multipart/form-data; boundary=x")
                .body(Body::from("--x--\r\n"))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::UNAUTHORIZED);

    // Other routes still enforce the configured cap.
    let resp = app
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            &format!(r#"{{"title":"{}"}}"#, "z".repeat(5000)),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::PAYLOAD_TOO_LARGE);
}

#[tokio::test]
async fn resend_works_with_full_history() {
    let (app, db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "resend").await;

    send_and_wait(&app, &cookie, &tid, "first").await;
    send_and_wait(&app, &cookie, &tid, "second").await;
    wait_for_run(&app, &cookie, &tid, |b| {
        !b.contains(r#""status":"running""#)
    })
    .await;
    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(msgs.len(), 4);
    let first_user = msgs[0].id;
    let second_user = msgs[2].id;

    // Inflate the first turn's assistant reply past the stub's 200k limit;
    // resends are never gated on the estimate.
    sqlx::query("UPDATE messages SET content = ? WHERE id = ?")
        .bind("y".repeat(900_000))
        .bind(msgs[1].id)
        .execute(db.pool())
        .await
        .unwrap();

    let resp = resend_message(&app, &cookie, &tid, second_user, &[]).await;
    assert_eq!(resp.status(), StatusCode::OK);
    body_str(resp.into_body()).await;
    wait_for_run(&app, &cookie, &tid, |b| {
        !b.contains(r#""status":"running""#)
    })
    .await;
    let resp = resend_message(&app, &cookie, &tid, first_user, &[]).await;
    assert_eq!(resp.status(), StatusCode::OK);
}

#[tokio::test]
async fn context_reset_drops_session_but_keeps_usage() {
    let (app, db) = make_app_with_provider(Arc::new(UsageStubProvider {
        calls: std::sync::atomic::AtomicU64::new(0),
    }))
    .await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "reset").await;

    send_and_wait(&app, &cookie, &tid, "hello").await;
    // The SSE stream closes before the run task flips to a terminal status;
    // wait for it so the reset below is not refused as "still running".
    wait_for_run(&app, &cookie, &tid, |b| {
        !b.contains(r#""status":"running""#)
    })
    .await;
    let ctx = get_context(&app, &cookie, &tid).await;
    assert_eq!(ctx["has_session"], true);
    assert_eq!(ctx["usage"]["records"], 1);
    assert_eq!(ctx["usage"]["total_tokens"], 150);

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/threads/{tid}/context/reset"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    // Reset drops the provider session; the recorded usage totals are
    // all-time figures and stay put.
    let ctx = get_context(&app, &cookie, &tid).await;
    assert_eq!(ctx["has_session"], false);
    assert_eq!(ctx["usage"]["records"], 1);
    assert_eq!(ctx["usage"]["total_tokens"], 150);
    let thread = db.get_thread(&tid, 1).await.unwrap().unwrap();
    assert!(thread.devin_session_id.is_none());
    assert!(thread.context_cleared_seq > 0);

    // After the reset the thread behaves like a fresh session and sends
    // regardless of how large the old stored history is.
    sqlx::query("UPDATE messages SET content = ? WHERE thread_id = ?")
        .bind("z".repeat(900_000))
        .bind(&tid)
        .execute(db.pool())
        .await
        .unwrap();
    let resp = send_with_file(&app, &cookie, &tid, "hi again", "n.txt", "text/plain", b"n").await;
    assert_eq!(resp.status(), StatusCode::OK);
}

#[tokio::test]
async fn context_reset_rejects_active_run() {
    let (app, _db) = make_app_with_delay(2_000).await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "busy").await;

    let send_app = app.clone();
    let send_cookie = cookie.clone();
    let send_tid = tid.clone();
    let send_task = tokio::spawn(async move {
        send_and_wait(&send_app, &send_cookie, &send_tid, "slow").await;
    });
    wait_for_run(&app, &cookie, &tid, |b| b.contains(r#""status":"running""#)).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/threads/{tid}/context/reset"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CONFLICT);
    send_task.await.unwrap();
}

#[tokio::test]
async fn update_thread_sets_and_clears_output_cap() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "caps").await;

    let cap_of = |app: &Router, cookie: &str, tid: &str| {
        let app = app.clone();
        let cookie = cookie.to_string();
        let tid = tid.to_string();
        async move {
            let resp = app
                .clone()
                .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
                .await
                .unwrap();
            let body: serde_json::Value =
                serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
            body["thread"]["max_output_tokens"].clone()
        }
    };

    assert_eq!(cap_of(&app, &cookie, &tid).await, serde_json::Value::Null);

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            r#"{"max_output_tokens":4096}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    assert_eq!(cap_of(&app, &cookie, &tid).await, 4096);

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            r#"{"max_output_tokens":null}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    assert_eq!(cap_of(&app, &cookie, &tid).await, serde_json::Value::Null);

    for bad in ["0", "-5", "4000001"] {
        let resp = app
            .clone()
            .oneshot(authed(
                "PATCH",
                &format!("/api/threads/{tid}"),
                &cookie,
                &format!(r#"{{"max_output_tokens":{bad}}}"#),
            ))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::BAD_REQUEST, "value {bad}");
    }
}

#[tokio::test]
async fn send_passes_output_cap_to_provider() {
    let seen = std::sync::Arc::new(std::sync::Mutex::new(Vec::new()));
    let (mut state, _db) = app_state().await;
    state.provider = Arc::new(RecordingProvider { seen: seen.clone() }) as Arc<dyn Provider>;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "caps").await;

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            r#"{"max_output_tokens":4096}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    send_and_wait(&app, &cookie, &tid, "with cap").await;
    assert_eq!(seen.lock().unwrap().as_slice(), &[Some(4096)]);

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            r#"{"max_output_tokens":null}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    send_and_wait(&app, &cookie, &tid, "without cap").await;
    assert_eq!(seen.lock().unwrap().as_slice(), &[Some(4096), None]);
}
#[tokio::test]
#[cfg(unix)]
async fn file_manager_delete_rejects_midpath_symlink() {
    let (state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    // A mid-path symlink escapes the browse root when canonicalized, so the
    // delete must be refused and the victim left untouched.
    let outside = tempfile::tempdir().unwrap();
    std::fs::write(outside.path().join("victim.txt"), "keep").unwrap();
    let work = home.join("work");
    std::fs::create_dir_all(&work).unwrap();
    std::os::unix::fs::symlink(outside.path(), work.join("portal")).unwrap();

    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            "/api/files/delete?path=work/portal/victim.txt",
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
    assert!(outside.path().join("victim.txt").exists());
    assert!(work.join("portal").symlink_metadata().is_ok());

    // The normal path still works: a real file under a real dir deletes.
    std::fs::write(work.join("doomed.txt"), "x").unwrap();
    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            "/api/files/delete?path=work/doomed.txt",
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    assert!(!work.join("doomed.txt").exists());
}
#[tokio::test]
async fn bootstrap_rejects_password_outside_policy() {
    let dir = tempfile::tempdir().unwrap().keep();
    let db_url = format!("sqlite:{}?mode=rwc", dir.join("api.db").display());
    let database = db::Db::connect(&db_url).await.unwrap();

    auth::bootstrap::run(&database, "owner", "short")
        .await
        .unwrap();
    assert_eq!(database.count_users().await.unwrap(), 0);

    auth::bootstrap::run(&database, "owner", "supersecret123")
        .await
        .unwrap();
    assert_eq!(database.count_users().await.unwrap(), 1);
}

// ---------- .mcpb bundle install ----------

/// Build a `.mcpb` archive in memory for the endpoints under test.
fn mcpb_zip(manifest: &str, files: &[(&str, &[u8])]) -> Vec<u8> {
    use std::io::Write;
    let mut w = zip::ZipWriter::new(std::io::Cursor::new(Vec::new()));
    let opts =
        zip::write::SimpleFileOptions::default().compression_method(zip::CompressionMethod::Stored);
    w.start_file("manifest.json", opts).unwrap();
    w.write_all(manifest.as_bytes()).unwrap();
    for (name, content) in files {
        w.start_file(*name, opts).unwrap();
        w.write_all(content).unwrap();
    }
    w.finish().unwrap().into_inner()
}

const MCPB_MANIFEST: &str = r#"{
  "manifest_version": "0.3",
  "name": "demo-bundle",
  "version": "1.2.0",
  "description": "Demo bundle",
  "author": {"name": "T"},
  "server": {
    "type": "node",
    "entry_point": "server/index.js",
    "mcp_config": {
      "command": "node",
      "args": ["${__dirname}/server/index.js"],
      "env": {"TOKEN": "${user_config.token}"}
    }
  },
  "user_config": {
    "token": {"type": "string", "title": "Token", "required": true, "sensitive": true}
  }
}"#;

/// POST a `.mcpb` multipart body (`file` + optional `config`) to `uri`.
async fn post_mcpb(
    app: &Router,
    cookie: &str,
    uri: &str,
    bundle: &[u8],
    config: Option<&str>,
) -> axum::response::Response {
    let boundary = "----mcpbboundary";
    let mut body: Vec<u8> = Vec::new();
    if let Some(config) = config {
        body.extend(
            format!("--{boundary}\r\nContent-Disposition: form-data; name=\"config\"\r\n\r\n{config}\r\n")
                .as_bytes(),
        );
    }
    body.extend(
        format!("--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"demo.mcpb\"\r\nContent-Type: application/octet-stream\r\n\r\n")
            .as_bytes(),
    );
    body.extend(bundle);
    body.extend(format!("\r\n--{boundary}--\r\n").as_bytes());
    app.clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(uri)
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("cookie", cookie)
                .header(
                    "content-type",
                    format!("multipart/form-data; boundary={boundary}"),
                )
                .body(Body::from(body))
                .unwrap(),
        )
        .await
        .unwrap()
}

#[tokio::test]
async fn mcpb_inspect_returns_manifest_metadata() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let bundle = mcpb_zip(MCPB_MANIFEST, &[("server/index.js", b"x")]);

    let resp = post_mcpb(
        &app,
        &cookie,
        "/api/settings/mcp-servers/mcpb/inspect",
        &bundle,
        None,
    )
    .await;
    assert_eq!(resp.status(), StatusCode::OK);
    let body: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(body["name"], "demo-bundle");
    assert_eq!(body["version"], "1.2.0");
    assert_eq!(body["serverType"], "node");
    assert_eq!(body["userConfig"][0]["key"], "token");
    assert_eq!(body["userConfig"][0]["required"], true);
    assert_eq!(body["userConfig"][0]["sensitive"], true);
}

#[tokio::test]
async fn mcpb_endpoints_are_owner_only() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    create_user(&app, &cookie, "bob", "bobsecret123").await;
    let bob_cookie = login_as(&app, "bob", "bobsecret123").await;
    let bundle = mcpb_zip(MCPB_MANIFEST, &[("server/index.js", b"x")]);

    for uri in [
        "/api/settings/mcp-servers/mcpb/inspect",
        "/api/settings/mcp-servers/mcpb/install",
    ] {
        let resp = post_mcpb(&app, &bob_cookie, uri, &bundle, None).await;
        assert_eq!(resp.status(), StatusCode::FORBIDDEN, "{uri}");
    }
}

#[tokio::test]
async fn mcpb_install_extracts_and_registers_stdio_server() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let bundle = mcpb_zip(MCPB_MANIFEST, &[("server/index.js", b"x")]);

    let resp = post_mcpb(
        &app,
        &cookie,
        "/api/settings/mcp-servers/mcpb/install",
        &bundle,
        Some(r#"{"token":"sekret"}"#),
    )
    .await;
    assert_eq!(resp.status(), StatusCode::OK);
    let body: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    let server = &body["servers"][0];
    assert_eq!(server["name"], "demo-bundle");
    assert_eq!(server["transport"], "stdio");
    assert_eq!(server["command"], "node");
    let entry = server["args"][0].as_str().unwrap().to_string();
    assert!(
        entry.ends_with("mcp-bundles/demo-bundle/server/index.js"),
        "{entry}"
    );
    // The resolved path is absolute and the file really landed on disk.
    assert!(Path::new(&entry).is_file(), "{entry}");
    assert_eq!(server["env"]["TOKEN"], "sekret");
}

#[tokio::test]
async fn mcpb_install_requires_user_config_and_rejects_garbage() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let bundle = mcpb_zip(MCPB_MANIFEST, &[("server/index.js", b"x")]);

    // Required `token` missing → 400, and nothing is registered.
    let resp = post_mcpb(
        &app,
        &cookie,
        "/api/settings/mcp-servers/mcpb/install",
        &bundle,
        None,
    )
    .await;
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("token"), "{body}");

    let resp = post_mcpb(
        &app,
        &cookie,
        "/api/settings/mcp-servers/mcpb/install",
        b"not a zip at all",
        None,
    )
    .await;
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn mcpb_delete_prunes_bundle_dir() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let bundle = mcpb_zip(MCPB_MANIFEST, &[("server/index.js", b"x")]);

    let resp = post_mcpb(
        &app,
        &cookie,
        "/api/settings/mcp-servers/mcpb/install",
        &bundle,
        Some(r#"{"token":"sekret"}"#),
    )
    .await;
    assert_eq!(resp.status(), StatusCode::OK);
    let body: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    let entry = body["servers"][0]["args"][0].as_str().unwrap().to_string();
    let bundle_dir = Path::new(&entry)
        .parent()
        .unwrap()
        .parent()
        .unwrap()
        .to_path_buf();
    assert!(bundle_dir.is_dir());

    // Write the list back without the bundle — its dir should be pruned.
    let resp = app
        .clone()
        .oneshot(authed(
            "PUT",
            "/api/settings/mcp-servers",
            &cookie,
            r#"{"servers":[]}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    assert!(!bundle_dir.exists());
}

#[tokio::test]
async fn mcpb_reinstall_keeps_disabled_flag() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let bundle = mcpb_zip(MCPB_MANIFEST, &[("server/index.js", b"x")]);

    let resp = post_mcpb(
        &app,
        &cookie,
        "/api/settings/mcp-servers/mcpb/install",
        &bundle,
        Some(r#"{"token":"sekret"}"#),
    )
    .await;
    assert_eq!(resp.status(), StatusCode::OK);

    // Disable the server through the normal list write.
    let resp = app
        .clone()
        .oneshot(authed(
            "PUT",
            "/api/settings/mcp-servers",
            &cookie,
            r#"{"servers":[{"name":"demo-bundle","enabled":false,"transport":"stdio","command":"node","args":["x"],"env":{"TOKEN":"sekret"}}]}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    // Reinstalling must not silently re-enable it.
    let resp = post_mcpb(
        &app,
        &cookie,
        "/api/settings/mcp-servers/mcpb/install",
        &bundle,
        Some(r#"{"token":"sekret"}"#),
    )
    .await;
    assert_eq!(resp.status(), StatusCode::OK);
    let body: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(body["servers"][0]["enabled"], false);
}

/// A provider that fails its first calls with a Devin-style rate-limit
/// error, then echoes like the normal stub. Every prompt is recorded so
/// tests can check whether a retry resent the original message or the
/// "continue working" nudge.
struct RateLimitStubProvider {
    failures: std::sync::Mutex<usize>,
    calls: std::sync::Mutex<Vec<String>>,
    /// When true, `start` reports a session id via the session callback
    /// before failing — mirroring `session/new` succeeding while
    /// `session/prompt` hits the limit.
    session_before_failure: bool,
}

const RATE_LIMIT_ERROR: &str = "acp connection failed: Reached free model rate limit. Upgrade to Max for higher limits, or switch to a different model. Your limit will reset in 1 seconds (at 18:04 UTC).";

impl RateLimitStubProvider {
    fn new(failures: usize) -> Self {
        Self {
            failures: std::sync::Mutex::new(failures),
            calls: std::sync::Mutex::new(Vec::new()),
            session_before_failure: false,
        }
    }

    fn record(&self, prompt: &str) -> bool {
        self.calls.lock().unwrap().push(prompt.to_string());
        let mut left = self.failures.lock().unwrap();
        if *left > 0 {
            *left -= 1;
            true
        } else {
            false
        }
    }

    fn calls(&self) -> Vec<String> {
        self.calls.lock().unwrap().clone()
    }
}

#[async_trait]
impl Provider for RateLimitStubProvider {
    fn id(&self) -> &str {
        "stub"
    }
    fn name(&self) -> &str {
        "Stub"
    }
    async fn list_models(&self) -> anyhow::Result<Vec<ModelInfo>> {
        Ok(vec![ModelInfo {
            id: "stub-1".into(),
            label: "Stub One".into(),
            cost_tier: "free".into(),
            family: "stub".into(),
            cost_summary: "Free".into(),
            max_context_tokens: 200_000,
            max_output_tokens: 32_000,
            is_new: false,
            is_beta: false,
            default_reasoning_effort: None,
            supported_reasoning_efforts: vec![],
        }])
    }
    async fn start(&self, req: StartRequest) -> anyhow::Result<StartResponse> {
        if self.record(&req.prompt) {
            if self.session_before_failure {
                if let Some(cb) = &req.options.session_callback {
                    cb("rate-limit-session".into()).await;
                }
            }
            anyhow::bail!("{RATE_LIMIT_ERROR}");
        }
        if let Some(cb) = &req.options.session_callback {
            cb("stub-session".into()).await;
        }
        Ok(StartResponse {
            session_id: "stub-session".into(),
            reply: format!("echo: {}", req.prompt),
            thinking: String::new(),
            parts: vec![MessagePart::text(format!("echo: {}", req.prompt))],
            title: "Stub Thread".into(),
            usage: None,
        })
    }
    async fn send(&self, req: SendRequest) -> anyhow::Result<SendResponse> {
        if self.record(&req.prompt) {
            anyhow::bail!("{RATE_LIMIT_ERROR}");
        }
        Ok(SendResponse {
            reply: format!("echo: {}", req.prompt),
            thinking: String::new(),
            parts: vec![MessagePart::text(format!("echo: {}", req.prompt))],
            usage: None,
        })
    }
    async fn health_check(&self) -> anyhow::Result<()> {
        Ok(())
    }
}

#[tokio::test]
async fn thread_send_retries_rate_limit_and_sends_continue_working() {
    let provider = Arc::new(RateLimitStubProvider::new(1));
    let (app, db) = make_app_with_provider(provider.clone()).await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;
    // Give the thread a session so the failed call goes through `send`.
    db.update_thread_session(&tid, "devin-cli", "existing-session", None)
        .await
        .unwrap();

    let body = send_and_wait(&app, &cookie, &tid, "keep going").await;
    assert!(body.contains("event: rate_limit"), "body: {body}");
    let wait = sse_json(&body, "rate_limit");
    assert_eq!(wait["attempt"], 1);
    assert_eq!(wait["max_attempts"], devinorium::rate_limit::MAX_RETRIES);
    assert!(wait["retry_at"].as_str().unwrap().contains('T'));
    assert!(body.contains("event: done"), "body: {body}");

    let calls = provider.calls();
    assert_eq!(calls.len(), 2, "calls: {calls:?}");
    assert_eq!(calls[1], "continue working");

    let msgs = db.list_messages(&tid).await.unwrap();
    let contents: Vec<_> = msgs
        .iter()
        .map(|m| (m.role.as_str(), m.content.as_str()))
        .collect();
    assert_eq!(
        contents,
        vec![
            ("user", "keep going"),
            ("user", "continue working"),
            ("assistant", "echo: continue working"),
        ]
    );

    // The countdown clears once the wait ends: the run snapshot reports no
    // pending retry after completion.
    let run = wait_for_run(&app, &cookie, &tid, |b| {
        b.contains("\"status\":\"completed\"")
    })
    .await;
    assert!(run.contains("\"rate_limit\":null"), "run: {run}");
}

#[tokio::test]
async fn thread_send_rate_limit_resends_original_prompt_when_never_started() {
    // `start` failing before a session exists must retry the original
    // prompt — "continue working" would arrive with no task behind it.
    let provider = Arc::new(RateLimitStubProvider::new(1));
    let (app, db) = make_app_with_provider(provider.clone()).await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let body = send_and_wait(&app, &cookie, &tid, "write tests").await;
    assert!(body.contains("event: done"), "body: {body}");

    let calls = provider.calls();
    assert_eq!(calls.len(), 2, "calls: {calls:?}");
    assert!(calls[0].contains("write tests"), "calls: {calls:?}");
    assert!(calls[1].contains("write tests"), "calls: {calls:?}");

    let msgs = db.list_messages(&tid).await.unwrap();
    let roles: Vec<_> = msgs.iter().map(|m| m.role.as_str()).collect();
    // No synthetic "continue working" row: the retry replays the same turn.
    assert_eq!(roles, vec!["user", "assistant"], "messages: {roles:?}");
}

#[tokio::test]
async fn thread_send_rate_limit_sends_original_prompt_to_created_session() {
    // `session/new` succeeded but `session/prompt` hit the limit: the
    // session exists, the model never saw the task, so the retry resends
    // the original prompt through `send` rather than "continue working".
    let mut p = RateLimitStubProvider::new(1);
    p.session_before_failure = true;
    let provider = Arc::new(p);
    let (app, db) = make_app_with_provider(provider.clone()).await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;

    let body = send_and_wait(&app, &cookie, &tid, "do the thing").await;
    assert!(body.contains("event: done"), "body: {body}");

    let calls = provider.calls();
    assert_eq!(calls.len(), 2, "calls: {calls:?}");
    assert!(calls[1].contains("do the thing"), "calls: {calls:?}");

    let msgs = db.list_messages(&tid).await.unwrap();
    let roles: Vec<_> = msgs.iter().map(|m| m.role.as_str()).collect();
    assert_eq!(roles, vec!["user", "assistant"], "messages: {roles:?}");

    let thread = db.get_thread(&tid, 1).await.unwrap().unwrap();
    assert_eq!(
        thread.devin_session_id.as_deref(),
        Some("rate-limit-session")
    );
}

#[tokio::test]
async fn thread_send_rate_limit_not_retried_for_other_providers() {
    let provider = Arc::new(RateLimitStubProvider::new(1));
    let (app, db) = make_app_with_provider(provider.clone()).await;
    // Make the user's default provider "opencode" so the new thread runs on
    // it while `provider_for` still returns the injected stub (the command
    // lookup only yields empty for the user's own provider).
    sqlx::query("UPDATE users SET provider_id = 'opencode' WHERE username = 'owner'")
        .execute(db.pool())
        .await
        .unwrap();
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;
    let thread = db.get_thread(&tid, 1).await.unwrap().unwrap();
    assert_eq!(thread.provider_id, "opencode");

    let body = send_and_wait(&app, &cookie, &tid, "hi").await;
    assert!(body.contains("event: error"), "body: {body}");
    assert!(!body.contains("event: rate_limit"), "body: {body}");
    assert_eq!(provider.calls().len(), 1);

    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(msgs.last().unwrap().role, "error");
    assert!(msgs.last().unwrap().content.contains("rate limit"));
}

#[tokio::test]
async fn thread_send_rate_limit_gives_up_after_max_retries() {
    let provider = Arc::new(RateLimitStubProvider::new(
        devinorium::rate_limit::MAX_RETRIES as usize + 3,
    ));
    let (app, db) = make_app_with_provider(provider.clone()).await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;
    db.update_thread_session(&tid, "devin-cli", "existing-session", None)
        .await
        .unwrap();

    let body = send_and_wait(&app, &cookie, &tid, "hi").await;
    assert!(body.contains("event: error"), "body: {body}");
    // One initial call plus MAX_RETRIES retries.
    assert_eq!(
        provider.calls().len(),
        devinorium::rate_limit::MAX_RETRIES as usize + 1
    );

    let msgs = db.list_messages(&tid).await.unwrap();
    assert_eq!(msgs.last().unwrap().role, "error");
}

#[tokio::test]
async fn thread_stop_during_rate_limit_wait_cancels_retry() {
    // The reset is far enough out that the only way the run ends is a stop.
    let (app, db) = make_app_with_provider(Arc::new(LongWaitProvider)).await;
    let cookie = login(&app).await;
    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "T").await;
    db.update_thread_session(&tid, "devin-cli", "existing-session", None)
        .await
        .unwrap();

    let app2 = app.clone();
    let cookie2 = cookie.clone();
    let tid2 = tid.clone();
    let send = tokio::spawn(async move { send_and_wait(&app2, &cookie2, &tid2, "hi").await });

    // Wait until the run snapshot reports a pending retry, then stop it.
    wait_for_run(&app, &cookie, &tid, |b| {
        b.contains("\"rate_limit\":{\"retry_at\"")
    })
    .await;
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            &format!("/api/threads/{tid}/stop"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let body = send.await.unwrap();
    assert!(body.contains("event: stopped"), "body: {body}");
    assert_eq!(LONG_WAIT_CALLS.load(std::sync::atomic::Ordering::SeqCst), 1);

    let run = wait_for_run(&app, &cookie, &tid, |b| {
        b.contains("\"status\":\"stopped\"")
    })
    .await;
    assert!(run.contains("\"rate_limit\":null"), "run: {run}");
}

static LONG_WAIT_CALLS: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);

/// Fails once with a far-future reset so the only way out is a stop.
struct LongWaitProvider;

#[async_trait]
impl Provider for LongWaitProvider {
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
        anyhow::bail!("never started")
    }
    async fn send(&self, _req: SendRequest) -> anyhow::Result<SendResponse> {
        LONG_WAIT_CALLS.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
        anyhow::bail!("acp connection failed: Reached free model rate limit. Your limit will reset in 60 seconds (at 19:00 UTC).")
    }
    async fn health_check(&self) -> anyhow::Result<()> {
        Ok(())
    }
}

// ---------- Builtin orchestrator injection ----------

/// Records the MCP server names handed to the provider on each run.
struct McpSeenProvider {
    seen: std::sync::Mutex<Vec<Vec<String>>>,
}

#[async_trait]
impl Provider for McpSeenProvider {
    fn id(&self) -> &str {
        "stub"
    }
    fn name(&self) -> &str {
        "Stub"
    }
    async fn list_models(&self) -> anyhow::Result<Vec<ModelInfo>> {
        Ok(vec![])
    }
    async fn start(&self, req: StartRequest) -> anyhow::Result<StartResponse> {
        self.seen.lock().unwrap().push(
            req.options
                .mcp_servers
                .iter()
                .map(|s| s.name.clone())
                .collect(),
        );
        if let Some(cb) = &req.options.session_callback {
            cb("mcp-seen-session".into()).await;
        }
        Ok(StartResponse {
            session_id: "mcp-seen-session".into(),
            reply: "ok".into(),
            thinking: String::new(),
            parts: vec![MessagePart::text("ok")],
            title: "T".into(),
            usage: None,
        })
    }
    async fn send(&self, req: SendRequest) -> anyhow::Result<SendResponse> {
        self.seen.lock().unwrap().push(
            req.options
                .mcp_servers
                .iter()
                .map(|s| s.name.clone())
                .collect(),
        );
        Ok(SendResponse {
            reply: "ok".into(),
            thinking: String::new(),
            parts: vec![MessagePart::text("ok")],
            usage: None,
        })
    }
    async fn health_check(&self) -> anyhow::Result<()> {
        Ok(())
    }
}

#[tokio::test]
async fn web_access_settings_endpoint_is_removed() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    for (method, body) in [("GET", ""), ("PUT", r#"{"enabled":false}"#)] {
        let resp = app
            .clone()
            .oneshot(authed(method, "/api/settings/web-access", &cookie, body))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::NOT_FOUND, "{method}");
    }
}

#[tokio::test]
async fn agent_runs_inject_builtin_orchestrator_mcp_server() {
    let provider = Arc::new(McpSeenProvider {
        seen: std::sync::Mutex::new(Vec::new()),
    });
    let (app, _db) = make_app_with_provider(provider.clone()).await;
    let cookie = login(&app).await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "web").await;
    send_prompt(&app, &cookie, &tid, "hi").await;

    let seen = provider.seen.lock().unwrap();
    assert_eq!(seen.len(), 1);
    assert!(
        seen[0].iter().any(|n| n == "devinorium-orchestrator"),
        "expected builtin orchestrator in mcp list, got {seen:?}"
    );
    assert!(
        !seen[0].iter().any(|n| n == "devinorium-browser"),
        "browser automation must not be injected as a separate MCP server"
    );
}

#[tokio::test]
async fn agent_runs_inject_builtin_orchestrator_for_non_owners() {
    let provider = Arc::new(McpSeenProvider {
        seen: std::sync::Mutex::new(Vec::new()),
    });
    let (app, db) = make_app_with_provider(provider.clone()).await;
    let owner_cookie = login(&app).await;
    create_user(&app, &owner_cookie, "carol", "carolpass123").await;
    sqlx::query("UPDATE users SET provider_command = '' WHERE username = 'carol'")
        .execute(db.pool())
        .await
        .unwrap();
    let cookie = login_as(&app, "carol", "carolpass123").await;

    let pid = create_project(&app, &cookie).await;
    let tid = make_thread(&app, &cookie, pid, "web").await;
    send_prompt(&app, &cookie, &tid, "hi").await;

    let seen = provider.seen.lock().unwrap();
    assert_eq!(seen.len(), 1);
    assert!(
        seen[0].iter().any(|n| n == "devinorium-orchestrator"),
        "expected builtin orchestrator in mcp list, got {seen:?}"
    );
}

fn write_fake_gh(dir: &std::path::Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("gh");
    let script = r#"#!/bin/sh
set -e
if [ "$1" = "auth" ] && [ "$2" = "status" ]; then
  host="github.com"
  if [ "$3" = "--hostname" ]; then
    host="$4"
  fi
  if [ -f "$XDG_CONFIG_HOME/token" ] && [ -s "$XDG_CONFIG_HOME/token" ]; then
    echo "$host"
    echo "  Logged in to $host account testuser"
    echo "  - Active account: true"
    exit 0
  else
    echo "$host"
    echo "  x Not logged in to $host"
    exit 1
  fi
fi
if [ "$1" = "auth" ] && [ "$2" = "logout" ]; then
  rm -f "$XDG_CONFIG_HOME/token"
  echo "Logged out of github.com"
  exit 0
fi
if [ "$1" = "api" ]; then
  path="$2"
  case "$path" in
    *"/actions/runs/"*"/jobs"*)
      printf '{"jobs":[{"id":101,"name":"cargo test","status":"in_progress","conclusion":null,"html_url":"https://github.com/o/r/runs/1/job/101","started_at":"2026-01-01T00:00:00Z"},{"id":102,"name":"flutter test","status":"completed","conclusion":"success","workflow_name":"CI","html_url":"https://github.com/o/r/runs/1/job/102","started_at":"2026-01-01T00:00:00Z","completed_at":"2026-01-01T00:01:00Z"}]}\n'
      exit 0
      ;;
    *"/actions/jobs/"*"/logs"*)
      printf 'running tests\nall good\n'
      exit 0
      ;;
    *"/actions/jobs/"*)
      printf '{"id":101,"name":"cargo test","status":"completed","conclusion":"success","html_url":"https://github.com/o/r/runs/1/job/101","started_at":"2026-01-01T00:00:00Z","completed_at":"2026-01-01T00:00:30Z"}\n'
      exit 0
      ;;
    *"/pulls/"*"/files"*)
      printf '[{"filename":"src/main.rs","status":"modified","patch":"@@ -1 +1 @@\\n-old\\n+new"}]\n'
      exit 0
      ;;
    *"/pulls/"*"/comments"*)
      printf '[{"id":1,"body":"lgtm","html_url":"https://github.com/o/r/pull/7#comment-1","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z","user":{"login":"reviewer","avatar_url":"https://a/u.png"}}]\n'
      exit 0
      ;;
    *"/pulls/"*"/merge"*)
      printf '{"sha":"abc","merged":true,"message":"ok"}\n'
      exit 0
      ;;
    *"/pulls/"*)
      prn=$(echo "$path" | sed -n 's|.*pulls/\([0-9]*\).*|\1|p')
      printf '{"number":%s,"title":"a pr","state":"open","draft":false,"mergeable":true,"html_url":"https://github.com/o/r/pull/%s","node_id":"PR_1","head":{"ref":"feature","sha":"deadbeef"},"base":{"ref":"main","sha":"beefdead"},"user":{"login":"author","avatar_url":"https://a/u.png"},"created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-02T00:00:00Z"}\n' "$prn" "$prn"
      exit 0
      ;;
    *"/pulls"*)
      printf '[{"number":7,"title":"a pr","state":"open","head":{"ref":"feature"},"base":{"ref":"main"},"html_url":"https://github.com/o/r/pull/7"}]\n'
      exit 0
      ;;
    *"/actions/runs"*)
      printf '{"workflow_runs":[{"id":42,"status":"completed","conclusion":"success","name":"CI","html_url":"https://github.com/o/r/actions/runs/42","head_branch":"feature","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-02T00:00:00Z"}]}\n'
      exit 0
      ;;
    *"/issues/"*"/comments"*)
      printf '[]\n'
      exit 0
      ;;
    *"/issues/"*)
      printf '{"number":3,"title":"a bug","state":"open","html_url":"https://github.com/o/r/issues/3","labels":[{"name":"bug"}],"user":{"login":"reporter","avatar_url":""},"created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-02T00:00:00Z"}\n'
      exit 0
      ;;
    *"/issues"*)
      printf '[{"number":3,"title":"a bug","state":"open","html_url":"https://github.com/o/r/issues/3","labels":[{"name":"bug"}]}]\n'
      exit 0
      ;;
    *"/contents/"*)
      printf '{"name":"f.txt","content":"aGVsbG8=","encoding":"base64","size":5}\n'
      exit 0
      ;;
  esac
  host="github.com"
  if [ "$3" = "--hostname" ]; then
    host="$4"
  fi
  printf '{"host":"%s","path":"%s"}\n' "$host" "$path"
  exit 0
fi
echo "unknown gh command: $*" >&2
exit 1
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

fn write_gh_token_file(config_root: &std::path::Path, user_id: i64) {
    let token_file = config_root
        .join("gh")
        .join(user_id.to_string())
        .join(".config")
        .join("token");
    std::fs::create_dir_all(token_file.parent().unwrap()).unwrap();
    std::fs::write(&token_file, "gho-test").unwrap();
}

#[tokio::test]
async fn git_connections_github_login_and_logout() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let gh = write_fake_gh(&home);
    state.git_remote = Arc::new(GitRemoteService::with_bins(home.clone(), None, Some(gh)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/git-connections", &cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    let list = serde_json::from_str::<Vec<serde_json::Value>>(&body).unwrap();
    let github = list.iter().find(|c| c["id"] == "github").unwrap();
    assert!(github["enabled"].as_bool().unwrap());
    assert!(!github["authed"].as_bool().unwrap());
    assert!(!github["coming_soon"].as_bool().unwrap());

    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/git-connections/github", &cookie, "{}"))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

    write_gh_token_file(&home, 1);

    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/git-connections/github", &cookie, "{}"))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["id"], "github");
    assert_eq!(v["host"], "github.com");
    assert_eq!(v["account"], "testuser");
    assert!(v["authed"].as_bool().unwrap());

    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            "/api/git-connections/github",
            &cookie,
            r#"{"hostname":"github.com"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NO_CONTENT);
}

#[tokio::test]
async fn git_connections_github_routes_require_owner() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let gh = write_fake_gh(&home);
    state.git_remote = Arc::new(GitRemoteService::with_bins(home, None, Some(gh)));

    let app = devinorium::build_app(state);
    let owner_cookie = login(&app).await;
    create_user(&app, &owner_cookie, "mallory2", "mallorypass123").await;
    let cookie = login_as(&app, "mallory2", "mallorypass123").await;

    for (method, uri, body) in [
        ("POST", "/api/git-connections/github", "{}"),
        ("DELETE", "/api/git-connections/github", "{}"),
        (
            "GET",
            "/api/git-connections/github/proxy?path=repos/o/r",
            "",
        ),
        (
            "GET",
            "/api/git-connections/github/pipelines?project=o/r&iid=1",
            "",
        ),
        (
            "POST",
            "/api/git-connections/github/pipelines/cancel",
            r#"{"project":"o/r","pipeline_id":42}"#,
        ),
        (
            "POST",
            "/api/git-connections/github/merge-requests/actions",
            r#"{"project":"o/r","iid":1,"action":"merge"}"#,
        ),
        (
            "POST",
            "/api/git-connections/github/issues/actions",
            r#"{"project":"o/r","iid":1,"action":"close"}"#,
        ),
    ] {
        let status = request_status(app.clone(), &cookie, method, uri, body).await;
        assert_eq!(status, StatusCode::FORBIDDEN, "{method} {uri}");
    }

    let status = request_status(app, &owner_cookie, "GET", "/api/git-connections", "").await;
    assert_eq!(status, StatusCode::OK);
}

#[tokio::test]
async fn git_connections_github_proxy_forwards_and_rejects() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let gh = write_fake_gh(&home);
    state.git_remote = Arc::new(GitRemoteService::with_bins(home, None, Some(gh)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/git-connections/github/proxy?path=repos%2Fowner%2Frepo&hostname=corp.ghe.com",
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["host"], "corp.ghe.com");
    assert_eq!(v["path"], "repos/owner/repo");

    // Non-repository paths are refused.
    for path in [
        "projects/foo",
        "user/repos",
        "graphqlx",
        "/repos/o/r",
        "repos/o/../r",
    ] {
        let uri = format!("/api/git-connections/github/proxy?path={path}");
        let resp = app
            .clone()
            .oneshot(authed("GET", &uri, &cookie, ""))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::BAD_REQUEST, "{uri}");
    }
}

#[tokio::test]
async fn git_connections_github_pipelines_jobs_and_logs() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let gh = write_fake_gh(&home);
    state.git_remote = Arc::new(GitRemoteService::with_bins(home, None, Some(gh)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/git-connections/github/pipelines?project=o%2Fr&iid=7",
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let runs = serde_json::from_str::<Vec<serde_json::Value>>(&body).unwrap();
    assert_eq!(runs.len(), 1);
    assert_eq!(runs[0]["id"], 42);
    assert_eq!(runs[0]["status"], "success");
    assert_eq!(runs[0]["name"], "CI");
    assert_eq!(runs[0]["ref_name"], "feature");

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/git-connections/github/pipelines/jobs?project=o%2Fr&pipeline_id=42",
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let jobs = serde_json::from_str::<Vec<serde_json::Value>>(&body).unwrap();
    assert_eq!(jobs.len(), 2);
    assert_eq!(jobs[0]["status"], "running");
    assert_eq!(jobs[1]["status"], "success");
    assert_eq!(jobs[1]["stage"], "CI");

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/git-connections/github/pipelines/jobs/logs?project=o%2Fr&job_id=101",
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["job"]["id"], 101);
    assert_eq!(v["job"]["status"], "success");
    assert!(v["trace"].as_str().unwrap().contains("all good"));
}

#[tokio::test]
async fn git_connections_github_cancel_pipeline_accepts_valid_request() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let gh = write_fake_gh(&home);
    state.git_remote = Arc::new(GitRemoteService::with_bins(home, None, Some(gh)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/git-connections/github/pipelines/cancel",
            &cookie,
            r#"{"project":"o/r","pipeline_id":42,"hostname":"github.com"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NO_CONTENT);
}

#[tokio::test]
async fn git_connections_github_cancel_pipeline_rejects_invalid_input() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let gh = write_fake_gh(&home);
    state.git_remote = Arc::new(GitRemoteService::with_bins(home, None, Some(gh)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    for body in [
        r#"{"project":"","pipeline_id":42}"#,
        r#"{"project":"o/r","pipeline_id":0}"#,
    ] {
        let resp = app
            .clone()
            .oneshot(authed(
                "POST",
                "/api/git-connections/github/pipelines/cancel",
                &cookie,
                body,
            ))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::BAD_REQUEST, "{body}");
    }
}

fn write_echoing_gh(dir: &std::path::Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("gh");
    let script = r#"#!/bin/sh
if [ "$1" = "api" ]; then
  printf '{"args":"%s"}
' "$*"
  exit 0
fi
echo "unknown gh command: $*" >&2
exit 1
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

#[tokio::test]
async fn git_connections_github_issue_action_closes_issue() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let gh = write_echoing_gh(&home);
    state.git_remote = Arc::new(GitRemoteService::with_bins(home, None, Some(gh)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let body = r#"{"project":"o/r","iid":7,"action":"close","hostname":"corp.ghe.com"}"#;
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/git-connections/github/issues/actions",
            &cookie,
            body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let args = v["args"].as_str().unwrap();
    assert!(args.contains("repos/o/r/issues/7"));
    assert!(args.contains("--method PATCH"));
    assert!(args.contains("--field state=closed"));
    assert!(args.contains("--hostname corp.ghe.com"));
}

#[tokio::test]
async fn git_connections_github_merge_request_actions() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let gh = write_fake_gh(&home);
    state.git_remote = Arc::new(GitRemoteService::with_bins(home, None, Some(gh)));

    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    for action in ["merge", "close", "reopen"] {
        let body = format!(r#"{{"project":"o/r","iid":7,"action":"{action}"}}"#);
        let resp = app
            .clone()
            .oneshot(authed(
                "POST",
                "/api/git-connections/github/merge-requests/actions",
                &cookie,
                &body,
            ))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::OK, "{action}");
    }

    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/git-connections/github/merge-requests/actions",
            &cookie,
            r#"{"project":"o/r","iid":0,"action":"merge"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

async fn make_github_project(app: &Router, cookie: &str, repo: &std::path::Path) -> i64 {
    let mut remote = std::process::Command::new("git");
    remote
        .args(["remote", "add", "origin", "git@github.com:owner/repo.git"])
        .current_dir(repo);
    assert!(remote.output().unwrap().status.success());
    create_git_project(app, cookie, repo).await
}

#[tokio::test]
async fn git_remote_info_and_lists_for_github_remote() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let gh = write_fake_gh(&home);
    state.git_remote = Arc::new(GitRemoteService::with_bins(home, None, Some(gh)));
    let app = devinorium::build_app(state);

    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = make_github_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/remote"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["provider"], "github");
    assert_eq!(v["hostname"], "github.com");
    assert_eq!(v["project_path"], "owner/repo");
    assert_eq!(v["web_url"], "https://github.com/owner/repo");

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/merge-requests"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let prs = serde_json::from_str::<Vec<serde_json::Value>>(&body).unwrap();
    assert_eq!(prs.len(), 1);
    assert_eq!(prs[0]["provider"], "github");
    assert_eq!(prs[0]["iid"], 7);
    assert_eq!(prs[0]["web_url"], "https://github.com/o/r/pull/7");

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/issues"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let issues = serde_json::from_str::<Vec<serde_json::Value>>(&body).unwrap();
    assert_eq!(issues.len(), 1);
    assert_eq!(issues[0]["iid"], 3);
    assert_eq!(issues[0]["web_url"], "https://github.com/o/r/issues/3");
}

#[tokio::test]
async fn git_merge_request_for_branch_returns_github_pull_request() {
    let (mut state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let gh = write_fake_gh(&home);
    state.git_remote = Arc::new(GitRemoteService::with_bins(home, None, Some(gh)));
    let app = devinorium::build_app(state);

    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = make_github_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/merge-request?branch=feature"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["provider"], "github");
    assert_eq!(v["iid"], 7);
    assert_eq!(v["source_branch"], "feature");
    assert_eq!(v["target_branch"], "main");
    assert_eq!(v["web_url"], "https://github.com/o/r/pull/7");
}

#[tokio::test]
async fn git_remote_info_rejects_non_host_remote() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = create_git_project(&app, &cookie, &repo).await;

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{pid}/git/remote"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn thread_link_github_pull_request_validates_and_persists() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = make_github_project(&app, &cookie, &repo).await;
    let tid = make_thread(&app, &cookie, pid, "github link test").await;

    let url = "https://github.com/owner/repo/pull/9";
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            &format!(r#"{{"linked_mr":"{url}"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(authed("GET", &format!("/api/threads/{tid}"), &cookie, ""))
        .await
        .unwrap();
    let body = body_str(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    let linked = &v["thread"]["linked_mr"];
    assert_eq!(linked["provider"], "github");
    assert_eq!(linked["hostname"], "github.com");
    assert_eq!(linked["project_path"], "owner/repo");
    assert_eq!(linked["iid"], 9);
    assert_eq!(linked["web_url"], url);
}

#[tokio::test]
async fn thread_link_rejects_cross_host_provider_mix() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    let tmp = tempfile::tempdir().unwrap();
    let repo = tmp.path().join("repo");
    init_git_repo(&repo);
    let pid = make_github_project(&app, &cookie, &repo).await;
    let tid = make_thread(&app, &cookie, pid, "mismatched link").await;

    // A GitLab-shaped URL on github.com resolves to a different provider and
    // must not be linked to a GitHub repository.
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            r#"{"linked_mr":"https://github.com/owner/repo/-/merge_requests/9"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

// ---- Plugins ----

fn write_test_plugin(root: &Path, name: &str) {
    let dir = root.join(name);
    std::fs::create_dir_all(dir.join("commands")).unwrap();
    std::fs::write(
        dir.join("plugin.json"),
        format!(r#"{{"name":"{name}","version":"1.0.0","description":"test plugin"}}"#),
    )
    .unwrap();
    std::fs::write(
        dir.join("commands").join("hi.md"),
        "---\ndescription: hi\n---\nhi body\n",
    )
    .unwrap();
}

#[tokio::test]
async fn plugins_lifecycle_install_list_toggle_uninstall() {
    let (state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let src = tempfile::tempdir().unwrap();
    write_test_plugin(src.path(), "demo");

    // Nothing installed yet.
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/plugins", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(body["plugins"].as_array().unwrap().len(), 0);

    // Install from a local path links the directory.
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/plugins/install",
            &cookie,
            &format!(
                r#"{{"source":{}}}"#,
                serde_json::to_string(&src.path().join("demo").to_string_lossy().to_string())
                    .unwrap()
            ),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(body["installed"], serde_json::json!(["demo"]));

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/plugins", &cookie, ""))
        .await
        .unwrap();
    let body: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    let plugin = &body["plugins"][0];
    assert_eq!(plugin["name"], "demo");
    assert_eq!(plugin["enabled"], true);
    assert_eq!(plugin["manageable"], true);
    assert_eq!(plugin["commands"], serde_json::json!(["hi"]));

    // Toggle off, then back on.
    let resp = app
        .clone()
        .oneshot(authed(
            "PUT",
            "/api/plugins/demo/enabled",
            &cookie,
            r#"{"enabled":false}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/plugins", &cookie, ""))
        .await
        .unwrap();
    let body: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(body["plugins"][0]["enabled"], false);

    // Update on a non-git install fails cleanly.
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/plugins/demo/update", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

    // Uninstall removes it; the linked source survives.
    let resp = app
        .clone()
        .oneshot(authed("DELETE", "/api/plugins/demo", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    assert!(src.path().join("demo/commands/hi.md").exists());
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/plugins", &cookie, ""))
        .await
        .unwrap();
    let body: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(body["plugins"].as_array().unwrap().len(), 0);
    let _ = home;
}

#[tokio::test]
async fn plugins_endpoints_are_owner_only() {
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;
    create_user(&app, &cookie, "bob", "bobsecret123").await;
    let bob_cookie = login_as(&app, "bob", "bobsecret123").await;

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/plugins", &bob_cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::FORBIDDEN);
    for (method, uri) in [
        ("POST", "/api/plugins/install"),
        ("PUT", "/api/plugins/demo/enabled"),
        ("POST", "/api/plugins/demo/update"),
        ("DELETE", "/api/plugins/demo"),
    ] {
        let body = if method == "PUT" {
            r#"{"enabled":true}"#
        } else if method == "POST" && uri == "/api/plugins/install" {
            r#"{"source":"/tmp/x"}"#
        } else {
            ""
        };
        let resp = app
            .clone()
            .oneshot(authed(method, uri, &bob_cookie, body))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::FORBIDDEN, "{method} {uri}");
    }
}

#[tokio::test]
async fn plugins_list_includes_project_scope_with_cwd() {
    let (state, _db) = app_state().await;
    let home = state.config.home_dir.clone();
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let proj = tempfile::tempdir().unwrap();
    write_test_plugin(&proj.path().join(".devinorium/plugins"), "projplug");

    let uri = format!(
        "/api/plugins?cwd={}",
        urlencoding(&proj.path().to_string_lossy())
    );
    let resp = app
        .clone()
        .oneshot(authed("GET", &uri, &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    let plugin = &body["plugins"][0];
    assert_eq!(plugin["name"], "projplug");
    assert_eq!(plugin["source"], "project");
    assert_eq!(plugin["manageable"], false);

    // A missing cwd is rejected rather than silently ignored.
    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/plugins?cwd=/nonexistent/xyz",
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
    let _ = home;
}

#[tokio::test]
async fn isolated_workspaces_stay_off_until_enabled() {
    std::env::set_var("DEVINORIUM_INCUS_AUTOINSTALL", "0");
    let (app, _db) = make_app().await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/auth/me", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let me = serde_json::from_str::<serde_json::Value>(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(me["isolated_workspaces_enabled"], false);
    assert_eq!(me["default_thread_isolation"], "isolated");

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            "/api/isolated-workspaces/status",
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let status =
        serde_json::from_str::<serde_json::Value>(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(status["user_enabled"], false);
    assert!(status["can_enable"].is_boolean());
    assert!(status["reason"].is_string());
    assert!(status["nodes"].is_array());

    let project = create_project(&app, &cookie).await;
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/threads",
            &cookie,
            &format!(r#"{{"project_id":{project},"title":"iso","isolation":"isolated"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let thread =
        serde_json::from_str::<serde_json::Value>(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(thread["isolation"], "host");
    assert_eq!(thread["workspace_state"], "absent");
    let tid = thread["id"].as_str().unwrap();

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{tid}"),
            &cookie,
            r#"{"isolation":"isolated"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
    let body = body_str(resp.into_body()).await;
    assert!(
        body.contains("isolated workspaces are disabled"),
        "body: {body}"
    );

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            "/api/auth/me",
            &cookie,
            r#"{"default_thread_isolation":"isolated"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

    if status["can_enable"] == false {
        let resp = app
            .clone()
            .oneshot(authed(
                "PATCH",
                "/api/auth/me",
                &cookie,
                r#"{"isolated_workspaces_enabled":true}"#,
            ))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
        let body = body_str(resp.into_body()).await;
        assert!(
            body.contains("Needs a Linux machine with Incus."),
            "body: {body}"
        );
    }
}

fn urlencoding(s: &str) -> String {
    s.chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || matches!(c, '-' | '_' | '.' | '~') {
                c.to_string()
            } else {
                format!("%{:02X}", c as u32)
            }
        })
        .collect()
}
