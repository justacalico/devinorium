//! ACP (Agent Client Protocol) provider.
//!
//! Spawns the agent's ACP stdio server and communicates over JSON-RPC using
//! the `agent-client-protocol` crate. The per-agent differences (Devin CLI,
//! OpenCode, Grok Code, Gemini CLI, Antigravity CLI) live in [`super::spec`].
//! Permission requests can be forwarded to
//! the API layer through the optional [`SendOptions::permission_callback`]; if
//! no callback is configured, permission requests are rejected.

use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;

use async_trait::async_trait;
use base64::Engine as _;
use serde::Deserialize;
use tokio::sync::Mutex;

use agent_client_protocol::{
    schema::v1::{
        CancelNotification, ClientCapabilities, ContentBlock, CreateElicitationRequest,
        CreateElicitationResponse, ElicitationAction, ElicitationCapabilities,
        ElicitationFormCapabilities, ImageContent, InitializeRequest, LoadSessionRequest,
        McpServer, NewSessionRequest, NewSessionResponse, PromptRequest, RequestPermissionOutcome,
        RequestPermissionRequest, RequestPermissionResponse, SessionConfigOption, SessionId,
        SessionModeState, SessionNotification, SessionUpdate, SetSessionModeRequest, TextContent,
    },
    schema::ProtocolVersion as ProtocolVersionEnum,
    AcpAgent, AcpAgentConfig, Agent, Client, ConnectionTo,
};

use super::{
    content::sanitize, elicitation::handle_ask_request, models,
    permissions::handle_permission_request, session_config::apply_session_config, spec::AgentKind,
    tool_calls::apply_notification, usage::usage_from_prompt_response,
};
use crate::providers::{
    collect_text, collect_thinking, title_from_prompt, Attachment, MessagePart, ModelInfo,
    PartCallback, Provider, SendOptions, SendRequest, SendResponse, StartRequest, StartResponse,
    UsageSnapshot,
};

pub struct AcpProvider {
    pub(crate) kind: AgentKind,
    pub(crate) bin: String,
    pub(crate) launch_args: Vec<String>,
    pub(crate) env: Vec<(String, String)>,
    instance_id: String,
    display_name: String,
    custom_models: Vec<ModelInfo>,
}

impl AcpProvider {
    pub fn new(kind: AgentKind, bin: String) -> Self {
        Self::with_launch(
            kind,
            bin,
            kind.acp_args().iter().map(|s| s.to_string()).collect(),
            Vec::new(),
            Vec::new(),
            kind.id().to_string(),
            kind.name().to_string(),
        )
    }

    /// Build an ACP provider from an explicitly resolved executable argv.
    /// `launch_args` are passed in stored order with no shell interpretation.
    #[allow(clippy::too_many_arguments)]
    pub fn with_launch(
        kind: AgentKind,
        bin: String,
        launch_args: Vec<String>,
        env: Vec<(String, String)>,
        custom_models: Vec<ModelInfo>,
        instance_id: String,
        display_name: String,
    ) -> Self {
        Self {
            kind,
            bin,
            launch_args,
            env,
            instance_id,
            display_name,
            custom_models,
        }
    }

    pub fn new_generic(
        bin: String,
        launch_args: Vec<String>,
        env: Vec<(String, String)>,
        custom_models: Vec<ModelInfo>,
        instance_id: String,
        display_name: String,
    ) -> Self {
        Self::with_launch(
            AgentKind::Generic,
            bin,
            launch_args,
            env,
            custom_models,
            instance_id,
            display_name,
        )
    }

    pub(crate) fn acp_agent(&self, extra_env: &[String], extra_args: Vec<String>) -> AcpAgent {
        crate::shell_path::prepare_provider_command(&self.bin);
        let mut config = AcpAgentConfig::new(self.bin.clone())
            .args(self.launch_args.clone())
            .args(extra_args)
            .envs(self.env.iter().cloned());
        for assignment in extra_env {
            if let Some((name, value)) = assignment.split_once('=') {
                config = config.env(name, value);
            }
        }
        AcpAgent::new(config)
    }

    /// The thread's permission allowlist and the user's MCP servers reach
    /// the Devin agent through its config files: the child gets
    /// `XDG_CONFIG_HOME` pointing at a temp root whose `devin/config.json`
    /// and `devin/mcp_config.json` are the user's real files with the
    /// thread's additions merged in, and every other entry under the real
    /// config root is symlinked in so nothing else changes. The temp root
    /// self-cleans when the turn ends, after new child files sync back to
    /// the real dir. Returns the env args to prepend and the guard holding
    /// the dir.
    async fn agent_config_env(
        &self,
        options: &SendOptions,
    ) -> anyhow::Result<(Vec<String>, Option<DevinConfigRoot>)> {
        if self.kind != AgentKind::Devin {
            return Ok((Vec::new(), None));
        }
        let rules = parse_permission_rules(options.permissions.as_deref());
        if rules.is_empty() && options.mcp_servers.is_empty() {
            return Ok((Vec::new(), None));
        }
        let Some(real_root) = real_config_root() else {
            return Ok((Vec::new(), None));
        };
        // A broken symlink loop or a vanishing config dir must not abort
        // the send; run without the injection instead.
        let root = match write_devin_config_root(&real_root, &rules, &options.mcp_servers).await {
            Ok(root) => root,
            Err(e) => {
                tracing::warn!(
                    error = %e,
                    "could not build the devin config mirror; running without it"
                );
                None
            }
        };
        let Some((temp, real_devin)) = root else {
            return Ok((Vec::new(), None));
        };
        Ok((
            vec![format!("XDG_CONFIG_HOME={}", temp.path().display())],
            Some(DevinConfigRoot {
                _temp: temp,
                real_devin,
            }),
        ))
    }

    /// Verify the binary is on PATH and the ACP handshake succeeds
    /// without creating a session or sending a prompt.
    pub async fn do_health_check(&self) -> anyhow::Result<()> {
        let path = tokio::task::spawn_blocking({
            let bin = self.bin.clone();
            move || {
                crate::shell_path::prepare_provider_command(&bin);
                which::which(&bin)
            }
        })
        .await?;

        if path.is_err() {
            anyhow::bail!("provider command not found: {}", self.bin);
        }

        let health = Client.builder().name("devinorium").connect_with(
            self.acp_agent(&[], Vec::new()),
            async move |connection: ConnectionTo<Agent>| {
                let _ = connection
                    .send_request(
                        InitializeRequest::new(ProtocolVersionEnum::V1)
                            .client_capabilities(client_capabilities()),
                    )
                    .block_task()
                    .await?;
                Ok::<_, agent_client_protocol::Error>(())
            },
        );

        tokio::time::timeout(std::time::Duration::from_secs(15), health)
            .await
            .map_err(|_| anyhow::anyhow!("acp health check timed out"))?
            .map_err(|e| anyhow::anyhow!("acp health check failed: {e}"))?;
        Ok(())
    }
}

struct PromptResult {
    session_id: String,
    reply: String,
    thinking: String,
    parts: Vec<MessagePart>,
    usage: Option<UsageSnapshot>,
}

async fn cancel_wait(flag: Arc<AtomicBool>) {
    while !flag.load(Ordering::SeqCst) {
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
    }
}

fn is_text_file_busy(error: &anyhow::Error) -> bool {
    error.chain().any(|cause| {
        cause
            .downcast_ref::<std::io::Error>()
            .is_some_and(|io| io.kind() == std::io::ErrorKind::ExecutableFileBusy)
            || cause.to_string().contains("os error 26")
    })
}

