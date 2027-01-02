#![cfg(test)]

use std::sync::Arc;

use async_trait::async_trait;
use axum::body::{to_bytes, Body};
use axum::http::{header, Request, StatusCode};
use axum::Router;
use tower::ServiceExt;

use devinorium::{
    auth,
    config::Config,
    db,
    git::{GitRemoteService, GitService},
    providers::{ModelInfo, Provider, SendRequest, SendResponse, StartRequest, StartResponse},
    AppState,
};

struct StubProvider {
    delay_ms: u64,
}

async fn wait_cancelled(flag: Arc<std::sync::atomic::AtomicBool>) {
    while !flag.load(std::sync::atomic::Ordering::SeqCst) {
        tokio::time::sleep(std::time::Duration::from_millis(20)).await;
    }
}

async fn wait_delay(delay_ms: u64, cancel: Option<Arc<std::sync::atomic::AtomicBool>>) {
    if delay_ms == 0 {
        return;
    }
    let delay = tokio::time::sleep(std::time::Duration::from_millis(delay_ms));
    if let Some(cancel) = cancel {
        tokio::select! {
            _ = delay => {}
            _ = wait_cancelled(cancel) => {}
        }
    } else {
        delay.await;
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
        Ok(Vec::new())
    }

    async fn start(&self, req: StartRequest) -> anyhow::Result<StartResponse> {
        wait_delay(self.delay_ms, req.options.cancel_signal.clone()).await;
        if req
            .options
            .cancel_signal
            .as_ref()
            .is_some_and(|cancel| cancel.load(std::sync::atomic::Ordering::SeqCst))
        {
            anyhow::bail!("stopped by user");
        }
        let session_id = "stub-session".to_string();
        if let Some(callback) = &req.options.session_callback {
            callback(session_id.clone()).await;
        }
        let reply = format!("echo: {}", req.prompt);
        Ok(StartResponse {
            session_id,
            parts: vec![devinorium::providers::MessagePart::text(&reply)],
            reply,
            thinking: String::new(),
            title: "Stub thread".into(),
            usage: None,
        })
    }

    async fn send(&self, req: SendRequest) -> anyhow::Result<SendResponse> {
        wait_delay(self.delay_ms, req.options.cancel_signal.clone()).await;
        if req
            .options
            .cancel_signal
            .as_ref()
            .is_some_and(|cancel| cancel.load(std::sync::atomic::Ordering::SeqCst))
        {
            anyhow::bail!("stopped by user");
        }
        let reply = format!("echo: {}", req.prompt);
        Ok(SendResponse {
            parts: vec![devinorium::providers::MessagePart::text(&reply)],
            reply,
            thinking: String::new(),
            usage: None,
        })
    }

    async fn health_check(&self) -> anyhow::Result<()> {
        Ok(())
    }
}

async fn app_state(delay_ms: u64) -> (AppState, db::Db) {
    let dir = tempfile::tempdir().expect("tempdir").keep();
    let db_url = format!("sqlite:{}?mode=rwc", dir.join("orch.db").display());
    let database = db::Db::connect(&db_url).await.expect("db connect");
    auth::bootstrap::run(&database, "owner", "supersecret123")
        .await
        .expect("bootstrap");
    sqlx::query("UPDATE users SET provider_command = '' WHERE username = 'owner'")
        .execute(database.pool())
        .await
        .unwrap();
    let home_dir = dir.join("home");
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
        max_body_bytes: 2 * 1024 * 1024,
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
        provider: Arc::new(StubProvider { delay_ms }),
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
        browser_sessions: devinorium::browser_sessions::BrowserSessions::default(),
        computer: devinorium::computer::ComputerUse::new(),
        tunnels: devinorium::federation_tunnel::TunnelRegistry::default(),
        ssh_transports: devinorium::ssh_transport::SshTransportRegistry::default(),
        machine_sharing: devinorium::machine_sharing::MachineSharing::default(),
        local_webui: devinorium::local_webui::LocalWebuiControl::default(),
        speech: devinorium::speech::SpeechService::production(
            &cfg,
            database.clone(),
            reqwest::Client::new(),
        ),
    };
    (state, database)
}

async fn seed_parent(
    state: &AppState,
    permission_mode: &str,
    interaction_mode: &str,
) -> (db::UserRow, db::ProjectRow, db::ThreadRow, String) {
    let user = state
        .db
        .get_user_by_username("owner")
        .await
        .unwrap()
        .unwrap();
    let project = state
        .db
        .create_project(db::NewProject {
            user_id: user.id,
            name: "owner project".into(),
            path: state
                .config
                .home_dir
                .join("project")
                .to_string_lossy()
                .into(),
            position: 0,
            project_type: "folder".into(),
            node_id: None,
        })
        .await
        .unwrap();
    let thread = state
        .db
        .create_thread(db::NewThread {
            id: uuid::Uuid::new_v4().to_string(),
            user_id: user.id,
            project_id: project.id,
            thread_group_id: None,
            title: "parent".into(),
            title_user_set: true,
            provider_id: "devin-cli".into(),
            model: "stub-1".into(),
            permission_mode: permission_mode.into(),
            reasoning_effort: String::new(),
            permissions: None,
            branch: None,
            worktree_path: None,
            env_mode: "local".into(),
            linked_mr: None,
            node_id: None,
        })
        .await
        .unwrap();
    state
        .db
        .add_message(db::NewMessage {
            thread_id: thread.id.clone(),
            role: "user".into(),
            content: "parent prompt".into(),
            thinking: None,
            parts: "[]".into(),
            attachments: "[]".into(),
            model: String::new(),
            client_message_id: None,
        })
        .await
        .unwrap();
    let token = state.orchestration_grants.create(
        user.id,
        thread.id.clone(),
        "run-1".into(),
        permission_mode.into(),
        interaction_mode.into(),
        None,
    );
    (user, project, thread, token)
}

