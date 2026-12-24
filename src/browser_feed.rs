//! Live agent-browser frame feed.
//!
//! The flow is browser-mcp -> server -> frontend:
//!
//! - Every run gives the builtin browser MCP server two env vars,
//!   [`FEED_URL_ENV`] and [`FEED_TOKEN_ENV`]. The spawned
//!   `devinorium browser-mcp` reads them and connects back to whichever
//!   devinorium process executes the run (hub or satellite).
//! - That process keeps one [`BrowserFeed`] per thread: `publish` stores the
//!   newest frame and fans it out to viewers subscribed over the browser
//!   WebSocket. The satellite exposes the same feed so the hub can tunnel
//!   a viewer socket onto it.
//!
//! Viewer commands use the reverse direction of the browser-mcp control
//! socket. Every command is scoped by the same per-thread feed token.

use std::collections::HashMap;
use std::sync::{Arc, Mutex};

use serde::{Deserialize, Serialize};
use tokio::sync::broadcast;

/// Env var pointing the browser MCP server at the feed endpoint.
pub const FEED_URL_ENV: &str = "DEVINORIUM_BROWSER_FEED_URL";
/// Env var carrying the bearer token that authorizes the feed.
pub const FEED_TOKEN_ENV: &str = "DEVINORIUM_BROWSER_FEED_TOKEN";

/// Body cap for a feed POST: a base64 JPEG frame plus metadata.
pub const MAX_POST_BODY_BYTES: usize = 4 * 1024 * 1024;

/// Header carrying the feed token on the hub->node feed WebSocket. Kept
/// out of the query string so the credential never lands in request logs.
pub const FEED_TOKEN_HEADER: &str = "x-devinorium-feed-token";

/// Live viewers per feed before the oldest start missing frames.
const BROADCAST_CAPACITY: usize = 16;

/// Cap on registered feeds; past it, feeds nobody watches are evicted.
const FEED_TABLE_CAP: usize = 1024;

/// A feed with no viewers that has not received a post for this long is
/// treated as dead and may be evicted. The token is stable for the life of
/// the thread, so an active feed must never be evicted: browser-mcp learns
/// the token once at spawn and cannot rotate to a new one.
const FEED_IDLE_TTL: std::time::Duration = std::time::Duration::from_secs(30 * 60);

/// Browser chrome state for one tab. The browser itself reports these so
/// viewers do not guess navigation state from URLs.
#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
pub struct BrowserTabInfo {
    pub id: String,
    pub url: String,
    pub title: String,
    #[serde(default)]
    pub favicon: String,
    #[serde(default)]
    pub can_go_back: bool,
    #[serde(default)]
    pub can_go_forward: bool,
    #[serde(default)]
    pub loading: bool,
}

/// What browser-mcp publishes over its feed connection.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct FeedPost {
    pub url: String,
    pub title: String,
    /// Base64 JPEG frame; empty means only the page metadata changed and
    /// viewers should keep the last image.
    #[serde(default)]
    pub data: String,
    #[serde(default)]
    pub tab_id: String,
    #[serde(default)]
    pub active_tab_id: String,
    #[serde(default)]
    pub favicon: String,
    #[serde(default)]
    pub can_go_back: bool,
    #[serde(default)]
    pub can_go_forward: bool,
    #[serde(default)]
    pub loading: bool,
    #[serde(default)]
    pub tabs: Vec<BrowserTabInfo>,
}

/// The JSON message a feed pushes to a subscribed viewer.
pub fn frame_message(post: &FeedPost) -> String {
    serde_json::json!({
        "type": "frame",
        "url": post.url,
        "title": post.title,
        "data": post.data,
        "tab_id": post.tab_id,
        "active_tab_id": post.active_tab_id,
        "favicon": post.favicon,
        "can_go_back": post.can_go_back,
        "can_go_forward": post.can_go_forward,
        "loading": post.loading,
        "tabs": post.tabs,
    })
    .to_string()
}

/// Message sent while a thread has no live browser feed.
pub fn idle_message() -> String {
    serde_json::json!({"type": "status", "state": "idle"}).to_string()
}

