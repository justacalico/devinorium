//! Satellite mode: a stateless agent runner.
//!
//! Started with `--satellite`, the process has no database, no
//! accounts and no UI. It prints a six digit pairing code at startup, answers
//! signed LAN discovery probes, and the hub receives a bearer token that owns
//! the `/api/node/*` surface: agent runs, files, git, terminals and clones on
//! this machine.
//!
//! The only state the satellite keeps is a small JSON file in
//! `~/.devinorium/satellite-state.json` holding its node id, machine identity
//! key and the hashes of issued tokens, so a restart does not break existing
//! pairings. The pairing codes rotate while the machine stays unpaired and
//! are never persisted.

mod clone;
mod files;
mod git;
mod orchestration;
pub(crate) mod outbound;
mod runs;
mod terminal;
mod workspace;

use std::collections::HashMap;
use std::net::IpAddr;
use std::path::PathBuf;
use std::sync::atomic::AtomicBool;
use std::sync::Arc;
use std::time::{Duration, Instant};

use axum::extract::{ConnectInfo, Query, State};
use axum::http::StatusCode;
use axum::middleware::{from_fn_with_state, Next};
use axum::response::{IntoResponse, Response};
use axum::routing::{get, post, Router};
use axum::Json;
use serde::Deserialize;
use tokio::sync::{mpsc, oneshot, Mutex, RwLock};
use tower_http::limit::RequestBodyLimitLayer;
use tower_http::trace::TraceLayer;

use crate::node::{
    generate_identity_keypair, generate_node_token, generate_numeric_pairing_code,
    generate_pairing_code, hash_node_token, pairing_code_matches, sign_identity_message,
    DiscoveryProbe, DiscoveryResponse, NodeError, NodeInfo, NodeUpdateResponse, PairRequest,
    PairResponse, DISCOVERY_PORT, DISCOVERY_PROTOCOL,
};
use crate::providers::{AskOutcome, PermissionOutcome};

/// A live provider run the hub may cancel.
pub struct NodeRun {
    pub cancel: Arc<AtomicBool>,
    pub events: mpsc::UnboundedSender<crate::node::NodeEvent>,
    pub hub_token_hash: String,
    pub orchestration_token_hash: String,
    pub computer_use_enabled: bool,
    pub computer_use_allowed: bool,
}

pub struct PendingOrchestration {
    pub channel: String,
    pub sender: oneshot::Sender<crate::node::OrchestrationNodeCallback>,
}

/// A pending permission/ask decision the hub resolves via `/api/node/callback`.
pub enum PendingCallback {
    Permission(oneshot::Sender<PermissionOutcome>),
    Ask(oneshot::Sender<AskOutcome>),
}

pub struct PairingState {
    pub long_code: String,
    pub short_code: String,
    numeric_failures: u32,
}

/// Satellite-side shared state. Everything is in memory except the identity
/// file; losing it only means re-pairing.
pub struct SatelliteState {
    pub home_dir: PathBuf,
    pub node_name: String,
    pub max_body_bytes: usize,
    /// Configured bind host/port. `bound_addr` wins once set since a port of
    /// 0 resolves to a real one only after bind.
    bind_host: String,
    bind_port: u16,
    bound_addr: std::sync::OnceLock<std::net::SocketAddr>,
    /// Current pairing codes, shown in the startup banner and rotated while
    /// the machine stays unpaired. Consumed by the first successful pair.
    pub pairing: RwLock<PairingState>,
    identity_private: String,
    identity_public: String,
    pub node_id: String,
    /// SHA-256 hashes of issued node tokens.
    tokens: RwLock<std::collections::HashSet<String>>,
    hubs: RwLock<std::collections::HashMap<String, String>>,
    /// Runs in flight, keyed by hub-supplied run id.
    pub runs: Mutex<HashMap<String, NodeRun>>,
    /// Open permission/ask requests awaiting a hub decision.
    pub pending: Mutex<HashMap<String, PendingCallback>>,
    orchestration_pending: Mutex<HashMap<String, PendingOrchestration>>,
    pub git: Arc<crate::git::GitService>,
    pub computer: crate::computer::ComputerUse,
    pub terminal_manager: crate::terminal::manager::TerminalManager,
    /// Where the identity file lives.
    state_file: PathBuf,
    /// Failed pairing attempts per client address.
    pair_attempts: Mutex<HashMap<IpAddr, PairAttempts>>,
    control_token: String,
    update_env: crate::update::UpdateEnv,
}

struct PairAttempts {
    fails: u32,
    locked_until: Option<Instant>,
}

/// Maximum failed pair attempts before a short lockout. The fallback code
/// space is large and numeric wrong attempts also share a global budget;
/// this exists so an exposed satellite cannot be sprayed at meaningful speed.
const PAIR_MAX_FAILS: u32 = 10;
const NUMERIC_PAIR_MAX_FAILS: u32 = 20;
const PAIRING_CODE_TTL: Duration = Duration::from_secs(600);
const PAIR_LOCKOUT: Duration = Duration::from_secs(60);
const PAIR_ATTEMPTS_CAP: usize = 1024;

/// Run bodies carry base64 attachments (the hub allows 64 MiB per turn,
/// which is ~85 MiB on the wire); give run routes a ceiling that fits a
/// full pack plus the rest of the request.
const RUN_BODY_LIMIT: usize = 128 * 1024 * 1024;

/// The identity file: `~/.devinorium/satellite-state.json`.
pub(crate) fn default_state_file(home_dir: &std::path::Path) -> PathBuf {
    home_dir.join(".devinorium").join("satellite-state.json")
}

pub(crate) fn default_control_token_file(home_dir: &std::path::Path) -> PathBuf {
    home_dir.join(".devinorium").join("machine-control-token")
}

