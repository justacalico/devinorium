use std::collections::HashMap;
use std::sync::{Arc, Mutex};

use serde::{Deserialize, Serialize};
use tokio::sync::broadcast;

const BROADCAST_CAPACITY: usize = 32;
const SESSION_TABLE_CAP: usize = 1024;
const MAX_TABS: usize = 32;
const MAX_URL_CHARS: usize = 2048;
const MAX_TITLE_CHARS: usize = 300;
const MAX_FAVICON_CHARS: usize = 2048;
const SESSION_IDLE_TTL: std::time::Duration = std::time::Duration::from_secs(30 * 60);

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
pub struct BrowserTab {
    pub id: String,
    pub url: String,
    #[serde(default)]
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

#[derive(Debug, Clone, Serialize, PartialEq, Eq)]
pub struct BrowserSnapshot {
    pub tabs: Vec<BrowserTab>,
    pub active_tab_id: Option<String>,
}

#[derive(Debug, Default)]
struct SessionState {
    tabs: Vec<BrowserTab>,
    active_tab_id: String,
    next_tab_number: u64,
}

pub struct BrowserSession {
    state: Mutex<SessionState>,
    last_active: Mutex<std::time::Instant>,
    tx: broadcast::Sender<String>,
}

fn snapshot(state: &SessionState) -> BrowserSnapshot {
    BrowserSnapshot {
        tabs: state.tabs.clone(),
        active_tab_id: if state.active_tab_id.is_empty() {
            None
        } else {
            Some(state.active_tab_id.clone())
        },
    }
}

impl BrowserSession {
    pub fn new() -> Arc<Self> {
        let (tx, _) = broadcast::channel(BROADCAST_CAPACITY);
        Arc::new(Self {
            state: Mutex::new(SessionState::default()),
            last_active: Mutex::new(std::time::Instant::now()),
            tx,
        })
    }

    pub fn snapshot(&self) -> BrowserSnapshot {
        let state = self.state.lock().unwrap_or_else(|e| e.into_inner());
        snapshot(&state)
    }

    pub fn snapshot_message(&self) -> String {
        snapshot_message(&self.snapshot())
    }

    pub fn subscribe(&self) -> broadcast::Receiver<String> {
        self.tx.subscribe()
    }

    pub fn viewer_count(&self) -> usize {
        self.tx.receiver_count()
    }

    pub fn active(&self) -> bool {
        self.viewer_count() > 0
            || self
                .last_active
                .lock()
                .unwrap_or_else(|e| e.into_inner())
                .elapsed()
                < SESSION_IDLE_TTL
    }

    fn touch(&self) {
        *self.last_active.lock().unwrap_or_else(|e| e.into_inner()) = std::time::Instant::now();
    }

    fn publish(&self, snapshot: BrowserSnapshot) {
        self.touch();
        let _ = self.tx.send(snapshot_message(&snapshot));
    }

    pub fn open_tab(&self, url: &str) -> Result<BrowserTab, String> {
        let url = normalize_browser_url(url)?;
        let (tab, snapshot) = {
            let mut state = self.state.lock().unwrap_or_else(|e| e.into_inner());
            if state.tabs.len() >= MAX_TABS {
                return Err(format!("too many browser tabs (max {MAX_TABS})"));
            }
            state.next_tab_number += 1;
            let tab = BrowserTab {
                id: format!("tab_{}", state.next_tab_number),
                url,
                ..BrowserTab::default()
            };
            state.tabs.push(tab.clone());
            state.active_tab_id = tab.id.clone();
            let snapshot = snapshot(&state);
            (tab, snapshot)
        };
        self.publish(snapshot);
        Ok(tab)
    }

    pub fn close_tab(&self, tab_id: Option<&str>) -> Result<BrowserTab, String> {
        let (closed, snapshot) = {
            let mut state = self.state.lock().unwrap_or_else(|e| e.into_inner());
            let id = match tab_id.filter(|id| !id.trim().is_empty()) {
                Some(id) => id.trim().to_string(),
                None => state.active_tab_id.clone(),
            };
            let Some(index) = state.tabs.iter().position(|tab| tab.id == id) else {
                return Err("browser tab not found".to_string());
            };
            let closed = state.tabs.remove(index);
            if state.active_tab_id == id {
                state.active_tab_id = state
                    .tabs
                    .get(index.saturating_sub(1))
                    .or_else(|| state.tabs.get(index))
                    .or_else(|| state.tabs.first())
                    .map(|tab| tab.id.clone())
                    .unwrap_or_default();
            }
            let snapshot = snapshot(&state);
            (closed, snapshot)
        };
        self.publish(snapshot);
        Ok(closed)
    }