/// One thread's live browser feed. `latest` keeps the newest merged post so
/// a viewer joining mid-run gets a frame immediately instead of waiting for
/// the next capture.
pub struct BrowserFeed {
    pub token: String,
    latest: Mutex<Option<FeedPost>>,
    last_active: Mutex<std::time::Instant>,
    tx: broadcast::Sender<String>,
    control_tx: broadcast::Sender<String>,
}

impl BrowserFeed {
    pub fn new() -> Arc<Self> {
        let mut bytes = [0u8; 32];
        use rand::RngCore;
        rand::thread_rng().fill_bytes(&mut bytes);
        Self::with_token(format!("bf_{}", hex::encode(bytes)))
    }

    /// A feed carrying a caller-chosen token: satellites register the
    /// hub-minted token from the run request rather than minting their own.
    pub fn with_token(token: impl Into<String>) -> Arc<Self> {
        let (tx, _) = broadcast::channel(BROADCAST_CAPACITY);
        let (control_tx, _) = broadcast::channel(BROADCAST_CAPACITY);
        Arc::new(Self {
            token: token.into(),
            latest: Mutex::new(None),
            last_active: Mutex::new(std::time::Instant::now()),
            tx,
            control_tx,
        })
    }

    /// Store the post and fan it out to subscribers. A metadata-only post
    /// still updates the remembered url/title while keeping the last image
    /// bytes, so `latest` always holds a complete picture.
    pub fn publish(&self, post: FeedPost) {
        {
            let mut latest = self.latest.lock().unwrap_or_else(|e| e.into_inner());
            match latest.as_mut() {
                Some(l) if post.data.is_empty() => {
                    let data = std::mem::take(&mut l.data);
                    *l = post.clone();
                    l.data = data;
                }
                _ => *latest = Some(post.clone()),
            }
        }
        *self.last_active.lock().unwrap_or_else(|e| e.into_inner()) = std::time::Instant::now();
        // An error just means nobody is subscribed yet; `latest` still
        // holds the frame for the next viewer.
        let _ = self.tx.send(frame_message(&post));
    }

    /// Live while a viewer watches or a post arrived within the idle TTL.
    pub fn active(&self) -> bool {
        self.viewer_count() > 0
            || self
                .last_active
                .lock()
                .unwrap_or_else(|e| e.into_inner())
                .elapsed()
                < FEED_IDLE_TTL
    }

    /// The viewer message for the newest post, if any was published.
    pub fn latest_message(&self) -> Option<String> {
        self.latest
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .as_ref()
            .map(frame_message)
    }

    pub fn subscribe(&self) -> broadcast::Receiver<String> {
        self.tx.subscribe()
    }

    /// Forward one viewer command to the browser process. The server does
    /// not interpret the payload; the feed token already scopes which
    /// browser may receive it.
    pub fn send_control(&self, message: String) {
        let _ = self.control_tx.send(message);
    }

    pub fn subscribe_control(&self) -> broadcast::Receiver<String> {
        self.control_tx.subscribe()
    }

    pub fn viewer_count(&self) -> usize {
        self.tx.receiver_count()
    }
}

/// Feeds keyed by thread id, shared by the ingest route, the viewer
/// WebSocket, and the run path that mints feed tokens.
#[derive(Clone, Default)]
pub struct Feeds {
    inner: Arc<Mutex<HashMap<String, Arc<BrowserFeed>>>>,
}

impl Feeds {
    /// Get or create the thread's feed. The token is stable for the life of
    /// the thread: a session's browser-mcp only learns it once at launch,
    /// so rotating it per send would strand the running feed.
    pub fn for_thread(&self, thread_id: &str) -> Arc<BrowserFeed> {
        let mut map = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        if let Some(feed) = map.get(thread_id) {
            return feed.clone();
        }
        if map.len() >= FEED_TABLE_CAP {
            map.retain(|_, f| f.active());
        }
        let feed = BrowserFeed::new();
        map.insert(thread_id.to_string(), feed.clone());
        feed
    }

