//! AI provider abstraction.
//!
//! Devinorium talks to AI backends through a single [`Provider`] trait. The
//! built-in drivers drive CLIs through the Agent Client Protocol ([`acp`]) or
//! Codex's app-server protocol. Users configure runtime instances of those
//! drivers; custom ACP agents use the generic driver without another
//! compile-time provider identity.
//!
//! Adding a new driver means implementing [`Provider`] (or adding an
//! [`acp::AgentKind`] variant when the agent speaks ACP), registering its
//! metadata in [`drivers`], and teaching [`build_launch_provider`] how to
//! construct it.

pub mod acp;
pub mod ask;
pub mod codex;
pub mod drivers;
pub mod instances;
pub mod parts;
pub mod remote;
pub mod status;
pub mod version;

pub use ask::{AskCallback, AskOption, AskOutcome, AskQuestion, AskRequest, AskResponse};
pub use parts::{
    append_output_tail, bound_tool_output_part, bounded_output, collect_text, collect_thinking,
    output_append_delta, output_tail, strip_plan_markup_from_parts, MessagePart, PartCallback,
    PartEvent, TOOL_OUTPUT_TAIL_BYTES,
};
pub use remote::RemoteProvider;
pub use status::{ProviderStatus, ProviderStatusCache};
pub use version::ProviderVersion;

use std::future::Future;
use std::path::PathBuf;
use std::pin::Pin;
use std::sync::Arc;

use async_trait::async_trait;
use serde::{Deserialize, Serialize};

/// A single attachment on a user message.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Attachment {
    /// Original filename, e.g. "screenshot.png".
    pub filename: String,
    /// MIME type, e.g. "image/png".
    pub mime: String,
    /// Raw bytes of the attachment.
    #[serde(skip)]
    pub data: Vec<u8>,
}

/// A single option presented for an interactive permission request.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PermissionOption {
    pub id: String,
    pub kind: String,
    pub label: Option<String>,
}

/// An interactive permission request that the provider wants the user to
/// decide on (allow/skip/etc.).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PermissionRequest {
    pub request_id: String,
    pub scope: String,
    pub title: String,
    pub input: Option<String>,
    pub options: Vec<PermissionOption>,
}

/// The user's decision for a permission request.
#[derive(Debug, Clone)]
pub enum PermissionOutcome {
    Allow { option_id: String },
    Cancel,
}

/// Callback the API layer supplies to the provider so permission requests
/// can be forwarded to the client (e.g. over SSE) and awaited.
pub type PermissionCallback = Arc<
    dyn Fn(PermissionRequest) -> Pin<Box<dyn Future<Output = PermissionOutcome> + Send>>
        + Send
        + Sync,
>;

/// Callback the API layer supplies so the provider can report a session id
/// as soon as a session is created, before the prompt completes.
pub type SessionCallback =
    Arc<dyn Fn(String) -> Pin<Box<dyn Future<Output = ()> + Send>> + Send + Sync>;

/// A single file diff streamed from the agent via `ToolCallContent::Diff`.
/// `old_text` is `None` for newly created files.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct FileDiff {
    pub path: String,
    pub old_text: Option<String>,
    pub new_text: String,
}

/// A tool call streamed from the agent, rendered separately from the reply.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct ToolCallEvent {
    pub id: String,
    pub title: String,
    pub kind: String,
    pub status: String,
    pub command: Option<String>,
    pub output: Option<String>,
    /// Incremental command output. When present, clients append this to the
    /// existing output instead of replacing it; keeping the delta out of
    /// `output` avoids re-sending the whole terminal buffer for every chunk.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub output_delta: Option<String>,
    /// Whether `output` is the bounded tail of a larger command result.
    #[serde(default)]
    pub output_truncated: bool,
    pub output_preview: Option<String>,
    pub changed_files: Vec<String>,
    /// Per-file diffs extracted from `ToolCallContent::Diff` updates. Later
    /// updates for the same path replace earlier ones so the UI always shows
    /// the most recent version of the file content.
    #[serde(default)]
    pub diffs: Vec<FileDiff>,
}

