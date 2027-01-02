//! Integration tests for bundled local mode: `DEVINORIUM_LOCAL_TOKEN` maps a
//! fixed bearer token onto the auto-created `local` owner account, while
//! regular session logins keep working.

#![cfg(test)]

use std::sync::Arc;

use axum::body::Body;
use axum::http::{Request, StatusCode};
use tower::ServiceExt;

use devinorium::{
    auth,
    config::Config,
    db,
    git::{GitRemoteService, GitService},
    providers, AppState,
};

const LOCAL_TOKEN: &str = "test-local-token-0123456789abcdef";

async fn make_app(local_token: Option<&str>) -> (axum::Router, db::Db, AppState) {
    let dir = tempfile::tempdir().expect("tempdir").keep();
    let db_url = format!("sqlite:{}?mode=rwc", dir.join("test.db").display());
    let database = db::Db::connect(&db_url).await.expect("db connect");
    auth::bootstrap::run(&database, "owner", "supersecret123")
        .await
        .expect("bootstrap");
    if local_token.is_some() {
        auth::bootstrap::run_local(&database)
            .await
            .expect("local bootstrap");
    }

    sqlx::query("UPDATE users SET provider_command = ''")
        .execute(database.pool())
        .await
        .unwrap();

    let cfg = Config {
        host: "127.0.0.1".into(),
        port: 0,
        session_key: b"test-key-test-key-test-key-test-key".to_vec(),
        db_url: db_url.clone(),
        bootstrap_username: "owner".into(),
        bootstrap_password: "supersecret123".into(),
        home_dir: devinorium::config::default_home_dir().unwrap_or_else(|| {
            std::env::current_dir().unwrap_or_else(|_| std::path::PathBuf::from("."))
        }),
        trust_proxy: false,
        max_body_bytes: 1024 * 1024,
        secure_cookie: false,
        allowed_origin: None,
        local_token: local_token.map(str::to_string),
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
    (devinorium::build_app(state.clone()), database, state)
}

async fn me_status(app: &axum::Router, bearer: Option<&str>) -> (StatusCode, String) {
    let mut builder = Request::builder().uri("/api/auth/me");
    if let Some(token) = bearer {
        builder = builder.header("authorization", format!("Bearer {token}"));
    }
    let resp = app
        .clone()
        .oneshot(builder.body(Body::empty()).unwrap())
        .await
        .unwrap();
    let status = resp.status();
    let bytes = axum::body::to_bytes(resp.into_body(), 1024 * 1024)
        .await
        .unwrap();
    (status, String::from_utf8(bytes.to_vec()).unwrap())
}

#[tokio::test]
async fn local_token_grants_local_account() {
    let (app, _db, _state) = make_app(Some(LOCAL_TOKEN)).await;
    let (status, body) = me_status(&app, Some(LOCAL_TOKEN)).await;
    assert_eq!(status, StatusCode::OK);
    let json: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert_eq!(json["username"], "local");
    assert_eq!(json["is_owner"], true);
}

#[tokio::test]
async fn requests_without_or_with_wrong_token_are_rejected() {
    let (app, _db, _state) = make_app(Some(LOCAL_TOKEN)).await;

    let (status, _) = me_status(&app, None).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);

    let (status, _) = me_status(&app, Some("wrong-token")).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn password_login_still_works_in_local_mode() {
    let (app, _db, _state) = make_app(Some(LOCAL_TOKEN)).await;

    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/auth/login")
                .header("content-type", "application/json")
                // Bearer auth exempts the request from the CSRF origin check.
                .header("authorization", format!("Bearer {LOCAL_TOKEN}"))
                .body(Body::from(
                    r#"{"username":"owner","password":"supersecret123"}"#,
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let bytes = axum::body::to_bytes(resp.into_body(), 1024 * 1024)
        .await
        .unwrap();
    let json: serde_json::Value = serde_json::from_slice(&bytes).unwrap();
    let token = json["token"].as_str().unwrap().to_string();

    let (status, body) = me_status(&app, Some(&token)).await;
    assert_eq!(status, StatusCode::OK);
    let json: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert_eq!(json["username"], "owner");
}

#[tokio::test]
async fn sentinel_local_password_cannot_be_logged_into() {
    let (app, _db, _state) = make_app(Some(LOCAL_TOKEN)).await;

    // The initial sentinel hash cannot verify any password.
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/auth/login")
                .header("content-type", "application/json")
                .header("authorization", format!("Bearer {LOCAL_TOKEN}"))
                .body(Body::from(r#"{"username":"local","password":"local"}"#))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn run_local_does_not_promote_a_foreign_local_account() {
    // A `local` user created through normal registration (real password hash)
    // is not ours — re-running local bootstrap must not flip it to owner.
    let dir = tempfile::tempdir().expect("tempdir").keep();
    let db_url = format!("sqlite:{}?mode=rwc", dir.join("test.db").display());
    let database = db::Db::connect(&db_url).await.expect("db connect");
    database
        .create_user(db::NewUser {
            username: "local".into(),
            password_hash: auth::password::hash("somepassword").unwrap(),
            is_owner: false,
        })
        .await
        .unwrap();

    auth::bootstrap::run_local(&database).await.unwrap();

    let user = database
        .get_user_by_username("local")
        .await
        .unwrap()
        .unwrap();
    assert!(!user.is_owner, "foreign local account must stay non-owner");
}

#[tokio::test]
async fn run_local_restores_owner_on_its_own_sentinel_account() {
    let dir = tempfile::tempdir().expect("tempdir").keep();
    let db_url = format!("sqlite:{}?mode=rwc", dir.join("test.db").display());
    let database = db::Db::connect(&db_url).await.expect("db connect");
    database
        .create_user(db::NewUser {
            username: "local".into(),
            password_hash: "!local-mode".into(),
            is_owner: false,
        })
        .await
        .unwrap();

    auth::bootstrap::run_local(&database).await.unwrap();

    let user = database
        .get_user_by_username("local")
        .await
        .unwrap()
        .unwrap();
    assert!(user.is_owner);
}

#[tokio::test]
async fn cookie_session_survives_an_unrelated_bearer_header() {
    // Proxies may inject their own Authorization header; a bogus bearer must
    // not shadow a valid session cookie.
    let (app, _db, _state) = make_app(None).await;

    let login = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/auth/login")
                .header("content-type", "application/json")
                .header("host", "localhost")
                .header("origin", "http://localhost")
                .body(Body::from(
                    r#"{"username":"owner","password":"supersecret123"}"#,
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(login.status(), StatusCode::OK);
    let cookie = login
        .headers()
        .get("set-cookie")
        .unwrap()
        .to_str()
        .unwrap()
        .split(';')
        .next()
        .unwrap()
        .to_string();

    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/api/auth/me")
                .header("cookie", cookie)
                .header("authorization", "Bearer unrelated-proxy-token")
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
}

#[tokio::test]
async fn run_local_is_idempotent() {
    let dir = tempfile::tempdir().expect("tempdir").keep();
    let db_url = format!("sqlite:{}?mode=rwc", dir.join("test.db").display());
    let database = db::Db::connect(&db_url).await.expect("db connect");

    auth::bootstrap::run_local(&database).await.unwrap();
    auth::bootstrap::run_local(&database).await.unwrap();

    let user = database
        .get_user_by_username(auth::bootstrap::LOCAL_USERNAME)
        .await
        .unwrap()
        .expect("local user");
    assert!(user.is_owner);
    assert_eq!(database.count_users().await.unwrap(), 1);
}

#[tokio::test]
async fn run_local_keeps_existing_accounts() {
    let dir = tempfile::tempdir().expect("tempdir").keep();
    let db_url = format!("sqlite:{}?mode=rwc", dir.join("test.db").display());
    let database = db::Db::connect(&db_url).await.expect("db connect");

    auth::bootstrap::run(&database, "owner", "supersecret123")
        .await
        .unwrap();
    auth::bootstrap::run_local(&database).await.unwrap();

    assert_eq!(database.count_users().await.unwrap(), 2);
}

#[tokio::test]
async fn disabled_local_account_still_authenticates_via_local_token() {
    let (app, db, _state) = make_app(Some(LOCAL_TOKEN)).await;
    let local = db
        .get_user_by_username(auth::bootstrap::LOCAL_USERNAME)
        .await
        .unwrap()
        .unwrap();
    db.set_user_disabled(local.id, true).await.unwrap();

    // The desktop app holds the only copy of the token, so disabling the
    // account must not lock the app out of its own bundled server.
    let (status, _) = me_status(&app, Some(LOCAL_TOKEN)).await;
    assert_eq!(status, StatusCode::OK);
}

#[tokio::test]
async fn without_local_token_bearer_is_a_normal_session_lookup() {
    let (app, _db, _state) = make_app(None).await;
    let (status, _) = me_status(&app, Some(LOCAL_TOKEN)).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
}

async fn json_request(
    app: &axum::Router,
    method: &str,
    uri: &str,
    bearer: Option<&str>,
    body: serde_json::Value,
) -> (StatusCode, serde_json::Value) {
    let mut builder = Request::builder()
        .method(method)
        .uri(uri)
        .header("content-type", "application/json");
    if let Some(token) = bearer {
        builder = builder.header("authorization", format!("Bearer {token}"));
    } else {
        builder = builder
            .header("host", "localhost")
            .header("origin", "http://localhost");
    }
    let resp = app
        .clone()
        .oneshot(builder.body(Body::from(body.to_string())).unwrap())
        .await
        .unwrap();
    let status = resp.status();
    let bytes = axum::body::to_bytes(resp.into_body(), 1024 * 1024)
        .await
        .unwrap();
    let json = serde_json::from_slice(&bytes).unwrap_or(serde_json::json!({}));
    (status, json)
}

fn local_totp_code(secret: &str) -> String {
    use totp_rs::{Algorithm, Builder, Secret};
    Builder::new()
        .with_algorithm(Algorithm::SHA1)
        .with_digits(6)
        .with_skew(1)
        .with_step_duration(30)
        .with_secret(Secret::try_from_base32(secret).unwrap())
        .with_issuer(Some("devinorium"))
        .with_account_name(auth::bootstrap::LOCAL_USERNAME)
        .build()
        .unwrap()
        .generate_current()
        .to_string()
}

async fn enroll_local_totp(app: &axum::Router) -> String {
    let (status, body) = json_request(
        app,
        "POST",
        "/api/auth/totp/setup",
        Some(LOCAL_TOKEN),
        serde_json::json!({"password":"webui-password-123"}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    let secret = body["secret"].as_str().unwrap().to_string();
    let code = local_totp_code(&secret);
    let (status, body) = json_request(
        app,
        "POST",
        "/api/auth/totp/verify",
        Some(LOCAL_TOKEN),
        serde_json::json!({"code":code}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    secret
}

#[tokio::test]
async fn local_webui_password_can_be_set_and_usernameless_login_works() {
    let (app, _db, _state) = make_app(Some(LOCAL_TOKEN)).await;

    let (status, _) = json_request(
        &app,
        "POST",
        "/api/auth/login",
        None,
        serde_json::json!({"password":"webui-password-123"}),
    )
    .await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);

    let (status, body) = json_request(
        &app,
        "PATCH",
        "/api/auth/me/password",
        Some(LOCAL_TOKEN),
        serde_json::json!({"new_password":"webui-password-123"}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");

    let (status, login) = json_request(
        &app,
        "POST",
        "/api/auth/login",
        None,
        serde_json::json!({"password":"webui-password-123"}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{login}");
    assert_eq!(login["username"], "local");
    assert!(login["token"].as_str().is_some_and(|t| !t.is_empty()));

    let (status, _) = json_request(
        &app,
        "PATCH",
        "/api/auth/me/password",
        Some(LOCAL_TOKEN),
        serde_json::json!({"new_password":"another-password-123"}),
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    let (status, _) = json_request(
        &app,
        "PATCH",
        "/api/auth/me/password",
        Some(LOCAL_TOKEN),
        serde_json::json!({
            "current_password":"wrong-password-123",
            "new_password":"another-password-123"
        }),
    )
    .await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn local_webui_status_requires_local_mode() {
    let (app, _db, _state) = make_app(None).await;
    let login = json_request(
        &app,
        "POST",
        "/api/auth/login",
        None,
        serde_json::json!({"username":"owner","password":"supersecret123"}),
    )
    .await;
    let token = login.1["token"].as_str().unwrap().to_string();
    let (status, _) = json_request(
        &app,
        "GET",
        "/api/local-webui",
        Some(&token),
        serde_json::json!({}),
    )
    .await;
    assert_eq!(status, StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn sentinel_local_password_cannot_be_set_outside_local_mode() {
    let (app, db, _state) = make_app(None).await;
    auth::bootstrap::run_local(&db).await.unwrap();
    let local = db
        .get_user_by_username(auth::bootstrap::LOCAL_USERNAME)
        .await
        .unwrap()
        .unwrap();
    let session = db.create_session(local.id, 30, None, None).await.unwrap();

    let (status, _) = json_request(
        &app,
        "PATCH",
        "/api/auth/me/password",
        Some(&session.token),
        serde_json::json!({"new_password":"webui-password-123"}),
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn local_webui_enable_requires_password_and_totp() {
    let (app, _db, _state) = make_app(Some(LOCAL_TOKEN)).await;
    let (status, body) = json_request(
        &app,
        "PUT",
        "/api/local-webui",
        Some(LOCAL_TOKEN),
        serde_json::json!({"enabled":true,"port":48979}),
    )
    .await;
    assert_eq!(status, StatusCode::CONFLICT, "{body}");
    assert!(body["error"].as_str().unwrap().contains("password"));

    let (status, body) = json_request(
        &app,
        "PATCH",
        "/api/auth/me/password",
        Some(LOCAL_TOKEN),
        serde_json::json!({"new_password":"webui-password-123"}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    let (status, body) = json_request(
        &app,
        "PUT",
        "/api/local-webui",
        Some(LOCAL_TOKEN),
        serde_json::json!({"enabled":true,"port":48979}),
    )
    .await;
    assert_eq!(status, StatusCode::CONFLICT, "{body}");
    assert!(body["error"].as_str().unwrap().contains("two-factor"));
}

#[tokio::test]
async fn local_webui_listener_accepts_usernameless_password_and_totp_login() {
    let (app, _db, _state) = make_app(Some(LOCAL_TOKEN)).await;
    let (status, body) = json_request(
        &app,
        "PATCH",
        "/api/auth/me/password",
        Some(LOCAL_TOKEN),
        serde_json::json!({"new_password":"webui-password-123"}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    let secret = enroll_local_totp(&app).await;

    let probe = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let port = probe.local_addr().unwrap().port();
    drop(probe);

    let (status, body) = json_request(
        &app,
        "PUT",
        "/api/local-webui",
        Some(LOCAL_TOKEN),
        serde_json::json!({"enabled":true,"port":port}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["enabled"], true);
    assert_eq!(body["running"], true);
    assert_eq!(body["password_set"], true);

    let client = reqwest::Client::new();
    let login = client
        .post(format!("http://127.0.0.1:{port}/api/auth/login"))
        .header("origin", format!("http://127.0.0.1:{port}"))
        .json(&serde_json::json!({"password":"webui-password-123"}))
        .send()
        .await
        .unwrap();
    assert_eq!(login.status(), reqwest::StatusCode::OK);
    let body: serde_json::Value = login.json().await.unwrap();
    assert_eq!(body["username"], "local");
    assert_eq!(body["totp_required"], true);

    let login = client
        .post(format!("http://127.0.0.1:{port}/api/auth/login"))
        .header("origin", format!("http://127.0.0.1:{port}"))
        .json(&serde_json::json!({
            "password":"webui-password-123",
            "totp":local_totp_code(&secret),
        }))
        .send()
        .await
        .unwrap();
    assert_eq!(login.status(), reqwest::StatusCode::OK);
    let body: serde_json::Value = login.json().await.unwrap();
    assert_eq!(body["username"], "local");
    assert!(body["token"].as_str().is_some_and(|t| !t.is_empty()));

    let (status, body) = json_request(
        &app,
        "POST",
        "/api/auth/totp/disable",
        Some(LOCAL_TOKEN),
        serde_json::json!({"password":"webui-password-123"}),
    )
    .await;
    assert_eq!(status, StatusCode::CONFLICT, "{body}");

    let stream = client
        .get(format!("http://127.0.0.1:{port}/api/threads/runs/events"))
        .bearer_auth(LOCAL_TOKEN)
        .send()
        .await
        .unwrap();
    assert_eq!(stream.status(), reqwest::StatusCode::OK);

    let started = std::time::Instant::now();
    let (status, body) = json_request(
        &app,
        "PUT",
        "/api/local-webui",
        Some(LOCAL_TOKEN),
        serde_json::json!({"enabled":false}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    assert_eq!(body["running"], false);
    assert!(started.elapsed() < std::time::Duration::from_secs(4));
    drop(stream);
}

#[tokio::test]
async fn local_webui_routes_are_owner_only_and_reject_port_zero() {
    let (app, db, _state) = make_app(Some(LOCAL_TOKEN)).await;
    let user = db
        .create_user(db::NewUser {
            username: "member".into(),
            password_hash: auth::password::hash("member-password-123").unwrap(),
            is_owner: false,
        })
        .await
        .unwrap();
    let session = db.create_session(user.id, 30, None, None).await.unwrap();

    let (status, _) = json_request(
        &app,
        "GET",
        "/api/local-webui",
        Some(&session.token),
        serde_json::json!({}),
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);
    let (status, _) = json_request(
        &app,
        "PUT",
        "/api/local-webui",
        Some(&session.token),
        serde_json::json!({"enabled":false}),
    )
    .await;
    assert_eq!(status, StatusCode::FORBIDDEN);

    let (status, body) = json_request(
        &app,
        "PUT",
        "/api/local-webui",
        Some(LOCAL_TOKEN),
        serde_json::json!({"enabled":false,"port":0}),
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST, "{body}");
}

#[tokio::test]
async fn local_webui_failed_port_move_keeps_the_old_listener() {
    let (app, _db, state) = make_app(Some(LOCAL_TOKEN)).await;
    let (status, body) = json_request(
        &app,
        "PATCH",
        "/api/auth/me/password",
        Some(LOCAL_TOKEN),
        serde_json::json!({"new_password":"webui-password-123"}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    enroll_local_totp(&app).await;

    let probe = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let port = probe.local_addr().unwrap().port();
    drop(probe);
    let (status, body) = json_request(
        &app,
        "PUT",
        "/api/local-webui",
        Some(LOCAL_TOKEN),
        serde_json::json!({"enabled":true,"port":port}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");

    let occupied = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let occupied_port = occupied.local_addr().unwrap().port();
    let (status, _) = json_request(
        &app,
        "PUT",
        "/api/local-webui",
        Some(LOCAL_TOKEN),
        serde_json::json!({"enabled":true,"port":occupied_port}),
    )
    .await;
    assert_eq!(status, StatusCode::CONFLICT);
    assert_eq!(state.local_webui.running_port().await, Some(port));

    let health = reqwest::Client::new()
        .get(format!("http://127.0.0.1:{port}/healthz"))
        .send()
        .await
        .unwrap();
    assert_eq!(health.status(), reqwest::StatusCode::OK);
    drop(occupied);
    state.local_webui.stop().await;
}

#[tokio::test]
async fn local_webui_restore_starts_a_persisted_listener() {
    let (app, db, state) = make_app(Some(LOCAL_TOKEN)).await;
    let (status, body) = json_request(
        &app,
        "PATCH",
        "/api/auth/me/password",
        Some(LOCAL_TOKEN),
        serde_json::json!({"new_password":"webui-password-123"}),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{body}");
    enroll_local_totp(&app).await;

    let probe = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let port = probe.local_addr().unwrap().port();
    drop(probe);
    db.set_local_webui(true, Some(port)).await.unwrap();

    devinorium::local_webui::restore(&state).await;

    assert_eq!(state.local_webui.running_port().await, Some(port));
    state.local_webui.stop().await;
}

#[tokio::test]
async fn setup_status_marks_username_optional_in_local_mode() {
    let (app, _db, _state) = make_app(Some(LOCAL_TOKEN)).await;
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/api/setup")
                .header("host", "localhost")
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let bytes = axum::body::to_bytes(resp.into_body(), 1024 * 1024)
        .await
        .unwrap();
    let json: serde_json::Value = serde_json::from_slice(&bytes).unwrap();
    assert_eq!(json["username_required"], false);
}

#[tokio::test]
async fn setup_status_requires_username_outside_local_mode() {
    let (app, _db, _state) = make_app(None).await;
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/api/setup")
                .header("host", "localhost")
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let bytes = axum::body::to_bytes(resp.into_body(), 1024 * 1024)
        .await
        .unwrap();
    let json: serde_json::Value = serde_json::from_slice(&bytes).unwrap();
    assert_eq!(json["username_required"], true);
}
