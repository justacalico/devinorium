//! Integration tests for satellite pairing: the node protocol surface
//! (`/api/node/*`), the pairing-code handshake, and the hub-side node
//! endpoints (`/api/federation/*`).

#![cfg(test)]

use std::sync::atomic::AtomicBool;
use std::sync::Arc;

use axum::body::{to_bytes, Body};
use axum::http::{header, Request, StatusCode};
use axum::Router;
use tower::ServiceExt;

use devinorium::db::federation_nodes::NewFederationNode;
use devinorium::satellite::{NodeRun, SatelliteState};
use devinorium::{
    auth,
    config::Config,
    db,
    git::{GitRemoteService, GitService},
    providers, AppState,
};

async fn make_state() -> (AppState, db::Db) {
    let dir = tempfile::tempdir().expect("tempdir").keep();
    let db_url = format!("sqlite:{}?mode=rwc", dir.join("fed.db").display());
    let database = db::Db::connect(&db_url).await.expect("db connect");
    auth::bootstrap::run(&database, "owner", "supersecret123")
        .await
        .expect("bootstrap");
    sqlx::query("UPDATE users SET provider_command = ''")
        .execute(database.pool())
        .await
        .unwrap();

    let cfg = Config {
        host: "127.0.0.1".into(),
        port: 0,
        session_key: b"test-key-test-key-test-key-test-key".to_vec(),
        db_url,
        bootstrap_username: "owner".into(),
        bootstrap_password: "supersecret123".into(),
        home_dir: dir.join("home"),
        trust_proxy: false,
        max_body_bytes: 1024 * 1024,
        secure_cookie: false,
        allowed_origin: None,
        local_token: None,
        tailscale_bin: "tailscale".into(),
        dev_mode: false,
        push_contact: "mailto:test@localhost".into(),
        satellite: false,
        node_name: "test-hub".into(),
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
        http_client: devinorium::federation::http_client(),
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

fn test_config(dir: &std::path::Path, satellite: bool) -> Config {
    Config {
        host: "127.0.0.1".into(),
        port: 0,
        session_key: b"test-key-test-key-test-key-test-key".to_vec(),
        db_url: format!("sqlite:{}?mode=rwc", dir.join("x.db").display()),
        bootstrap_username: "owner".into(),
        bootstrap_password: "supersecret123".into(),
        home_dir: dir.join("home"),
        trust_proxy: false,
        max_body_bytes: 1024 * 1024,
        secure_cookie: false,
        allowed_origin: None,
        local_token: None,
        tailscale_bin: "tailscale".into(),
        dev_mode: false,
        push_contact: "mailto:test@localhost".into(),
        satellite,
        node_name: "test-sat".into(),
        stdin_eof_wait_for_runs: false,
    }
}

async fn serve(app: Router) -> String {
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0")
        .await
        .expect("bind");
    let addr = listener.local_addr().unwrap();
    tokio::spawn(async move {
        let _ = axum::serve(
            listener,
            app.into_make_service_with_connect_info::<std::net::SocketAddr>(),
        )
        .await;
    });
    format!("http://{addr}")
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

async fn body_str(b: Body) -> String {
    let bytes = to_bytes(b, 8 * 1024 * 1024).await.unwrap();
    String::from_utf8(bytes.to_vec()).unwrap()
}

fn authed(method: &str, uri: &str, cookie: &str, body: &str) -> Request<Body> {
    let mut b = Request::builder()
        .method(method)
        .uri(uri)
        .header(header::HOST, "localhost")
        .header(header::ORIGIN, "http://localhost")
        .header(header::COOKIE, cookie);
    if !body.is_empty() {
        b = b.header("content-type", "application/json");
    }
    b.body(Body::from(body.to_string())).unwrap()
}

/// A satellite app on a temp home dir plus its URL. Keeps the tempdir and
/// state alive for the test via the returned guards.
struct Satellite {
    url: String,
    code: String,
    short_code: String,
    state: std::sync::Arc<SatelliteState>,
    _dir: tempfile::TempDir,
}

async fn start_satellite() -> Satellite {
    start_named_satellite("test-sat").await
}

async fn start_named_satellite(node_name: &str) -> Satellite {
    let dir = tempfile::tempdir().expect("tempdir");
    let mut cfg = test_config(dir.path(), true);
    cfg.node_name = node_name.to_string();
    let state = SatelliteState::load(&cfg).await;
    let pairing = state.pairing.read().await;
    let code = pairing.long_code.clone();
    let short_code = pairing.short_code.clone();
    drop(pairing);
    let app = devinorium::satellite::build_app(state.clone());
    let url = serve(app).await;
    if let Some(port) = url
        .rsplit_once(':')
        .and_then(|(_, port)| port.parse::<u16>().ok())
    {
        state.set_bound_addr(std::net::SocketAddr::new(
            std::net::IpAddr::V4(std::net::Ipv4Addr::LOCALHOST),
            port,
        ));
    }
    Satellite {
        url,
        code,
        short_code,
        state,
        _dir: dir,
    }
}

// ---------------------------------------------------------------------
// Satellite surface
// ---------------------------------------------------------------------

#[tokio::test]
async fn satellite_info_reports_satellite_mode() {
    let sat = start_satellite().await;
    let resp = reqwest::get(format!("{}/api/node/info", sat.url))
        .await
        .unwrap();
    assert_eq!(resp.status(), 200);
    let v: serde_json::Value = resp.json().await.unwrap();
    assert_eq!(v["satellite"], true);
    assert_eq!(v["node_id"], sat.state.node_id);
    assert_eq!(v["name"], "test-sat");

    let unnamed = start_named_satellite("").await;
    let resp = reqwest::get(format!("{}/api/node/info", unnamed.url))
        .await
        .unwrap();
    let unnamed_info: serde_json::Value = resp.json().await.unwrap();
    assert_eq!(
        unnamed_info["name"].as_str().unwrap(),
        devinorium::machine_name::resolve("")
    );

    let resp = reqwest::get(format!("{}/api/node/info?nonce=proof", sat.url))
        .await
        .unwrap();
    let v: serde_json::Value = resp.json().await.unwrap();
    assert!(devinorium::node::verify_identity_signature(
        v["identity_key"].as_str().unwrap(),
        &devinorium::node::info_signature_message("proof"),
        v["signature"].as_str().unwrap(),
    ));
}

#[tokio::test]
async fn satellite_pair_issues_token_and_gates_api() {
    let sat = start_satellite().await;
    let client = reqwest::Client::new();

    // Without a token every protected endpoint rejects.
    for path in ["files/stat", "terminal/sessions"] {
        let resp = client
            .post(format!("{}/api/node/{path}", sat.url))
            .body("{}")
            .header("content-type", "application/json")
            .send()
            .await
            .unwrap();
        assert_eq!(resp.status(), 401, "{path}");
    }

    // Wrong code: 401.
    let resp = client
        .post(format!("{}/api/node/pair", sat.url))
        .json(&serde_json::json!({"code": "XXXX-XXXX-XXXX-XXXX"}))
        .send()
        .await
        .unwrap();
    assert_eq!(resp.status(), 401);

    // Correct code (with dashes stripped on input): issues a token.
    let resp = client
        .post(format!("{}/api/node/pair", sat.url))
        .json(&serde_json::json!({"code": sat.code.replace('-', "")}))
        .send()
        .await
        .unwrap();
    assert_eq!(resp.status(), 200);
    let v: serde_json::Value = resp.json().await.unwrap();
    let token = v["token"].as_str().unwrap().to_string();
    assert_eq!(token.len(), 64);
    assert!(!v["identity_key"].as_str().unwrap().is_empty());
    assert_eq!(v["node_id"], sat.state.node_id);

    // The issued token unlocks the API.
    let resp = client
        .post(format!("{}/api/node/files/stat", sat.url))
        .bearer_auth(&token)
        .json(&serde_json::json!({"paths": ["/tmp"]}))
        .send()
        .await
        .unwrap();
    assert_eq!(resp.status(), 200);
    let v: serde_json::Value = resp.json().await.unwrap();
    assert_eq!(v["results"]["/tmp"]["exists"], true);
}

#[tokio::test]
async fn satellite_short_pairing_code_issues_token() {
    let sat = start_satellite().await;
    let client = reqwest::Client::new();

    let resp = client
        .post(format!("{}/api/node/pair", sat.url))
        .json(&serde_json::json!({"code": sat.short_code}))
        .send()
        .await
        .unwrap();
    assert_eq!(resp.status(), 200);
    let v: serde_json::Value = resp.json().await.unwrap();
    assert_eq!(v["token"].as_str().unwrap().len(), 64);
    assert!(v["identity_key"].as_str().unwrap().len() >= 64);
}

#[tokio::test]
async fn satellite_revoke_removes_only_the_calling_credential() {
    let sat = start_satellite().await;
    let client = reqwest::Client::new();
    let resp = client
        .post(format!("{}/api/node/pair", sat.url))
        .json(&serde_json::json!({"code": sat.code}))
        .send()
        .await
        .unwrap();
    let token = resp.json::<serde_json::Value>().await.unwrap()["token"]
        .as_str()
        .unwrap()
        .to_string();
    assert!(sat.state.has_token(&token).await);

    let resp = client
        .post(format!("{}/api/node/revoke", sat.url))
        .bearer_auth(&token)
        .send()
        .await
        .unwrap();
    assert_eq!(resp.status(), 204);
    assert!(!sat.state.has_token(&token).await);

    let resp = client
        .post(format!("{}/api/node/files/stat", sat.url))
        .bearer_auth(&token)
        .json(&serde_json::json!({"paths": ["/tmp"]}))
        .send()
        .await
        .unwrap();
    assert_eq!(resp.status(), 401);
}

#[tokio::test]
async fn satellite_pair_locks_out_after_failed_attempts() {
    let sat = start_satellite().await;
    let client = reqwest::Client::new();
    for _ in 0..10 {
        let resp = client
            .post(format!("{}/api/node/pair", sat.url))
            .json(&serde_json::json!({"code": "AAAA-AAAA-AAAA-AAAA"}))
            .send()
            .await
            .unwrap();
        assert_eq!(resp.status(), 401);
    }
    // Even the right code is locked out now.
    let resp = client
        .post(format!("{}/api/node/pair", sat.url))
        .json(&serde_json::json!({"code": sat.code}))
        .send()
        .await
        .unwrap();
    assert_eq!(resp.status(), 429);
}

#[tokio::test]
async fn satellite_identity_survives_reload() {
    let dir = tempfile::tempdir().expect("tempdir");
    let cfg = test_config(dir.path(), true);
    let first = SatelliteState::load(&cfg).await;
    let first_id = first.node_id.clone();
    let token = first.issue_token().await;
    first.remember_hub_link(&token, "http://hub.test").await;
    drop(first);

    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let mode = std::fs::metadata(dir.path().join("home/.devinorium/satellite-state.json"))
            .unwrap()
            .permissions()
            .mode()
            & 0o777;
        assert_eq!(mode, 0o600);
    }

    let second = SatelliteState::load(&cfg).await;
    assert_eq!(second.node_id, first_id);
    assert!(second.has_token(&token).await);
    assert_eq!(
        second.hub_links().await,
        vec![(
            devinorium::node::hash_node_token(&token),
            "http://hub.test".to_string()
        )]
    );
    // The pairing code rotates every boot.
    assert_ne!(second.pairing.read().await.long_code, "");
    assert_ne!(second.pairing.read().await.short_code, "");
}

#[tokio::test]
async fn satellite_files_and_git_dispatch() {
    let sat = start_satellite().await;
    let client = reqwest::Client::new();
    let resp = client
        .post(format!("{}/api/node/pair", sat.url))
        .json(&serde_json::json!({"code": sat.code}))
        .send()
        .await
        .unwrap();
    let token = resp.json::<serde_json::Value>().await.unwrap()["token"]
        .as_str()
        .unwrap()
        .to_string();

    // File write + read round trip.
    let resp = client
        .put(format!("{}/api/node/files/content", sat.url))
        .bearer_auth(&token)
        .json(&serde_json::json!({
            "root": sat.state.home_dir.to_string_lossy(),
            "path": "hello.txt",
            "content": "hi there",
        }))
        .send()
        .await
        .unwrap();
    assert_eq!(resp.status(), 200);

    let resp = client
        .post(format!("{}/api/node/files/stat", sat.url))
        .bearer_auth(&token)
        .json(&serde_json::json!({"root": sat.state.home_dir.to_string_lossy(), "paths": ["hello.txt"]}))
        .send()
        .await
        .unwrap();
    let v: serde_json::Value = resp.json().await.unwrap();
    assert_eq!(v["results"]["hello.txt"]["exists"], true);
    assert!(v["results"]["hello.txt"]["filesystem_total"].is_number());
    assert!(v["results"]["hello.txt"]["filesystem_available"].is_number());
    #[cfg(unix)]
    assert!(v["results"]["hello.txt"]["filesystem_id"].is_number());

    // Git dispatch on a non-repo reports not_repo, not a server error.
    let resp = client
        .post(format!("{}/api/node/git/repo_status", sat.url))
        .bearer_auth(&token)
        .json(&serde_json::json!({"repo": sat.state.home_dir.to_string_lossy()}))
        .send()
        .await
        .unwrap();
    assert_eq!(resp.status(), 200);
    let v: serde_json::Value = resp.json().await.unwrap();
    assert_eq!(v["is_repo"], false);

    let repo = sat.state.home_dir.join("repo");
    std::fs::create_dir_all(&repo).unwrap();
    let init = std::process::Command::new("git")
        .args(["init", "-b", "main"])
        .current_dir(&repo)
        .output()
        .unwrap();
    assert!(init.status.success());
    std::fs::write(repo.join("f"), "x").unwrap();
    for args in [
        vec!["add", "f"],
        vec![
            "-c",
            "user.email=test@example.com",
            "-c",
            "user.name=Test",
            "commit",
            "-m",
            "init",
        ],
    ] {
        let out = std::process::Command::new("git")
            .args(&args)
            .current_dir(&repo)
            .output()
            .unwrap();
        assert!(out.status.success(), "{out:?}");
    }

    for (method, extra, expected) in [
        (
            "worktree_dirty",
            serde_json::json!({}),
            serde_json::json!(false),
        ),
        (
            "ref_exists",
            serde_json::json!({"reference":"HEAD"}),
            serde_json::json!(true),
        ),
        (
            "branch_unique_committed_at",
            serde_json::json!({"branch":"main"}),
            serde_json::json!(null),
        ),
        (
            "branch_pushed_anywhere",
            serde_json::json!({"branch":"main"}),
            serde_json::json!(false),
        ),
        ("fetch", serde_json::json!({}), serde_json::json!(null)),
    ] {
        let mut body = serde_json::json!({"repo": repo.to_string_lossy()});
        body.as_object_mut()
            .unwrap()
            .extend(extra.as_object().unwrap().clone());
        let resp = client
            .post(format!("{}/api/node/git/{method}", sat.url))
            .bearer_auth(&token)
            .json(&body)
            .send()
            .await
            .unwrap();
        assert_eq!(resp.status(), 200, "{method}");
        let v: serde_json::Value = resp.json().await.unwrap();
        assert_eq!(v, expected, "{method}");
    }
}

#[tokio::test]
async fn satellite_run_rejects_bad_requests() {
    let sat = start_satellite().await;
    let client = reqwest::Client::new();
    let resp = client
        .post(format!("{}/api/node/pair", sat.url))
        .json(&serde_json::json!({"code": sat.code}))
        .send()
        .await
        .unwrap();
    let token = resp.json::<serde_json::Value>().await.unwrap()["token"]
        .as_str()
        .unwrap()
        .to_string();

    // Unknown provider: 400.
    let resp = client
        .post(format!("{}/api/node/run", sat.url))
        .bearer_auth(&token)
        .json(&serde_json::json!({
            "run_id": "r1",
            "prompt": "hi",
            "provider": {"id": "no-such-provider", "driver": "no-such-driver", "command": "x"},
            "options": {"working_dir": "/tmp", "model": "m", "permission_mode": "normal", "interaction_mode": "code"},
        }))
        .send()
        .await
        .unwrap();
    assert_eq!(resp.status(), 400);

    // Invalid run id: 400.
    let resp = client
        .post(format!("{}/api/node/run", sat.url))
        .bearer_auth(&token)
        .json(&serde_json::json!({
            "run_id": "bad id!",
            "prompt": "hi",
            "provider": {"id": "devin-cli", "command": "devin"},
            "options": {"working_dir": "/tmp", "model": "m", "permission_mode": "normal", "interaction_mode": "code"},
        }))
        .send()
        .await
        .unwrap();
    assert_eq!(resp.status(), 400);

    // Unknown callback: 404.
    let resp = client
        .post(format!("{}/api/node/callback", sat.url))
        .bearer_auth(&token)
        .json(&serde_json::json!({
            "request_id": "nope",
            "outcome": {"type": "permission_cancel"},
        }))
        .send()
        .await
        .unwrap();
    assert_eq!(resp.status(), 404);
}

#[tokio::test]
async fn satellite_orchestration_round_trips_over_run_channel() {
    let sat = start_satellite().await;
    let client = reqwest::Client::new();
    let resp = client
        .post(format!("{}/api/node/pair", sat.url))
        .json(&serde_json::json!({"code": sat.code}))
        .send()
        .await
        .unwrap();
    let node_token = resp.json::<serde_json::Value>().await.unwrap()["token"]
        .as_str()
        .unwrap()
        .to_string();

    let (events_tx, mut events_rx) = tokio::sync::mpsc::unbounded_channel();
    sat.state.runs.lock().await.insert(
        "run-1".into(),
        NodeRun {
            cancel: Arc::new(AtomicBool::new(false)),
            events: events_tx,
            hub_token_hash: String::new(),
            orchestration_token_hash: String::new(),
            computer_use_enabled: true,
            computer_use_allowed: true,
        },
    );

    let url = format!("{}/api/node/orchestration/call", sat.url);
    let grant = format!("dorc_{}", "a".repeat(64));
    let call = tokio::spawn({
        let client = client.clone();
        let grant = grant.clone();
        async move {
            client
                .post(url)
                .bearer_auth(grant)
                .header("x-devinorium-orchestration-channel", "run-1")
                .json(&serde_json::json!({
                    "tool": "devinorium_project_list",
                    "arguments": {"limit": 2}
                }))
                .send()
                .await
                .unwrap()
        }
    });

    let event = tokio::time::timeout(std::time::Duration::from_secs(2), events_rx.recv())
        .await
        .unwrap()
        .unwrap();
    let devinorium::node::NodeEvent::Orchestration {
        request_id,
        token,
        tool,
        arguments,
    } = event
    else {
        panic!("expected orchestration event");
    };
    assert_eq!(token, grant);
    assert_eq!(tool, "devinorium_project_list");
    assert_eq!(arguments["limit"], 2);

    let resp = client
        .post(format!("{}/api/node/orchestration/callback", sat.url))
        .bearer_auth(&node_token)
        .json(&serde_json::json!({
            "request_id": request_id,
            "result": {"projects": [], "next_cursor": null}
        }))
        .send()
        .await
        .unwrap();
    assert_eq!(resp.status(), 200);

    let resp = tokio::time::timeout(std::time::Duration::from_secs(2), call)
        .await
        .unwrap()
        .unwrap();
    assert_eq!(resp.status(), 200);
    let value: serde_json::Value = resp.json().await.unwrap();
    assert_eq!(value["projects"], serde_json::json!([]));

    let resp = client
        .post(format!("{}/api/node/orchestration/call", sat.url))
        .bearer_auth(&grant)
        .header("x-devinorium-orchestration-channel", "missing")
        .json(&serde_json::json!({"tool":"devinorium_project_list","arguments":{}}))
        .send()
        .await
        .unwrap();
    assert_eq!(resp.status(), 409);
    let value: serde_json::Value = resp.json().await.unwrap();
    assert!(value["error"]["message"]
        .as_str()
        .unwrap()
        .contains("no longer active"));
}

// ---------------------------------------------------------------------
// Hub endpoints
// ---------------------------------------------------------------------

#[tokio::test]
async fn hub_nodes_endpoints_owner_only() {
    let (state, _db) = make_state().await;
    let app = devinorium::build_app(state);

    for (method, uri) in [
        ("GET", "/api/federation/nodes"),
        ("GET", "/api/federation/discovered"),
        ("POST", "/api/federation/nodes/pair"),
        ("DELETE", "/api/federation/nodes/node-1"),
        ("PATCH", "/api/federation/nodes/node-1"),
        ("POST", "/api/federation/nodes/node-1/update"),
    ] {
        let resp = app
            .clone()
            .oneshot(authed(method, uri, "", "{}"))
            .await
            .unwrap();
        assert!(
            matches!(
                resp.status(),
                StatusCode::UNAUTHORIZED | StatusCode::FORBIDDEN
            ),
            "{method} {uri} -> {}",
            resp.status()
        );
    }
}

#[tokio::test]
async fn hub_discovered_machines_returns_a_list_for_owners() {
    let (state, _db) = make_state().await;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let resp = app
        .oneshot(authed("GET", "/api/federation/discovered", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = body_str(resp.into_body()).await;
    assert!(body.starts_with('['));
}

#[tokio::test]
async fn hub_pair_validates_input() {
    let (state, _db) = make_state().await;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    for body in [
        r#"{"url":"not-a-url","code":"ABCD-EFGH"}"#,
        r#"{"url":"http://x/path","code":"ABCD-EFGH"}"#,
        r#"{"url":"ftp://host:7878","code":"ABCD-EFGH"}"#,
        r#"{"url":"http://host:7878","code":""}"#,
    ] {
        let resp = app
            .clone()
            .oneshot(authed("POST", "/api/federation/nodes/pair", &cookie, body))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::BAD_REQUEST, "{body}");
    }
}

#[tokio::test]
async fn hub_pair_lists_and_removes_satellite() {
    let sat = start_satellite().await;
    let (state, db) = make_state().await;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    // Pair against the live satellite.
    let body = format!(
        r#"{{"url":"{}","code":"{}","name":"My node"}}"#,
        sat.url, sat.short_code
    );
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/federation/nodes/pair", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let v: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    let node_id = v["id"].as_str().unwrap().to_string();
    assert_eq!(node_id, sat.state.node_id);
    assert_eq!(v["name"], "My node");
    assert_eq!(v["online"], true);
    assert_eq!(v["compatible"], true);

    // The token landed on the row, but the list payload does not leak it.
    let row = db.get_federation_node(&node_id).await.unwrap().unwrap();
    let token = row.token.clone().unwrap();
    assert_eq!(token.len(), 64);
    assert!(!row.identity_key.is_empty());

    // A probe must not replace the name supplied at pairing.
    sqlx::query(
        "UPDATE federation_nodes SET last_seen_at = '2000-01-01T00:00:00.000Z' WHERE id = ?",
    )
    .bind(&node_id)
    .execute(db.pool())
    .await
    .unwrap();

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/federation/nodes", &cookie, ""))
        .await
        .unwrap();
    let listing = body_str(resp.into_body()).await;
    assert!(listing.contains(&node_id));
    assert!(listing.contains("My node"));
    assert!(!listing.contains("test-sat"));
    assert!(!listing.contains(&token));
    let listed: serde_json::Value = serde_json::from_str(&listing).unwrap();
    let row = listed["nodes"]
        .as_array()
        .unwrap()
        .iter()
        .find(|node| node["id"] == node_id)
        .unwrap();
    assert_eq!(
        row["online"], true,
        "reachable machine listed offline: {row}"
    );

    // The stored credential works against the satellite directly.
    let resp = reqwest::Client::new()
        .post(format!("{}/api/node/files/stat", sat.url))
        .bearer_auth(&token)
        .json(&serde_json::json!({"paths": ["/tmp"]}))
        .send()
        .await
        .unwrap();
    assert_eq!(resp.status(), 200);

    // Remove the node.
    let resp = app
        .clone()
        .oneshot(authed(
            "DELETE",
            &format!("/api/federation/nodes/{node_id}"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NO_CONTENT);
    assert!(db.get_federation_node(&node_id).await.unwrap().is_none());
    assert!(!sat.state.has_token(&token).await);
}

#[tokio::test]
async fn hub_lists_satellite_online_after_its_address_changes() {
    let sat = start_satellite().await;
    devinorium::satellite::start_discovery(sat.state.clone()).await;
    let (state, db) = make_state().await;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let body = format!(r#"{{"url":"{}","code":"{}"}}"#, sat.url, sat.short_code);
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/federation/nodes/pair", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let created: serde_json::Value =
        serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    let node_id = created["id"].as_str().unwrap().to_string();

    sqlx::query(
        "UPDATE federation_nodes SET base_url = 'http://127.0.0.1:1', last_seen_at = '2000-01-01T00:00:00.000Z' WHERE id = ?",
    )
    .bind(&node_id)
    .execute(db.pool())
    .await
    .unwrap();

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/federation/nodes", &cookie, ""))
        .await
        .unwrap();
    let listing = body_str(resp.into_body()).await;
    let listed: serde_json::Value = serde_json::from_str(&listing).unwrap();
    let row = listed["nodes"]
        .as_array()
        .unwrap()
        .iter()
        .find(|node| node["id"] == node_id)
        .unwrap();
    assert_eq!(
        row["online"], true,
        "running machine listed offline after its port changed: {row}"
    );
    assert_eq!(row["base_url"], sat.url);
}

#[tokio::test]
async fn hub_rename_keeps_the_label_when_the_machine_is_probed() {
    let sat = start_satellite().await;
    let (state, db) = make_state().await;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let body = format!(r#"{{"url":"{}","code":"{}"}}"#, sat.url, sat.short_code);
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/federation/nodes/pair", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let paired: serde_json::Value =
        serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    let node_id = paired["id"].as_str().unwrap().to_string();
    assert_eq!(paired["name"], "test-sat");

    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/federation/nodes/{node_id}"),
            &cookie,
            r#"{"name":"AMD Desktop"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let renamed: serde_json::Value =
        serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(renamed["name"], "AMD Desktop");

    sqlx::query(
        "UPDATE federation_nodes SET last_seen_at = '2000-01-01T00:00:00.000Z' WHERE id = ?",
    )
    .bind(&node_id)
    .execute(db.pool())
    .await
    .unwrap();
    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/federation/nodes", &cookie, ""))
        .await
        .unwrap();
    let listing: serde_json::Value =
        serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    let listed = listing["nodes"]
        .as_array()
        .unwrap()
        .iter()
        .find(|node| node["id"] == node_id)
        .unwrap();
    assert_eq!(listed["name"], "AMD Desktop");

    for bad in [
        r#"{"name":""}"#,
        r#"{"name":"   "}"#,
        r#"{"name":"bad\nname"}"#,
    ] {
        let resp = app
            .clone()
            .oneshot(authed(
                "PATCH",
                &format!("/api/federation/nodes/{node_id}"),
                &cookie,
                bad,
            ))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::BAD_REQUEST, "{bad}");
    }
    let resp = app
        .oneshot(authed(
            "PATCH",
            "/api/federation/nodes/missing",
            &cookie,
            r#"{"name":"Office"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn hub_pair_refuses_a_conflicting_machine_identity() {
    let sat = start_satellite().await;
    let (state, db) = make_state().await;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    // Seed a row for the satellite's id with a different identity, as if
    // the machine at that address had been replaced.
    db.upsert_federation_node(NewFederationNode {
        id: &sat.state.node_id,
        name: "old box",
        base_url: &sat.url,
        version: "0.1.0",
        token: "old-token",
        identity_key: "different-identity",
        name_custom: false,
    })
    .await
    .unwrap();

    let body = format!(r#"{{"url":"{}","code":"{}"}}"#, sat.url, sat.code);
    let resp = app
        .oneshot(authed("POST", "/api/federation/nodes/pair", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CONFLICT);

    // The conflict must not consume the satellite's single-use code.
    assert!(!sat.state.pairing.read().await.long_code.is_empty());
    let row = db
        .get_federation_node(&sat.state.node_id)
        .await
        .unwrap()
        .unwrap();
    assert_eq!(row.base_url, sat.url);
    assert_eq!(row.token.as_deref(), Some("old-token"));
}

#[tokio::test]
async fn hub_pair_rejects_an_unsigned_identity_before_sending_code() {
    use std::sync::atomic::{AtomicUsize, Ordering};

    let (_private, public) = devinorium::node::generate_identity_keypair().unwrap();
    let pair_hits = Arc::new(AtomicUsize::new(0));
    let info_key = public.clone();
    let fake = Router::new()
        .route(
            "/api/node/info",
            axum::routing::get(move || {
                let info_key = info_key.clone();
                async move {
                    axum::Json(serde_json::json!({
                        "satellite": true,
                        "node_id": "spoofed-node",
                        "name": "spoofed",
                        "version": "1.0.0",
                        "identity_key": info_key,
                        "signature": "00",
                    }))
                }
            }),
        )
        .route(
            "/api/node/pair",
            axum::routing::post({
                let pair_hits = pair_hits.clone();
                move || {
                    let pair_hits = pair_hits.clone();
                    async move {
                        pair_hits.fetch_add(1, Ordering::SeqCst);
                        StatusCode::OK
                    }
                }
            }),
        );
    let url = serve(fake).await;

    let (state, _db) = make_state().await;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;
    let body = format!(r#"{{"url":"{url}","code":"123456"}}"#);
    let resp = app
        .oneshot(authed("POST", "/api/federation/nodes/pair", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_GATEWAY);
    assert_eq!(pair_hits.load(Ordering::SeqCst), 0);
}

#[tokio::test]
async fn hub_pair_allows_a_matching_machine_identity_to_rebind() {
    let sat = start_satellite().await;
    let (state, db) = make_state().await;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let info: serde_json::Value = reqwest::get(format!("{}/api/node/info", sat.url))
        .await
        .unwrap()
        .json()
        .await
        .unwrap();
    let identity = info["identity_key"].as_str().unwrap();
    db.upsert_federation_node(NewFederationNode {
        id: &sat.state.node_id,
        name: "old box",
        base_url: "http://10.0.0.9:7878",
        version: "0.1.0",
        token: "old-token",
        identity_key: identity,
        name_custom: false,
    })
    .await
    .unwrap();

    let body = format!(r#"{{"url":"{}","code":"{}"}}"#, sat.url, sat.short_code);
    let resp = app
        .oneshot(authed("POST", "/api/federation/nodes/pair", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let row = db
        .get_federation_node(&sat.state.node_id)
        .await
        .unwrap()
        .unwrap();
    assert_eq!(row.base_url, sat.url);
    assert_ne!(row.token.as_deref(), Some("old-token"));
    assert_eq!(row.identity_key, identity);
}

#[tokio::test]
async fn hub_pair_wrong_code_and_dead_node() {
    let sat = start_satellite().await;
    let (state, _db) = make_state().await;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let body = format!(r#"{{"url":"{}","code":"AAAA-BBBB-CCCC-DDDD"}}"#, sat.url);
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/federation/nodes/pair", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);

    let body = r#"{"url":"http://127.0.0.1:1","code":"AAAA-BBBB-CCCC-DDDD"}"#;
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/federation/nodes/pair", &cookie, body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_GATEWAY);
}

#[tokio::test]
async fn hub_delete_missing_node_is_404() {
    let (state, _db) = make_state().await;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;
    let resp = app
        .oneshot(authed("DELETE", "/api/federation/nodes/nope", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn pairing_code_is_single_use() {
    let sat = start_satellite().await;
    let client = reqwest::Client::new();

    let resp = client
        .post(format!("{}/api/node/pair", sat.url))
        .json(&serde_json::json!({"code": sat.code}))
        .send()
        .await
        .unwrap();
    assert_eq!(resp.status(), 200);

    // The printed code pairs one hub; a second attempt gets 410 even with
    // the right code.
    let resp = client
        .post(format!("{}/api/node/pair", sat.url))
        .json(&serde_json::json!({"code": sat.code}))
        .send()
        .await
        .unwrap();
    assert_eq!(resp.status(), 410);
    let v: serde_json::Value = resp.json().await.unwrap();
    assert_eq!(v["kind"], "consumed");
}

#[tokio::test]
async fn unpaired_node_project_does_not_fall_back_to_local() {
    let sat = start_satellite().await;
    let (state, db) = make_state().await;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    // Pair and create a project on the node.
    let dir = tempfile::tempdir().expect("tempdir");
    let proj_path = dir.path().join("nodeproj");
    let body = format!(r#"{{"url":"{}","code":"{}"}}"#, sat.url, sat.code);
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/federation/nodes/pair", &cookie, &body))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let v: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    let node_id = v["id"].as_str().unwrap().to_string();

    let body = serde_json::json!({
        "name": "remote",
        "path": proj_path.to_string_lossy(),
        "node_id": node_id,
    });
    let resp = app
        .clone()
        .oneshot(authed("POST", "/api/projects", &cookie, &body.to_string()))
        .await
        .unwrap();
    if resp.status() != StatusCode::CREATED {
        panic!("create failed: {}", body_str(resp.into_body()).await);
    }
    let v: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    let project_id = v["id"].as_i64().unwrap();

    // Unpair the node. The project must fail loudly, never touch the
    // local filesystem.
    assert!(db.delete_federation_node(&node_id).await.unwrap());

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/files?project_id={project_id}&path="),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_GATEWAY);

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/projects/{project_id}/git/status"),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_GATEWAY);
}

#[tokio::test]
#[cfg(unix)]
async fn satellite_files_delete_removes_dangling_symlink() {
    let sat = start_satellite().await;
    let client = reqwest::Client::new();
    let resp = client
        .post(format!("{}/api/node/pair", sat.url))
        .json(&serde_json::json!({"code": sat.code}))
        .send()
        .await
        .unwrap();
    let token = resp.json::<serde_json::Value>().await.unwrap()["token"]
        .as_str()
        .unwrap()
        .to_string();

    // A symlink whose target does not exist cannot be canonicalized, but
    // deleting it is safe and must still work.
    let link = sat.state.home_dir.join("dead_link");
    std::os::unix::fs::symlink("/nonexistent-target-xyz", &link).unwrap();
    let root = sat.state.home_dir.to_string_lossy();
    let resp = client
        .delete(format!(
            "{}/api/node/files/delete?root={}&path=dead_link",
            sat.url,
            urlencoding(root.as_ref())
        ))
        .bearer_auth(&token)
        .send()
        .await
        .unwrap();
    assert_eq!(resp.status(), 200);
    assert!(link.symlink_metadata().is_err(), "link should be gone");

    // A mid-path symlink that escapes the root is still refused.
    let outside = tempfile::tempdir().unwrap();
    std::fs::write(outside.path().join("victim.txt"), "keep").unwrap();
    std::os::unix::fs::symlink(outside.path(), sat.state.home_dir.join("portal")).unwrap();
    let resp = client
        .delete(format!(
            "{}/api/node/files/delete?root={}&path=portal/victim.txt",
            sat.url,
            urlencoding(root.as_ref())
        ))
        .bearer_auth(&token)
        .send()
        .await
        .unwrap();
    assert_eq!(resp.status(), 400);
    assert!(outside.path().join("victim.txt").exists());

    // Managed worktree roots are hidden directories. Passing that root and
    // the leaf separately still lets the hub remove a stale worktree while
    // keeping the delete scoped to the managed parent.
    let managed = sat.state.home_dir.join(".repo-worktrees");
    let stale = managed.join("devinorium-deadbeef");
    std::fs::create_dir_all(&stale).unwrap();
    std::fs::write(stale.join("artifact"), "build").unwrap();
    let managed_root = managed.to_string_lossy();
    let resp = client
        .delete(format!(
            "{}/api/node/files/delete?root={}&path=devinorium-deadbeef",
            sat.url,
            urlencoding(managed_root.as_ref())
        ))
        .bearer_auth(&token)
        .send()
        .await
        .unwrap();
    assert_eq!(resp.status(), 200);
    assert!(!stale.exists());
}

#[tokio::test]
async fn outbound_tunnel_carries_node_calls_and_revocation() {
    let sat = start_satellite().await;
    let (state, db) = make_state().await;
    let hub_state = state.clone();
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;
    let hub_url = serve(app.clone()).await;

    let body = serde_json::json!({
        "url": sat.url,
        "code": sat.code,
        "hub_url": hub_url,
    });
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/federation/nodes/pair",
            &cookie,
            &body.to_string(),
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);

    let mut connected = false;
    for _ in 0..50 {
        if hub_state.tunnels.is_connected(&sat.state.node_id).await {
            connected = true;
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(100)).await;
    }
    assert!(connected, "satellite did not open the outbound tunnel");

    let row = db
        .get_federation_node(&sat.state.node_id)
        .await
        .unwrap()
        .unwrap();
    let client = devinorium::node_client::NodeClient::for_node_short(&hub_state, &row).unwrap();
    assert_ne!(client.base_url(), row.base_url);
    let info = client.info().await.unwrap();
    assert_eq!(info.node_id, sat.state.node_id);

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/federation/nodes", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let v: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    let node = v["nodes"]
        .as_array()
        .unwrap()
        .iter()
        .find(|n| n["id"] == sat.state.node_id)
        .unwrap();
    assert_eq!(node["transport"], "outbound");
    assert_eq!(node["health"], "ok");

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/federation/nodes/{}/log", sat.state.node_id),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let v: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert!(v.as_array().unwrap().iter().any(|entry| {
        entry["message"]
            .as_str()
            .unwrap()
            .contains("outbound tunnel connected")
    }));

    hub_state.tunnels.close_connection(&sat.state.node_id).await;
    let mut reconnected = false;
    for _ in 0..50 {
        if hub_state.tunnels.is_connected(&sat.state.node_id).await {
            reconnected = true;
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(100)).await;
    }
    assert!(
        reconnected,
        "satellite did not reconnect the outbound tunnel"
    );

    let resp = app
        .oneshot(authed(
            "DELETE",
            &format!("/api/federation/nodes/{}", sat.state.node_id),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NO_CONTENT);
    for _ in 0..30 {
        if !sat.state.has_token(row.token.as_deref().unwrap()).await {
            return;
        }
        tokio::time::sleep(std::time::Duration::from_millis(100)).await;
    }
    panic!("hub revocation did not reach the satellite");
}

#[tokio::test]
async fn hub_update_node_forwards_to_the_satellite() {
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0")
        .await
        .expect("bind");
    let addr = listener.local_addr().unwrap();
    let node_app = axum::Router::new().route(
        "/api/node/update/apply",
        axum::routing::post(|| async {
            axum::Json(serde_json::json!({"status":"restarting","version":"9.9.9"}))
        }),
    );
    tokio::spawn(async move {
        let _ = axum::serve(listener, node_app).await;
    });
    let node_url = format!("http://{addr}");

    let (state, db) = make_state().await;
    db.upsert_federation_node(NewFederationNode {
        id: "node-1",
        name: "box",
        base_url: &node_url,
        version: "1.0.0",
        token: "token",
        identity_key: "",
        name_custom: false,
    })
    .await
    .unwrap();
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let resp = app
        .oneshot(authed(
            "POST",
            "/api/federation/nodes/node-1/update",
            &cookie,
            "",
        ))
        .await
        .unwrap();

    assert_eq!(resp.status(), StatusCode::OK);
    let v: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(v["status"], "restarting");
    assert_eq!(v["version"], "9.9.9");
}

#[tokio::test]
async fn hub_update_node_explains_when_the_machine_is_too_old() {
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0")
        .await
        .expect("bind");
    let addr = listener.local_addr().unwrap();
    let node_app = axum::Router::new();
    tokio::spawn(async move {
        let _ = axum::serve(listener, node_app).await;
    });
    let node_url = format!("http://{addr}");

    let (state, db) = make_state().await;
    db.upsert_federation_node(NewFederationNode {
        id: "node-1",
        name: "box",
        base_url: &node_url,
        version: "1.0.0",
        token: "token",
        identity_key: "",
        name_custom: false,
    })
    .await
    .unwrap();
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let resp = app
        .oneshot(authed(
            "POST",
            "/api/federation/nodes/node-1/update",
            &cookie,
            "",
        ))
        .await
        .unwrap();

    assert_eq!(resp.status(), StatusCode::CONFLICT);
    assert!(body_str(resp.into_body())
        .await
        .contains("does not support remote updates"));
}

#[tokio::test]
async fn machine_sharing_and_node_repair_require_an_existing_node() {
    let (state, _db) = make_state().await;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let resp = app
        .clone()
        .oneshot(authed("GET", "/api/machine-sharing", &cookie, ""))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let v: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(v["running"], false);
    assert_eq!(v["health"], "off");

    for (method, path) in [
        ("GET", "/api/federation/nodes/missing/log"),
        ("POST", "/api/federation/nodes/missing/repair"),
        ("POST", "/api/federation/nodes/missing/update"),
    ] {
        let resp = app
            .clone()
            .oneshot(authed(method, path, &cookie, ""))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::NOT_FOUND, "{path}");
    }
}

fn urlencoding(s: &str) -> String {
    s.replace('/', "%2F")
}

fn git_cli(repo: &std::path::Path, args: &[&str]) {
    let output = std::process::Command::new("git")
        .args(args)
        .current_dir(repo)
        .output()
        .expect("git runs");
    assert!(
        output.status.success(),
        "git {:?}: {}",
        args,
        String::from_utf8_lossy(&output.stderr)
    );
}

#[tokio::test]
async fn thread_machine_mirrors_project_git_repo_on_selected_machine() {
    let sat = start_satellite().await;
    let (state, db) = make_state().await;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let pair_body = format!(r#"{{"url":"{}","code":"{}"}}"#, sat.url, sat.short_code);
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/federation/nodes/pair",
            &cookie,
            &pair_body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);

    let root = std::env::temp_dir().join(format!(
        "devinorium-mirror-test-{}",
        uuid::Uuid::new_v4().simple()
    ));
    let repo = root.join("repo");
    std::fs::create_dir_all(&repo).unwrap();
    git_cli(&repo, &["init", "-q"]);
    git_cli(&repo, &["config", "user.email", "test@example.com"]);
    git_cli(&repo, &["config", "user.name", "Test"]);
    std::fs::write(repo.join("hello.txt"), "hello\n").unwrap();
    git_cli(&repo, &["add", "hello.txt"]);
    git_cli(&repo, &["commit", "-q", "-m", "init"]);
    let origin = repo.to_string_lossy().to_string();
    git_cli(&repo, &["remote", "add", "origin", &origin]);

    let user_id: i64 = sqlx::query_scalar("SELECT id FROM users WHERE username = 'owner'")
        .fetch_one(db.pool())
        .await
        .unwrap();
    let project = db
        .create_project(devinorium::db::projects::NewProject {
            user_id,
            name: "mirror-source".into(),
            path: origin.clone(),
            position: 0,
            project_type: "local".into(),
            node_id: None,
        })
        .await
        .unwrap();
    let thread = db
        .create_thread(devinorium::db::NewThread {
            id: "thread-remote-machine".into(),
            user_id,
            project_id: project.id,
            thread_group_id: None,
            title: "remote".into(),
            title_user_set: false,
            provider_id: "devin-cli".into(),
            model: "stub-1".into(),
            permission_mode: "normal".into(),
            reasoning_effort: String::new(),
            permissions: None,
            branch: None,
            worktree_path: None,
            env_mode: "local".into(),
            linked_mr: None,
            node_id: Some(sat.state.node_id.clone()),
        })
        .await
        .unwrap();

    let git_url = format!("/api/projects/{}/git?thread_id={}", project.id, thread.id);
    let branches_url = format!(
        "/api/projects/{}/git/branches?thread_id={}",
        project.id, thread.id
    );
    let worktrees_url = format!(
        "/api/projects/{}/git/worktrees?thread_id={}",
        project.id, thread.id
    );
    let (repo_resp, branches_resp, worktrees_resp) = tokio::join!(
        app.clone().oneshot(authed("GET", &git_url, &cookie, "")),
        app.clone()
            .oneshot(authed("GET", &branches_url, &cookie, "")),
        app.clone()
            .oneshot(authed("GET", &worktrees_url, &cookie, "")),
    );
    let resp = repo_resp.unwrap();
    assert_eq!(branches_resp.unwrap().status(), StatusCode::OK);
    assert_eq!(worktrees_resp.unwrap().status(), StatusCode::OK);
    let status = resp.status();
    let body: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(status, StatusCode::OK, "body: {body}");
    assert_eq!(body["is_repo"], true);

    let stored = db.get_thread(&thread.id, user_id).await.unwrap().unwrap();
    let mirror = stored.mirror_path.expect("mirror path is stored");
    assert_ne!(mirror, origin);
    assert!(
        mirror.starts_with(
            &sat.state
                .home_dir
                .join(".devinorium/clones")
                .to_string_lossy()
                .to_string()
        ),
        "mirror outside satellite clone root: {mirror}"
    );
    assert!(std::path::Path::new(&mirror).join("hello.txt").exists());

    let movable_thread = db
        .create_thread(devinorium::db::NewThread {
            id: "thread-machine-worktree-reset".into(),
            user_id,
            project_id: project.id,
            thread_group_id: None,
            title: "movable".into(),
            title_user_set: false,
            provider_id: "devin-cli".into(),
            model: "stub-1".into(),
            permission_mode: "normal".into(),
            reasoning_effort: String::new(),
            permissions: None,
            branch: None,
            worktree_path: Some("/old/machine/worktree".into()),
            env_mode: "worktree".into(),
            linked_mr: None,
            node_id: Some(sat.state.node_id.clone()),
        })
        .await
        .unwrap();
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{}", movable_thread.id),
            &cookie,
            r#"{"node_id":"local"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let moved = db
        .get_thread(&movable_thread.id, user_id)
        .await
        .unwrap()
        .unwrap();
    assert_eq!(moved.node_id.as_deref(), Some("local"));
    assert_eq!(moved.mirror_path, None);
    assert_eq!(moved.worktree_path, None);

    db.update_thread_session(&thread.id, "devin-cli", "provider-session", None)
        .await
        .unwrap();
    let resp = app
        .clone()
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{}", thread.id),
            &cookie,
            r#"{"node_id":"local"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CONFLICT);

    let started_thread = db
        .create_thread(devinorium::db::NewThread {
            id: "thread-started-no-session".into(),
            user_id,
            project_id: project.id,
            thread_group_id: None,
            title: "started".into(),
            title_user_set: false,
            provider_id: "devin-cli".into(),
            model: "stub-1".into(),
            permission_mode: "normal".into(),
            reasoning_effort: String::new(),
            permissions: None,
            branch: None,
            worktree_path: None,
            env_mode: "local".into(),
            linked_mr: None,
            node_id: Some(sat.state.node_id.clone()),
        })
        .await
        .unwrap();
    db.add_message(devinorium::db::messages::NewMessage {
        thread_id: started_thread.id.clone(),
        role: "user".into(),
        content: "hello".into(),
        thinking: None,
        parts: "[]".into(),
        attachments: "[]".into(),
        model: String::new(),
        client_message_id: None,
    })
    .await
    .unwrap();
    let resp = app
        .oneshot(authed(
            "PATCH",
            &format!("/api/threads/{}", started_thread.id),
            &cookie,
            r#"{"node_id":"local"}"#,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CONFLICT);
}

#[tokio::test]
async fn paired_machine_provider_inventory_probes_that_machine() {
    let sat = start_satellite().await;
    let (state, db) = make_state().await;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;

    let pair_body = format!(r#"{{"url":"{}","code":"{}"}}"#, sat.url, sat.short_code);
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/federation/nodes/pair",
            &cookie,
            &pair_body,
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);

    let dir = tempfile::tempdir().unwrap();
    let tool = dir.path().join("fake-devin");
    std::fs::write(&tool, "#!/bin/sh\necho 'devin 9.9.9'\n").unwrap();
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        std::fs::set_permissions(&tool, std::fs::Permissions::from_mode(0o755)).unwrap();
    }
    sqlx::query("UPDATE provider_instances SET command_path = ? WHERE id = 'devin-cli'")
        .bind(tool.to_string_lossy().to_string())
        .execute(db.pool())
        .await
        .unwrap();
    db.create_provider_instance(&devinorium::db::provider_instances::ProviderInstanceWrite {
        id: "secret-agent".into(),
        driver: "devin".into(),
        display_name: "Secret Agent".into(),
        enabled: true,
        command_path: tool.to_string_lossy().to_string(),
        command_args: "[]".into(),
        environment: r#"[{"name":"TOKEN","value":"secret","sensitive":true}]"#.into(),
        config: r#"{"customModels":[]}"#.into(),
        icon: String::new(),
        accent_color: String::new(),
        sort_order: 99,
    })
    .await
    .unwrap();

    let resp = app
        .clone()
        .oneshot(authed(
            "GET",
            &format!("/api/provider-instances?node_id={}", sat.state.node_id),
            &cookie,
            "",
        ))
        .await
        .unwrap();
    let status = resp.status();
    let body: serde_json::Value = serde_json::from_str(&body_str(resp.into_body()).await).unwrap();
    assert_eq!(status, StatusCode::OK, "body: {body}");
    let rows = body.as_array().unwrap();
    let devin = rows.iter().find(|row| row["id"] == "devin-cli").unwrap();
    assert_eq!(devin["status"], "ready");
    assert_eq!(devin["installed"], true);
    let secret = rows.iter().find(|row| row["id"] == "secret-agent").unwrap();
    assert_eq!(secret["status"], "error");
    assert!(secret["message"].as_str().unwrap().contains("hub-only"));

    let resp = app
        .oneshot(authed(
            "GET",
            "/api/provider-instances?node_id=missing",
            &cookie,
            "",
        ))
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
}