/// Options shared by [`Provider::start`] and [`Provider::send`].
#[derive(Clone)]
pub struct SendOptions {
    // Manual Debug impl below.
    /// The model to use (ignored when resuming an existing session).
    pub model: String,
    /// The reasoning effort the model should run at, when the model exposes
    /// multiple levels. `None` or empty lets the provider use its default.
    pub reasoning_effort: Option<String>,
    /// Working directory the provider should operate in.
    pub working_dir: PathBuf,
    /// Permission mode: "normal", "accept-edits", "smart", "bypass".
    pub permission_mode: String,
    /// Optional comma/newline-separated list of permission scopes allowed
    /// for this thread (e.g. "Exec(curl), Fetch(**)").
    pub permissions: Option<String>,
    /// Attachments to include with the message.
    pub attachments: Vec<Attachment>,
    /// Optional callback that handles interactive permission requests.
    pub permission_callback: Option<PermissionCallback>,
    /// Optional callback that handles form-based ask requests.
    pub ask_callback: Option<AskCallback>,
    /// Optional callback for each ordered message part.
    pub part_callback: Option<PartCallback>,
    /// Optional callback fired as soon as the provider has a session id.
    pub session_callback: Option<SessionCallback>,
    /// Provider interaction mode: "code", "plan", "ask".
    pub interaction_mode: String,
    /// Cancellation flag. When set to true the provider should cancel the
    /// in-flight prompt gracefully (e.g. via ACP `$/cancelRequest`) so the
    /// agent session preserves its context for subsequent messages.
    pub cancel_signal: Option<Arc<std::sync::atomic::AtomicBool>>,
    /// Per-turn output token cap. `None` lets the model use its own default.
    /// Providers apply it only when they expose a matching config option;
    /// otherwise it is carried for display only.
    pub max_output_tokens: Option<u64>,
    /// The user's MCP server list. Each provider maps it onto its own
    /// mechanism: ACP agents get the enabled subset through `session/new` /
    /// `session/load`, while Devin and Codex get the full list merged into
    /// their config files so `disabled` flags round-trip.
    pub mcp_servers: Vec<crate::mcp::McpServerConfig>,
    /// Feed token for the live agent-browser view. Only remote providers
    /// use it: the satellite points the builtin browser server at its own
    /// ingest endpoint with this credential. Local runs carry the same
    /// token in the MCP env instead.
    pub browser_feed_token: Option<String>,
}

impl std::fmt::Debug for SendOptions {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("SendOptions")
            .field("model", &self.model)
            .field("reasoning_effort", &self.reasoning_effort)
            .field("working_dir", &self.working_dir)
            .field("permission_mode", &self.permission_mode)
            .field("permissions", &self.permissions)
            .field("attachments", &self.attachments.len())
            .field("permission_callback", &self.permission_callback.is_some())
            .field("ask_callback", &self.ask_callback.is_some())
            .field("part_callback", &self.part_callback.is_some())
            .field("session_callback", &self.session_callback.is_some())
            .field("interaction_mode", &self.interaction_mode)
            .field("mcp_servers", &self.mcp_servers.len())
            .finish()
    }
}

/// Request to start a brand-new conversation.
#[derive(Debug, Clone)]
pub struct StartRequest {
    pub prompt: String,
    pub options: SendOptions,
}

/// Token and cost usage reported by a provider.
///
/// Most agents report cumulative session totals and the per-turn delta is
/// computed against the previous snapshot when the turn is recorded. Agents
/// that only report turn-scoped counters set `per_turn`, in which case the
/// values are recorded directly.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct UsageSnapshot {
    pub input_tokens: u64,
    pub output_tokens: u64,
    /// Reasoning/thinking tokens; a subset of `output_tokens`.
    pub thought_tokens: u64,
    pub cached_read_tokens: u64,
    pub cached_write_tokens: u64,
    pub total_tokens: u64,
    /// Cost matching the token counters, when the agent reports it.
    pub cost_amount: Option<f64>,
    /// ISO 4217 currency code for `cost_amount`.
    pub cost_currency: Option<String>,
    #[serde(default)]
    pub per_turn: bool,
}