    /// The thread's feed without creating one.
    pub fn peek(&self, thread_id: &str) -> Option<Arc<BrowserFeed>> {
        self.inner
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .get(thread_id)
            .cloned()
    }

    /// Resolve an ingest token to its feed. Constant-time compare per entry:
    /// feed tokens are bearer secrets, so lookup must not leak which prefix
    /// matched.
    pub fn by_token(&self, token: &str) -> Option<Arc<BrowserFeed>> {
        self.inner
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .values()
            .find(|f| constant_time_eq::constant_time_eq(f.token.as_bytes(), token.as_bytes()))
            .cloned()
    }

    /// Drop the thread's feed; subscribers see the channel close.
    pub fn remove(&self, thread_id: &str) {
        self.inner
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .remove(thread_id);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn post(data: &str) -> FeedPost {
        FeedPost {
            url: "https://a.b".into(),
            title: "t".into(),
            data: data.into(),
            tab_id: "tab_1".into(),
            active_tab_id: "tab_1".into(),
            favicon: String::new(),
            can_go_back: false,
            can_go_forward: false,
            loading: false,
            tabs: Vec::new(),
        }
    }

    #[test]
    fn publish_stores_latest_and_broadcasts() {
        let feed = BrowserFeed::new();
        let mut rx = feed.subscribe();
        feed.publish(post("aGk="));
        let msg = rx.try_recv().unwrap();
        assert!(msg.contains("\"data\":\"aGk=\""));
        assert_eq!(feed.latest_message(), Some(msg));
    }

    #[test]
    fn meta_only_post_keeps_last_frame_but_sends_meta() {
        let feed = BrowserFeed::new();
        let mut rx = feed.subscribe();
        feed.publish(post("aGk="));
        feed.publish(FeedPost {
            url: "https://c.d".into(),
            title: "t2".into(),
            data: String::new(),
            ..post("")
        });
        let _ = rx.try_recv().unwrap();
        let msg = rx.try_recv().unwrap();
        assert!(msg.contains("https://c.d") && msg.contains("\"data\":\"\""));
        // The stored latest still carries the image bytes for new viewers.
        let latest = feed.latest_message().unwrap();
        assert!(latest.contains("\"data\":\"aGk=\""));
        assert!(latest.contains("https://c.d"));
    }

    #[test]
    fn control_messages_fan_out_on_the_reverse_channel() {
        let feed = BrowserFeed::new();
        let mut rx = feed.subscribe_control();
        feed.send_control(r#"{"type":"command","action":"reload"}"#.into());
        assert_eq!(
            rx.try_recv().unwrap(),
            r#"{"type":"command","action":"reload"}"#
        );
    }

    #[test]
    fn frame_messages_include_tab_chrome() {
        let feed_post = FeedPost {
            tabs: vec![BrowserTabInfo {
                id: "tab_1".into(),
                url: "https://a.b".into(),
                title: "A".into(),
                favicon: "https://a.b/favicon.ico".into(),
                can_go_back: true,
                can_go_forward: false,
                loading: true,
            }],
            ..post("aGk=")
        };
        let msg = frame_message(&feed_post);
        let value: serde_json::Value = serde_json::from_str(&msg).unwrap();
        assert_eq!(value["tabs"][0]["id"], "tab_1");
        assert_eq!(value["tabs"][0]["favicon"], "https://a.b/favicon.ico");
        assert_eq!(value["tabs"][0]["can_go_back"], true);
        assert_eq!(value["active_tab_id"], "tab_1");
    }

    #[test]
    fn token_lookup_is_exact_and_stable_per_thread() {
        let feeds = Feeds::default();
        assert!(feeds.by_token("bf_nope").is_none());
        let a = feeds.for_thread("t1");
        assert!(feeds.by_token(&a.token).is_some());
        assert!(feeds.by_token("bf_nope2").is_none());
        // Same thread keeps the same feed and token.
        assert_eq!(feeds.for_thread("t1").token, a.token);
        feeds.remove("t1");
        assert!(feeds.by_token(&a.token).is_none());
    }
}
