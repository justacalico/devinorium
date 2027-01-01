//! Send pipeline: parse multipart input, persist the user message, and start
//! the provider run whose events stream back over SSE.

use std::sync::Arc;

use axum::extract::{Multipart, Path, State};
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::Json;

use crate::api::map_err_internal;
use crate::api::ApiError;
use crate::auth::session::CurrentUser;
use crate::db::messages::MAX_CLIENT_MESSAGE_ID_LEN;
use crate::db::{DuplicateClientMessageId, ThreadRow};
use crate::providers::{
    AskCallback, Attachment, MessagePart, PartCallback, PermissionCallback, SendOptions,
    SendRequest, SessionCallback, StartRequest, UsageSnapshot,
};
use crate::AppState;

use super::context_refs::{prompt_with_refs, resolve_context_refs, ContextPathIn, ContextRef};
use super::git_refs::{prompt_with_git_refs, resolve_git_refs, GitRefIn};
use super::machine_refs::{parse_machine_ids, prompt_with_machine_refs, resolve_machine_refs};
use super::persistence::persist_user_message;
use super::plan::normalize_mode;
use super::runs::{events_stream, run_thread};
use super::thread_refs::{prompt_with_thread_refs, resolve_thread_refs, ThreadRef};
use super::worktree::ensure_thread_worktree;

pub(super) async fn send_stream(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
    multipart: Multipart,
) -> Response {
    let input = match parse_send_multipart(multipart).await {
        Ok(parsed) => parsed,
        Err(resp) => return *resp,
    };
    let run = match start_send(&state, user, id, input).await {
        Ok(run) => run,
        Err(resp) => return *resp,
    };
    events_stream(run).await.into_response()
}

pub(crate) async fn start_send(
    state: &AppState,
    user: crate::db::UserRow,
    id: String,
    input: SendInput,
) -> Result<std::sync::Arc<crate::thread_runner::RunState>, Box<Response>> {
    let mut thread = match state.db.get_thread(&id, user.id).await {
        Ok(Some(t)) => t,
        Ok(None) => {
            return Err(Box::new(
                (StatusCode::NOT_FOUND, Json(ApiError::new("not found"))).into_response(),
            ));
        }
        Err(e) => return Err(Box::new(map_err_internal(e).into_response())),
    };

    if state.thread_runner.is_running(&id).await {
        return Err(Box::new(
            (
                StatusCode::CONFLICT,
                Json(ApiError::new("thread is already running")),
            )
                .into_response(),
        ));
    }
    let mut user_msg = match persist_user_message(state, &thread, &input).await {
        Ok(m) => m,
        Err(e) => {
            if e.downcast_ref::<DuplicateClientMessageId>().is_some() {
                return Err(Box::new(
                    (
                        StatusCode::CONFLICT,
                        Json(ApiError::new("message with this client id already exists")),
                    )
                        .into_response(),
                ));
            }
            return Err(Box::new(map_err_internal(e).into_response()));
        }
    };
    let user_msg_id = user_msg.id;
    let _ = state.db.touch_thread_activity(&id).await;

    let prepared = prepare_send(state, &user, &mut thread, input, &mut user_msg).await;
    let (input, env_mode_downgraded) = match prepared {
        Ok(prepared) => prepared,
        Err(resp) => {
            if let Err(e) = state.db.delete_message(user_msg_id).await {
                tracing::error!(error = %e, "failed to roll back unsent user message");
                return Err(Box::new(map_err_internal(e).into_response()));
            }
            return Err(resp);
        }
    };

    match state
        .thread_runner
        .start(id.clone(), user.id, {
            let state = state.clone();
            move |run| {
                run_thread(
                    state,
                    run,
                    user,
                    thread,
                    input,
                    user_msg,
                    env_mode_downgraded,
                )
            }
        })
        .await
    {
        Ok(run) => Ok(run),
        Err(e) => {
            // Roll back the user message we just inserted; the client will
            // restore its composer and retry/resume instead.
            if let Err(err) = state.db.delete_message(user_msg_id).await {
                tracing::error!(error = %err, "failed to roll back optimistic user message");
                return Err(Box::new(map_err_internal(err).into_response()));
            }
            let message = match e {
                crate::thread_runner::StartError::AlreadyRunning => "thread is already running",
                crate::thread_runner::StartError::UpdateInProgress => "server update in progress",
            };
            Err(Box::new(
                (StatusCode::CONFLICT, Json(ApiError::new(message))).into_response(),
            ))
        }
    }
}