impl AcpProvider {
    async fn run_prompt(
        &self,
        options: &SendOptions,
        maybe_session: Option<&str>,
        prompt: String,
    ) -> anyhow::Result<PromptResult> {
        let parts = Arc::new(Mutex::new(Vec::<MessagePart>::new()));
        let part_callback: Option<PartCallback> = options.part_callback.clone();
        // Latest cumulative session cost reported via `usage_update`
        // notifications during this prompt turn.
        let turn_cost = Arc::new(Mutex::new(None::<(f64, String)>));

        let isolated_launch = options.isolated.as_ref().filter(|launch| !launch.pending);
        let cwd = isolated_launch
            .map(|launch| launch.container_cwd.clone())
            .unwrap_or_else(|| options.working_dir.clone());
        let maybe_session = maybe_session.map(|s| s.to_string());
        let permission_callback = options.permission_callback.clone();
        let ask_callback = options.ask_callback.clone();
        let cancel_signal = options.cancel_signal.clone();
        let replaying = Arc::new(AtomicBool::new(maybe_session.is_some()));

        let (mut env_args, config_root) = self.agent_config_env(options).await?;
        env_args.extend(
            crate::mcp::orchestration_process_env(&options.mcp_servers)
                .into_iter()
                .map(|(name, value)| format!("{name}={value}")),
        );
        let agent = if let Some(launch) = isolated_launch {
            if let Some(root) = &config_root {
                let _ = crate::isolated_workspace::publish_config(
                    &launch.thread_id,
                    root._temp.path(),
                    "/home/agent/.config",
                )
                .await;
            }
            let mut provider_args = self.launch_args.clone();
            provider_args.extend(self.kind.extra_spawn_args(&options.model));
            let (program, args) = launch.argv(&provider_args);
            AcpAgent::new(AcpAgentConfig::new(program).args(args))
        } else {
            self.acp_agent(&env_args, self.kind.extra_spawn_args(&options.model))
        };

        let result = Client
            .builder()
            .name("devinorium")
            .on_receive_notification(
                {
                    let parts = parts.clone();
                    let part_callback = part_callback.clone();
                    let replaying = replaying.clone();
                    let turn_cost = turn_cost.clone();
                    async move |notification: SessionNotification, _cx| {
                        if replaying.load(Ordering::SeqCst) {
                            return Ok(());
                        }
                        if let SessionUpdate::UsageUpdate(u) = &notification.update {
                            if let Some(cost) = &u.cost {
                                *turn_cost.lock().await =
                                    Some((cost.amount, cost.currency.clone()));
                            }
                        }
                        let mut guard = parts.lock().await;
                        let event = apply_notification(&notification, &mut guard);
                        drop(guard);
                        if let (Some(cb), Some(ev)) = (part_callback.as_ref(), event) {
                            cb(ev);
                        }
                        Ok(())
                    }
                },
                agent_client_protocol::on_receive_notification!(),
            )
            .on_receive_request(
                {
                    let permission_callback = permission_callback.clone();
                    let replaying = replaying.clone();
                    let permission_mode = options.permission_mode.clone();
                    async move |request: RequestPermissionRequest, responder, _cx| {
                        if replaying.load(Ordering::SeqCst) {
                            responder.respond(RequestPermissionResponse::new(
                                RequestPermissionOutcome::Cancelled,
                            ))
                        } else {
                            let outcome = handle_permission_request(
                                request,
                                &permission_mode,
                                permission_callback.as_ref(),
                            )
                            .await;
                            responder.respond(RequestPermissionResponse::new(outcome))
                        }
                    }
                },
                agent_client_protocol::on_receive_request!(),
            )
            .on_receive_request(
                {
                    let ask_callback = ask_callback.clone();
                    let replaying = replaying.clone();
                    async move |request: CreateElicitationRequest, responder, _cx| {
                        let response = if replaying.load(Ordering::SeqCst) {
                            CreateElicitationResponse::new(ElicitationAction::Cancel)
                        } else {
                            handle_ask_request(request, ask_callback.as_ref()).await
                        };
                        responder.respond(response)
                    }
                },
                agent_client_protocol::on_receive_request!(),
            )
            .connect_with(agent, async move |connection: ConnectionTo<Agent>| {
                let init_response = connection
                    .send_request(
                        InitializeRequest::new(ProtocolVersionEnum::V1)
                            .client_capabilities(client_capabilities()),
                    )
                    .block_task()
                    .await?;

                // `session/load` only exists when the agent advertises
                // `loadSession`, and even then a stored session may be
                // gone (agent restart, expired history). Fall back to a
                // fresh session and persist the new id.
                let can_load =
                    maybe_session.is_some() && init_response.agent_capabilities.load_session;
                if maybe_session.is_some() && !can_load {
                    tracing::info!(
                        "acp agent does not support session/load; starting a new session"
                    );
                }

                // MCP servers go on the session request. Devin is
                // covered by the merged mcp_config.json instead. Its
                // richer per-server fields (oauthClientId etc.) do not
                // map onto the ACP transport structs.
                let mcp_servers: Vec<McpServer> = if self.kind.uses_config_file_mcp() {
                    Vec::new()
                } else {
                    let caps = &init_response.agent_capabilities.mcp_capabilities;
                    crate::mcp::enabled_servers(&options.mcp_servers)
                        .filter_map(|s| {
                            let acp = s.to_acp(caps);
                            if acp.is_none() {
                                tracing::warn!(
                                    server = %s.name,
                                    transport = %s.transport,
                                    "agent does not support this MCP transport; skipped"
                                );
                            }
                            acp
                        })
                        .collect()
                };

                let (session_id, config_options, modes) = if can_load {
                    let sid = maybe_session.as_deref().unwrap();
                    match connection
                        .send_request(
                            LoadSessionRequest::new(SessionId::new(sid.to_string()), cwd.clone())
                                .mcp_servers(mcp_servers.clone()),
                        )
                        .block_task()
                        .await
                    {
                        Ok(load_resp) => {
                            (sid.to_string(), load_resp.config_options, load_resp.modes)
                        }
                        Err(e) => {
                            tracing::warn!(
                                session_id = %sid,
                                error = %e,
                                "acp session/load failed; starting a new session"
                            );
                            new_session(&connection, &cwd, mcp_servers.clone()).await?
                        }
                    }
                } else {
                    new_session(&connection, &cwd, mcp_servers).await?
                };

                // Persist the session id when it differs from the stored
                // one: a fresh session, or a fallback after a failed or
                // unsupported load.
                if maybe_session.as_deref() != Some(session_id.as_str()) {
                    if let Some(ref cb) = options.session_callback {
                        cb(session_id.clone()).await;
                    }
                }

                apply_session_config(
                    &connection,
                    &session_id,
                    self.kind,
                    options,
                    config_options.as_deref(),
                )
                .await?;

                if let Some(mode_id) = self
                    .kind
                    .session_mode_id(&options.interaction_mode, &options.permission_mode)
                {
                    // Gemini advertises its approval modes per session;
                    // an id the agent did not offer (`plan` needs plan
                    // support enabled) would just error, so skip it.
                    let send = if self.kind.requires_advertised_session_mode() {
                        modes.as_ref().is_some_and(|state| {
                            state.available_modes.iter().any(|mode| mode.id == mode_id)
                        })
                    } else {
                        true
                    };
                    if !send {
                        tracing::debug!(
                            session_id = %session_id,
                            mode = %mode_id.0,
                            "acp agent did not advertise this session mode; skipping set_mode"
                        );
                    }
                    if send {
                        if let Err(e) = connection
                            .send_request(SetSessionModeRequest::new(
                                SessionId::new(session_id.clone()),
                                mode_id,
                            ))
                            .block_task()
                            .await
                        {
                            tracing::warn!(
                                session_id = %session_id,
                                provider = %self.kind.id(),
                                error = %e,
                                "failed to set acp session mode"
                            );
                        }
                    }
                }

                let prompt = Self::apply_interaction_mode_prefix(prompt, &options.interaction_mode);

                let mut prompt_blocks = vec![ContentBlock::Text(TextContent::new(prompt))];
                let (attachment_blocks, _staged) = self
                    .attachment_blocks(
                        &options.attachments,
                        &options.working_dir,
                        isolated_launch.is_some(),
                    )
                    .await?;
                prompt_blocks.extend(attachment_blocks);

                replaying.store(false, Ordering::SeqCst);
                let sent =
                    connection.send_request(PromptRequest::new(session_id.clone(), prompt_blocks));
                let prompt_result = if let Some(ref cancel) = cancel_signal {
                    let cancel_clone = cancel.clone();
                    tokio::select! {
                        r = sent.block_task() => r,
                        _ = cancel_wait(cancel_clone) => {
                            // `session/cancel` aborts the turn on the
                            // agent; the dropped `sent` only retracts
                            // this client's pending request.
                            let _ = connection.send_notification(
                                CancelNotification::new(session_id.clone()),
                            );
                            Err(agent_client_protocol::Error::request_cancelled())
                        }
                    }
                } else {
                    sent.block_task().await
                };

                if let Err(e) = &prompt_result {
                    if !cancel_signal
                        .as_ref()
                        .map(|c| c.load(Ordering::SeqCst))
                        .unwrap_or(false)
                    {
                        return Err(e.clone());
                    }
                    if let Some(launch) = isolated_launch {
                        crate::isolated_workspace::kill_agent(&launch.thread_id).await;
                    }
                    tracing::debug!(error = %e, "prompt cancelled by user");
                }

                let usage = prompt_result
                    .as_ref()
                    .ok()
                    .and_then(|resp| usage_from_prompt_response(self.kind, resp));
                let cost = turn_cost.lock().await.clone();
                let usage = match (usage, cost) {
                    (Some(mut u), Some((amount, currency))) if !u.per_turn => {
                        u.cost_amount = Some(amount);
                        u.cost_currency = Some(currency);
                        Some(u)
                    }
                    (Some(u), _) => Some(u),
                    (None, Some((amount, currency))) => Some(UsageSnapshot {
                        cost_amount: Some(amount),
                        cost_currency: Some(currency),
                        ..UsageSnapshot::default()
                    }),
                    (None, None) => None,
                };

                let parts = parts.lock().await.clone();
                let reply = collect_text(&parts);
                let thinking = collect_thinking(&parts);

                Ok::<_, agent_client_protocol::Error>(PromptResult {
                    session_id,
                    reply,
                    thinking,
                    parts,
                    usage,
                })
            })
            .await
            .map_err(|e| anyhow::anyhow!("acp connection failed: {e}"));

        // The mirror holds devin's rewritten config files; anything else
        // the child created under it (MCP OAuth state, caches) syncs back
        // to the real dir before the temp root is dropped.
        if isolated_launch.is_none() {
            if let Some(root) = &config_root {
                let fake = root._temp.path().join("devin");
                if let Err(e) = crate::providers::sync_back_mirrored_dir(
                    &fake,
                    &root.real_devin,
                    &["config.json", "mcp_config.json"],
                )
                .await
                {
                    tracing::warn!(error = %e, "could not sync the devin config mirror back");
                }
            }
        }

        result
    }

    async fn run_prompt_with_spawn_retry(
        &self,
        options: &SendOptions,
        maybe_session: Option<&str>,
        prompt: String,
    ) -> anyhow::Result<PromptResult> {
        let mut attempt = 0;
        loop {
            match self
                .run_prompt(options, maybe_session, prompt.clone())
                .await
            {
                Err(error) if is_text_file_busy(&error) && attempt < 4 => {
                    attempt += 1;
                    tokio::time::sleep(std::time::Duration::from_millis(50)).await;
                }
                result => return result,
            }
        }
    }

