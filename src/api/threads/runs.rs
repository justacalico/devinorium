//! Run lifecycle: status, stop, events, and the background provider runner.

use std::sync::atomic::Ordering;
use std::sync::{Arc, Mutex};

use axum::extract::{Path, State};
use axum::http::StatusCode;
use axum::response::sse::{Event, Sse};
use axum::response::{IntoResponse, Response};
use axum::Json;
use futures::stream::{BoxStream, StreamExt as FuturesStreamExt};
use tokio_stream::wrappers::BroadcastStream;
use tokio_stream::StreamExt as TokioStreamExt;

use crate::api::map_err_internal;
use crate::api::ApiError;
use crate::auth::session::CurrentUser;
use crate::db::{MessageRow, NewMessage, ThreadRow, UserRow};
use crate::plan::PlanAccumulator;
use crate::providers::{
    bound_tool_output_part, collect_text, collect_thinking, strip_plan_markup_from_parts,
    MessagePart, PartCallback, PartEvent,
};
use crate::thread_runner::{RunState, RunStatus};
use crate::AppState;

use super::permissions::{build_ask_callback, build_permission_callback};
use super::persistence::{
    persist_assistant_reply, persist_run_plan, persist_stopped_marker,
    save_partial_assistant_message, update_thread_title_from_send,
};
use super::send::{ProviderOutcome, SendInput};
use super::worktree::{snapshot_worktree_paths, sync_agent_created_worktree};
use super::MessageOut;

/// Get the current run status for a thread. Returns the active or most recent
/// run, or `{"status":"idle"}` if the thread has no run in memory.
pub(super) async fn get_run(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
) -> Response {
    match state.db.get_thread(&id, user.id).await {
        Ok(Some(_)) => {}
        Ok(None) => {
            return (StatusCode::NOT_FOUND, Json(ApiError::new("not found"))).into_response();
        }
        Err(e) => return map_err_internal(e).into_response(),
    }

    match state.thread_runner.get(&id).await {
        Some(run) => Json(run.snapshot().await).into_response(),
        None => Json(serde_json::json!({
            "run_id": null,
            "thread_id": id,
            "status": RunStatus::Idle.to_string(),
            "started_at": null,
            "updated_at": null,
            "error": null,
            "thinking_active": false,
            "parts": [],
            "permission_request": null,
            "ask_request": null,
            "plan": null,
            "rate_limit": null,
            "last_seq": 0,
        }))
        .into_response(),
    }
}

/// Return the ids of all currently running threads for the caller.
/// This avoids the N+1 cost of polling `/api/threads/:id/run` for every thread.
pub(super) async fn list_runs(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
) -> Response {
    let running = state.thread_runner.running_ids().await;
    match state.db.filter_user_thread_ids(user.id, &running).await {
        Ok(ids) => Json(serde_json::json!({"running_ids": ids })).into_response(),
        Err(e) => map_err_internal(e).into_response(),
    }
}

/// SSE stream of run status transitions across all of the caller's threads.
/// The sidebar uses it so every tile updates the moment a run starts, asks
/// for input, or finishes — not only the thread currently open.
///
/// On connect the stream sends one `runs` event carrying the current
/// running ids plus every run still tracked (including recently finished
/// ones kept by the retention tail) with status and attention flag, then
/// live `run_status` events. A subscriber that lags behind the broadcast
/// window gets a fresh `runs` snapshot instead of silent gaps.
pub(super) async fn runs_events(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
) -> Response {
    // Count the client before any await so teardown sees a connection that is
    // still being established. Subscribe before computing the snapshot so a
    // run that starts while the snapshot is being built still lands live.
    let presence = state.thread_runner.attach_run_events_client();
    let receiver = state.thread_runner.subscribe_lifecycle();
    let snapshot = runs_snapshot_event(&state.thread_runner, user.id).await;

    let runner = state.thread_runner.clone();
    let user_id = user.id;
    let live = TokioStreamExt::filter_map(
        TokioStreamExt::then(BroadcastStream::new(receiver), move |res| {
            let runner = runner.clone();
            async move {
                match res {
                    // The event carries the owner's id captured at run start,
                    // so filtering needs no DB lookup and still works when
                    // the thread row was deleted mid-run.
                    Ok(ev) if ev.user_id == user_id => Some(Ok::<_, std::convert::Infallible>(
                        Event::default()
                            .event("run_status")
                            .data(serde_json::to_string(&ev).unwrap_or_else(|_| "{}".into())),
                    )),
                    Ok(_) => None,
                    // Lagged behind the broadcast window: resend a full
                    // snapshot so the client can reconcile instead of
                    // silently missing transitions.
                    Err(_) => Some(Ok(runs_snapshot_event(&runner, user_id).await)),
                }
            }
        }),
        |opt| opt,
    );

    let stream = TokioStreamExt::chain(tokio_stream::once(Ok(snapshot)), live);
    let stream = FuturesStreamExt::map(stream, move |event| {
        let _presence = &presence;
        event
    });
    Sse::new(FuturesStreamExt::boxed(stream))
        .keep_alive(
            axum::response::sse::KeepAlive::new().interval(std::time::Duration::from_secs(15)),
        )
        .into_response()
}