/// Response from starting a conversation.
#[derive(Debug, Clone, Serialize)]
pub struct StartResponse {
    /// Provider-specific session id used to continue the conversation.
    pub session_id: String,
    /// The assistant's reply text.
    pub reply: String,
    /// The assistant's internal reasoning / thinking, if any.
    pub thinking: String,
    /// The ordered parts that make up the reply.
    pub parts: Vec<MessagePart>,
    /// A suggested title for the thread (e.g. derived from the first prompt).
    pub title: String,
    /// Usage snapshot after the first turn, if reported.
    pub usage: Option<UsageSnapshot>,
}

/// Request to continue an existing conversation.
#[derive(Debug, Clone)]
pub struct SendRequest {
    /// The session id returned by [`Provider::start`].
    pub session_id: String,
    pub prompt: String,
    pub options: SendOptions,
}

/// Response from continuing a conversation.
#[derive(Debug, Clone, Serialize)]
pub struct SendResponse {
    pub reply: String,
    pub thinking: String,
    pub parts: Vec<MessagePart>,
    /// Usage snapshot after this turn, if reported.
    pub usage: Option<UsageSnapshot>,
}

/// Metadata about a provider the backend knows.
#[derive(Debug, Clone, Serialize)]
pub struct ProviderInfo {
    pub id: &'static str,
    pub name: &'static str,
}

/// Metadata about a model the provider offers.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct ModelInfo {
    #[serde(default)]
    pub id: String,
    #[serde(default)]
    pub label: String,
    #[serde(default)]
    pub cost_tier: String,
    #[serde(default)]
    pub family: String,
    #[serde(default)]
    pub cost_summary: String,
    #[serde(default)]
    pub max_context_tokens: u64,
    #[serde(default)]
    pub max_output_tokens: u64,
    #[serde(default)]
    pub is_new: bool,
    #[serde(default)]
    pub is_beta: bool,
    /// The reasoning effort the provider suggests when the user has not
    /// picked one. `None` means the model does not expose reasoning levels.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub default_reasoning_effort: Option<String>,
    /// The reasoning effort levels this model supports, in the provider's
    /// preferred order. Empty means the model does not expose a picker.
    #[serde(default)]
    pub supported_reasoning_efforts: Vec<String>,
}

/// The trait every AI backend implements.
#[async_trait]
pub trait Provider: Send + Sync {
    /// Stable provider id, e.g. "devin-cli".
    fn id(&self) -> &str;

    /// Human-readable name.
    fn name(&self) -> &str;

    /// List the models this provider can serve.
    async fn list_models(&self) -> anyhow::Result<Vec<ModelInfo>>;

    /// Start a new conversation and return the session id + first reply.
    async fn start(&self, req: StartRequest) -> anyhow::Result<StartResponse>;

    /// Continue an existing conversation by session id.
    async fn send(&self, req: SendRequest) -> anyhow::Result<SendResponse>;

    /// Verify the provider is reachable without running a prompt.
    /// For the Devin CLI this opens an ACP session, sends `Initialize`,
    /// and immediately closes.
    async fn health_check(&self) -> anyhow::Result<()>;

    /// Best-effort version info for the provider's backing binary: the
    /// installed version and the latest published version, when the
    /// provider can report them. The default implementation reports
    /// nothing; providers that can check for updates override it.
    async fn version_info(&self) -> ProviderVersion {
        ProviderVersion::default()
    }
}

/// Prepend a mode instruction to the prompt so the agent behaves according to
/// the selected composer mode (plan/ask/code). Providers that cannot set the
/// mode natively rely on this; the markup conventions are devinorium's own.
pub(crate) fn apply_interaction_mode_prefix(prompt: String, mode: &str) -> String {
    match mode.trim().to_lowercase().as_str() {
        "plan" => format!(
            "You are in Plan mode. First produce a concise, decision-complete \
plan and do not run tools, edit files, or execute commands until the user \
confirms. Wrap the final plan in a `<proposed_plan>` block with \
`<step status=\"pending\">...</step>` children. At most one step may be \
`in_progress`.\n\n{prompt}"
        ),
        "ask" => format!(
            "You are in Ask mode. Answer the user's question directly and do \
not use tools, edit files, or execute commands.\n\n{prompt}"
        ),
        _ => format!(
            "{prompt}\n\nWhen working on a multi-step task, you may track \
progress by emitting `<update_plan explanation=\"...\"><step \
status=\"pending|in_progress|completed\">...</step></update_plan>` blocks. \
Only one step should be `in_progress` at a time."
        ),
    }
}