    /// Stage non-image attachments to disk and build the prompt blocks that
    /// reference them. The returned guard removes the staging dir when the
    /// turn ends (or when a write fails mid-way and the error propagates).
    async fn attachment_blocks(
        &self,
        attachments: &[Attachment],
        working_dir: &Path,
        isolated: bool,
    ) -> anyhow::Result<(Vec<ContentBlock>, StagedAttachments)> {
        if attachments.is_empty() {
            return Ok((Vec::new(), StagedAttachments::none()));
        }

        let att_dir = ensure_writable_attachment_dir(working_dir).await?;
        let staged = StagedAttachments::new(att_dir.clone());
        let mut blocks = Vec::new();

        for (i, att) in attachments.iter().enumerate() {
            if att.mime.starts_with("image/") && !att.mime.ends_with("svg+xml") {
                let b64 = base64::engine::general_purpose::STANDARD.encode(&att.data);
                blocks.push(ContentBlock::Image(ImageContent::new(
                    b64,
                    att.mime.clone(),
                )));
            } else {
                let name = format!("{}_{}", i, sanitize(&att.filename));
                let path = att_dir.join(&name);
                tokio::fs::write(&path, &att.data).await?;
                let shown = if isolated {
                    crate::isolated_workspace::display_path(working_dir, &path).ok_or_else(
                        || anyhow::anyhow!("could not stage the attachment inside the workspace"),
                    )?
                } else {
                    path
                };
                blocks.push(ContentBlock::Text(TextContent::new(format!(
                    "\n\n[Attachment {}: {} ({} bytes)]\n@{}\n",
                    i,
                    att.filename,
                    att.data.len(),
                    shown.display()
                ))));
            }
        }

        Ok((blocks, staged))
    }

    async fn fetch_models(&self) -> anyhow::Result<Vec<ModelInfo>> {
        match self.kind {
            AgentKind::Devin => self.fetch_devin_models().await,
            AgentKind::Opencode => models::fetch_opencode_models(&self.bin, &self.env).await,
            AgentKind::Grok => models::fetch_grok_models(&self.bin, &self.env).await,
            AgentKind::Antigravity => models::fetch_agy_models(&self.bin, &self.env).await,
            // Gemini only reports its catalog inside an authenticated
            // session response, so the static list is the catalog.
            AgentKind::Gemini => Ok(models::static_models(AgentKind::Gemini)),
            AgentKind::Generic => {
                models::fetch_initialize_models(&self.bin, &self.launch_args, &self.env).await
            }
        }
    }

    async fn fetch_devin_models(&self) -> anyhow::Result<Vec<ModelInfo>> {
        let output = tokio::time::timeout(
            std::time::Duration::from_secs(15),
            crate::shell_path::provider_command(&self.bin)
                .args(["models", "list", "--format", "json"])
                .envs(self.env.iter().cloned())
                .current_dir(".")
                .kill_on_drop(true)
                .output(),
        )
        .await
        .map_err(|_| anyhow::anyhow!("devin models list timed out"))??;

        if !output.status.success() {
            anyhow::bail!(
                "devin models list failed: {}",
                String::from_utf8_lossy(&output.stderr)
            );
        }

        #[derive(Deserialize)]
        struct Family {
            family_label: String,
            #[serde(default)]
            #[allow(dead_code)]
            family_uid: String,
            variants: Vec<Variant>,
        }

        #[derive(Deserialize)]
        struct Variant {
            model_uid: String,
            label: String,
            #[serde(default)]
            cost_tier: String,
            #[serde(default)]
            cost_summary: String,
            #[serde(default)]
            max_context_tokens: u64,
            #[serde(default)]
            max_output_tokens: u64,
            #[serde(default)]
            is_new: bool,
            #[serde(default)]
            is_beta: bool,
            #[serde(default)]
            default_reasoning_effort: Option<String>,
            #[serde(default)]
            supported_reasoning_efforts: Vec<String>,
        }

        #[derive(Deserialize)]
        struct Doc {
            families: Vec<Family>,
        }

        let doc: Doc = serde_json::from_slice(&output.stdout)?;
        let mut models = Vec::new();
        for f in doc.families {
            for v in f.variants {
                models.push(ModelInfo {
                    id: v.model_uid,
                    label: v.label,
                    cost_tier: v.cost_tier,
                    family: f.family_label.clone(),
                    cost_summary: v.cost_summary,
                    max_context_tokens: v.max_context_tokens,
                    max_output_tokens: v.max_output_tokens,
                    is_new: v.is_new,
                    is_beta: v.is_beta,
                    default_reasoning_effort: v.default_reasoning_effort,
                    supported_reasoning_efforts: v.supported_reasoning_efforts,
                });
            }
        }

        Ok(models)
    }
}

pub(crate) async fn ensure_writable_attachment_dir(working_dir: &Path) -> anyhow::Result<PathBuf> {
    // A fresh subdirectory per turn so cleanup can remove it wholesale
    // without touching files a concurrent send in the same worktree staged.
    let preferred = working_dir.join(".devinorium-attachments");
    if tokio::fs::create_dir_all(&preferred).await.is_ok() {
        let probe = preferred.join(format!(".probe-{}", uuid::Uuid::new_v4()));
        if tokio::fs::write(&probe, b"").await.is_ok() {
            let _ = tokio::fs::remove_file(&probe).await;
            let dir = preferred.join(uuid::Uuid::new_v4().to_string());
            tokio::fs::create_dir(&dir).await?;
            return Ok(dir);
        }
    }

    let fallback = std::env::temp_dir()
        .join("devinorium-attachments")
        .join(format!("{}-{}", std::process::id(), uuid::Uuid::new_v4()));
    tokio::fs::create_dir_all(&fallback).await?;
    Ok(fallback)
}

/// Removes a turn's attachment staging dir on drop. The agent reads the
/// staged files while the prompt runs, so the guard is dropped only after
/// the turn resolves; the now-empty parent is removed too when possible.
pub(crate) struct StagedAttachments(Option<PathBuf>);

impl StagedAttachments {
    pub(crate) fn none() -> Self {
        Self(None)
    }

    pub(crate) fn new(dir: PathBuf) -> Self {
        Self(Some(dir))
    }
}

impl Drop for StagedAttachments {
    fn drop(&mut self) {
        if let Some(dir) = self.0.take() {
            let _ = std::fs::remove_dir_all(&dir);
            if let Some(parent) = dir.parent() {
                let _ = std::fs::remove_dir(parent);
            }
        }
    }
}

pub(crate) fn client_capabilities() -> ClientCapabilities {
    ClientCapabilities::new()
        .elicitation(ElicitationCapabilities::new().form(ElicitationFormCapabilities::new()))
}

async fn new_session(
    connection: &ConnectionTo<Agent>,
    cwd: &Path,
    mcp_servers: Vec<McpServer>,
) -> anyhow::Result<(
    String,
    Option<Vec<SessionConfigOption>>,
    Option<SessionModeState>,
)> {
    let resp: NewSessionResponse = connection
        .send_request(NewSessionRequest::new(cwd.to_path_buf()).mcp_servers(mcp_servers))
        .block_task()
        .await?;
    Ok((resp.session_id.to_string(), resp.config_options, resp.modes))
}

/// Split a thread's allowlist text into rules: entries are comma or
/// newline separated, e.g. "Exec(curl), Fetch(**)".
fn parse_permission_rules(raw: Option<&str>) -> Vec<String> {
    raw.unwrap_or("")
        .split([',', '\n', '\r'])
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .collect()
}

/// The config root devin resolves `devin/config.json` under.
fn real_config_root() -> Option<PathBuf> {
    std::env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .or_else(|| std::env::var_os("HOME").map(|h| PathBuf::from(h).join(".config")))
}

/// Fold `rules` into `config.permissions.allow`, preserving everything else
/// the user configured. Returns false when the existing config cannot be
/// merged safely (unparseable or non-object), in which case the allowlist
/// is not applied rather than clobbering the user's settings.
fn merge_permission_rules(config: &mut serde_json::Value, rules: &[String]) -> bool {
    if !config.is_object() {
        return false;
    }
    let root = config.as_object_mut().unwrap();
    let perms = root
        .entry("permissions".to_string())
        .or_insert_with(|| serde_json::json!({}));
    if !perms.is_object() {
        return false;
    }
    let perms = perms.as_object_mut().unwrap();
    let mut merged: Vec<String> = perms
        .get("allow")
        .and_then(|a| a.as_array())
        .map(|a| {
            a.iter()
                .filter_map(|v| v.as_str().map(str::to_string))
                .collect()
        })
        .unwrap_or_default();
    for rule in rules {
        if !merged.contains(rule) {
            merged.push(rule.clone());
        }
    }
    perms.insert("allow".to_string(), serde_json::json!(merged));
    true
}

