#![cfg(test)]

use axum::body::{to_bytes, Body};
use axum::http::{header, Request, StatusCode};
use axum::Router;
use tower::ServiceExt;

use devinorium::satellite::SatelliteState;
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
        default_model: "stub-1".into(),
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
        default_model: "glm-5-2".into(),
    })
    .expect("provider");
    let state = AppState {
        config: std::sync::Arc::new(cfg.clone()),
        db: database.clone(),
        provider: std::sync::Arc::from(provider),
        provider_status: devinorium::providers::ProviderStatusCache::new(),
        pending_permission_requests: std::sync::Arc::new(tokio::sync::Mutex::new(
            std::collections::HashMap::new(),
        )),
        pending_ask_requests: std::sync::Arc::new(tokio::sync::Mutex::new(
            std::collections::HashMap::new(),
        )),
        thread_runner: devinorium::thread_runner::ThreadRunner::new(),
        terminal_manager: devinorium::terminal::manager::TerminalManager::new(
            std::time::Duration::from_secs(30 * 60),
            std::time::Duration::from_secs(60),
        ),
        git: std::sync::Arc::new(GitService::new()),
        git_remote: std::sync::Arc::new(GitRemoteService::new(cfg.home_dir.clone())),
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

fn test_config(dir: &std::path::Path) -> Config {
    Config {
        host: "127.0.0.1".into(),
        port: 0,
        session_key: b"test-key-test-key-test-key-test-key".to_vec(),
        db_url: format!("sqlite:{}?mode=rwc", dir.join("x.db").display()),
        bootstrap_username: "owner".into(),
        bootstrap_password: "supersecret123".into(),
        home_dir: dir.join("home"),
        default_model: "stub-1".into(),
        trust_proxy: false,
        max_body_bytes: 1024 * 1024,
        secure_cookie: false,
        allowed_origin: None,
        local_token: None,
        tailscale_bin: "tailscale".into(),
        dev_mode: false,
        push_contact: "mailto:test@localhost".into(),
        satellite: true,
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

struct Satellite {
    url: String,
    state: std::sync::Arc<SatelliteState>,
    _dir: tempfile::TempDir,
}

async fn start_satellite() -> Satellite {
    let dir = tempfile::tempdir().expect("tempdir");
    let cfg = test_config(dir.path());
    let state = SatelliteState::load(&cfg).await;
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
        state,
        _dir: dir,
    }
}

const SSH_HOST_KEY: &str = "-----BEGIN OPENSSH PRIVATE KEY-----
b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAAAMwAAAAtzc2gtZW
QyNTUxOQAAACBIas4qmA5vkzPNY7Vg37sO2kumynMONXRY9NZVgFeHiAAAAJgD9TFCA/Ux
QgAAAAtzc2gtZWQyNTUxOQAAACBIas4qmA5vkzPNY7Vg37sO2kumynMONXRY9NZVgFeHiA
AAAECBGkQS7pVG0eez+dQfvN82Sje+tqiKKogkrGOXKj/kfEhqziqYDm+TM81jtWDfuw7a
S6bKcw41dFj01lWAV4eIAAAADmNhbGljb0BvbWFyY2h5AQIDBAUGBw==
-----END OPENSSH PRIVATE KEY-----
";

struct FakeProvisionSsh {
    port: u16,
    remote: std::sync::Arc<std::sync::Mutex<FakeRemote>>,
}

struct FakeRemote {
    satellite_port: u16,
    control_token: String,
    installed_hash: String,
    started: bool,
    commands: Vec<String>,
}

#[derive(Clone)]
struct FakeProvisionHandler {
    remote: std::sync::Arc<std::sync::Mutex<FakeRemote>>,
}

use russh::server::Server as _;

impl russh::server::Server for FakeProvisionHandler {
    type Handler = Self;
    fn new_client(&mut self, _: Option<std::net::SocketAddr>) -> Self {
        self.clone()
    }
}

impl russh::server::Handler for FakeProvisionHandler {
    type Error = russh::Error;

    async fn channel_open_session(
        &mut self,
        _channel: russh::Channel<russh::server::Msg>,
        reply: russh::server::ChannelOpenHandle,
        _session: &mut russh::server::Session,
    ) -> Result<(), Self::Error> {
        reply.accept().await;
        Ok(())
    }

    async fn channel_open_direct_tcpip(
        &mut self,
        channel: russh::Channel<russh::server::Msg>,
        host_to_connect: &str,
        port_to_connect: u32,
        _originator_address: &str,
        _originator_port: u32,
        reply: russh::server::ChannelOpenHandle,
        _session: &mut russh::server::Session,
    ) -> Result<(), Self::Error> {
        reply.accept().await;
        let host = host_to_connect.to_string();
        tokio::spawn(async move {
            let Ok(mut target) =
                tokio::net::TcpStream::connect((host.as_str(), port_to_connect as u16)).await
            else {
                return;
            };
            let mut ssh_stream = channel.into_stream();
            let _ = tokio::io::copy_bidirectional(&mut target, &mut ssh_stream).await;
        });
        Ok(())
    }

    async fn auth_password(
        &mut self,
        user: &str,
        password: &str,
    ) -> Result<russh::server::Auth, Self::Error> {
        if user == "agent" && password == "hunter2" {
            Ok(russh::server::Auth::Accept)
        } else {
            Ok(russh::server::Auth::reject())
        }
    }

    async fn exec_request(
        &mut self,
        channel: russh::ChannelId,
        data: &[u8],
        session: &mut russh::server::Session,
    ) -> Result<(), Self::Error> {
        let command = String::from_utf8_lossy(data).to_string();
        session.channel_success(channel)?;
        let stdout = {
            let mut remote = self.remote.lock().unwrap();
            remote.commands.push(command.clone());
            if command == "uname -s; uname -m" {
                "Linux\nx86_64\n".to_string()
            } else if command.starts_with("if [ -f \"$HOME/.devinorium/bin/devinorium\" ];") {
                format!(
                    "{}  /home/agent/.devinorium/bin/devinorium\n",
                    remote.installed_hash
                )
            } else if command.starts_with("cat \"$HOME/.devinorium/satellite-state.json\"") {
                if remote.started {
                    format!(
                        r#"{{"node_id":"provisioned","port":{}}}"#,
                        remote.satellite_port
                    )
                } else {
                    String::new()
                }
            } else if command.contains("--satellite") {
                remote.started = true;
                String::new()
            } else if command.starts_with("cat \"$HOME/.devinorium/machine-control-token\"") {
                format!("{}\n", remote.control_token)
            } else {
                String::new()
            }
        };
        if !stdout.is_empty() {
            session.data(channel, stdout.as_bytes().to_vec())?;
        }
        session.exit_status_request(channel, 0)?;
        session.eof(channel)?;
        session.close(channel)?;
        Ok(())
    }
}

impl FakeProvisionSsh {
    async fn start(satellite_port: u16, control_token: String, installed_hash: String) -> Self {
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let port = listener.local_addr().unwrap().port();
        let remote = std::sync::Arc::new(std::sync::Mutex::new(FakeRemote {
            satellite_port,
            control_token,
            installed_hash,
            started: false,
            commands: Vec::new(),
        }));
        let handler = FakeProvisionHandler {
            remote: remote.clone(),
        };
        let host_key = russh::keys::decode_secret_key(SSH_HOST_KEY, None).expect("test host key");
        let config = std::sync::Arc::new(russh::server::Config {
            auth_rejection_time: std::time::Duration::from_millis(10),
            auth_rejection_time_initial: Some(std::time::Duration::from_millis(0)),
            keys: vec![host_key],
            ..Default::default()
        });
        tokio::spawn(async move {
            let mut srv = handler;
            let _ = srv.run_on_socket(config, &listener).await;
        });
        Self { port, remote }
    }
}

fn file_hash(path: &std::path::Path) -> String {
    use sha2::Digest;
    use std::io::Read;

    let mut file = std::fs::File::open(path).unwrap();
    let mut hasher = sha2::Sha256::new();
    let mut buf = [0_u8; 64 * 1024];
    loop {
        let read = file.read(&mut buf).unwrap();
        if read == 0 {
            break;
        }
        hasher.update(&buf[..read]);
    }
    hex::encode(hasher.finalize())
}

#[tokio::test]
async fn ssh_pairing_provisions_and_pairs_machine() {
    let sat = start_satellite().await;
    let satellite_port = sat
        .url
        .rsplit_once(':')
        .and_then(|(_, port)| port.parse::<u16>().ok())
        .unwrap();
    let control_token =
        std::fs::read_to_string(sat.state.home_dir.join(".devinorium/machine-control-token"))
            .unwrap()
            .trim()
            .to_string();
    let hash = file_hash(&std::env::current_exe().unwrap());
    let ssh = FakeProvisionSsh::start(satellite_port, control_token, hash).await;

    let (state, db) = make_state().await;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;
    let fingerprint = devinorium::ssh::probe_fingerprint("127.0.0.1", ssh.port)
        .await
        .unwrap();
    let body = format!(
        r#"{{"host":"127.0.0.1","port":{},"username":"agent","password":"hunter2","fingerprint":"{}","name":"Office PC"}}"#,
        ssh.port, fingerprint
    );
    let resp = app
        .clone()
        .oneshot(authed(
            "POST",
            "/api/federation/nodes/pair-ssh",
            &cookie,
            &body,
        ))
        .await
        .unwrap();
    let status = resp.status();
    let text = body_str(resp.into_body()).await;
    assert_eq!(status, StatusCode::CREATED, "body: {text}");
    let json: serde_json::Value = serde_json::from_str(&text).unwrap();
    assert_eq!(json["id"], sat.state.node_id);
    assert_eq!(json["name"], "Office PC");
    assert!(json["base_url"]
        .as_str()
        .unwrap()
        .starts_with("http://127.0.0.1:"));

    let node = db
        .get_federation_node(&sat.state.node_id)
        .await
        .unwrap()
        .unwrap();
    assert!(node.token.as_deref().is_some_and(|t| !t.is_empty()));

    let commands = ssh.remote.lock().unwrap().commands.clone();
    assert!(commands.contains(&"uname -s; uname -m".to_string()));
    assert!(commands
        .iter()
        .any(|command| command.contains("--satellite")));
    assert!(commands
        .iter()
        .any(|command| command.starts_with("cat \"$HOME/.devinorium/machine-control-token\"")));
    assert!(!commands.iter().any(|command| command.contains("hunter2")));
}

#[tokio::test]
async fn ssh_pairing_requires_probe_and_credentials() {
    let (state, _db) = make_state().await;
    let app = devinorium::build_app(state);
    let cookie = login(&app).await;
    for body in [
        r#"{"host":"127.0.0.1","username":"agent","password":"hunter2","fingerprint":"bad"}"#,
        r#"{"host":"127.0.0.1","username":"agent","fingerprint":"SHA256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}"#,
    ] {
        let resp = app
            .clone()
            .oneshot(authed(
                "POST",
                "/api/federation/nodes/pair-ssh",
                &cookie,
                body,
            ))
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
    }
}

#[tokio::test]
async fn prepared_machine_transport_can_be_registered() {
    let sat = start_satellite().await;
    let satellite_port = sat
        .url
        .rsplit_once(':')
        .and_then(|(_, port)| port.parse::<u16>().ok())
        .unwrap();
    let control_token =
        std::fs::read_to_string(sat.state.home_dir.join(".devinorium/machine-control-token"))
            .unwrap()
            .trim()
            .to_string();
    let hash = file_hash(&std::env::current_exe().unwrap());
    let ssh = FakeProvisionSsh::start(satellite_port, control_token, hash).await;
    let fingerprint = devinorium::ssh::probe_fingerprint("127.0.0.1", ssh.port)
        .await
        .unwrap();

    let prepared =
        devinorium::ssh_provision::prepare_machine(devinorium::ssh_provision::SshMachineAuth {
            host: "127.0.0.1",
            port: ssh.port,
            user: "agent",
            password: "hunter2",
            key_pem: "",
            fingerprint: &fingerprint,
        })
        .await
        .unwrap();
    let base_url = prepared.base_url.clone();
    let node_id = prepared.info.node_id.clone();
    let registry = devinorium::ssh_transport::SshTransportRegistry::default();
    registry.insert(node_id.clone(), base_url.clone(), prepared.transport);

    assert_eq!(registry.base_url(&node_id), Some(base_url));
    registry.remove(&node_id);
    assert_eq!(registry.base_url(&node_id), None);
}