async fn load_control_token(home_dir: &std::path::Path) -> String {
    let path = default_control_token_file(home_dir);
    if let Ok(body) = tokio::fs::read_to_string(&path).await {
        let token = body.trim();
        if token.len() >= 32 && token.chars().all(|c| c.is_ascii_alphanumeric()) {
            return token.to_string();
        }
    }
    let token = generate_node_token();
    if let Some(parent) = path.parent() {
        let _ = tokio::fs::create_dir_all(parent).await;
    }
    let mut options = tokio::fs::OpenOptions::new();
    options.create(true).write(true).truncate(true);
    #[cfg(unix)]
    {
        options.mode(0o600);
    }
    if let Ok(mut file) = options.open(&path).await {
        use tokio::io::AsyncWriteExt;
        let _ = file.write_all(token.as_bytes()).await;
    }
    token
}

#[derive(Deserialize)]
struct StateFile {
    node_id: String,
    #[serde(default)]
    tokens: Vec<String>,
    #[serde(default)]
    identity_pkcs8: String,
    #[serde(default)]
    identity_public: String,
    #[serde(default)]
    hubs: std::collections::HashMap<String, String>,
}

fn computer_use_env_enabled(value: Option<&str>) -> bool {
    !matches!(
        value.map(|v| v.trim().to_ascii_lowercase()).as_deref(),
        Some("0" | "false" | "no" | "off")
    )
}

#[cfg(test)]
pub(crate) fn test_state(dir: &tempfile::TempDir) -> SatelliteState {
    SatelliteState {
        home_dir: dir.path().to_path_buf(),
        node_name: "test".into(),
        max_body_bytes: 1024,
        pairing: RwLock::new(PairingState {
            long_code: String::new(),
            short_code: String::new(),
            numeric_failures: 0,
        }),
        identity_private: String::new(),
        identity_public: String::new(),
        node_id: "node".into(),
        tokens: RwLock::new(std::collections::HashSet::new()),
        hubs: RwLock::new(HashMap::new()),
        bind_host: "127.0.0.1".into(),
        bind_port: 0,
        bound_addr: std::sync::OnceLock::new(),
        runs: Mutex::new(HashMap::new()),
        pending: Mutex::new(HashMap::new()),
        orchestration_pending: Mutex::new(HashMap::new()),
        git: Arc::new(crate::git::GitService::new()),
        computer: crate::computer::ComputerUse::new(),
        terminal_manager: crate::terminal::manager::TerminalManager::new(
            Duration::from_secs(60),
            Duration::from_secs(60),
        ),
        state_file: dir.path().join("state.json"),
        pair_attempts: Mutex::new(HashMap::new()),
        control_token: "test-control-token".into(),
        update_env: crate::update::UpdateEnv {
            local_mode: false,
            dev_mode: false,
        },
    }
}

impl SatelliteState {
    /// Load or create the node identity and start a fresh pairing code.
    pub async fn load(cfg: &crate::config::Config) -> Arc<Self> {
        let state_file = default_state_file(&cfg.home_dir);
        let saved: Option<StateFile> = match tokio::fs::read(&state_file).await {
            Ok(bytes) => serde_json::from_slice(&bytes).map_err(|e| {
                tracing::warn!(error = %e, "satellite state file unreadable; starting fresh identity")
            }).ok(),
            Err(_) => None,
        };
        let saved = saved.filter(|s| !s.node_id.is_empty());
        let (node_id, tokens, hubs) = match &saved {
            Some(s) => (
                s.node_id.clone(),
                s.tokens.iter().cloned().collect(),
                s.hubs.clone(),
            ),
            None => (
                uuid::Uuid::new_v4().to_string(),
                std::collections::HashSet::new(),
                std::collections::HashMap::new(),
            ),
        };
        let saved_identity = saved.as_ref().and_then(|s| {
            (!s.identity_pkcs8.is_empty() && !s.identity_public.is_empty())
                .then(|| (s.identity_pkcs8.clone(), s.identity_public.clone()))
        });
        let mut identity_created = false;
        let (identity_private, identity_public) = saved_identity.unwrap_or_else(|| {
            identity_created = true;
            generate_identity_keypair().expect("machine identity key generation")
        });
        let computer = crate::computer::ComputerUse::new();
        computer.set_local_enabled(computer_use_env_enabled(
            std::env::var("DEVINORIUM_COMPUTER_USE").ok().as_deref(),
        ));
        let state = Arc::new(Self {
            home_dir: cfg.home_dir.clone(),
            node_name: cfg.display_node_name(),
            max_body_bytes: cfg.max_body_bytes,
            pairing: RwLock::new(PairingState {
                long_code: generate_pairing_code(),
                short_code: generate_numeric_pairing_code(),
                numeric_failures: 0,
            }),
            identity_private,
            identity_public,
            node_id,
            tokens: RwLock::new(tokens),
            hubs: RwLock::new(hubs),
            bind_host: cfg.host.clone(),
            bind_port: cfg.port,
            bound_addr: std::sync::OnceLock::new(),
            runs: Mutex::new(HashMap::new()),
            pending: Mutex::new(HashMap::new()),
            orchestration_pending: Mutex::new(HashMap::new()),
            git: Arc::new(crate::git::GitService::new()),
            computer,
            terminal_manager: crate::terminal::manager::TerminalManager::new(
                Duration::from_secs(30 * 60),
                Duration::from_secs(60),
            ),
            state_file,
            pair_attempts: Mutex::new(HashMap::new()),
            control_token: load_control_token(&cfg.home_dir).await,
            update_env: crate::update::UpdateEnv {
                local_mode: cfg.is_local_mode(),
                dev_mode: cfg.dev_mode,
            },
        });
        if saved.is_none() || identity_created {
            state.persist().await;
        }
        state
    }

