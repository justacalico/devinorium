//! Remote provider: runs the provider on a paired satellite.
//!
//! [`RemoteProvider`] implements the same [`Provider`] trait as the local
//! providers, so the whole run pipeline (parts streaming, permission and
//! ask prompts, usage accounting, stop) works unchanged - only the process
//! executing the agent lives on another machine. The satellite holds no
//! state: each call ships the prompt, options and provider identity over
//! `POST /api/node/run`, reads back a [`NodeEvent`] SSE stream, and answers
//! interactive requests through `POST /api/node/callback`.

use std::future::Future;
use std::pin::Pin;
use std::sync::atomic::Ordering;
use std::sync::Arc;
use std::time::Duration;

use anyhow::Context;
use async_trait::async_trait;
use futures::StreamExt;

use crate::node::{
    CallbackOutcome, NodeEvent, OrchestrationNodeCallback, RunRequest, WireAttachment,
    WireProvider, WireSendOptions,
};
use crate::node_client::{NodeCallError, NodeClient};

use super::{
    Attachment, ModelInfo, Provider, ProviderVersion, SendOptions, SendRequest, SendResponse,
    StartRequest, StartResponse,
};

pub struct RemoteOrchestrationError {
    pub status: u16,
    pub message: String,
}

pub type OrchestrationInvoker = Arc<
    dyn Fn(
            String,
            String,
            serde_json::Value,
        ) -> Pin<
            Box<dyn Future<Output = Result<serde_json::Value, RemoteOrchestrationError>> + Send>,
        > + Send
        + Sync,
>;

/// A provider whose backing CLI runs on a satellite node.
pub struct RemoteProvider {
    client: NodeClient,
    launch: super::ProviderLaunch,
    /// Whether the satellite may apply its plugins' hooks and `.mcp.json`
    /// servers - the same owner-only gate the hub applies locally,
    /// carried over the wire because the satellite cannot see the hub's
    /// user row.
    owner_plugins: bool,
    computer_use_enabled: bool,
    orchestration_invoker: Option<OrchestrationInvoker>,
}

impl RemoteProvider {
    pub fn new(
        client: NodeClient,
        provider_id: &str,
        command: &str,
        default_model: &str,
        owner_plugins: bool,
    ) -> Self {
        let launch = super::instances::legacy_instance(
            provider_id,
            command.to_string(),
            default_model.to_string(),
        )
        .unwrap_or_else(|| super::ProviderLaunch {
            instance_id: provider_id.to_string(),
            driver: super::drivers::DRIVER_ACP.to_string(),
            display_name: provider_id.to_string(),
            command_path: command.to_string(),
            command_args: Vec::new(),
            env: Vec::new(),
            custom_models: Vec::new(),
            default_model: default_model.to_string(),
        });
        Self::from_launch(client, launch, owner_plugins)
    }

    pub fn from_instance(
        client: NodeClient,
        instance: &super::instances::ProviderInstance,
        default_model: &str,
        owner_plugins: bool,
    ) -> Self {
        Self::from_launch(
            client,
            super::ProviderLaunch::from_instance(instance, default_model.to_string()),
            owner_plugins,
        )
    }

    pub fn from_launch(
        client: NodeClient,
        launch: super::ProviderLaunch,
        owner_plugins: bool,
    ) -> Self {
        Self {
            client,
            launch,
            owner_plugins,
            computer_use_enabled: false,
            orchestration_invoker: None,
        }
    }

    pub fn with_orchestration_invoker(mut self, invoker: OrchestrationInvoker) -> Self {
        self.orchestration_invoker = Some(invoker);
        self
    }

    pub fn with_computer_use(mut self, enabled: bool) -> Self {
        self.computer_use_enabled = enabled;
        self
    }

    fn wire_provider(&self) -> WireProvider {
        crate::node::wire_provider(&self.launch)
    }

