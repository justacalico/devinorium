//! Integration tests for the auth system: bootstrap, login, `me`, owner
//! account management, TOTP setup/verify, and role enforcement.
//!
//! These spin up a real axum app against a temp SQLite db.

#![cfg(test)]

use std::sync::Arc;

use axum::body::Body;
use axum::http::{Request, StatusCode};
use axum::routing::{get, Router};
use tower::ServiceExt;

use devinorium::{
    auth,
    config::Config,
    db,
    git::{GitRemoteService, GitService},
    providers, AppState,
};

async fn make_app(bootstrap_user: &str, bootstrap_pw: &str) -> (AppState, db::Db) {
    let dir = tempfile::tempdir().expect("tempdir").keep();
    let db_url = format!("sqlite:{}?mode=rwc", dir.join("test.db").display());
    let database = db::Db::connect(&db_url).await.expect("db connect");
    auth::bootstrap::run(&database, bootstrap_user, bootstrap_pw)
        .await
        .expect("bootstrap");

    sqlx::query("UPDATE users SET provider_command = '' WHERE username = ?")
        .bind(bootstrap_user)
        .execute(database.pool())
        .await
        .unwrap();

    let mut cfg = Config::load(&devinorium::config::RuntimeArgs {
        data_dir: Some(dir.join("server-data")),
        ..devinorium::config::RuntimeArgs::default()
    })
    .unwrap_or_else(|_| Config {
        host: "127.0.0.1".into(),
        port: 0,
        session_key: b"test-key-test-key-test-key-test-key".to_vec(),
        db_url: db_url.clone(),
        bootstrap_username: bootstrap_user.into(),
        bootstrap_password: bootstrap_pw.into(),
        home_dir: devinorium::config::default_home_dir().unwrap_or_else(|| {
            std::env::current_dir().unwrap_or_else(|_| std::path::PathBuf::from("."))
        }),
        trust_proxy: false,
        max_body_bytes: 1024 * 1024,
        secure_cookie: false,
        allowed_origin: None,
        local_token: None,
        tailscale_bin: "tailscale".into(),
        dev_mode: false,
        push_contact: "mailto:test@localhost".into(),
        satellite: false,
        node_name: String::new(),
        stdin_eof_wait_for_runs: false,
    });
    cfg.db_url = db_url;
    cfg.bootstrap_username = bootstrap_user.into();
    cfg.bootstrap_password = bootstrap_pw.into();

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
    (state, database)
}

fn build_router(state: AppState) -> Router {
    let public = devinorium::api::auth::router();
    let protected = Router::new()
        .route("/api/auth/me", get(devinorium::api::auth::me))
        .route(
            "/api/auth/me/password",
            axum::routing::patch(devinorium::api::auth::change_password),
        )
        .route(
            "/api/auth/totp/setup",
            axum::routing::post(devinorium::api::auth::totp_setup),
        )
        .route(
            "/api/auth/totp/verify",
            axum::routing::post(devinorium::api::auth::totp_verify),
        )
        .route(
            "/api/auth/totp/disable",
            axum::routing::post(devinorium::api::auth::totp_disable),
        )
        .merge(devinorium::api::accounts::router())
        .route_layer(axum::middleware::from_fn_with_state(
            state.clone(),
            auth::middleware::require_auth,
        ));
    Router::new()
        .merge(public)
        .merge(protected)
        .with_state(state)
}

async fn read_body(body: axum::body::Body) -> String {
    use axum::body::to_bytes;
    let bytes = to_bytes(body, 1024 * 1024).await.unwrap();
    String::from_utf8(bytes.to_vec()).unwrap()
}

async fn login(app: &Router, username: &str, password: &str) -> String {
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/auth/login")
                .header("content-type", "application/json")
                .body(Body::from(format!(
                    r#"{{"username":"{username}","password":"{password}"}}"#
                )))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    resp.headers()
        .get("set-cookie")
        .unwrap()
        .to_str()
        .unwrap()
        .split(';')
        .next()
        .unwrap()
        .to_string()
}

async fn login_token(app: &Router, username: &str, password: &str) -> String {
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/auth/login")
                .header("content-type", "application/json")
                .body(Body::from(format!(
                    r#"{{"username":"{username}","password":"{password}"}}"#
                )))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = read_body(resp.into_body()).await;
    let v: serde_json::Value = serde_json::from_str(&body).unwrap();
    v["token"].as_str().unwrap().to_string()
}

