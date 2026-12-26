use std::sync::Arc;
use std::time::Duration;

use anyhow::{anyhow, Result};
use tokio_tungstenite::tungstenite::client::IntoClientRequest;
use tokio_tungstenite::tungstenite::http::header::HeaderValue;

use super::SatelliteState;
use crate::tunnel::{
    run_tunnel, spawn_satellite_channel, TungsteniteTunnelIo, TunnelControl, TunnelMux,
    TunnelRunOutcome,
};

pub const TUNNEL_TOKEN_HASH_HEADER: &str = "x-devinorium-node-token-hash";

fn tunnel_ws_url(hub_url: &str, node_id: &str) -> Option<String> {
    let base = hub_url.trim_end_matches('/');
    let ws = if let Some(rest) = base.strip_prefix("https://") {
        format!("wss://{rest}")
    } else if let Some(rest) = base.strip_prefix("http://") {
        format!("ws://{rest}")
    } else {
        return None;
    };
    let node_id =
        percent_encoding::utf8_percent_encode(node_id, percent_encoding::NON_ALPHANUMERIC);
    Some(format!("{ws}/api/federation/tunnel?node_id={node_id}"))
}

async fn connect_once(
    state: Arc<SatelliteState>,
    token_hash: &str,
    hub_url: &str,
) -> Result<TunnelRunOutcome> {
    let Some(url) = tunnel_ws_url(hub_url, &state.node_id) else {
        return Err(anyhow!("invalid hub url"));
    };
    let mut request = url.into_client_request()?;
    request
        .headers_mut()
        .insert(TUNNEL_TOKEN_HASH_HEADER, HeaderValue::from_str(token_hash)?);
    let (socket, _) = tokio_tungstenite::connect_async(request).await?;
    let target = state.local_tcp_addr();
    let (mux, outgoing) = TunnelMux::new(1024);
    let heartbeat_mux = mux.clone();
    let heartbeat = tokio::spawn(async move {
        loop {
            tokio::time::sleep(Duration::from_secs(10)).await;
            let now = crate::tunnel::unix_seconds();
            if now.saturating_sub(heartbeat_mux.last_activity()) > 45 {
                heartbeat_mux.close().await;
                break;
            }
            if heartbeat_mux
                .send_control(TunnelControl::Ping { at: now })
                .await
                .is_err()
            {
                break;
            }
        }
    });
    let result = run_tunnel(
        TungsteniteTunnelIo::new(socket),
        mux,
        outgoing,
        move |id, mux| spawn_satellite_channel(target, id, mux),
    )
    .await;
    heartbeat.abort();
    result
}

pub fn spawn_outbound_tunnel(state: Arc<SatelliteState>, token_hash: String, hub_url: String) {
    tokio::spawn(async move {
        let mut backoff = Duration::from_secs(1);
        loop {
            if !state.has_hub_link(&token_hash, &hub_url).await {
                break;
            }
            let result = connect_once(state.clone(), &token_hash, &hub_url).await;
            match result {
                Ok(TunnelRunOutcome::Revoked) => {
                    state.forget_hub_link(&token_hash).await;
                    tracing::warn!("hub revoked this machine pairing");
                    break;
                }
                Ok(TunnelRunOutcome::Closed) => {
                    backoff = Duration::from_secs(1);
                }
                Err(e) => {
                    tracing::debug!("outbound hub tunnel failed: {e}");
                }
            }
            tokio::time::sleep(backoff).await;
            backoff = (backoff * 2).min(Duration::from_secs(30));
        }
    });
}

pub async fn spawn_outbound_tunnels(state: Arc<SatelliteState>) {
    for (token_hash, hub_url) in state.hub_links().await {
        spawn_outbound_tunnel(state.clone(), token_hash, hub_url);
    }
}

#[cfg(test)]
mod tests {
    use super::tunnel_ws_url;

    #[test]
    fn tunnel_url_uses_the_websocket_scheme() {
        assert_eq!(
            tunnel_ws_url("http://hub:7878", "node"),
            Some("ws://hub:7878/api/federation/tunnel?node_id=node".to_string())
        );
        assert_eq!(
            tunnel_ws_url("https://hub.example", "node"),
            Some("wss://hub.example/api/federation/tunnel?node_id=node".to_string())
        );
        assert_eq!(tunnel_ws_url("ftp://hub", "node"), None);
    }
}