/// Copy entries a provider child created or replaced inside a mirrored
/// home dir back into the real one.
///
/// The mirror sets everything up as symlinks except the files we rewrite;
/// once the child is done, entries that are still symlinks are shared and
/// need nothing, while real (non-symlink) entries — a sessions dir the real
/// home lacked, an `auth.json` refreshed via write-temp+rename — only exist
/// in the temp copy and would be lost when it drops. `skip` names entries
/// that must never round-trip (our own rewritten config files).
///
/// Async recursion needs the boxed future; `Send` keeps it usable inside
/// the provider's spawned contexts.
pub(crate) fn sync_back_mirrored_dir<'a>(
    fake: &'a std::path::Path,
    real: &'a std::path::Path,
    skip: &'a [&'a str],
) -> std::pin::Pin<Box<dyn std::future::Future<Output = anyhow::Result<()>> + Send + 'a>> {
    Box::pin(async move {
        let mut entries = match tokio::fs::read_dir(fake).await {
            Ok(e) => e,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(()),
            Err(e) => return Err(e.into()),
        };
        while let Some(entry) = entries.next_entry().await? {
            let name = entry.file_name();
            let Some(name_str) = name.to_str() else {
                continue;
            };
            if skip.contains(&name_str) {
                continue;
            }
            // DirEntry::file_type does not follow symlinks, so mirrored
            // entries report as links and shared state is never copied back.
            let ty = entry.file_type().await?;
            if ty.is_symlink() {
                continue;
            }
            let fake_path = entry.path();
            let real_path = real.join(&name);
            if ty.is_dir() {
                let real_is_dir = real_path.is_dir() && !real_path.is_symlink();
                if real_is_dir {
                    // The child created real entries inside a dir we
                    // created in the mirror; recurse to pick them up.
                    sync_back_mirrored_dir(&fake_path, &real_path, &[]).await?;
                } else if real_path.symlink_metadata().is_err() {
                    copy_dir_all(&fake_path, &real_path).await?;
                }
                // A real file where the child wants a dir: skip rather than
                // clobber something we did not create.
            } else {
                tokio::fs::copy(&fake_path, &real_path).await?;
            }
        }
        Ok(())
    })
}

/// Recursive copy used by [`sync_back_mirrored_dir`] for directories the
/// real home does not have yet.
fn copy_dir_all<'a>(
    src: &'a std::path::Path,
    dst: &'a std::path::Path,
) -> std::pin::Pin<Box<dyn std::future::Future<Output = anyhow::Result<()>> + Send + 'a>> {
    Box::pin(async move {
        tokio::fs::create_dir_all(dst).await?;
        let mut entries = tokio::fs::read_dir(src).await?;
        while let Some(entry) = entries.next_entry().await? {
            let ty = entry.file_type().await?;
            let target = dst.join(entry.file_name());
            if ty.is_dir() {
                copy_dir_all(&entry.path(), &target).await?;
            } else if ty.is_file() {
                tokio::fs::copy(entry.path(), &target).await?;
            }
        }
        Ok(())
    })
}

/// Derive a short title from the first non-empty line of a prompt.
pub fn title_from_prompt(prompt: &str) -> String {
    let title = prompt
        .lines()
        .map(str::trim)
        .find(|s| !s.is_empty())
        .unwrap_or_else(|| prompt.trim());
    if title.is_empty() {
        return "New thread".into();
    }
    let mut chars = title.chars();
    let truncated: String = chars.by_ref().take(77).collect();
    if chars.next().is_some() {
        format!("{truncated}...")
    } else {
        truncated
    }
}