async fn prepare_send(
    state: &AppState,
    user: &crate::db::UserRow,
    thread: &mut ThreadRow,
    mut input: SendInput,
    user_msg: &mut crate::db::MessageRow,
) -> Result<(SendInput, bool), Box<Response>> {
    let env_mode_downgraded = match ensure_thread_worktree(state, user, thread).await {
        Ok(v) => v,
        Err(e) => {
            return Err(Box::new(
                (
                    StatusCode::INTERNAL_SERVER_ERROR,
                    Json(ApiError::new(format!("worktree setup failed: {e}"))),
                )
                    .into_response(),
            ));
        }
    };
    resolve_context_refs(state, user, thread, &mut input).await;
    resolve_thread_refs(state, user.id, thread, &mut input).await;
    resolve_git_refs(state, user, thread, &mut input).await;
    if thread.isolation == crate::isolated_workspace::ISOLATED && !input.machine_ids.is_empty() {
        return Err(Box::new(
            (
                StatusCode::BAD_REQUEST,
                Json(ApiError::new(
                    "machine references are not supported in an isolated workspace",
                )),
            )
                .into_response(),
        ));
    }
    resolve_machine_refs(state, user, &mut input).await?;
    if input.prompt.trim().is_empty()
        && input.attachments.is_empty()
        && input.context_refs.is_empty()
        && input.thread_refs.is_empty()
        && input.git_refs.is_empty()
        && input.machine_refs.is_empty()
    {
        return Err(Box::new(
            (
                StatusCode::BAD_REQUEST,
                Json(ApiError::new("prompt is required")),
            )
                .into_response(),
        ));
    }

    let attachments = serde_json::to_string(&input.att_meta).unwrap_or_else(|_| "[]".into());
    if attachments != user_msg.attachments {
        state
            .db
            .update_message_attachments(user_msg.id, &attachments)
            .await
            .map_err(|e| Box::new(map_err_internal(e).into_response()))?;
        user_msg.attachments = attachments;
    }
    Ok((input, env_mode_downgraded))
}

#[derive(Debug, Clone)]
pub(crate) struct SendInput {
    pub prompt: String,
    pub mode: String,
    pub attachments: Vec<Attachment>,
    pub att_meta: Vec<serde_json::Value>,
    pub client_message_id: Option<String>,
    /// Raw context paths sent by the client (files panel drag & drop).
    pub context_paths: Vec<ContextPathIn>,
    /// Context paths resolved against the project root; filled in while the
    /// already-persisted message is prepared for the provider.
    pub context_refs: Vec<ContextRef>,
    /// Raw thread ids sent by the client (sidebar drag & drop).
    pub referenced_thread_ids: Vec<String>,
    /// Referenced threads with their recent history; filled in while the
    /// already-persisted message is prepared for the provider.
    pub thread_refs: Vec<ThreadRef>,
    /// Raw git host references sent by the client (review panel drag & drop).
    pub git_ref_inputs: Vec<GitRefIn>,
    /// Git host references validated against the thread project remote.
    pub git_refs: Vec<GitRefIn>,
    /// Raw machine ids sent by the client (`@` picks in the composer).
    pub machine_ids: Vec<i64>,
    /// Referenced machines; filled in while the
    /// already-persisted message is prepared for the provider.
    pub machine_refs: Vec<crate::db::machines::MachineRow>,
    /// Machine-control token minted in `run_thread` when `machine_refs`
    /// is non-empty. The prompt block points agents at it.
    pub machine_token: Option<String>,
}

/// Per-file attachment cap, enforced while streaming so an oversized file
/// is rejected before its whole body sits in memory.
const MAX_ATTACHMENT_BYTES: usize = 8 * 1024 * 1024;
/// Combined attachment cap per message. Prompt bodies are uncapped, but
/// attachments are not: without a total, many under-cap files could still
/// exhaust memory.
const MAX_ATTACHMENTS_TOTAL_BYTES: usize = 64 * 1024 * 1024;

/// Attachment count cap per message: zero-byte files slip under the byte
/// totals, so the count needs its own bound.
const MAX_ATTACHMENTS: usize = 32;

/// Cap for one named text field. Send routes opt out of the global body
/// limit, so without a per-field bound an authenticated client could
/// buffer an unbounded prompt or id list in memory. 32 MiB is far above
/// any legitimate field.
const MAX_FIELD_BYTES: usize = 32 * 1024 * 1024;

/// Read a multipart field into memory with a hard cap.
async fn read_field_capped(
    field: &mut axum::extract::multipart::Field<'_>,
) -> Result<Vec<u8>, Box<Response>> {
    let mut data = Vec::new();
    loop {
        match field.chunk().await {
            Ok(Some(chunk)) => {
                if data.len() + chunk.len() > MAX_FIELD_BYTES {
                    return Err(Box::new(
                        (
                            StatusCode::PAYLOAD_TOO_LARGE,
                            Json(ApiError::new("text field too large")),
                        )
                            .into_response(),
                    ));
                }
                data.extend_from_slice(&chunk);
            }
            Ok(None) => return Ok(data),
            Err(e) => return Err(Box::new(crate::api::files::multipart_err(e))),
        }
    }
}

pub(crate) fn sanitize_sse_data(s: &str) -> String {
    s.replace("\r\n", "\n").replace('\r', "\n")
}

