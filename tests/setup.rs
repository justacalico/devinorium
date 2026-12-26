#![cfg(test)]

use std::sync::Arc;

use axum::body::{to_bytes, Body};
use axum::http::{header, Request, StatusCode};
use tower::ServiceExt;

use devinorium::{
    auth,
    config::Config,
    db,
    git::{GitRemoteService, GitService},
    providers, AppState,
};

async fn make_app() -> (axum::Router, db::Db, tempfile::TempDir, AppState) {
    let dir = tempfile::tempdir().expect("tempdir");
    let db_path = dir.path().join("data").join("devinorium.db");
    std::fs::create_dir_all(db_path.parent().unwrap()).unwrap();
    let db_url = format!("sqlite:{}?mode=rwc", db_path.display());
    let database = db::Db::connect(&db_url).await.expect("db connect");

    let cfg = Config {
        host: "127.0.0.1".into(),
        port: 7878,
        session_key: b"test-key-test-key-test-key-test-key".to_vec(),
        db_url,
        bootstrap_username: String::new(),
        bootstrap_password: String::new(),
        home_dir: dir.path().join("home"),
        default_model: "glm-5-2".into(),
        trust_proxy: false,
        max_body_bytes: 16 * 1024 * 1024,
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

    let provider = providers::build_provider(providers::ProviderConfig {
        id: "devin-cli".into(),
        command: "devin".into(),
        default_model: "glm-5-2".into(),
    })
    .expect("provider");

    let state = AppState {
        config: Arc::new(cfg.clone()),
        db: database.clone(),
        provider: Arc::from(provider),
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
        bound_addr: Arc::new(std::sync::OnceLock::new()),
        http_client: reqwest::Client::new(),
        remote_terminals: Arc::new(std::sync::Mutex::new(std::collections::HashMap::new())),
        rate_limiter: devinorium::security::RateLimiter::new(500, 2.0),
        speech: devinorium::speech::SpeechService::production(
            &cfg,
            database.clone(),
            reqwest::Client::new(),
        ),
        browser_feeds: devinorium::browser_feed::Feeds::default(),
        tunnels: devinorium::federation_tunnel::TunnelRegistry::default(),
        ssh_transports: devinorium::ssh_transport::SshTransportRegistry::default(),
        machine_sharing: devinorium::machine_sharing::MachineSharing::default(),
        local_webui: devinorium::local_webui::LocalWebuiControl::default(),
    };
    let app = devinorium::build_app(state.clone());
    (app, database, dir, state)
}

async fn body_json(resp: axum::response::Response) -> serde_json::Value {
    let bytes = to_bytes(resp.into_body(), 1024 * 1024).await.unwrap();
    serde_json::from_slice(&bytes).unwrap()
}

async fn get_json(
    app: &axum::Router,
    uri: &str,
    token: Option<&str>,
) -> (StatusCode, serde_json::Value) {
    let mut builder = Request::builder()
        .uri(uri)
        .header(header::HOST, "localhost");
    if let Some(token) = token {
        builder = builder.header(header::AUTHORIZATION, format!("Bearer {token}"));
    }
    let resp = app
        .clone()
        .oneshot(builder.body(Body::empty()).unwrap())
        .await
        .unwrap();
    let status = resp.status();
    (status, body_json(resp).await)
}

async fn json_request(
    app: &axum::Router,
    method: &str,
    uri: &str,
    token: Option<&str>,
    body: serde_json::Value,
) -> (StatusCode, serde_json::Value) {
    let mut builder = Request::builder()
        .method(method)
        .uri(uri)
        .header(header::HOST, "localhost")
        .header(header::ORIGIN, "http://localhost")
        .header(header::CONTENT_TYPE, "application/json");
    if let Some(token) = token {
        builder = builder.header(header::AUTHORIZATION, format!("Bearer {token}"));
    }
    let resp = app
        .clone()
        .oneshot(builder.body(Body::from(body.to_string())).unwrap())
        .await
        .unwrap();
    let status = resp.status();
    (status, body_json(resp).await)
}

async fn create_owner(app: &axum::Router) -> String {
    let (status, json) = json_request(
        app,
        "POST",
        "/api/setup/owner",
        None,
        serde_json::json!({"username": "owner", "password": "correct horse battery"}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{json}");
    json["token"].as_str().unwrap().to_string()
}

#[tokio::test]
async fn first_run_status_and_owner_creation() {
    let (app, db, _dir, _state) = make_app().await;

    let (status, json) = get_json(&app, "/api/setup", None).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(json["setup_required"], true);
    assert_eq!(json["needs_owner_account"], true);
    assert_eq!(json["setup_completed"], false);

    let token = create_owner(&app).await;
    assert_eq!(db.count_users().await.unwrap(), 1);

    let (status, me) = get_json(&app, "/api/auth/me", Some(&token)).await;
    assert_eq!(status, StatusCode::OK, "{me}");
    assert_eq!(me["username"], "owner");
    assert_eq!(me["is_owner"], true);

    let (status, _) = json_request(
        &app,
        "POST",
        "/api/setup/owner",
        None,
        serde_json::json!({"username": "other", "password": "correct horse battery"}),
    )
    .await;
    assert_eq!(status, StatusCode::CONFLICT);
}

#[tokio::test]
async fn bundled_local_account_does_not_block_owner_setup() {
    let (app, db, _dir, _state) = make_app().await;
    auth::bootstrap::run_local(&db).await.unwrap();
    assert_eq!(db.count_users().await.unwrap(), 1);
    assert_eq!(db.count_interactive_users().await.unwrap(), 0);

    let (status, json) = get_json(&app, "/api/setup", None).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(json["needs_owner_account"], true);
    assert_eq!(json["owner_exists"], false);

    let token = create_owner(&app).await;
    assert_eq!(db.count_interactive_users().await.unwrap(), 1);
    let (status, me) = get_json(&app, "/api/auth/me", Some(&token)).await;
    assert_eq!(status, StatusCode::OK, "{me}");
    assert_eq!(me["is_owner"], true);
}

#[tokio::test]
async fn owner_recovery_resets_password_and_removes_code() {
    let (app, _db, dir, _state) = make_app().await;
    create_owner(&app).await;
    let recovery_path = dir.path().join("data").join("owner-recovery-code");
    std::fs::write(&recovery_path, "test-recovery-code").unwrap();

    let (status, setup) = get_json(&app, "/api/setup", None).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(setup["owner_recovery_available"], true);

    let (status, _) = json_request(
        &app,
        "POST",
        "/api/setup/recover-owner",
        None,
        serde_json::json!({
            "username": "owner",
            "password": "replacement horse battery",
            "recovery_code": "wrong"
        }),
    )
    .await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
    assert!(recovery_path.is_file());

    let (status, recovered) = json_request(
        &app,
        "POST",
        "/api/setup/recover-owner",
        None,
        serde_json::json!({
            "username": "owner",
            "password": "replacement horse battery",
            "recovery_code": "test-recovery-code"
        }),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{recovered}");
    assert!(!recovery_path.exists());

    let (status, login) = json_request(
        &app,
        "POST",
        "/api/auth/login",
        None,
        serde_json::json!({
            "username": "owner",
            "password": "replacement horse battery"
        }),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{login}");
    assert_eq!(login["ok"], true);
}

#[tokio::test]
async fn recovery_file_is_removed_after_setup_completion() {
    let (_app, db, dir, state) = make_app().await;
    devinorium::api::setup::sync_owner_recovery_file(&db, &state.config)
        .await
        .unwrap();
    let recovery_path = dir.path().join("data").join("owner-recovery-code");
    assert!(recovery_path.is_file());
    assert_eq!(std::fs::read_to_string(&recovery_path).unwrap().len(), 64);

    db.set_server_setting("setup_complete", "1").await.unwrap();
    db.create_user(db::NewUser {
        username: "owner".into(),
        password_hash: devinorium::auth::password::hash("correct horse battery").unwrap(),
        is_owner: true,
    })
    .await
    .unwrap();
    devinorium::api::setup::sync_owner_recovery_file(&db, &state.config)
        .await
        .unwrap();
    assert!(!recovery_path.exists());
}

#[tokio::test]
async fn owner_can_save_config_and_complete_setup() {
    let (app, _db, dir, _state) = make_app().await;
    let token = create_owner(&app).await;

    let (status, config) = get_json(&app, "/api/server/config", Some(&token)).await;
    assert_eq!(status, StatusCode::OK, "{config}");
    assert_eq!(config["host"], "127.0.0.1");
    assert_eq!(config["port"], 7878);
    assert_eq!(config["setup_completed"], false);

    let (status, saved) = json_request(
        &app,
        "PUT",
        "/api/server/config",
        Some(&token),
        serde_json::json!({
            "host": "0.0.0.0",
            "port": 9000,
            "secure_cookie": true,
            "trust_proxy": true,
            "allowed_origin": "https://devinorium.example",
            "browser_binary_path": "/usr/bin/chromium"
        }),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{saved}");
    assert_eq!(saved["restart_required"], true);

    let config_text = std::fs::read_to_string(dir.path().join("data").join("config.toml")).unwrap();
    assert!(config_text.contains("host = \"0.0.0.0\""));
    assert!(config_text.contains("port = 9000"));
    assert!(config_text.contains("secure_cookie = true"));

    let (status, completed) = json_request(
        &app,
        "POST",
        "/api/setup/complete",
        Some(&token),
        serde_json::json!({}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{completed}");

    let (status, setup) = get_json(&app, "/api/setup", None).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(setup["setup_required"], false);
    assert_eq!(setup["setup_completed"], true);
    assert_eq!(setup["needs_owner_account"], false);
}

#[tokio::test]
async fn browser_binary_can_be_set_and_cleared() {
    let (app, db, _dir, _state) = make_app().await;
    let token = create_owner(&app).await;

    let (status, _) = json_request(
        &app,
        "PUT",
        "/api/server/config",
        Some(&token),
        serde_json::json!({"browser_binary_path": "/opt/chrome"}),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(
        db.get_browser_binary().await.unwrap().as_deref(),
        Some("/opt/chrome")
    );

    let (status, _) = json_request(
        &app,
        "PUT",
        "/api/server/config",
        Some(&token),
        serde_json::json!({"browser_binary_path": null}),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(db.get_browser_binary().await.unwrap(), None);
}

#[tokio::test]
async fn invalid_config_is_rejected() {
    let (app, _db, _dir, _state) = make_app().await;
    let token = create_owner(&app).await;

    let (status, _) = json_request(
        &app,
        "PUT",
        "/api/server/config",
        Some(&token),
        serde_json::json!({"allowed_origin": "javascript:alert(1)"}),
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);

    let (status, _) = json_request(
        &app,
        "PUT",
        "/api/server/config",
        Some(&token),
        serde_json::json!({"max_body_bytes": 10}),
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn legacy_browser_binary_imports_only_once() {
    let (_app, db, dir, state) = make_app().await;
    let migration = devinorium::config::LegacyMigration {
        imported_at: "2026-01-01T00:00:00Z".into(),
        env_file_found: true,
        imported_keys: vec!["DEVINORIUM_BROWSER_BINARY".into()],
        database_copied_from: None,
        browser_binary: Some("/legacy/chrome".into()),
    };
    std::fs::write(
        dir.path().join("data").join("legacy-migration.json"),
        serde_json::to_vec(&migration).unwrap(),
    )
    .unwrap();

    devinorium::config::import_legacy_browser_binary(&db, &state.config)
        .await
        .unwrap();
    assert_eq!(
        db.get_browser_binary().await.unwrap().as_deref(),
        Some("/legacy/chrome")
    );

    db.set_browser_binary(None).await.unwrap();
    devinorium::config::import_legacy_browser_binary(&db, &state.config)
        .await
        .unwrap();
    assert_eq!(db.get_browser_binary().await.unwrap(), None);
}

#[tokio::test]
async fn owner_creation_rejects_invalid_credentials() {
    let (app, db, _dir, _state) = make_app().await;

    for body in [
        serde_json::json!({"username": "bad!", "password": "correct horse battery"}),
        serde_json::json!({"username": "owner", "password": "short"}),
    ] {
        let (status, _) = json_request(&app, "POST", "/api/setup/owner", None, body).await;
        assert_eq!(status, StatusCode::BAD_REQUEST);
    }
    assert_eq!(db.count_users().await.unwrap(), 0);
}

#[tokio::test]
async fn status_still_needs_configuration_after_owner_exists() {
    let (app, _db, _dir, _state) = make_app().await;
    create_owner(&app).await;

    let (status, json) = get_json(&app, "/api/setup", None).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(json["setup_required"], true);
    assert_eq!(json["needs_owner_account"], false);
    assert_eq!(json["needs_configuration"], true);
    assert_eq!(json["owner_exists"], true);
}

#[tokio::test]
async fn completed_status_hides_legacy_migration_details() {
    let (app, _db, dir, _state) = make_app().await;
    let migration = devinorium::config::LegacyMigration {
        imported_at: "2026-01-01T00:00:00Z".into(),
        env_file_found: true,
        imported_keys: vec!["DEVINORIUM_HOST".into()],
        database_copied_from: Some(std::path::PathBuf::from("/old/devinorium.db")),
        browser_binary: None,
    };
    std::fs::write(
        dir.path().join("data").join("legacy-migration.json"),
        serde_json::to_vec(&migration).unwrap(),
    )
    .unwrap();

    let token = create_owner(&app).await;
    let (_, before) = get_json(&app, "/api/setup", None).await;
    assert_eq!(before["legacy_database_path"], "/old/devinorium.db");

    let (status, _) = json_request(
        &app,
        "POST",
        "/api/setup/complete",
        Some(&token),
        serde_json::json!({}),
    )
    .await;
    assert_eq!(status, StatusCode::OK);

    let (_, after) = get_json(&app, "/api/setup", None).await;
    assert_eq!(after["setup_required"], false);
    assert_eq!(after["legacy_imported"], false);
    assert_eq!(after["legacy_database_path"], serde_json::Value::Null);
}

#[tokio::test]
async fn non_owner_cannot_complete_setup() {
    let (app, db, _dir, _state) = make_app().await;
    create_owner(&app).await;
    let user = db
        .create_user(db::NewUser {
            username: "member".into(),
            password_hash: devinorium::auth::password::hash("correct horse battery").unwrap(),
            is_owner: false,
        })
        .await
        .unwrap();
    let session = db.create_session(user.id, 30, None, None).await.unwrap();

    let (status, _) = json_request(
        &app,
        "POST",
        "/api/setup/complete",
        Some(&session.token),
        serde_json::json!({}),
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);
}

#[tokio::test]
async fn non_owner_cannot_read_or_write_server_config() {
    let (app, db, _dir, _state) = make_app().await;
    create_owner(&app).await;
    let user = db
        .create_user(db::NewUser {
            username: "member".into(),
            password_hash: devinorium::auth::password::hash("correct horse battery").unwrap(),
            is_owner: false,
        })
        .await
        .unwrap();
    let session = db.create_session(user.id, 30, None, None).await.unwrap();

    let (status, _) = get_json(&app, "/api/server/config", Some(&session.token)).await;
    assert_eq!(status, StatusCode::FORBIDDEN);
    let (status, _) = json_request(
        &app,
        "PUT",
        "/api/server/config",
        Some(&session.token),
        serde_json::json!({"port": 9000}),
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);
}
