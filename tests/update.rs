//! Integration tests for the server self-update endpoints: auth and the
//! environment guards (dev mode, bundled local mode) run before any
//! download happens, so they are safe to exercise end-to-end. The happy
//! path (download, checksum, binary swap) is covered by unit tests in
//! `src/update.rs` — running it here would replace the test binary.

#![cfg(test)]

use std::future::IntoFuture;
use std::path::Path;
use std::sync::Arc;

use axum::body::{to_bytes, Body};
use axum::http::{header, Request, StatusCode};
use axum::Router;
use tower::ServiceExt;

use devinorium::{
    auth,
    config::Config,
    db,
    git::{GitRemoteService, GitService},
    providers, AppState,
};

const LOCAL_TOKEN: &str = "test-local-token-0123456789abcdef";

/// Serializes tests that point the update service at a mock releases API
/// via `DEVINORIUM_UPDATE_API_URL`.
static ENV_LOCK: tokio::sync::Mutex<()> = tokio::sync::Mutex::const_new(());

async fn make_app(dev_mode: bool, local_token: Option<&str>) -> (Router, db::Db, AppState) {
    let dir = tempfile::tempdir().expect("tempdir").keep();
    let db_url = format!("sqlite:{}?mode=rwc", dir.join("update.db").display());
    let database = db::Db::connect(&db_url).await.expect("db connect");
    auth::bootstrap::run(&database, "owner", "supersecret123")
        .await
        .expect("bootstrap");
    auth::bootstrap::run_local(&database)
        .await
        .expect("local bootstrap");

    let cfg = Config {
        host: "127.0.0.1".into(),
        port: 0,
        session_key: b"test-key-test-key-test-key-test-key".to_vec(),
        db_url,
        bootstrap_username: "owner".into(),
        bootstrap_password: "supersecret123".into(),
        home_dir: dir.join("files"),
        default_model: "glm-5-2".into(),
        trust_proxy: false,
        max_body_bytes: 1024 * 1024,
        secure_cookie: false,
        allowed_origin: None,
        local_token: local_token.map(str::to_string),
        tailscale_bin: "tailscale".into(),
        dev_mode,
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
    let app = devinorium::build_app(state.clone());
    (app, database, state)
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

async fn create_project_and_thread(app: &Router, cookie: &str, path: &Path) -> String {
    let project_body = serde_json::json!({
        "name": "update-guard-project",
        "path": path,
    })
    .to_string();
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/projects", cookie, &project_body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    let project_id = body["id"].as_i64().unwrap();

    let thread_body = serde_json::json!({
        "project_id": project_id,
        "title": "update guard",
    })
    .to_string();
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/threads", cookie, &thread_body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let body: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    body["id"].as_str().unwrap().to_string()
}

fn multipart_post(uri: String, cookie: &str, fields: &[(&str, &str)]) -> Request<Body> {
    let boundary = "----updateguardboundary";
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
        .header("cookie", cookie)
        .header(
            "content-type",
            format!("multipart/form-data; boundary={boundary}"),
        )
        .body(Body::from(body))
        .unwrap()
}

fn bearer(method: &str, uri: &str, token: &str, body: &str) -> Request<Body> {
    let mut b = Request::builder()
        .method(method)
        .uri(uri)
        .header(header::HOST, "localhost")
        .header(header::ORIGIN, "http://localhost")
        .header("authorization", format!("Bearer {token}"));
    if !body.is_empty() {
        b = b.header("content-type", "application/json");
    }
    b.body(Body::from(body.to_string())).unwrap()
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
                .header("content-type", "application/json")
                .body(Body::from(
                    r#"{"username":"owner","password":"supersecret123"}"#,
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let sc = resp.headers().get("set-cookie").unwrap().to_str().unwrap();
    sc.split(';').next().unwrap().to_string()
}

async fn create_user(app: &Router, owner_cookie: &str, username: &str) -> String {
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/users",
            owner_cookie,
            &format!(r#"{{"username":"{username}","password":"usersecret123"}}"#),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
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
                    r#"{{"username":"{username}","password":"usersecret123"}}"#
                )))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let sc = resp.headers().get("set-cookie").unwrap().to_str().unwrap();
    sc.split(';').next().unwrap().to_string()
}

async fn body_str(b: Body) -> String {
    String::from_utf8(to_bytes(b, 1024 * 1024).await.unwrap().to_vec()).unwrap()
}

/// Serve a canned GitLab releases response from a loopback mock.
async fn mock_releases_api(body: serde_json::Value) -> String {
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let port = listener.local_addr().unwrap().port();
    let app = axum::Router::new().route(
        "/releases",
        axum::routing::get(move || {
            let body = body.clone();
            async move { axum::Json(body) }
        }),
    );
    tokio::spawn(axum::serve(listener, app).into_future());
    format!("http://127.0.0.1:{port}")
}

#[tokio::test]
async fn update_endpoints_require_auth() {
    let (app, _db, _state) = make_app(false, None).await;
    for (method, uri) in [
        ("GET", "/api/server/update/check"),
        ("POST", "/api/server/update/apply"),
        ("GET", "/api/server/update/auto"),
        ("PUT", "/api/server/update/auto"),
    ] {
        let resp = app
            .clone()
            .oneshot(
                Request::builder()
                    .method(method)
                    .uri(uri)
                    .header(header::HOST, "localhost")
                    .header(header::ORIGIN, "http://localhost")
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::UNAUTHORIZED, "{method} {uri}");
    }
}

#[tokio::test]
async fn update_endpoints_are_owner_only() {
    let (app, _db, _state) = make_app(false, None).await;
    let owner_cookie = login(&app).await;
    let cookie = create_user(&app, &owner_cookie, "alice").await;

    for (method, uri, body) in [
        ("GET", "/api/server/update/check", "{}"),
        ("POST", "/api/server/update/apply", "{}"),
        ("GET", "/api/server/update/auto", "{}"),
        ("PUT", "/api/server/update/auto", r#"{"enabled":false}"#),
    ] {
        let resp = app
            .clone()
            .oneshot(authed(method, uri, &cookie, body))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::FORBIDDEN, "{method} {uri}");
    }
}

#[tokio::test]
async fn apply_is_rejected_in_dev_mode() {
    let (app, _db, _state) = make_app(true, None).await;
    // Dev mode maps every request onto the local owner; the dev-mode guard
    // rejects before any download starts.
    let resp = app
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/api/server/update/apply")
                .header(header::HOST, "localhost")
                .header(header::ORIGIN, "http://localhost")
                .header("content-type", "application/json")
                .body(Body::from("{}"))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CONFLICT);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("development instances"));
}