/// Raw result of reading a send-style multipart body. `prompt` stays an
/// `Option` so callers can tell "field absent" (regenerate) apart from
/// "field present but empty".
#[derive(Debug, Default)]
pub(crate) struct SendFields {
    pub prompt: Option<String>,
    pub mode: String,
    pub client_message_id: Option<String>,
    pub attachments: Vec<Attachment>,
    pub att_meta: Vec<serde_json::Value>,
    pub context_paths: Vec<ContextPathIn>,
    pub referenced_thread_ids: Vec<String>,
    pub git_ref_inputs: Vec<GitRefIn>,
    pub machine_ids: Vec<i64>,
}

pub(crate) async fn read_send_fields(
    mut multipart: Multipart,
) -> Result<SendFields, Box<Response>> {
    let mut fields = SendFields::default();

    let mut attachments_total = 0usize;
    loop {
        let mut field = match multipart.next_field().await {
            Ok(Some(field)) => field,
            Ok(None) => break,
            // A truncated body must not be mistaken for missing fields; on
            // the resend endpoint "no prompt" means regenerate and deletes
            // the tail.
            Err(e) => return Err(Box::new(crate::api::files::multipart_err(e))),
        };
        let name = field.name().unwrap_or("").to_string();
        let filename = field.file_name().unwrap_or("").to_string();
        let mime = field
            .content_type()
            .unwrap_or("application/octet-stream")
            .to_string();
        if !filename.is_empty() {
            let mut data = Vec::new();
            loop {
                match field.chunk().await {
                    Ok(Some(chunk)) => {
                        if data.len() + chunk.len() > MAX_ATTACHMENT_BYTES {
                            return Err(Box::new(
                                (
                                    StatusCode::PAYLOAD_TOO_LARGE,
                                    Json(ApiError::new("attachment too large (max 8 MiB)")),
                                )
                                    .into_response(),
                            ));
                        }
                        data.extend_from_slice(&chunk);
                    }
                    Ok(None) => break,
                    Err(e) => return Err(Box::new(crate::api::files::multipart_err(e))),
                }
            }
            if fields.attachments.len() >= MAX_ATTACHMENTS {
                return Err(Box::new(
                    (
                        StatusCode::PAYLOAD_TOO_LARGE,
                        Json(ApiError::new("too many attachments (max 32)")),
                    )
                        .into_response(),
                ));
            }
            attachments_total += data.len();
            if attachments_total > MAX_ATTACHMENTS_TOTAL_BYTES {
                return Err(Box::new(
                    (
                        StatusCode::PAYLOAD_TOO_LARGE,
                        Json(ApiError::new("attachments too large (max 64 MiB total)")),
                    )
                        .into_response(),
                ));
            }
            fields.att_meta.push(serde_json::json!({
                "filename": filename,
                "mime": mime,
                "size": data.len(),
                // Position in `attachments`; lets clients fetch the stored
                // blob from the attachment endpoint.
                "index": fields.attachments.len(),
            }));
            fields.attachments.push(Attachment {
                filename: filename.clone(),
                mime,
                data,
            });
            continue;
        }
        match name.as_str() {
            "prompt"
            | "mode"
            | "client_message_id"
            | "context_paths"
            | "referenced_thread_ids"
            | "git_refs"
            | "machine_ids" => {}
            // Drain unrecognized fields without buffering them; send bodies
            // are uncapped, so a stray huge field must not land in memory.
            _ => {
                loop {
                    match field.chunk().await {
                        Ok(Some(_)) => {}
                        Ok(None) => break,
                        Err(e) => return Err(Box::new(crate::api::files::multipart_err(e))),
                    }
                }
                continue;
            }
        }
        let bytes = read_field_capped(&mut field).await?;
        if name == "prompt" {
            fields.prompt = Some(String::from_utf8_lossy(&bytes).to_string());
        } else if name == "mode" {
            let raw = String::from_utf8_lossy(&bytes).to_string();
            fields.mode = normalize_mode(&raw);
        } else if name == "client_message_id" {
            let s = String::from_utf8_lossy(&bytes).to_string();
            if s.len() > MAX_CLIENT_MESSAGE_ID_LEN {
                return Err(Box::new(
                    (
                        StatusCode::BAD_REQUEST,
                        Json(ApiError::new("client_message_id too long")),
                    )
                        .into_response(),
                ));
            }
            if !s.is_empty() {
                fields.client_message_id = Some(s);
            }
        } else if name == "context_paths" {
            let raw = String::from_utf8_lossy(&bytes).to_string();
            match super::context_refs::parse_context_paths(&raw) {
                Ok(paths) => fields.context_paths.extend(paths),
                Err(e) => {
                    return Err(Box::new(
                        (StatusCode::BAD_REQUEST, Json(ApiError::new(&e))).into_response(),
                    ))
                }
            }
            // The field may repeat; the per-field cap must hold for the
            // accumulated list too.
            if fields.context_paths.len() > super::context_refs::MAX_CONTEXT_REFS {
                return Err(Box::new(
                    (
                        StatusCode::BAD_REQUEST,
                        Json(ApiError::new("too many context paths")),
                    )
                        .into_response(),
                ));
            }
        } else if name == "referenced_thread_ids" {
            let raw = String::from_utf8_lossy(&bytes).to_string();
            match super::thread_refs::parse_referenced_thread_ids(&raw) {
                Ok(ids) => fields.referenced_thread_ids.extend(ids),
                Err(e) => {
                    return Err(Box::new(
                        (StatusCode::BAD_REQUEST, Json(ApiError::new(&e))).into_response(),
                    ))
                }
            }
            if fields.referenced_thread_ids.len() > super::thread_refs::MAX_THREAD_REFS {
                return Err(Box::new(
                    (
                        StatusCode::BAD_REQUEST,
                        Json(ApiError::new("too many referenced threads")),
                    )
                        .into_response(),
                ));
            }
        } else if name == "git_refs" {
            let raw = String::from_utf8_lossy(&bytes).to_string();
            match super::git_refs::parse_git_refs(&raw) {
                Ok(refs) => fields.git_ref_inputs.extend(refs),
                Err(e) => {
                    return Err(Box::new(
                        (StatusCode::BAD_REQUEST, Json(ApiError::new(&e))).into_response(),
                    ))
                }
            }
            if fields.git_ref_inputs.len() > super::git_refs::MAX_GIT_REFS {
                return Err(Box::new(
                    (
                        StatusCode::BAD_REQUEST,
                        Json(ApiError::new("too many git references")),
                    )
                        .into_response(),
                ));
            }
        } else if name == "machine_ids" {
            let raw = String::from_utf8_lossy(&bytes).to_string();
            match parse_machine_ids(&raw) {
                Ok(ids) => fields.machine_ids.extend(ids),
                Err(e) => {
                    return Err(Box::new(
                        (StatusCode::BAD_REQUEST, Json(ApiError::new(&e))).into_response(),
                    ))
                }
            }
            if fields.machine_ids.len() > super::machine_refs::MAX_MACHINE_REFS {
                return Err(Box::new(
                    (
                        StatusCode::BAD_REQUEST,
                        Json(ApiError::new("too many machine references")),
                    )
                        .into_response(),
                ));
            }
        }
    }
    if fields.mode.is_empty() {
        fields.mode = "code".to_string();
    }
    Ok(fields)
}

