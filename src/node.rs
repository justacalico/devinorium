//! Wire protocol between a hub and a paired satellite node.
//!
//! A satellite is a stateless agent runner: it has no database, no accounts
//! and no UI. The hub pairs with it once (URL + pairing code), receives a
//! node token, and from then on talks to it over the small `/api/node/*`
//! surface defined here: provider runs, file and git operations, terminals
//! and clones.
//!
//! These types are the contract both sides share. Anything that crosses
//! the wire lives in this module so hub and satellite cannot drift apart.

use std::collections::HashMap;
use std::path::PathBuf;

use serde::{Deserialize, Serialize};

use crate::mcp::McpServerConfig;
use crate::providers::{AskRequest, MessagePart, PermissionRequest, UsageSnapshot};

/// Prefix every node endpoint lives under.
pub const NODE_API_PREFIX: &str = "/api/node";

/// UDP port satellites answer active LAN discovery probes on.
pub const DISCOVERY_PORT: u16 = 47878;

/// Active LAN discovery probe. The nonce is signed by the satellite so a
/// hub can readdress a machine only when it proves possession of the
/// private identity key paired earlier.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DiscoveryProbe {
    pub protocol: String,
    pub nonce: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DiscoveryResponse {
    pub protocol: String,
    pub satellite: bool,
    pub node_id: String,
    pub name: String,
    pub version: String,
    pub port: u16,
    pub identity_key: String,
    pub signature: String,
}

pub const DISCOVERY_PROTOCOL: &str = "devinorium-discovery-v1";

pub fn discovery_signature_message(nonce: &str, node_id: &str, port: u16) -> String {
    format!("devinorium-discovery-v1:{nonce}:{node_id}:{port}")
}

pub fn pairing_signature_message(nonce: &str) -> String {
    format!("devinorium-pair-v1:{nonce}")
}

pub fn info_signature_message(nonce: &str) -> String {
    format!("devinorium-info-v1:{nonce}")
}

fn version_parts(version: &str) -> Option<(u64, u64)> {
    let core = version
        .trim()
        .trim_start_matches('v')
        .split(['-', '+'])
        .next()?;
    let mut parts = core.split('.');
    let major = parts.next()?.parse().ok()?;
    let minor = parts.next()?.parse().ok()?;
    Some((major, minor))
}

/// Whether two application versions are expected to share the node wire
/// protocol. During 0.x releases minor versions may change the protocol;
/// after 1.0 the major version is the compatibility boundary.
pub fn versions_compatible(hub: &str, node: &str) -> bool {
    let Some((hub_major, hub_minor)) = version_parts(hub) else {
        return false;
    };
    let Some((node_major, node_minor)) = version_parts(node) else {
        return false;
    };
    if hub_major == 0 || node_major == 0 {
        hub_major == node_major && hub_minor == node_minor
    } else {
        hub_major == node_major
    }
}

/// `GET /api/node/info` response. Unauthenticated: it only exposes the
/// node's display name, id and version, which a hub needs anyway to decide
/// it is talking to a satellite before sending the pairing code.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct NodeInfo {
    pub satellite: bool,
    pub node_id: String,
    pub name: String,
    pub version: String,
    #[serde(default)]
    pub identity_key: String,
    #[serde(default)]
    pub signature: String,
    #[serde(default)]
    pub os: String,
    #[serde(default)]
    pub arch: String,
    #[serde(default)]
    pub incus: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub incus_version: Option<String>,
}

/// `POST /api/node/pair` request. `code` is the code the satellite printed
/// at startup; `name` lets the hub suggest nothing - the satellite keeps
/// its own configured name.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PairRequest {
    pub code: String,
    #[serde(default)]
    pub nonce: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub hub_port: Option<u16>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub hub_url: Option<String>,
}

/// `POST /api/node/pair` response. `token` is the bearer credential the hub
/// sends on every subsequent node call; it never appears in responses
/// again.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PairResponse {
    pub node_id: String,
    pub name: String,
    pub version: String,
    pub token: String,
    #[serde(default)]
    pub identity_key: String,
    #[serde(default)]
    pub signature: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct NodeUpdateResponse {
    pub status: String,
    pub version: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct WireEnvironment {
    pub name: String,
    pub value: String,
}

/// Fully-resolved provider instance launch configuration. `id` remains the
/// instance id; `driver` selects the compile-time implementation. Missing
/// optional fields are tolerated so older paired nodes can still decode the
/// original three-field document.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct WireProvider {
    pub id: String,
    pub command: String,
    pub default_model: String,
    #[serde(default)]
    pub driver: String,
    #[serde(default)]
    pub command_args: Vec<String>,
    #[serde(default)]
    pub command_args_present: bool,
    #[serde(default)]
    pub environment: Vec<WireEnvironment>,
    #[serde(default)]
    pub custom_models: Vec<crate::providers::ModelInfo>,
    #[serde(default)]
    pub display_name: String,
}