    fn wire_options(&self, options: &SendOptions, expand_skills: bool) -> WireSendOptions {
        use base64::Engine;
        WireSendOptions {
            model: options.model.clone(),
            reasoning_effort: options.reasoning_effort.clone(),
            working_dir: options.working_dir.clone(),
            permission_mode: options.permission_mode.clone(),
            permissions: options.permissions.clone(),
            attachments: options
                .attachments
                .iter()
                .map(|a: &Attachment| WireAttachment {
                    filename: a.filename.clone(),
                    mime: a.mime.clone(),
                    data_b64: base64::engine::general_purpose::STANDARD.encode(&a.data),
                })
                .collect(),
            interaction_mode: options.interaction_mode.clone(),
            max_output_tokens: options.max_output_tokens,
            mcp_servers: options.mcp_servers.clone(),
            expand_skills,
            owner_plugins: self.owner_plugins,
            computer_use_enabled: self.computer_use_enabled,
            isolation: if options.isolated.is_some() {
                "isolated".into()
            } else {
                "host".into()
            },
            thread_id: options
                .isolated
                .as_ref()
                .map(|launch| launch.thread_id.clone())
                .unwrap_or_default(),
        }
    }

    /// Run one provider turn on the satellite, streaming events back through
    /// the caller's callbacks. Returns the final [`crate::node::RunOutcome`].
    async fn run_turn(
        &self,
        prompt: &str,
        session_id: Option<String>,
        options: &SendOptions,
    ) -> anyhow::Result<crate::node::RunOutcome> {
        let run_id = uuid::Uuid::new_v4().to_string();
        // Devin resolves slash commands itself; every other provider
        // gets the satellite-side skill expansion the hub would have
        // applied locally.
        let expand_skills =
            !crate::providers::drivers::capabilities_for_driver(&self.launch.driver)
                .map(|capabilities| capabilities.native_slash_commands)
                .unwrap_or(false);
        let mut wire_options = self.wire_options(options, expand_skills);
        crate::mcp::rewrite_orchestration_channel(&mut wire_options.mcp_servers, &run_id);
        let request = RunRequest {
            run_id: run_id.clone(),
            session_id,
            prompt: prompt.to_string(),
            provider: self.wire_provider(),
            options: wire_options,
        };

        let resp = self
            .client
            .run(&request)
            .await
            .map_err(|e| anyhow::anyhow!("{e}"))?;

        // Watch the caller's cancel flag; the satellite turns it into a
        // graceful provider cancel so the session keeps its context.
        let cancel_flag = options.cancel_signal.clone();
        let cancel_watcher = cancel_flag.clone().map(|flag| {
            let client = self.client.clone();
            let run_id = run_id.clone();
            tokio::spawn(async move {
                loop {
                    if flag.load(Ordering::SeqCst) {
                        let _ = client.cancel_run(&run_id).await;
                        return;
                    }
                    tokio::time::sleep(Duration::from_millis(200)).await;
                }
            })
        });
        let result = self.consume(resp, options).await;
        if let Some(w) = cancel_watcher {
            w.abort();
        }
        // A dead connection without an explicit cancel still leaves the
        // satellite run dangling; best-effort cancel on early failures.
        if result.is_err() {
            let _ = self.client.cancel_run(&run_id).await;
        }
        result
    }

    /// Read the node event stream, dispatching interactive callbacks and
    /// returning the `done` outcome.
    async fn consume(
        &self,
        resp: reqwest::Response,
        options: &SendOptions,
    ) -> anyhow::Result<crate::node::RunOutcome> {
        let mut stream = resp.bytes_stream();
        // Bytes, not String: a multi-byte character split across chunk
        // boundaries must not be lossy-decoded into U+FFFD before the
        // event framing is applied.
        let mut buf: Vec<u8> = Vec::new();
        let mut last_session: Option<String> = None;
        loop {
            let Some(chunk) = stream.next().await else {
                anyhow::bail!("node stream ended without a result");
            };
            let chunk = chunk.context("node stream error")?;
            buf.extend_from_slice(&chunk);
            while let Some(ev) = take_sse_event(&mut buf) {
                match self.handle_event(ev, options).await? {
                    EventEffect::Done(mut outcome) => {
                        if outcome.session_id.is_none() {
                            outcome.session_id = last_session;
                        }
                        return Ok(*outcome);
                    }
                    EventEffect::Session(id) => last_session = Some(id),
                    EventEffect::Continue => {}
                }
            }
            // Whatever remains is an incomplete event; without a cap a
            // peer that never sends the blank-line terminator grows it
            // without bound.
            if buf.len() > MAX_SSE_BUFFER_BYTES {
                anyhow::bail!("node stream event exceeded {MAX_SSE_BUFFER_BYTES} bytes");
            }
        }
    }