/// Build the `runs` snapshot event carrying the caller's live and recently
/// finished runs with their status and attention flag.
async fn runs_snapshot_event(runner: &crate::thread_runner::ThreadRunner, user_id: i64) -> Event {
    let mut running_ids = Vec::new();
    let mut runs = Vec::new();
    for run in runner.all_runs().await {
        if run.user_id != user_id {
            continue;
        }
        let status = *run.status.read().await;
        if status == RunStatus::Running {
            running_ids.push(run.thread_id.clone());
        }
        runs.push(serde_json::json!({
            "thread_id": run.thread_id,
            "run_id": run.run_id,
            "status": status,
            "attention": if status == RunStatus::Running {
                run.current_attention()
            } else {
                None
            },
        }));
    }
    let payload = serde_json::json!({"running_ids": running_ids, "runs": runs});
    Event::default().event("runs").data(payload.to_string())
}

/// Stop the currently running model/ACP session for a thread.
pub(super) async fn stop(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
) -> Response {
    match state.db.get_thread(&id, user.id).await {
        Ok(Some(_)) => {}
        Ok(None) => {
            return (StatusCode::NOT_FOUND, Json(ApiError::new("not found"))).into_response();
        }
        Err(e) => return map_err_internal(e).into_response(),
    }

    match state.thread_runner.stop(&id).await {
        Some(snapshot) => {
            crate::orchestration::cancellation::stop_running_children(&state, user.id, &id).await;
            // The run task normally closes the turn itself (partial reply or
            // the stopped marker), but a provider that ignores cancellation
            // is hard-aborted about ten seconds from now and never reaches
            // that code — leaving the user message as the tail, which the UI
            // reads as "working" forever. Once the task is gone, close the
            // turn if it died before persisting a terminal row.
            let watchdog = state.clone();
            let tid = id.clone();
            let uid = user.id;
            tokio::spawn(async move {
                watchdog
                    .thread_runner
                    .wait_finished(&tid, std::time::Duration::from_secs(15))
                    .await;
                // A newer run may own the thread by now; its user message is
                // a legitimate tail, so leave it alone while it is live.
                if let Some(current) = watchdog.thread_runner.get(&tid).await {
                    if *current.status.read().await == RunStatus::Running {
                        return;
                    }
                }
                if let Ok(Some(thread)) = watchdog.db.get_thread(&tid, uid).await {
                    if thread.last_message_role.as_deref() == Some("user") {
                        persist_stopped_marker(&watchdog, &thread).await;
                    }
                }
            });
            Json(snapshot).into_response()
        }
        None => (StatusCode::NOT_FOUND, Json(ApiError::new("no active run"))).into_response(),
    }
}

