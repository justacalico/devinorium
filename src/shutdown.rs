use crate::thread_runner::{self, RunStatus};

#[cfg(test)]
const RUN_COMPLETION_ADOPTION_GRACE: std::time::Duration = std::time::Duration::from_millis(100);
#[cfg(not(test))]
const RUN_COMPLETION_ADOPTION_GRACE: std::time::Duration = std::time::Duration::from_secs(30);

async fn ctrl_c_signal() {
    let _ = tokio::signal::ctrl_c().await;
}

#[cfg(unix)]
async fn terminate_signal() {
    match tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate()) {
        Ok(mut sig) => {
            sig.recv().await;
        }
        Err(_) => std::future::pending::<()>().await,
    }
}

#[cfg(not(unix))]
async fn terminate_signal() {
    std::future::pending::<()>().await;
}

async fn stdin_eof_signal(stdin_closed: Option<tokio::sync::oneshot::Receiver<()>>) {
    match stdin_closed {
        Some(rx) => {
            let _ = rx.await;
        }
        None => std::future::pending::<()>().await,
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ShutdownCause {
    Signal,
    StdinClosed,
}

/// Resolve on Ctrl-C, SIGTERM, or the bundled-mode stdin pipe closing.
pub async fn shutdown_cause(
    stdin_closed: Option<tokio::sync::oneshot::Receiver<()>>,
) -> ShutdownCause {
    tokio::select! {
        _ = ctrl_c_signal() => ShutdownCause::Signal,
        _ = terminate_signal() => ShutdownCause::Signal,
        _ = stdin_eof_signal(stdin_closed) => ShutdownCause::StdinClosed,
    }
}

/// Resolve on Ctrl-C, SIGTERM, or the bundled-mode stdin pipe closing, so
/// `axum::serve` can drain and cleanup (run drain, PTY kill, tailscale
/// disable) can run.
pub async fn shutdown_signal(stdin_closed: Option<tokio::sync::oneshot::Receiver<()>>) {
    shutdown_cause(stdin_closed).await;
}

/// Bundled servers normally die with their owner's stdin pipe. When
/// `wait_for_runs` is set, stdin EOF instead waits for active agent runs to
/// finish so a restarted client can adopt the server and keep observing them.
/// A connected run-events client can continue using the server after those
/// runs finish. An idle server still exits immediately, and Ctrl-C/SIGTERM
/// always win.
pub async fn bundled_shutdown_signal(
    stdin_closed: Option<tokio::sync::oneshot::Receiver<()>>,
    runner: thread_runner::ThreadRunner,
    wait_for_runs: bool,
) {
    bundled_shutdown_signal_with_grace(
        stdin_closed,
        runner,
        wait_for_runs,
        RUN_COMPLETION_ADOPTION_GRACE,
    )
    .await;
}

async fn bundled_shutdown_signal_with_grace(
    stdin_closed: Option<tokio::sync::oneshot::Receiver<()>>,
    runner: thread_runner::ThreadRunner,
    wait_for_runs: bool,
    adoption_grace: std::time::Duration,
) {
    if !wait_for_runs {
        shutdown_signal(stdin_closed).await;
        return;
    }
    let mut lifecycle = runner.subscribe_lifecycle();
    let ctrl_c = ctrl_c_signal();
    let terminate = terminate_signal();
    let stdin_eof = stdin_eof_signal(stdin_closed);
    tokio::pin!(ctrl_c);
    tokio::pin!(terminate);
    tokio::pin!(stdin_eof);
    let cause = tokio::select! {
        _ = &mut ctrl_c => ShutdownCause::Signal,
        _ = &mut terminate => ShutdownCause::Signal,
        _ = &mut stdin_eof => ShutdownCause::StdinClosed,
    };
    if cause != ShutdownCause::StdinClosed {
        return;
    }
    let mut clients = runner.subscribe_run_events_clients();
    if runner.running_ids().await.is_empty()
        && runner.run_events_client_count() == 0
        && *clients.borrow() == 0
    {
        return;
    }
    let mut saw_running = !runner.running_ids().await.is_empty();
    let mut clientless_since: Option<std::time::Instant> = None;
    loop {
        let running = !runner.running_ids().await.is_empty();
        saw_running |= running;
        let client_count = runner.run_events_client_count();
        if !running && client_count == 0 {
            if !saw_running {
                return;
            }
            let since = clientless_since.get_or_insert_with(std::time::Instant::now);
            if since.elapsed() >= adoption_grace {
                return;
            }
        } else {
            clientless_since = None;
        }
        tokio::select! {
            _ = &mut ctrl_c => return,
            _ = &mut terminate => return,
            event = lifecycle.recv() => {
                match event {
                    Ok(run_event) => saw_running |= run_event.status == RunStatus::Running,
                    Err(tokio::sync::broadcast::error::RecvError::Lagged(_)) => {}
                    Err(tokio::sync::broadcast::error::RecvError::Closed) => return,
                }
            }
            changed = clients.changed() => {
                if changed.is_err() {
                    return;
                }
            }
            _ = tokio::time::sleep(std::time::Duration::from_millis(50)) => {}
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use tokio::sync::oneshot;

    #[tokio::test]
    async fn bundled_stdin_eof_exits_immediately_without_active_runs() {
        let (tx, rx) = oneshot::channel();
        let shutdown = tokio::spawn(bundled_shutdown_signal(
            Some(rx),
            thread_runner::ThreadRunner::new(),
            true,
        ));
        tx.send(()).unwrap();
        tokio::time::timeout(std::time::Duration::from_secs(1), shutdown)
            .await
            .unwrap()
            .unwrap();
    }

    #[tokio::test]
    async fn idle_client_disconnect_does_not_wait_for_adoption() {
        let runner = thread_runner::ThreadRunner::new();
        let client = runner.attach_run_events_client();
        let (eof_tx, eof_rx) = oneshot::channel();
        let mut shutdown = tokio::spawn(bundled_shutdown_signal_with_grace(
            Some(eof_rx),
            runner,
            true,
            std::time::Duration::from_millis(500),
        ));
        eof_tx.send(()).unwrap();
        tokio::time::sleep(std::time::Duration::from_millis(20)).await;
        assert!(!shutdown.is_finished());

        drop(client);
        tokio::time::timeout(std::time::Duration::from_millis(100), &mut shutdown)
            .await
            .unwrap()
            .unwrap();
    }

    #[tokio::test]
    async fn adopted_client_keeps_waiting_server_open_after_run_finishes() {
        let runner = thread_runner::ThreadRunner::new();
        let (finish_tx, finish_rx) = oneshot::channel::<()>();
        runner
            .start("t1".into(), 1, |_state| async move {
                let _ = finish_rx.await;
                Ok(())
            })
            .await
            .unwrap();
        let (eof_tx, eof_rx) = oneshot::channel();
        let mut shutdown =
            tokio::spawn(bundled_shutdown_signal(Some(eof_rx), runner.clone(), true));
        eof_tx.send(()).unwrap();
        let client = runner.attach_run_events_client();

        finish_tx.send(()).unwrap();
        for _ in 0..50 {
            if runner.running_ids().await.is_empty() {
                break;
            }
            tokio::time::sleep(std::time::Duration::from_millis(10)).await;
        }
        assert!(runner.running_ids().await.is_empty());
        assert_eq!(runner.run_events_client_count(), 1);
        tokio::time::sleep(std::time::Duration::from_millis(20)).await;
        assert!(!shutdown.is_finished());

        drop(client);
        tokio::time::timeout(std::time::Duration::from_secs(1), &mut shutdown)
            .await
            .unwrap()
            .unwrap();
    }

    #[tokio::test]
    async fn client_attaching_during_completion_grace_keeps_server_open() {
        let runner = thread_runner::ThreadRunner::new();
        let (finish_tx, finish_rx) = oneshot::channel::<()>();
        runner
            .start("t1".into(), 1, |_state| async move {
                let _ = finish_rx.await;
                Ok(())
            })
            .await
            .unwrap();
        let (eof_tx, eof_rx) = oneshot::channel();
        let mut shutdown = tokio::spawn(bundled_shutdown_signal_with_grace(
            Some(eof_rx),
            runner.clone(),
            true,
            std::time::Duration::from_millis(500),
        ));
        eof_tx.send(()).unwrap();
        tokio::time::sleep(std::time::Duration::from_millis(20)).await;
        assert!(!shutdown.is_finished());
        finish_tx.send(()).unwrap();
        for _ in 0..50 {
            if runner.running_ids().await.is_empty() {
                break;
            }
            tokio::time::sleep(std::time::Duration::from_millis(10)).await;
        }
        tokio::time::sleep(std::time::Duration::from_millis(20)).await;
        assert!(!shutdown.is_finished());

        let client = runner.attach_run_events_client();
        tokio::time::sleep(std::time::Duration::from_millis(20)).await;
        assert!(!shutdown.is_finished());

        drop(client);
        tokio::time::timeout(std::time::Duration::from_secs(1), &mut shutdown)
            .await
            .unwrap()
            .unwrap();
    }

    #[tokio::test]
    async fn bundled_stdin_eof_waits_for_active_run() {
        let runner = thread_runner::ThreadRunner::new();
        let (finish_tx, finish_rx) = oneshot::channel::<()>();
        runner
            .start("t1".into(), 1, |_state| async move {
                let _ = finish_rx.await;
                Ok(())
            })
            .await
            .unwrap();
        let (eof_tx, eof_rx) = oneshot::channel();
        let mut shutdown =
            tokio::spawn(bundled_shutdown_signal(Some(eof_rx), runner.clone(), true));
        eof_tx.send(()).unwrap();
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
        assert!(!shutdown.is_finished());

        finish_tx.send(()).unwrap();
        tokio::time::timeout(std::time::Duration::from_secs(1), &mut shutdown)
            .await
            .unwrap()
            .unwrap();
    }
}