    async fn handle_event(
        &self,
        ev: NodeEvent,
        options: &SendOptions,
    ) -> anyhow::Result<EventEffect> {
        match ev {
            NodeEvent::Session { session_id } => {
                if let Some(cb) = &options.session_callback {
                    cb(session_id.clone()).await;
                }
                Ok(EventEffect::Session(session_id))
            }
            NodeEvent::Part { part, update } => {
                if let Some(cb) = &options.part_callback {
                    let ev = if update {
                        crate::providers::PartEvent::Update(part)
                    } else {
                        crate::providers::PartEvent::New(part)
                    };
                    cb(ev);
                }
                Ok(EventEffect::Continue)
            }
            NodeEvent::Permission {
                request_id,
                request,
            } => {
                let outcome = match &options.permission_callback {
                    Some(cb) => match cb(request).await {
                        crate::providers::PermissionOutcome::Allow { option_id } => {
                            CallbackOutcome::Permission { option_id }
                        }
                        crate::providers::PermissionOutcome::Cancel => {
                            CallbackOutcome::PermissionCancel
                        }
                    },
                    None => CallbackOutcome::PermissionCancel,
                };
                if let Err(e) = self.client.callback(&request_id, &outcome).await {
                    tracing::warn!(error = %e, "failed to deliver permission answer to node");
                }
                Ok(EventEffect::Continue)
            }
            NodeEvent::Ask {
                request_id,
                request,
            } => {
                let outcome = match &options.ask_callback {
                    Some(cb) => match cb(request).await {
                        crate::providers::AskOutcome::Answers(answers) => {
                            CallbackOutcome::Ask { answers }
                        }
                        crate::providers::AskOutcome::Cancel => CallbackOutcome::AskCancel,
                    },
                    None => CallbackOutcome::AskCancel,
                };
                if let Err(e) = self.client.callback(&request_id, &outcome).await {
                    tracing::warn!(error = %e, "failed to deliver ask answer to node");
                }
                Ok(EventEffect::Continue)
            }
            NodeEvent::Orchestration {
                request_id,
                token,
                tool,
                arguments,
            } => {
                let client = self.client.clone();
                let invoker = self.orchestration_invoker.clone();
                tokio::spawn(async move {
                    let answer = match invoker {
                        Some(invoker) => match invoker(token, tool, arguments).await {
                            Ok(result) => OrchestrationNodeCallback {
                                request_id,
                                result: Some(result),
                                error: None,
                                status: None,
                            },
                            Err(error) => OrchestrationNodeCallback {
                                request_id,
                                result: None,
                                error: Some(error.message),
                                status: Some(error.status),
                            },
                        },
                        None => OrchestrationNodeCallback {
                            request_id,
                            result: None,
                            error: Some(
                                "orchestration is unavailable for this remote run".to_string(),
                            ),
                            status: Some(503),
                        },
                    };
                    if let Err(e) = client.orchestration_callback(&answer).await {
                        tracing::warn!(error = %e, "failed to deliver orchestration answer to node");
                    }
                });
                Ok(EventEffect::Continue)
            }
            NodeEvent::Done { outcome } => Ok(EventEffect::Done(outcome)),
            NodeEvent::Error { message } => anyhow::bail!("{message}"),
        }
    }
}

enum EventEffect {
    Continue,
    Session(String),
    Done(Box<crate::node::RunOutcome>),
}

/// Largest incomplete SSE block held while waiting for its blank-line
/// terminator. Complete events are drained first, so only a peer that
/// never terminates an event can reach it; the bound still has to leave
/// room for a legitimate `done` event carrying a whole turn's parts.
const MAX_SSE_BUFFER_BYTES: usize = 64 * 1024 * 1024;

/// Pop one complete `data:` SSE payload off the buffer. Satellite events
/// are single-line JSON, so an event ends at a blank line. Comment blocks
/// (keep-alives) and non-data lines are skipped rather than ending the
/// stream - returning `None` must mean "no complete block yet", never
/// "the next block was not an event", or a keep-alive flushed right before
/// `done` would swallow the result.
fn take_sse_event(buf: &mut Vec<u8>) -> Option<NodeEvent> {
    loop {
        let end = buf.windows(2).position(|w| w == b"\n\n")?;
        let raw: Vec<u8> = buf.drain(..end + 2).collect();
        for line in raw.split(|b| *b == b'\n') {
            if let Some(data) = line.strip_prefix(b"data:") {
                // An unparseable payload is dropped, not treated as the end
                // of buffered events: one bad event must not wedge the run.
                // `from_slice` also validates UTF-8, so a character split
                // across chunk boundaries can never decode half-formed.
                if let Ok(ev) = serde_json::from_slice::<NodeEvent>(data) {
                    return Some(ev);
                }
            }
        }
    }
}