    /// Write the identity file. Best-effort: the node still works without
    /// it, restarts just lose pairings.
    pub async fn persist(&self) {
        let Some(parent) = self.state_file.parent() else {
            return;
        };
        if let Err(e) = tokio::fs::create_dir_all(parent).await {
            tracing::warn!(error = %e, "failed to create satellite state dir");
            return;
        }
        let tokens: Vec<String> = self.tokens.read().await.iter().cloned().collect();
        let hubs = self.hubs.read().await.clone();
        let port = self
            .bound_addr
            .get()
            .map(|addr| addr.port())
            .unwrap_or(self.bind_port);
        let body = serde_json::json!({
            "node_id": self.node_id,
            "tokens": tokens,
            "identity_pkcs8": self.identity_private,
            "identity_public": self.identity_public,
            "hubs": hubs,
            "port": port,
        });
        let tmp = self.state_file.with_extension("json.tmp");
        let mut options = tokio::fs::OpenOptions::new();
        options.create(true).write(true).truncate(true);
        #[cfg(unix)]
        {
            options.mode(0o600);
        }
        match options.open(&tmp).await {
            Ok(mut file) => {
                #[cfg(unix)]
                {
                    use std::os::unix::fs::PermissionsExt;
                    let _ =
                        tokio::fs::set_permissions(&tmp, std::fs::Permissions::from_mode(0o600))
                            .await;
                }
                use tokio::io::AsyncWriteExt;
                match file.write_all(body.to_string().as_bytes()).await {
                    Ok(()) => {
                        drop(file);
                        let _ = tokio::fs::rename(&tmp, &self.state_file).await;
                    }
                    Err(e) => tracing::warn!(error = %e, "failed to write satellite state file"),
                }
            }
            Err(e) => tracing::warn!(error = %e, "failed to write satellite state file"),
        }
    }

    pub async fn has_token(&self, token: &str) -> bool {
        self.tokens.read().await.contains(&hash_node_token(token))
    }

    pub async fn remember_hub_link(&self, token: &str, hub_url: &str) {
        self.hubs
            .write()
            .await
            .insert(hash_node_token(token), hub_url.to_string());
        self.persist().await;
    }

    pub async fn forget_hub_link(&self, token_hash: &str) {
        self.hubs.write().await.remove(token_hash);
        self.persist().await;
    }

    pub async fn has_hub_link(&self, token_hash: &str, hub_url: &str) -> bool {
        self.hubs
            .read()
            .await
            .get(token_hash)
            .is_some_and(|url| url == hub_url)
    }

    pub async fn hub_links(&self) -> Vec<(String, String)> {
        self.hubs
            .read()
            .await
            .iter()
            .map(|(hash, url)| (hash.clone(), url.clone()))
            .collect()
    }

    pub async fn insert_orchestration_pending(
        &self,
        request_id: String,
        pending: PendingOrchestration,
    ) -> bool {
        let mut map = self.orchestration_pending.lock().await;
        if map.len() >= 256 {
            return false;
        }
        map.insert(request_id, pending);
        true
    }

    pub async fn remove_orchestration_pending(
        &self,
        request_id: &str,
    ) -> Option<PendingOrchestration> {
        self.orchestration_pending.lock().await.remove(request_id)
    }

    pub async fn drop_orchestration_channel(&self, channel: &str) {
        self.orchestration_pending
            .lock()
            .await
            .retain(|_, pending| pending.channel != channel);
    }

    /// Mint a fresh node token, store its hash, and persist the identity
    /// file. Returns the raw token, the only time it exists in plaintext.
    pub async fn issue_token(&self) -> String {
        let token = generate_node_token();
        self.tokens.write().await.insert(hash_node_token(&token));
        self.persist().await;
        token
    }

    /// Remove one issued hub credential and persist the smaller token set.
    /// Revoking the final hub makes the machine unpaired again, so print a
    /// fresh pairing code instead of requiring a satellite restart.
    pub async fn revoke_token(&self, token: &str) {
        let token_hash = hash_node_token(token);
        let unpaired = {
            let mut tokens = self.tokens.write().await;
            tokens.remove(&token_hash);
            tokens.is_empty()
        };
        self.hubs.write().await.remove(&token_hash);
        self.persist().await;
        if unpaired && self.reissue_pairing_codes().await {
            let pairing = self.pairing.read().await;
            print_new_pairing_codes(&pairing.short_code, &pairing.long_code);
        }
    }

    async fn reissue_pairing_codes(&self) -> bool {
        let mut pairing = self.pairing.write().await;
        if !pairing.long_code.is_empty() || !pairing.short_code.is_empty() {
            return false;
        }
        pairing.long_code = generate_pairing_code();
        pairing.short_code = generate_numeric_pairing_code();
        pairing.numeric_failures = 0;
        true
    }

    async fn force_pairing_codes(&self) -> (String, String) {
        let mut pairing = self.pairing.write().await;
        pairing.long_code = generate_pairing_code();
        pairing.short_code = generate_numeric_pairing_code();
        pairing.numeric_failures = 0;
        (pairing.short_code.clone(), pairing.long_code.clone())
    }

    async fn rotate_pairing_codes(&self) -> bool {
        let mut pairing = self.pairing.write().await;
        if pairing.long_code.is_empty() && pairing.short_code.is_empty() {
            return false;
        }
        pairing.long_code = generate_pairing_code();
        if pairing.numeric_failures < NUMERIC_PAIR_MAX_FAILS {
            pairing.short_code = generate_numeric_pairing_code();
        } else {
            pairing.short_code.clear();
        }
        true
    }

    /// Record the address the listener actually bound.
    pub fn set_bound_addr(&self, addr: std::net::SocketAddr) {
        let _ = self.bound_addr.set(addr);
    }

    pub fn orchestration_call_url(&self) -> String {
        self.local_url("/api/node/orchestration/call")
    }

    pub fn local_tcp_addr(&self) -> std::net::SocketAddr {
        match self.bound_addr.get() {
            Some(addr) => {
                let mut addr = *addr;
                if addr.ip().is_unspecified() {
                    addr.set_ip(std::net::IpAddr::V4(std::net::Ipv4Addr::LOCALHOST));
                }
                addr
            }
            None => std::net::SocketAddr::new(
                std::net::IpAddr::V4(std::net::Ipv4Addr::LOCALHOST),
                self.bind_port,
            ),
        }
    }

