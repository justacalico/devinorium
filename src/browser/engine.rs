//! The headless-Chromium backend behind the MCP tools.
//!
//! [`Engine`] is a small trait so the stdio server can be unit-tested with a
//! fake; [`ChromiumEngine`] is the real implementation driving the browser's
//! active tab through the Chrome DevTools Protocol.

use std::sync::Arc;
use std::time::Duration;

use async_trait::async_trait;
use chromiumoxide::cdp::browser_protocol::page::CaptureScreenshotFormat;
use chromiumoxide::cdp::browser_protocol::target::CloseTargetParams;
use chromiumoxide::page::ScreenshotParams;
use chromiumoxide::{Browser, BrowserConfig, Element, Page};
use futures::StreamExt;
use serde_json::Value;

use super::action::{Action, Target};
use super::shared::SharedBrowser;
use super::{find_browser_binary, ToolContent};

/// How long a navigation may take before the tool reports a timeout.
const NAV_TIMEOUT: Duration = Duration::from_secs(30);
/// Any other CDP round-trip.
const OP_TIMEOUT: Duration = Duration::from_secs(15);
/// Snapshot output caps: element rows and page-text characters.
const MAX_SNAPSHOT_ELEMENTS: usize = 512;
const MAX_SNAPSHOT_TEXT: usize = 8_000;
/// `browser_evaluate` result cap in JSON characters.
const MAX_EVAL_OUTPUT: usize = 32 * 1024;
/// Pause after history navigation / reload before reporting state.
const SETTLE_MS: u64 = 800;
/// Viewport reported to the page.
const VIEWPORT: (u32, u32) = (1280, 800);

/// Content the engine hands back to the MCP layer.
#[async_trait]
pub trait Engine: Send {
    async fn perform(&mut self, action: &Action) -> Result<Vec<ToolContent>, String>;

    /// Whether the underlying browser is still usable. The stdio server
    /// relaunches the engine when this returns false.
    fn alive(&mut self) -> bool {
        true
    }
}

/// Tracks DOM versions for snapshot-ref staleness. Every mutating action
/// bumps `epoch`; `browser_snapshot` stamps the current epoch. Ref-based
/// tools must be checked against the pre-action epoch, so ordering is:
/// check target, then bump, then run.
#[derive(Debug, Default)]
struct SnapshotClock {
    epoch: u64,
    snapshot_epoch: Option<u64>,
}

impl SnapshotClock {
    fn check(&self, target: &Target) -> Result<(), String> {
        if let Target::Ref(_) = target {
            match self.snapshot_epoch {
                Some(e) if e == self.epoch => Ok(()),
                Some(_) => Err(
                    "the page changed since the last snapshot; call browser_snapshot again".into(),
                ),
                None => Err("no snapshot yet; call browser_snapshot first".into()),
            }
        } else {
            Ok(())
        }
    }

    fn stamp(&mut self) {
        self.snapshot_epoch = Some(self.epoch);
    }

    fn bump(&mut self) {
        self.epoch += 1;
    }
}

fn text(s: impl Into<String>) -> Vec<ToolContent> {
    vec![ToolContent::Text(s.into())]
}

/// Cut `s` at `max` bytes without panicking mid-char (str::truncate panics
/// off-boundary). Assumes `s` is longer than `max`.
fn truncate_utf8(s: &mut String, max: usize) {
    let mut end = max.min(s.len());
    while !s.is_char_boundary(end) {
        end -= 1;
    }
    s.truncate(end);
}

/// Page context reported after most actions so the agent always knows where
/// it ended up.
async fn page_header(page: &Page, epoch: u64) -> String {
    let url = page.url().await.ok().flatten().unwrap_or_default();
    let title = page.get_title().await.ok().flatten().unwrap_or_default();
    format!("Page: {title}\nURL: {url}\nPage epoch: {epoch}")
}

/// A browser subprocess plus the tabs it owns.
pub struct ChromiumEngine {
    shared: Arc<tokio::sync::Mutex<SharedBrowser>>,
    handler: tokio::task::JoinHandle<()>,
    feed: Option<tokio::task::JoinHandle<()>>,
    _profile: tempfile::TempDir,
    clock: SnapshotClock,
}