#[tokio::test]
async fn session_tokens_are_stored_hashed() {
    let (state, database) = make_app("owner", "supersecret123").await;
    let app = build_router(state);
    let cookie = login(&app, "owner", "supersecret123").await;
    let token = cookie
        .strip_prefix("devinorium_session=")
        .unwrap()
        .to_string();

    let stored: String = sqlx::query_scalar("SELECT token FROM sessions LIMIT 1")
        .fetch_one(database.pool())
        .await
        .unwrap();
    // The database holds SHA-256(token), never the bearer credential itself.
    assert_ne!(stored, token);
    assert_eq!(stored.len(), 64);
    assert!(stored.chars().all(|c| c.is_ascii_hexdigit()));
    assert_eq!(stored, devinorium::auth::tokens::token_hash(&token));
}

fn totp_code(secret: &str) -> String {
    use totp_rs::{Algorithm, Builder, Secret};
    Builder::new()
        .with_algorithm(Algorithm::SHA1)
        .with_digits(6)
        .with_skew(1)
        .with_step_duration(30)
        .with_secret(Secret::try_from_base32(secret).unwrap())
        .with_issuer(Some("devinorium"))
        .with_account_name("owner")
        .build()
        .unwrap()
        .generate_current()
        .to_string()
}

/// POST /api/auth/totp/setup with an optional JSON proof body.
async fn totp_setup_request(
    app: &Router,
    cookie: &str,
    body: Option<&str>,
) -> (StatusCode, String) {
    let mut req = Request::builder()
        .method("POST")
        .uri("/api/auth/totp/setup")
        .header("cookie", cookie);
    if let Some(b) = body {
        req = req.header("content-type", "application/json");
        let resp = app
            .clone()
            .oneshot(req.body(Body::from(b.to_string())).unwrap())
            .await
            .unwrap();
        return (resp.status(), read_body(resp.into_body()).await);
    }
    let resp = app
        .clone()
        .oneshot(req.body(Body::empty()).unwrap())
        .await
        .unwrap();
    (resp.status(), read_body(resp.into_body()).await)
}

async fn totp_disable_request(app: &Router, cookie: &str, body: Option<&str>) -> StatusCode {
    let mut req = Request::builder()
        .method("POST")
        .uri("/api/auth/totp/disable")
        .header("cookie", cookie);
    if let Some(b) = body {
        req = req.header("content-type", "application/json");
        let resp = app
            .clone()
            .oneshot(req.body(Body::from(b.to_string())).unwrap())
            .await
            .unwrap();
        return resp.status();
    }
    app.clone()
        .oneshot(req.body(Body::empty()).unwrap())
        .await
        .unwrap()
        .status()
}