/// Subscribe to the events of the current run as an SSE stream. Reconnecting
/// clients can resume watching a long-running thread without sending a new
/// message.
pub(super) async fn events(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
) -> Response {
    match state.db.get_thread(&id, user.id).await {
        Ok(Some(_)) => {}
        Ok(None) => {
            return (StatusCode::NOT_FOUND, Json(ApiError::new("not found"))).into_response();
        }
        Err(e) => return map_err_internal(e).into_response(),
    }

    match state.thread_runner.get(&id).await {
        Some(run) => events_stream(run).await.into_response(),
        None => (StatusCode::NOT_FOUND, Json(ApiError::new("no active run"))).into_response(),
    }
}

pub(crate) async fn events_stream(
    run: Arc<RunState>,
) -> Sse<BoxStream<'static, Result<Event, std::convert::Infallible>>> {
    // Subscribe first so events emitted while the snapshot is being built are
    // captured in the live stream and not lost.
    let live: BoxStream<'static, Result<Event, std::convert::Infallible>> = match run.subscribe() {
        Some(receiver) => {
            let run = run.clone();
            FuturesStreamExt::boxed(TokioStreamExt::then(
                BroadcastStream::new(receiver),
                move |res| {
                    let run = run.clone();
                    async move {
                        match res {
                            Ok(ev) => {
                                let data = if ev.event == "error" {
                                    super::send::sanitize_sse_data(&ev.data)
                                } else {
                                    ev.data
                                };
                                Ok::<_, std::convert::Infallible>(
                                    Event::default()
                                        .event(&ev.event)
                                        .id(ev.seq.to_string())
                                        .data(data),
                                )
                            }
                            // The client fell behind and events were dropped.
                            // A missed `permission_request` would strand the
                            // run, so send a fresh snapshot to resync from.
                            Err(_) => {
                                let snapshot = run.snapshot().await;
                                let state_json = serde_json::to_string(&snapshot)
                                    .unwrap_or_else(|_| "{}".to_string());
                                Ok(Event::default().event("state").data(state_json))
                            }
                        }
                    }
                },
            ))
        }
        None => FuturesStreamExt::boxed(tokio_stream::empty()),
    };

    let snapshot = run.snapshot().await;
    let state_json = serde_json::to_string(&snapshot).unwrap_or_else(|_| "{}".to_string());
    let state_event =
        Ok::<_, std::convert::Infallible>(Event::default().event("state").data(state_json));
    let initial = tokio_stream::once(state_event);

    // Keep-alive comments matter here even though run events can stream
    // constantly: thinking and long tool calls leave the socket idle, and
    // proxies/NATs drop silent connections. A dropped stream made clients
    // mark still-running turns as failed.
    Sse::new(FuturesStreamExt::boxed(FuturesStreamExt::chain(
        initial, live,
    )))
    .keep_alive(axum::response::sse::KeepAlive::new().interval(std::time::Duration::from_secs(15)))
}

struct RevokeOrchestrationGrants {
    state: AppState,
    thread_id: String,
}

impl Drop for RevokeOrchestrationGrants {
    fn drop(&mut self) {
        self.state
            .orchestration_grants
            .revoke_thread(&self.thread_id);
        self.state
            .computer
            .release_owner(&format!("thread:{}", self.thread_id));
    }
}