impl ChromiumEngine {
    pub async fn launch() -> Result<Self, String> {
        let binary = find_browser_binary().ok_or_else(|| {
            "no Chromium/Chrome binary found; install one or set the browser binary path in server settings"
                .to_string()
        })?;

        let profile = tempfile::tempdir()
            .map_err(|e| format!("could not create browser profile dir: {e}"))?;

        let mut builder = BrowserConfig::builder()
            .chrome_executable(&binary)
            .new_headless_mode()
            .window_size(VIEWPORT.0, VIEWPORT.1)
            .user_data_dir(profile.path())
            .request_timeout(OP_TIMEOUT)
            .args([
                "--disable-dev-shm-usage",
                "--disable-background-networking",
                "--disable-component-update",
                "--disable-default-apps",
                "--disable-sync",
                "--mute-audio",
                "--no-first-run",
                "--no-default-browser-check",
                "--metrics-recording-only",
                "--disable-features=Translate,OptimizationHints",
            ]);
        if running_as_root() {
            builder = builder.no_sandbox();
        }
        let config = builder
            .build()
            .map_err(|e| format!("invalid browser configuration: {e}"))?;

        let (mut browser, mut handler) = Browser::launch(config)
            .await
            .map_err(|e| format!("could not launch {}: {e}", binary.display()))?;
        let handler = tokio::spawn(async move {
            while let Some(ev) = handler.next().await {
                if let Err(e) = ev {
                    tracing::debug!(error = %e, "browser handler event error");
                }
            }
        });

        let startup_targets = browser
            .fetch_targets()
            .await
            .unwrap_or_default()
            .into_iter()
            .filter(|target| target.r#type == "page")
            .map(|target| target.target_id)
            .collect::<Vec<_>>();
        let page = browser
            .new_page("about:blank")
            .await
            .map_err(|e| format!("could not open a tab: {e}"))?;
        for target_id in startup_targets {
            let _ = browser.execute(CloseTargetParams::new(target_id)).await;
        }

        let shared = Arc::new(tokio::sync::Mutex::new(SharedBrowser::new(browser, page)));
        let feed =
            super::feed::FeedConfig::from_env().map(|cfg| super::feed::spawn(shared.clone(), cfg));

        Ok(Self {
            shared,
            handler,
            feed,
            _profile: profile,
            clock: SnapshotClock::default(),
        })
    }

    async fn page(&self) -> Result<Page, String> {
        self.shared
            .lock()
            .await
            .active_page()
            .ok_or_else(|| "the browser has no open tabs".to_string())
    }

    async fn element(&self, page: &Page, target: &Target) -> Result<Element, String> {
        let css = target.to_css();
        match tokio::time::timeout(OP_TIMEOUT, page.find_element(css)).await {
            Ok(Ok(el)) => Ok(el),
            Ok(Err(e)) => Err(match target {
                Target::Ref(n) => format!(
                    "element ref {n} not found; the page may have changed, call browser_snapshot again ({e})"
                ),
                Target::Selector(s) => format!("no element matches selector `{s}` ({e})"),
            }),
            Err(_) => Err("element lookup timed out".into()),
        }
    }

    async fn eval<T: serde::de::DeserializeOwned>(
        &self,
        page: &Page,
        expr: &str,
    ) -> Result<T, String> {
        match tokio::time::timeout(OP_TIMEOUT, page.evaluate(expr)).await {
            Ok(Ok(res)) => res
                .into_value::<T>()
                .map_err(|e| format!("unexpected evaluate result: {e}")),
            Ok(Err(e)) => Err(format!("evaluation failed: {e}")),
            Err(_) => Err("evaluation timed out".into()),
        }
    }

    /// Reject the current page when its URL lands on a blocked target.
    /// Internal pages such as about:blank carry no remote content and
    /// are always allowed.
    async fn guard_page(&self, page: &Page) -> Result<(), String> {
        let Ok(Some(url)) = page.url().await else {
            return Err("could not verify the current page url".to_string());
        };
        if url.starts_with("about:") || url.starts_with("chrome") {
            return Ok(());
        }
        super::action::check_nav_target(&url).await
    }

    /// [guard_page](Self::guard_page), and when the page is disallowed
    /// navigate it to about:blank so its content cannot be read back by
    /// a later snapshot, screenshot, or evaluate call.
    async fn guard_or_reset(&mut self, page: &Page) -> Result<(), String> {
        match self.guard_page(page).await {
            Err(e) => {
                let _ = page.goto("about:blank".to_string()).await;
                Err(e)
            }
            ok => ok,
        }
    }

    /// Snapshot the DOM: tag every visible interactive element with
    /// `data-dvref` and return title/url/elements/body text as JSON.
    async fn snapshot_json(&self, page: &Page) -> Result<Value, String> {
        let script = format!(
            "({})({})",
            SNAPSHOT_JS,
            serde_json::json!({
                "attr": "data-dvref",
                "max": MAX_SNAPSHOT_ELEMENTS,
                "textMax": MAX_SNAPSHOT_TEXT,
            })
        );
        self.eval(page, &script).await
    }

    fn format_snapshot(&self, v: &Value) -> String {
        let mut out = String::new();
        out.push_str(&format!(
            "Page: {}\nURL: {}\nSnapshot epoch: {}\n\n",
            v["title"].as_str().unwrap_or_default(),
            v["url"].as_str().unwrap_or_default(),
            self.clock.epoch
        ));
        let empty = Vec::new();
        for el in v["elements"].as_array().unwrap_or(&empty) {
            let mut line = format!(
                "[{}] {}",
                el["ref"].as_str().unwrap_or("?"),
                el["tag"].as_str().unwrap_or("?")
            );
            if let Some(t) = el["type"].as_str().filter(|t| !t.is_empty()) {
                line.push_str(&format!("[type={t}]"));
            }
            if let Some(r) = el["role"].as_str().filter(|r| !r.is_empty()) {
                line.push_str(&format!("[role={r}]"));
            }
            let name = el["name"].as_str().unwrap_or_default();
            if !name.is_empty() {
                line.push_str(&format!(" \"{name}\""));
            }
            if let Some(h) = el["href"].as_str().filter(|h| !h.is_empty()) {
                line.push_str(&format!(" -> {h}"));
            }
            if el["disabled"].as_bool().unwrap_or(false) {
                line.push_str(" (disabled)");
            }
            if el["checked"].as_bool().unwrap_or(false) {
                line.push_str(" (checked)");
            }
            if let Some(val) = el["value"].as_str().filter(|v| !v.is_empty()) {
                line.push_str(&format!(" value=\"{val}\""));
            }
            out.push_str(&line);
            out.push('\n');
        }
        if let Some(t) = v["text"].as_str().filter(|t| !t.is_empty()) {
            out.push_str("\nPage text:\n");
            out.push_str(t);
            out.push('\n');
        }
        out
    }

    async fn run(&mut self, action: &Action) -> Result<Vec<ToolContent>, String> {
        let page = self.page().await?;
        match action {
            Action::Navigate { url } => {
                super::action::validate_url(url)?;
                super::action::check_nav_target(url).await?;
                match tokio::time::timeout(NAV_TIMEOUT, page.goto(url.clone())).await {
                    Ok(Ok(_)) => {
                        // Redirects run inside Chromium unchecked; verify
                        // where the page landed before its content is
                        // snapshotted. This gates what the agent is told,
                        // not what Chromium already fetched.
                        self.guard_or_reset(&page).await?;
                        let snap = self.snapshot_json(&page).await?;
                        self.clock.stamp();
                        Ok(text(self.format_snapshot(&snap)))
                    }
                    Ok(Err(e)) => Err(format!("navigation failed: {e}")),
                    Err(_) => Err(format!("navigation to {url} timed out")),
                }
            }
            Action::Snapshot => {
                self.guard_or_reset(&page).await?;
                let snap = self.snapshot_json(&page).await?;
                self.clock.stamp();
                Ok(text(self.format_snapshot(&snap)))
            }
            Action::Screenshot => {
                self.guard_or_reset(&page).await?;
                let png = tokio::time::timeout(
                    OP_TIMEOUT,
                    page.screenshot(
                        ScreenshotParams::builder()
                            .format(CaptureScreenshotFormat::Png)
                            .build(),
                    ),
                )
                .await
                .map_err(|_| "screenshot timed out".to_string())?
                .map_err(|e| format!("screenshot failed: {e}"))?;
                Ok(vec![
                    ToolContent::Text(page_header(&page, self.clock.epoch).await),
                    ToolContent::ImagePng(png),
                ])
            }
            Action::Click { target } => {
                self.element(&page, target)
                    .await?
                    .click()
                    .await
                    .map_err(|e| format!("click failed: {e}"))?;
                self.guard_or_reset(&page).await?;
                Ok(text(format!(
                    "clicked {}\n{}",
                    target.to_css(),
                    page_header(&page, self.clock.epoch).await
                )))
            }
            Action::Type {
                target,
                text: input,
                submit,
            } => {
                let el = self.element(&page, target).await?;
                // JS focus, not a click: typing into a <button> must not
                // fire its click handler.
                el.focus()
                    .await
                    .map_err(|e| format!("could not focus element: {e}"))?;
                // Input.insertText types arbitrary Unicode in one shot;
                // press_key only covers the US key layout.
                tokio::time::timeout(
                    OP_TIMEOUT,
                    page.execute(
                        chromiumoxide::cdp::browser_protocol::input::InsertTextParams::new(
                            input.as_str(),
                        ),
                    ),
                )
                .await
                .map_err(|_| "typing timed out".to_string())?
                .map_err(|e| format!("typing failed: {e}"))?;
                if *submit {
                    el.press_key("Enter")
                        .await
                        .map_err(|e| format!("submit failed: {e}"))?;
                    self.guard_or_reset(&page).await?;
                }
                Ok(text(format!(
                    "typed {} chars into {}\n{}",
                    input.chars().count(),
                    target.to_css(),
                    page_header(&page, self.clock.epoch).await
                )))
            }
            Action::PressKey { key } => {
                let el = tokio::time::timeout(OP_TIMEOUT, page.find_element("body"))
                    .await
                    .map_err(|_| "key press timed out".to_string())?
                    .map_err(|e| format!("could not focus the page: {e}"))?;
                el.press_key(key.as_str())
                    .await
                    .map_err(|e| format!("unknown or unsupported key `{key}` ({e})"))?;
                self.guard_or_reset(&page).await?;
                Ok(text(format!(
                    "pressed {key}\n{}",
                    page_header(&page, self.clock.epoch).await
                )))
            }
            Action::Scroll { direction, amount } => {
                let (dx, dy) = direction.delta(*amount);
                let pos: Value = self
                    .eval(
                        &page,
                        &format!(
                            "(()=>{{window.scrollBy({dx},{dy});return {{x:scrollX,y:scrollY,top:scrollY<=0,bottom:scrollY+innerHeight>=document.documentElement.scrollHeight-1}}}})()"
                        ),
                    )
                    .await?;
                Ok(text(format!(
                    "scrolled {} {}px; scroll position ({}, {}){}{}\n{}",
                    match direction {
                        super::action::ScrollDirection::Up => "up",
                        super::action::ScrollDirection::Down => "down",
                        super::action::ScrollDirection::Left => "left",
                        super::action::ScrollDirection::Right => "right",
                    },
                    amount,
                    pos["x"].as_i64().unwrap_or_default(),
                    pos["y"].as_i64().unwrap_or_default(),
                    if pos["top"].as_bool() == Some(true) {
                        " (top of page)"
                    } else {
                        ""
                    },
                    if pos["bottom"].as_bool() == Some(true) {
                        " (bottom of page)"
                    } else {
                        ""
                    },
                    page_header(&page, self.clock.epoch).await
                )))
            }
            Action::Back | Action::Forward | Action::Reload => {
                match action {
                    Action::Reload => {
                        tokio::time::timeout(NAV_TIMEOUT, page.reload())
                            .await
                            .map_err(|_| "reload timed out".to_string())?
                            .map_err(|e| format!("reload failed: {e}"))?;
                    }
                    _ => {
                        let js = if matches!(action, Action::Back) {
                            "history.back()"
                        } else {
                            "history.forward()"
                        };
                        // history.back() returns undefined, so only the
                        // transport-level result is meaningful here.
                        tokio::time::timeout(OP_TIMEOUT, page.evaluate(js))
                            .await
                            .map_err(|_| "history navigation timed out".to_string())?
                            .map_err(|e| format!("history navigation failed: {e}"))?;
                        tokio::time::sleep(Duration::from_millis(SETTLE_MS)).await;
                    }
                }
                self.guard_or_reset(&page).await?;
                Ok(text(format!(
                    "{}\n{}",
                    match action {
                        Action::Back => "went back",
                        Action::Forward => "went forward",
                        _ => "reloaded",
                    },
                    page_header(&page, self.clock.epoch).await
                )))
            }
            Action::Wait { ms } => {
                tokio::time::sleep(Duration::from_millis(*ms)).await;
                Ok(text(format!("waited {ms}ms")))
            }
            Action::WaitFor {
                selector,
                timeout_ms,
            } => {
                let deadline = std::time::Instant::now() + Duration::from_millis(*timeout_ms);
                loop {
                    let found: bool = self
                        .eval(
                            &page,
                            &format!(
                                "!!document.querySelector({})",
                                serde_json::to_string(selector).unwrap_or_default()
                            ),
                        )
                        .await
                        .unwrap_or(false);
                    if found {
                        return Ok(text(format!("`{selector}` appeared")));
                    }
                    if std::time::Instant::now() >= deadline {
                        return Err(format!("`{selector}` did not appear within {timeout_ms}ms"));
                    }
                    tokio::time::sleep(Duration::from_millis(200)).await;
                }
            }
            Action::Evaluate { expression } => {
                self.guard_or_reset(&page).await?;
                let res: Value = self
                    .eval(&page, &format!("(async()=>{{return ({expression})}})()"))
                    .await?;
                let mut s = serde_json::to_string_pretty(&res).unwrap_or_else(|_| res.to_string());
                if s.len() > MAX_EVAL_OUTPUT {
                    truncate_utf8(&mut s, MAX_EVAL_OUTPUT);
                    s.push_str("\n…[truncated]");
                }
                Ok(text(s))
            }
            Action::Select { target, values } => {
                let el = self.element(&page, target).await?;
                let res = tokio::time::timeout(
                    OP_TIMEOUT,
                    el.call_js_fn(
                        format!(
                            "function() {{ \
                            if (this.tagName !== 'SELECT') return 'not a <select> element'; \
                            const wanted = {}; \
                            let matched = 0; \
                            for (const o of this.options) {{ \
                                o.selected = wanted.includes(o.value); \
                                if (o.selected) matched++; \
                            }} \
                            this.dispatchEvent(new Event('input', {{bubbles:true}})); \
                            this.dispatchEvent(new Event('change', {{bubbles:true}})); \
                            return matched === 0 ? 'no option matched the given values' : 'ok'; \
                        }}",
                            serde_json::to_string(values).unwrap_or_default()
                        ),
                        false,
                    ),
                )
                .await
                .map_err(|_| "select timed out".to_string())?
                .map_err(|e| format!("select failed: {e}"))?;
                let status = res
                    .result
                    .value
                    .and_then(|v| v.as_str().map(str::to_string))
                    .unwrap_or_else(|| "ok".into());
                if status != "ok" {
                    return Err(status);
                }
                Ok(text(format!(
                    "selected {} value(s) in {}\n{}",
                    values.len(),
                    target.to_css(),
                    page_header(&page, self.clock.epoch).await
                )))
            }
            Action::Hover { target } => {
                self.element(&page, target)
                    .await?
                    .hover()
                    .await
                    .map_err(|e| format!("hover failed: {e}"))?;
                Ok(text(format!("hovered {}", target.to_css())))
            }
        }
    }
}

#[async_trait]
impl Engine for ChromiumEngine {
    async fn perform(&mut self, action: &Action) -> Result<Vec<ToolContent>, String> {
        if let Some(target) = action.target() {
            self.clock.check(target)?;
        }
        if action.invalidates_snapshot() {
            self.clock.bump();
        }
        self.run(action).await
    }

