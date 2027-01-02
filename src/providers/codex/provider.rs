//! Codex provider: drives `codex app-server --stdio`, the JSON-RPC transport
//! built into the Codex CLI.
//!
//! One child process is spawned per prompt turn, matching the ACP provider's
//! model. New conversations open with `thread/start`, follow-ups reopen the
//! same thread with `thread/resume` (`excludeTurns`, so no history is
//! replayed) using `thread.id` from that result, and each message runs as a
//! `turn/start` whose notifications stream back until `turn/completed`.
//! `sessionId` is the session-tree root, not the id a follow-up resumes.

use std::path::Path;
use std::sync::atomic::Ordering;

use async_trait::async_trait;
use serde_json::{json, Value};

use super::approvals::{handle_server_request, thread_config_for, ServerRequestResponse};
use super::events::TurnTranslator;
use super::rpc::{AppServer, ServerEvent};
use super::wire::{ThreadResponse, Turn, TurnResponse};
use crate::providers::acp::provider::{ensure_writable_attachment_dir, StagedAttachments};
use crate::providers::{
    apply_interaction_mode_prefix, collect_text, collect_thinking, title_from_prompt, MessagePart,
    ModelInfo, Provider, SendOptions, SendRequest, SendResponse, StartRequest, StartResponse,
    UsageSnapshot,
};

/// Provider id used in the registry, user settings, and thread rows.
pub const PROVIDER_ID: &str = "codex";

pub struct CodexProvider {
    bin: String,
    launch_args: Vec<String>,
    env: Vec<(String, String)>,
    custom_models: Vec<ModelInfo>,
    instance_id: String,
    display_name: String,
}

impl CodexProvider {
    pub fn new(bin: String) -> Self {
        Self::with_environment(
            bin,
            Vec::new(),
            Vec::new(),
            Vec::new(),
            PROVIDER_ID.to_string(),
            "Codex CLI".to_string(),
        )
    }

    pub fn with_environment(
        bin: String,
        launch_args: Vec<String>,
        env: Vec<(String, String)>,
        custom_models: Vec<ModelInfo>,
        instance_id: String,
        display_name: String,
    ) -> Self {
        Self {
            bin,
            launch_args,
            env,
            custom_models,
            instance_id,
            display_name,
        }
    }
}

/// Run the `initialize` handshake and send the `initialized` notification.
pub(crate) async fn handshake(server: &AppServer) -> anyhow::Result<()> {
    server
        .request(
            "initialize",
            json!({
                "clientInfo": {
                    "name": "devinorium",
                    "version": env!("CARGO_PKG_VERSION"),
                }
            }),
        )
        .await?;
    server.notify("initialized").await?;
    Ok(())
}

struct PromptResult {
    session_id: String,
    parts: Vec<MessagePart>,
    usage: Option<UsageSnapshot>,
}

impl CodexProvider {
    /// Pick the model for a new turn. Models the installed CLI does not
    /// advertise are dropped with a warning so codex uses its own configured model.
    async fn resolve_model(&self, options: &SendOptions) -> Option<String> {
        let requested = options.model.trim().to_string();
        if requested.is_empty() || requested == "default" {
            return None;
        }

        let known = super::models::known_models_with_launch(
            &self.bin,
            &options.working_dir,
            &self.env,
            &self.launch_args,
        )
        .await
        .map(|models| {
            models
                .into_iter()
                .map(|model| model.id)
                .filter(|id| !id.is_empty())
                .collect::<std::collections::HashSet<_>>()
        });
        match known {
            // The catalog loaded: only forward models codex knows.
            Some(known) if !known.contains(&requested) => {
                tracing::warn!(
                    model = %requested,
                    "model not in codex model list, falling back to the CLI default"
                );
                None
            }
            Some(_) => Some(requested),
            // The catalog could not be fetched: trust the configured value.
            None => Some(requested),
        }
    }

    /// Pick the reasoning effort for a new turn. When the model catalog is
    /// reachable, the requested value must match one of the model's
    /// advertised efforts (aliases like `extra_high` are normalized to
    /// `xhigh`); otherwise it is dropped so the model's default applies.
    /// When the catalog cannot be fetched the request is forwarded as-is.
    async fn resolve_reasoning(
        &self,
        options: &SendOptions,
        model: Option<&str>,
    ) -> Option<String> {
        let requested = options.reasoning_effort.as_deref()?.trim();
        if requested.is_empty() {
            return None;
        }
        let requested_norm = normalize_effort(requested);

        let Some(models) = super::models::known_models_with_launch(
            &self.bin,
            &options.working_dir,
            &self.env,
            &self.launch_args,
        )
        .await
        else {
            return Some(requested.to_string());
        };
        let Some(model) = model else {
            return Some(requested.to_string());
        };
        let Some(info) = models.iter().find(|m| m.id == model) else {
            return Some(requested.to_string());
        };

        match info
            .supported_reasoning_efforts
            .iter()
            .find(|e| normalize_effort(e) == requested_norm)
        {
            Some(e) => Some(e.clone()),
            None => {
                tracing::warn!(
                    model = %model,
                    effort = %requested,
                    "reasoning effort not in codex model list, using the model default"
                );
                None
            }
        }
    }