/// The merged `devin/mcp_config.json` contents, or `None` when the existing
/// file cannot be merged without losing it. Devinorium's entries win on a
/// name clash — the settings list is the source of truth for the names it
/// covers — while entries the user only has on disk are preserved.
async fn merged_mcp_config(
    real_devin: &Path,
    servers: &[crate::mcp::McpServerConfig],
) -> Option<serde_json::Value> {
    let mut doc = match tokio::fs::read(real_devin.join("mcp_config.json")).await {
        Ok(bytes) => match serde_json::from_slice::<serde_json::Value>(&bytes) {
            Ok(v) => v,
            Err(e) => {
                tracing::warn!(
                    error = %e,
                    "devin mcp_config.json is not plain JSON; devinorium servers not applied"
                );
                return None;
            }
        },
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => serde_json::json!({}),
        Err(e) => {
            tracing::warn!(error = %e, "cannot read devin mcp_config.json");
            return None;
        }
    };
    if !doc.is_object() {
        tracing::warn!("devin mcp_config.json is not an object; devinorium servers not applied");
        return None;
    }
    let root = doc.as_object_mut().unwrap();
    let map = root
        .entry("mcpServers".to_string())
        .or_insert_with(|| serde_json::json!({}));
    if !map.is_object() {
        tracing::warn!("devin mcpServers is not an object; devinorium servers not applied");
        return None;
    }
    let map = map.as_object_mut().unwrap();
    for server in servers {
        map.insert(server.name.trim().to_string(), server.to_devin_entry());
    }
    Some(doc)
}

/// A temp Devin config root handed to a child process: the tempdir keeps
/// the mirror alive and `real_devin` records the dir it mirrors so files
/// the child writes can sync back when the run ends.
struct DevinConfigRoot {
    _temp: tempfile::TempDir,
    real_devin: PathBuf,
}

/// Build the temp config root for a Devin child: mirrors the real config
/// root with symlinks, and writes a merged `devin/config.json` (thread
/// allowlist) and/or `devin/mcp_config.json` (user's MCP servers) when
/// either applies. Returns the tempdir and the real `devin/` dir path, or
/// None when nothing needs merging or a file cannot be merged without
/// losing it.
#[cfg(unix)]
async fn write_devin_config_root(
    real_root: &Path,
    rules: &[String],
    mcp_servers: &[crate::mcp::McpServerConfig],
) -> anyhow::Result<Option<(tempfile::TempDir, PathBuf)>> {
    let real_devin = real_root.join("devin");
    let mut config = None;
    if !rules.is_empty() {
        let mut c = match tokio::fs::read(real_devin.join("config.json")).await {
            Ok(bytes) => match serde_json::from_slice::<serde_json::Value>(&bytes) {
                Ok(v) => v,
                Err(e) => {
                    tracing::warn!(
                        error = %e,
                        "devin config is not plain JSON; thread permissions not applied"
                    );
                    serde_json::Value::Null
                }
            },
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => serde_json::json!({}),
            Err(e) => return Err(e.into()),
        };
        if c.is_null() || !merge_permission_rules(&mut c, rules) {
            tracing::warn!(
                "devin config permissions are not an object; thread permissions not applied"
            );
        } else {
            config = Some(c);
        }
    }

    let mcp_doc = if mcp_servers.is_empty() {
        None
    } else {
        merged_mcp_config(&real_devin, mcp_servers).await
    };

    if config.is_none() && mcp_doc.is_none() {
        return Ok(None);
    }

    let temp = tempfile::tempdir()?;
    let xdg = temp.path();

    if real_root.is_dir() {
        let mut entries = tokio::fs::read_dir(real_root).await?;
        while let Some(entry) = entries.next_entry().await? {
            if entry.file_name() == "devin" {
                continue;
            }
            std::os::unix::fs::symlink(entry.path(), xdg.join(entry.file_name()))?;
        }
    }

    // Files we replaced are written fresh; everything else is symlinked so
    // credentials, skills, and other config keep working untouched.
    let fake_devin = xdg.join("devin");
    tokio::fs::create_dir_all(&fake_devin).await?;
    if real_devin.is_dir() {
        let mut entries = tokio::fs::read_dir(&real_devin).await?;
        while let Some(entry) = entries.next_entry().await? {
            let replaced = (config.is_some() && entry.file_name() == "config.json")
                || (mcp_doc.is_some() && entry.file_name() == "mcp_config.json");
            if replaced {
                continue;
            }
            std::os::unix::fs::symlink(entry.path(), fake_devin.join(entry.file_name()))?;
        }
    }
    if let Some(config) = config {
        tokio::fs::write(
            fake_devin.join("config.json"),
            serde_json::to_vec_pretty(&config)?,
        )
        .await?;
    }
    if let Some(mcp_doc) = mcp_doc {
        tokio::fs::write(
            fake_devin.join("mcp_config.json"),
            serde_json::to_vec_pretty(&mcp_doc)?,
        )
        .await?;
    }
    Ok(Some((temp, real_devin)))
}

#[cfg(not(unix))]
async fn write_devin_config_root(
    _real_root: &Path,
    rules: &[String],
    mcp_servers: &[crate::mcp::McpServerConfig],
) -> anyhow::Result<Option<(tempfile::TempDir, PathBuf)>> {
    if !rules.is_empty() {
        tracing::warn!(
            "thread permission rules cannot be injected into devin acp on this platform"
        );
    }
    if !mcp_servers.is_empty() {
        tracing::warn!("mcp servers cannot be injected into devin acp on this platform");
    }
    Ok(None)
}

#[async_trait]
impl Provider for AcpProvider {
    fn id(&self) -> &str {
        &self.instance_id
    }

    fn name(&self) -> &str {
        &self.display_name
    }

    async fn list_models(&self) -> anyhow::Result<Vec<ModelInfo>> {
        match self.fetch_models().await {
            Ok(models) if !models.is_empty() => {
                let mut seen: std::collections::HashSet<String> =
                    models.iter().map(|model| model.id.clone()).collect();
                let mut merged = models;
                merged.extend(
                    self.custom_models
                        .iter()
                        .filter(|model| seen.insert(model.id.clone()))
                        .cloned(),
                );
                Ok(merged)
            }
            Ok(_) | Err(_) if !self.custom_models.is_empty() => Ok(self.custom_models.clone()),
            Ok(_) | Err(_) => Ok(models::static_models(self.kind)),
        }
    }

    async fn start(&self, req: StartRequest) -> anyhow::Result<StartResponse> {
        let title = title_from_prompt(&req.prompt);
        let result = self
            .run_prompt_with_spawn_retry(&req.options, None, req.prompt)
            .await?;

        Ok(StartResponse {
            session_id: result.session_id,
            title,
            reply: result.reply,
            thinking: result.thinking,
            parts: result.parts,
            usage: result.usage,
        })
    }

    async fn send(&self, req: SendRequest) -> anyhow::Result<SendResponse> {
        let result = self
            .run_prompt_with_spawn_retry(&req.options, Some(&req.session_id), req.prompt)
            .await?;

        Ok(SendResponse {
            reply: result.reply,
            thinking: result.thinking,
            parts: result.parts,
            usage: result.usage,
        })
    }

    async fn health_check(&self) -> anyhow::Result<()> {
        self.do_health_check().await
    }

