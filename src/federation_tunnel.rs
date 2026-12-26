use std::collections::{HashMap, VecDeque};
use std::sync::Arc;

use axum::extract::ws::WebSocket;

use crate::db::federation_nodes::FederationNodeRow;
use crate::tunnel::{
    run_tunnel, spawn_hub_channel, AxumTunnelIo, TunnelControl, TunnelMux, TunnelRunOutcome,
};

#[derive(Clone)]
pub struct TunnelEvent {
    pub at: String,
    pub message: String,
}

struct TunnelHandle {
    proxy_base_url: String,
    mux: TunnelMux,
}

#[derive(Clone, Default)]
pub struct TunnelRegistry {
    inner: Arc<std::sync::Mutex<HashMap<String, TunnelHandle>>>,
    events: Arc<tokio::sync::Mutex<HashMap<String, VecDeque<TunnelEvent>>>>,
}

impl TunnelRegistry {
    pub fn proxy_base_url_blocking(&self, node_id: &str) -> Option<String> {
        self.inner
            .lock()
            .expect("tunnel registry")
            .get(node_id)
            .map(|h| h.proxy_base_url.clone())
    }

    pub async fn proxy_base_url(&self, node_id: &str) -> Option<String> {
        self.proxy_base_url_blocking(node_id)
    }

    pub async fn is_connected(&self, node_id: &str) -> bool {
        self.inner
            .lock()
            .expect("tunnel registry")
            .contains_key(node_id)
    }

    pub async fn events(&self, node_id: &str) -> Vec<TunnelEvent> {
        self.events
            .lock()
            .await
            .get(node_id)
            .map(|events| events.iter().cloned().collect())
            .unwrap_or_default()
    }

    pub async fn record(&self, node_id: &str, message: impl Into<String>) {
        let mut events = self.events.lock().await;
        let entries = events.entry(node_id.to_string()).or_default();
        entries.push_back(TunnelEvent {
            at: chrono::Utc::now().to_rfc3339(),
            message: message.into(),
        });
        while entries.len() > 50 {
            entries.pop_front();
        }
    }

    async fn register(&self, node_id: &str, handle: TunnelHandle) {
        let old = self
            .inner
            .lock()
            .expect("tunnel registry")
            .insert(node_id.to_string(), handle);
        if let Some(old) = old {
            old.mux.close().await;
        }
    }

    async fn unregister(&self, node_id: &str, proxy_base_url: &str) {
        let mut inner = self.inner.lock().expect("tunnel registry");
        if inner
            .get(node_id)
            .is_some_and(|h| h.proxy_base_url == proxy_base_url)
        {
            inner.remove(node_id);
        }
    }

    pub async fn close_connection(&self, node_id: &str) {
        let handle = self.inner.lock().expect("tunnel registry").remove(node_id);
        if let Some(handle) = handle {
            handle.mux.close().await;
            self.record(node_id, "outbound tunnel disconnected").await;
        }
    }

    pub async fn close_revoked(&self, node_id: &str) {
        let handle = self.inner.lock().expect("tunnel registry").remove(node_id);
        if let Some(handle) = handle {
            let _ = handle.mux.send_control(TunnelControl::Revoked).await;
            handle.mux.close().await;
            self.record(node_id, "pairing revoked; outbound tunnel closed")
                .await;
        }
    }
}

pub async fn handle_hub_tunnel(state: crate::AppState, socket: WebSocket, node: FederationNodeRow) {
    let listener = match tokio::net::TcpListener::bind((std::net::Ipv4Addr::LOCALHOST, 0)).await {
        Ok(listener) => listener,
        Err(e) => {
            tracing::warn!(node = %node.id, "failed to bind tunnel proxy: {e}");
            return;
        }
    };
    let port = match listener.local_addr() {
        Ok(addr) => addr.port(),
        Err(e) => {
            tracing::warn!(node = %node.id, "failed to read tunnel proxy address: {e}");
            return;
        }
    };
    let proxy_base_url = format!("http://127.0.0.1:{port}");
    let (mux, outgoing) = TunnelMux::new(1024);
    state
        .tunnels
        .register(
            &node.id,
            TunnelHandle {
                proxy_base_url: proxy_base_url.clone(),
                mux: mux.clone(),
            },
        )
        .await;
    state
        .tunnels
        .record(&node.id, "outbound tunnel connected")
        .await;
    state
        .db
        .touch_federation_node(&node.id, &node.name, &node.version, &node.identity_key)
        .await;

    let io = AxumTunnelIo::new(socket);
    let runner = run_tunnel(io, mux.clone(), outgoing, |_, _| {});
    tokio::pin!(runner);
    loop {
        tokio::select! {
            accepted = listener.accept() => {
                match accepted {
                    Ok((stream, _)) => {
                        let id = mux.allocate_channel_id();
                        spawn_hub_channel(stream, id, mux.clone());
                    }
                    Err(e) => {
                        tracing::debug!(node = %node.id, "tunnel proxy accept failed: {e}");
                    }
                }
            }
            result = &mut runner => {
                match result {
                    Ok(TunnelRunOutcome::Revoked) => {
                        state.tunnels.record(&node.id, "hub revoked this pairing").await;
                    }
                    Ok(TunnelRunOutcome::Closed) => {
                        state.tunnels.record(&node.id, "outbound tunnel disconnected").await;
                    }
                    Err(e) => {
                        state.tunnels.record(&node.id, format!("outbound tunnel error: {e}")).await;
                    }
                }
                break;
            }
        }
    }
    state.tunnels.unregister(&node.id, &proxy_base_url).await;
}

#[cfg(test)]
mod tests {
    #[tokio::test]
    async fn registry_revocation_closes_the_tunnel() {
        let registry = super::TunnelRegistry::default();
        let (mux, mut outgoing) = crate::tunnel::TunnelMux::new(4);
        registry
            .register(
                "node",
                super::TunnelHandle {
                    proxy_base_url: "http://127.0.0.1:1".into(),
                    mux,
                },
            )
            .await;
        assert!(registry.is_connected("node").await);
        registry.close_revoked("node").await;
        assert!(!registry.is_connected("node").await);
        let first = outgoing.recv().await.unwrap();
        assert!(matches!(
            first,
            crate::tunnel::TunnelFrame::Control(crate::tunnel::TunnelControl::Revoked)
        ));
        assert!(matches!(
            outgoing.recv().await,
            Some(crate::tunnel::TunnelFrame::Close)
        ));
        assert_eq!(registry.events("node").await.len(), 1);
    }
}
