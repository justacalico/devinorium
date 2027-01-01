use std::path::Path;
use std::time::{Duration, Instant};

use crate::db::ThreadRow;
use crate::AppState;

use super::exec::{self, IsolatedLaunch};
use super::incus::{self, EnsureRequest, IncusError};
use super::{
    display_fresh, forget_vnc, local_client, register_isolated_cwd, register_thread_cwd,
    unregister_isolated_cwd, unregister_thread_cwd, vnc_port, DestroyReason, AT_CAPACITY,
    CANNOT_RUN, ISOLATED, PROVIDER_UNSUPPORTED,
};

pub async fn ensure_thread(
    state: &AppState,
    thread: &ThreadRow,
    host_path: &Path,
    provider_id: &str,
    provider_bin: &Path,
    orch_connect_port: u16,
    orchestration_path: &str,
) -> anyhow::Result<IsolatedLaunch> {
    let started = Instant::now();
    let req = EnsureRequest {
        thread_id: thread.id.clone(),
        host_path: host_path.to_path_buf(),
        provider_id: provider_id.to_string(),
        provider_bin: provider_bin.to_path_buf(),
        orch_connect_port,
        orchestration_path: orchestration_path.to_string(),
    };
    let node = crate::api::threads::plan::thread_target(state, thread)
        .await?
        .node;
    let (launch, orch_listen, vnc_listen) = if let Some(node) = node {
        if !node.incus {
            let _ = state
                .db
                .set_workspace_state(&thread.id, thread.user_id, "missing")
                .await;
            anyhow::bail!(CANNOT_RUN);
        }
        let Some(client) = crate::node_client::NodeClient::for_node_stream(state, &node) else {
            anyhow::bail!("node unreachable");
        };
        let wire = crate::node::EnsureWorkspaceRequest {
            thread_id: req.thread_id.clone(),
            host_path: req.host_path.clone(),
            provider_id: req.provider_id.clone(),
            provider_bin: req.provider_bin.clone(),
            orch_connect_port: req.orch_connect_port,
            orchestration_path: req.orchestration_path.clone(),
        };
        if let Err(err) = client.ensure_workspace(&wire).await {
            let _ = state
                .db
                .set_workspace_state(&thread.id, thread.user_id, "missing")
                .await;
            anyhow::bail!(err.to_string());
        }
        (IsolatedLaunch::pending(thread.id.clone()), None, None)
    } else {
        match incus::ensure(&local_client(), &req).await {
            Ok(ensured) => (
                ensured.launch,
                Some(ensured.orch_listen_port),
                Some(ensured.vnc_port),
            ),
            Err(err) => {
                let _ = state
                    .db
                    .set_workspace_state(&thread.id, thread.user_id, "missing")
                    .await;
                return Err(map_incus(err));
            }
        }
    };
    register_thread_cwd(&thread.id, host_path);
    let _ = state
        .db
        .set_workspace_state(&thread.id, thread.user_id, "running")
        .await;
    tracing::info!(
        target: "isolated_workspace.ensure",
        thread_id = %thread.id,
        ?orch_listen,
        ?vnc_listen,
        elapsed_ms = started.elapsed().as_millis() as u64,
        "isolated workspace ready"
    );
    Ok(launch)
}