pub fn wire_provider(launch: &crate::providers::ProviderLaunch) -> WireProvider {
    WireProvider {
        id: launch.instance_id.clone(),
        command: launch.command_path.clone(),
        default_model: launch.default_model.clone(),
        driver: launch.driver.clone(),
        command_args: launch.command_args.clone(),
        command_args_present: true,
        environment: launch
            .env
            .iter()
            .map(|(name, value)| WireEnvironment {
                name: name.clone(),
                value: value.clone(),
            })
            .collect(),
        custom_models: launch.custom_models.clone(),
        display_name: launch.display_name.clone(),
    }
}

impl WireProvider {
    pub fn launch(&self) -> crate::providers::ProviderLaunch {
        let driver = if self.driver.is_empty() {
            crate::providers::drivers::driver_for_legacy_instance(&self.id)
                .unwrap_or(crate::providers::drivers::DRIVER_ACP)
                .to_string()
        } else {
            self.driver.clone()
        };
        let command_args = if self.command_args_present || !self.command_args.is_empty() {
            self.command_args.clone()
        } else {
            crate::providers::drivers::default_command_args(&driver)
        };
        crate::providers::ProviderLaunch {
            instance_id: self.id.clone(),
            driver: driver.clone(),
            display_name: if self.display_name.is_empty() {
                crate::providers::drivers::driver_name(&driver)
                    .unwrap_or("Provider")
                    .to_string()
            } else {
                self.display_name.clone()
            },
            command_path: self.command.clone(),
            command_args,
            env: self
                .environment
                .iter()
                .map(|e| (e.name.clone(), e.value.clone()))
                .collect(),
            custom_models: self.custom_models.clone(),
            default_model: self.default_model.clone(),
        }
    }
}

/// Attachment bytes are base64 on the wire; the provider-facing
/// `Attachment` type skips serialization of `data` for DB use.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct WireAttachment {
    pub filename: String,
    pub mime: String,
    pub data_b64: String,
}

/// The serializable subset of [`crate::providers::SendOptions`]. Callbacks
/// are re-attached on each side rather than serialized.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct WireSendOptions {
    pub model: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub reasoning_effort: Option<String>,
    pub working_dir: PathBuf,
    pub permission_mode: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub permissions: Option<String>,
    #[serde(default)]
    pub attachments: Vec<WireAttachment>,
    pub interaction_mode: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub max_output_tokens: Option<u64>,
    #[serde(default)]
    pub mcp_servers: Vec<McpServerConfig>,
    /// When true the satellite expands a leading `/skill` prompt against
    /// its own filesystem before invoking the provider (mirroring what the
    /// hub does locally for non-Devin providers).
    #[serde(default)]
    pub expand_skills: bool,
    /// When true the satellite applies its user-scope plugin features:
    /// `.mcp.json` servers merge into the run and `hooks.json` commands
    /// fire. Set only for owner-initiated runs, matching the hub's local
    /// gate on plugin MCP servers and hooks.
    #[serde(default)]
    pub owner_plugins: bool,
    #[serde(default)]
    pub computer_use_enabled: bool,
    #[serde(default = "default_wire_isolation")]
    pub isolation: String,
    #[serde(default)]
    pub thread_id: String,
}

fn default_wire_isolation() -> String {
    "host".into()
}

/// `POST /api/node/run` request. `session_id` present means "continue the
/// conversation" (Provider::send); absent means "new conversation"
/// (Provider::start).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RunRequest {
    /// Hub-generated id used by `/api/node/runs/:id/cancel`.
    pub run_id: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub session_id: Option<String>,
    pub prompt: String,
    pub provider: WireProvider,
    pub options: WireSendOptions,
}

/// Final result of a provider turn, carried by the `done` event.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RunOutcome {
    /// Set when the provider created (or re-keyed) a session this turn.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub session_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub title: Option<String>,
    pub reply: String,
    pub thinking: String,
    pub parts: Vec<MessagePart>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub usage: Option<UsageSnapshot>,
}