    pub fn select_tab(&self, tab_id: &str) -> Result<(), String> {
        let snapshot = {
            let mut state = self.state.lock().unwrap_or_else(|e| e.into_inner());
            if !state.tabs.iter().any(|tab| tab.id == tab_id) {
                return Err("browser tab not found".to_string());
            }
            state.active_tab_id = tab_id.to_string();
            snapshot(&state)
        };
        self.publish(snapshot);
        Ok(())
    }

    pub fn navigate(&self, tab_id: &str, url: &str) -> Result<BrowserTab, String> {
        let url = normalize_browser_url(url)?;
        let (tab, snapshot) = {
            let mut state = self.state.lock().unwrap_or_else(|e| e.into_inner());
            let Some(tab) = state.tabs.iter_mut().find(|tab| tab.id == tab_id) else {
                return Err("browser tab not found".to_string());
            };
            tab.url = url;
            tab.can_go_forward = false;
            let tab = tab.clone();
            let snapshot = snapshot(&state);
            (tab, snapshot)
        };
        self.publish(snapshot);
        Ok(tab)
    }

    pub fn update_metadata(&self, tab_id: &str, update: BrowserTabMetadata) {
        let snapshot = {
            let mut state = self.state.lock().unwrap_or_else(|e| e.into_inner());
            let Some(tab) = state.tabs.iter_mut().find(|tab| tab.id == tab_id) else {
                return;
            };
            if let Some(title) = update.title {
                tab.title = truncate_chars(title.trim(), MAX_TITLE_CHARS).to_string();
            }
            if let Some(favicon) = update.favicon {
                tab.favicon = truncate_chars(favicon.trim(), MAX_FAVICON_CHARS).to_string();
            }
            if let Some(can_go_back) = update.can_go_back {
                tab.can_go_back = can_go_back;
            }
            if let Some(can_go_forward) = update.can_go_forward {
                tab.can_go_forward = can_go_forward;
            }
            if let Some(loading) = update.loading {
                tab.loading = loading;
            }
            snapshot(&state)
        };
        self.publish(snapshot);
    }
}

#[derive(Debug, Default, Deserialize)]
pub struct BrowserTabMetadata {
    pub title: Option<String>,
    pub favicon: Option<String>,
    pub can_go_back: Option<bool>,
    pub can_go_forward: Option<bool>,
    pub loading: Option<bool>,
}

pub fn snapshot_message(snapshot: &BrowserSnapshot) -> String {
    serde_json::json!({
        "type": "state",
        "browser": {
            "tabs": snapshot.tabs,
            "active_tab_id": snapshot.active_tab_id,
        },
    })
    .to_string()
}

pub fn normalize_browser_url(input: &str) -> Result<String, String> {
    let raw = input.trim();
    if raw.is_empty() || raw.eq_ignore_ascii_case("about:blank") {
        return Ok(String::new());
    }
    if raw.chars().count() > MAX_URL_CHARS {
        return Err("browser url is too long".to_string());
    }
    if raw.chars().any(char::is_whitespace) {
        return Err("browser url must not contain whitespace".to_string());
    }
    let lowered = raw.to_ascii_lowercase();
    if lowered.starts_with("javascript:")
        || lowered.starts_with("data:")
        || lowered.starts_with("file:")
    {
        return Err("browser url scheme is not allowed".to_string());
    }
    let candidate = if lowered.starts_with("http://") || lowered.starts_with("https://") {
        raw.to_string()
    } else if raw.contains("://") {
        return Err("browser url scheme is not allowed".to_string());
    } else {
        let local = raw == "localhost"
            || raw.starts_with("localhost:")
            || raw.starts_with("localhost/")
            || raw.starts_with("127.")
            || raw.starts_with("[::1]");
        if local || raw.contains('.') || raw.contains(':') {
            format!("{}://{raw}", if local { "http" } else { "https" })
        } else {
            return Err("browser url must be a host or an http(s) URL".to_string());
        }
    };
    let parsed =
        reqwest::Url::parse(&candidate).map_err(|_| "browser url is invalid".to_string())?;
    if !matches!(parsed.scheme(), "http" | "https") || parsed.host_str().unwrap_or("").is_empty() {
        return Err("browser url must use http or https".to_string());
    }
    Ok(parsed.to_string())
}

fn truncate_chars(value: &str, max: usize) -> &str {
    if value.chars().count() <= max {
        return value;
    }
    match value.char_indices().nth(max) {
        Some((index, _)) => &value[..index],
        None => value,
    }
}

#[derive(Clone, Default)]
pub struct BrowserSessions {
    inner: Arc<Mutex<HashMap<String, Arc<BrowserSession>>>>,
}

impl BrowserSessions {
    pub fn for_thread(&self, thread_id: &str) -> Arc<BrowserSession> {
        let mut map = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        if let Some(session) = map.get(thread_id) {
            return session.clone();
        }
        if map.len() >= SESSION_TABLE_CAP {
            map.retain(|_, session| session.active());
        }
        let session = BrowserSession::new();
        map.insert(thread_id.to_string(), session.clone());
        session
    }