async fn orchestrate(
    app: &Router,
    token: &str,
    tool: &str,
    arguments: serde_json::Value,
) -> (StatusCode, serde_json::Value) {
    let response = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/internal/orchestration/call")
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header(header::AUTHORIZATION, format!("Bearer {token}"))
                .header(header::CONTENT_TYPE, "application/json")
                .body(Body::from(
                    serde_json::json!({"tool": tool, "arguments": arguments}).to_string(),
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    let status = response.status();
    let body = to_bytes(response.into_body(), 1024 * 1024).await.unwrap();
    let value = serde_json::from_slice(&body).unwrap_or_else(|_| serde_json::json!({}));
    (status, value)
}

async fn login(app: &Router) -> String {
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/auth/login")
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header(header::CONTENT_TYPE, "application/json")
                .body(Body::from(
                    r#"{"username":"owner","password":"supersecret123"}"#,
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    resp.headers()["set-cookie"]
        .to_str()
        .unwrap()
        .split(';')
        .next()
        .unwrap()
        .to_string()
}

async fn create_alice(db: &db::Db) -> db::UserRow {
    db.create_user(db::NewUser {
        username: "alice".into(),
        password_hash: "x".into(),
        is_owner: false,
    })
    .await
    .unwrap()
}

async fn create_project_for(db: &db::Db, user_id: i64, name: &str) -> db::ProjectRow {
    db.create_project(db::NewProject {
        user_id,
        name: name.into(),
        path: format!("/tmp/{name}"),
        position: 0,
        project_type: "folder".into(),
        node_id: None,
    })
    .await
    .unwrap()
}

async fn create_thread_for(
    db: &db::Db,
    user_id: i64,
    project_id: i64,
    title: &str,
) -> db::ThreadRow {
    db.create_thread(db::NewThread {
        id: uuid::Uuid::new_v4().to_string(),
        user_id,
        project_id,
        thread_group_id: None,
        title: title.into(),
        title_user_set: true,
        provider_id: "devin-cli".into(),
        model: "stub-1".into(),
        permission_mode: "normal".into(),
        reasoning_effort: String::new(),
        permissions: None,
        branch: None,
        worktree_path: None,
        env_mode: "local".into(),
        linked_mr: None,
        node_id: None,
    })
    .await
    .unwrap()
}

#[tokio::test]
async fn invalid_tokens_are_rejected() {
    let (state, _) = app_state(0).await;
    let app = devinorium::build_app(state);
    let (status, _) = orchestrate(
        &app,
        "dorc_invalid",
        "devinorium_project_list",
        serde_json::json!({}),
    )
    .await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn reads_are_user_scoped_and_redacted() {
    let (state, database) = app_state(0).await;
    let app = devinorium::build_app(state.clone());
    let (owner, project, parent, token) = seed_parent(&state, "smart", "code").await;
    let alice = create_alice(&database).await;
    let alice_project = create_project_for(&database, alice.id, "alice project").await;
    let alice_thread =
        create_thread_for(&database, alice.id, alice_project.id, "alice thread").await;
    let secret = format!("dorc_{}", "b".repeat(64));
    database
        .add_message(db::NewMessage {
            thread_id: parent.id.clone(),
            role: "assistant".into(),
            content: format!("token {secret}"),
            thinking: None,
            parts: "[]".into(),
            attachments: "[]".into(),
            model: "stub-1".into(),
            client_message_id: None,
        })
        .await
        .unwrap();

    let (status, value) = orchestrate(
        &app,
        &token,
        "devinorium_project_list",
        serde_json::json!({"limit": 50}),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    let names: Vec<&str> = value["projects"]
        .as_array()
        .unwrap()
        .iter()
        .filter_map(|project| project["name"].as_str())
        .collect();
    assert!(names.contains(&"owner project"));
    assert!(!names.contains(&"alice project"));

    let (status, value) = orchestrate(
        &app,
        &token,
        "devinorium_thread_read",
        serde_json::json!({"thread_id": alice_thread.id}),
    )
    .await;
    assert_eq!(status, StatusCode::NOT_FOUND);
    assert_eq!(value["error"]["code"], "not_found");

    let (status, value) = orchestrate(
        &app,
        &token,
        "devinorium_thread_search",
        serde_json::json!({"query": "token"}),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    let raw = value.to_string();
    assert!(!raw.contains(&secret));
    assert!(raw.contains("dorc_[redacted]"));

    let cookie = login(&app).await;
    let response = app
        .clone()
        .oneshot(
            Request::builder()
                .method("GET")
                .uri(format!("/api/threads/{}?include_messages=true", parent.id))
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header(header::COOKIE, cookie)
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(response.status(), StatusCode::OK);
    let body = to_bytes(response.into_body(), 1024 * 1024).await.unwrap();
    let transcript = String::from_utf8(body.to_vec()).unwrap();
    assert!(!transcript.contains(&secret));
    assert!(transcript.contains("dorc_[redacted]"));
    assert_eq!(owner.username, "owner");
    assert_eq!(project.name, "owner project");
}

#[tokio::test]
async fn owner_only_control_plane_mutations_are_not_exposed() {
    let (state, _) = app_state(0).await;
    let app = devinorium::build_app(state.clone());
    let (_, _, _, token) = seed_parent(&state, "smart", "code").await;

    for tool in [
        "devinorium_machine_update",
        "devinorium_node_update",
        "devinorium_federation_pair",
    ] {
        let (status, value) = orchestrate(&app, &token, tool, serde_json::json!({})).await;
        assert_eq!(status, StatusCode::BAD_REQUEST, "{value}");
        assert_eq!(value["error"]["code"], "bad_request");
    }
}

#[tokio::test]
async fn computer_tools_are_owner_only() {
    let (state, database) = app_state(0).await;
    let app = devinorium::build_app(state.clone());
    let alice = create_alice(&database).await;
    let project = create_project_for(&database, alice.id, "alice project").await;
    let thread = create_thread_for(&database, alice.id, project.id, "alice thread").await;
    let token = state.orchestration_grants.create(
        alice.id,
        thread.id,
        "run-alice".into(),
        "smart".into(),
        "code".into(),
        None,
    );

    let (status, value) = orchestrate(
        &app,
        &token,
        "devinorium_computer_status",
        serde_json::json!({}),
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);
    assert_eq!(value["error"]["code"], "forbidden");
}

#[tokio::test]
async fn hub_rejects_computer_tools_for_node_bound_threads() {
    let (state, _) = app_state(0).await;
    let app = devinorium::build_app(state.clone());
    let (owner, _, parent, _) = seed_parent(&state, "smart", "code").await;
    let token = state.orchestration_grants.create(
        owner.id,
        parent.id,
        "run-node".into(),
        "smart".into(),
        "code".into(),
        Some("node-id".into()),
    );

    let (status, value) = orchestrate(
        &app,
        &token,
        "devinorium_computer_status",
        serde_json::json!({}),
    )
    .await;
    assert_eq!(status, StatusCode::CONFLICT);
    assert_eq!(value["error"]["code"], "conflict");
}

#[tokio::test]
async fn computer_tools_follow_the_persisted_server_setting() {
    let (state, database) = app_state(0).await;
    let app = devinorium::build_app(state.clone());
    let (_, _, _, token) = seed_parent(&state, "smart", "code").await;
    database.set_computer_use_enabled(false).await.unwrap();

    let (status, value) = orchestrate(
        &app,
        &token,
        "devinorium_computer_move",
        serde_json::json!({"x": 1, "y": 2}),
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);
    assert_eq!(value["error"]["code"], "computer_disabled");
}

async fn add_missing_command_provider(database: &db::Db, id: &str) {
    sqlx::query(
        "INSERT INTO provider_instances
         (id, driver, display_name, enabled, command_path, command_args, environment, config, icon, accent_color, sort_order, builtin)
         VALUES (?, 'acp', ?, 1, 'missing-orchestration-test-provider', '[]', '[]', '{\"customModels\":[]}', '', '', 98, 0)",
    )
    .bind(id)
    .bind(id)
    .execute(database.pool())
    .await
    .unwrap();
}

async fn use_parent_provider(database: &db::Db, thread_id: &str, provider: &str, model: &str) {
    sqlx::query("UPDATE threads SET provider_id = ?, model = ? WHERE id = ?")
        .bind(provider)
        .bind(model)
        .bind(thread_id)
        .execute(database.pool())
        .await
        .unwrap();
}

#[tokio::test]
async fn launch_inherits_parent_provider_and_model_by_default() {
    let (state, database) = app_state(0).await;
    let app = devinorium::build_app(state.clone());
    let (_, _, parent, token) = seed_parent(&state, "smart", "code").await;
    add_missing_command_provider(&database, "parent-agent").await;
    use_parent_provider(&database, &parent.id, "parent-agent", "parent-model").await;

    let (status, launched) = orchestrate(
        &app,
        &token,
        "devinorium_thread_launch",
        serde_json::json!({"prompt": "inherit settings"}),
    )
    .await;

    assert_eq!(status, StatusCode::OK, "{launched}");
    assert_eq!(launched["thread"]["provider_id"], "parent-agent");
    assert_eq!(launched["thread"]["model"], "parent-model");
}

#[tokio::test]
async fn launch_inherits_an_empty_parent_model_exactly() {
    let (state, database) = app_state(0).await;
    let app = devinorium::build_app(state.clone());
    let (owner, _, parent, token) = seed_parent(&state, "smart", "code").await;
    add_missing_command_provider(&database, "parent-agent").await;
    sqlx::query("UPDATE users SET provider_id = 'parent-agent' WHERE id = ?")
        .bind(owner.id)
        .execute(database.pool())
        .await
        .unwrap();
    use_parent_provider(&database, &parent.id, "parent-agent", "").await;

    let (status, launched) = orchestrate(
        &app,
        &token,
        "devinorium_thread_launch",
        serde_json::json!({"prompt": "inherit empty model"}),
    )
    .await;

    assert_eq!(status, StatusCode::OK, "{launched}");
    assert_eq!(launched["thread"]["provider_id"], "parent-agent");
    assert_eq!(launched["thread"]["model"], "");
}

#[tokio::test]
async fn launch_explicit_model_keeps_the_parent_provider() {
    let (state, database) = app_state(0).await;
    let app = devinorium::build_app(state.clone());
    let (_, _, parent, token) = seed_parent(&state, "smart", "code").await;
    add_missing_command_provider(&database, "parent-agent").await;
    use_parent_provider(&database, &parent.id, "parent-agent", "parent-model").await;

    let (status, launched) = orchestrate(
        &app,
        &token,
        "devinorium_thread_launch",
        serde_json::json!({"prompt": "chosen model", "model": "chosen-model"}),
    )
    .await;

    assert_eq!(status, StatusCode::OK, "{launched}");
    assert_eq!(launched["thread"]["provider_id"], "parent-agent");
    assert_eq!(launched["thread"]["model"], "chosen-model");
}

#[tokio::test]
async fn launch_explicit_provider_does_not_carry_the_parent_model() {
    let (state, database) = app_state(0).await;
    let app = devinorium::build_app(state.clone());
    let (_, _, parent, token) = seed_parent(&state, "smart", "code").await;
    add_missing_command_provider(&database, "parent-agent").await;
    add_missing_command_provider(&database, "other-agent").await;
    use_parent_provider(&database, &parent.id, "parent-agent", "parent-model").await;

    let (status, launched) = orchestrate(
        &app,
        &token,
        "devinorium_thread_launch",
        serde_json::json!({"prompt": "chosen provider", "provider_id": "other-agent"}),
    )
    .await;

    assert_eq!(status, StatusCode::OK, "{launched}");
    assert_eq!(launched["thread"]["provider_id"], "other-agent");
    assert_eq!(launched["thread"]["model"], "");
}

#[tokio::test]
async fn delegated_task_inherits_parent_provider_and_model_by_default() {
    let (state, database) = app_state(0).await;
    let app = devinorium::build_app(state.clone());
    let (_, _, parent, token) = seed_parent(&state, "smart", "code").await;
    add_missing_command_provider(&database, "parent-agent").await;
    use_parent_provider(&database, &parent.id, "parent-agent", "parent-model").await;

    let (status, delegated) = orchestrate(
        &app,
        &token,
        "devinorium_delegate_task",
        serde_json::json!({"objective": "inherit settings"}),
    )
    .await;

    assert_eq!(status, StatusCode::OK, "{delegated}");
    let thread_id = delegated["task"]["thread_id"].as_str().unwrap();
    let thread = database
        .get_thread(thread_id, parent.user_id)
        .await
        .unwrap()
        .unwrap();
    assert_eq!(thread.provider_id, "parent-agent");
    assert_eq!(thread.model, "parent-model");
}

#[tokio::test]
async fn mode_ceilings_deny_widening() {
    let (state, _) = app_state(0).await;
    let app = devinorium::build_app(state.clone());
    let (_, project, _, token) = seed_parent(&state, "normal", "plan").await;
    for arguments in [
        serde_json::json!({"project_id": project.id, "prompt": "x", "permission_mode": "smart"}),
        serde_json::json!({"project_id": project.id, "prompt": "x", "interaction_mode": "code"}),
    ] {
        let (status, value) =
            orchestrate(&app, &token, "devinorium_thread_launch", arguments).await;
        assert_eq!(status, StatusCode::FORBIDDEN, "{value}");
    }
}

#[tokio::test]
async fn launch_batch_send_read_delegate_and_stop_are_audited() {
    let (state, database) = app_state(0).await;
    let app = devinorium::build_app(state.clone());
    let (_, _, parent, token) = seed_parent(&state, "smart", "code").await;

    let (status, launched) = orchestrate(
        &app,
        &token,
        "devinorium_thread_launch",
        serde_json::json!({
            "prompt": "first pass",
            "wait": true,
            "timeout_ms": 2000,
            "idempotency_key": "launch-1"
        }),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{launched}");
    assert_eq!(launched["accepted"], true);
    let thread_id = launched["thread"]["id"].as_str().unwrap().to_string();
    assert!(launched["wait"]["latest_result"]
        .as_str()
        .unwrap()
        .contains("first pass"));

    let (status, replay) = orchestrate(
        &app,
        &token,
        "devinorium_thread_launch",
        serde_json::json!({
            "prompt": "first pass",
            "idempotency_key": "launch-1"
        }),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(replay["idempotent_replay"], true);
    assert_eq!(replay["thread"]["id"], thread_id);

    let (status, sent) = orchestrate(
        &app,
        &token,
        "devinorium_thread_send",
        serde_json::json!({
            "thread_id": thread_id,
            "prompt": "follow up",
            "wait": true,
            "timeout_ms": 2000,
            "client_message_id": "follow-1"
        }),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{sent}");
    assert!(sent["wait"]["latest_result"]
        .as_str()
        .unwrap()
        .contains("follow up"));

    let (status, read) = orchestrate(
        &app,
        &token,
        "devinorium_thread_read",
        serde_json::json!({"thread_id": thread_id, "limit": 10}),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert!(read.to_string().contains("follow up"));

    let (status, batch) = orchestrate(
        &app,
        &token,
        "devinorium_thread_create_batch",
        serde_json::json!({
            "wait": true,
            "timeout_ms": 2000,
            "idempotency_key": "batch-1",
            "threads": [
                {"prompt": "batch one", "model": "stub-1"},
                {"prompt": "batch two", "model": "stub-2"}
            ]
        }),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{batch}");
    assert_eq!(batch["accepted"], true);
    let first = batch["results"][0]["result"]["thread"]["id"]
        .as_str()
        .unwrap();
    let second = batch["results"][1]["result"]["thread"]["id"]
        .as_str()
        .unwrap();
    assert_ne!(first, second);

    sqlx::query("UPDATE threads SET branch = 'parent-branch', worktree_path = '/tmp/shared-checkout' WHERE id = ?")
        .bind(&parent.id)
        .execute(database.pool())
        .await
        .unwrap();
    let (status, delegated) = orchestrate(
        &app,
        &token,
        "devinorium_delegate_task",
        serde_json::json!({
            "objective": "inspect tests",
            "role": "test reviewer",
            "checkout": "shared",
            "mode": "wait",
            "timeout_ms": 2000,
            "idempotency_key": "delegate-1"
        }),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{delegated}");
    let task_id = delegated["task"]["id"].as_str().unwrap();
    assert_eq!(delegated["task"]["status"], "completed");
    assert_eq!(delegated["task"]["wait"]["timed_out"], false);

    let (status, task) = orchestrate(
        &app,
        &token,
        "devinorium_task_status",
        serde_json::json!({"task_id": task_id}),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(task["result_delivery_state"], "delivered");
    assert!(task["result_message_id"].is_number());
    let delegated_thread_id = task["thread_id"].as_str().unwrap().to_string();

    let cookie = login(&app).await;
    let response = app
        .clone()
        .oneshot(
            Request::builder()
                .method("GET")
                .uri("/api/threads")
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header(header::COOKIE, cookie)
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(response.status(), StatusCode::OK);
    let body = to_bytes(response.into_body(), 1024 * 1024).await.unwrap();
    let threads: Vec<serde_json::Value> = serde_json::from_slice(&body).unwrap();
    let child = threads
        .iter()
        .find(|thread| thread["id"] == delegated_thread_id)
        .unwrap();
    assert_eq!(child["orchestration"]["relationship_type"], "delegation");
    assert!(child["orchestration"]["parent_thread_id"].is_string());
    let delegated_row = database
        .get_thread(&delegated_thread_id, parent.user_id)
        .await
        .unwrap()
        .unwrap();
    assert_eq!(delegated_row.branch.as_deref(), Some("parent-branch"));
    assert_eq!(
        delegated_row.worktree_path.as_deref(),
        Some("/tmp/shared-checkout")
    );
    wait_for_delegated_message(&database, &parent.id).await;

    let actions: Vec<String> = sqlx::query_scalar(
        "SELECT action FROM audit_logs WHERE action LIKE 'orchestration.%' ORDER BY id",
    )
    .fetch_all(database.pool())
    .await
    .unwrap();
    assert!(actions.contains(&"orchestration.thread_launch".to_string()));
    assert!(actions.contains(&"orchestration.thread_send".to_string()));
    assert!(actions.contains(&"orchestration.thread_create_batch".to_string()));
    assert!(actions.contains(&"orchestration.delegate_task".to_string()));
}

#[tokio::test]
async fn completed_delegation_is_redelivered_when_delivery_was_missed() {
    let (state, database) = app_state(0).await;
    let app = devinorium::build_app(state.clone());
    let (owner, _, _, token) = seed_parent(&state, "smart", "code").await;
    let arguments = serde_json::json!({
        "objective": "finish before registration",
        "mode": "wait",
        "timeout_ms": 2000,
        "idempotency_key": "delegate-redelivery"
    });

    let (status, delegated) =
        orchestrate(&app, &token, "devinorium_delegate_task", arguments.clone()).await;
    assert_eq!(status, StatusCode::OK, "{delegated}");
    let task_id = delegated["task"]["id"].as_str().unwrap().to_string();
    let thread_id = delegated["task"]["thread_id"].as_str().unwrap().to_string();
    state
        .thread_runner
        .wait_finished(&thread_id, std::time::Duration::from_secs(2))
        .await;

    sqlx::query(
        "UPDATE orchestration_tasks SET result_delivery_state = 'available', result_message_id = NULL WHERE id = ?",
    )
    .bind(&task_id)
    .execute(database.pool())
    .await
    .unwrap();
    sqlx::query(
        "DELETE FROM orchestration_requests WHERE user_id = ? AND tool = 'devinorium_delegate_task' AND idempotency_key = ?",
    )
    .bind(owner.id)
    .bind("delegate-redelivery")
    .execute(database.pool())
    .await
    .unwrap();

    let (status, retried) = orchestrate(&app, &token, "devinorium_delegate_task", arguments).await;
    assert_eq!(status, StatusCode::OK, "{retried}");
    assert_eq!(retried["task"]["result_delivery_state"], "delivered");
    let task = database
        .orchestration_task(&task_id, owner.id)
        .await
        .unwrap()
        .unwrap();
    assert_eq!(task.result_delivery_state, "delivered");
    assert!(task.result_message_id.is_some());
}

#[tokio::test]
async fn task_status_redelivers_a_missed_delegation_result() {
    let (state, database) = app_state(0).await;
    let app = devinorium::build_app(state.clone());
    let (owner, _, parent, token) = seed_parent(&state, "smart", "code").await;

    let (status, delegated) = orchestrate(
        &app,
        &token,
        "devinorium_delegate_task",
        serde_json::json!({
            "objective": "heal on read",
            "mode": "wait",
            "timeout_ms": 2000,
            "idempotency_key": "delegate-heal-on-read"
        }),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{delegated}");
    let task_id = delegated["task"]["id"].as_str().unwrap().to_string();

    sqlx::query(
        "UPDATE orchestration_tasks SET result_delivery_state = 'pending', result_message_id = NULL WHERE id = ?",
    )
    .bind(&task_id)
    .execute(database.pool())
    .await
    .unwrap();
    sqlx::query("DELETE FROM messages WHERE thread_id = ? AND role = 'system'")
        .bind(&parent.id)
        .execute(database.pool())
        .await
        .unwrap();

    let (status, task) = orchestrate(
        &app,
        &token,
        "devinorium_task_status",
        serde_json::json!({"task_id": task_id}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{task}");
    assert_eq!(task["result_delivery_state"], "delivered");
    assert!(task["result_message_id"].is_number());

    let row = database
        .orchestration_task(&task_id, owner.id)
        .await
        .unwrap()
        .unwrap();
    assert_eq!(row.result_delivery_state, "delivered");
    assert!(row.result_message_id.is_some());
    let delivered: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM messages WHERE thread_id = ? AND role = 'system' AND content LIKE '%Delegated task completed%')",
    )
    .bind(&parent.id)
    .fetch_one(database.pool())
    .await
    .unwrap();
    assert!(delivered);
}

#[tokio::test]
async fn delivered_state_does_not_regress_when_status_is_written() {
    let (state, database) = app_state(0).await;
    let app = devinorium::build_app(state.clone());
    let (owner, _, _, token) = seed_parent(&state, "smart", "code").await;

    let (status, delegated) = orchestrate(
        &app,
        &token,
        "devinorium_delegate_task",
        serde_json::json!({
            "objective": "stay delivered",
            "mode": "wait",
            "timeout_ms": 2000,
            "idempotency_key": "delegate-no-regress"
        }),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{delegated}");
    let task_id = delegated["task"]["id"].as_str().unwrap().to_string();
    let row = database
        .orchestration_task(&task_id, owner.id)
        .await
        .unwrap()
        .unwrap();
    assert_eq!(row.result_delivery_state, "delivered");

    database
        .update_orchestration_task(&task_id, "completed", Some("available"), None)
        .await
        .unwrap();
    let row = database
        .orchestration_task(&task_id, owner.id)
        .await
        .unwrap()
        .unwrap();
    assert_eq!(row.result_delivery_state, "delivered");
}

fn multipart(uri: String, cookie: &str, fields: &[(&str, &str)]) -> Request<Body> {
    let boundary = "----orchestrationboundary";
    let mut body = String::new();
    for (name, value) in fields {
        body.push_str(&format!(
            "--{boundary}\r\nContent-Disposition: form-data; name=\"{name}\"\r\n\r\n{value}\r\n"
        ));
    }
    body.push_str(&format!("--{boundary}--\r\n"));
    Request::builder()
        .method("POST")
        .uri(uri)
        .header(header::HOST, "localhost")
        .header(header::ORIGIN, "http://localhost")
        .header(header::COOKIE, cookie)
        .header(
            header::CONTENT_TYPE,
            format!("multipart/form-data; boundary={boundary}"),
        )
        .body(Body::from(body))
        .unwrap()
}

#[tokio::test]
async fn control_denies_threads_above_the_caller_ceiling() {
    let (state, database) = app_state(0).await;
    let app = devinorium::build_app(state.clone());
    let (owner, project, parent, token) = seed_parent(&state, "normal", "code").await;
    let target = create_thread_for(&database, owner.id, project.id, "powerful").await;
    sqlx::query("UPDATE threads SET permission_mode = 'bypass' WHERE id = ?")
        .bind(&target.id)
        .execute(database.pool())
        .await
        .unwrap();

    let (status, _) = orchestrate(
        &app,
        &token,
        "devinorium_thread_send",
        serde_json::json!({"thread_id": target.id, "prompt": "hello"}),
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);

    let (status, _) = orchestrate(
        &app,
        &token,
        "devinorium_thread_stop",
        serde_json::json!({"thread_id": target.id}),
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);

    database
        .create_orchestration_task("task-powerful", owner.id, &parent.id, &target.id)
        .await
        .unwrap();
    let (status, _) = orchestrate(
        &app,
        &token,
        "devinorium_task_cancel",
        serde_json::json!({"task_id": "task-powerful"}),
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);
}

#[tokio::test]
async fn stopping_a_parent_cancels_running_delegated_children() {
    let (state, database) = app_state(5_000).await;
    let app = devinorium::build_app(state.clone());
    let (_, _, parent, token) = seed_parent(&state, "smart", "code").await;
    let cookie = login(&app).await;
    let response = app
        .clone()
        .oneshot(multipart(
            format!("/api/threads/{}/send/stream", parent.id),
            &cookie,
            &[("prompt", "slow parent"), ("mode", "code")],
        ))
        .await
        .unwrap();
    assert_eq!(response.status(), StatusCode::OK);
    drop(response);

    for _ in 0..50 {
        if state.thread_runner.get(&parent.id).await.is_some() {
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(20)).await;
    }
    assert!(state.thread_runner.get(&parent.id).await.is_some());

    let (status, delegated) = orchestrate(
        &app,
        &token,
        "devinorium_delegate_task",
        serde_json::json!({"objective": "slow child", "mode": "async"}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{delegated}");
    let task_id = delegated["task"]["id"].as_str().unwrap().to_string();
    let child_id = delegated["task"]["thread_id"].as_str().unwrap().to_string();
    for _ in 0..50 {
        if state.thread_runner.get(&child_id).await.is_some() {
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(20)).await;
    }
    assert!(state.thread_runner.get(&child_id).await.is_some());

    assert!(state.thread_runner.stop(&parent.id).await.is_some());
    state
        .thread_runner
        .wait_finished(&parent.id, std::time::Duration::from_secs(2))
        .await;
    state
        .thread_runner
        .wait_finished(&child_id, std::time::Duration::from_secs(2))
        .await;

    let user_id = parent.user_id;
    let task = database
        .orchestration_task(&task_id, user_id)
        .await
        .unwrap()
        .unwrap();
    assert_eq!(task.status, "stopped");
    if let Some(run) = state.thread_runner.get(&child_id).await {
        assert_eq!(
            *run.status.read().await,
            devinorium::thread_runner::RunStatus::Stopped
        );
    }
}

#[tokio::test]
async fn undelivered_delegation_results_are_recovered_on_startup() {
    let (state, database) = app_state(0).await;
    let (owner, project, parent, _) = seed_parent(&state, "smart", "code").await;
    let child = create_thread_for(&database, owner.id, project.id, "finished child").await;
    database
        .add_message(db::NewMessage {
            thread_id: child.id.clone(),
            role: "assistant".into(),
            content: "recovered result".into(),
            thinking: None,
            parts: "[]".into(),
            attachments: "[]".into(),
            model: "stub-1".into(),
            client_message_id: None,
        })
        .await
        .unwrap();
    database
        .create_orchestration_task("task-recover", owner.id, &parent.id, &child.id)
        .await
        .unwrap();

    let recovered =
        devinorium::orchestration::delivery::reconcile_undelivered_results(&state).await;
    assert_eq!(recovered, 1);
    let task = database
        .orchestration_task("task-recover", owner.id)
        .await
        .unwrap()
        .unwrap();
    assert_eq!(task.status, "completed");
    assert_eq!(task.result_delivery_state, "delivered");
    assert!(task.result_message_id.is_some());
    let found: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM messages WHERE thread_id = ? AND role = 'system' AND content LIKE '%recovered result%')",
    )
    .bind(&parent.id)
    .fetch_one(database.pool())
    .await
    .unwrap();
    assert!(found);
}

async fn wait_for_delegated_message(database: &db::Db, thread_id: &str) {
    for _ in 0..40 {
        let found: bool = sqlx::query_scalar(
            "SELECT EXISTS(SELECT 1 FROM messages WHERE thread_id = ? AND role = 'system' AND content LIKE '%Delegated task completed%')",
        )
        .bind(thread_id)
        .fetch_one(database.pool())
        .await
        .unwrap();
        if found {
            return;
        }
        tokio::time::sleep(std::time::Duration::from_millis(25)).await;
    }
    panic!("delegated result was not delivered to the parent thread");
}

#[tokio::test]
async fn stop_cancels_a_running_thread() {
    let (state, _) = app_state(5_000).await;
    let app = devinorium::build_app(state.clone());
    let (_, _, _, token) = seed_parent(&state, "smart", "code").await;
    let (status, launched) = orchestrate(
        &app,
        &token,
        "devinorium_thread_launch",
        serde_json::json!({"prompt": "slow", "wait": false}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{launched}");
    let thread_id = launched["thread"]["id"].as_str().unwrap();
    for _ in 0..50 {
        if state.thread_runner.get(thread_id).await.is_some() {
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(20)).await;
    }

    let (status, stopped) = orchestrate(
        &app,
        &token,
        "devinorium_thread_stop",
        serde_json::json!({"thread_id": thread_id, "timeout_ms": 2000}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{stopped}");
    assert_eq!(stopped["stopped"], true);
}

#[tokio::test]
async fn thread_output_redacts_stored_secrets_and_cookie_shapes() {
    let (state, database) = app_state(0).await;
    let app = devinorium::build_app(state.clone());
    let (owner, _, parent, token) = seed_parent(&state, "smart", "code").await;
    sqlx::query(
        "INSERT INTO provider_instances
         (id, driver, display_name, enabled, command_path, command_args, environment, config, icon, accent_color, sort_order, builtin)
         VALUES ('secret-test', 'acp', 'Secret Test', 1, '/bin/true', '[]', ?, '{}', '', '', 98, 0)",
    )
    .bind(r#"[{"name":"API_KEY","value":"provider-secret-value","sensitive":true}]"#)
    .execute(database.pool())
    .await
    .unwrap();
    database
        .set_mcp_servers(
            owner.id,
            &[devinorium::mcp::McpServerConfig {
                name: "secret-mcp".into(),
                enabled: true,
                transport: "stdio".into(),
                command: "secret-mcp".into(),
                args: Vec::new(),
                env: [("MCP_TOKEN".to_string(), "mcp-secret-value".to_string())]
                    .into_iter()
                    .collect(),
                url: String::new(),
                headers: [(
                    "Authorization".to_string(),
                    "header-secret-value".to_string(),
                )]
                .into_iter()
                .collect(),
            }],
        )
        .await
        .unwrap();
    database
        .create_machine(
            "machine",
            devinorium::db::machines::KIND_VNC,
            "127.0.0.1",
            5900,
            "",
            "machine-secret-value",
            "",
        )
        .await
        .unwrap();
    database
        .add_message(db::NewMessage {
            thread_id: parent.id.clone(),
            role: "assistant".into(),
            content: "provider-secret-value mcp-secret-value header-secret-value machine-secret-value devinorium_session=session-shape; -----BEGIN OPENSSH PRIVATE KEY-----
key-body
-----END OPENSSH PRIVATE KEY-----".into(),
            thinking: None,
            parts: "[]".into(),
            attachments: "[]".into(),
            model: "stub-1".into(),
            client_message_id: None,
        })
        .await
        .unwrap();

    let (status, read) = orchestrate(
        &app,
        &token,
        "devinorium_thread_read",
        serde_json::json!({"thread_id": parent.id, "include_parts": true}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{read}");
    let raw = read.to_string();
    for secret in [
        "provider-secret-value",
        "mcp-secret-value",
        "header-secret-value",
        "machine-secret-value",
        "session-shape",
        "key-body",
    ] {
        assert!(!raw.contains(secret), "{secret} leaked in {raw}");
    }
    assert!(raw.contains("[redacted]"));
}

#[tokio::test]
async fn thread_read_paginates_messages() {
    let (state, database) = app_state(0).await;
    let app = devinorium::build_app(state.clone());
    let (_, _, parent, token) = seed_parent(&state, "smart", "code").await;
    for content in ["first answer", "second answer"] {
        database
            .add_message(db::NewMessage {
                thread_id: parent.id.clone(),
                role: "assistant".into(),
                content: content.into(),
                thinking: None,
                parts: "[]".into(),
                attachments: "[]".into(),
                model: "stub-1".into(),
                client_message_id: None,
            })
            .await
            .unwrap();
    }

    let (status, page) = orchestrate(
        &app,
        &token,
        "devinorium_thread_read",
        serde_json::json!({"thread_id": parent.id, "limit": 2}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{page}");
    assert_eq!(page["messages"].as_array().unwrap().len(), 2);
    assert_eq!(page["page"]["has_more_before"], true);
    let first_id = page["page"]["first_message_id"].as_i64().unwrap();

    let (status, older) = orchestrate(
        &app,
        &token,
        "devinorium_thread_read",
        serde_json::json!({"thread_id": parent.id, "before_message_id": first_id, "limit": 2}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{older}");
    assert_eq!(older["messages"].as_array().unwrap().len(), 1);
    assert_eq!(older["page"]["has_more_before"], false);

    let (status, newer) = orchestrate(
        &app,
        &token,
        "devinorium_thread_read",
        serde_json::json!({"thread_id": parent.id, "after_message_id": 1, "limit": 1}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{newer}");
    assert_eq!(newer["messages"].as_array().unwrap().len(), 1);
    assert_eq!(newer["page"]["has_more_after"], true);
}

#[tokio::test]
async fn usage_summary_scopes_window_to_project_and_thread() {
    let (state, database) = app_state(0).await;
    let app = devinorium::build_app(state.clone());
    let (owner, project, _, token) = seed_parent(&state, "smart", "code").await;
    let other_project = create_project_for(&database, owner.id, "other project").await;
    let wanted = create_thread_for(&database, owner.id, project.id, "wanted").await;
    let other = create_thread_for(&database, owner.id, other_project.id, "other").await;
    for (thread_id, tokens) in [(&wanted.id, 100u64), (&other.id, 500u64)] {
        database
            .record_turn_usage(db::NewUsageEvent {
                user_id: owner.id,
                thread_id: thread_id.clone(),
                provider_id: "devin-cli".into(),
                session_id: Some(format!("session-{thread_id}")),
                model: "stub-1".into(),
                snapshot: devinorium::providers::UsageSnapshot {
                    input_tokens: tokens,
                    total_tokens: tokens,
                    per_turn: true,
                    ..Default::default()
                },
                is_new_session: true,
            })
            .await
            .unwrap();
    }

    let (status, summary) = orchestrate(
        &app,
        &token,
        "devinorium_usage_summary",
        serde_json::json!({"project_id": project.id, "since_day": "1970-01-01"}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{summary}");
    assert_eq!(summary["totals"]["total_tokens"], 100);
    assert_eq!(summary["window"]["totals"]["total_tokens"], 100);
    assert_eq!(summary["breakdown"][0]["project_name"], "owner project");
    assert_eq!(summary["breakdown"][0]["thread_title"], "wanted");
    assert_eq!(summary["breakdown"][0]["provider_id"], "devin-cli");
    assert_eq!(summary["breakdown"][0]["model"], "stub-1");

    let (status, summary) = orchestrate(
        &app,
        &token,
        "devinorium_usage_summary",
        serde_json::json!({"thread_id": wanted.id, "since_day": "1970-01-01"}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{summary}");
    assert_eq!(summary["totals"]["total_tokens"], 100);
    assert_eq!(summary["window"]["totals"]["total_tokens"], 100);
}

#[cfg(unix)]
#[tokio::test]
async fn capabilities_discover_live_opencode_models() {
    let (state, database) = app_state(0).await;
    let app = devinorium::build_app(state.clone());
    let (_, _, _, token) = seed_parent(&state, "smart", "code").await;
    let dir = tempfile::tempdir().unwrap();
    let script = dir.path().join("opencode");
    std::fs::write(
        &script,
        r#"#!/bin/sh
if [ "$1" = "--standalone" ] && [ "$2" = "models" ]; then
  printf '%s\n' \
    'opencode/big-pickle' \
    'opencode/crux-alpha-free' \
    'polystrata/qwen4-35b-a3b-abliterated-ud-iq2_xs'
  exit 0
fi
echo unexpected opencode invocation >&2
exit 1
"#,
    )
    .unwrap();
    use std::os::unix::fs::PermissionsExt;
    std::fs::set_permissions(&script, std::fs::Permissions::from_mode(0o755)).unwrap();
    let updated =
        sqlx::query("UPDATE provider_instances SET command_path = ? WHERE id = 'opencode'")
            .bind(script.to_string_lossy().to_string())
            .execute(database.pool())
            .await
            .unwrap();
    assert_eq!(updated.rows_affected(), 1);

    let (status, capabilities) = orchestrate(
        &app,
        &token,
        "devinorium_capabilities",
        serde_json::json!({"provider_id": "opencode"}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{capabilities}");
    let provider = capabilities["providers"]
        .as_array()
        .unwrap()
        .iter()
        .find(|entry| entry["id"] == "opencode")
        .unwrap();
    let ids = provider["models"]
        .as_array()
        .unwrap()
        .iter()
        .map(|model| model["id"].as_str().unwrap())
        .collect::<Vec<_>>();
    assert_eq!(
        ids,
        vec![
            "opencode/big-pickle",
            "opencode/crux-alpha-free",
            "polystrata/qwen4-35b-a3b-abliterated-ud-iq2_xs",
        ]
    );
    assert_eq!(provider["models_source"], "live_or_configured");
    assert!(!capabilities
        .to_string()
        .contains(script.to_string_lossy().as_ref()));
}

#[tokio::test]
async fn capabilities_do_not_execute_or_expose_instance_configuration() {
    let (state, database) = app_state(0).await;
    let app = devinorium::build_app(state.clone());
    let (_, _, _, token) = seed_parent(&state, "smart", "code").await;
    let dir = tempfile::tempdir().unwrap();
    let marker = dir.path().join("probed");
    let script = dir.path().join("custom-provider");
    std::fs::write(
        &script,
        format!(
            "#!/bin/sh\necho probed > {}\necho 1.0.0\n",
            marker.display()
        ),
    )
    .unwrap();
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        std::fs::set_permissions(&script, std::fs::Permissions::from_mode(0o755)).unwrap();
    }
    sqlx::query(
        "INSERT INTO provider_instances
         (id, driver, display_name, enabled, command_path, command_args, environment, config, icon, accent_color, sort_order, builtin)
         VALUES ('custom-test', 'acp', 'Custom Test', 1, ?, '[]', ?, ?, '', '', 99, 0)",
    )
    .bind(script.to_string_lossy().to_string())
    .bind(r#"[{"name":"PLAIN","value":"plain-value","sensitive":false},{"name":"SECRET","value":"secret-value","sensitive":true}]"#)
    .bind(r#"{"customModels":[{"id":"custom-model","label":"Custom Model","costTier":"unknown","family":"custom","costSummary":"Unknown","maxContextTokens":1,"maxOutputTokens":1,"isNew":false,"isBeta":false,"supportedReasoningEfforts":[]}]}"#)
    .execute(database.pool())
    .await
    .unwrap();

    let (status, capabilities) = orchestrate(
        &app,
        &token,
        "devinorium_capabilities",
        serde_json::json!({"provider_id": "custom-test"}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{capabilities}");
    let raw = capabilities.to_string();
    assert!(raw.contains("custom-model"));
    assert!(!raw.contains("secret-value"));
    assert!(!raw.contains("plain-value"));
    assert!(!raw.contains(script.to_string_lossy().as_ref()));
    assert!(!marker.exists());
}

#[tokio::test]
async fn browser_tools_open_and_close_tabs_without_page_access() {
    let (state, _database) = app_state(0).await;
    let app = devinorium::build_app(state.clone());
    let (_, _, parent, token) = seed_parent(&state, "normal", "code").await;

    let (status, opened) = orchestrate(
        &app,
        &token,
        "devinorium_browser_open_tab",
        serde_json::json!({"url": "https://example.com/docs"}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{opened}");
    let tab_id = opened["tab_id"].as_str().unwrap().to_string();
    assert_eq!(opened["url"], "https://example.com/docs");
    assert_eq!(opened["panel_open"], false);
    assert!(opened["message"]
        .as_str()
        .unwrap()
        .contains("browser panel is not open"));
    assert!(opened.get("browser").is_none());
    assert!(opened.get("screenshot").is_none());
    assert!(opened.get("snapshot").is_none());
    assert!(opened.get("content").is_none());

    let (status, rejected) = orchestrate(
        &app,
        &token,
        "devinorium_browser_open_tab",
        serde_json::json!({"url": "javascript:alert(1)"}),
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST, "{rejected}");

    let session = state.browser_sessions.for_thread(&parent.id);
    assert_eq!(session.snapshot().tabs.len(), 1);

    let _viewer = session.subscribe();
    let (status, visible_open) = orchestrate(
        &app,
        &token,
        "devinorium_browser_open_tab",
        serde_json::json!({"url": "https://example.org"}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{visible_open}");
    assert_eq!(visible_open["panel_open"], true);
    assert!(visible_open.get("message").is_none());
    let visible_tab_id = visible_open["tab_id"].as_str().unwrap().to_string();
    let (status, _) = orchestrate(
        &app,
        &token,
        "devinorium_browser_close_tab",
        serde_json::json!({"tab_id": visible_tab_id}),
    )
    .await;
    assert_eq!(status, StatusCode::OK);

    let (status, closed) = orchestrate(
        &app,
        &token,
        "devinorium_browser_close_tab",
        serde_json::json!({"tab_id": tab_id}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{closed}");
    assert_eq!(closed["closed"], true);
    assert_eq!(closed["tab_id"], tab_id);
    assert!(closed.get("browser").is_none());
    assert!(closed.get("closed_tab").is_none());
    assert!(session.snapshot().tabs.is_empty());
}
