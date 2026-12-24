//! Live browser mirror back to the devinorium server.
//!
//! The browser process owns the outbound WebSocket: frames and tab metadata
//! flow to the server on it, while viewer commands travel back on the same
//! connection. This works on hubs and satellites because neither side needs
//! an inbound connection to the agent machine.

use std::sync::Arc;
use std::time::Duration;

use chromiumoxide::cdp::browser_protocol::page::{
    CaptureScreenshotFormat, GetNavigationHistoryParams,
};
use chromiumoxide::page::ScreenshotParams;
use chromiumoxide::Page;
use futures::{SinkExt, StreamExt};
use serde_json::json;
use tokio_tungstenite::tungstenite::client::IntoClientRequest;
use tokio_tungstenite::tungstenite::Message;

use super::control;
use super::shared::SharedBrowser;
use crate::browser_feed::{BrowserTabInfo, FeedPost};

const CAPTURE_INTERVAL: Duration = Duration::from_millis(300);
const JPEG_QUALITY: i64 = 55;
const RECONNECT_DELAY: Duration = Duration::from_secs(2);
const MAX_CONSECUTIVE_CAPTURE_FAILURES: u32 = 20;

#[derive(Debug, Clone, PartialEq)]
pub struct FeedConfig {
    pub url: String,
    pub token: String,
}

impl FeedConfig {
    pub fn from_env() -> Option<Self> {
        Self::from(|k| std::env::var(k).ok())
    }

    fn from(get: impl Fn(&str) -> Option<String>) -> Option<Self> {
        let url = get(crate::browser_feed::FEED_URL_ENV).filter(|u| !u.is_empty())?;
        let token = get(crate::browser_feed::FEED_TOKEN_ENV).filter(|t| !t.is_empty())?;
        if !url.starts_with("http://") && !url.starts_with("https://") {
            return None;
        }
        Some(Self { url, token })
    }

    fn control_ws_url(&self) -> Option<String> {
        let scheme = if self.url.starts_with("https://") {
            "wss://"
        } else if self.url.starts_with("http://") {
            "ws://"
        } else {
            return None;
        };
        let rest = self.url.split_once("://").map(|(_, rest)| rest)?;
        Some(format!("{scheme}{}/control/ws", rest.trim_end_matches('/')))
    }
}

pub fn spawn(
    shared: Arc<tokio::sync::Mutex<SharedBrowser>>,
    cfg: FeedConfig,
) -> tokio::task::JoinHandle<()> {
    tokio::spawn(run(shared, cfg))
}

async fn eval_string(page: &Page, expression: &str) -> String {
    match page.evaluate(expression).await {
        Ok(result) => result.into_value::<String>().unwrap_or_default(),
        Err(_) => String::new(),
    }
}

async fn tab_info(id: &str, page: &Page) -> BrowserTabInfo {
    let url = page.url().await.ok().flatten().unwrap_or_default();
    let title = page.get_title().await.ok().flatten().unwrap_or_default();
    let favicon = eval_string(
        page,
        r#"(() => {
            const icon = document.querySelector('link[rel~="icon"],link[rel="shortcut icon"],link[rel="apple-touch-icon"]');
            if (icon && icon.href) return new URL(icon.href, location.href).href;
            if (location.protocol === 'http:' || location.protocol === 'https:') return new URL('/favicon.ico', location.origin).href;
            return '';
        })()"#,
    )
    .await;
    let ready_state = eval_string(page, "document.readyState").await;
    let (can_go_back, can_go_forward) = match page.execute(GetNavigationHistoryParams {}).await {
        Ok(history) => {
            let current = history.result.current_index;
            (
                current > 0,
                current >= 0 && (current as usize) + 1 < history.result.entries.len(),
            )
        }
        Err(_) => (false, false),
    };
    BrowserTabInfo {
        id: id.to_string(),
        url,
        title,
        favicon,
        can_go_back,
        can_go_forward,
        loading: ready_state != "complete",
    }
}

async fn capture_post(shared: &Arc<tokio::sync::Mutex<SharedBrowser>>) -> Result<FeedPost, String> {
    let (entries, active_tab_id) = {
        let mut browser = shared.lock().await;
        browser.sync_pages().await;
        (
            browser
                .tabs
                .iter()
                .map(|tab| (tab.id.clone(), tab.page.clone()))
                .collect::<Vec<_>>(),
            browser.active_tab_id.clone(),
        )
    };
    let mut tabs = Vec::with_capacity(entries.len());
    for (id, page) in &entries {
        tabs.push(tab_info(id, page).await);
    }
    let Some(active) = tabs.iter().find(|tab| tab.id == active_tab_id).cloned() else {
        return Ok(FeedPost {
            url: String::new(),
            title: String::new(),
            data: String::new(),
            tab_id: String::new(),
            active_tab_id,
            favicon: String::new(),
            can_go_back: false,
            can_go_forward: false,
            loading: false,
            tabs,
        });
    };
    let active_page = entries
        .iter()
        .find(|(id, _)| *id == active_tab_id)
        .map(|(_, page)| page.clone())
        .ok_or_else(|| "the browser has no active tab".to_string())?;
    let bytes = active_page
        .screenshot(
            ScreenshotParams::builder()
                .format(CaptureScreenshotFormat::Jpeg)
                .quality(JPEG_QUALITY)
                .build(),
        )
        .await
        .map_err(|e| format!("screenshot failed: {e}"))?;

    use base64::Engine;
    Ok(FeedPost {
        url: active.url.clone(),
        title: active.title.clone(),
        data: base64::engine::general_purpose::STANDARD.encode(bytes),
        tab_id: active.id.clone(),
        active_tab_id,
        favicon: active.favicon.clone(),
        can_go_back: active.can_go_back,
        can_go_forward: active.can_go_forward,
        loading: active.loading,
        tabs,
    })
}