    /// Open or reopen a codex thread. A failed resume must stay visible: a
    /// fresh thread would receive only the latest prompt and silently lose
    /// the conversation context the caller expects to continue.
    async fn open_thread(
        &self,
        server: &AppServer,
        options: &SendOptions,
        session: Option<&str>,
        model: Option<&str>,
    ) -> anyhow::Result<String> {
        let isolated = options
            .isolated
            .as_ref()
            .is_some_and(|launch| !launch.pending);
        let config = thread_config_for(&options.permission_mode, isolated);
        let cwd = if isolated {
            std::borrow::Cow::Owned("/work".to_string())
        } else {
            options.working_dir.to_string_lossy()
        };
        let mut params = json!({
            "cwd": cwd,
            "approvalPolicy": config.approval_policy,
            "sandbox": config.sandbox,
            "approvalsReviewer": config.approvals_reviewer,
        });
        if let Some(model) = model {
            params["model"] = json!(model);
        }

        if let Some(thread_id) = session {
            let mut resume = params.clone();
            resume["threadId"] = json!(thread_id);
            resume["excludeTurns"] = json!(true);
            match server.request("thread/resume", resume).await {
                Ok(result) => {
                    let resp: ThreadResponse = serde_json::from_value(result)?;
                    return Ok(resp.thread.id);
                }
                Err(e) => {
                    anyhow::bail!(
                        "failed to resume Codex thread {thread_id}; refusing to start a fresh thread because that would lose conversation context: {e}"
                    );
                }
            }
        }

        let result = server.request("thread/start", params).await?;
        let resp: ThreadResponse = serde_json::from_value(result)?;
        Ok(resp.thread.id)
    }

    /// Build the `turn/start` input items: the prompt text (with the mode
    /// prefix), file references for non-image attachments, and `localImage`
    /// items for images. The returned guard removes the staging dir when
    /// the turn ends.
    async fn build_input(
        &self,
        options: &SendOptions,
        prompt: &str,
    ) -> anyhow::Result<(Vec<Value>, StagedAttachments)> {
        let prompt = apply_interaction_mode_prefix(prompt.to_string(), &options.interaction_mode);
        let mut input = vec![json!({ "type": "text", "text": prompt })];

        if options.attachments.is_empty() {
            return Ok((input, StagedAttachments::none()));
        }
        let att_dir = ensure_writable_attachment_dir(&options.working_dir).await?;
        let staged = StagedAttachments::new(att_dir.clone());
        let isolated = options
            .isolated
            .as_ref()
            .is_some_and(|launch| !launch.pending);
        for (i, att) in options.attachments.iter().enumerate() {
            let name = format!("{}_{}", i, sanitize_filename(&att.filename));
            let path = att_dir.join(&name);
            tokio::fs::write(&path, &att.data).await?;
            let shown = if isolated {
                crate::isolated_workspace::display_path(&options.working_dir, &path).ok_or_else(
                    || anyhow::anyhow!("could not stage the attachment inside the workspace"),
                )?
            } else {
                path.clone()
            };
            if att.mime.starts_with("image/") && !att.mime.ends_with("svg+xml") {
                input.push(json!({ "type": "localImage", "path": shown.to_string_lossy() }));
            } else {
                input.push(json!({
                    "type": "text",
                    "text": format!(
                        "\n\n[Attachment {}: {} ({} bytes)]\n@{}\n",
                        i, att.filename, att.data.len(), shown.display()
                    ),
                }));
            }
        }
        Ok((input, staged))
    }

    async fn run_prompt(
        &self,
        options: &SendOptions,
        session: Option<&str>,
        prompt: String,
    ) -> anyhow::Result<PromptResult> {
        let isolated = options
            .isolated
            .as_ref()
            .filter(|launch| !launch.pending)
            .cloned();
        let (mcp_env, mcp_home) = super::mcp::codex_home_env(&options.mcp_servers).await?;
        if let (Some(launch), Some(home)) = (&isolated, &mcp_home) {
            let _ = crate::isolated_workspace::publish_config(
                &launch.thread_id,
                home.path(),
                "/home/agent/.codex",
            )
            .await;
        }
        let mut process_env = self.env.clone();
        process_env.extend(crate::mcp::orchestration_process_env(&options.mcp_servers));
        if isolated.is_none() {
            process_env.extend(mcp_env);
        }
        let result = self.run_turn(options, session, prompt, process_env).await;
        // The temp CODEX_HOME only exists for the run; entries the child
        // created under it (a new sessions dir, a rewritten auth.json)
        // move back to the real home before the mirror is dropped. On error
        // paths too: a failed turn must not lose a refreshed auth.
        if isolated.is_none() {
            if let Some(ref home) = mcp_home {
                home.sync_back().await;
            }
        }
        result
    }

