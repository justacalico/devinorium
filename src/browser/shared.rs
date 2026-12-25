use chromiumoxide::{Browser, Page};

pub struct BrowserTab {
    pub id: String,
    pub page: Page,
}

pub struct SharedBrowser {
    pub browser: Browser,
    pub tabs: Vec<BrowserTab>,
    pub active_tab_id: String,
    next_tab: u64,
}

impl SharedBrowser {
    pub fn new(browser: Browser, page: Page) -> Self {
        Self {
            browser,
            tabs: vec![BrowserTab {
                id: "tab_1".into(),
                page,
            }],
            active_tab_id: "tab_1".into(),
            next_tab: 2,
        }
    }

    pub fn active_page(&self) -> Option<Page> {
        self.page(&self.active_tab_id.clone())
    }

    pub fn page(&self, tab_id: &str) -> Option<Page> {
        self.tabs
            .iter()
            .find(|tab| tab.id == tab_id)
            .map(|tab| tab.page.clone())
    }

    pub fn has_tab(&self, tab_id: &str) -> bool {
        self.tabs.iter().any(|tab| tab.id == tab_id)
    }

    pub async fn new_tab(&mut self, url: Option<&str>) -> Result<(String, Page), String> {
        let page = self
            .browser
            .new_page(url.unwrap_or("about:blank").to_string())
            .await
            .map_err(|e| format!("could not open a tab: {e}"))?;
        let id = format!("tab_{}", self.next_tab);
        self.next_tab += 1;
        self.tabs.push(BrowserTab {
            id: id.clone(),
            page: page.clone(),
        });
        self.active_tab_id = id.clone();
        let _ = page.bring_to_front().await;
        Ok((id, page))
    }

    pub async fn select_tab(&mut self, tab_id: &str) -> Result<Page, String> {
        let Some(page) = self.page(tab_id) else {
            return Err("browser tab not found".into());
        };
        self.active_tab_id = tab_id.to_string();
        page.bring_to_front()
            .await
            .map_err(|e| format!("could not activate the tab: {e}"))?;
        Ok(page)
    }

    pub async fn close_tab(&mut self, tab_id: Option<&str>) -> Result<(), String> {
        let id = tab_id.unwrap_or(&self.active_tab_id).to_string();
        let Some(index) = self.tabs.iter().position(|tab| tab.id == id) else {
            return Err("browser tab not found".into());
        };
        let tab = self.tabs.remove(index);
        let _ = tab.page.close().await;
        if self.active_tab_id == id {
            if let Some(next) = self.tabs.get(index).or_else(|| self.tabs.last()) {
                self.active_tab_id = next.id.clone();
                let _ = next.page.bring_to_front().await;
            } else {
                self.active_tab_id.clear();
            }
        }
        Ok(())
    }

    pub async fn sync_pages(&mut self) {
        let Ok(pages) = self.browser.pages().await else {
            return;
        };
        self.tabs.retain(|tab| {
            pages
                .iter()
                .any(|page| page.target_id() == tab.page.target_id())
        });
        let mut opened = Vec::new();
        for page in pages {
            if self
                .tabs
                .iter()
                .any(|tab| tab.page.target_id() == page.target_id())
            {
                continue;
            }
            let id = format!("tab_{}", self.next_tab);
            self.next_tab += 1;
            opened.push(id.clone());
            self.tabs.push(BrowserTab { id, page });
        }
        if let Some(id) = opened.last() {
            self.active_tab_id = id.clone();
            if let Some(page) = self.page(id) {
                let _ = page.bring_to_front().await;
            }
        }
        if !self.active_tab_id.is_empty() && !self.has_tab(&self.active_tab_id.clone()) {
            self.active_tab_id = self
                .tabs
                .last()
                .map(|tab| tab.id.clone())
                .unwrap_or_default();
        }
    }
}