/// Validate raw send fields into a [SendInput]. Requires a non-empty prompt,
/// an attachment, or at least one context/thread reference.
pub(crate) fn send_input_from_fields(fields: SendFields) -> Result<SendInput, Box<Response>> {
    let prompt = match fields.prompt {
        Some(p) if !p.trim().is_empty() => p,
        // Attachments and references alone are valid messages: the attachment
        // blocks or context block make up the effective prompt sent to the provider.
        _ if !fields.attachments.is_empty()
            || !fields.context_paths.is_empty()
            || !fields.referenced_thread_ids.is_empty()
            || !fields.git_ref_inputs.is_empty()
            || !fields.machine_ids.is_empty() =>
        {
            String::new()
        }
        _ => {
            return Err(Box::new(
                (
                    StatusCode::BAD_REQUEST,
                    Json(ApiError::new("prompt is required")),
                )
                    .into_response(),
            ))
        }
    };
    Ok(SendInput {
        prompt,
        mode: fields.mode,
        attachments: fields.attachments,
        att_meta: fields.att_meta,
        client_message_id: fields.client_message_id,
        context_paths: fields.context_paths,
        context_refs: Vec::new(),
        referenced_thread_ids: fields.referenced_thread_ids,
        thread_refs: Vec::new(),
        git_ref_inputs: fields.git_ref_inputs,
        git_refs: Vec::new(),
        machine_ids: fields.machine_ids,
        machine_refs: Vec::new(),
        machine_token: None,
    })
}

pub(crate) async fn parse_send_multipart(multipart: Multipart) -> Result<SendInput, Box<Response>> {
    send_input_from_fields(read_send_fields(multipart).await?)
}

/// What a completed provider call produced, beyond the message parts.
pub(crate) struct ProviderOutcome {
    /// Session id when the provider created a new session this run.
    pub new_session_id: Option<String>,
    pub new_title: Option<String>,
    pub parts: Vec<MessagePart>,
    /// Usage reported by the provider, if any.
    pub usage: Option<UsageSnapshot>,
}