    async fn run_turn(
        &self,
        options: &SendOptions,
        session: Option<&str>,
        prompt: String,
        mcp_env: Vec<(String, String)>,
    ) -> anyhow::Result<PromptResult> {
        let server = AppServer::spawn_launch(
            &self.bin,
            &options.working_dir,
            &mcp_env,
            &self.launch_args,
            options.isolated.as_ref().filter(|launch| !launch.pending),
        )
        .await?;
        handshake(&server).await?;

        let model = self.resolve_model(options).await;
        let reasoning_effort = self.resolve_reasoning(options, model.as_deref()).await;
        let thread_id = self
            .open_thread(&server, options, session, model.as_deref())
            .await?;

        if session != Some(thread_id.as_str()) {
            if let Some(ref cb) = options.session_callback {
                cb(thread_id.clone()).await;
            }
        }

        let (input, _staged) = self.build_input(options, &prompt).await?;
        let config = thread_config_for(
            &options.permission_mode,
            options
                .isolated
                .as_ref()
                .is_some_and(|launch| !launch.pending),
        );
        let mut turn_params = json!({
            "threadId": thread_id,
            "input": input,
            "approvalPolicy": config.approval_policy,
            "approvalsReviewer": config.approvals_reviewer,
            "sandboxPolicy": config.sandbox_policy,
        });
        if let Some(model) = &model {
            turn_params["model"] = json!(model);
        }
        if let Some(effort) = &reasoning_effort {
            turn_params["effort"] = json!(effort);
        }

        let result = server.request("turn/start", turn_params).await?;
        let turn: Turn = serde_json::from_value::<TurnResponse>(result)?.turn;
        let turn_id = turn.id;

        // When the user cancels, interrupt this thread so a follow-up can
        // resume it. The watcher holds an `AppServer` clone, so it must be
        // aborted when the turn ends. A finished or failed turn would
        // otherwise leak the task and the child process.
        let interrupt_thread = thread_id.clone();
        let cancel_watcher = options.cancel_signal.clone().map(|flag| {
            let server = server.clone();
            let turn_id = turn_id.clone();
            let isolated_thread = options
                .isolated
                .as_ref()
                .filter(|launch| !launch.pending)
                .map(|launch| launch.thread_id.clone());
            tokio::spawn(async move {
                while !flag.load(Ordering::SeqCst) {
                    tokio::time::sleep(std::time::Duration::from_millis(50)).await;
                }
                if let Some(thread_id) = isolated_thread {
                    crate::isolated_workspace::kill_agent(&thread_id).await;
                }
                // Fire and forget: the reply is irrelevant and awaiting it
                // would keep the child alive for the request timeout.
                let _ = server
                    .send_untracked(
                        "turn/interrupt",
                        json!({ "threadId": interrupt_thread, "turnId": turn_id }),
                    )
                    .await;
            })
        });
        let _cancel_guard = AbortOnDrop(cancel_watcher);

        let mut translator = TurnTranslator::new();
        let mut parts = Vec::new();
        let part_callback = options.part_callback.clone();

        let completed_turn = loop {
            match server.next_event().await {
                ServerEvent::Notification { method, params } => {
                    // A notification `threadId` can belong to a subagent or
                    // another thread in the session tree. Adopting it would
                    // make the next follow-up resume the wrong thread.
                    if let Some(tid) = params
                        .get("threadId")
                        .and_then(Value::as_str)
                        .filter(|s| !s.is_empty())
                    {
                        if tid != thread_id {
                            continue;
                        }
                    }
                    // Ignore stale notifications from other turns (e.g. a
                    // replayed item after resume). `turn/completed` has no
                    // top-level turnId; the nested turn id is checked below.
                    if let Some(tid) = params.get("turnId").and_then(Value::as_str) {
                        if tid != turn_id {
                            continue;
                        }
                    }
                    match method.as_str() {
                        "turn/completed" => {
                            let turn: Option<Turn> = params
                                .get("turn")
                                .and_then(|t| serde_json::from_value(t.clone()).ok());
                            match turn {
                                Some(t) if t.id == turn_id => break t,
                                _ => continue,
                            }
                        }
                        "error" => {
                            tracing::warn!(params = %params, "codex app-server error notification");
                        }
                        _ => {
                            if let Some(event) = translator.apply(&method, &params, &mut parts) {
                                if let Some(cb) = &part_callback {
                                    cb(event);
                                }
                            }
                        }
                    }
                }
                ServerEvent::Request { id, method, params } => {
                    let response = handle_server_request(
                        &method,
                        &params,
                        options.permission_callback.as_ref(),
                        options.ask_callback.as_ref(),
                    )
                    .await;
                    let write = match response {
                        ServerRequestResponse::Result(v) => server.respond(id, v).await,
                        ServerRequestResponse::MethodNotFound => {
                            server.respond_error(id, "unsupported request").await
                        }
                    };
                    if let Err(e) = write {
                        tracing::warn!(method = %method, error = %e, "failed to answer codex request");
                    }
                }
                ServerEvent::Closed => {
                    anyhow::bail!("codex app-server exited before the turn completed")
                }
            }
        };

        // Release the thread writer so a later app-server process can resume
        // it. The lock is not dropped when the child exits.
        let _ = server
            .request("thread/unsubscribe", json!({ "threadId": thread_id }))
            .await;

        if completed_turn.status == "failed" {
            let message = completed_turn
                .error
                .map(|e| e.message)
                .filter(|m| !m.is_empty())
                .unwrap_or_else(|| "codex turn failed".to_string());
            anyhow::bail!(message);
        }

        Ok(PromptResult {
            session_id: thread_id,
            parts,
            usage: translator.usage,
        })
    }
}

/// Abort a spawned task when the enclosing scope exits, whichever way it
/// exits. Used for the cancel watcher: without this, a completed turn leaves
/// the watcher looping forever on an `AppServer` clone and the child
/// process never dies.
struct AbortOnDrop(Option<tokio::task::JoinHandle<()>>);