    fn alive(&mut self) -> bool {
        if self.handler.is_finished() {
            return false;
        }
        // chromiumoxide's handler never returns Ready(None) on a dead
        // connection, so the task handle alone cannot detect a crashed
        // browser; ask the child process directly.
        let Ok(mut shared) = self.shared.try_lock() else {
            return true;
        };
        match shared.browser.get_mut_child() {
            Some(child) => child
                .as_mut_inner()
                .try_wait()
                .map(|status| status.is_none())
                .unwrap_or(false),
            None => true,
        }
    }
}

impl Drop for ChromiumEngine {
    fn drop(&mut self) {
        self.handler.abort();
        if let Some(feed) = &self.feed {
            feed.abort();
        }
    }
}

#[cfg(unix)]
fn running_as_root() -> bool {
    rustix::process::geteuid().as_raw() == 0
}

#[cfg(not(unix))]
fn running_as_root() -> bool {
    false
}

/// In-page snapshot routine: tags interactive elements with `data-dvref`
/// and returns their accessible-ish description plus the body text.
const SNAPSHOT_JS: &str = r#"function(opts) {
    const ATTR = opts.attr;
    document.querySelectorAll('[' + ATTR + ']').forEach(e => e.removeAttribute(ATTR));
    const sel = 'a[href],button,input,textarea,select,summary,label,[role="button"],[role="link"],[role="checkbox"],[role="radio"],[role="textbox"],[role="combobox"],[role="listbox"],[role="option"],[role="tab"],[role="menuitem"],[role="switch"],[role="searchbox"],[role="slider"],[contenteditable="true"],[onclick],[tabindex]';
    const items = [];
    let n = 0;
    for (const el of document.querySelectorAll(sel)) {
        if (n >= opts.max) break;
        const cs = getComputedStyle(el);
        const r = el.getBoundingClientRect();
        if (cs.display === 'none' || cs.visibility === 'hidden' || r.width < 1 || r.height < 1) continue;
        const ref = String(++n);
        el.setAttribute(ATTR, ref);
        const name = (el.getAttribute('aria-label') || el.getAttribute('title') || el.innerText || el.value || el.placeholder || el.getAttribute('alt') || el.getAttribute('name') || '')
            .trim().replace(/\s+/g, ' ').slice(0, 120);
        items.push({
            ref,
            tag: el.tagName.toLowerCase(),
            type: el.getAttribute('type') || '',
            role: el.getAttribute('role') || '',
            name,
            href: el.getAttribute('href') || '',
            disabled: !!el.disabled,
            checked: el.checked === true,
            value: (el.tagName === 'INPUT' || el.tagName === 'TEXTAREA') ? String(el.value || '').slice(0, 100) : '',
        });
    }
    let text = document.body ? (document.body.innerText || '') : '';
    text = text.replace(/\n{3,}/g, '\n\n').trim();
    if (text.length > opts.textMax) text = text.slice(0, opts.textMax) + '\n...[truncated]';
    return { title: document.title, url: location.href, elements: items, text };
}"#;