pub async fn destroy_thread_workspace(state: &AppState, thread: &ThreadRow, reason: DestroyReason) {
    if thread.isolation != ISOLATED && thread.workspace_state == "absent" {
        return;
    }
    if thread.isolation != ISOLATED && reason != DestroyReason::ReconcileOrphan {
        return;
    }
    let node = crate::api::threads::plan::thread_target(state, thread)
        .await
        .ok()
        .and_then(|target| target.node);
    let result = if let Some(node) = node {
        match crate::node_client::NodeClient::for_node(state, &node) {
            Some(client) => client
                .destroy_workspace(&thread.id)
                .await
                .map_err(|e| e.to_string()),
            None => Err("node unreachable".into()),
        }
    } else if std::env::consts::OS == "linux" {
        incus::destroy(&local_client(), &thread.id)
            .await
            .map_err(|e| e.message)
    } else {
        Ok(())
    };
    if let Err(err) = result {
        tracing::warn!(
            target: "isolated_workspace.destroy",
            thread_id = %thread.id,
            reason = reason.as_str(),
            error = %err,
            "failed to destroy isolated workspace"
        );
    } else {
        tracing::info!(
            target: "isolated_workspace.destroy",
            thread_id = %thread.id,
            reason = reason.as_str(),
            "destroyed isolated workspace"
        );
    }
    if let Some(path) = thread.worktree_path.as_deref() {
        unregister_isolated_cwd(Path::new(path));
    }
    unregister_thread_cwd(&thread.id);
    forget_vnc(&thread.id);
    let _ = state
        .db
        .set_workspace_state(&thread.id, thread.user_id, "absent")
        .await;
}

pub async fn screenshot(thread_id: &str) -> anyhow::Result<Vec<u8>> {
    let port = vnc_port(thread_id).ok_or_else(|| anyhow::anyhow!("no display yet"))?;
    let mut client = crate::vnc::VncClient::connect("127.0.0.1", port, "").await?;
    let png = client.screenshot().await?;
    super::note_display_view(thread_id);
    Ok(png)
}

pub fn spawn_janitor(state: AppState) {
    tokio::spawn(async move {
        reconcile(&state).await;
        let mut last_seen: std::collections::HashMap<String, Instant> =
            std::collections::HashMap::new();
        loop {
            tokio::time::sleep(Duration::from_secs(30)).await;
            if let Err(err) = idle_tick(&state, &mut last_seen).await {
                tracing::warn!(error = %err, "isolated workspace idle tick failed");
            }
        }
    });
}

async fn reconcile(state: &AppState) {
    let threads = state.db.list_isolated_threads().await.unwrap_or_default();
    for thread in &threads {
        if let Some(path) = thread.worktree_path.as_deref() {
            register_isolated_cwd(Path::new(path));
        }
    }
    if std::env::consts::OS != "linux" {
        return;
    }
    let names = match incus::list_containers(&local_client()).await {
        Ok(names) => names,
        Err(err) => {
            tracing::warn!(error = %err, "isolated workspace reconcile skipped");
            return;
        }
    };
    let mut live = std::collections::HashSet::new();
    for thread in &threads {
        let name = exec::container_name(&thread.id);
        if names.iter().any(|candidate| candidate == &name) {
            live.insert(name);
            incus::remember_vnc_port(&local_client(), &thread.id).await;
        } else if thread.workspace_state != "absent" {
            let _ = state
                .db
                .set_workspace_state(&thread.id, thread.user_id, "missing")
                .await;
        }
    }
    for name in names {
        if live.contains(&name) || !name.starts_with("dws-") {
            continue;
        }
        let thread_id = name.trim_start_matches("dws-");
        tracing::info!(
            target: "isolated_workspace.destroy",
            thread_id,
            reason = DestroyReason::ReconcileOrphan.as_str(),
            "destroying orphan workspace"
        );
        let _ = incus::destroy(&local_client(), thread_id).await;
    }
}