impl Drop for AbortOnDrop {
    fn drop(&mut self) {
        if let Some(h) = self.0.take() {
            h.abort();
        }
    }
}

fn sanitize_filename(name: &str) -> String {
    crate::providers::acp::content::sanitize(name)
}

/// Normalize a reasoning effort value so provider aliases (`extra_high`,
/// `extra-high`, `xhigh`) compare equal.
fn normalize_effort(effort: &str) -> String {
    let s = effort.trim().to_lowercase().replace(['-', '_'], "");
    if s == "extrahigh" {
        "xhigh".into()
    } else {
        s
    }
}

#[async_trait]
impl Provider for CodexProvider {
    fn id(&self) -> &str {
        &self.instance_id
    }

    fn name(&self) -> &str {
        &self.display_name
    }

    async fn list_models(&self) -> anyhow::Result<Vec<ModelInfo>> {
        match super::models::fetch_models_with_args(
            &self.bin,
            Path::new("."),
            &self.env,
            &self.launch_args,
        )
        .await
        {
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
            _ if !self.custom_models.is_empty() => Ok(self.custom_models.clone()),
            Ok(_) | Err(_) => Ok(super::models::static_models()),
        }
    }

    async fn start(&self, req: StartRequest) -> anyhow::Result<StartResponse> {
        let title = title_from_prompt(&req.prompt);
        let result = self.run_prompt(&req.options, None, req.prompt).await?;
        Ok(StartResponse {
            session_id: result.session_id,
            title,
            reply: collect_text(&result.parts),
            thinking: collect_thinking(&result.parts),
            parts: result.parts,
            usage: result.usage,
        })
    }

    async fn send(&self, req: SendRequest) -> anyhow::Result<SendResponse> {
        let result = self
            .run_prompt(&req.options, Some(&req.session_id), req.prompt)
            .await?;
        Ok(SendResponse {
            reply: collect_text(&result.parts),
            thinking: collect_thinking(&result.parts),
            parts: result.parts,
            usage: result.usage,
        })
    }

    async fn health_check(&self) -> anyhow::Result<()> {
        crate::shell_path::prepare_provider_command(&self.bin);
        if which::which(&self.bin).is_err() {
            anyhow::bail!("provider command not found: {}", self.bin);
        }
        let cwd = std::env::temp_dir();
        let server =
            AppServer::spawn_with_args(&self.bin, &cwd, &self.env, &self.launch_args).await?;
        tokio::time::timeout(std::time::Duration::from_secs(15), handshake(&server))
            .await
            .map_err(|_| anyhow::anyhow!("codex app-server handshake timed out"))??;
        Ok(())
    }

    async fn version_info(&self) -> crate::providers::ProviderVersion {
        super::version::check_version(&self.bin, &self.env).await
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::providers::SendOptions;
    use std::path::PathBuf;
    use std::sync::Arc;

    /// A fake `codex` binary that implements just enough of the app-server
    /// protocol for a full prompt round trip. `turn/start` request bodies are
    /// logged to `turn_start.log` in [dir] so tests can assert on them.
    #[cfg(unix)]
    fn fake_codex(dir: &Path) -> PathBuf {
        let path = dir.join("codex");
        let script = r#"#!/bin/sh
echo $$ > "__LOGDIR__/codex.pid"
if [ -n "$CODEX_HOME" ]; then
  echo "$CODEX_HOME" > "__LOGDIR__/codex_home.txt"
  cp "$CODEX_HOME/config.toml" "__LOGDIR__/codex_config.toml"
fi
id_of() { printf '%s' "$1" | sed -n 's/.*"id":\([0-9]*\).*/\1/p'; }
while IFS= read -r line; do
  case "$line" in
    *'"method":"initialize"'*)
      id=$(id_of "$line")
      printf '{"id":%s,"result":{"userAgent":"fake"}}\n' "$id"
      ;;
    *'"method":"thread/start"'*|*'"method":"thread/resume"'*)
      id=$(id_of "$line")
      printf '{"id":%s,"result":{"thread":{"id":"th-1","cliVersion":"0","createdAt":0,"cwd":"/tmp","ephemeral":false,"modelProvider":"openai","preview":"","projectId":"","sessionId":"","source":"","status":"","turns":[],"updatedAt":0}}}\n' "$id"
      ;;
    *'"method":"turn/start"'*)
      id=$(id_of "$line")
      printf '%s\n' "$line" >> "__LOGDIR__/turn_start.log"
      printf '{"id":%s,"result":{"turn":{"id":"tu-1","items":[],"status":"inProgress"}}}\n' "$id"
      printf '%s\n' '{"method":"thread/started","params":{"thread":{"id":"th-1","sessionId":"roll-9"}}}'
      printf '%s\n' '{"method":"item/agentMessage/delta","params":{"threadId":"roll-9","turnId":"tu-1","itemId":"x","delta":"XXX"}}'
      printf '%s\n' '{"method":"item/agentMessage/delta","params":{"threadId":"th-1","turnId":"tu-1","itemId":"m1","delta":"Hel"}}'
      printf '%s\n' '{"method":"item/agentMessage/delta","params":{"threadId":"th-1","turnId":"tu-1","itemId":"m1","delta":"lo"}}'
      printf '%s\n' '{"method":"item/started","params":{"threadId":"th-1","turnId":"tu-1","startedAtMs":0,"item":{"id":"c1","type":"commandExecution","command":"echo hi","commandActions":[],"cwd":"/tmp","status":"inProgress"}}}'
      printf '%s\n' '{"method":"item/completed","params":{"threadId":"th-1","turnId":"tu-1","completedAtMs":1,"item":{"id":"c1","type":"commandExecution","command":"echo hi","commandActions":[],"cwd":"/tmp","status":"completed","aggregatedOutput":"hi\n","exitCode":0}}}'
      printf '%s\n' '{"method":"thread/tokenUsage/updated","params":{"threadId":"th-1","turnId":"tu-1","tokenUsage":{"total":{"inputTokens":10,"outputTokens":4,"reasoningOutputTokens":1,"cachedInputTokens":0,"totalTokens":14},"last":{"inputTokens":10,"outputTokens":4,"reasoningOutputTokens":1,"cachedInputTokens":0,"totalTokens":14}}}}'
      printf '%s\n' '{"method":"turn/completed","params":{"threadId":"th-1","turn":{"id":"tu-1","items":[],"status":"completed"}}}'
      ;;
    *'"method":"thread/unsubscribe"'*)
      id=$(id_of "$line")
      printf '{"id":%s,"result":{"status":"unsubscribed"}}\n' "$id"
      ;;
    *'"method":"model/list"'*)
      id=$(id_of "$line")
      printf '{"id":%s,"result":{"data":[{"id":"gpt-test","model":"gpt-test","displayName":"GPT Test","description":"d","hidden":false,"isDefault":true,"defaultReasoningEffort":"low","supportedReasoningEfforts":[{"reasoningEffort":"low","description":"Low"},{"reasoningEffort":"medium","description":"Medium"},{"reasoningEffort":"high","description":"High"},{"reasoningEffort":"xhigh","description":"Extra High"}]}]}}\n' "$id"
      ;;
  esac