    fn local_url(&self, path: &str) -> String {
        let (host, port) = match self.bound_addr.get() {
            Some(addr) => {
                let ip = addr.ip();
                (
                    if ip.is_unspecified() {
                        "127.0.0.1".to_string()
                    } else {
                        ip.to_string()
                    },
                    addr.port(),
                )
            }
            None => {
                let raw = self.bind_host.trim_start_matches('[').trim_end_matches(']');
                let host = match raw.parse::<std::net::IpAddr>() {
                    Ok(ip) if ip.is_unspecified() => "127.0.0.1".to_string(),
                    _ => raw.to_string(),
                };
                (host, self.bind_port)
            }
        };
        if host
            .parse::<std::net::IpAddr>()
            .is_ok_and(|ip| ip.is_ipv6())
        {
            format!("http://[{host}]:{port}{path}")
        } else {
            format!("http://{host}:{port}{path}")
        }
    }
}

fn node_error(status: StatusCode, kind: &str, msg: impl Into<String>) -> Response {
    (status, Json(NodeError::new(kind, msg))).into_response()
}

pub(crate) fn bad_request(msg: impl Into<String>) -> Response {
    node_error(StatusCode::BAD_REQUEST, "bad_request", msg)
}

pub(crate) fn internal(e: impl std::fmt::Display) -> Response {
    node_error(
        StatusCode::INTERNAL_SERVER_ERROR,
        "internal",
        format!("{e}"),
    )
}

/// Bearer-token check applied to every `/api/node/*` route except
/// `info`/`pair`. A token maps to nothing less than owner-level control of
/// this machine, so unknown or missing credentials get a flat 401 with no
/// detail.
async fn node_auth(
    State(state): State<Arc<SatelliteState>>,
    req: axum::extract::Request,
    next: Next,
) -> Response {
    let token = crate::auth::session::extract_bearer_token(&req);
    match token {
        Some(t) if state.has_token(&t).await => {
            if let Some(u) = req
                .headers()
                .get(crate::federation::PROXY_USER_HEADER)
                .and_then(|v| v.to_str().ok())
            {
                tracing::debug!(user = %u, "node call on behalf of hub user");
            }
            next.run(req).await
        }
        _ => node_error(
            StatusCode::UNAUTHORIZED,
            "unauthorized",
            "invalid node token",
        ),
    }
}

/// Build the satellite router: `info`/`pair` public, everything else behind
/// the node-token middleware.
pub fn build_app(state: Arc<SatelliteState>) -> Router {
    let public = Router::new()
        .route("/api/node/info", get(info))
        .route("/api/node/pair", post(pair))
        .route("/api/node/pairing", get(pairing_codes))
        .route("/api/node/pairing/reissue", post(reissue_pairing))
        .route(
            "/healthz",
            get(|| async { axum::Json(serde_json::json!({"status": "ok"})) }),
        )
        .route_layer(RequestBodyLimitLayer::new(16 * 1024));

    // Run requests carry base64 attachments and stay open for the whole
    // turn; they get a dedicated ceiling rather than the generic one so a
    // normal-sized prompt pack never trips the upload limit.
    let runs = runs::router()
        .route_layer(from_fn_with_state(state.clone(), node_auth))
        .route_layer(RequestBodyLimitLayer::new(RUN_BODY_LIMIT));

    let protected = Router::new()
        .merge(files::router())
        .merge(git::router())
        .merge(terminal::router())
        .merge(workspace::router())
        .merge(clone::router())
        .route("/api/node/revoke", post(revoke))
        .route("/api/node/update/apply", post(update_apply))
        .route("/api/node/computer/enabled", post(set_computer_enabled))
        .merge(orchestration::protected_router())
        .route_layer(from_fn_with_state(state.clone(), node_auth))
        .route_layer(RequestBodyLimitLayer::new(state.max_body_bytes));

    let orchestration = orchestration::public_router().route_layer(RequestBodyLimitLayer::new(
        orchestration::MAX_CALL_BODY_BYTES,
    ));

    Router::new()
        .merge(public)
        .merge(protected)
        .merge(runs)
        .merge(orchestration)
        .layer(TraceLayer::new_for_http())
        .with_state(state)
}

#[derive(Deserialize)]
struct InfoQuery {
    #[serde(default)]
    nonce: String,
}

async fn info(
    State(state): State<Arc<SatelliteState>>,
    Query(query): Query<InfoQuery>,
) -> impl IntoResponse {
    let signature = if query.nonce.is_empty() || query.nonce.len() > 128 {
        String::new()
    } else {
        sign_identity_message(
            &state.identity_private,
            &crate::node::info_signature_message(&query.nonce),
        )
        .unwrap_or_default()
    };
    let probe = crate::isolated_workspace::local_probe().await;
    Json(NodeInfo {
        satellite: true,
        node_id: state.node_id.clone(),
        name: state.node_name.clone(),
        version: env!("CARGO_PKG_VERSION").to_string(),
        identity_key: state.identity_public.clone(),
        signature,
        os: probe.os,
        arch: probe.arch,
        incus: probe.incus,
        incus_version: (!probe.version.is_empty()).then_some(probe.version),
    })
}

fn pair_hub_url(req: &PairRequest, ip: IpAddr) -> Option<String> {
    if let Some(url) = req.hub_url.as_deref() {
        if let Some(url) = crate::federation::clean_node_base_url(url) {
            return Some(url);
        }
    }
    let port = req.hub_port?;
    let host = match ip {
        IpAddr::V4(ip) => ip.to_string(),
        IpAddr::V6(ip) => format!("[{ip}]"),
    };
    crate::federation::clean_node_base_url(&format!("http://{host}:{port}"))
}

#[derive(Deserialize)]
struct SetComputerEnabledRequest {
    enabled: bool,
}

async fn set_computer_enabled(
    State(state): State<Arc<SatelliteState>>,
    headers: axum::http::HeaderMap,
    Json(req): Json<SetComputerEnabledRequest>,
) -> Response {
    let token = headers
        .get(axum::http::header::AUTHORIZATION)
        .and_then(|value| value.to_str().ok())
        .and_then(|value| value.trim().strip_prefix("Bearer "))
        .unwrap_or("");
    let token_hash = crate::node::hash_node_token(token);
    let mut runs = state.runs.lock().await;
    for run in runs.values_mut() {
        if run.hub_token_hash == token_hash {
            run.computer_use_enabled = req.enabled && run.computer_use_allowed;
        }
    }
    Json(serde_json::json!({"enabled": req.enabled})).into_response()
}