    pub fn peek(&self, thread_id: &str) -> Option<Arc<BrowserSession>> {
        self.inner
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .get(thread_id)
            .cloned()
    }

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

    #[test]
    fn snapshot_message_nests_browser_state_and_uses_null_active_tab() {
        let empty = BrowserSnapshot {
            tabs: Vec::new(),
            active_tab_id: None,
        };
        let value: serde_json::Value = serde_json::from_str(&snapshot_message(&empty)).unwrap();
        assert_eq!(value["type"], "state");
        assert_eq!(value["browser"]["tabs"].as_array().unwrap().len(), 0);
        assert!(value["browser"]["active_tab_id"].is_null());
    }

    #[test]
    fn normalize_accepts_hosts_and_loopback() {
        assert_eq!(
            normalize_browser_url("example.com").unwrap(),
            "https://example.com/"
        );
        assert_eq!(
            normalize_browser_url("localhost:3000").unwrap(),
            "http://localhost:3000/"
        );
        assert_eq!(
            normalize_browser_url("https://example.com/a").unwrap(),
            "https://example.com/a"
        );
        assert_eq!(
            normalize_browser_url("HTTPS://EXAMPLE.COM/Path").unwrap(),
            "https://example.com/Path"
        );
        assert_eq!(normalize_browser_url("").unwrap(), "");
    }

    #[test]
    fn normalize_rejects_active_content_schemes() {
        for url in [
            "javascript:alert(1)",
            "data:text/html,x",
            "file:///etc/passwd",
            "ftp://example.com",
        ] {
            assert!(normalize_browser_url(url).is_err(), "{url}");
        }
    }

    #[test]
    fn open_select_close_update_and_navigate_publish_state() {
        let session = BrowserSession::new();
        let mut rx = session.subscribe();
        let first = session.open_tab("").unwrap();
        let second = session.open_tab("example.com").unwrap();
        assert_eq!(
            session.snapshot().active_tab_id.as_deref(),
            Some(second.id.as_str())
        );
        assert!(rx.try_recv().unwrap().contains("\"type\":\"state\""));

        session.select_tab(&first.id).unwrap();
        session.navigate(&first.id, "localhost:8080").unwrap();
        session.update_metadata(
            &first.id,
            BrowserTabMetadata {
                title: Some("Local app".into()),
                favicon: Some("https://localhost/favicon.ico".into()),
                can_go_back: Some(true),
                can_go_forward: Some(false),
                loading: Some(false),
            },
        );
        let snapshot = session.snapshot();
        let first_after = snapshot.tabs.iter().find(|tab| tab.id == first.id).unwrap();
        assert_eq!(first_after.title, "Local app");
        assert!(first_after.can_go_back);

        let closed = session.close_tab(Some(&first.id)).unwrap();
        assert_eq!(closed.id, first.id);
        assert_eq!(
            session.snapshot().active_tab_id.as_deref(),
            Some(second.id.as_str())
        );
    }

    #[test]
    fn navigate_leaves_loading_to_webview_metadata() {
        let session = BrowserSession::new();
        let tab = session.open_tab("example.com").unwrap();
        session.navigate(&tab.id, "example.org").unwrap();
        let tab = &session.snapshot().tabs[0];
        assert_eq!(tab.url, "https://example.org/");
        assert!(!tab.loading);
    }

    #[test]
    fn close_without_tab_id_closes_the_active_tab() {
        let session = BrowserSession::new();
        let first = session.open_tab("example.com").unwrap();
        let second = session.open_tab("example.org").unwrap();
        let closed = session.close_tab(None).unwrap();
        assert_eq!(closed.id, second.id);
        let snapshot = session.snapshot();
        assert_eq!(snapshot.active_tab_id.as_deref(), Some(first.id.as_str()));
        assert_eq!(snapshot.tabs.len(), 1);
    }

    #[test]
    fn closing_only_tab_leaves_empty_state() {
        let session = BrowserSession::new();
        let tab = session.open_tab("example.com").unwrap();
        session.close_tab(Some(&tab.id)).unwrap();
        let snapshot = session.snapshot();
        assert!(snapshot.tabs.is_empty());
        assert_eq!(snapshot.active_tab_id, None);
    }
}