async fn idle_tick(
    state: &AppState,
    last_seen: &mut std::collections::HashMap<String, Instant>,
) -> anyhow::Result<()> {
    let threads = state.db.list_isolated_threads().await?;
    let now = Instant::now();
    for thread in threads {
        if thread.workspace_state == "absent" || thread.workspace_state == "missing" {
            continue;
        }
        let node = crate::api::threads::plan::thread_target(state, &thread)
            .await
            .ok()
            .and_then(|target| target.node);
        let seen = last_seen.entry(thread.id.clone()).or_insert(now);
        if let Some(node) = node {
            let Some(client) = crate::node_client::NodeClient::for_node_short(state, &node) else {
                continue;
            };
            let remote_terminals = match client.workspace_activity(&thread.id).await {
                Ok(count) => count,
                Err(_) => continue,
            };
            let active = remote_terminals > 0 || workspace_active(state, &thread).await;
            if active {
                *seen = now;
                if thread.workspace_state == "running" {
                    let _ = client
                        .workspace_limits(
                            &thread.id,
                            limits_cpu_for_run(true),
                            super::limits::MEMORY_CEILING_BYTES,
                        )
                        .await;
                }
                continue;
            }
            let idle = seen.elapsed();
            if idle >= super::limits::IDLE_STOP && thread.workspace_state == "running" {
                if client.workspace_stop(&thread.id).await.is_ok() {
                    let _ = state
                        .db
                        .set_workspace_state(&thread.id, thread.user_id, "stopped")
                        .await;
                    tracing::info!(
                        target: "isolated_workspace.stop",
                        thread_id = %thread.id,
                        reason = "idle",
                        "stopped isolated workspace"
                    );
                }
            } else if idle >= super::limits::IDLE_FLOOR && thread.workspace_state == "running" {
                let _ = client
                    .workspace_limits(
                        &thread.id,
                        super::limits::CPU_FLOOR,
                        super::limits::MEMORY_FLOOR_BYTES,
                    )
                    .await;
                tracing::info!(
                    target: "isolated_workspace.scale",
                    thread_id = %thread.id,
                    cpu = super::limits::CPU_FLOOR,
                    memory = super::limits::MEMORY_FLOOR_BYTES,
                    reason = "idle",
                    "scaled isolated workspace to floor"
                );
            }
            continue;
        }
        let active = workspace_active(state, &thread).await;
        if active {
            *seen = now;
            if thread.workspace_state == "stopped" {
                continue;
            }
            let _ = incus::set_limits(
                &local_client(),
                &thread.id,
                limits_cpu_for_run(true),
                super::limits::MEMORY_CEILING_BYTES,
            )
            .await;
            continue;
        }
        let idle = seen.elapsed();
        if idle >= super::limits::IDLE_STOP && thread.workspace_state == "running" {
            if incus::stop(&local_client(), &thread.id).await.is_ok() {
                let _ = state
                    .db
                    .set_workspace_state(&thread.id, thread.user_id, "stopped")
                    .await;
                tracing::info!(
                    target: "isolated_workspace.stop",
                    thread_id = %thread.id,
                    reason = "idle",
                    "stopped isolated workspace"
                );
            }
        } else if idle >= super::limits::IDLE_FLOOR && thread.workspace_state == "running" {
            let _ = incus::set_limits(
                &local_client(),
                &thread.id,
                super::limits::CPU_FLOOR,
                super::limits::MEMORY_FLOOR_BYTES,
            )
            .await;
            tracing::info!(
                target: "isolated_workspace.scale",
                thread_id = %thread.id,
                cpu = super::limits::CPU_FLOOR,
                memory = super::limits::MEMORY_FLOOR_BYTES,
                reason = "idle",
                "scaled isolated workspace to floor"
            );
        }
    }
    Ok(())
}

fn limits_cpu_for_run(active: bool) -> u64 {
    if active {
        super::limits::CPU_CEILING
    } else {
        super::limits::CPU_FLOOR
    }
}

async fn workspace_active(state: &AppState, thread: &ThreadRow) -> bool {
    if state.thread_runner.is_running(&thread.id).await || display_fresh(&thread.id) {
        return true;
    }
    !state
        .terminal_manager
        .list_for_thread(&thread.id)
        .await
        .is_empty()
}

fn map_incus(err: IncusError) -> anyhow::Error {
    let message = err.message;
    if message.contains("at capacity") {
        anyhow::anyhow!(AT_CAPACITY)
    } else if message.contains("cannot run isolated") {
        anyhow::anyhow!(PROVIDER_UNSUPPORTED)
    } else if message.contains("cannot run isolated workspaces") {
        anyhow::anyhow!(CANNOT_RUN)
    } else {
        anyhow::anyhow!(message)
    }
}