done
"#.replace("__LOGDIR__", &dir.display().to_string());
        std::fs::write(&path, script).unwrap();
        use std::os::unix::fs::PermissionsExt;
        std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o755)).unwrap();
        path
    }

    /// Variant fake for the cancel path: `turn/start` emits `thread/started`
    /// with a session-tree id, then waits. The turn ends only after
    /// `turn/interrupt` arrives, which is logged for assertion.
    #[cfg(unix)]
    fn fake_codex_interrupt(dir: &Path) -> PathBuf {
        let path = dir.join("codex");
        let script = r#"#!/bin/sh
echo $$ > "__LOGDIR__/codex.pid"
id_of() { printf '%s' "$1" | sed -n 's/.*"id":\([0-9]*\).*/\1/p'; }
while IFS= read -r line; do
  case "$line" in
    *'"method":"initialize"'*)
      id=$(id_of "$line")
      printf '{"id":%s,"result":{"userAgent":"fake"}}\n' "$id"
      ;;
    *'"method":"thread/start"'*|*'"method":"thread/resume"'*)
      id=$(id_of "$line")
      printf '{"id":%s,"result":{"thread":{"id":"th-1","cliVersion":"0","createdAt":0,"cwd":"/tmp","ephemeral":false,"modelProvider":"openai","preview":"","projectId":"","sessionId":"","source":"","status":"","turns":[],"updatedAt":0}}}\n' "$id"
      ;;
    *'"method":"turn/start"'*)
      id=$(id_of "$line")
      printf '{"id":%s,"result":{"turn":{"id":"tu-1","items":[],"status":"inProgress"}}}\n' "$id"
      printf '%s\n' '{"method":"thread/started","params":{"thread":{"id":"th-1","sessionId":"roll-9"}}}'
      touch "__LOGDIR__/turn_started"
      ;;
    *'"method":"turn/interrupt"'*)
      printf '%s\n' "$line" >> "__LOGDIR__/interrupts.log"
      id=$(id_of "$line")
      printf '{"id":%s,"result":{}}\n' "$id"
      printf '%s\n' '{"method":"turn/completed","params":{"threadId":"th-1","turn":{"id":"tu-1","items":[],"status":"completed"}}}'
      ;;
    *'"method":"thread/unsubscribe"'*)
      id=$(id_of "$line")
      printf '{"id":%s,"result":{"status":"unsubscribed"}}\n' "$id"
      ;;
    *'"method":"model/list"'*)
      id=$(id_of "$line")
      printf '{"id":%s,"result":{"data":[]}}\n' "$id"
      ;;
  esac