/// Events the satellite streams back during a run, as SSE `event:` names
/// with this enum serialized as the `data:` payload.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum NodeEvent {
    /// The provider session id, emitted as soon as it is known.
    Session { session_id: String },
    /// A streamed message part. `update` marks a tool-call refresh.
    Part { part: MessagePart, update: bool },
    /// The provider wants a permission decision. The hub answers through
    /// `POST /api/node/callback` with the matching `request_id`.
    Permission {
        request_id: String,
        request: PermissionRequest,
    },
    /// A form-based ask request; answered through the same callback route.
    Ask {
        request_id: String,
        request: AskRequest,
    },
    /// The agent's orchestration MCP adapter asks the hub to invoke one
    /// scoped tool. The hub answers through the orchestration callback
    /// endpoint; carrying this on the run stream avoids requiring the
    /// satellite to reach the hub's HTTP listener directly.
    Orchestration {
        request_id: String,
        token: String,
        tool: String,
        arguments: serde_json::Value,
    },
    /// The turn finished successfully.
    Done { outcome: Box<RunOutcome> },
    /// The turn failed; the stream ends after this event.
    Error { message: String },
}

/// How the hub answers a pending permission or ask request.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum CallbackOutcome {
    Permission {
        option_id: String,
    },
    PermissionCancel,
    Ask {
        answers: HashMap<String, serde_json::Value>,
    },
    AskCancel,
}

/// `POST /api/node/callback` request.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CallbackRequest {
    pub request_id: String,
    pub outcome: CallbackOutcome,
}

/// Hub answer to one orchestration request emitted on the run stream.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct OrchestrationNodeCallback {
    pub request_id: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub result: Option<serde_json::Value>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub error: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub status: Option<u16>,
}

/// `POST /api/node/provider/models` / `health` request.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ProviderOpRequest {
    #[serde(flatten)]
    pub provider: WireProvider,
}

/// `POST /api/node/files/stat` request. `root` scopes relative paths;
/// absolute entries ignore it.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct StatRequest {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub root: Option<String>,
    pub paths: Vec<String>,
}

/// One stat result. `canonical` is the resolved absolute path when the
/// entry exists.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct StatOut {
    pub exists: bool,
    pub is_dir: bool,
    pub is_symlink: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub canonical: Option<String>,
    #[serde(default)]
    pub size: u64,
    /// Total bytes on the filesystem containing the entry, when the host can
    /// measure them. Satellites use this for disk-pressure cleanup.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub filesystem_total: Option<u64>,
    /// Bytes available to an unprivileged process on that filesystem.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub filesystem_available: Option<u64>,
    /// Host-local filesystem identifier used to group paths on one volume.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub filesystem_id: Option<u64>,
    /// Unix mtime seconds, when the entry exists.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub modified: Option<i64>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct StatResponse {
    /// Keyed by the requested path string.
    pub results: HashMap<String, StatOut>,
}

/// Error body every node endpoint returns. `kind` lets the hub map git
/// errors back onto [`crate::git::GitError`] without string matching.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct NodeError {
    pub kind: String,
    pub message: String,
}

impl NodeError {
    pub fn new(kind: &str, message: impl Into<String>) -> Self {
        Self {
            kind: kind.to_string(),
            message: message.into(),
        }
    }
}