async fn totp_verify_request(app: &Router, cookie: &str, code: &str) -> StatusCode {
    app.clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/auth/totp/verify")
                .header("cookie", cookie)
                .header("content-type", "application/json")
                .body(Body::from(format!(r#"{{"code":"{code}"}}"#)))
                .unwrap(),
        )
        .await
        .unwrap()
        .status()
}

/// Whether a fresh password login is challenged for a TOTP code.
async fn login_totp_required(app: &Router, username: &str, password: &str) -> bool {
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/auth/login")
                .header("content-type", "application/json")
                .body(Body::from(format!(
                    r#"{{"username":"{username}","password":"{password}"}}"#
                )))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = read_body(resp.into_body()).await;
    serde_json::from_str::<serde_json::Value>(&body).unwrap()["totp_required"]
        .as_bool()
        .unwrap()
}

/// Full enrollment: setup with password proof, then verify the new code.
async fn enroll_totp(app: &Router, cookie: &str, password: &str) -> String {
    let (status, body) = totp_setup_request(
        app,
        cookie,
        Some(&format!(r#"{{"password":"{password}"}}"#)),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "body: {body}");
    let secret = serde_json::from_str::<serde_json::Value>(&body).unwrap()["secret"]
        .as_str()
        .unwrap()
        .to_string();
    let code = totp_code(&secret);
    assert_eq!(
        totp_verify_request(app, cookie, &code).await,
        StatusCode::OK
    );
    secret
}

#[tokio::test]
async fn bootstrap_creates_owner() {
    let (_state, db) = make_app("owner", "supersecret123").await;
    let users = db.list_users().await.unwrap();
    assert_eq!(users.len(), 1);
    assert_eq!(users[0].username, "owner");
    assert_eq!(users[0].role, "user");
    assert!(users[0].is_owner);
}

#[tokio::test]
async fn bootstrap_ignores_bundled_local_account() {
    let dir = tempfile::tempdir().unwrap().keep();
    let db_url = format!("sqlite:{}?mode=rwc", dir.join("auth.db").display());
    let database = db::Db::connect(&db_url).await.unwrap();

    auth::bootstrap::run_local(&database).await.unwrap();
    auth::bootstrap::run(&database, "owner", "supersecret123")
        .await
        .unwrap();

    assert_eq!(database.count_users().await.unwrap(), 2);
    assert_eq!(database.count_interactive_users().await.unwrap(), 1);
    let owner = database
        .get_user_by_username("owner")
        .await
        .unwrap()
        .unwrap();
    assert!(owner.is_owner);
}

#[tokio::test]
async fn login_succeeds_with_correct_password() {
    let (state, _db) = make_app("owner", "supersecret123").await;
    let app = build_router(state.clone());
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/auth/login")
                .header("content-type", "application/json")
                .body(Body::from(
                    r#"{"username":"owner","password":"supersecret123"}"#,
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = read_body(resp.into_body()).await;
    assert!(body.contains("\"ok\":true"), "body: {body}");
}

#[tokio::test]
async fn login_returns_token_in_response() {
    let (state, _db) = make_app("owner", "supersecret123").await;
    let app = build_router(state.clone());
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/auth/login")
                .header("content-type", "application/json")
                .body(Body::from(
                    r#"{"username":"owner","password":"supersecret123"}"#,
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = read_body(resp.into_body()).await;
    let v: serde_json::Value = serde_json::from_str(&body).unwrap();
    assert_eq!(v["ok"], true);
    assert_eq!(v["username"], "owner");
    assert!(v["token"].as_str().unwrap().len() >= 16);
}

#[tokio::test]
async fn login_fails_with_wrong_password() {
    let (state, _db) = make_app("owner", "supersecret123").await;
    let app = build_router(state.clone());
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/auth/login")
                .header("content-type", "application/json")
                .body(Body::from(r#"{"username":"owner","password":"wrong"}"#))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn login_fails_for_nonexistent_user() {
    let (state, _db) = make_app("owner", "supersecret123").await;
    let app = build_router(state.clone());
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/auth/login")
                .header("content-type", "application/json")
                .body(Body::from(
                    r#"{"username":"ghost","password":"whatever12"}"#,
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn me_requires_auth() {
    let (state, _db) = make_app("owner", "supersecret123").await;
    let app = build_router(state.clone());
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/api/auth/me")
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn me_includes_is_owner() {
    let (state, _db) = make_app("owner", "supersecret123").await;
    let app = build_router(state.clone());
    let cookie = login(&app, "owner", "supersecret123").await;
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/api/auth/me")
                .header("cookie", cookie)
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = read_body(resp.into_body()).await;
    assert!(body.contains("\"is_owner\":true"), "body: {body}");
    assert!(body.contains("\"role\":\"user\""), "body: {body}");
}

#[tokio::test]
async fn full_login_then_me_flow() {
    let (state, _db) = make_app("owner", "supersecret123").await;
    let app = build_router(state.clone());

    // Login and capture cookie.
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/auth/login")
                .header("content-type", "application/json")
                .body(Body::from(
                    r#"{"username":"owner","password":"supersecret123"}"#,
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    let set_cookie = resp
        .headers()
        .get("set-cookie")
        .unwrap()
        .to_str()
        .unwrap()
        .to_string();
    let token = set_cookie
        .split(';')
        .next()
        .unwrap()
        .strip_prefix("devinorium_session=")
        .unwrap()
        .to_string();

    // Use cookie to call /me.
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/api/auth/me")
                .header("cookie", format!("devinorium_session={token}"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = read_body(resp.into_body()).await;
    assert!(body.contains("\"role\":\"user\""), "body: {body}");
    assert!(body.contains("\"username\":\"owner\""), "body: {body}");
    assert!(body.contains("\"is_owner\":true"), "body: {body}");
}

#[tokio::test]
async fn owner_creates_user() {
    let (state, _db) = make_app("owner", "supersecret123").await;
    let app = build_router(state.clone());
    let cookie = login(&app, "owner", "supersecret123").await;

    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/users")
                .header("content-type", "application/json")
                .header("cookie", &cookie)
                .body(Body::from(
                    r#"{"username":"alice","password":"alicepass123"}"#,
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body = read_body(resp.into_body()).await;
    let v = serde_json::from_str::<serde_json::Value>(&body).unwrap();
    assert_eq!(v["ok"], true);
    assert_eq!(v["username"], "alice");
    assert!(v["id"].is_i64());

    // The new user can log in.
    let _ = login(&app, "alice", "alicepass123").await;
}

#[tokio::test]
async fn non_owner_cannot_create_user() {
    let (state, _db) = make_app("owner", "supersecret123").await;
    let app = build_router(state.clone());
    let owner_cookie = login(&app, "owner", "supersecret123").await;

    // Owner creates alice.
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/users")
                .header("content-type", "application/json")
                .header("cookie", &owner_cookie)
                .body(Body::from(
                    r#"{"username":"alice","password":"alicepass123"}"#,
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);

    // Alice tries to create another user and is forbidden.
    let alice_cookie = login(&app, "alice", "alicepass123").await;
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/users")
                .header("content-type", "application/json")
                .header("cookie", &alice_cookie)
                .body(Body::from(
                    r#"{"username":"bob","password":"bobpass12345"}"#,
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::FORBIDDEN);
}

#[tokio::test]
async fn owner_can_list_users() {
    let (state, _db) = make_app("owner", "supersecret123").await;
    let app = build_router(state.clone());
    let cookie = login(&app, "owner", "supersecret123").await;

    // Create a second user so the list has more than one entry.
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/users")
                .header("content-type", "application/json")
                .header("cookie", &cookie)
                .body(Body::from(
                    r#"{"username":"alice","password":"alicepass123"}"#,
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);

    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/api/users")
                .header("cookie", &cookie)
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = read_body(resp.into_body()).await;
    let users = serde_json::from_str::<Vec<serde_json::Value>>(&body).unwrap();
    assert_eq!(users.len(), 2);
    assert!(users
        .iter()
        .any(|u| u["username"] == "owner" && u["is_owner"] == true));
    assert!(users
        .iter()
        .any(|u| u["username"] == "alice" && u["is_owner"] == false));
    // Sorted by id.
    assert!(users[0]["id"].as_i64().unwrap() < users[1]["id"].as_i64().unwrap());
}

#[tokio::test]
async fn owner_can_disable_user() {
    let (state, db) = make_app("owner", "supersecret123").await;
    let app = build_router(state.clone());
    let cookie = login(&app, "owner", "supersecret123").await;

    // Create bob.
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/users")
                .header("content-type", "application/json")
                .header("cookie", &cookie)
                .body(Body::from(
                    r#"{"username":"bob","password":"bobpass12345"}"#,
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let bob_id = serde_json::from_str::<serde_json::Value>(&read_body(resp.into_body()).await)
        .unwrap()["id"]
        .as_i64()
        .unwrap();

    // Bob can log in and use /me.
    let bob_cookie = login(&app, "bob", "bobpass12345").await;
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/api/auth/me")
                .header("cookie", &bob_cookie)
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    // Owner disables bob.
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("PATCH")
                .uri(format!("/api/users/{bob_id}"))
                .header("content-type", "application/json")
                .header("cookie", &cookie)
                .body(Body::from(r#"{"disabled":true}"#))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = read_body(resp.into_body()).await;
    assert!(body.contains("\"ok\":true"), "body: {body}");

    // Verify disabled flag in the DB.
    let bob = db.get_user_by_id(bob_id).await.unwrap().unwrap();
    assert!(bob.disabled);

    // Bob's existing session is now rejected.
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/api/auth/me")
                .header("cookie", &bob_cookie)
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn totp_setup_and_verify_flow() {
    let (state, _db) = make_app("owner", "supersecret123").await;
    let app = build_router(state.clone());

    // Login.
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/auth/login")
                .header("content-type", "application/json")
                .body(Body::from(
                    r#"{"username":"owner","password":"supersecret123"}"#,
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    let token = resp
        .headers()
        .get("set-cookie")
        .unwrap()
        .to_str()
        .unwrap()
        .split(';')
        .next()
        .unwrap()
        .strip_prefix("devinorium_session=")
        .unwrap()
        .to_string();

    // TOTP setup requires the account password as proof.
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/auth/totp/setup")
                .header("cookie", format!("devinorium_session={token}"))
                .header("content-type", "application/json")
                .body(Body::from(r#"{"password":"supersecret123"}"#))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = read_body(resp.into_body()).await;
    assert!(body.contains("secret"), "body: {body}");
    let secret = serde_json::from_str::<serde_json::Value>(&body).unwrap()["secret"]
        .as_str()
        .unwrap()
        .to_string();

    // Generate a valid current code from the secret.
    let code = totp_code(&secret);

    // Verify -> enables TOTP.
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/auth/totp/verify")
                .header("cookie", format!("devinorium_session={token}"))
                .header("content-type", "application/json")
                .body(Body::from(format!(r#"{{"code":"{code}"}}"#)))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    // Now login should require TOTP.
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/auth/login")
                .header("content-type", "application/json")
                .body(Body::from(
                    r#"{"username":"owner","password":"supersecret123"}"#,
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    let body = read_body(resp.into_body()).await;
    assert!(body.contains("\"totp_required\":true"), "body: {body}");
}

#[tokio::test]
async fn totp_setup_requires_password_proof() {
    let (state, _db) = make_app("owner", "supersecret123").await;
    let app = build_router(state.clone());
    let cookie = login(&app, "owner", "supersecret123").await;

    // No proof at all.
    let (status, _) = totp_setup_request(&app, &cookie, None).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);

    // Wrong password.
    let (status, _) =
        totp_setup_request(&app, &cookie, Some(r#"{"password":"wrongwrongwrong"}"#)).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);

    // Correct password.
    let (status, body) =
        totp_setup_request(&app, &cookie, Some(r#"{"password":"supersecret123"}"#)).await;
    assert_eq!(status, StatusCode::OK, "body: {body}");
}

#[tokio::test]
async fn totp_reenroll_keeps_active_factor_until_verified() {
    let (state, db) = make_app("owner", "supersecret123").await;
    let app = build_router(state.clone());
    let cookie = login(&app, "owner", "supersecret123").await;

    let old_secret = enroll_totp(&app, &cookie, "supersecret123").await;
    assert!(login_totp_required(&app, "owner", "supersecret123").await);

    // Re-enroll with the current code as proof: returns a different secret
    // and must NOT disable the existing factor.
    let (status, body) = totp_setup_request(
        &app,
        &cookie,
        Some(&format!(r#"{{"code":"{}"}}"#, totp_code(&old_secret))),
    )
    .await;
    assert_eq!(status, StatusCode::OK, "body: {body}");
    let new_secret = serde_json::from_str::<serde_json::Value>(&body).unwrap()["secret"]
        .as_str()
        .unwrap()
        .to_string();
    assert_ne!(old_secret, new_secret);

    let user = db.get_user_by_username("owner").await.unwrap().unwrap();
    assert!(user.totp_enabled, "reenroll must not disable totp");
    assert_eq!(user.totp_secret.as_deref(), Some(old_secret.as_str()));

    // The old factor still satisfies login while the replacement is pending.
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/auth/login")
                .header("content-type", "application/json")
                .body(Body::from(format!(
                    r#"{{"username":"owner","password":"supersecret123","totp":"{}"}}"#,
                    totp_code(&old_secret)
                )))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = read_body(resp.into_body()).await;
    assert!(body.contains("\"totp_required\":false"), "body: {body}");

    // A wrong code does not promote the pending secret.
    assert_eq!(
        totp_verify_request(&app, &cookie, "000000").await,
        StatusCode::UNAUTHORIZED
    );
    let user = db.get_user_by_username("owner").await.unwrap().unwrap();
    assert_eq!(user.totp_secret.as_deref(), Some(old_secret.as_str()));

    // The new code promotes the pending secret.
    assert_eq!(
        totp_verify_request(&app, &cookie, &totp_code(&new_secret)).await,
        StatusCode::OK
    );
    let user = db.get_user_by_username("owner").await.unwrap().unwrap();
    assert!(user.totp_enabled);
    assert_eq!(user.totp_secret.as_deref(), Some(new_secret.as_str()));
    assert!(user.totp_pending_secret.is_none());
}

#[tokio::test]
async fn totp_disable_requires_proof() {
    let (state, _db) = make_app("owner", "supersecret123").await;
    let app = build_router(state.clone());
    let cookie = login(&app, "owner", "supersecret123").await;
    enroll_totp(&app, &cookie, "supersecret123").await;

    // No proof, wrong password: both denied and the factor survives.
    assert_eq!(
        totp_disable_request(&app, &cookie, None).await,
        StatusCode::UNAUTHORIZED
    );
    assert_eq!(
        totp_disable_request(&app, &cookie, Some(r#"{"password":"wrongwrongwrong"}"#)).await,
        StatusCode::UNAUTHORIZED
    );
    assert!(login_totp_required(&app, "owner", "supersecret123").await);

    // The password disables it.
    assert_eq!(
        totp_disable_request(&app, &cookie, Some(r#"{"password":"supersecret123"}"#)).await,
        StatusCode::OK
    );
    assert!(!login_totp_required(&app, "owner", "supersecret123").await);

    // A current TOTP code also works.
    let secret = enroll_totp(&app, &cookie, "supersecret123").await;
    assert_eq!(
        totp_disable_request(
            &app,
            &cookie,
            Some(&format!(r#"{{"code":"{}"}}"#, totp_code(&secret))),
        )
        .await,
        StatusCode::OK
    );
    assert!(!login_totp_required(&app, "owner", "supersecret123").await);
}

#[tokio::test]
async fn totp_disable_clears_pending_secret() {
    let (state, db) = make_app("owner", "supersecret123").await;
    let app = build_router(state.clone());
    let cookie = login(&app, "owner", "supersecret123").await;
    let secret = enroll_totp(&app, &cookie, "supersecret123").await;

    // Start a re-enrollment, then disable: pending must be wiped too.
    let (status, _) = totp_setup_request(
        &app,
        &cookie,
        Some(&format!(r#"{{"code":"{}"}}"#, totp_code(&secret))),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(
        totp_disable_request(&app, &cookie, Some(r#"{"password":"supersecret123"}"#)).await,
        StatusCode::OK
    );
    let user = db.get_user_by_username("owner").await.unwrap().unwrap();
    assert!(user.totp_pending_secret.is_none());
    assert!(!user.totp_enabled);
    assert!(user.totp_secret.is_none());
}

#[tokio::test]
async fn change_password_requires_current_and_revokes_sessions() {
    let (state, _db) = make_app("owner", "supersecret123").await;
    let app = build_router(state.clone());
    let cookie = login(&app, "owner", "supersecret123").await;

    let patch = |body: &str, cookie: &str| {
        let app = app.clone();
        let cookie = cookie.to_string();
        let body = body.to_string();
        async move {
            app.oneshot(
                Request::builder()
                    .method("PATCH")
                    .uri("/api/auth/me/password")
                    .header("cookie", cookie)
                    .header("content-type", "application/json")
                    .body(Body::from(body))
                    .unwrap(),
            )
            .await
            .unwrap()
            .status()
        }
    };

    // Missing fields, weak new password, wrong current: all rejected.
    assert_eq!(patch(r#"{}"#, &cookie).await, StatusCode::BAD_REQUEST);
    assert_eq!(
        patch(
            r#"{"current_password":"supersecret123","new_password":"short"}"#,
            &cookie
        )
        .await,
        StatusCode::BAD_REQUEST
    );
    assert_eq!(
        patch(
            r#"{"current_password":"wrongwrongwrong","new_password":"newsecret456"}"#,
            &cookie
        )
        .await,
        StatusCode::UNAUTHORIZED
    );

    // Correct current password succeeds and kills every session.
    assert_eq!(
        patch(
            r#"{"current_password":"supersecret123","new_password":"newsecret456"}"#,
            &cookie
        )
        .await,
        StatusCode::OK
    );

    // The old session cookie is dead.
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/api/auth/me")
                .header("cookie", &cookie)
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::UNAUTHORIZED);

    // Old password fails, new password logs in.
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/auth/login")
                .header("content-type", "application/json")
                .body(Body::from(
                    r#"{"username":"owner","password":"supersecret123"}"#,
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::UNAUTHORIZED);
    login(&app, "owner", "newsecret456").await;
}

#[tokio::test]
async fn owner_password_reset_revokes_target_sessions() {
    let (state, db) = make_app("owner", "supersecret123").await;
    let app = build_router(state.clone());
    let cookie = login(&app, "owner", "supersecret123").await;

    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/users")
                .header("content-type", "application/json")
                .header("cookie", &cookie)
                .body(Body::from(
                    r#"{"username":"alice","password":"alicepass123"}"#,
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let alice_id = serde_json::from_str::<serde_json::Value>(&read_body(resp.into_body()).await)
        .unwrap()["id"]
        .as_i64()
        .unwrap();
    let alice_cookie = login(&app, "alice", "alicepass123").await;

    // A member cannot use the reset path.
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("PATCH")
                .uri(format!("/api/users/{alice_id}"))
                .header("content-type", "application/json")
                .header("cookie", &alice_cookie)
                .body(Body::from(r#"{"password":"takenover12345"}"#))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::FORBIDDEN);

    // The owner resets it: alice's session dies and the new password works.
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("PATCH")
                .uri(format!("/api/users/{alice_id}"))
                .header("content-type", "application/json")
                .header("cookie", &cookie)
                .body(Body::from(r#"{"password":"resetpass456"}"#))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/api/auth/me")
                .header("cookie", &alice_cookie)
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::UNAUTHORIZED);
    login(&app, "alice", "resetpass456").await;

    // Owner accounts cannot be reset through this path.
    let owner_id = db.get_user_by_username("owner").await.unwrap().unwrap().id;
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("PATCH")
                .uri(format!("/api/users/{owner_id}"))
                .header("content-type", "application/json")
                .header("cookie", &cookie)
                .body(Body::from(r#"{"password":"resetpass456"}"#))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn owner_cannot_disable_self() {
    let (state, _db) = make_app("owner", "supersecret123").await;
    let app = build_router(state.clone());
    let cookie = login(&app, "owner", "supersecret123").await;

    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("PATCH")
                .uri("/api/users/1")
                .header("content-type", "application/json")
                .header("cookie", &cookie)
                .body(Body::from(r#"{"disabled":true}"#))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn create_user_rejects_short_password() {
    let (state, _db) = make_app("owner", "supersecret123").await;
    let app = build_router(state.clone());
    let cookie = login(&app, "owner", "supersecret123").await;

    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/users")
                .header("content-type", "application/json")
                .header("cookie", &cookie)
                .body(Body::from(
                    r#"{"username":"alice","password":"short12345"}"#,
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn owner_cannot_disable_another_owner() {
    let (state, db) = make_app("owner", "supersecret123").await;
    let app = build_router(state.clone());
    let cookie = login(&app, "owner", "supersecret123").await;

    // Create a normal user and promote them to owner in the DB.
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/users")
                .header("content-type", "application/json")
                .header("cookie", &cookie)
                .body(Body::from(
                    r#"{"username":"alice","password":"alicepass123"}"#,
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let alice_id = serde_json::from_str::<serde_json::Value>(&read_body(resp.into_body()).await)
        .unwrap()["id"]
        .as_i64()
        .unwrap();
    db.set_user_owner(alice_id, true).await.unwrap();

    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("PATCH")
                .uri(format!("/api/users/{alice_id}"))
                .header("content-type", "application/json")
                .header("cookie", &cookie)
                .body(Body::from(r#"{"disabled":true}"#))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn bearer_token_allows_access_to_me() {
    let (state, _db) = make_app("owner", "supersecret123").await;
    let app = build_router(state.clone());
    let token = login_token(&app, "owner", "supersecret123").await;

    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/api/auth/me")
                .header("authorization", format!("Bearer {token}"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = read_body(resp.into_body()).await;
    assert!(body.contains("\"username\":\"owner\""), "body: {body}");
}