#[allow(clippy::too_many_arguments)]
pub(crate) async fn call_provider(
    state: &AppState,
    user: &crate::db::UserRow,
    thread: &ThreadRow,
    input: &SendInput,
    permission_callback: Option<PermissionCallback>,
    ask_callback: Option<AskCallback>,
    part_callback: Option<PartCallback>,
    cancel_signal: Arc<std::sync::atomic::AtomicBool>,
    run_id: &str,
) -> anyhow::Result<ProviderOutcome> {
    let target = super::plan::thread_target(state, thread).await?;
    let node = target.node;
    let working_dir = target.dir;
    let instance = crate::providers::instances::resolve(&state.db, &thread.provider_id)
        .await?
        .ok_or_else(|| {
            anyhow::anyhow!(
                "provider instance `{}` no longer exists",
                thread.provider_id
            )
        })?;
    if !instance.enabled {
        anyhow::bail!("provider instance `{}` is disabled", thread.provider_id);
    }
    instance.validate()?;

    // A node-bound thread runs its provider on the paired satellite. Node
    // credentials grant owner-level control of that machine, so remote
    // execution stays behind the owner boundary like every other node call.
    let provider: Arc<dyn crate::providers::Provider> =
        match &node {
            Some(node) => {
                if !user.is_owner {
                    anyhow::bail!("threads on paired machines are owner-only");
                }
                // Machine-control refs point the agent back at *this* hub's
                // address, which on the satellite resolves to an unrelated
                // loopback listener. Reject rather than leak the grant token.
                if !input.machine_refs.is_empty() {
                    anyhow::bail!("machine references are not supported on paired machines");
                }
                if instance.has_sensitive_env() {
                    anyhow::bail!("provider instances with sensitive environment are hub-only");
                }
                let client = crate::node_client::NodeClient::for_node_stream(state, node)
                    .ok_or_else(|| anyhow::anyhow!("node has no pairing credential"))?;
                let remote = crate::providers::RemoteProvider::from_instance(
                    client.with_proxy_user(&user.username),
                    &instance,
                    user.is_owner,
                )
                .with_computer_use(
                    user.is_owner
                        && thread.isolation != crate::isolated_workspace::ISOLATED
                        && state.db.get_computer_use_enabled().await.unwrap_or(false),
                );
                Arc::new(remote.with_orchestration_invoker(
                    crate::orchestration::service::remote_invoker(state),
                ))
            }
            None => state.provider_for(user, &thread.provider_id).await?,
        };

    // The callback stays attached for follow-ups too: some providers (codex)
    // only learn the durable session id after the first turn runs, so a
    // later correction must be able to overwrite a stale stored id.
    let session_callback: Option<SessionCallback> = {
        let thread_id = thread.id.clone();
        let provider_id = thread.provider_id.clone();
        let state_for_session = state.clone();
        Some({
            let cb: SessionCallback = Arc::new(move |sid: String| {
                let state = state_for_session.clone();
                let thread_id = thread_id.clone();
                let provider_id = provider_id.clone();
                Box::pin(async move {
                    if let Err(err) = state
                        .db
                        .update_thread_session(&thread_id, &provider_id, &sid, None)
                        .await
                    {
                        tracing::error!(error = %err, "failed to persist session id");
                    }
                })
            });
            cb
        })
    };

    // MCP servers are owner-managed and a stdio entry is arbitrary code
    // execution as the server user, matching the provider-command rule.
    let mut mcp_servers = if user.is_owner {
        state.db.get_mcp_servers(user.id).await.unwrap_or_else(|e| {
            tracing::warn!(error = %e, "failed to load mcp servers; running without them");
            Vec::new()
        })
    } else {
        Vec::new()
    };
    crate::mcp::inject_builtin_orchestrator(&mut mcp_servers);
    let orchestration_token = state.orchestration_grants.create(
        user.id,
        thread.id.clone(),
        run_id.to_string(),
        thread.permission_mode.clone(),
        input.mode.clone(),
        node.as_ref().map(|node| node.id.clone()),
    );
    match node.as_ref() {
        Some(node) => crate::mcp::attach_orchestration(
            &mut mcp_servers,
            &format!(
                "{}/api/node/orchestration/call",
                node.base_url.trim_end_matches('/')
            ),
            &orchestration_token,
            None,
        ),
        None => crate::mcp::attach_orchestration(
            &mut mcp_servers,
            &format!("{}/api/internal/orchestration/call", state.agent_base_url()),
            &orchestration_token,
            None,
        ),
    }
    // User-scope plugin `.mcp.json` servers merge under the same owner
    // gate: a stdio entry is code execution as the server user. Plugins on
    // a satellite merge theirs node-side, gated by the wire flag.
    if user.is_owner && thread.isolation != crate::isolated_workspace::ISOLATED {
        crate::plugins::merge_plugin_mcp(&state.config.home_dir, &mut mcp_servers).await;
    }
    let isolated = if thread.isolation == crate::isolated_workspace::ISOLATED {
        if !input.machine_refs.is_empty() {
            anyhow::bail!("machine references are not supported in an isolated workspace");
        }
        crate::isolated_workspace::filter_mcp(&mut mcp_servers);
        let base = state.agent_base_url();
        let launch = crate::isolated_workspace::lifecycle::ensure_thread(
            state,
            thread,
            &working_dir,
            &thread.provider_id,
            &crate::api::isolated::provider_bin(&instance.command_path),
            crate::api::isolated::orch_listen(&base),
            if node.is_some() {
                "/api/node/orchestration/call"
            } else {
                "/api/internal/orchestration/call"
            },
        )
        .await?;
        if !launch.pending {
            if let Some(url) = launch
                .env
                .iter()
                .find(|(key, _)| key == "DEVINORIUM_ORCHESTRATION_URL")
                .map(|(_, url)| url.clone())
            {
                crate::isolated_workspace::retarget_builtin(&mut mcp_servers, &url);
            }
        }
        Some(launch)
    } else {
        None
    };

    let options = SendOptions {
        model: thread.model.clone(),
        reasoning_effort: if thread.reasoning_effort.is_empty() {
            None
        } else {
            Some(thread.reasoning_effort.clone())
        },
        working_dir,
        permission_mode: thread.permission_mode.clone(),
        permissions: thread.permissions.clone(),
        attachments: input.attachments.clone(),
        permission_callback,
        ask_callback,
        part_callback,
        session_callback,
        interaction_mode: input.mode.clone(),
        cancel_signal: Some(cancel_signal),
        max_output_tokens: thread
            .max_output_tokens
            .and_then(|v| u64::try_from(v).ok())
            .filter(|v| *v > 0),
        mcp_servers,
        isolated,
    };

    // A leading `/skill args` reaches the Devin CLI verbatim - its ACP
    // server resolves slash commands natively. Other providers get the
    // skill body expanded inline so the workflow still applies. Expansion
    // runs on the user's text alone so the context/machine blocks appended
    // below land after the skill body instead of inside its args. For
    // node-bound threads the skill files live on the satellite, so the
    // wire request carries an expand flag instead of expanding here.
    // Devin resolves project/user skills natively, so only plugin-provided
    // commands expand inline for it. On a node-bound thread the satellite
    // runs its own hooks and expansion; the hub only ships the prompt.
    let mut user_prompt = if node.is_some() {
        input.prompt.clone()
    } else if instance.capabilities().native_slash_commands {
        crate::skills::expand_plugin_prompt(
            &input.prompt,
            &options.working_dir,
            &state.config.home_dir,
        )
        .await
    } else {
        crate::skills::expand_skill_prompt(
            &input.prompt,
            &options.working_dir,
            &state.config.home_dir,
        )
        .await
    };

    // Plugin hooks fire where the agent runs; node-bound threads get the
    // satellite's hooks instead (its plugins live on its filesystem).
    // Like plugin MCP servers, hooks are shell commands as the server
    // user, so they only fire for owner-initiated runs.
    if node.is_none() && user.is_owner && thread.isolation != crate::isolated_workspace::ISOLATED {
        let outcome = crate::plugins::run_hooks(
            &state.config.home_dir,
            crate::plugins::EVENT_PROMPT_SUBMIT,
            &options.working_dir,
            serde_json::json!({
                "session_id": thread.devin_session_id.as_deref().unwrap_or(""),
                "thread_id": thread.id,
                "prompt": user_prompt,
            }),
        )
        .await;
        if let Some(reason) = outcome.block {
            anyhow::bail!("prompt blocked by plugin hook: {reason}");
        }
        crate::plugins::append_context(&mut user_prompt, &outcome.context);
        if thread.devin_session_id.is_none() {
            let outcome = crate::plugins::run_hooks(
                &state.config.home_dir,
                crate::plugins::EVENT_SESSION_START,
                &options.working_dir,
                serde_json::json!({ "thread_id": thread.id }),
            )
            .await;
            crate::plugins::append_context(&mut user_prompt, &outcome.context);
        }
    }

    let prompt = prompt_with_machine_refs(
        &prompt_with_git_refs(
            &prompt_with_thread_refs(
                &prompt_with_refs(&user_prompt, &input.context_refs),
                &input.thread_refs,
            ),
            &input.git_refs,
        ),
        &input.machine_refs,
        input.machine_token.as_deref(),
        &state.agent_base_url(),
    );
    let mut prompt = prompt;
    if thread.isolation == crate::isolated_workspace::ISOLATED
        && thread.devin_session_id.is_none()
        && node.is_none()
    {
        prompt.push_str("\n\n");
        prompt.push_str(crate::isolated_workspace::SESSION_HINT);
    }
    // `options` moves into the request; the Stop hook below still needs
    // the working dir afterwards.
    let hook_dir = options.working_dir.clone();
    let result = if let Some(sid) = thread.devin_session_id.as_ref() {
        provider
            .send(SendRequest {
                session_id: sid.clone(),
                prompt,
                options,
            })
            .await
            .map(|r| ProviderOutcome {
                new_session_id: None,
                new_title: None,
                parts: r.parts,
                usage: r.usage,
            })
    } else {
        provider
            .start(StartRequest { prompt, options })
            .await
            .map(|r| ProviderOutcome {
                new_session_id: Some(r.session_id),
                new_title: Some(r.title),
                parts: r.parts,
                usage: r.usage,
            })
    };
    if node.is_none() && user.is_owner && thread.isolation != crate::isolated_workspace::ISOLATED {
        // A Stop hook cannot block the turn that already finished; its
        // outcome is a side channel only (notifications, bookkeeping).
        let stop_session = result
            .as_ref()
            .ok()
            .and_then(|r| r.new_session_id.as_deref())
            .or(thread.devin_session_id.as_deref())
            .unwrap_or("");
        let _ = crate::plugins::run_hooks(
            &state.config.home_dir,
            crate::plugins::EVENT_STOP,
            &hook_dir,
            serde_json::json!({
                "session_id": stop_session,
                "thread_id": thread.id,
                "stop_hook_active": false,
            }),
        )
        .await;
    }
    result
}