/// `POST /api/node/terminal/sessions` request.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CreateNodeTerminal {
    pub cwd: PathBuf,
    #[serde(default)]
    pub thread_id: String,
    #[serde(default = "default_wire_isolation")]
    pub isolation: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct EnsureWorkspaceRequest {
    pub thread_id: String,
    pub host_path: PathBuf,
    pub provider_id: String,
    pub provider_bin: PathBuf,
    pub orch_connect_port: u16,
    pub orchestration_path: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct WorkspaceLimitsRequest {
    pub thread_id: String,
    pub cpu: u64,
    pub memory: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct WorkspacePrepareResponse {
    pub incus: bool,
    #[serde(default)]
    pub version: String,
    #[serde(default)]
    pub os: String,
    #[serde(default)]
    pub arch: String,
}

/// `POST /api/node/clone` request/response.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CloneNodeRequest {
    pub url: String,
    #[serde(default)]
    pub reuse_existing: bool,
    #[serde(default)]
    pub auth_header: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CloneNodeResponse {
    pub path: String,
}

/// `POST /api/node/skills/list` request.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SkillListRequest {
    pub working_dir: PathBuf,
}

/// Generate the primary six digit pairing code. It is a convenience
/// credential for people and computer-use agents; satellites cap numeric
/// wrong attempts globally so the small code space cannot be sprayed.
pub fn generate_numeric_pairing_code() -> String {
    use rand::Rng;
    format!("{:06}", rand::thread_rng().gen_range(0..1_000_000))
}

/// Generate a persistent Ed25519 machine identity keypair. Returns the
/// PKCS#8 private key and public key, both lowercase hex.
pub fn generate_identity_keypair() -> Option<(String, String)> {
    let rng = ring::rand::SystemRandom::new();
    let pkcs8 = ring::signature::Ed25519KeyPair::generate_pkcs8(&rng).ok()?;
    let key = ring::signature::Ed25519KeyPair::from_pkcs8(pkcs8.as_ref()).ok()?;
    Some((
        hex::encode(pkcs8.as_ref()),
        hex::encode(ring::signature::KeyPair::public_key(&key).as_ref()),
    ))
}

/// Sign a pairing or discovery message with a hex-encoded PKCS#8 private key.
pub fn sign_identity_message(pkcs8_hex: &str, message: &str) -> Option<String> {
    let bytes = hex::decode(pkcs8_hex).ok()?;
    let key = ring::signature::Ed25519KeyPair::from_pkcs8(&bytes).ok()?;
    Some(hex::encode(key.sign(message.as_bytes()).as_ref()))
}

/// Verify an identity signature against a hex-encoded Ed25519 public key.
pub fn verify_identity_signature(public_key_hex: &str, message: &str, signature_hex: &str) -> bool {
    let Ok(public) = hex::decode(public_key_hex) else {
        return false;
    };
    let Ok(signature) = hex::decode(signature_hex) else {
        return false;
    };
    ring::signature::UnparsedPublicKey::new(&ring::signature::ED25519, public)
        .verify(message.as_bytes(), &signature)
        .is_ok()
}

/// Pairing code alphabet: unambiguous characters only (no 0/O, 1/I/L).
const CODE_ALPHABET: &[u8] = b"ABCDEFGHJKMNPQRSTUVWXYZ23456789";

/// Generate a `XXXX-XXXX-XXXX` pairing code (~60 bits of entropy).
pub fn generate_pairing_code() -> String {
    use rand::Rng;
    let mut rng = rand::thread_rng();
    let mut out = String::with_capacity(14);
    for i in 0..12 {
        if i > 0 && i % 4 == 0 {
            out.push('-');
        }
        out.push(CODE_ALPHABET[rng.gen_range(0..CODE_ALPHABET.len())] as char);
    }
    out
}

/// Normalize a typed pairing code (uppercase, strip separators/spaces) for
/// comparison.
pub fn normalize_pairing_code(raw: &str) -> String {
    raw.chars()
        .filter(|c| c.is_ascii_alphanumeric())
        .map(|c| c.to_ascii_uppercase())
        .collect()
}

/// Whether a typed code matches the issued one. Constant-time on the
/// normalized forms.
pub fn pairing_code_matches(issued: &str, typed: &str) -> bool {
    let a = normalize_pairing_code(issued);
    let b = normalize_pairing_code(typed);
    !b.is_empty() && constant_time_eq::constant_time_eq(a.as_bytes(), b.as_bytes())
}

/// SHA-256 hex of a node token. Satellites store hashes, never the token.
pub fn hash_node_token(token: &str) -> String {
    use sha2::{Digest, Sha256};
    hex::encode(Sha256::digest(token.as_bytes()))
}

/// A fresh node token: 64 hex characters from two UUIDs.
pub fn generate_node_token() -> String {
    format!(
        "{}{}",
        uuid::Uuid::new_v4().simple(),
        uuid::Uuid::new_v4().simple()
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pairing_code_format_and_match() {
        let code = generate_pairing_code();
        assert_eq!(code.len(), 14);
        assert_eq!(code.chars().filter(|c| *c == '-').count(), 2);
        assert!(pairing_code_matches(&code, &code));
        // Separators and case are normalized away for the user.
        let typed = code.to_lowercase().replace('-', " ");
        assert!(pairing_code_matches(&code, &typed));
        assert!(!pairing_code_matches(&code, "AAAA-AAAA-AAAA"));
        assert!(!pairing_code_matches(&code, ""));
    }

    #[test]
    fn numeric_pairing_code_format() {
        let code = generate_numeric_pairing_code();
        assert_eq!(code.len(), 6);
        assert!(code.chars().all(|c| c.is_ascii_digit()));
        assert!(pairing_code_matches(&code, &code));
    }

    #[test]
    fn identity_signatures_verify() {
        let (private, public) = generate_identity_keypair().unwrap();
        let message = pairing_signature_message("nonce");
        let signature = sign_identity_message(&private, &message).unwrap();
        assert!(verify_identity_signature(&public, &message, &signature));
        assert!(!verify_identity_signature(&public, "other", &signature));
        assert!(!verify_identity_signature(&public, &message, "00"));
    }

    #[test]
    fn versions_compatible_follows_the_protocol_boundary() {
        assert!(versions_compatible("0.136.0", "0.136.1"));
        assert!(versions_compatible("0.136.0+dirty", "v0.136.2"));
        assert!(!versions_compatible("0.136.0", "0.135.9"));
        assert!(versions_compatible("1.2.0", "1.9.0"));
        assert!(!versions_compatible("1.2.0", "2.0.0"));
        assert!(!versions_compatible("dev", "1.2.0"));
    }

    #[test]
    fn token_hash_is_stable() {
        let t = generate_node_token();
        assert_eq!(t.len(), 64);
        assert_eq!(hash_node_token(&t), hash_node_token(&t));
        assert_ne!(hash_node_token(&t), hash_node_token("other"));
    }

    #[test]
    fn wire_options_from_an_older_hub_disable_computer_use() {
        let options: WireSendOptions = serde_json::from_str(
            r#"{"model":"","working_dir":"/tmp","permission_mode":"normal","interaction_mode":"code"}"#,
        )
        .unwrap();
        assert!(!options.computer_use_enabled);
        assert_eq!(options.isolation, "host");
        assert!(options.thread_id.is_empty());
    }

    #[test]
    fn wire_provider_roundtrips_full_instance_config() {
        let provider = WireProvider {
            id: "my-agent".into(),
            command: "agent".into(),
            default_model: "m1".into(),
            driver: "acp".into(),
            command_args: vec!["--acp".into(), "two words".into()],
            command_args_present: true,
            environment: vec![WireEnvironment {
                name: "AGENT_HOME".into(),
                value: "/tmp/agent home".into(),
            }],
            custom_models: vec![crate::providers::ModelInfo {
                id: "m1".into(),
                label: "M1".into(),
                ..crate::providers::ModelInfo::default()
            }],
            display_name: "My Agent".into(),
        };
        let json = serde_json::to_string(&provider).unwrap();
        let back: WireProvider = serde_json::from_str(&json).unwrap();
        let launch = back.launch();
        assert_eq!(launch.instance_id, "my-agent");
        assert_eq!(launch.driver, "acp");
        assert_eq!(launch.command_args, vec!["--acp", "two words"]);
        assert_eq!(
            launch.env,
            vec![("AGENT_HOME".into(), "/tmp/agent home".into())]
        );
        assert_eq!(launch.custom_models[0].id, "m1");
    }

    #[test]
    fn wire_provider_preserves_an_explicit_empty_argument_list() {
        let provider: WireProvider = serde_json::from_str(
            r#"{"id":"devin-cli","command":"devin","default_model":"swe","driver":"devin","command_args":[],"command_args_present":true}"#,
        )
        .unwrap();
        assert!(provider.launch().command_args.is_empty());
    }

    #[test]
    fn legacy_wire_provider_recovers_builtin_launch_args() {
        let provider: WireProvider =
            serde_json::from_str(r#"{"id":"devin-cli","command":"devin","default_model":"swe"}"#)
                .unwrap();
        let launch = provider.launch();
        assert_eq!(launch.driver, "devin");
        assert_eq!(launch.command_args, vec!["acp"]);
    }

    #[test]
    fn node_event_roundtrip() {
        let ev = NodeEvent::Permission {
            request_id: "r1".into(),
            request: PermissionRequest {
                request_id: "r1".into(),
                scope: "exec".into(),
                title: "run ls".into(),
                input: Some("ls".into()),
                options: vec![],
            },
        };
        let json = serde_json::to_string(&ev).unwrap();
        let back: NodeEvent = serde_json::from_str(&json).unwrap();
        match back {
            NodeEvent::Permission { request_id, .. } => assert_eq!(request_id, "r1"),
            _ => panic!("wrong variant"),
        }
    }
}