pub(crate) async fn run_thread(
    state: AppState,
    run: Arc<RunState>,
    user: UserRow,
    mut thread: ThreadRow,
    mut input: SendInput,
    user_msg: MessageRow,
    env_mode_downgraded: bool,
) -> anyhow::Result<()> {
    // The thread may have been deleted between the send being accepted and
    // this task starting; bail before the provider can touch the worktree.
    if state.db.get_thread(&thread.id, user.id).await?.is_none() {
        return Ok(());
    }
    let _revoke_orchestration_grants = RevokeOrchestrationGrants {
        state: state.clone(),
        thread_id: thread.id.clone(),
    };

    // Referenced machines get a control token that stays valid for the
    // life of the server, so later turns can keep driving them.
    if !input.machine_refs.is_empty() {
        let ids: Vec<i64> = input.machine_refs.iter().map(|m| m.id).collect();
        input.machine_token = state.machine_grants.create(user.id, ids);
    }

    let _ = state.db.touch_thread_activity(&thread.id).await;

    match update_thread_title_from_send(&state, user.id, &mut thread, &input).await {
        Ok(true) => {
            if let Ok(json) = serde_json::to_string(&serde_json::json!({
                "title": thread.title,
                "updated_at": thread.updated_at,
            })) {
                run.emit("thread_update", &json);
            }
        }
        Ok(false) => {}
        Err(e) => {
            tracing::error!(error = %e, "failed to update thread title from send");
        }
    }

    // Sync the thread's git/worktree metadata so the toolbar reflects the
    // actual worktree the agent runs in. Skip the event when the thread was
    // already on the main worktree, but not when setup just downgraded it:
    // that transition is visible to the client.
    if env_mode_downgraded
        || thread.worktree_path.is_some()
        || thread.branch.is_some()
        || thread.env_mode != "local"
    {
        if let Ok(json) = serde_json::to_string(&thread_git_update_payload(&thread)) {
            run.emit("thread_update", &json);
        }
    }

    run.emit(
        "user_message",
        &serde_json::to_string(&MessageOut::from(user_msg)).unwrap_or_else(|_| "{}".into()),
    );

    // Snapshot the project's worktrees before the agent runs so we can detect
    // ones it creates on its own (e.g. `git worktree add`) and associate the
    // thread with them afterwards.
    let worktree_before = snapshot_worktree_paths(&state, &thread).await;

    // Each turn owns its own plan; clear any stale plan from a previous turn
    // so the UI doesn’t show outdated todos while the model thinks.
    let _ = state.db.delete_plans_for_thread(&thread.id).await;

    let plan_acc = Mutex::new(PlanAccumulator::new());

    let part_callback: PartCallback = Arc::new({
        let run = run.clone();
        let plan_acc = plan_acc;
        move |ev: PartEvent| {
            let original = ev.part().clone();

            // Scan the original text/thinking for plan/todo blocks before
            // stripping the markup, so the sidebar can still update.
            let mut plan_text = original.text_content().unwrap_or("").to_string();
            if let Some(t) = original.thinking_content() {
                plan_text.push_str(t);
            }
            if !plan_text.is_empty() {
                let mut guard = plan_acc.lock().unwrap_or_else(|e| e.into_inner());
                if guard.feed_safe(&plan_text) {
                    if let Some(plan) = guard.current() {
                        let plan = plan.clone();
                        drop(guard);
                        run.set_plan(Some(plan.clone()));
                        if let Ok(json) = serde_json::to_string(&plan) {
                            run.emit("plan_update", &json);
                        }
                    }
                }
            }

            // Remove `<proposed_plan>` / `<update_plan>` XML so the chat does
            // not render raw plan markup.
            let part = bound_tool_output_part(original.strip_plan_markup());
            let is_tool_update = ev.is_update() && part.tool_id().is_some();
            let part = if is_tool_update {
                run.tool_update_wire_part(part)
            } else {
                part
            };
            let event = if is_tool_update {
                "part_update"
            } else {
                "part"
            };
            let is_empty_non_tool = match &part {
                MessagePart::Text { content } | MessagePart::Thinking { content } => {
                    content.is_empty()
                }
                MessagePart::ToolCall { .. } => false,
            };
            let is_thinking = matches!(&part, MessagePart::Thinking { .. });
            let part_json = if is_empty_non_tool || is_thinking {
                None
            } else {
                Some(serde_json::to_string(&part))
            };
            if !is_empty_non_tool {
                let has_output_delta = matches!(
                    &part,
                    MessagePart::ToolCall { payload } if payload.output_delta.is_some()
                );
                let was_thinking = run.thinking_active();
                if has_output_delta {
                    run.apply_tool_output_delta(part);
                } else {
                    run.apply_part(part, is_tool_update);
                }
                if let Some(Ok(json)) = part_json {
                    run.emit(event, &json);
                }
                let thinking = run.thinking_active();
                if thinking != was_thinking {
                    run.emit("thinking_active", if thinking { "true" } else { "false" });
                }
            }
        }
    });
    let permission_callback =
        build_permission_callback(state.clone(), user.id, thread.id.clone(), run.clone());
    let ask_callback = build_ask_callback(state.clone(), user.id, thread.id.clone(), run.clone());

    let provider_result = super::rate_limit::call_provider_with_retry(
        &state,
        &user,
        &mut thread,
        &input,
        Some(permission_callback),
        Some(ask_callback),
        Some(part_callback),
        &run,
    )
    .await;

    // If the run was cancelled, persist whatever partial parts the provider
    // produced so the user and the agent retain context of the stopped turn.
    // We also save the session ID so the next message resumes the same ACP
    // session (which preserved its context via $/cancelRequest).
    if run.cancelled.load(Ordering::SeqCst) {
        let (parts, new_session_id, new_title, usage) = match &provider_result {
            Ok(o) => (
                o.parts.clone(),
                o.new_session_id.clone(),
                o.new_title.clone(),
                o.usage.clone(),
            ),
            Err(_) => (
                run.parts.lock().unwrap_or_else(|e| e.into_inner()).clone(),
                None,
                None,
                None,
            ),
        };
        let parts = strip_plan_markup_from_parts(parts);
        if let Some(ref sid) = new_session_id {
            if let Err(e) = state
                .db
                .update_thread_session(&thread.id, &thread.provider_id, sid, new_title.as_deref())
                .await
            {
                tracing::warn!(error = %e, "failed to persist session id on stopped run");
            }
        }
        let partial_reply = collect_text(&parts);
        if !parts.is_empty() {
            let reply = partial_reply.clone();
            let thinking = collect_thinking(&parts);
            let thinking = (!thinking.is_empty()).then_some(thinking);
            let parts_json = serde_json::to_string(&parts).unwrap_or_else(|_| "[]".into());
            let _ = state
                .db
                .add_message(NewMessage {
                    thread_id: thread.id.clone(),
                    role: "assistant".into(),
                    content: reply,
                    thinking,
                    parts: parts_json,
                    attachments: "[]".into(),
                    model: thread.model.clone(),
                    client_message_id: None,
                })
                .await;
            let _ = state.db.touch_thread(&thread.id).await;
            persist_run_plan(&state.db, &thread.id, &run).await;
        } else {
            // A stop that lands before the model wrote anything must still
            // close the turn: without a terminal row the trailing user
            // message looks like a run in progress once the in-memory run
            // record is gone, and the next boot would mislabel it as an
            // interrupted run.
            persist_stopped_marker(&state, &thread).await;
        }
        // Tokens spent by a stopped turn still count.
        if let Some(usage) = usage {
            record_run_usage(&state, user.id, &thread, new_session_id, usage).await;
        }
        sync_agent_worktree_and_emit(&state, &user, &mut thread, worktree_before.as_ref(), &run)
            .await;
        crate::orchestration::cancellation::stop_running_children(&state, user.id, &thread.id)
            .await;
        crate::orchestration::delivery::deliver_delegation_result(
            &state,
            &thread,
            "stopped",
            if partial_reply.is_empty() {
                "stopped by user"
            } else {
                &partial_reply
            },
        )
        .await;
        return Err(anyhow::anyhow!("stopped by user"));
    }

    let outcome = match provider_result {
        Ok(o) => o,
        Err(e) => {
            // The model may have already produced useful output before the
            // provider crashed or rate-limited us. Persist that partial
            // assistant reply so the user can see it and the next turn has
            // context, then record the error separately.
            let run_parts = run.parts.lock().unwrap_or_else(|e| e.into_inner()).clone();
            let partial_parts = strip_plan_markup_from_parts(run_parts);
            if !partial_parts.is_empty() {
                if let Err(err) =
                    save_partial_assistant_message(&state, &thread, &partial_parts, &thread.model)
                        .await
                {
                    tracing::error!(error = %err, "failed to persist partial assistant reply");
                }
            }
            let _ = state
                .db
                .add_message(NewMessage {
                    thread_id: thread.id.clone(),
                    role: "error".into(),
                    content: format!("provider error: {e}"),
                    thinking: None,
                    parts: "[]".into(),
                    attachments: "[]".into(),
                    model: String::new(),
                    client_message_id: None,
                })
                .await;
            let _ = state.db.touch_thread(&thread.id).await;
            persist_run_plan(&state.db, &thread.id, &run).await;
            sync_agent_worktree_and_emit(
                &state,
                &user,
                &mut thread,
                worktree_before.as_ref(),
                &run,
            )
            .await;
            crate::orchestration::delivery::deliver_delegation_result(
                &state,
                &thread,
                "failed",
                &format!("provider error: {e}"),
            )
            .await;
            return Err(e);
        }
    };

    let ProviderOutcome {
        new_session_id,
        new_title,
        parts,
        usage,
    } = outcome;

    if run.cancelled.load(Ordering::SeqCst) {
        // A stop that raced in after the provider returned still owes the
        // turn a terminal row — the completed parts are discarded, so
        // without the marker the trailing user message reads as a run in
        // progress once the in-memory run record is gone.
        persist_stopped_marker(&state, &thread).await;
        sync_agent_worktree_and_emit(&state, &user, &mut thread, worktree_before.as_ref(), &run)
            .await;
        if let Some(usage) = usage {
            record_run_usage(&state, user.id, &thread, new_session_id.clone(), usage).await;
        }
        crate::orchestration::cancellation::stop_running_children(&state, user.id, &thread.id)
            .await;
        crate::orchestration::delivery::deliver_delegation_result(
            &state,
            &thread,
            "stopped",
            "stopped by user",
        )
        .await;
        return Err(anyhow::anyhow!("stopped by user"));
    }

    let session_for_usage = new_session_id.clone();
    // Retried rate-limit turns can stream output from an attempt that later
    // failed; run.parts is what the client actually watched, so persist it
    // rather than only the final call's parts.
    let parts = {
        let accumulated = run.parts.lock().unwrap_or_else(|e| e.into_inner()).clone();
        if accumulated.is_empty() {
            parts
        } else {
            accumulated
        }
    };
    let assistant_msg = match persist_assistant_reply(
        &state,
        &thread,
        user.id,
        &parts,
        new_session_id,
        new_title,
        &run,
    )
    .await
    {
        Ok(m) => m,
        Err(_) => {
            sync_agent_worktree_and_emit(
                &state,
                &user,
                &mut thread,
                worktree_before.as_ref(),
                &run,
            )
            .await;
            return Err(anyhow::anyhow!("failed to save assistant message"));
        }
    };

    // Record after the session id is persisted so a lost session write
    // cannot leave an orphaned baseline that skews later diffs.
    if let Some(usage) = usage {
        record_run_usage(&state, user.id, &thread, session_for_usage, usage).await;
    }

    persist_run_plan(&state.db, &thread.id, &run).await;

    if run.cancelled.load(Ordering::SeqCst) {
        sync_agent_worktree_and_emit(&state, &user, &mut thread, worktree_before.as_ref(), &run)
            .await;
        crate::orchestration::cancellation::stop_running_children(&state, user.id, &thread.id)
            .await;
        crate::orchestration::delivery::deliver_delegation_result(
            &state,
            &thread,
            "stopped",
            "stopped by user",
        )
        .await;
        return Err(anyhow::anyhow!("stopped by user"));
    }

    sync_agent_worktree_and_emit(&state, &user, &mut thread, worktree_before.as_ref(), &run).await;

    let _ = run.set_status(RunStatus::Completed).await;
    crate::orchestration::delivery::deliver_delegation_result(
        &state,
        &thread,
        "completed",
        &assistant_msg.content,
    )
    .await;
    run.emit(
        "done",
        &serde_json::to_string(&MessageOut::from(assistant_msg)).unwrap_or_else(|_| "{}".into()),
    );

    Ok(())
}

