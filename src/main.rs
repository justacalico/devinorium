//! Devinorium — a secure, self-hostable Material 3 web UI for AI coding agents.

use std::sync::Arc;

use anyhow::Result;
use futures::StreamExt;

use devinorium::{auth, config, db, git, lock, providers, tailscale::Tailscale, AppState};

#[tokio::main]
async fn main() -> Result<()> {
    // `devinorium browser-mcp` is the agent-facing browser MCP server: a
    // stdio subprocess agents spawn through their MCP config. It must run
    // before any configuration loading so nothing leaks onto stdout, which
    // carries the protocol.
    if std::env::args_os().nth(1).as_deref() == Some(std::ffi::OsStr::new("browser-mcp")) {
        devinorium::browser::run_stdio().await?;
        return Ok(());
    }
    if std::env::args_os().nth(1).as_deref() == Some(std::ffi::OsStr::new("orchestrator-mcp")) {
        devinorium::orchestrator_mcp::run_stdio().await?;
        return Ok(());
    }

    // `--dev` runs a throwaway instance: random port, no login, and an
    // in-memory database that disappears when the process exits. It binds
    // all interfaces so the UI can be tested from another machine;
    // `--local` confines it to loopback.
    let runtime_args = config::parse_runtime_args(std::env::args_os().skip(1));
    let dev_mode = runtime_args.dev_mode;
    let local_only = runtime_args.local_only;

    tracing_subscriber::fmt()
        .with_env_filter(
            tracing_subscriber::EnvFilter::try_from_default_env()
                .unwrap_or_else(|_| "devinorium=info,tower_http=info".into()),
        )
        .init();

    devinorium::shell_path::adopt_login_shell_path();

    let mut cfg = config::Config::load(&runtime_args)?;
    if cfg.is_satellite() {
        // A satellite is a stateless agent runner: no database, no
        // accounts, no UI. Dev-mode flags are meaningless here.
        return devinorium::satellite::run(cfg).await;
    }
    if dev_mode {
        cfg.apply_dev_mode(local_only)?;
    }
    cfg.check_local_token_bind()?;

    let _guard = lock::lock_path_from_db_url(&cfg.db_url)
        .map(|p| lock::SingleInstance::acquire(&p))
        .transpose()?;

    let bind = cfg.bind_addr();
    let database = db::Db::connect(&cfg.db_url).await?;
    if let Err(e) = config::import_legacy_browser_binary(&database, &cfg).await {
        tracing::warn!("failed to import legacy browser binary setting: {e}");
    }

    // A crash or power loss strands in-flight runs: their last persisted
    // message stays the user's prompt, which the UI reads as "working"
    // forever. No runner is alive at this point, so mark those threads as
    // failed before serving requests.
    match database
        .fail_interrupted_runs("run interrupted: the server stopped before the run finished")
        .await
    {
        Ok(ids) if !ids.is_empty() => {
            tracing::warn!(count = ids.len(), "marked interrupted runs as failed")
        }
        Ok(_) => {}
        Err(e) => tracing::warn!(error = %e, "failed to reconcile interrupted runs"),
    }

    // The desktop app holds our stdin pipe; when it exits or crashes the
    // pipe closes and shutdown starts instead of lingering as an orphan.
    // TUI-owned servers may briefly extend that shutdown for active runs and
    // connected clients. Not wanted in dev mode: a detached run has no stdin.
    let mut stdin_closed = None;
    if cfg.dev_mode {
        // Dev mode needs no interactive accounts; the passwordless local
        // account backs every request.
        auth::bootstrap::run_local(&database).await?;
        if cfg.is_local_mode() {
            tracing::warn!("--dev ignores DEVINORIUM_LOCAL_TOKEN; requests need no credentials");
        }
    } else {
        // First-run bootstrap: create the initial owner account if none exist.
        auth::bootstrap::run(&database, &cfg.bootstrap_username, &cfg.bootstrap_password).await?;
        if cfg.is_local_mode() {
            auth::bootstrap::run_local(&database).await?;
        }
        devinorium::api::setup::sync_owner_recovery_file(&database, &cfg).await?;
        if cfg.is_local_mode() {
            let (tx, rx) = tokio::sync::oneshot::channel();
            spawn_stdin_watchdog(tx);
            stdin_closed = Some(rx);
        }
    }

    let provider = providers::build_provider(providers::ProviderConfig {
        id: "devin-cli".to_string(),
        command: "devin".to_string(),
        default_model: cfg.default_model.clone(),
    })?;

    // Probe each registered provider's CLI in the background so the first
    // /api/providers response already knows which providers this host has.
    let provider_status = providers::ProviderStatusCache::new();
    {
        let cache = provider_status.clone();
        let db = database.clone();
        tokio::spawn(async move {
            let rows = match db.list_enabled_provider_instances().await {
                Ok(rows) => rows,
                Err(e) => {
                    tracing::warn!("failed to load provider instances for startup probes: {e}");
                    return;
                }
            };
            let probes = rows.into_iter().filter_map(|row| {
                match providers::instances::ProviderInstance::from_row(&row) {
                    Ok(instance) => {
                        let cache = cache.clone();
                        Some(async move {
                            let status = cache.status_for_instance(&instance).await;
                            if status.is_ready() {
                                tracing::info!(provider = %instance.id, version = ?status.version, "provider available");
                            } else {
                                tracing::warn!(
                                    provider = %instance.id,
                                    message = ?status.message,
                                    "provider unavailable"
                                );
                            }
                        })
                    }
                    Err(_) => {
                        tracing::warn!(provider = %row.id, "provider instance config is invalid");
                        None
                    }
                }
            });
            futures::stream::iter(probes)
                .buffered(8)
                .collect::<Vec<_>>()
                .await;
        });
    }

    // Periodic db housekeeping: drop expired sessions and audit rows older
    // than the retention window. The first interval tick fires immediately
    // so a startup prune always runs.
    {
        let db = database.clone();
        tokio::spawn(async move {
            let mut interval = tokio::time::interval(std::time::Duration::from_secs(60 * 60));
            loop {
                interval.tick().await;
                match db.purge_expired_sessions().await {
                    Ok(0) => {}
                    Ok(n) => tracing::info!("purged {n} expired sessions"),
                    Err(e) => tracing::warn!("session purge failed: {e}"),
                }
                match db.prune_audit_logs(90).await {
                    Ok(0) => {}
                    Ok(n) => tracing::info!("pruned {n} old audit log entries"),
                    Err(e) => tracing::warn!("audit log prune failed: {e}"),
                }
            }
        });
    }

    // Tailscale Serve lifecycle. The owner-managed setting lives in the
    // database so no env file is needed; it is ignored in bundled local
    // mode where the server must stay loopback-only.
    let tailscale = Tailscale::new(cfg.tailscale_bin.clone());
    let (startup_serve, startup_serve_port) = if cfg.is_local_mode() {
        (false, devinorium::tailscale::DEFAULT_SERVE_PORT)
    } else {
        database.get_tailscale_serve().await.unwrap_or_else(|e| {
            tracing::warn!("failed to read tailscale serve setting: {e}");
            (false, devinorium::tailscale::DEFAULT_SERVE_PORT)
        })
    };
    // The handle is awaited before the shutdown disable so a SIGTERM during
    // the (10s-capped) enable cannot leave a mapping behind.
    let serve_enable_task = startup_serve.then(|| {
        let ts = tailscale.clone();
        let target = devinorium::tailscale::local_serve_target(&cfg.host, cfg.port);
        let host = cfg.host.clone();
        let port = cfg.port;
        tokio::spawn(async move {
            // If something else claimed the stored port while we were down,
            // leave it alone; the owner can move the mapping from the UI.
            if let Ok(ports) = ts.serve_https_ports(&host, port).await {
                if !ports.ours.contains(&startup_serve_port)
                    && ports.all.contains(&startup_serve_port)
                {
                    tracing::warn!(
                        https_port = startup_serve_port,
                        "stored tailscale serve port is claimed by another mapping; skipping"
                    );
                    return;
                }
            }
            match ts.ensure_serve(&target, startup_serve_port).await {
                Ok(()) => {
                    tracing::info!(%target, https_port = startup_serve_port, "tailscale serve enabled")
                }
                Err(e) => tracing::warn!("failed to enable tailscale serve: {e}"),
            }
        })
    });

    // Web Push: load or mint the VAPID keypair. A failure only disables
    // pushes — the server still starts.
    let push = match devinorium::push::PushService::new(database.clone(), cfg.push_contact.clone())
        .await
    {
        Ok(p) => p,
        Err(e) => {
            tracing::warn!("push disabled: {e}");
            devinorium::push::PushService::disabled()
        }
    };

    let secure_cookie = cfg.secure_cookie;
    let cfg = Arc::new(cfg);
    let state = AppState {
        config: cfg.clone(),
        db: database.clone(),
        provider: Arc::from(provider),
        provider_status,
        pending_permission_requests: Arc::new(tokio::sync::Mutex::new(
            std::collections::HashMap::new(),
        )),
        pending_ask_requests: Arc::new(tokio::sync::Mutex::new(std::collections::HashMap::new())),
        thread_runner: devinorium::thread_runner::ThreadRunner::new(),
        terminal_manager: devinorium::terminal::manager::TerminalManager::default_manager(),
        git: Arc::new(git::GitService::new()),
        git_remote: Arc::new(git::GitRemoteService::new(cfg.home_dir.clone())),
        tailscale: tailscale.clone(),
        machine_grants: devinorium::machine_grants::MachineGrants::new(),
        orchestration_grants: devinorium::orchestration_grants::OrchestrationGrants::new(),
        push,
        bound_addr: Arc::new(std::sync::OnceLock::new()),
        rate_limiter: devinorium::security::RateLimiter::new(500, 2.0),
        http_client: devinorium::federation::http_client(),
        remote_terminals: Arc::new(std::sync::Mutex::new(std::collections::HashMap::new())),
        browser_feeds: devinorium::browser_feed::Feeds::default(),
        tunnels: devinorium::federation_tunnel::TunnelRegistry::default(),
        ssh_transports: devinorium::ssh_transport::SshTransportRegistry::default(),
        machine_sharing: devinorium::machine_sharing::MachineSharing::default(),
        local_webui: devinorium::local_webui::LocalWebuiControl::default(),
        speech: devinorium::speech::SpeechService::production(
            cfg.as_ref(),
            database,
            devinorium::speech::download_http_client(),
        ),
    };

    if state
        .db
        .get_machine_sharing_enabled()
        .await
        .unwrap_or(false)
    {
        if let Err(e) = state.machine_sharing.enable(&state.config).await {
            tracing::warn!("failed to restore machine sharing: {e}");
        }
    }

    let recovered =
        devinorium::orchestration::delivery::reconcile_undelivered_results(&state).await;
    if recovered > 0 {
        tracing::info!(count = recovered, "delivered recovered delegated results");
    }

    // Turn run lifecycle transitions into pushes for closed clients.
    devinorium::push::spawn_dispatch(&state);
    devinorium::worktree_cleanup::spawn_janitor(state.clone());

    let app = devinorium::build_app(state.clone());

    let listener = tokio::net::TcpListener::bind(&bind).await?;
    let addr = listener.local_addr()?;
    let _ = state.bound_addr.set(addr);
    println!("Server URL: {}", display_server_url(addr));
    devinorium::local_webui::restore(&state).await;
    if dev_mode {
        if local_only {
            tracing::info!("--dev --local: serving http://{addr} (loopback only) with no authentication and a throwaway in-memory database");
        } else {
            tracing::warn!("--dev: serving http://{addr} on all interfaces with no authentication; anyone who can reach this port has full access (pass --local for loopback only)");
        }
    }
    tracing::info!(%addr, secure_cookie, "Devinorium listening");
    axum::serve(
        listener,
        app.into_make_service_with_connect_info::<std::net::SocketAddr>(),
    )
    .with_graceful_shutdown(devinorium::shutdown::bundled_shutdown_signal(
        stdin_closed,
        state.thread_runner.clone(),
        state.config.stdin_eof_wait_for_runs,
    ))
    .await?;

    // Drain active runs so provider children are reaped instead of orphaned,
    // then kill any PTY sessions still open.
    state.local_webui.stop().await;
    state.machine_sharing.disable().await;
    state
        .thread_runner
        .stop_all(std::time::Duration::from_secs(12))
        .await;
    state.terminal_manager.kill_all().await;

    // When the stored setting was enabled at startup the mapping is removed
    // again on shutdown; a mapping the owner toggled at runtime without the
    // stored flag stays under tailscaled's own persistence.
    if startup_serve {
        if let Some(task) = serve_enable_task {
            let _ = task.await;
        }
        // Remove whatever ports proxy to this listener; the stored port is
        // only a fallback for when serve status cannot be read at all, so a
        // foreign mapping is never torn down by mistake.
        let ports = match tailscale.serve_https_ports(&cfg.host, cfg.port).await {
            Ok(ports) => ports.ours,
            Err(_) => vec![startup_serve_port],
        };
        for port in ports {
            match tailscale.disable_serve(port).await {
                Ok(()) => tracing::info!(https_port = port, "tailscale serve disabled"),
                Err(e) => tracing::warn!("failed to disable tailscale serve: {e}"),
            }
        }
    }
    Ok(())
}