    async fn version_info(&self) -> crate::providers::ProviderVersion {
        self.check_version().await
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;
    use std::future::Future;
    #[cfg(unix)]
    use std::os::unix::fs::PermissionsExt;
    use std::pin::Pin;

    fn provider() -> AcpProvider {
        AcpProvider::new(AgentKind::Devin, "devin".into())
    }

    /// A minimal ACP agent on stdin/stdout: answers `initialize`,
    /// `session/new` (advertising `model` and `reasoning_effort` select
    /// options), records every `session/set_config_option` request line to
    /// `log_path`, and ends each prompt turn immediately.
    #[cfg(unix)]
    fn fake_acp_agent() -> (tempfile::TempDir, String, PathBuf) {
        let dir = tempfile::tempdir().unwrap();
        let script = dir.path().join("fake-agent");
        let log = dir.path().join("requests.log");
        fs::write(
            &script,
            format!(
                "#!/bin/sh\n\
                 while IFS= read -r line; do\n\
                 \x20 id=$(printf '%s' \"$line\" | sed -n 's/.*\"id\":\\(\"[^\"]*\"\\|[0-9][0-9]*\\).*/\\1/p')\n\
                 \x20 [ -z \"$id\" ] && continue\n\
                 \x20 case \"$line\" in\n\
                 \x20   *'\"session/new\"'*)\n\
                 \x20     printf '%s\\n' '{{\"jsonrpc\":\"2.0\",\"id\":'$id',\"result\":{{\"sessionId\":\"fake-session\",\"configOptions\":[{{\"id\":\"model\",\"name\":\"Model\",\"type\":\"select\",\"currentValue\":\"grok-4.6\",\"options\":[{{\"value\":\"grok-4.6\",\"name\":\"Grok 4.6\"}}]}},{{\"id\":\"reasoning_effort\",\"name\":\"Reasoning Effort\",\"type\":\"select\",\"currentValue\":\"high\",\"options\":[{{\"value\":\"low\",\"name\":\"Low\"}},{{\"value\":\"medium\",\"name\":\"Medium\"}},{{\"value\":\"high\",\"name\":\"High\"}},{{\"value\":\"xhigh\",\"name\":\"Extra High\"}}]}}]}}}}' ;;\n\
                 \x20   *'\"session/set_config_option\"'*)\n\
                 \x20     printf '%s\\n' \"$line\" >> '{}'\n\
                 \x20     printf '{{\"jsonrpc\":\"2.0\",\"id\":%s,\"result\":{{}}}}\\n' \"$id\" ;;\n\
                 \x20   *'\"session/prompt\"'*)\n\
                 \x20     printf '{{\"jsonrpc\":\"2.0\",\"id\":%s,\"result\":{{\"stopReason\":\"end_turn\"}}}}\\n' \"$id\" ;;\n\
                 \x20   *)\n\
                 \x20     printf '{{\"jsonrpc\":\"2.0\",\"id\":%s,\"result\":{{\"protocolVersion\":1}}}}\\n' \"$id\" ;;\n\
                 \x20 esac\n\
                 done\n",
                log.display()
            ),
        )
        .unwrap();
        fs::set_permissions(&script, std::fs::Permissions::from_mode(0o755)).unwrap();
        (dir, script.to_string_lossy().to_string(), log)
    }

    fn send_options(working_dir: PathBuf, reasoning_effort: Option<&str>) -> SendOptions {
        SendOptions {
            model: "grok-4.6".into(),
            reasoning_effort: reasoning_effort.map(str::to_string),
            working_dir,
            permission_mode: "normal".into(),
            permissions: None,
            attachments: vec![],
            permission_callback: None,
            ask_callback: None,
            part_callback: None,
            session_callback: None,
            interaction_mode: "code".into(),
            cancel_signal: None,
            max_output_tokens: None,
            mcp_servers: Vec::new(),
            isolated: None,
        }
    }

    /// Parse the recorded `session/set_config_option` request lines into
    /// `(configId, value)` pairs.
    #[cfg(unix)]
    fn logged_config_sets(log: &Path) -> Vec<(String, String)> {
        fs::read_to_string(log)
            .unwrap_or_default()
            .lines()
            .filter_map(|l| serde_json::from_str::<serde_json::Value>(l).ok())
            .filter(|v| v["method"] == "session/set_config_option")
            .map(|v| {
                (
                    v["params"]["configId"]
                        .as_str()
                        .unwrap_or_default()
                        .to_string(),
                    v["params"]["value"]
                        .as_str()
                        .unwrap_or_default()
                        .to_string(),
                )
            })
            .collect()
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn grok_start_sets_model_and_reasoning_effort() {
        let (_dir, bin, log) = fake_acp_agent();
        let provider = AcpProvider::new(AgentKind::Grok, bin);
        let workdir = tempfile::tempdir().unwrap();

        let res = tokio::time::timeout(
            std::time::Duration::from_secs(30),
            provider.start(StartRequest {
                prompt: "hi".into(),
                options: send_options(workdir.path().to_path_buf(), Some("low")),
            }),
        )
        .await
        .expect("prompt timed out")
        .unwrap();

        assert_eq!(res.session_id, "fake-session");
        let sets = logged_config_sets(&log);
        assert!(
            sets.contains(&("model".into(), "grok-4.6".into())),
            "{sets:?}"
        );
        assert!(
            sets.contains(&("reasoning_effort".into(), "low".into())),
            "{sets:?}"
        );
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn generic_launch_preserves_literal_args_and_environment() {
        let (dir, agent, _log) = fake_acp_agent();
        let wrapper = dir.path().join("wrapped agent");
        let argv_log = dir.path().join("argv.log");
        let env_log = dir.path().join("env.log");
        fs::write(
            &wrapper,
            format!(
                "#!/bin/sh\n\
                 for arg in \"$@\"; do printf '<%s>\\n' \"$arg\"; done > '{}'\n\
                 printf '%s\\n' \"$FAKE_AGENT_HOME\" > '{}'\n\
                 exec '{}' \"$@\"\n",
                argv_log.display(),
                env_log.display(),
                agent
            ),
        )
        .unwrap();
        fs::set_permissions(&wrapper, std::fs::Permissions::from_mode(0o755)).unwrap();
        let provider = AcpProvider::new_generic(
            wrapper.to_string_lossy().to_string(),
            vec!["--acp".into(), "two words".into()],
            vec![("FAKE_AGENT_HOME".into(), "value with spaces".into())],
            Vec::new(),
            "my-agent".into(),
            "My Agent".into(),
        );
        let workdir = tempfile::tempdir().unwrap();

        let res = tokio::time::timeout(
            std::time::Duration::from_secs(30),
            provider.start(StartRequest {
                prompt: "hi".into(),
                options: send_options(workdir.path().to_path_buf(), None),
            }),
        )
        .await
        .expect("prompt timed out")
        .unwrap();

        assert_eq!(res.session_id, "fake-session");
        assert_eq!(
            fs::read_to_string(argv_log).unwrap(),
            "<--acp>\n<two words>\n"
        );
        assert_eq!(
            fs::read_to_string(env_log).unwrap().trim_end(),
            "value with spaces"
        );
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn start_retries_while_agent_script_is_open_for_writing() {
        let (_dir, bin, _log) = fake_acp_agent();
        let writer = fs::OpenOptions::new().append(true).open(&bin).unwrap();
        let provider = AcpProvider::new(AgentKind::Grok, bin);
        let workdir = tempfile::tempdir().unwrap();
        let closer = std::thread::spawn(move || {
            std::thread::sleep(std::time::Duration::from_millis(75));
            drop(writer);
        });

        let res = tokio::time::timeout(
            std::time::Duration::from_secs(30),
            provider.start(StartRequest {
                prompt: "hi".into(),
                options: send_options(workdir.path().to_path_buf(), None),
            }),
        )
        .await
        .expect("prompt timed out")
        .unwrap();
        closer.join().unwrap();

        assert_eq!(res.session_id, "fake-session");
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn generic_models_probe_session_config_options() {
        let (_dir, bin, _log) = fake_acp_agent();
        let provider = AcpProvider::new_generic(
            bin,
            Vec::new(),
            Vec::new(),
            Vec::new(),
            "my-agent".into(),
            "My Agent".into(),
        );
        let models = provider.list_models().await.unwrap();
        assert_eq!(models.len(), 1);
        assert_eq!(models[0].id, "grok-4.6");
    }

    #[tokio::test]
    async fn custom_models_are_fallback_for_generic_instances() {
        let provider = AcpProvider::new_generic(
            "definitely-not-a-real-acp-agent".into(),
            vec!["--acp".into()],
            Vec::new(),
            vec![ModelInfo {
                id: "local-model".into(),
                label: "Local Model".into(),
                ..ModelInfo::default()
            }],
            "my-agent".into(),
            "My Agent".into(),
        );
        let models = provider.list_models().await.unwrap();
        assert_eq!(models.len(), 1);
        assert_eq!(models[0].id, "local-model");
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn empty_model_leaves_the_agents_own_selection() {
        let (_dir, bin, log) = fake_acp_agent();
        let provider = AcpProvider::new(AgentKind::Grok, bin);
        let workdir = tempfile::tempdir().unwrap();
        let mut options = send_options(workdir.path().to_path_buf(), None);
        options.model.clear();

        tokio::time::timeout(
            std::time::Duration::from_secs(30),
            provider.start(StartRequest {
                prompt: "hi".into(),
                options,
            }),
        )
        .await
        .expect("prompt timed out")
        .unwrap();

        let sets = logged_config_sets(&log);
        assert!(!sets.iter().any(|(id, _)| id == "model"), "{sets:?}");
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn unknown_reasoning_effort_keeps_agent_default() {
        let (_dir, bin, log) = fake_acp_agent();
        let provider = AcpProvider::new(AgentKind::Grok, bin);
        let workdir = tempfile::tempdir().unwrap();

        tokio::time::timeout(
            std::time::Duration::from_secs(30),
            provider.start(StartRequest {
                prompt: "hi".into(),
                options: send_options(workdir.path().to_path_buf(), Some("bogus")),
            }),
        )
        .await
        .expect("prompt timed out")
        .unwrap();

        let sets = logged_config_sets(&log);
        assert!(
            sets.contains(&("model".into(), "grok-4.6".into())),
            "{sets:?}"
        );
        assert!(
            !sets.iter().any(|(id, _)| id == "reasoning_effort"),
            "{sets:?}"
        );
    }

    /// Fake ACP agent for Gemini tests: records its argv (the model flag),
    /// logs every request line, advertises the given approval modes on
    /// `session/new`, and ends each prompt turn immediately.
    #[cfg(unix)]
    fn fake_gemini_agent(with_plan: bool) -> (tempfile::TempDir, String, PathBuf, PathBuf) {
        let dir = tempfile::tempdir().unwrap();
        let script = dir.path().join("fake-gemini");
        let log = dir.path().join("requests.log");
        let argv = dir.path().join("argv.log");
        let plan_mode = if with_plan {
            r#",{"id":"plan","name":"Plan"}"#
        } else {
            ""
        };
        fs::write(
            &script,
            format!(
                "#!/bin/sh\n\
                 printf '%s\\n' \"$*\" > '{}'\n\
                 while IFS= read -r line; do\n\
                 \x20 id=$(printf '%s' \"$line\" | sed -n 's/.*\"id\":\\(\"[^\"]*\"\\|[0-9][0-9]*\\).*/\\1/p')\n\
                 \x20 [ -z \"$id\" ] && continue\n\
                 \x20 printf '%s\\n' \"$line\" >> '{}'\n\
                 \x20 case \"$line\" in\n\
                 \x20   *'\"initialize\"'*)\n\
                 \x20     printf '%s\\n' '{{\"jsonrpc\":\"2.0\",\"id\":'$id',\"result\":{{\"protocolVersion\":1}}}}' ;;\n\
                 \x20   *'\"session/new\"'*)\n\
                 \x20     printf '%s\\n' '{{\"jsonrpc\":\"2.0\",\"id\":'$id',\"result\":{{\"sessionId\":\"gemini-session\",\"modes\":{{\"currentModeId\":\"default\",\"availableModes\":[{{\"id\":\"default\",\"name\":\"Default\"}},{{\"id\":\"autoEdit\",\"name\":\"Auto Edit\"}},{{\"id\":\"yolo\",\"name\":\"YOLO\"}}{plan_mode}]}},\"configOptions\":[]}}}}' ;;\n\
                 \x20   *'\"session/prompt\"'*)\n\
                 \x20     printf '{{\"jsonrpc\":\"2.0\",\"id\":%s,\"result\":{{\"stopReason\":\"end_turn\"}}}}\\n' \"$id\" ;;\n\
                 \x20   *)\n\
                 \x20     printf '{{\"jsonrpc\":\"2.0\",\"id\":%s,\"result\":{{}}}}\\n' \"$id\" ;;\n\
                 \x20 esac\n\
                 done\n",
                argv.display(),
                log.display(),
            ),
        )
        .unwrap();
        fs::set_permissions(&script, std::fs::Permissions::from_mode(0o755)).unwrap();
        (dir, script.to_string_lossy().to_string(), log, argv)
    }

    /// The `modeId` params of every logged `session/set_mode` request.
    #[cfg(unix)]
    fn logged_mode_sets(log: &Path) -> Vec<String> {
        fs::read_to_string(log)
            .unwrap_or_default()
            .lines()
            .filter_map(|l| serde_json::from_str::<serde_json::Value>(l).ok())
            .filter(|v| v["method"] == "session/set_mode")
            .map(|v| {
                v["params"]["modeId"]
                    .as_str()
                    .unwrap_or_default()
                    .to_string()
            })
            .collect()
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn gemini_start_passes_model_flag_and_sets_advertised_mode() {
        let (_dir, bin, log, argv) = fake_gemini_agent(true);
        let provider = AcpProvider::new(AgentKind::Gemini, bin);
        let workdir = tempfile::tempdir().unwrap();
        let mut opts = send_options(workdir.path().to_path_buf(), None);
        opts.model = "gemini-2.5-flash".into();
        opts.permission_mode = "bypass".into();

        let res = tokio::time::timeout(
            std::time::Duration::from_secs(30),
            provider.start(StartRequest {
                prompt: "hi".into(),
                options: opts,
            }),
        )
        .await
        .expect("prompt timed out")
        .unwrap();

        assert_eq!(res.session_id, "gemini-session");
        let args = fs::read_to_string(&argv).unwrap();
        assert!(
            args.contains("--experimental-acp --model gemini-2.5-flash"),
            "{args}"
        );
        assert_eq!(logged_mode_sets(&log), vec!["yolo".to_string()]);
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn gemini_plan_mode_is_sent_when_advertised() {
        let (_dir, bin, log, _argv) = fake_gemini_agent(true);
        let provider = AcpProvider::new(AgentKind::Gemini, bin);
        let workdir = tempfile::tempdir().unwrap();
        let mut opts = send_options(workdir.path().to_path_buf(), None);
        opts.interaction_mode = "plan".into();

        tokio::time::timeout(
            std::time::Duration::from_secs(30),
            provider.start(StartRequest {
                prompt: "hi".into(),
                options: opts,
            }),
        )
        .await
        .expect("prompt timed out")
        .unwrap();

        assert_eq!(logged_mode_sets(&log), vec!["plan".to_string()]);
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn gemini_skips_mode_the_agent_did_not_advertise() {
        let (_dir, bin, log, _argv) = fake_gemini_agent(false);
        let provider = AcpProvider::new(AgentKind::Gemini, bin);
        let workdir = tempfile::tempdir().unwrap();
        let mut opts = send_options(workdir.path().to_path_buf(), None);
        opts.interaction_mode = "plan".into();

        tokio::time::timeout(
            std::time::Duration::from_secs(30),
            provider.start(StartRequest {
                prompt: "hi".into(),
                options: opts,
            }),
        )
        .await
        .expect("prompt timed out")
        .unwrap();

        assert!(logged_mode_sets(&log).is_empty());
    }

    /// Fake Antigravity agent: advertises family, thought, and mode selects
    /// plus the same session modes, and logs every request.
    #[cfg(unix)]
    fn fake_agy_agent() -> (tempfile::TempDir, String, PathBuf) {
        let dir = tempfile::tempdir().unwrap();
        let script = dir.path().join("fake-agy");
        let log = dir.path().join("requests.log");
        fs::write(
            &script,
            format!(
                "#!/bin/sh\n\
                 while IFS= read -r line; do\n\
                 \x20 id=$(printf '%s' \"$line\" | sed -n 's/.*\"id\":\\(\"[^\"]*\"\\|[0-9][0-9]*\\).*/\\1/p')\n\
                 \x20 [ -z \"$id\" ] && continue\n\
                 \x20 printf '%s\\n' \"$line\" >> '{}'\n\
                 \x20 case \"$line\" in\n\
                 \x20   *'\"initialize\"'*)\n\
                 \x20     printf '%s\\n' '{{\"jsonrpc\":\"2.0\",\"id\":'$id',\"result\":{{\"protocolVersion\":1}}}}' ;;\n\
                 \x20   *'\"session/new\"'*)\n\
                 \x20     printf '%s\\n' '{{\"jsonrpc\":\"2.0\",\"id\":'$id',\"result\":{{\"sessionId\":\"agy-session\",\"modes\":{{\"currentModeId\":\"default\",\"availableModes\":[{{\"id\":\"default\",\"name\":\"Default\"}},{{\"id\":\"accept-edits\",\"name\":\"Accept edits\"}},{{\"id\":\"auto\",\"name\":\"Auto\"}},{{\"id\":\"plan\",\"name\":\"Plan\"}}]}},\"configOptions\":[{{\"id\":\"model\",\"name\":\"Model\",\"type\":\"select\",\"currentValue\":\"gemini-helium\",\"options\":[{{\"value\":\"gemini-helium\",\"name\":\"Helium\"}},{{\"value\":\"gemini-4-hydrogen\",\"name\":\"Hydrogen\"}}]}},{{\"id\":\"thought_level\",\"name\":\"Thinking\",\"type\":\"select\",\"currentValue\":\"high\",\"options\":[{{\"value\":\"low\",\"name\":\"Low\"}},{{\"value\":\"medium\",\"name\":\"Medium\"}},{{\"value\":\"high\",\"name\":\"High\"}},{{\"value\":\"xhigh\",\"name\":\"Extra\"}}]}},{{\"id\":\"mode\",\"name\":\"Mode\",\"type\":\"select\",\"currentValue\":\"default\",\"options\":[{{\"value\":\"default\",\"name\":\"Default\"}},{{\"value\":\"accept-edits\",\"name\":\"Accept edits\"}},{{\"value\":\"auto\",\"name\":\"Auto\"}},{{\"value\":\"plan\",\"name\":\"Plan\"}}]}}]}}}}' ;;\n\
                 \x20   *'\"session/prompt\"'*)\n\
                 \x20     printf '%s\\n' '{{\"jsonrpc\":\"2.0\",\"id\":'$id',\"result\":{{\"stopReason\":\"end_turn\",\"usage\":{{\"inputTokens\":10,\"outputTokens\":2,\"totalTokens\":12}}}}}}' ;;\n\
                 \x20   *)\n\
                 \x20     printf '%s\\n' '{{\"jsonrpc\":\"2.0\",\"id\":'$id',\"result\":{{}}}}' ;;\n\
                 \x20 esac\n\
                 done\n",
                log.display()
            ),
        )
        .unwrap();
        fs::set_permissions(&script, std::fs::Permissions::from_mode(0o755)).unwrap();
        (dir, script.to_string_lossy().to_string(), log)
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn agy_start_sets_family_thought_and_mode() {
        let (_dir, bin, log) = fake_agy_agent();
        let provider = AcpProvider::new(AgentKind::Antigravity, bin);
        let workdir = tempfile::tempdir().unwrap();
        let mut opts = send_options(workdir.path().to_path_buf(), Some("medium"));
        opts.model = "gemini-helium-low".into();
        opts.permission_mode = "bypass".into();

        let res = tokio::time::timeout(
            std::time::Duration::from_secs(30),
            provider.start(StartRequest {
                prompt: "hi".into(),
                options: opts,
            }),
        )
        .await
        .expect("prompt timed out")
        .unwrap();

        assert_eq!(res.session_id, "agy-session");
        let sets = logged_config_sets(&log);
        assert!(
            sets.contains(&("model".into(), "gemini-helium".into())),
            "{sets:?}"
        );
        assert!(
            sets.iter()
                .any(|(id, value)| id == "thought_level" && value == "medium"),
            "{sets:?}"
        );
        assert!(sets.contains(&("mode".into(), "auto".into())), "{sets:?}");
        assert_eq!(logged_mode_sets(&log), vec!["auto".to_string()]);
        let usage = res.usage.expect("usage");
        assert!(usage.per_turn);
        assert_eq!(usage.input_tokens, 10);
    }

    /// Fake ACP agent for session/load tests: logs every request line,
    /// reports the `loadSession` capability per `capable`, and answers
    /// `session/load` with either an empty result or a JSON-RPC error.
    #[cfg(unix)]
    fn fake_acp_agent_load(capable: bool, load_ok: bool) -> (tempfile::TempDir, String, PathBuf) {
        let dir = tempfile::tempdir().unwrap();
        let script = dir.path().join("fake-agent");
        let log = dir.path().join("requests.log");
        let load_result = if load_ok {
            r#""result":{"configOptions":[]}"#
        } else {
            r#""error":{"code":-32602,"message":"unknown session"}"#
        };
        fs::write(
            &script,
            format!(
                "#!/bin/sh\n\
                 while IFS= read -r line; do\n\
                 \x20 id=$(printf '%s' \"$line\" | sed -n 's/.*\"id\":\\(\"[^\"]*\"\\|[0-9][0-9]*\\).*/\\1/p')\n\
                 \x20 [ -z \"$id\" ] && continue\n\
                 \x20 printf '%s\\n' \"$line\" >> '{}'\n\
                 \x20 case \"$line\" in\n\
                 \x20   *'\"initialize\"'*)\n\
                 \x20     printf '%s\\n' '{{\"jsonrpc\":\"2.0\",\"id\":'$id',\"result\":{{\"protocolVersion\":1,\"agentCapabilities\":{{\"loadSession\":{capable}}}}}}}' ;;\n\
                 \x20   *'\"session/load\"'*)\n\
                 \x20     printf '%s\\n' '{{\"jsonrpc\":\"2.0\",\"id\":'$id',{load_result}}}' ;;\n\
                 \x20   *'\"session/new\"'*)\n\
                 \x20     printf '%s\\n' '{{\"jsonrpc\":\"2.0\",\"id\":'$id',\"result\":{{\"sessionId\":\"new-session\",\"configOptions\":[]}}}}' ;;\n\
                 \x20   *'\"session/prompt\"'*)\n\
                 \x20     printf '{{\"jsonrpc\":\"2.0\",\"id\":%s,\"result\":{{\"stopReason\":\"end_turn\"}}}}\\n' \"$id\" ;;\n\
                 \x20   *)\n\
                 \x20     printf '{{\"jsonrpc\":\"2.0\",\"id\":%s,\"result\":{{}}}}\\n' \"$id\" ;;\n\
                 \x20 esac\n\
                 done\n",
                log.display(),
            ),
        )
        .unwrap();
        fs::set_permissions(&script, std::fs::Permissions::from_mode(0o755)).unwrap();
        (dir, script.to_string_lossy().to_string(), log)
    }

    #[cfg(unix)]
    fn logged_methods(log: &Path) -> Vec<String> {
        fs::read_to_string(log)
            .unwrap_or_default()
            .lines()
            .filter_map(|l| serde_json::from_str::<serde_json::Value>(l).ok())
            .filter_map(|v| v["method"].as_str().map(str::to_string))
            .collect()
    }

    #[cfg(unix)]
    async fn send_with_stored_session(bin: &str) -> (SendResponse, Arc<Mutex<Vec<String>>>) {
        let provider = AcpProvider::new(AgentKind::Devin, bin.to_string());
        let workdir = tempfile::tempdir().unwrap();
        let sessions = Arc::new(Mutex::new(Vec::<String>::new()));
        let mut opts = send_options(workdir.path().to_path_buf(), None);
        let recorded = sessions.clone();
        opts.session_callback = Some(Arc::new(move |sid: String| {
            let recorded = recorded.clone();
            Box::pin(async move { recorded.lock().await.push(sid) })
                as Pin<Box<dyn Future<Output = ()> + Send>>
        }));
        let res = tokio::time::timeout(
            std::time::Duration::from_secs(30),
            provider.send(SendRequest {
                session_id: "stored-session".into(),
                prompt: "hi".into(),
                options: opts,
            }),
        )
        .await
        .expect("send timed out")
        .unwrap();
        (res, sessions)
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn send_without_load_capability_starts_new_session() {
        let (_dir, bin, log) = fake_acp_agent_load(false, true);
        let (_res, sessions) = send_with_stored_session(&bin).await;
        let methods = logged_methods(&log);
        assert!(methods.contains(&"session/new".to_string()), "{methods:?}");
        assert!(
            !methods.contains(&"session/load".to_string()),
            "{methods:?}"
        );
        assert_eq!(*sessions.lock().await, vec!["new-session".to_string()]);
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn send_falls_back_when_session_load_fails() {
        let (_dir, bin, log) = fake_acp_agent_load(true, false);
        let (_res, sessions) = send_with_stored_session(&bin).await;
        let methods = logged_methods(&log);
        assert!(methods.contains(&"session/load".to_string()), "{methods:?}");
        assert!(methods.contains(&"session/new".to_string()), "{methods:?}");
        assert_eq!(*sessions.lock().await, vec!["new-session".to_string()]);
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn send_reuses_session_when_load_succeeds() {
        let (_dir, bin, log) = fake_acp_agent_load(true, true);
        let (_res, sessions) = send_with_stored_session(&bin).await;
        let methods = logged_methods(&log);
        assert!(methods.contains(&"session/load".to_string()), "{methods:?}");
        assert!(!methods.contains(&"session/new".to_string()), "{methods:?}");
        assert!(sessions.lock().await.is_empty());
    }

    #[cfg(unix)]
    fn stdio_mcp_server(name: &str) -> crate::mcp::McpServerConfig {
        crate::mcp::McpServerConfig {
            name: name.into(),
            enabled: true,
            transport: "stdio".into(),
            command: "npx".into(),
            args: vec!["-y".into(), "pkg".into()],
            env: Default::default(),
            url: String::new(),
            headers: Default::default(),
        }
    }

    /// The `mcpServers` array on the logged `session/new` request.
    #[cfg(unix)]
    fn logged_mcp_servers(log: &Path) -> serde_json::Value {
        fs::read_to_string(log)
            .unwrap_or_default()
            .lines()
            .filter_map(|l| serde_json::from_str::<serde_json::Value>(l).ok())
            .find(|v| v["method"] == "session/new")
            .map(|v| v["params"]["mcpServers"].clone())
            .unwrap_or(serde_json::Value::Null)
    }

    /// ACP agents get enabled MCP servers on `session/new`; stdio is
    /// mandatory so it survives the capability filter even when the agent
    /// advertises no remote transports.
    #[tokio::test]
    #[cfg(unix)]
    async fn mcp_servers_reach_session_new() {
        let (_dir, bin, log) = fake_acp_agent_load(false, true);
        let provider = AcpProvider::new(AgentKind::Grok, bin);
        let workdir = tempfile::tempdir().unwrap();
        let mut opts = send_options(workdir.path().to_path_buf(), None);
        let mut disabled = stdio_mcp_server("off");
        disabled.enabled = false;
        opts.mcp_servers = vec![stdio_mcp_server("tools"), disabled];

        tokio::time::timeout(
            std::time::Duration::from_secs(30),
            provider.start(StartRequest {
                prompt: "hi".into(),
                options: opts,
            }),
        )
        .await
        .expect("prompt timed out")
        .unwrap();

        let servers = logged_mcp_servers(&log);
        assert_eq!(servers.as_array().map(Vec::len), Some(1), "{servers}");
        assert_eq!(servers[0]["name"], "tools");
        assert_eq!(servers[0]["command"], "npx");
    }

    /// Devin's own config file carries its MCP list; the ACP field stays
    /// empty so the two channels cannot double-register a server.
    #[tokio::test]
    #[cfg(unix)]
    async fn devin_skips_acp_mcp_servers() {
        let (_dir, bin, log) = fake_acp_agent_load(false, true);
        let provider = AcpProvider::new(AgentKind::Devin, bin);
        let workdir = tempfile::tempdir().unwrap();
        let mut opts = send_options(workdir.path().to_path_buf(), None);
        opts.mcp_servers = vec![stdio_mcp_server("tools")];

        tokio::time::timeout(
            std::time::Duration::from_secs(30),
            provider.start(StartRequest {
                prompt: "hi".into(),
                options: opts,
            }),
        )
        .await
        .expect("prompt timed out")
        .unwrap();

        let servers = logged_mcp_servers(&log);
        assert_eq!(servers.as_array().map(Vec::len), Some(0), "{servers}");
    }

    #[test]
    fn permission_rules_split_on_commas_and_newlines() {
        assert_eq!(
            parse_permission_rules(Some("Exec(curl), Fetch(**)\nRead(src/**)\r\n,\t")),
            vec!["Exec(curl)", "Fetch(**)", "Read(src/**)"]
        );
        assert!(parse_permission_rules(None).is_empty());
        assert!(parse_permission_rules(Some("  ,\n")).is_empty());
    }

    #[test]
    fn merge_permission_rules_preserves_user_config() {
        let mut config = serde_json::json!({
            "agent": {"model": "x"},
            "permissions": {
                "allow": ["Exec(git status)"],
                "deny": ["Exec(rm)"]
            }
        });
        assert!(merge_permission_rules(
            &mut config,
            &["Exec(curl)".into(), "Exec(git status)".into()]
        ));
        assert_eq!(
            config["permissions"]["allow"],
            serde_json::json!(["Exec(git status)", "Exec(curl)"])
        );
        assert_eq!(
            config["permissions"]["deny"],
            serde_json::json!(["Exec(rm)"])
        );
        assert_eq!(config["agent"]["model"], "x");
    }

    #[test]
    fn merge_permission_rules_rejects_non_object_permissions() {
        let mut config = serde_json::json!({"permissions": "oops"});
        assert!(!merge_permission_rules(&mut config, &["Exec(ls)".into()]));
        assert_eq!(config["permissions"], "oops");
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn permission_config_merges_allowlist_and_mirrors_root() {
        let root = tempfile::tempdir().unwrap();
        let devin = root.path().join("devin");
        fs::create_dir(&devin).unwrap();
        fs::write(
            devin.join("config.json"),
            r#"{"agent":{"model":"x"},"permissions":{"allow":["Exec(git status)"],"deny":["Exec(rm)"]}}"#,
        )
        .unwrap();
        fs::create_dir(devin.join("skills")).unwrap();
        fs::create_dir(root.path().join("otherapp")).unwrap();

        let (temp, _real) =
            write_devin_config_root(root.path(), &["Exec(curl)".into(), "Fetch(**)".into()], &[])
                .await
                .unwrap()
                .unwrap();
        let xdg = temp.path();

        let written: serde_json::Value =
            serde_json::from_str(&fs::read_to_string(xdg.join("devin/config.json")).unwrap())
                .unwrap();
        assert_eq!(written["agent"]["model"], "x");
        assert_eq!(
            written["permissions"]["deny"],
            serde_json::json!(["Exec(rm)"])
        );
        assert_eq!(
            written["permissions"]["allow"],
            serde_json::json!(["Exec(git status)", "Exec(curl)", "Fetch(**)"])
        );

        assert!(xdg
            .join("devin/skills")
            .symlink_metadata()
            .unwrap()
            .file_type()
            .is_symlink());
        assert!(xdg
            .join("otherapp")
            .symlink_metadata()
            .unwrap()
            .file_type()
            .is_symlink());
        assert!(!xdg
            .join("devin/config.json")
            .symlink_metadata()
            .unwrap()
            .file_type()
            .is_symlink());
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn permission_config_skips_unmergeable_user_config() {
        let root = tempfile::tempdir().unwrap();
        let devin = root.path().join("devin");
        fs::create_dir(&devin).unwrap();
        fs::write(devin.join("config.json"), b"// jsonc comment").unwrap();
        assert!(
            write_devin_config_root(root.path(), &["Exec(ls)".into()], &[])
                .await
                .unwrap()
                .is_none()
        );
    }

    /// A devinorium entry overrides the same-named user entry while
    /// user-only entries survive untouched; `config.json` is left alone
    /// when no permission rules are in play.
    #[tokio::test]
    #[cfg(unix)]
    async fn mcp_config_merges_with_user_file() {
        let root = tempfile::tempdir().unwrap();
        let devin = root.path().join("devin");
        fs::create_dir(&devin).unwrap();
        fs::write(
            devin.join("mcp_config.json"),
            r#"{"mcpServers":{"mine":{"url":"https://a"},"other":{"command":"x"}}}"#,
        )
        .unwrap();
        fs::write(devin.join("config.json"), r#"{"agent":{"model":"x"}}"#).unwrap();

        let (temp, _real) = write_devin_config_root(root.path(), &[], &[stdio_mcp_server("mine")])
            .await
            .unwrap()
            .unwrap();
        let written: serde_json::Value = serde_json::from_str(
            &fs::read_to_string(temp.path().join("devin/mcp_config.json")).unwrap(),
        )
        .unwrap();
        assert_eq!(written["mcpServers"]["mine"]["command"], "npx");
        assert_eq!(written["mcpServers"]["other"]["command"], "x");
        // config.json was not rewritten — it stays a symlink to the real one.
        assert!(temp
            .path()
            .join("devin/config.json")
            .symlink_metadata()
            .unwrap()
            .file_type()
            .is_symlink());
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn devin_config_root_noop_without_rules_or_mcp() {
        let root = tempfile::tempdir().unwrap();
        assert!(write_devin_config_root(root.path(), &[], &[])
            .await
            .unwrap()
            .is_none());
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn agent_config_env_only_for_devin_with_rules() {
        let mut opts = send_options(std::env::temp_dir(), None);
        let devin = AcpProvider::new(AgentKind::Devin, "devin".into());
        let grok = AcpProvider::new(AgentKind::Grok, "grok".into());

        opts.permissions = None;
        let (env, cfg) = devin.agent_config_env(&opts).await.unwrap();
        assert!(env.is_empty() && cfg.is_none());

        opts.permissions = Some("Exec(ls)".into());
        let (env, cfg) = grok.agent_config_env(&opts).await.unwrap();
        assert!(env.is_empty() && cfg.is_none());

        let (env, cfg) = devin.agent_config_env(&opts).await.unwrap();
        assert_eq!(env.len(), 1);
        assert!(env[0].starts_with("XDG_CONFIG_HOME="));
        assert!(cfg.is_some());
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn fallback_to_temp_when_working_dir_not_writable() {
        let root = tempfile::tempdir().unwrap();
        let locked = root.path().join("locked");
        fs::create_dir(&locked).unwrap();
        fs::set_permissions(&locked, std::fs::Permissions::from_mode(0o555)).unwrap();

        let dir = ensure_writable_attachment_dir(&locked).await.unwrap();
        assert!(dir.starts_with(std::env::temp_dir()));

        fs::set_permissions(&locked, std::fs::Permissions::from_mode(0o755)).unwrap();
    }

    #[tokio::test]
    async fn image_attachment_produces_image_block() {
        let root = tempfile::tempdir().unwrap();
        let png = vec![0x89, 0x50, 0x4e, 0x47];
        let attachments = vec![Attachment {
            filename: "pixel.png".into(),
            mime: "image/png".into(),
            data: png.clone(),
        }];

        let (blocks, _staged) = provider()
            .attachment_blocks(&attachments, root.path(), false)
            .await
            .unwrap();

        assert_eq!(blocks.len(), 1);
        let ContentBlock::Image(img) = &blocks[0] else {
            panic!("expected image block, got {:?}", blocks[0]);
        };
        assert_eq!(
            img.data,
            base64::engine::general_purpose::STANDARD.encode(&png)
        );
        assert_eq!(img.mime_type, "image/png");
    }

    #[tokio::test]
    async fn text_attachment_is_written_and_referenced() {
        let root = tempfile::tempdir().unwrap();
        let attachments = vec![Attachment {
            filename: "secret.txt".into(),
            mime: "text/plain".into(),
            data: b"PINEAPPLE".to_vec(),
        }];

        let (blocks, _staged) = provider()
            .attachment_blocks(&attachments, root.path(), false)
            .await
            .unwrap();

        assert_eq!(blocks.len(), 1);
        let ContentBlock::Text(text) = &blocks[0] else {
            panic!("expected text block, got {:?}", blocks[0]);
        };
        assert!(text.text.contains("@"));
        assert!(text.text.contains("secret.txt"));

        let att_dir = root.path().join(".devinorium-attachments");
        let staged_dirs: Vec<_> = fs::read_dir(&att_dir).unwrap().flatten().collect();
        assert_eq!(staged_dirs.len(), 1);
        let entries: Vec<_> = fs::read_dir(staged_dirs[0].path())
            .unwrap()
            .flatten()
            .collect();
        assert_eq!(entries.len(), 1);
        let content = fs::read_to_string(entries[0].path()).unwrap();
        assert_eq!(content, "PINEAPPLE");
    }

    #[tokio::test]
    async fn staged_dir_is_removed_when_guard_drops() {
        let root = tempfile::tempdir().unwrap();
        let attachments = vec![Attachment {
            filename: "a.txt".into(),
            mime: "text/plain".into(),
            data: b"x".to_vec(),
        }];
        let (_, staged) = provider()
            .attachment_blocks(&attachments, root.path(), false)
            .await
            .unwrap();
        let parent = root.path().join(".devinorium-attachments");
        assert!(parent.is_dir());
        drop(staged);
        // The turn subdir is removed and the emptied parent goes with it.
        assert!(!parent.exists());
    }

    #[tokio::test]
    async fn empty_attachments_returns_empty_blocks() {
        let (blocks, _) = provider()
            .attachment_blocks(&[], std::env::temp_dir().as_path(), false)
            .await
            .unwrap();
        assert!(blocks.is_empty());
    }

    #[tokio::test]
    async fn svg_attachment_is_written_not_embedded() {
        let root = tempfile::tempdir().unwrap();
        let svg = b"<svg></svg>".to_vec();
        let attachments = vec![Attachment {
            filename: "icon.svg".into(),
            mime: "image/svg+xml".into(),
            data: svg,
        }];

        let (blocks, _staged) = provider()
            .attachment_blocks(&attachments, root.path(), false)
            .await
            .unwrap();

        assert_eq!(blocks.len(), 1);
        assert!(
            matches!(blocks[0], ContentBlock::Text(_)),
            "SVG files should be written as text attachments, got {:?}",
            blocks[0]
        );
    }

    #[tokio::test]
    async fn multiple_attachments_use_unique_names() {
        let root = tempfile::tempdir().unwrap();
        let attachments = vec![
            Attachment {
                filename: "a.txt".into(),
                mime: "text/plain".into(),
                data: b"first".to_vec(),
            },
            Attachment {
                filename: "a.txt".into(),
                mime: "text/plain".into(),
                data: b"second".to_vec(),
            },
        ];

        let (blocks, _staged) = provider()
            .attachment_blocks(&attachments, root.path(), false)
            .await
            .unwrap();

        assert_eq!(blocks.len(), 2);
        let ContentBlock::Text(first) = &blocks[0] else {
            panic!("expected text block");
        };
        let ContentBlock::Text(second) = &blocks[1] else {
            panic!("expected text block");
        };

        assert_ne!(first.text, second.text);

        let att_dir = root.path().join(".devinorium-attachments");
        let staged_dirs: Vec<_> = fs::read_dir(&att_dir).unwrap().flatten().collect();
        assert_eq!(staged_dirs.len(), 1);
        let entries: Vec<_> = fs::read_dir(staged_dirs[0].path())
            .unwrap()
            .flatten()
            .collect();
        assert_eq!(entries.len(), 2);
    }
}