#[cfg(test)]
mod tests {
    use super::{parse_send_multipart, sanitize_sse_data, GitRefIn};
    use axum::body::Body;
    use axum::extract::{FromRequest, Multipart};
    use axum::http::{Request, StatusCode};

    #[test]
    fn sanitize_sse_data_normalizes_newlines() {
        assert_eq!(
            sanitize_sse_data("line1\r\nline2\rline3"),
            "line1\nline2\nline3"
        );
        assert_eq!(sanitize_sse_data("plain\n"), "plain\n");
    }

    #[tokio::test]
    async fn parse_send_multipart_extracts_prompt_mode_client_id_and_attachment() {
        let body = "--boundary\r\n\
            Content-Disposition: form-data; name=\"prompt\"\r\n\r\n\
            hello\r\n\
            --boundary\r\n\
            Content-Disposition: form-data; name=\"mode\"\r\n\r\n\
            plan\r\n\
            --boundary\r\n\
            Content-Disposition: form-data; name=\"client_message_id\"\r\n\r\n\
            cm-123\r\n\
            --boundary\r\n\
            Content-Disposition: form-data; name=\"attachment\"; filename=\"note.txt\"\r\n\
            Content-Type: text/plain\r\n\r\n\
            file body\r\n\
            --boundary--\r\n";
        let req = Request::builder()
            .method("POST")
            .header("content-type", "multipart/form-data; boundary=boundary")
            .body(Body::from(body.as_bytes().to_vec()))
            .unwrap();
        let multipart = Multipart::from_request(req, &()).await.unwrap();
        let input = parse_send_multipart(multipart).await.unwrap();
        assert_eq!(input.prompt, "hello");
        assert_eq!(input.mode, "plan");
        assert_eq!(input.client_message_id.as_deref(), Some("cm-123"));
        assert_eq!(input.attachments.len(), 1);
        assert_eq!(input.attachments[0].filename, "note.txt");
        assert_eq!(input.attachments[0].data, b"file body");
        assert_eq!(input.att_meta[0]["filename"], "note.txt");
        // The metadata index is the upload's position among sent files; the
        // attachment endpoint serves the blob under that key.
        assert_eq!(input.att_meta[0]["index"], 0);
    }