/// Fully resolved launch configuration for one provider instance.
#[derive(Debug, Clone)]
pub struct ProviderLaunch {
    pub instance_id: String,
    pub driver: String,
    pub display_name: String,
    pub command_path: String,
    pub command_args: Vec<String>,
    pub env: Vec<(String, String)>,
    pub custom_models: Vec<ModelInfo>,
    pub default_model: String,
}

impl ProviderLaunch {
    pub fn from_instance(instance: &instances::ProviderInstance, default_model: String) -> Self {
        Self {
            instance_id: instance.id.clone(),
            driver: instance.driver.clone(),
            display_name: instance.display_name.clone(),
            command_path: instance.command_path.clone(),
            command_args: instance.command_args.clone(),
            env: instance.process_env(),
            custom_models: instance.custom_models.clone(),
            default_model,
        }
    }
}

/// Configuration passed to [`build_provider`].
#[derive(Debug, Clone)]
pub struct ProviderConfig {
    pub id: String,
    pub command: String,
    pub default_model: String,
}

/// The list of providers known to the registry.
///
/// **When adding a provider, append its entry here.**
pub fn available_providers() -> Vec<ProviderInfo> {
    vec![
        ProviderInfo {
            id: "devin-cli",
            name: "Devin CLI",
        },
        ProviderInfo {
            id: "opencode",
            name: "OpenCode",
        },
        ProviderInfo {
            id: codex::PROVIDER_ID,
            name: "Codex CLI",
        },
        ProviderInfo {
            id: acp::AgentKind::Grok.id(),
            name: "Grok Code",
        },
        ProviderInfo {
            id: acp::AgentKind::Gemini.id(),
            name: "Gemini CLI",
        },
    ]
}

/// The binary a provider defaults to when the user has not configured one.
pub fn default_command(provider_id: &str) -> &'static str {
    match provider_id {
        "opencode" => acp::AgentKind::Opencode.default_command(),
        codex::PROVIDER_ID => "codex",
        "grok" => acp::AgentKind::Grok.default_command(),
        "gemini" => acp::AgentKind::Gemini.default_command(),
        _ => acp::AgentKind::Devin.default_command(),
    }
}

/// Find a registered provider by id.
pub fn provider_name(id: &str) -> Option<&'static str> {
    available_providers()
        .into_iter()
        .find(|p| p.id == id)
        .map(|p| p.name)
}

/// Construct a provider by id.
///
/// **When adding a provider, add one match arm here.**
pub fn build_provider(cfg: ProviderConfig) -> anyhow::Result<Box<dyn Provider>> {
    let launch = instances::legacy_instance(cfg.id.as_str(), cfg.command, cfg.default_model)
        .ok_or_else(|| anyhow::anyhow!("unknown provider: {}", cfg.id))?;
    build_launch_provider(launch)
}

/// Construct a provider from a fully-resolved instance launch document.
pub fn build_launch_provider(launch: ProviderLaunch) -> anyhow::Result<Box<dyn Provider>> {
    if launch.driver == drivers::DRIVER_CODEX {
        return Ok(Box::new(codex::CodexProvider::with_environment(
            launch.command_path,
            launch.default_model,
            launch.command_args,
            launch.env,
            launch.custom_models,
            launch.instance_id,
            launch.display_name,
        )));
    }
    let kind = match launch.driver.as_str() {
        drivers::DRIVER_DEVIN => acp::AgentKind::Devin,
        drivers::DRIVER_OPENCODE => acp::AgentKind::Opencode,
        drivers::DRIVER_GROK => acp::AgentKind::Grok,
        drivers::DRIVER_GEMINI => acp::AgentKind::Gemini,
        drivers::DRIVER_ACP => acp::AgentKind::Generic,
        other => anyhow::bail!("unknown provider driver: {other}"),
    };
    Ok(Box::new(acp::AcpProvider::with_launch(
        kind,
        launch.command_path,
        launch.command_args,
        launch.env,
        launch.custom_models,
        launch.instance_id,
        launch.display_name,
        launch.default_model,
    )))
}