/// Persist the usage snapshot from a completed provider call. Cumulative
/// snapshots are diffed against the stored baseline; turn-scoped snapshots
/// are recorded directly. Recording failure is logged, never fatal to the run.
async fn record_run_usage(
    state: &AppState,
    user_id: i64,
    thread: &crate::db::ThreadRow,
    new_session_id: Option<String>,
    usage: crate::providers::UsageSnapshot,
) {
    let session_id = new_session_id
        .clone()
        .or_else(|| thread.devin_session_id.clone());
    if let Err(e) = state
        .db
        .record_turn_usage(crate::db::NewUsageEvent {
            user_id,
            thread_id: thread.id.clone(),
            provider_id: thread.provider_id.clone(),
            session_id,
            model: thread.model.clone(),
            snapshot: usage,
            is_new_session: new_session_id.is_some(),
        })
        .await
    {
        tracing::warn!(error = %e, "failed to record turn usage");
    }
}

/// Build the `thread_update` payload carrying a thread's git/worktree
/// metadata. Emitted at the start of every run so the toolbar tracks the
/// worktree the agent actually runs in, even when it was auto-created.
pub(crate) fn thread_git_update_payload(thread: &ThreadRow) -> serde_json::Value {
    serde_json::json!({
        "worktree_path": thread.worktree_path,
        "worktree_state": thread.worktree_state,
        "worktree_deleted_at": thread.worktree_deleted_at,
        "worktree_cleanup_warning": thread.worktree_cleanup_warning,
        "branch": thread.branch,
        "env_mode": thread.env_mode,
    })
}

