//! Federation routes: pairing satellites and managing the node list.
//!
//! All routes are owner-only: a paired node is a remote shell on another
//! machine, and the node token is as sensitive as an owner session.
//!
//! There is no satellite-initiated registration: a satellite stays dumb and
//! just answers `/api/node/*`. The hub pairs by calling the satellite's
//! `info` and `pair` endpoints with the code the satellite printed, then
//! stores the returned credential against the node row.

use axum::extract::{Path, Query, State, WebSocketUpgrade};
use axum::http::{HeaderMap, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::routing::{delete, get, post, Router};
use axum::Json;
use serde::{Deserialize, Serialize};

use crate::api::{bad_request, forbidden, map_err_internal, not_found, ApiError};
use crate::auth::session::CurrentUser;
use crate::db::federation_nodes::{FederationNodeRow, NewFederationNode};
use crate::federation::{clean_node_base_url, ONLINE_WINDOW};
use crate::node_client::NodeClient;
use crate::AppState;

const MAX_NODE_NAME_LEN: usize = 128;

/// Strip control characters and clamp a satellite-supplied string.
fn clamp_node_string(s: &str, max: usize) -> String {
    s.chars()
        .filter(|c| !c.is_control())
        .take(max)
        .collect::<String>()
        .trim()
        .to_string()
}

/// Node management routes; every handler still gates on `is_owner`.
pub fn router() -> Router<AppState> {
    Router::new()
        .route("/api/federation/nodes", get(list_nodes))
        .route("/api/federation/discovered", get(list_discovered_nodes))
        .route("/api/federation/nodes/pair", post(pair_node))
        .route("/api/federation/ssh/probe", post(probe_ssh_machine))
        .route("/api/federation/nodes/pair-ssh", post(pair_ssh_machine))
        .route(
            "/api/federation/nodes/:id",
            delete(remove_node).patch(rename_node),
        )
        .route("/api/federation/nodes/:id/log", get(node_tunnel_log))
        .route("/api/federation/nodes/:id/repair", post(repair_node))
        .route("/api/federation/nodes/:id/update", post(update_node))
}

pub fn tunnel_router() -> Router<AppState> {
    Router::new().route("/api/federation/tunnel", get(node_tunnel))
}

#[derive(Debug, Deserialize)]
struct TunnelQuery {
    node_id: String,
}

async fn node_tunnel(
    State(state): State<AppState>,
    ws: WebSocketUpgrade,
    headers: HeaderMap,
    Query(query): Query<TunnelQuery>,
) -> Response {
    let Some(presented) = headers
        .get(crate::satellite::outbound::TUNNEL_TOKEN_HASH_HEADER)
        .and_then(|v| v.to_str().ok())
    else {
        return (
            StatusCode::UNAUTHORIZED,
            Json(ApiError::new("invalid node credential")),
        )
            .into_response();
    };
    let node = match state.db.get_federation_node(&query.node_id).await {
        Ok(Some(node)) => node,
        _ => {
            return (
                StatusCode::UNAUTHORIZED,
                Json(ApiError::new("invalid node credential")),
            )
                .into_response()
        }
    };
    let expected = node
        .token
        .as_deref()
        .map(crate::node::hash_node_token)
        .unwrap_or_default();
    if expected.is_empty()
        || !constant_time_eq::constant_time_eq(expected.as_bytes(), presented.as_bytes())
    {
        return (
            StatusCode::UNAUTHORIZED,
            Json(ApiError::new("invalid node credential")),
        )
            .into_response();
    }
    ws.on_upgrade(move |socket| crate::federation_tunnel::handle_hub_tunnel(state, socket, node))
        .into_response()
}

fn bad_gateway(msg: impl Into<String>) -> Response {
    (StatusCode::BAD_GATEWAY, Json(ApiError::new(msg.into()))).into_response()
}

async fn stored_node(state: &AppState, node: FederationNodeRow) -> FederationNodeRow {
    match state.db.get_federation_node(&node.id).await {
        Ok(Some(row)) => row,
        _ => node,
    }
}

/// An explicit pair-time name, or a name the owner already set, sticks.
/// Otherwise the computer's reported name is stored and later probes can
/// refresh it.
fn chosen_node_name(
    requested: Option<&str>,
    reported: &str,
    existing: Option<&FederationNodeRow>,
) -> (String, bool) {
    if let Some(name) = requested.map(str::trim).filter(|s| !s.is_empty()) {
        return (name.to_string(), true);
    }
    if let Some(row) = existing.filter(|row| row.name_custom) {
        return (row.name.clone(), true);
    }
    let reported = clamp_node_string(reported, MAX_NODE_NAME_LEN);
    if reported.is_empty() {
        ("node".to_string(), false)
    } else {
        (reported, false)
    }
}

/// Node as reported to the UI. `online` reflects the last successful probe.
#[derive(Debug, Serialize)]
pub struct NodeOut {
    pub id: String,
    pub name: String,
    pub base_url: String,
    pub version: String,
    pub online: bool,
    pub compatible: bool,
    pub last_seen_at: String,
    pub transport: String,
    pub health: String,
    pub health_detail: String,
    pub repair_action: String,
}

impl NodeOut {
    fn from_row(n: FederationNodeRow, online: bool, transport: &str) -> Self {
        let compatible = crate::node::versions_compatible(env!("CARGO_PKG_VERSION"), &n.version);
        let (health, detail, repair) = if !compatible {
            (
                "update",
                "machine version is incompatible with this hub",
                "update_machine",
            )
        } else if online {
            ("ok", "machine is reachable", "none")
        } else {
            (
                "offline",
                "machine is unreachable; check machine sharing on the paired computer",
                "repair",
            )
        };
        Self {
            id: n.id,
            name: n.name,
            base_url: n.base_url,
            compatible,
            version: n.version,
            online,
            last_seen_at: n.last_seen_at,
            transport: transport.to_string(),
            health: health.to_string(),
            health_detail: detail.to_string(),
            repair_action: repair.to_string(),
        }
    }
}

#[derive(Debug, Serialize)]
struct NodesResponse {
    #[serde(rename = "self")]
    self_node: SelfNode,
    nodes: Vec<NodeOut>,
}

#[derive(Debug, Serialize)]
struct SelfNode {
    name: String,
    version: String,
}

/// Whether a stored `last_seen_at` is fresh enough to still mean online.
fn last_seen_fresh(last_seen_at: &str) -> bool {
    chrono::DateTime::parse_from_rfc3339(last_seen_at)
        .map(|t| {
            let secs = chrono::Utc::now()
                .signed_duration_since(t.with_timezone(&chrono::Utc))
                .num_seconds();
            secs.unsigned_abs() <= ONLINE_WINDOW.as_secs()
        })
        .unwrap_or(false)
}

async fn signed_node_info(
    state: AppState,
    node: &FederationNodeRow,
) -> Option<crate::node::NodeInfo> {
    let client = NodeClient::for_node_short(&state, node)?;
    let info = client.info().await.ok()?;
    if !node.identity_key.is_empty() && info.identity_key != node.identity_key {
        tracing::warn!(node = %node.name, "node identity mismatch during probe");
        return None;
    }
    Some(info)
}

/// Probe one node for liveness and refresh its row on success. Runs with a
/// short timeout so a dead node cannot stall the list.
async fn probe_node(state: AppState, node: FederationNodeRow) -> bool {
    let Some(info) = signed_node_info(state.clone(), &node).await else {
        return false;
    };
    state
        .db
        .touch_federation_node(
            &node.id,
            &clamp_node_string(&info.name, MAX_NODE_NAME_LEN),
            &clamp_node_string(&info.version, 64),
            &info.identity_key,
        )
        .await;
    let _ = state
        .db
        .set_federation_node_platform(
            &node.id,
            &info.os,
            &info.arch,
            info.incus,
            info.incus_version.as_deref(),
        )
        .await;
    true
}

async fn list_nodes(State(state): State<AppState>, CurrentUser(user): CurrentUser) -> Response {
    if !user.is_owner {
        return forbidden();
    }
    let nodes = match state.db.list_federation_nodes().await {
        Ok(n) => n,
        Err(e) => return map_err_internal(e).into_response(),
    };

    // Probe every node concurrently; a node that answered within the last
    // ONLINE_WINDOW counts as online without a fresh probe.
    let mut out = Vec::with_capacity(nodes.len());
    let mut probes = Vec::new();
    for node in nodes {
        if state.tunnels.is_connected(&node.id).await {
            out.push(NodeOut::from_row(node, true, "outbound"));
        } else if last_seen_fresh(&node.last_seen_at) {
            out.push(NodeOut::from_row(node, true, "direct"));
        } else {
            probes.push(node);
        }
    }
    let results =
        futures::future::join_all(probes.iter().map(|n| probe_node(state.clone(), n.clone())))
            .await;
    let mut offline = Vec::new();
    for (node, online) in probes.into_iter().zip(results) {
        if online {
            let node = stored_node(&state, node).await;
            out.push(NodeOut::from_row(node, true, "direct"));
        } else {
            offline.push(node);
        }
    }

    // DHCP and laptop network moves are normal. If an offline machine has a
    // cryptographic identity, scan the LAN once and readdress it only when
    // the answer proves possession of the same private key.
    if offline.iter().any(|n| !n.identity_key.is_empty()) {
        let found = crate::federation::discovered_nodes_or_scan().await;
        for node in offline {
            let mut online = false;
            let mut current = node;
            if !current.identity_key.is_empty() {
                if let Some(answer) = crate::federation::readdress_answer(
                    &current.id,
                    &current.identity_key,
                    &current.base_url,
                    &found,
                ) {
                    let mut candidate = current.clone();
                    candidate.base_url = answer.base_url.clone();
                    if let Some(info) = signed_node_info(state.clone(), &candidate).await {
                        if state
                            .db
                            .update_federation_node_base_url(&current.id, &answer.base_url)
                            .await
                            .is_ok()
                        {
                            let old_url = current.base_url.clone();
                            current.base_url = answer.base_url.clone();
                            online = true;
                            state
                                .db
                                .touch_federation_node(
                                    &current.id,
                                    &clamp_node_string(&info.name, MAX_NODE_NAME_LEN),
                                    &clamp_node_string(&info.version, 64),
                                    &info.identity_key,
                                )
                                .await;
                            let _ = state
                                .db
                                .set_federation_node_platform(
                                    &current.id,
                                    &info.os,
                                    &info.arch,
                                    info.incus,
                                    info.incus_version.as_deref(),
                                )
                                .await;
                            let _ = state
                                .db
                                .audit(
                                    Some(user.id),
                                    "federation.readdress",
                                    &serde_json::json!({
                                        "node_id": current.id.clone(),
                                        "old_base_url": old_url,
                                        "base_url": current.base_url.clone(),
                                    }),
                                    None,
                                )
                                .await;
                        }
                    }
                }
            }
            let current = if online {
                stored_node(&state, current).await
            } else {
                current
            };
            out.push(NodeOut::from_row(
                current,
                online,
                if online { "direct" } else { "offline" },
            ));
        }
    } else {
        for node in offline {
            out.push(NodeOut::from_row(node, false, "offline"));
        }
    }

    Json(NodesResponse {
        self_node: SelfNode {
            name: state.config.display_node_name(),
            version: env!("CARGO_PKG_VERSION").to_string(),
        },
        nodes: out,
    })
    .into_response()
}

#[derive(Debug, Serialize)]
struct DiscoveredNodeOut {
    node_id: String,
    name: String,
    version: String,
    url: String,
    paired: bool,
}

/// Actively scan the LAN for satellites. Scanning is owner-only and the
/// response never includes pairing or credential material.
async fn list_discovered_nodes(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
) -> Response {
    if !user.is_owner {
        return forbidden();
    }
    let found = crate::federation::discovered_nodes_or_scan().await;
    let paired = state
        .db
        .list_federation_nodes()
        .await
        .unwrap_or_default()
        .into_iter()
        .map(|n| (n.id, n.identity_key))
        .collect::<std::collections::HashMap<_, _>>();
    Json(
        found
            .into_iter()
            .map(|n| DiscoveredNodeOut {
                paired: paired
                    .get(&n.node_id)
                    .is_some_and(|key| key.is_empty() || key == &n.identity_key),
                node_id: n.node_id,
                name: n.name,
                version: n.version,
                url: n.base_url,
            })
            .collect::<Vec<_>>(),
    )
    .into_response()
}

#[derive(Debug, Deserialize)]
pub struct PairNodeRequest {
    /// The satellite's base URL, e.g. `http://workstation:7878`.
    pub url: String,
    /// The code the satellite printed at startup.
    pub code: String,
    /// Optional display name override stored on the hub.
    #[serde(default)]
    pub name: Option<String>,
    #[serde(default)]
    pub hub_url: Option<String>,
}

/// Pair with a satellite: verify it is one, exchange the code for a token,
/// and store the node. Re-pairing a machine can refresh its address when
/// the cryptographic identity still matches; a conflicting identity is rejected.
async fn pair_node(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Json(req): Json<PairNodeRequest>,
) -> Response {
    if !user.is_owner {
        return forbidden();
    }
    pair_node_with(state, &user, req).await
}

async fn pair_node_with(
    state: AppState,
    user: &crate::db::UserRow,
    req: PairNodeRequest,
) -> Response {
    let Some(base_url) = clean_node_base_url(&req.url) else {
        return bad_request("invalid url");
    };
    if req.code.trim().is_empty() {
        return bad_request("pairing code is required");
    }
    if let Some(name) = req.name.as_deref() {
        if name.chars().count() > MAX_NODE_NAME_LEN || name.chars().any(|c| c.is_control()) {
            return bad_request("invalid name");
        }
    }

    let client = crate::federation::short_http_client();

    // Confirm the target is actually a satellite before sending the code,
    // so a wrong URL does not leak it to an arbitrary server.
    let info_nonce = uuid::Uuid::new_v4().simple().to_string();
    let info_url = format!("{base_url}/api/node/info?nonce={info_nonce}");
    let info = match client.get(&info_url).send().await {
        Ok(mut resp) if resp.status().is_success() => {
            match crate::node_client::read_body_capped(&mut resp, 64 * 1024).await {
                Ok(body) => match serde_json::from_slice::<crate::node::NodeInfo>(&body) {
                    Ok(i) => i,
                    Err(_) => return bad_request("target is not a devinorium machine"),
                },
                Err(_) => return bad_request("target is not a devinorium machine"),
            }
        }
        Ok(_) => return bad_request("target is not a devinorium machine"),
        Err(_) => return bad_gateway("node unreachable"),
    };
    if !info.satellite {
        return bad_request("target is not running in machine sharing mode");
    }
    if !info.identity_key.is_empty()
        && !crate::node::verify_identity_signature(
            &info.identity_key,
            &crate::node::info_signature_message(&info_nonce),
            &info.signature,
        )
    {
        return bad_gateway("node identity proof failed");
    }

    // A conflicting cryptographic identity means the endpoint is claiming
    // an existing node id. A matching identity may
    // re-pair and refresh the address because the owner supplied this
    // boot's single-use code. Checked before the exchange so a conflict
    // does not burn that code.
    let existing = match state.db.get_federation_node(&info.node_id).await {
        Ok(row) => row,
        Err(e) => return map_err_internal(e).into_response(),
    };
    if let Some(existing) = &existing {
        if !existing.identity_key.is_empty() && existing.identity_key != info.identity_key {
            return (
                StatusCode::CONFLICT,
                Json(ApiError::new(
                    "a different machine is already paired with this id; remove it first",
                )),
            )
                .into_response();
        }
    }

    let nonce = uuid::Uuid::new_v4().simple().to_string();
    let hub_port = state
        .bound_addr
        .get()
        .map(|addr| addr.port())
        .unwrap_or(state.config.port);
    let hub_url = req
        .hub_url
        .as_deref()
        .and_then(crate::federation::clean_node_base_url);
    let pair = match NodeClient::pair(
        &client,
        &base_url,
        req.code.trim(),
        &nonce,
        Some(hub_port),
        hub_url.as_deref(),
    )
    .await
    {
        Ok(p) => p,
        Err(crate::node_client::NodeCallError::Remote { kind, message })
            if kind == "unauthorized" || kind == "rate_limited" || kind == "consumed" =>
        {
            return bad_request(&message);
        }
        Err(e) => return bad_gateway(format!("pairing failed: {e}")),
    };

    // The paired node's id must match the identity probe; a mismatch means
    // the URL serves different satellites behind info and pair.
    if pair.node_id != info.node_id || pair.identity_key != info.identity_key {
        return bad_gateway("node identity mismatch between info and pair");
    }
    if !info.identity_key.is_empty() {
        let message = crate::node::pairing_signature_message(&nonce);
        if !crate::node::verify_identity_signature(&info.identity_key, &message, &pair.signature) {
            return bad_gateway("node identity proof failed");
        }
    }

    // Satellite-supplied strings get the same hygiene as user input:
    // length cap, no control characters.
    let version = clamp_node_string(&pair.version, 64);
    let (name, name_custom) = chosen_node_name(req.name.as_deref(), &pair.name, existing.as_ref());

    match state
        .db
        .upsert_federation_node(NewFederationNode {
            id: &pair.node_id,
            name: &name,
            base_url: &base_url,
            version: &version,
            token: &pair.token,
            identity_key: &info.identity_key,
            name_custom,
        })
        .await
    {
        Ok(node) => {
            tracing::info!(node = %node.name, base_url = %node.base_url, "satellite node paired");
            let _ = state
                .db
                .audit(
                    Some(user.id),
                    "federation.pair",
                    &serde_json::json!({"node_id": pair.node_id, "name": name, "base_url": base_url}),
                    None,
                )
                .await;
            let transport = if state.tunnels.is_connected(&pair.node_id).await {
                "outbound"
            } else {
                "direct"
            };
            (
                StatusCode::CREATED,
                Json(NodeOut::from_row(node, true, transport)),
            )
                .into_response()
        }
        Err(e) => map_err_internal(e).into_response(),
    }
}

#[derive(Debug, Deserialize)]
struct SshProbeRequest {
    host: String,
    #[serde(default = "default_ssh_port")]
    port: u16,
}

fn default_ssh_port() -> u16 {
    22
}

fn valid_ssh_host(host: &str) -> bool {
    !host.is_empty()
        && host.len() <= 253
        && host.chars().all(|c| !c.is_control() && !c.is_whitespace())
}

async fn probe_ssh_machine(
    State(_state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Json(req): Json<SshProbeRequest>,
) -> Response {
    if !user.is_owner {
        return forbidden();
    }
    let host = req.host.trim();
    if !valid_ssh_host(host) || req.port == 0 {
        return bad_request("invalid ssh address");
    }
    match crate::ssh::probe_fingerprint(host, req.port).await {
        Ok(fingerprint) => Json(serde_json::json!({
            "host": host,
            "port": req.port,
            "fingerprint": fingerprint,
        }))
        .into_response(),
        Err(_) => bad_gateway("could not reach the machine over ssh"),
    }
}

fn loopback_base_url(url: &str) -> bool {
    reqwest::Url::parse(url)
        .ok()
        .and_then(|u| u.host_str().map(str::to_string))
        .is_some_and(|host| crate::config::is_loopback_host(&host))
}

fn hub_port(state: &AppState) -> Option<u16> {
    state
        .bound_addr
        .get()
        .map(|addr| addr.port())
        .or(Some(state.config.port))
        .filter(|port| *port != 0)
}

fn infer_hub_url_for_ssh(state: &AppState, host: &str, port: u16) -> Option<String> {
    if crate::config::is_loopback_host(&state.config.host) {
        return None;
    }
    let hub_port = hub_port(state)?;
    for bind in ["0.0.0.0:0", "[::]:0"] {
        let Ok(socket) = std::net::UdpSocket::bind(bind) else {
            continue;
        };
        if socket.connect((host, port)).is_err() {
            continue;
        }
        let Ok(local) = socket.local_addr() else {
            continue;
        };
        let ip = local.ip();
        if ip.is_unspecified() {
            continue;
        }
        let hostpart = match ip {
            std::net::IpAddr::V4(ip) => ip.to_string(),
            std::net::IpAddr::V6(ip) => format!("[{ip}]"),
        };
        if let Some(url) = clean_node_base_url(&format!("http://{hostpart}:{hub_port}")) {
            return Some(url);
        }
    }
    None
}

fn ssh_pair_hub_url(
    state: &AppState,
    requested: Option<&str>,
    host: &str,
    port: u16,
) -> Option<String> {
    let requested = requested.and_then(clean_node_base_url);
    let inferred = infer_hub_url_for_ssh(state, host, port);
    match (requested, inferred) {
        (Some(url), Some(inferred)) if loopback_base_url(&url) && !loopback_base_url(&inferred) => {
            Some(inferred)
        }
        (Some(url), _) => Some(url),
        (None, inferred) => inferred,
    }
}

#[derive(Debug, Deserialize)]
struct PairSshRequest {
    host: String,
    #[serde(default = "default_ssh_port")]
    port: u16,
    username: String,
    #[serde(default)]
    password: String,
    #[serde(default)]
    private_key: String,
    fingerprint: String,
    #[serde(default)]
    name: Option<String>,
    #[serde(default)]
    hub_url: Option<String>,
}

fn valid_ssh_username(username: &str) -> bool {
    !username.is_empty()
        && username.len() <= 64
        && username
            .chars()
            .all(|c| !c.is_control() && !c.is_whitespace())
}

async fn pair_ssh_machine(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Json(req): Json<PairSshRequest>,
) -> Response {
    if !user.is_owner {
        return forbidden();
    }
    let host = req.host.trim();
    let username = req.username.trim();
    if !valid_ssh_host(host) || req.port == 0 || !valid_ssh_username(username) {
        return bad_request("invalid ssh address");
    }
    if req.password.is_empty() && req.private_key.trim().is_empty() {
        return bad_request("password or private key is required");
    }
    if !req.fingerprint.starts_with("SHA256:") {
        return bad_request("probe the machine before pairing");
    }
    if let Some(name) = req.name.as_deref() {
        if name.chars().count() > MAX_NODE_NAME_LEN || name.chars().any(|c| c.is_control()) {
            return bad_request("invalid name");
        }
    }

    let prepared = match tokio::time::timeout(
        std::time::Duration::from_secs(8 * 60),
        crate::ssh_provision::prepare_machine(crate::ssh_provision::SshMachineAuth {
            host,
            port: req.port,
            user: username,
            password: &req.password,
            key_pem: &req.private_key,
            fingerprint: req.fingerprint.trim(),
        }),
    )
    .await
    {
        Ok(Ok(prepared)) => prepared,
        Ok(Err(e)) => return bad_gateway(format!("machine setup failed: {e}")),
        Err(_) => return bad_gateway("machine setup timed out"),
    };

    let _ = state
        .db
        .audit(
            Some(user.id),
            "federation.provision_ssh",
            &serde_json::json!({
                "node_id": prepared.info.node_id,
                "host": host,
                "port": req.port,
            }),
            None,
        )
        .await;

    let hub_url = ssh_pair_hub_url(&state, req.hub_url.as_deref(), host, req.port);
    let node_id = prepared.info.node_id.clone();
    let transport_base_url = prepared.base_url.clone();
    let response = pair_node_with(
        state.clone(),
        &user,
        PairNodeRequest {
            url: prepared.base_url,
            code: prepared.pairing_code,
            name: req.name,
            hub_url,
        },
    )
    .await;
    if response.status() == StatusCode::CREATED {
        state
            .ssh_transports
            .insert(node_id, transport_base_url, prepared.transport);
    }
    response
}

#[derive(Debug, Serialize)]
struct TunnelLogEntryOut {
    at: String,
    message: String,
}

async fn node_tunnel_log(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
) -> Response {
    if !user.is_owner {
        return forbidden();
    }
    if state
        .db
        .get_federation_node(&id)
        .await
        .ok()
        .flatten()
        .is_none()
    {
        return not_found();
    }
    Json(
        state
            .tunnels
            .events(&id)
            .await
            .into_iter()
            .map(|event| TunnelLogEntryOut {
                at: event.at,
                message: event.message,
            })
            .collect::<Vec<_>>(),
    )
    .into_response()
}

async fn repair_node(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
) -> Response {
    if !user.is_owner {
        return forbidden();
    }
    let Some(node) = state.db.get_federation_node(&id).await.ok().flatten() else {
        return not_found();
    };
    if state.tunnels.is_connected(&id).await {
        state
            .tunnels
            .record(&id, "repair found the outbound tunnel connected")
            .await;
        return Json(serde_json::json!({"ok": true, "message": "outbound connection is active"}))
            .into_response();
    }
    if probe_node(state.clone(), node.clone()).await {
        state
            .tunnels
            .record(&id, "repair probe succeeded over the direct address")
            .await;
        return Json(serde_json::json!({"ok": true, "message": "machine answered"}))
            .into_response();
    }
    state
        .tunnels
        .record(
            &id,
            "repair probe failed; check machine sharing on the paired computer",
        )
        .await;
    bad_gateway("machine is unreachable; check machine sharing on the paired computer")
}

async fn update_node(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
) -> Response {
    if !user.is_owner {
        return forbidden();
    }
    let Some(node) = state.db.get_federation_node(&id).await.ok().flatten() else {
        return not_found();
    };
    let Some(client) = NodeClient::for_node(&state, &node) else {
        return bad_gateway("machine has no pairing credential");
    };

    match client.apply_update().await {
        Ok(applied) => {
            let _ = state
                .db
                .audit(
                    Some(user.id),
                    "federation.update_node",
                    &serde_json::json!({
                        "node_id": id,
                        "from": node.version,
                        "to": applied.version,
                    }),
                    None,
                )
                .await;
            state
                .tunnels
                .record(
                    &id,
                    format!("machine is restarting into version {}", applied.version),
                )
                .await;
            Json(serde_json::json!({
                "status": applied.status,
                "version": applied.version,
            }))
            .into_response()
        }
        Err(crate::node_client::NodeCallError::Transport(_)) => {
            bad_gateway("machine did not answer; check whether it restarted")
        }
        Err(crate::node_client::NodeCallError::Remote { kind, message }) => {
            if kind == "404" {
                return (
                    StatusCode::CONFLICT,
                    Json(ApiError::new(
                        "this machine does not support remote updates; update it manually once",
                    )),
                )
                    .into_response();
            }
            let status = match kind.as_str() {
                "not_updatable" | "in_progress" | "no_update" => StatusCode::CONFLICT,
                _ => StatusCode::BAD_GATEWAY,
            };
            (status, Json(ApiError::new(message))).into_response()
        }
    }
}

#[derive(Debug, Deserialize)]
struct RenameNodeRequest {
    name: String,
}

async fn rename_node(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
    Json(req): Json<RenameNodeRequest>,
) -> Response {
    if !user.is_owner {
        return forbidden();
    }
    let name = req.name.trim();
    if name.is_empty()
        || name.chars().count() > MAX_NODE_NAME_LEN
        || name.chars().any(|c| c.is_control())
    {
        return bad_request("invalid name");
    }
    match state.db.rename_federation_node(&id, name).await {
        Ok(Some(node)) => {
            let _ = state
                .db
                .audit(
                    Some(user.id),
                    "federation.rename_node",
                    &serde_json::json!({"node_id": id, "name": name}),
                    None,
                )
                .await;
            let online =
                state.tunnels.is_connected(&node.id).await || last_seen_fresh(&node.last_seen_at);
            let transport = if state.tunnels.is_connected(&node.id).await {
                "outbound"
            } else if online {
                "direct"
            } else {
                "offline"
            };
            Json(NodeOut::from_row(node, online, transport)).into_response()
        }
        Ok(None) => not_found(),
        Err(e) => map_err_internal(e).into_response(),
    }
}

async fn remove_node(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
) -> Response {
    if !user.is_owner {
        return forbidden();
    }
    if let Ok(Some(node)) = state.db.get_federation_node(&id).await {
        if let Some(client) = NodeClient::for_node_short(&state, &node) {
            let _ = client.revoke().await;
        }
        state.tunnels.close_revoked(&id).await;
    }
    match state.db.delete_federation_node(&id).await {
        Ok(true) => {
            state.ssh_transports.remove(&id);
            let _ = state
                .db
                .audit(
                    Some(user.id),
                    "federation.remove_node",
                    &serde_json::json!({"node_id": id}),
                    None,
                )
                .await;
            StatusCode::NO_CONTENT.into_response()
        }
        Ok(false) => not_found(),
        Err(e) => map_err_internal(e).into_response(),
    }
}