pub async fn build_instance_provider(
    db: &crate::db::Db,
    instance_id: &str,
    default_model: String,
) -> anyhow::Result<Option<Box<dyn Provider>>> {
    let Some(instance) = instances::resolve(db, instance_id).await? else {
        return Ok(None);
    };
    instance.validate()?;
    Ok(Some(build_launch_provider(ProviderLaunch::from_instance(
        &instance,
        default_model,
    ))?))
}

#[cfg(test)]
mod tests {
    use super::{title_from_prompt, UsageSnapshot};

    #[test]
    fn usage_snapshot_scope_survives_serde_and_old_wire_defaults_cumulative() {
        let snap = UsageSnapshot {
            input_tokens: 10,
            output_tokens: 4,
            total_tokens: 14,
            per_turn: true,
            ..UsageSnapshot::default()
        };
        let roundtrip: UsageSnapshot =
            serde_json::from_value(serde_json::to_value(&snap).unwrap()).unwrap();
        assert!(roundtrip.per_turn);

        let value = serde_json::to_value(&snap).unwrap();
        let mut old_wire = value;
        old_wire.as_object_mut().unwrap().remove("per_turn");
        let old: UsageSnapshot = serde_json::from_value(old_wire).unwrap();
        assert!(!old.per_turn);
    }

    #[test]
    fn title_from_prompt_uses_first_line() {
        assert_eq!(title_from_prompt("Hello world"), "Hello world");
    }

    #[test]
    fn title_from_prompt_skips_leading_blank_lines() {
        assert_eq!(title_from_prompt("\n\nHello"), "Hello");
    }

    #[test]
    fn title_from_prompt_truncates_long_first_lines() {
        let prompt = "a".repeat(100);
        let title = title_from_prompt(&prompt);
        assert_eq!(title.len(), 80, "expected 77 chars + '...'");
        assert!(title.ends_with("..."));
    }

    #[test]
    fn title_from_prompt_falls_back_for_whitespace_only() {
        assert_eq!(title_from_prompt("   \n   \n"), "New thread");
    }

    /// A child that writes a new file under the mirrored home gets it
    /// copied back; symlinked (shared) entries and skipped names do not.
    #[tokio::test]
    #[cfg(unix)]
    async fn sync_back_restores_child_writes_only() {
        let real = tempfile::tempdir().unwrap();
        let fake = tempfile::tempdir().unwrap();
        std::fs::write(real.path().join("config.toml"), "x").unwrap();
        std::fs::write(real.path().join("auth.json"), "old").unwrap();
        std::fs::create_dir(real.path().join("sessions")).unwrap();

        // Mirror: symlinks for existing entries, plus the child-created
        // artifacts the real home never had or had replaced via rename.
        std::os::unix::fs::symlink(real.path().join("sessions"), fake.path().join("sessions"))
            .unwrap();
        std::fs::write(fake.path().join("config.toml"), "merged").unwrap();
        std::fs::write(fake.path().join("auth.json"), "new").unwrap();
        std::fs::write(fake.path().join("history.jsonl"), "new-file").unwrap();
        let nested = fake.path().join("logs");
        std::fs::create_dir(&nested).unwrap();
        std::fs::write(nested.join("a.log"), "l").unwrap();

        super::sync_back_mirrored_dir(fake.path(), real.path(), &["config.toml"])
            .await
            .unwrap();

        // Shared dir: the symlink was skipped, nothing was copied over.
        assert!(real.path().join("sessions").read_dir().unwrap().count() == 0);
        // Skipped file stays untouched in the real home.
        assert_eq!(
            std::fs::read_to_string(real.path().join("config.toml")).unwrap(),
            "x"
        );
        // Replaced and created files round-trip.
        assert_eq!(
            std::fs::read_to_string(real.path().join("auth.json")).unwrap(),
            "new"
        );
        assert_eq!(
            std::fs::read_to_string(real.path().join("history.jsonl")).unwrap(),
            "new-file"
        );
        assert_eq!(
            std::fs::read_to_string(real.path().join("logs/a.log")).unwrap(),
            "l"
        );
        // The mirror itself is unchanged.
        assert_eq!(
            std::fs::read_to_string(fake.path().join("config.toml")).unwrap(),
            "merged"
        );
    }
}