/// Detect worktrees the agent created during the run and, when found, persist
/// the new git metadata to the thread and emit a `thread_update` so the
/// toolbar follows the worktree the agent actually works in. Best-effort:
/// failures are logged and never abort the run.
async fn sync_agent_worktree_and_emit(
    state: &AppState,
    user: &crate::db::UserRow,
    thread: &mut ThreadRow,
    before: Option<&std::collections::HashSet<String>>,
    run: &crate::thread_runner::RunState,
) {
    match sync_agent_created_worktree(state, user, thread, before).await {
        Ok(true) => {
            if let Ok(json) = serde_json::to_string(&thread_git_update_payload(thread)) {
                run.emit("thread_update", &json);
            }
        }
        Ok(false) => {}
        Err(e) => tracing::warn!(error = %e, "failed to sync agent-created worktree"),
    }
}

#[cfg(test)]
mod tests {
    use super::{events_stream, thread_git_update_payload};
    use crate::thread_runner::ThreadRunner;
    use axum::body::to_bytes;
    use axum::response::IntoResponse;
    use futures::StreamExt;
    use std::time::Duration;

    #[tokio::test]
    async fn events_stream_returns_sse_with_state_and_events() {
        let runner = ThreadRunner::new();
        let run = runner
            .start("t1".into(), 1, |run| async move {
                run.emit("done", "{}");
                tokio::time::sleep(Duration::from_millis(10)).await;
                Ok(())
            })
            .await
            .unwrap();

        let response = events_stream(run).await.into_response();
        assert_eq!(response.headers()["content-type"], "text/event-stream");

        let body =
            tokio::time::timeout(Duration::from_secs(1), to_bytes(response.into_body(), 4096))
                .await
                .unwrap()
                .unwrap();
        let text = String::from_utf8_lossy(&body);
        assert!(text.contains("event: state"), "body: {text}");
        assert!(text.contains("event: done"), "body: {text}");
    }