done
"#.replace("__LOGDIR__", &dir.display().to_string());
        std::fs::write(&path, script).unwrap();
        use std::os::unix::fs::PermissionsExt;
        std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o755)).unwrap();
        path
    }

    fn options(dir: &Path) -> SendOptions {
        SendOptions {
            model: "gpt-test".into(),
            reasoning_effort: None,
            working_dir: dir.to_path_buf(),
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

    #[tokio::test]
    #[cfg(unix)]
    async fn start_runs_a_full_turn() {
        let dir = tempfile::tempdir().unwrap();
        let bin = fake_codex(dir.path());
        let provider = CodexProvider::new(bin.to_string_lossy().into());

        let resp = provider
            .start(StartRequest {
                prompt: "hi".into(),
                options: options(dir.path()),
            })
            .await
            .unwrap();

        // `thread.id` from thread/start is the id follow-ups resume.
        // `sessionId` and a side `threadId` must not replace it.
        assert_eq!(resp.session_id, "th-1");
        assert_eq!(resp.reply, "Hello");
        assert_eq!(resp.usage.unwrap().total_tokens, 14);
        assert!(
            resp.parts
                .iter()
                .any(|p| matches!(p, MessagePart::ToolCall { payload } if payload.command.as_deref() == Some("echo hi")))
        );
    }

    /// A configured MCP server hands the child a temp CODEX_HOME whose
    /// config.toml carries the `[mcp_servers]` entry.
    #[tokio::test]
    #[cfg(unix)]
    async fn mcp_servers_get_a_merged_codex_home() {
        let dir = tempfile::tempdir().unwrap();
        let bin = fake_codex(dir.path());
        let provider = CodexProvider::new(bin.to_string_lossy().into());
        let mut opts = options(dir.path());
        opts.mcp_servers = vec![crate::mcp::McpServerConfig {
            name: "tools".into(),
            enabled: true,
            transport: "stdio".into(),
            command: "npx".into(),
            args: vec!["-y".into(), "tools-mcp".into()],
            env: Default::default(),
            url: String::new(),
            headers: Default::default(),
        }];

        provider
            .start(StartRequest {
                prompt: "hi".into(),
                options: opts,
            })
            .await
            .unwrap();

        let home = std::fs::read_to_string(dir.path().join("codex_home.txt")).unwrap();
        assert!(!home.trim().is_empty(), "child did not see CODEX_HOME");
        // The temp home is gone by the time the turn ends, so the fake
        // snapshot of config.toml is what we assert on.
        let merged = std::fs::read_to_string(dir.path().join("codex_config.toml")).unwrap();
        let merged: toml::Value = toml::from_str(&merged).unwrap();
        assert_eq!(
            merged["mcp_servers"]["tools"]["command"].as_str(),
            Some("npx")
        );
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn finished_turn_releases_the_app_server() {
        let dir = tempfile::tempdir().unwrap();
        let bin = fake_codex(dir.path());
        let provider = CodexProvider::new(bin.to_string_lossy().into());
        let mut opts = options(dir.path());
        opts.cancel_signal = Some(Arc::new(std::sync::atomic::AtomicBool::new(false)));

        provider
            .start(StartRequest {
                prompt: "hi".into(),
                options: opts,
            })
            .await
            .unwrap();

        let raw = std::fs::read_to_string(dir.path().join("codex.pid"))
            .unwrap()
            .trim()
            .parse::<i32>()
            .unwrap();
        let pid = rustix::process::Pid::from_raw(raw).unwrap();
        // The cancel watcher holds an `AppServer` clone; unless it is dropped
        // with the turn, kill_on_drop never fires and the child outlives the
        // prompt.
        let mut alive = true;
        for _ in 0..60 {
            if matches!(
                rustix::process::test_kill_process(pid),
                Err(e) if e == rustix::io::Errno::SRCH
            ) {
                alive = false;
                break;
            }
            tokio::time::sleep(std::time::Duration::from_millis(50)).await;
        }
        assert!(
            !alive,
            "codex app-server {raw} still running after the turn"
        );
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn cancel_interrupts_the_open_thread() {
        let dir = tempfile::tempdir().unwrap();
        let bin = fake_codex_interrupt(dir.path());
        let provider = CodexProvider::new(bin.to_string_lossy().into());
        let mut opts = options(dir.path());
        let flag = Arc::new(std::sync::atomic::AtomicBool::new(false));
        opts.cancel_signal = Some(flag.clone());

        let run = tokio::spawn(async move {
            provider
                .start(StartRequest {
                    prompt: "hi".into(),
                    options: opts,
                })
                .await
        });

        // Cancel once the turn is running and `thread/started` has been sent.
        for _ in 0..200 {
            if dir.path().join("turn_started").exists() {
                break;
            }
            tokio::time::sleep(std::time::Duration::from_millis(50)).await;
        }
        tokio::time::sleep(std::time::Duration::from_millis(300)).await;
        flag.store(true, Ordering::SeqCst);

        let resp = tokio::time::timeout(std::time::Duration::from_secs(30), run)
            .await
            .expect("turn did not finish after interrupt")
            .unwrap()
            .unwrap();
        assert_eq!(resp.session_id, "th-1");

        let log = std::fs::read_to_string(dir.path().join("interrupts.log")).unwrap();
        assert!(log.contains(r#""threadId":"th-1""#), "{log}");
        assert!(!log.contains(r#""threadId":"roll-9""#), "{log}");
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn send_resumes_the_thread() {
        let dir = tempfile::tempdir().unwrap();
        let bin = fake_codex(dir.path());
        let provider = CodexProvider::new(bin.to_string_lossy().into());

        let resp = provider
            .send(SendRequest {
                session_id: "th-1".into(),
                prompt: "again".into(),
                options: options(dir.path()),
            })
            .await
            .unwrap();

        assert_eq!(resp.reply, "Hello");
    }

    /// A follow-up resumes the stored thread id, sends the new prompt on that
    /// thread, and ignores a side `sessionId` or `threadId`.
    #[tokio::test]
    #[cfg(unix)]
    async fn follow_up_resumes_the_same_thread() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("codex");
        let script = r#"#!/bin/sh
id_of() { printf '%s' "$1" | sed -n 's/.*"id":\([0-9]*\).*/\1/p'; }
while IFS= read -r line; do
  case "$line" in
    *'"method":"initialize"'*)
      id=$(id_of "$line")
      printf '{"id":%s,"result":{"userAgent":"fake"}}\n' "$id"
      ;;
    *'"method":"model/list"'*)
      id=$(id_of "$line")
      printf '{"id":%s,"result":{"data":[{"id":"gpt-test","model":"gpt-test","displayName":"GPT Test","description":"d","hidden":false,"isDefault":true,"defaultReasoningEffort":"low","supportedReasoningEfforts":[{"reasoningEffort":"low","description":"Low"}]}]}}\n' "$id"
      ;;
    *'"method":"thread/resume"'*)
      printf '%s\n' "$line" >> "__LOGDIR__/requests.log"
      id=$(id_of "$line")
      printf '{"id":%s,"result":{"thread":{"id":"th-kept","cliVersion":"0","createdAt":0,"cwd":"/tmp","ephemeral":false,"modelProvider":"openai","preview":"","projectId":"","sessionId":"sess-other","source":"","status":"","turns":[],"updatedAt":0}}}\n' "$id"
      ;;
    *'"method":"thread/start"'*)
      printf '%s\n' "$line" >> "__LOGDIR__/requests.log"
      id=$(id_of "$line")
      printf '{"id":%s,"result":{}}\n' "$id"
      ;;
    *'"method":"turn/start"'*)
      printf '%s\n' "$line" >> "__LOGDIR__/requests.log"
      id=$(id_of "$line")
      printf '{"id":%s,"result":{"turn":{"id":"tu-9","items":[],"status":"inProgress"}}}\n' "$id"
      printf '%s\n' '{"method":"thread/started","params":{"thread":{"id":"th-kept","sessionId":"sess-other"}}}'
      printf '%s\n' '{"method":"thread/status/changed","params":{"threadId":"subagent-1","status":{"type":"idle"}}}'
      printf '%s\n' '{"method":"item/agentMessage/delta","params":{"threadId":"subagent-1","turnId":"tu-9","itemId":"x","delta":"FOREIGN"}}'
      printf '%s\n' '{"method":"item/agentMessage/delta","params":{"threadId":"th-kept","turnId":"tu-9","itemId":"m1","delta":"pong"}}'
      printf '%s\n' '{"method":"turn/completed","params":{"threadId":"th-kept","turn":{"id":"tu-9","items":[],"status":"completed"}}}'
      ;;
    *'"method":"thread/unsubscribe"'*)
      printf '%s\n' "$line" >> "__LOGDIR__/requests.log"
      id=$(id_of "$line")
      printf '{"id":%s,"result":{"status":"unsubscribed"}}\n' "$id"
      ;;
  esac
done
"#
        .replace("__LOGDIR__", &dir.path().display().to_string());
        std::fs::write(&path, script).unwrap();
        use std::os::unix::fs::PermissionsExt;
        std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o755)).unwrap();

        let sessions = std::sync::Arc::new(std::sync::Mutex::new(Vec::new()));
        let mut opts = options(dir.path());
        {
            let sessions = sessions.clone();
            opts.session_callback = Some(Arc::new(move |sid| {
                let sessions = sessions.clone();
                Box::pin(async move {
                    sessions.lock().unwrap().push(sid);
                })
            }));
        }

        let provider = CodexProvider::new(path.to_string_lossy().into());
        let resp = provider
            .send(SendRequest {
                session_id: "th-kept".into(),
                prompt: "follow up please".into(),
                options: opts,
            })
            .await
            .unwrap();

        assert_eq!(resp.reply, "pong");
        let requests = std::fs::read_to_string(dir.path().join("requests.log")).unwrap();
        assert!(requests.contains("thread/resume"), "{requests}");
        assert!(requests.contains(r#""threadId":"th-kept""#), "{requests}");
        assert!(requests.contains(r#""excludeTurns":true"#), "{requests}");
        assert!(requests.contains("follow up please"), "{requests}");
        assert!(requests.contains("thread/unsubscribe"), "{requests}");
        assert!(!requests.contains("thread/start"), "{requests}");
        assert!(!requests.contains("sess-other"), "{requests}");
        assert!(!requests.contains("subagent-1"), "{requests}");
        assert!(
            sessions.lock().unwrap().is_empty(),
            "follow-up replaced the stored thread id: {:?}",
            sessions.lock().unwrap()
        );
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn empty_model_uses_cli_default() {
        let dir = tempfile::tempdir().unwrap();
        let bin = fake_codex(dir.path());
        let provider = CodexProvider::new(bin.to_string_lossy().into());
        let mut opts = options(dir.path());
        opts.model.clear();

        assert_eq!(provider.resolve_model(&opts).await, None);
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn failed_resume_does_not_start_a_fresh_contextless_thread() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("codex");
        let script = r#"#!/bin/sh
id_of() { printf '%s' "$1" | sed -n 's/.*"id":\([0-9]*\).*/\1/p'; }
while IFS= read -r line; do
  case "$line" in
    *'"method":"initialize"'*)
      id=$(id_of "$line")
      printf '{"id":%s,"result":{"userAgent":"fake"}}\n' "$id"
      ;;
    *'"method":"thread/resume"'*)
      printf '%s\n' "$line" >> "__LOGDIR__/requests.log"
      id=$(id_of "$line")
      printf '{"id":%s,"error":{"message":"thread not found"}}\n' "$id"
      ;;
    *'"method":"thread/start"'*|*'"method":"turn/start"'*)
      printf '%s\n' "$line" >> "__LOGDIR__/requests.log"
      id=$(id_of "$line")
      printf '{"id":%s,"result":{}}\n' "$id"
      ;;
  esac
done
"#
        .replace("__LOGDIR__", &dir.path().display().to_string());
        std::fs::write(&path, script).unwrap();
        use std::os::unix::fs::PermissionsExt;
        std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o755)).unwrap();

        let provider = CodexProvider::new(path.to_string_lossy().into());
        let error = provider
            .send(SendRequest {
                session_id: "missing-thread".into(),
                prompt: "follow up".into(),
                options: options(dir.path()),
            })
            .await
            .unwrap_err();

        assert!(error
            .to_string()
            .contains("refusing to start a fresh thread"));
        let requests = std::fs::read_to_string(dir.path().join("requests.log")).unwrap();
        assert!(requests.contains("thread/resume"));
        assert!(!requests.contains("thread/start"), "{requests}");
        assert!(!requests.contains("turn/start"), "{requests}");
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn unknown_model_falls_back_to_cli_default() {
        let dir = tempfile::tempdir().unwrap();
        let bin = fake_codex(dir.path());
        let provider = CodexProvider::new(bin.to_string_lossy().into());
        let mut opts = options(dir.path());
        opts.model = "glm-5-2".into();

        // resolve_model should drop the unknown model instead of failing.
        assert_eq!(provider.resolve_model(&opts).await, None);
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn known_model_is_kept() {
        let dir = tempfile::tempdir().unwrap();
        let bin = fake_codex(dir.path());
        let provider = CodexProvider::new(bin.to_string_lossy().into());
        let opts = options(dir.path());
        assert_eq!(
            provider.resolve_model(&opts).await.as_deref(),
            Some("gpt-test")
        );
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn reasoning_effort_is_validated_against_the_model_catalog() {
        let dir = tempfile::tempdir().unwrap();
        let bin = fake_codex(dir.path());
        let provider = CodexProvider::new(bin.to_string_lossy().into());
        let mut opts = options(dir.path());

        opts.reasoning_effort = Some("high".into());
        assert_eq!(
            provider
                .resolve_reasoning(&opts, Some("gpt-test"))
                .await
                .as_deref(),
            Some("high")
        );

        // Aliases the CLI accepts normalize to the advertised value.
        opts.reasoning_effort = Some("extra-high".into());
        assert_eq!(
            provider
                .resolve_reasoning(&opts, Some("gpt-test"))
                .await
                .as_deref(),
            Some("xhigh")
        );

        // Unknown values fall back to the model default.
        opts.reasoning_effort = Some("ultra".into());
        assert!(provider
            .resolve_reasoning(&opts, Some("gpt-test"))
            .await
            .is_none());
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn turn_start_carries_the_reasoning_effort() {
        let dir = tempfile::tempdir().unwrap();
        let bin = fake_codex(dir.path());
        let provider = CodexProvider::new(bin.to_string_lossy().into());
        let mut opts = options(dir.path());
        opts.reasoning_effort = Some("extra-high".into());

        provider
            .start(StartRequest {
                prompt: "hi".into(),
                options: opts,
            })
            .await
            .unwrap();

        // The alias should normalize to the advertised value on the wire.
        let log = std::fs::read_to_string(dir.path().join("turn_start.log")).unwrap();
        assert!(log.contains("\"effort\":\"xhigh\""), "log: {log}");
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn streams_part_events_and_reports_session() {
        let dir = tempfile::tempdir().unwrap();
        let bin = fake_codex(dir.path());
        let provider = CodexProvider::new(bin.to_string_lossy().into());
        let events = std::sync::Arc::new(std::sync::Mutex::new(Vec::new()));
        let sessions = std::sync::Arc::new(std::sync::Mutex::new(Vec::new()));

        let mut opts = options(dir.path());
        {
            let events = events.clone();
            opts.part_callback = Some(Arc::new(move |ev| {
                events.lock().unwrap().push(match ev {
                    crate::providers::PartEvent::New(p) => ("new", format!("{p:?}")),
                    crate::providers::PartEvent::Update(p) => ("update", format!("{p:?}")),
                });
            }));
        }
        {
            let sessions = sessions.clone();
            opts.session_callback = Some(Arc::new(move |sid| {
                let sessions = sessions.clone();
                Box::pin(async move {
                    sessions.lock().unwrap().push(sid);
                })
            }));
        }

        provider
            .start(StartRequest {
                prompt: "hi".into(),
                options: opts,
            })
            .await
            .unwrap();

        let events = events.lock().unwrap();
        // Text deltas arrive as New chunk events (the SSE layer appends each).
        assert!(events.iter().filter(|(k, _)| *k == "new").count() >= 2);
        assert!(events
            .iter()
            .any(|(_, p)| p.contains("ToolCall") && p.contains("echo hi")));
        let sessions = sessions.lock().unwrap();
        assert_eq!(sessions.as_slice(), ["th-1".to_string()]);
    }
}