    #[tokio::test]
    async fn parse_send_multipart_accepts_attachment_without_prompt() {
        let body = "--boundary\r\n\
            content-type: image/png\r\n\
            content-disposition: form-data; name=\"file\"; filename=\"image.png\"\r\n\r\n\
            png bytes\r\n\
            --boundary--\r\n";
        let req = Request::builder()
            .method("POST")
            .header("content-type", "multipart/form-data; boundary=boundary")
            .body(Body::from(body.as_bytes().to_vec()))
            .unwrap();
        let multipart = Multipart::from_request(req, &()).await.unwrap();
        let input = parse_send_multipart(multipart).await.unwrap();
        assert_eq!(input.prompt, "");
        assert_eq!(input.attachments.len(), 1);
        assert_eq!(input.attachments[0].mime, "image/png");
    }

    #[tokio::test]
    async fn parse_send_multipart_rejects_too_long_client_id() {
        let long_id = "x".repeat(65);
        let body = format!(
            "--boundary\r\n\
            Content-Disposition: form-data; name=\"prompt\"\r\n\r\n\
            hello\r\n\
            --boundary\r\n\
            Content-Disposition: form-data; name=\"client_message_id\"\r\n\r\n\
            {long_id}\r\n\
            --boundary--\r\n"
        );
        let req = Request::builder()
            .method("POST")
            .header("content-type", "multipart/form-data; boundary=boundary")
            .body(Body::from(body.into_bytes()))
            .unwrap();
        let multipart = Multipart::from_request(req, &()).await.unwrap();
        let resp = parse_send_multipart(multipart).await.unwrap_err();
        assert_eq!(resp.status(), StatusCode::BAD_REQUEST);
    }

    #[tokio::test]
    async fn parse_send_multipart_rejects_oversized_text_field() {
        let big = "x".repeat(super::MAX_FIELD_BYTES + 1);
        let body = format!(
            "--boundary\r\n\
            Content-Disposition: form-data; name=\"prompt\"\r\n\r\n\
            {big}\r\n\
            --boundary--\r\n"
        );
        let req = Request::builder()
            .method("POST")
            .header("content-type", "multipart/form-data; boundary=boundary")
            .body(Body::from(body.into_bytes()))
            .unwrap();
        let multipart = Multipart::from_request(req, &()).await.unwrap();
        let resp = parse_send_multipart(multipart).await.unwrap_err();
        assert_eq!(resp.status(), StatusCode::PAYLOAD_TOO_LARGE);
    }