    /// A run that produces no events for a while must still emit SSE
    /// keep-alive comments so proxies/NATs do not drop the connection —
    /// a dropped stream made clients report still-running turns as failed.
    #[tokio::test(start_paused = true)]
    async fn events_stream_emits_keepalive_when_idle() {
        let runner = ThreadRunner::new();
        let run = runner
            .start("t1".into(), 1, |_run| async move {
                tokio::time::sleep(Duration::from_secs(3600)).await;
                Ok(())
            })
            .await
            .unwrap();

        let response = events_stream(run).await.into_response();
        let mut body = response.into_body().into_data_stream();
        // The first frame is the subscribe-time `state` snapshot.
        let first = body.next().await.unwrap().unwrap();
        assert!(
            String::from_utf8_lossy(&first).contains("event: state"),
            "first frame: {}",
            String::from_utf8_lossy(&first)
        );

        let next = tokio::spawn(async move { body.next().await });
        for _ in 0..8 {
            if next.is_finished() {
                break;
            }
            tokio::task::yield_now().await;
            tokio::time::advance(Duration::from_secs(4)).await;
        }
        let frame = next.await.unwrap().unwrap().unwrap();
        let text = String::from_utf8_lossy(&frame);
        assert!(
            text.starts_with(':'),
            "expected a keep-alive comment frame, got: {text}"
        );
    }