/// Signal once stdin reaches EOF. Used in bundled local mode, where the
/// Flutter app owns stdin: a closed pipe means the app is gone. Shutdown
/// then goes through the normal drain path so runs are stopped and
/// provider children reaped before exit.
fn spawn_stdin_watchdog(done: tokio::sync::oneshot::Sender<()>) {
    tokio::task::spawn_blocking(move || {
        use std::io::Read;
        let mut stdin = std::io::stdin().lock();
        let mut buf = [0u8; 256];
        loop {
            match stdin.read(&mut buf) {
                // EOF or a broken pipe: the parent is gone.
                Ok(0) | Err(_) => {
                    let _ = done.send(());
                    return;
                }
                Ok(_) => {}
            }
        }
    });
}

fn display_server_url(addr: std::net::SocketAddr) -> String {
    let ip = if addr.ip().is_unspecified() {
        if addr.is_ipv6() {
            std::net::Ipv6Addr::LOCALHOST.into()
        } else {
            std::net::Ipv4Addr::LOCALHOST.into()
        }
    } else {
        addr.ip()
    };
    let host = match ip {
        std::net::IpAddr::V6(ip) => format!("[{ip}]"),
        std::net::IpAddr::V4(ip) => ip.to_string(),
    };
    format!("http://{host}:{}", addr.port())
}

#[cfg(test)]
mod tests {
    use super::display_server_url;
    use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr};

    #[test]
    fn display_server_url_uses_loopback_for_wildcard_binds() {
        assert_eq!(
            display_server_url(SocketAddr::new(IpAddr::V4(Ipv4Addr::UNSPECIFIED), 7878)),
            "http://127.0.0.1:7878"
        );
        assert_eq!(
            display_server_url(SocketAddr::new(IpAddr::V6(Ipv6Addr::UNSPECIFIED), 7878)),
            "http://[::1]:7878"
        );
    }

    #[test]
    fn display_server_url_preserves_specific_addresses() {
        assert_eq!(
            display_server_url(SocketAddr::new(
                IpAddr::V4(Ipv4Addr::new(192, 168, 1, 20)),
                9000
            )),
            "http://192.168.1.20:9000"
        );
        assert_eq!(
            display_server_url(SocketAddr::new(IpAddr::V6(Ipv6Addr::LOCALHOST), 9000)),
            "http://[::1]:9000"
        );
    }
}