#[async_trait]
impl Provider for RemoteProvider {
    fn id(&self) -> &str {
        &self.launch.instance_id
    }

    fn name(&self) -> &str {
        &self.launch.display_name
    }

    async fn list_models(&self) -> anyhow::Result<Vec<ModelInfo>> {
        self.client
            .provider_models(&self.wire_provider())
            .await
            .map_err(|e: NodeCallError| anyhow::anyhow!("{e}"))
    }

    async fn start(&self, req: StartRequest) -> anyhow::Result<StartResponse> {
        let outcome = self.run_turn(&req.prompt, None, &req.options).await?;
        Ok(StartResponse {
            session_id: outcome.session_id.unwrap_or_default(),
            reply: outcome.reply,
            thinking: outcome.thinking,
            parts: outcome.parts,
            title: outcome.title.unwrap_or_else(|| "New thread".into()),
            usage: outcome.usage,
        })
    }

    async fn send(&self, req: SendRequest) -> anyhow::Result<SendResponse> {
        let outcome = self
            .run_turn(&req.prompt, Some(req.session_id), &req.options)
            .await?;
        Ok(SendResponse {
            reply: outcome.reply,
            thinking: outcome.thinking,
            parts: outcome.parts,
            usage: outcome.usage,
        })
    }

    async fn health_check(&self) -> anyhow::Result<()> {
        self.client
            .provider_health(&self.wire_provider())
            .await
            .map_err(|e: NodeCallError| anyhow::anyhow!("{e}"))
    }

    async fn version_info(&self) -> ProviderVersion {
        ProviderVersion::default()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn send_options() -> SendOptions {
        SendOptions {
            model: String::new(),
            reasoning_effort: None,
            working_dir: std::path::PathBuf::from("/tmp"),
            permission_mode: "normal".into(),
            permissions: None,
            attachments: Vec::new(),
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

    #[test]
    fn computer_use_setting_is_carried_in_wire_options() {
        let client = crate::node_client::NodeClient::new(
            reqwest::Client::new(),
            "http://127.0.0.1:1",
            "token",
        );
        let provider =
            RemoteProvider::new(client, "stub", "stub", "", true).with_computer_use(false);
        assert!(
            !provider
                .wire_options(&send_options(), false)
                .computer_use_enabled
        );
    }

    #[test]
    fn sse_parser_skips_keepalive_blocks() {
        // A keep-alive comment flushed in the same chunk as `done` must not
        // swallow the terminal event.
        let mut buf = Vec::from(
            ": keep-alive\n\ndata: {\"kind\":\"done\",\"outcome\":{\"session_id\":\"s\",\"reply\":\"ok\",\"thinking\":\"\",\"parts\":[]}}\n\n"
                .as_bytes(),
        );
        let ev = take_sse_event(&mut buf).expect("done event survives the keep-alive");
        assert!(matches!(ev, NodeEvent::Done { .. }));
    }

    #[test]
    fn sse_parser_waits_for_incomplete_block() {
        let mut buf = Vec::from("data: {\"kind\":\"error\"".as_bytes());
        assert!(take_sse_event(&mut buf).is_none());
        buf.extend_from_slice(",\"message\":\"boom\"}\n\n".as_bytes());
        assert!(matches!(
            take_sse_event(&mut buf),
            Some(NodeEvent::Error { .. })
        ));
    }

    #[test]
    fn sse_parser_holds_split_utf8_until_block_complete() {
        // A multi-byte character split across chunk boundaries must decode
        // whole, not as replacement characters in the reply text.
        let payload = "data: {\"kind\":\"done\",\"outcome\":{\"session_id\":\"s\",\"reply\":\"héllo\",\"thinking\":\"\",\"parts\":[]}}\n\n";
        let bytes = payload.as_bytes();
        // Split one byte into the 'é' two-byte sequence.
        let split = payload.find('é').expect("payload has a multibyte char") + 1;
        let mut buf = bytes[..split].to_vec();
        assert!(take_sse_event(&mut buf).is_none());
        buf.extend_from_slice(&bytes[split..]);
        let ev = take_sse_event(&mut buf).expect("split utf8 block parses");
        match ev {
            NodeEvent::Done { outcome } => assert_eq!(outcome.reply, "héllo"),
            _ => panic!("expected done event"),
        }
    }
}