    async fn status_for(fields: &[(&str, &str)]) -> StatusCode {
        let mut body = String::new();
        for (name, value) in fields {
            body.push_str("--boundary\r\n");
            body.push_str(&format!(
                "Content-Disposition: form-data; name=\"{name}\"\r\n\r\n{value}\r\n"
            ));
        }
        body.push_str("--boundary--\r\n");
        let req = Request::builder()
            .method("POST")
            .header("content-type", "multipart/form-data; boundary=boundary")
            .body(Body::from(body.into_bytes()))
            .unwrap();
        let multipart = Multipart::from_request(req, &()).await.unwrap();
        match parse_send_multipart(multipart).await {
            Ok(_) => StatusCode::OK,
            Err(resp) => resp.status(),
        }
    }

    fn git_ref() -> GitRefIn {
        GitRefIn {
            kind: "issue".into(),
            provider: "gitlab".into(),
            hostname: "gitlab.example.com".into(),
            project_path: "group/project".into(),
            iid: 5,
            title: "Something broke".into(),
            web_url: "https://gitlab.example.com/group/project/-/issues/5".into(),
            state: "opened".into(),
            source_branch: String::new(),
            target_branch: String::new(),
            draft: false,
            labels: vec![],
        }
    }

    #[tokio::test]
    async fn parse_send_multipart_accepts_refs_only_git_message() {
        let refs = serde_json::to_string(&vec![git_ref()]).unwrap();
        let fields: Vec<(&str, &str)> = vec![("git_refs", &refs)];
        assert_eq!(status_for(&fields).await, StatusCode::OK);
    }

    #[tokio::test]
    async fn parse_send_multipart_caps_accumulated_git_refs() {
        let refs = serde_json::to_string(&vec![
            git_ref(),
            GitRefIn {
                iid: 6,
                ..git_ref()
            },
            GitRefIn {
                iid: 7,
                ..git_ref()
            },
            GitRefIn {
                iid: 8,
                ..git_ref()
            },
            GitRefIn {
                iid: 9,
                ..git_ref()
            },
            GitRefIn {
                iid: 10,
                ..git_ref()
            },
            GitRefIn {
                iid: 11,
                ..git_ref()
            },
            GitRefIn {
                iid: 12,
                ..git_ref()
            },
        ])
        .unwrap();
        let fields: Vec<(&str, &str)> =
            vec![("prompt", "hi"), ("git_refs", &refs), ("git_refs", &refs)];
        assert_eq!(status_for(&fields).await, StatusCode::BAD_REQUEST);
    }

    #[tokio::test]
    async fn parse_send_multipart_caps_accumulated_machine_ids() {
        // Two fields each under the per-field cap must still hit the
        // accumulated limit.
        let ids = serde_json::to_string(&vec![1, 2, 3, 4, 5, 6, 7, 8]).unwrap();
        let fields: Vec<(&str, &str)> = vec![
            ("prompt", "hi"),
            ("machine_ids", &ids),
            ("machine_ids", &ids),
        ];
        assert_eq!(status_for(&fields).await, StatusCode::BAD_REQUEST);
    }

    #[tokio::test]
    async fn parse_send_multipart_caps_accumulated_context_paths() {
        let paths = serde_json::to_string(&vec![serde_json::json!({"path": "a.rs"}); 64]).unwrap();
        let fields: Vec<(&str, &str)> = vec![
            ("prompt", "hi"),
            ("context_paths", &paths),
            ("context_paths", &paths),
        ];
        assert_eq!(status_for(&fields).await, StatusCode::BAD_REQUEST);
    }

    #[tokio::test]
    async fn parse_send_multipart_accepts_fields_within_accumulated_cap() {
        let ids = serde_json::to_string(&vec![1, 2]).unwrap();
        let fields: Vec<(&str, &str)> = vec![
            ("prompt", "hi"),
            ("machine_ids", &ids),
            ("machine_ids", &ids),
        ];
        assert_eq!(status_for(&fields).await, StatusCode::OK);
    }

    #[tokio::test]
    async fn parse_send_multipart_caps_attachment_count() {
        let mut body = String::from(
            "--boundary\r\n\
            Content-Disposition: form-data; name=\"prompt\"\r\n\r\n\
            hi\r\n",
        );
        for _ in 0..33 {
            body.push_str(
                "--boundary\r\n\
                Content-Disposition: form-data; name=\"attachment\"; filename=\"z.txt\"\r\n\r\n\
                \r\n",
            );
        }
        body.push_str("--boundary--\r\n");
        let req = Request::builder()
            .method("POST")
            .header("content-type", "multipart/form-data; boundary=boundary")
            .body(Body::from(body.into_bytes()))
            .unwrap();
        let multipart = Multipart::from_request(req, &()).await.unwrap();
        let resp = parse_send_multipart(multipart).await.unwrap_err();
        assert_eq!(resp.status(), StatusCode::PAYLOAD_TOO_LARGE);
    }
}