#[cfg(test)]
pub(crate) mod test_support {
    use super::*;
    use std::sync::Mutex;

    /// Scripted engine for protocol tests: pops canned results, records the
    /// actions it was asked to run.
    pub struct FakeEngine {
        pub calls: Mutex<Vec<Action>>,
        pub results: Mutex<Vec<Result<Vec<ToolContent>, String>>>,
        pub alive: bool,
    }

    impl FakeEngine {
        pub fn new(results: Vec<Result<Vec<ToolContent>, String>>) -> Self {
            let mut results = results;
            results.reverse();
            Self {
                calls: Mutex::new(Vec::new()),
                results: Mutex::new(results),
                alive: true,
            }
        }
    }

    #[async_trait]
    impl Engine for FakeEngine {
        async fn perform(&mut self, action: &Action) -> Result<Vec<ToolContent>, String> {
            self.calls.lock().unwrap().push(action.clone());
            Ok(self
                .results
                .lock()
                .unwrap()
                .pop()
                .unwrap_or_else(|| Ok(text("ok")))?)
        }

        fn alive(&mut self) -> bool {
            self.alive
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn ref_target(n: u64) -> Target {
        Target::Ref(n)
    }

    #[test]
    fn clock_check_ordering_matches_perform() {
        // perform() checks the target, then bumps, then runs. Simulate the
        // navigate -> snapshot -> click -> snapshot -> click flow.
        let mut clock = SnapshotClock::default();

        // No snapshot yet: ref tools fail, selector tools pass.
        assert!(clock.check(&ref_target(1)).is_err());
        assert!(clock.check(&Target::Selector("a".into())).is_ok());

        // browser_navigate bumps, then stamps a snapshot.
        clock.bump();
        clock.stamp();
        assert!(clock.check(&ref_target(3)).is_ok());

        // browser_click checks first (passes), then bumps.
        assert!(clock.check(&ref_target(3)).is_ok());
        clock.bump();
        assert!(clock.check(&ref_target(3)).is_err());

        // A fresh snapshot re-arms the refs.
        clock.stamp();
        assert!(clock.check(&ref_target(1)).is_ok());

        // Read-only actions never bump: scroll/snapshot leave refs valid.
        assert!(clock.check(&ref_target(2)).is_ok());
    }

    #[test]
    fn clock_selector_targets_bypass_staleness() {
        let clock = SnapshotClock::default();
        assert!(clock.check(&Target::Selector("div".into())).is_ok());
    }

    #[tokio::test]
    async fn shared_browser_syncs_pages_and_accepts_input() {
        let Some(binary) = find_browser_binary() else {
            eprintln!("skipping: chromium not on PATH");
            return;
        };
        if std::fs::read_to_string(&binary)
            .map(|script| script.contains("flatpak run"))
            .unwrap_or(false)
        {
            eprintln!("skipping: flatpak chromium leaves its sandbox process behind");
            return;
        }
        let engine = ChromiumEngine::launch().await.expect("launch chromium");
        let extra = {
            let shared = engine.shared.lock().await;
            shared
                .browser
                .new_page("about:blank")
                .await
                .expect("open chromium page")
        };

        let mut found = false;
        for _ in 0..20 {
            let mut shared = engine.shared.lock().await;
            shared.sync_pages().await;
            let active_page = shared.active_page();
            found = shared.tabs.len() == 2
                && shared.active_tab_id != "tab_1"
                && active_page
                    .as_ref()
                    .is_some_and(|page| page.target_id() == extra.target_id());
            drop(shared);
            if found {
                break;
            }
            tokio::time::sleep(Duration::from_millis(100)).await;
        }
        assert!(found, "sync_pages discovers the new page and activates it");
        let controlled_tab = {
            let shared = engine.shared.lock().await;
            shared.active_tab_id.clone()
        };

        extra
            .goto("data:text/html,%3Cinput%20id%3D%22i%22%20style%3D%22position%3Afixed%3Bleft%3A0%3Btop%3A0%3Bwidth%3A200px%3Bheight%3A30px%22%3E%3Cdiv%20style%3D%22height%3A2000px%22%3E%3C%2Fdiv%3E")
            .await
            .expect("open input fixture");
        for command in [
            serde_json::json!({"type":"command","action":"mouse","event_type":"down","x":10,"y":10,"button":"left","buttons":1,"click_count":1}),
            serde_json::json!({"type":"command","action":"mouse","event_type":"up","x":10,"y":10,"button":"left","buttons":0,"click_count":1}),
            serde_json::json!({"type":"command","action":"key","event_type":"down","key":"a","text":"a"}),
            serde_json::json!({"type":"command","action":"key","event_type":"up","key":"a"}),
            serde_json::json!({"type":"command","action":"mouse","event_type":"wheel","x":10,"y":10,"delta_y":240}),
        ] {
            crate::browser::control::handle(engine.shared.clone(), &command.to_string()).await;
        }
        tokio::time::sleep(Duration::from_millis(200)).await;
        let value = extra
            .evaluate("document.getElementById('i').value")
            .await
            .expect("read input value")
            .into_value::<String>()
            .expect("input value is a string");
        assert_eq!(value, "a");
        let scroll_y = extra
            .evaluate("window.scrollY")
            .await
            .expect("read scroll position")
            .into_value::<f64>()
            .expect("scroll position is numeric");
        assert!(scroll_y > 0.0, "wheel input scrolls the page");

        crate::browser::control::handle(
            engine.shared.clone(),
            r#"{"type":"command","action":"new_tab"}"#,
        )
        .await;
        let (new_tab_id, tab_count) = {
            let shared = engine.shared.lock().await;
            (shared.active_tab_id.clone(), shared.tabs.len())
        };
        assert_eq!(tab_count, 3);
        assert_ne!(new_tab_id, controlled_tab);

        for (tab_id, expected) in [
            ("tab_1", "tab_1"),
            (new_tab_id.as_str(), new_tab_id.as_str()),
        ] {
            crate::browser::control::handle(
                engine.shared.clone(),
                &serde_json::json!({"type":"command","action":"select_tab","tab_id":tab_id})
                    .to_string(),
            )
            .await;
            let active = engine.shared.lock().await.active_tab_id.clone();
            assert_eq!(active, expected);
        }

        crate::browser::control::handle(
            engine.shared.clone(),
            r#"{"type":"command","action":"close_tab","tab_id":"tab_1"}"#,
        )
        .await;
        {
            let shared = engine.shared.lock().await;
            assert!(!shared.has_tab("tab_1"));
            assert_eq!(shared.active_tab_id, new_tab_id);
        }

        crate::browser::control::handle(
            engine.shared.clone(),
            &serde_json::json!({"type":"command","action":"close_tab","tab_id":new_tab_id})
                .to_string(),
        )
        .await;
        let shared = engine.shared.lock().await;
        assert!(!shared.has_tab(&new_tab_id));
        assert_eq!(shared.active_tab_id, controlled_tab);
    }
}
