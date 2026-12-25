use std::net::SocketAddr;
use std::sync::Arc;

use anyhow::Context;
use tokio::sync::{oneshot, Mutex};

use crate::AppState;

pub const DEFAULT_PORT: u16 = 7879;

#[derive(Clone, Default)]
pub struct LocalWebuiControl {
    inner: Arc<Mutex<Option<ActiveListener>>>,
}

struct ActiveListener {
    port: u16,
    shutdown: oneshot::Sender<()>,
    task: tokio::task::JoinHandle<()>,
}

impl LocalWebuiControl {
    pub async fn start(&self, state: &AppState, port: u16) -> anyhow::Result<SocketAddr> {
        if self.running_port().await == Some(port) {
            let ip = std::net::Ipv4Addr::UNSPECIFIED;
            return Ok(SocketAddr::from((ip, port)));
        }
        let listener = tokio::net::TcpListener::bind((std::net::Ipv4Addr::UNSPECIFIED, port))
            .await
            .with_context(|| format!("binding web UI port {port}"))?;
        let addr = listener.local_addr()?;
        self.stop().await;
        let app = crate::build_app(state.clone());
        let (shutdown, rx) = oneshot::channel();
        let task = tokio::spawn(async move {
            let result = axum::serve(
                listener,
                app.into_make_service_with_connect_info::<SocketAddr>(),
            )
            .with_graceful_shutdown(async move {
                let _ = rx.await;
            })
            .await;
            if let Err(e) = result {
                tracing::warn!("bundled web UI listener failed: {e}");
            }
        });
        *self.inner.lock().await = Some(ActiveListener {
            port,
            shutdown,
            task,
        });
        tracing::info!(%addr, "bundled web UI listening");
        Ok(addr)
    }

    pub async fn stop(&self) {
        let active = self.inner.lock().await.take();
        let Some(active) = active else { return };
        let _ = active.shutdown.send(());
        let mut task = active.task;
        let timed_out = tokio::time::timeout(std::time::Duration::from_millis(500), &mut task)
            .await
            .is_err();
        if timed_out {
            task.abort();
            if let Err(e) = task.await {
                if !e.is_cancelled() {
                    tracing::warn!("bundled web UI listener join failed: {e}");
                }
            }
        }
    }

    pub async fn running_port(&self) -> Option<u16> {
        self.inner.lock().await.as_ref().map(|a| a.port)
    }
}

pub async fn restore(state: &AppState) {
    if !state.config.is_local_mode() {
        return;
    }
    match state.db.get_local_webui().await {
        Ok((true, port)) => {
            let auth_ready = state
                .db
                .get_user_by_username(crate::auth::bootstrap::LOCAL_USERNAME)
                .await
                .ok()
                .flatten()
                .is_some_and(|user| {
                    user.password_hash != crate::auth::bootstrap::LOCAL_PASSWORD_SENTINEL
                        && user.totp_enabled
                });
            if auth_ready {
                if let Err(e) = state.local_webui.start(state, port).await {
                    tracing::warn!("failed to restore bundled web UI listener: {e}");
                }
            } else {
                tracing::warn!(
                    "bundled web UI is enabled but password or two-factor authentication is missing; listener not started"
                );
            }
        }
        Ok((false, _)) => {}
        Err(e) => tracing::warn!("failed to read bundled web UI setting: {e}"),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn default_port_avoids_the_standalone_server_port() {
        assert_eq!(DEFAULT_PORT, 7879);
        assert_ne!(DEFAULT_PORT, 7878);
    }
}