#[tokio::test]
async fn apply_is_rejected_in_bundled_local_mode() {
    let (app, _db, _state) = make_app(false, Some(LOCAL_TOKEN)).await;
    let resp = app
        .oneshot(bearer(
            "POST",
            "/api/server/update/apply",
            LOCAL_TOKEN,
            "{}",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CONFLICT);
    let body = body_str(resp.into_body()).await;
    assert!(body.contains("bundled server"));
}

#[tokio::test]
async fn check_reports_not_updatable_in_bundled_local_mode() {
    let (app, _db, _state) = make_app(false, Some(LOCAL_TOKEN)).await;
    // No releases API is configured; a bundled instance must not hit the
    // network at all, so this answers purely from the environment.
    let resp = app
        .oneshot(bearer("GET", "/api/server/update/check", LOCAL_TOKEN, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert!(!body["updatable"].as_bool().unwrap());
    assert_eq!(body["reason"].as_str().unwrap(), "local_mode");
    assert!(body["latest_tag"].is_null());
}

#[tokio::test]
async fn check_reports_release_and_apply_reports_no_update() {
    let _guard = ENV_LOCK.lock().await;
    // A mock releases API whose newest tag is older than the running build.
    let base = mock_releases_api(serde_json::json!([
        {"tag_name": "nightly", "assets": {"links": []}},
        {"tag_name": "v0.0.1", "assets": {"links": []}},
    ]))
    .await;
    std::env::set_var("DEVINORIUM_UPDATE_API_URL", &base);

    let (app, _db, _state) = make_app(false, None).await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/server/update/check", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(
        body["current_version"].as_str().unwrap(),
        env!("CARGO_PKG_VERSION")
    );
    assert_eq!(body["latest_tag"].as_str().unwrap(), "v0.0.1");
    assert!(!body["update_available"].as_bool().unwrap());
    assert_eq!(
        body["updatable"].as_bool().unwrap(),
        devinorium::update::platform_asset_suffix().is_some()
    );

    // The owner can POST apply; with nothing newer it is a conflict, and
    // no binary is touched.
    let resp = app
        .oneshot(authed("POST", "/api/server/update/apply", &cookie, "{}"))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CONFLICT);
    assert!(body_str(resp.into_body()).await.contains("no update"));
}

#[tokio::test]
async fn auto_update_setting_defaults_on_and_roundtrips() {
    let (app, db, _state) = make_app(false, None).await;
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/server/update/auto", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(body["enabled"], true);

    let resp = app
        .clone()
        .oneshot(authed(
            "PUT",
            "/api/server/update/auto",
            &cookie,
            r#"{"enabled":false}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(body["enabled"], false);
    assert!(!db.get_auto_update_enabled().await.unwrap());

    let resp = app
        .oneshot(authed(
            "PUT",
            "/api/server/update/auto",
            &cookie,
            r#"{"enabled":true}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    assert!(db.get_auto_update_enabled().await.unwrap());
}

#[tokio::test]
async fn auto_update_check_honors_opt_out_before_touching_the_network() {
    let (_app, db, state) = make_app(false, None).await;
    db.set_auto_update_enabled(false).await.unwrap();
    let service = devinorium::update::UpdateService::with_base_url("http://127.0.0.1:9");

    assert!(matches!(
        devinorium::auto_update::check_for_update(&state, &service).await,
        devinorium::auto_update::AutoUpdateCheck::Disabled
    ));
}

#[tokio::test]
async fn auto_update_check_returns_release_status_when_enabled() {
    let base = mock_releases_api(serde_json::json!([
        {"tag_name": "v0.0.0", "assets": {"links": []}}
    ]))
    .await;
    let (_app, _db, state) = make_app(false, None).await;
    let service = devinorium::update::UpdateService::with_base_url(base);

    match devinorium::auto_update::check_for_update(&state, &service).await {
        devinorium::auto_update::AutoUpdateCheck::Current(check) => {
            assert!(!check.update_available);
        }
        _ => panic!("enabled auto-update check should query releases"),
    }
}

#[tokio::test]
async fn auto_update_check_reports_release_errors_as_failed() {
    let (_app, _db, state) = make_app(false, None).await;
    let service = devinorium::update::UpdateService::with_base_url("http://127.0.0.1:9");

    assert!(matches!(
        devinorium::auto_update::check_for_update(&state, &service).await,
        devinorium::auto_update::AutoUpdateCheck::Failed
    ));
}

#[tokio::test]
async fn failed_auto_apply_releases_the_idle_guard() {
    let (_app, _db, state) = make_app(false, None).await;
    let dir = tempfile::tempdir().unwrap();
    let exe = dir.path().join("devinorium");
    std::fs::write(&exe, b"old-server").unwrap();
    let service = devinorium::update::UpdateService::with_base_url("http://127.0.0.1:9");

    assert!(matches!(
        devinorium::auto_update::apply_when_idle(&state, &service, &exe).await,
        devinorium::auto_update::AutoApplyOutcome::Failed(_)
    ));
    state
        .thread_runner
        .start("after-failure".into(), 1, |_run| async { Ok(()) })
        .await
        .unwrap();
}

#[cfg(unix)]
async fn mock_update_binary(binary: Vec<u8>) -> (String, tempfile::TempDir) {
    use sha2::Digest;

    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let port = listener.local_addr().unwrap().port();
    let base = format!("http://127.0.0.1:{port}");
    let suffix = devinorium::update::platform_asset_suffix().expect("test platform has a binary");
    let asset = format!("devinorium-v9999.0.0-server-{suffix}");
    let bin_url = format!("{base}/bin");
    let sums_url = format!("{base}/sums");
    let sums = format!(
        "{:x}  {asset}
",
        sha2::Sha256::digest(&binary)
    );
    let releases = serde_json::json!([
        {
            "tag_name": "v9999.0.0",
            "assets": {"links": [
                {"name": asset, "url": bin_url.clone(), "direct_asset_url": bin_url},
                {"name": "SHA256SUMS.txt", "url": sums_url.clone(), "direct_asset_url": sums_url},
            ]},
        }
    ]);
    let app = axum::Router::new()
        .route(
            "/releases",
            axum::routing::get(move || {
                let releases = releases.clone();
                async move { axum::Json(releases) }
            }),
        )
        .route(
            "/bin",
            axum::routing::get(move || {
                let binary = binary.clone();
                async move { binary }
            }),
        )
        .route(
            "/sums",
            axum::routing::get(move || {
                let sums = sums.clone();
                async move { sums }
            }),
        );
    tokio::spawn(axum::serve(listener, app).into_future());
    (base, tempfile::tempdir().unwrap())
}

#[cfg(unix)]
#[tokio::test]
async fn auto_apply_installs_only_after_threads_become_idle() {
    if devinorium::update::platform_asset_suffix().is_none() {
        return;
    }
    let (_app, _db, state) = make_app(false, None).await;
    let binary = b"updated-server".to_vec();
    let (base, dir) = mock_update_binary(binary.clone()).await;
    let exe = dir.path().join("devinorium");
    std::fs::write(&exe, b"old-server").unwrap();
    let service = devinorium::update::UpdateService::with_base_url(base);

    let (finish_tx, finish_rx) = tokio::sync::oneshot::channel::<()>();
    state
        .thread_runner
        .start("busy".into(), 1, |_run| async move {
            let _ = finish_rx.await;
            Ok(())
        })
        .await
        .unwrap();
    assert!(matches!(
        devinorium::auto_update::apply_when_idle(&state, &service, &exe).await,
        devinorium::auto_update::AutoApplyOutcome::ThreadsRunning
    ));
    assert_eq!(std::fs::read(&exe).unwrap(), b"old-server");

    finish_tx.send(()).unwrap();
    for _ in 0..100 {
        if state.thread_runner.running_ids().await.is_empty() {
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(10)).await;
    }
    assert!(state.thread_runner.running_ids().await.is_empty());

    let outcome = devinorium::auto_update::apply_when_idle(&state, &service, &exe).await;
    assert!(matches!(
        outcome,
        devinorium::auto_update::AutoApplyOutcome::Applied(_)
    ));
    assert_eq!(std::fs::read(&exe).unwrap(), binary);
}

#[tokio::test]
async fn send_is_rejected_while_idle_update_guard_is_held() {
    let (app, db, state) = make_app(false, None).await;
    let cookie = login(&app).await;
    let project_dir = tempfile::tempdir().unwrap();
    let tid = create_project_and_thread(&app, &cookie, project_dir.path()).await;
    let _guard = state
        .thread_runner
        .try_lock_idle_for_update()
        .await
        .unwrap();

    let resp = app
        .oneshot(multipart_post(
            format!("/api/threads/{tid}/send/stream"),
            &cookie,
            &[("prompt", "hello")],
        ))
        .await
        .unwrap();

    assert_eq!(resp.status(), StatusCode::CONFLICT);
    assert!(body_str(resp.into_body())
        .await
        .contains("server update in progress"));
    assert!(db.list_messages(&tid).await.unwrap().is_empty());
}

#[tokio::test]
async fn resend_is_rejected_while_idle_update_guard_is_held() {
    let (app, db, state) = make_app(false, None).await;
    let cookie = login(&app).await;
    let project_dir = tempfile::tempdir().unwrap();
    let tid = create_project_and_thread(&app, &cookie, project_dir.path()).await;
    let anchor = db
        .add_message(db::NewMessage {
            thread_id: tid.clone(),
            role: "user".into(),
            content: "hello".into(),
            thinking: None,
            parts: "[]".into(),
            attachments: "[]".into(),
            model: "glm-5-2".into(),
            client_message_id: None,
        })
        .await
        .unwrap();
    let _guard = state
        .thread_runner
        .try_lock_idle_for_update()
        .await
        .unwrap();

    let resp = app
        .oneshot(multipart_post(
            format!("/api/threads/{tid}/messages/{}/resend", anchor.id),
            &cookie,
            &[],
        ))
        .await
        .unwrap();

    assert_eq!(resp.status(), StatusCode::CONFLICT);
    assert!(body_str(resp.into_body())
        .await
        .contains("server update in progress"));
}