fn meta_signature(post: &FeedPost) -> String {
    json!({
        "tab_id": post.tab_id,
        "active_tab_id": post.active_tab_id,
        "url": post.url,
        "title": post.title,
        "favicon": post.favicon,
        "can_go_back": post.can_go_back,
        "can_go_forward": post.can_go_forward,
        "loading": post.loading,
        "tabs": post.tabs,
    })
    .to_string()
}

async fn connect(
    cfg: &FeedConfig,
) -> Result<
    tokio_tungstenite::WebSocketStream<tokio_tungstenite::MaybeTlsStream<tokio::net::TcpStream>>,
    String,
> {
    let url = cfg
        .control_ws_url()
        .ok_or_else(|| "invalid browser feed url".to_string())?;
    let mut request = url
        .into_client_request()
        .map_err(|e| format!("invalid browser feed websocket url: {e}"))?;
    request.headers_mut().insert(
        tokio_tungstenite::tungstenite::http::header::AUTHORIZATION,
        format!("Bearer {}", cfg.token)
            .parse()
            .map_err(|_| "invalid browser feed token".to_string())?,
    );
    let (socket, _) = tokio_tungstenite::connect_async(request)
        .await
        .map_err(|e| format!("browser feed websocket connect failed: {e}"))?;
    Ok(socket)
}

async fn run(shared: Arc<tokio::sync::Mutex<SharedBrowser>>, cfg: FeedConfig) {
    loop {
        match connect(&cfg).await {
            Ok(socket) => serve(socket, shared.clone()).await,
            Err(error) => tracing::debug!(%error, "browser feed connection failed"),
        }
        tokio::time::sleep(RECONNECT_DELAY).await;
    }
}

async fn serve(
    socket: tokio_tungstenite::WebSocketStream<
        tokio_tungstenite::MaybeTlsStream<tokio::net::TcpStream>,
    >,
    shared: Arc<tokio::sync::Mutex<SharedBrowser>>,
) {
    let (mut write, mut read) = socket.split();
    let (control_tx, mut control_rx) = tokio::sync::mpsc::channel::<String>(64);
    let control_shared = shared.clone();
    tokio::spawn(async move {
        while let Some(text) = control_rx.recv().await {
            control::handle(control_shared.clone(), &text).await;
        }
    });
    let mut interval = tokio::time::interval(CAPTURE_INTERVAL);
    let mut last_frame = String::new();
    let mut last_meta = String::new();
    let mut capture_failures = 0u32;

    loop {
        tokio::select! {
            _ = interval.tick() => {
                match capture_post(&shared).await {
                    Ok(mut post) => {
                        capture_failures = 0;
                        let meta = meta_signature(&post);
                        let frame_bytes_changed = !post.data.is_empty() && post.data != last_frame;
                        let meta_changed = meta != last_meta;
                        if !frame_bytes_changed && !meta_changed {
                            continue;
                        }
                        if !frame_bytes_changed {
                            post.data.clear();
                        }
                        let body = json!({"type": "post", "post": post}).to_string();
                        if write.send(Message::Text(body)).await.is_err() {
                            return;
                        }
                        if frame_bytes_changed {
                            last_frame = post.data;
                        }
                        last_meta = meta;
                    }
                    Err(error) => {
                        capture_failures += 1;
                        if capture_failures >= MAX_CONSECUTIVE_CAPTURE_FAILURES {
                            tracing::debug!(%error, "browser feed stopped: page no longer responds");
                            return;
                        }
                    }
                }
            }
            message = read.next() => {
                match message {
                    Some(Ok(Message::Text(text))) => {
                        let _ = control_tx.try_send(text.to_string());
                    }
                    Some(Ok(Message::Close(_))) | None => return,
                    Some(Err(_)) => return,
                    _ => {}
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::HashMap;

    fn cfg_from(map: &HashMap<&str, &str>) -> Option<FeedConfig> {
        FeedConfig::from(|k| map.get(k).map(|v| v.to_string()))
    }

    #[test]
    fn feed_config_requires_url_token_and_http() {
        let mut env = HashMap::new();
        assert!(cfg_from(&env).is_none());

        env.insert(
            crate::browser_feed::FEED_URL_ENV,
            "http://127.0.0.1:7878/api/browser-feed",
        );
        assert!(cfg_from(&env).is_none(), "missing token");

        env.insert(crate::browser_feed::FEED_TOKEN_ENV, "bf_abc");
        let cfg = cfg_from(&env).unwrap();
        assert_eq!(cfg.token, "bf_abc");
        assert_eq!(
            cfg.control_ws_url().as_deref(),
            Some("ws://127.0.0.1:7878/api/browser-feed/control/ws")
        );

        env.insert(crate::browser_feed::FEED_URL_ENV, "file:///etc/passwd");
        assert!(cfg_from(&env).is_none(), "non-http url is rejected");
    }

    #[test]
    fn https_feeds_use_secure_websockets() {
        let cfg = FeedConfig {
            url: "https://example.test/api/node/browser-feed".into(),
            token: "bf_x".into(),
        };
        assert_eq!(
            cfg.control_ws_url().as_deref(),
            Some("wss://example.test/api/node/browser-feed/control/ws")
        );
    }
}