fn control_token_valid(state: &SatelliteState, headers: &axum::http::HeaderMap) -> bool {
    let Some(presented) = headers
        .get("x-devinorium-machine-control")
        .and_then(|v| v.to_str().ok())
    else {
        return false;
    };
    constant_time_eq::constant_time_eq(presented.as_bytes(), state.control_token.as_bytes())
}

async fn pairing_codes(
    State(state): State<Arc<SatelliteState>>,
    headers: axum::http::HeaderMap,
) -> Response {
    if !control_token_valid(&state, &headers) {
        return node_error(
            StatusCode::UNAUTHORIZED,
            "unauthorized",
            "invalid machine credential",
        );
    }
    let pairing = state.pairing.read().await;
    Json(serde_json::json!({
        "short_code": pairing.short_code,
        "long_code": pairing.long_code,
    }))
    .into_response()
}

async fn reissue_pairing(
    State(state): State<Arc<SatelliteState>>,
    headers: axum::http::HeaderMap,
) -> Response {
    if !control_token_valid(&state, &headers) {
        return node_error(
            StatusCode::UNAUTHORIZED,
            "unauthorized",
            "invalid machine credential",
        );
    }
    let (short_code, long_code) = state.force_pairing_codes().await;
    print_new_pairing_codes(&short_code, &long_code);
    Json(serde_json::json!({
        "short_code": short_code,
        "long_code": long_code,
    }))
    .into_response()
}

/// Exchange the printed pairing code for a node token. Failed attempts are
/// counted per source address and lock out after [`PAIR_MAX_FAILS`].
async fn pair(
    State(state): State<Arc<SatelliteState>>,
    addr: ConnectInfo<std::net::SocketAddr>,
    Json(req): Json<PairRequest>,
) -> Response {
    let ip = addr.ip();
    {
        let attempts = state.pair_attempts.lock().await;
        if let Some(a) = attempts.get(&ip) {
            if let Some(until) = a.locked_until {
                if Instant::now() < until {
                    return node_error(
                        StatusCode::TOO_MANY_REQUESTS,
                        "rate_limited",
                        "too many failed pairing attempts",
                    );
                }
            }
        }
    }
    // Verify and consume under one write lock: two concurrent pair calls
    // must not both pass the check before either clears the codes.
    let mut pairing = state.pairing.write().await;
    let normalized = crate::node::normalize_pairing_code(&req.code);
    let numeric_shape = normalized.len() == 6 && normalized.chars().all(|c| c.is_ascii_digit());
    let matches_short =
        !pairing.short_code.is_empty() && pairing_code_matches(&pairing.short_code, &req.code);
    let matches_long =
        !pairing.long_code.is_empty() && pairing_code_matches(&pairing.long_code, &req.code);
    if !matches_short && !matches_long && numeric_shape {
        pairing.numeric_failures += 1;
        if pairing.numeric_failures >= NUMERIC_PAIR_MAX_FAILS {
            pairing.short_code.clear();
        }
    }
    if !matches_short && !matches_long {
        let mut attempts = state.pair_attempts.lock().await;
        // Bound the map: a scanner could otherwise grow it one entry per
        // spoofed source address.
        if attempts.len() >= PAIR_ATTEMPTS_CAP {
            let now = Instant::now();
            attempts.retain(|_, a| a.locked_until.is_some_and(|t| t > now));
            if attempts.len() >= PAIR_ATTEMPTS_CAP {
                // Everything left is actively locked. Evict the soonest-
                // expiring lockout rather than wiping every lockout at
                // once, which would reset the brute-force budget.
                if let Some(oldest) = attempts
                    .iter()
                    .min_by_key(|(_, a)| a.locked_until)
                    .map(|(ip, _)| *ip)
                {
                    attempts.remove(&oldest);
                }
            }
        }
        let entry = attempts.entry(ip).or_insert(PairAttempts {
            fails: 0,
            locked_until: None,
        });
        // A lapsed lockout starts a fresh failure window; otherwise a single
        // wrong code would re-lock the address immediately.
        if entry.locked_until.is_some_and(|t| t <= Instant::now()) {
            entry.fails = 0;
            entry.locked_until = None;
        }
        entry.fails += 1;
        if entry.fails >= PAIR_MAX_FAILS {
            entry.locked_until = Some(Instant::now() + PAIR_LOCKOUT);
        }
        tracing::warn!(%ip, "rejected pairing attempt with wrong code");
        if pairing.long_code.is_empty() {
            return node_error(
                StatusCode::GONE,
                "consumed",
                "pairing code already used; restart machine sharing for a new one",
            );
        }
        return node_error(
            StatusCode::UNAUTHORIZED,
            "unauthorized",
            "invalid pairing code",
        );
    }

    // The printed codes pair exactly one hub. While the machine remains
    // unpaired, the rotation task replaces them when they expire.
    pairing.long_code.clear();
    pairing.short_code.clear();
    drop(pairing);

    let token = state.issue_token().await;
    if let Some(hub_url) = pair_hub_url(&req, ip) {
        state.remember_hub_link(&token, &hub_url).await;
        outbound::spawn_outbound_tunnel(
            state.clone(),
            crate::node::hash_node_token(&token),
            hub_url,
        );
    }
    let signature = if req.nonce.is_empty() || req.nonce.len() > 128 {
        String::new()
    } else {
        sign_identity_message(
            &state.identity_private,
            &crate::node::pairing_signature_message(&req.nonce),
        )
        .unwrap_or_default()
    };
    tracing::info!(%ip, "hub paired with this satellite");

    Json(PairResponse {
        node_id: state.node_id.clone(),
        name: state.node_name.clone(),
        version: env!("CARGO_PKG_VERSION").to_string(),
        token,
        identity_key: state.identity_public.clone(),
        signature,
    })
    .into_response()
}