    #[tokio::test]
    async fn lagged_client_gets_a_fresh_state_snapshot() {
        let run = crate::thread_runner::RunState::test_running(256);

        let response = events_stream(run.clone()).await.into_response();
        // Flood past the 256-event broadcast capacity before the stream is
        // polled so the first live read reports Lagged. Direct ingress
        // writes the broadcast inline, matching the pre-coalesce path.
        for i in 0..300 {
            run.emit("tick", &i.to_string());
        }
        run.close();

        let body = tokio::time::timeout(
            Duration::from_secs(1),
            to_bytes(response.into_body(), 1 << 20),
        )
        .await
        .unwrap()
        .unwrap();
        let text = String::from_utf8_lossy(&body);
        // One `state` from the subscribe-time snapshot plus at least one more
        // emitted in place of the dropped events.
        assert!(
            text.matches("event: state").count() >= 2,
            "expected a resync snapshot after lag, body: {text}"
        );
    }

    use crate::db::ThreadRow;

    fn sample_thread_row() -> ThreadRow {
        ThreadRow {
            id: "t1".into(),
            user_id: 1,
            title: "T".into(),
            devin_session_id: None,
            provider_id: "devin-cli".into(),
            model: "m".into(),
            permission_mode: "normal".into(),
            reasoning_effort: String::new(),
            permissions: None,
            created_at: "2024-01-01T00:00:00Z".into(),
            updated_at: "2024-01-01T00:00:00Z".into(),
            thread_group_id: None,
            project_id: Some(1),
            branch: None,
            worktree_path: None,
            worktree_state: "active".into(),
            worktree_deleted_at: None,
            worktree_merged_at: None,
            worktree_cleanup_warning: None,
            last_activity_at: "2024-01-01T00:00:00Z".into(),
            env_mode: "local".into(),
            isolation: "host".into(),
            workspace_state: "absent".into(),
            pinned: false,
            title_user_set: false,
            linked_mr: None,
            node_id: None,
            mirror_path: None,
            viewed_message_id: 0,
            max_output_tokens: None,
            context_cleared_seq: 0,
            last_message_role: None,
            unread: false,
            share_id: None,
        }
    }

    #[test]
    fn thread_git_update_payload_serializes_worktree_fields() {
        let mut row = sample_thread_row();
        row.env_mode = "worktree".into();
        row.branch = Some("devinorium/wt-abc".into());
        row.worktree_path = Some("/repo/.devinorium-worktrees/wt-abc".into());

        let payload = thread_git_update_payload(&row);
        assert_eq!(payload["env_mode"], "worktree");
        assert_eq!(payload["branch"], "devinorium/wt-abc");
        assert_eq!(
            payload["worktree_path"],
            "/repo/.devinorium-worktrees/wt-abc"
        );
        assert_eq!(payload["worktree_state"], "active");
    }

    #[test]
    fn thread_git_update_payload_serializes_cleanup_state() {
        let mut row = sample_thread_row();
        row.worktree_state = "deleted".into();
        row.worktree_deleted_at = Some("2026-01-01T00:00:00Z".into());
        row.worktree_cleanup_warning = Some("dirty".into());

        let payload = thread_git_update_payload(&row);
        assert_eq!(payload["worktree_state"], "deleted");
        assert_eq!(payload["worktree_deleted_at"], "2026-01-01T00:00:00Z");
        assert_eq!(payload["worktree_cleanup_warning"], "dirty");
    }

    #[test]
    fn thread_git_update_payload_serializes_nulls_for_local_mode() {
        let row = sample_thread_row();
        let payload = thread_git_update_payload(&row);
        assert_eq!(payload["env_mode"], "local");
        assert!(payload["branch"].is_null());
        assert!(payload["worktree_path"].is_null());
    }
}