/// Revoke the calling hub's credential. The middleware has already verified
/// it; extracting it again only identifies which hash to remove.
async fn revoke(State(state): State<Arc<SatelliteState>>, req: axum::extract::Request) -> Response {
    let Some(token) = crate::auth::session::extract_bearer_token(&req) else {
        return node_error(
            StatusCode::UNAUTHORIZED,
            "unauthorized",
            "invalid node token",
        );
    };
    state.revoke_token(&token).await;
    StatusCode::NO_CONTENT.into_response()
}

fn replace_random_port_args(
    mut args: Vec<std::ffi::OsString>,
    port: u16,
) -> Vec<std::ffi::OsString> {
    if port == 0 {
        return args;
    }
    let replacement = port.to_string();
    let mut i = 0;
    while i < args.len() {
        let arg = args[i].to_string_lossy().into_owned();
        if arg == "--port=0" {
            args[i] = std::ffi::OsString::from(format!("--port={replacement}"));
        } else if arg == "--port"
            && args
                .get(i + 1)
                .is_some_and(|value| value.as_os_str() == "0")
        {
            args[i + 1] = std::ffi::OsString::from(replacement.clone());
            i += 1;
        }
        i += 1;
    }
    args
}

fn update_restart_args(state: &SatelliteState) -> Vec<std::ffi::OsString> {
    let port = state
        .bound_addr
        .get()
        .map(|addr| addr.port())
        .unwrap_or(state.bind_port);
    replace_random_port_args(std::env::args_os().skip(1).collect(), port)
}

fn update_error_response(e: crate::update::UpdateError) -> Response {
    if let crate::update::UpdateError::NotUpdatable(reason) = &e {
        return node_error(
            StatusCode::CONFLICT,
            "not_updatable",
            crate::update::not_updatable_message(*reason),
        );
    }
    match &e {
        crate::update::UpdateError::InProgress => {
            node_error(StatusCode::CONFLICT, "in_progress", e.to_string())
        }
        crate::update::UpdateError::NoUpdate | crate::update::UpdateError::NoAsset => {
            node_error(StatusCode::CONFLICT, "no_update", e.to_string())
        }
        other => {
            tracing::error!("machine update failed: {other}");
            node_error(StatusCode::BAD_GATEWAY, "update_failed", "update failed")
        }
    }
}

async fn update_apply(State(state): State<Arc<SatelliteState>>) -> Response {
    let env = state.update_env;
    if let Some(reason) = env.not_updatable() {
        return node_error(
            StatusCode::CONFLICT,
            "not_updatable",
            crate::update::not_updatable_message(reason),
        );
    }
    if crate::update::service().is_updating() {
        return node_error(
            StatusCode::CONFLICT,
            "in_progress",
            "an update is already in progress",
        );
    }
    let exe = match std::env::current_exe() {
        Ok(exe) => exe,
        Err(e) => {
            tracing::error!("cannot resolve current executable: {e}");
            return node_error(
                StatusCode::INTERNAL_SERVER_ERROR,
                "internal",
                "internal error",
            );
        }
    };

    match crate::update::service().apply(env, &exe).await {
        Ok(applied) => {
            let version = applied.version.clone();
            tracing::info!(version = %version, tag = %applied.tag, "machine update staged; restarting");
            let drain_state = state.clone();
            crate::update::schedule_restart(
                applied.exe,
                applied.staged,
                update_restart_args(&state),
                async move {
                    for run in drain_state.runs.lock().await.values() {
                        run.cancel.store(true, std::sync::atomic::Ordering::SeqCst);
                    }
                    drain_state.terminal_manager.kill_all().await;
                },
            );
            Json(NodeUpdateResponse {
                status: "restarting".into(),
                version,
            })
            .into_response()
        }
        Err(e) => update_error_response(e),
    }
}

/// Answer active LAN discovery probes. Responses carry a signature over the
/// probe nonce so hubs can safely readdress known machines after DHCP moves.
fn spawn_discovery_responder(state: Arc<SatelliteState>) {
    tokio::spawn(async move {
        let bind = format!("0.0.0.0:{DISCOVERY_PORT}");
        let socket = match tokio::net::UdpSocket::bind(&bind).await {
            Ok(s) => s,
            Err(e) => {
                tracing::warn!(error = %e, "satellite LAN discovery unavailable");
                return;
            }
        };
        let mut buf = vec![0u8; 2048];
        loop {
            let Ok((len, peer)) = socket.recv_from(&mut buf).await else {
                continue;
            };
            let Ok(probe) = serde_json::from_slice::<DiscoveryProbe>(&buf[..len]) else {
                continue;
            };
            if probe.protocol != DISCOVERY_PROTOCOL
                || probe.nonce.is_empty()
                || probe.nonce.len() > 128
            {
                continue;
            }
            let port = state
                .bound_addr
                .get()
                .map(|a| a.port())
                .unwrap_or(state.bind_port);
            let signature = sign_identity_message(
                &state.identity_private,
                &crate::node::discovery_signature_message(&probe.nonce, &state.node_id, port),
            )
            .unwrap_or_default();
            let response = DiscoveryResponse {
                protocol: DISCOVERY_PROTOCOL.to_string(),
                satellite: true,
                node_id: state.node_id.clone(),
                name: state.node_name.clone(),
                version: env!("CARGO_PKG_VERSION").to_string(),
                port,
                identity_key: state.identity_public.clone(),
                signature,
            };
            if let Ok(body) = serde_json::to_vec(&response) {
                let _ = socket.send_to(&body, peer).await;
            }
        }
    });
}

fn print_new_pairing_codes(code: &str, fallback_code: &str) {
    eprintln!();
    eprintln!("New pairing code: {code}");
    eprintln!("New fallback pairing code: {fallback_code}");
    eprintln!();
}

fn spawn_pairing_rotation(state: Arc<SatelliteState>) {
    tokio::spawn(async move {
        loop {
            tokio::time::sleep(PAIRING_CODE_TTL).await;
            if !state.rotate_pairing_codes().await {
                continue;
            }
            let pairing = state.pairing.read().await;
            print_new_pairing_codes(&pairing.short_code, &pairing.long_code);
        }
    });
}

/// Satellite entry point called from `main` in satellite mode.
pub async fn run(cfg: crate::config::Config) -> anyhow::Result<()> {
    let state = SatelliteState::load(&cfg).await;
    let app = build_app(state.clone());

    let bind = cfg.bind_addr();
    let listener = tokio::net::TcpListener::bind(&bind).await?;
    let addr = listener.local_addr()?;
    state.set_bound_addr(addr);
    state.persist().await;
    spawn_discovery_responder(state.clone());
    spawn_pairing_rotation(state.clone());
    outbound::spawn_outbound_tunnels(state.clone()).await;

    let pairing = state.pairing.read().await;
    let code = pairing.short_code.clone();
    let fallback_code = pairing.long_code.clone();
    drop(pairing);
    let name = &state.node_name;
    eprintln!();
    eprintln!("Devinorium machine ({name}) listening on {addr}");
    eprintln!();
    eprintln!("  Pairing code: {code} (valid for 10 minutes)");
    eprintln!("  Fallback pairing code: {fallback_code}");
    eprintln!();
    eprintln!("  In your main instance go to Settings -> Machines and pair this computer.");
    eprintln!();
    tracing::info!(%addr, "machine ready; pair it from a hub");

    axum::serve(
        listener,
        app.into_make_service_with_connect_info::<std::net::SocketAddr>(),
    )
    .with_graceful_shutdown(crate::shutdown::shutdown_signal(None))
    .await?;

    // Tell in-flight runs to stop gracefully so provider children are
    // reaped, then kill any PTY sessions still open.
    for run in state.runs.lock().await.values() {
        run.cancel.store(true, std::sync::atomic::Ordering::SeqCst);
    }
    state.terminal_manager.kill_all().await;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::node::PairRequest;
    use std::net::{IpAddr, Ipv4Addr, SocketAddr};

    fn state(code: &str, dir: &tempfile::TempDir) -> Arc<SatelliteState> {
        let mut state = test_state(dir);
        state.pairing = RwLock::new(PairingState {
            long_code: code.into(),
            short_code: "123456".into(),
            numeric_failures: 0,
        });
        Arc::new(state)
    }

    #[tokio::test]
    async fn computer_enabled_route_only_updates_runs_from_that_hub() {
        let dir = tempfile::tempdir().unwrap();
        let state = Arc::new(test_state(&dir));
        let first = state.issue_token().await;
        let second = state.issue_token().await;
        for (channel, token, enabled, allowed) in [
            ("one", &first, true, true),
            ("two", &second, true, true),
            ("three", &first, false, false),
        ] {
            let (events, _) = mpsc::unbounded_channel();
            state.runs.lock().await.insert(
                channel.into(),
                NodeRun {
                    cancel: Arc::new(AtomicBool::new(false)),
                    events,
                    hub_token_hash: crate::node::hash_node_token(token),
                    orchestration_token_hash: String::new(),
                    computer_use_enabled: enabled,
                    computer_use_allowed: allowed,
                },
            );
        }
        let mut headers = axum::http::HeaderMap::new();
        headers.insert(
            axum::http::header::AUTHORIZATION,
            format!("Bearer {first}").parse().unwrap(),
        );
        let response = set_computer_enabled(
            State(state.clone()),
            headers.clone(),
            Json(SetComputerEnabledRequest { enabled: false }),
        )
        .await
        .into_response();
        assert_eq!(response.status(), StatusCode::OK);
        let runs = state.runs.lock().await;
        assert!(!runs["one"].computer_use_enabled);
        assert!(runs["two"].computer_use_enabled);
        drop(runs);

        let response = set_computer_enabled(
            State(state.clone()),
            headers,
            Json(SetComputerEnabledRequest { enabled: true }),
        )
        .await
        .into_response();
        assert_eq!(response.status(), StatusCode::OK);
        let runs = state.runs.lock().await;
        assert!(runs["one"].computer_use_enabled);
        assert!(!runs["three"].computer_use_enabled);
    }

    #[test]
    fn computer_use_env_opt_out_values_are_explicit() {
        assert!(computer_use_env_enabled(None));
        assert!(computer_use_env_enabled(Some("1")));
        assert!(!computer_use_env_enabled(Some("0")));
        assert!(!computer_use_env_enabled(Some("false")));
        assert!(!computer_use_env_enabled(Some(" off ")));
    }

    fn addr() -> ConnectInfo<SocketAddr> {
        ConnectInfo(SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), 12345))
    }

    fn addr_octet(octet: u8) -> ConnectInfo<SocketAddr> {
        ConnectInfo(SocketAddr::new(
            IpAddr::V4(Ipv4Addr::new(127, 0, 0, octet)),
            12345,
        ))
    }

    fn req(code: &str) -> Json<PairRequest> {
        Json(PairRequest {
            code: code.into(),
            nonce: String::new(),
            hub_port: None,
            hub_url: None,
        })
    }

    #[tokio::test]
    async fn pair_code_is_consumed_by_the_first_call_only() {
        let dir = tempfile::tempdir().unwrap();
        let state = state("AAAA-BBBB-CCCC", &dir);

        let (a, b) = tokio::join!(
            pair(State(state.clone()), addr(), req("AAAA-BBBB-CCCC")),
            pair(State(state.clone()), addr(), req("AAAA-BBBB-CCCC")),
        );

        let mut statuses = [a.status(), b.status()];
        statuses.sort();
        assert_eq!(statuses, [StatusCode::OK, StatusCode::GONE]);
        assert!(state.pairing.read().await.long_code.is_empty());
        assert!(state.pairing.read().await.short_code.is_empty());
    }

    #[tokio::test]
    async fn pair_lapsed_lockout_resets_the_failure_count() {
        let dir = tempfile::tempdir().unwrap();
        let state = state("AAAA-BBBB-CCCC", &dir);
        let ip = addr().0.ip();
        state.pair_attempts.lock().await.insert(
            ip,
            PairAttempts {
                fails: PAIR_MAX_FAILS,
                locked_until: Some(Instant::now() - Duration::from_secs(1)),
            },
        );

        let res = pair(State(state.clone()), addr(), req("XXXX-YYYY-ZZZZ")).await;
        assert_eq!(res.status(), StatusCode::UNAUTHORIZED);
        let entry = &state.pair_attempts.lock().await[&ip];
        assert_eq!(entry.fails, 1);
        assert!(entry.locked_until.is_none());
    }

    #[tokio::test]
    async fn revoking_the_last_token_reissues_pairing_codes() {
        let dir = tempfile::tempdir().unwrap();
        let state = state("AAAA-BBBB-CCCC", &dir);
        let token = state.issue_token().await;
        state.pairing.write().await.long_code.clear();
        state.pairing.write().await.short_code.clear();
        state.pairing.write().await.numeric_failures = NUMERIC_PAIR_MAX_FAILS;

        state.revoke_token(&token).await;

        assert!(!state.has_token(&token).await);
        assert!(!state.pairing.read().await.long_code.is_empty());
        assert!(!state.pairing.read().await.short_code.is_empty());
        assert_eq!(state.pairing.read().await.numeric_failures, 0);
    }

    #[tokio::test]
    async fn revoking_one_of_several_tokens_does_not_reissue_pairing_codes() {
        let dir = tempfile::tempdir().unwrap();
        let state = state("AAAA-BBBB-CCCC", &dir);
        let first = state.issue_token().await;
        let second = state.issue_token().await;
        state.pairing.write().await.long_code.clear();
        state.pairing.write().await.short_code.clear();

        state.revoke_token(&first).await;

        assert!(state.has_token(&second).await);
        assert!(state.pairing.read().await.long_code.is_empty());
        assert!(state.pairing.read().await.short_code.is_empty());
    }

    #[tokio::test]
    async fn pairing_rotation_replaces_unconsumed_codes() {
        let dir = tempfile::tempdir().unwrap();
        let state = state("AAAA-BBBB-CCCC", &dir);
        let old_long = state.pairing.read().await.long_code.clone();
        let old_short = state.pairing.read().await.short_code.clone();

        state.pairing.write().await.numeric_failures = 3;
        assert!(state.rotate_pairing_codes().await);
        assert_ne!(state.pairing.read().await.long_code, old_long);
        assert_ne!(state.pairing.read().await.short_code, old_short);
        assert_eq!(state.pairing.read().await.numeric_failures, 3);

        state.pairing.write().await.numeric_failures = NUMERIC_PAIR_MAX_FAILS;
        assert!(state.rotate_pairing_codes().await);
        assert!(state.pairing.read().await.short_code.is_empty());

        state.pairing.write().await.numeric_failures = 0;
        state.pairing.write().await.long_code.clear();
        state.pairing.write().await.short_code.clear();
        assert!(!state.rotate_pairing_codes().await);
    }

    #[tokio::test]
    async fn numeric_pairing_code_has_a_global_failure_budget() {
        let dir = tempfile::tempdir().unwrap();
        let state = state("AAAA-BBBB-CCCC", &dir);
        for octet in 1..=20 {
            let res = pair(State(state.clone()), addr_octet(octet), req("000000")).await;
            assert_eq!(res.status(), StatusCode::UNAUTHORIZED);
        }
        assert!(state.pairing.read().await.short_code.is_empty());

        let res = pair(State(state.clone()), addr_octet(21), req("123456")).await;
        assert_eq!(res.status(), StatusCode::UNAUTHORIZED);
        assert_eq!(state.pairing.read().await.long_code, "AAAA-BBBB-CCCC");
    }

    #[test]
    fn update_restart_args_preserve_the_bound_port() {
        let args = vec![
            std::ffi::OsString::from("--satellite"),
            std::ffi::OsString::from("--port"),
            std::ffi::OsString::from("0"),
            std::ffi::OsString::from("--host=127.0.0.1"),
        ];

        let replaced = replace_random_port_args(args, 45678);

        assert_eq!(replaced[2], std::ffi::OsString::from("45678"));
    }

    #[test]
    fn update_restart_args_preserve_equals_style_port() {
        let args = vec![std::ffi::OsString::from("--port=0")];

        let replaced = replace_random_port_args(args, 45678);

        assert_eq!(replaced[0], std::ffi::OsString::from("--port=45678"));
    }

    #[test]
    fn update_restart_args_keep_fixed_ports() {
        let args = vec![
            std::ffi::OsString::from("--port"),
            std::ffi::OsString::from("7878"),
        ];

        let replaced = replace_random_port_args(args, 45678);

        assert_eq!(replaced[1], std::ffi::OsString::from("7878"));
    }

    #[tokio::test]
    async fn update_apply_requires_a_node_token() {
        let dir = tempfile::tempdir().unwrap();
        let state = state("AAAA-BBBB-CCCC", &dir);
        let app = build_app(state);

        let resp = tower::ServiceExt::oneshot(
            app,
            axum::http::Request::builder()
                .method("POST")
                .uri("/api/node/update/apply")
                .body(axum::body::Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();

        assert_eq!(resp.status(), StatusCode::UNAUTHORIZED);
    }

    #[tokio::test]
    async fn update_apply_rejects_bundled_instances_before_downloading() {
        let dir = tempfile::tempdir().unwrap();
        let mut state = state("AAAA-BBBB-CCCC", &dir);
        Arc::get_mut(&mut state).unwrap().update_env.local_mode = true;

        let resp = update_apply(State(state)).await;

        assert_eq!(resp.status(), StatusCode::CONFLICT);
    }

    #[tokio::test]
    async fn pair_with_wrong_code_returns_unauthorized() {
        let dir = tempfile::tempdir().unwrap();
        let state = state("AAAA-BBBB-CCCC", &dir);
        let res = pair(State(state.clone()), addr(), req("XXXX-YYYY-ZZZZ")).await;
        assert_eq!(res.status(), StatusCode::UNAUTHORIZED);
        assert_eq!(state.pairing.read().await.long_code, "AAAA-BBBB-CCCC");
    }
}
