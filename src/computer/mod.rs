pub(crate) mod backend;
mod input;
mod lease;
pub mod orchestration;
pub mod types;

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;

use backend::{DesktopBackend, NativeDesktop};
use lease::ComputerLease;
use types::{Capture, InputAction};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ComputerErrorKind {
    Disabled,
    Busy,
    Unavailable,
    BadRequest,
    Internal,
}

#[derive(Debug, Clone)]
pub struct ComputerError {
    pub kind: ComputerErrorKind,
    pub message: String,
}

impl ComputerError {
    pub fn bad_request(message: impl Into<String>) -> Self {
        Self {
            kind: ComputerErrorKind::BadRequest,
            message: message.into(),
        }
    }

    fn disabled() -> Self {
        Self {
            kind: ComputerErrorKind::Disabled,
            message: "computer use is disabled".into(),
        }
    }

    fn busy() -> Self {
        Self {
            kind: ComputerErrorKind::Busy,
            message: "computer use is already owned by another active thread".into(),
        }
    }

    fn unavailable(message: String) -> Self {
        Self {
            kind: ComputerErrorKind::Unavailable,
            message,
        }
    }

    fn internal(message: impl Into<String>) -> Self {
        Self {
            kind: ComputerErrorKind::Internal,
            message: message.into(),
        }
    }
}

struct ComputerUseInner {
    server_enabled: Arc<AtomicBool>,
    local_enabled: Arc<AtomicBool>,
    lease: ComputerLease,
    backend: Arc<dyn DesktopBackend>,
    operation: Arc<tokio::sync::Mutex<()>>,
}

#[derive(Clone)]
pub struct ComputerUse {
    inner: Arc<ComputerUseInner>,
}

impl Default for ComputerUse {
    fn default() -> Self {
        Self::new()
    }
}

impl ComputerUse {
    pub fn new() -> Self {
        Self::with_backend(Arc::new(NativeDesktop))
    }

    pub fn with_backend(backend: Arc<dyn DesktopBackend>) -> Self {
        Self {
            inner: Arc::new(ComputerUseInner {
                server_enabled: Arc::new(AtomicBool::new(true)),
                local_enabled: Arc::new(AtomicBool::new(true)),
                lease: ComputerLease::default(),
                backend,
                operation: Arc::new(tokio::sync::Mutex::new(())),
            }),
        }
    }

    pub fn scoped_server_enabled(&self, enabled: bool) -> Self {
        Self {
            inner: Arc::new(ComputerUseInner {
                server_enabled: Arc::new(AtomicBool::new(enabled)),
                local_enabled: self.inner.local_enabled.clone(),
                lease: self.inner.lease.clone(),
                backend: self.inner.backend.clone(),
                operation: self.inner.operation.clone(),
            }),
        }
    }

    pub fn set_local_enabled(&self, enabled: bool) {
        self.inner.local_enabled.store(enabled, Ordering::SeqCst);
    }

    pub fn enabled(&self) -> bool {
        self.inner.server_enabled.load(Ordering::SeqCst)
            && self.inner.local_enabled.load(Ordering::SeqCst)
    }

    pub fn release_owner(&self, owner: &str) -> bool {
        self.inner.lease.release(owner)
    }

    async fn backend_call<T>(
        &self,
        f: impl FnOnce(Arc<dyn DesktopBackend>) -> Result<T, String> + Send + 'static,
    ) -> Result<T, ComputerError>
    where
        T: Send + 'static,
    {
        let backend = self.inner.backend.clone();
        let _operation = self.inner.operation.lock().await;
        tokio::task::spawn_blocking(move || f(backend))
            .await
            .map_err(|e| {
                ComputerError::internal(format!("desktop operation failed to complete: {e}"))
            })?
            .map_err(ComputerError::unavailable)
    }

    async fn leased_backend_call<T>(
        &self,
        owner: &str,
        f: impl FnOnce(Arc<dyn DesktopBackend>) -> Result<T, String> + Send + 'static,
    ) -> Result<T, ComputerError>
    where
        T: Send + 'static,
    {
        let mut operation = Box::pin(self.backend_call(f));
        loop {
            tokio::select! {
                result = &mut operation => {
                    self.inner.lease.touch(owner);
                    if result
                        .as_ref()
                        .is_err_and(|error| error.kind == ComputerErrorKind::Unavailable)
                    {
                        self.inner.lease.release(owner);
                    }
                    return result;
                }
                _ = tokio::time::sleep(std::time::Duration::from_secs(30)) => {
                    self.inner.lease.touch(owner);
                }
            }
        }
    }

    pub async fn status(&self, owner: &str) -> serde_json::Value {
        let enabled = self.enabled();
        let (claimed, owned_by_you, held_seconds) = self.inner.lease.info_for(owner);
        let monitors = if enabled {
            self.backend_call(|backend| backend.monitors()).await.ok()
        } else {
            Some(Vec::new())
        };
        serde_json::json!({
            "enabled": enabled,
            "server_enabled": self.inner.server_enabled.load(Ordering::SeqCst),
            "local_enabled": self.inner.local_enabled.load(Ordering::SeqCst),
            "available": monitors.as_ref().is_some_and(|m| !m.is_empty()),
            "claimed": claimed,
            "owned_by_you": owned_by_you,
            "held_seconds": held_seconds,
            "monitors": monitors.unwrap_or_default(),
            "platform": std::env::consts::OS,
        })
    }

    async fn claim(&self, owner: &str) -> Result<(), ComputerError> {
        if !self.enabled() {
            return Err(ComputerError::disabled());
        }
        self.inner
            .lease
            .claim(owner)
            .map_err(|_| ComputerError::busy())
    }

    pub async fn capture(
        &self,
        owner: &str,
        monitor_id: Option<u32>,
        max_width: u32,
        max_height: u32,
        format: String,
    ) -> Result<Capture, ComputerError> {
        if !(64..=3840).contains(&max_width) || !(64..=3840).contains(&max_height) {
            return Err(ComputerError::bad_request(
                "screenshot dimensions must be between 64 and 3840 pixels",
            ));
        }
        if !matches!(format.as_str(), "jpeg" | "png") {
            return Err(ComputerError::bad_request(
                "screenshot format must be jpeg or png",
            ));
        }
        self.claim(owner).await?;
        self.leased_backend_call(owner, move |backend| {
            backend.capture(monitor_id, max_width, max_height, &format)
        })
        .await
    }

    pub async fn windows(&self, owner: &str) -> Result<Vec<types::WindowInfo>, ComputerError> {
        self.claim(owner).await?;
        self.leased_backend_call(owner, |backend| backend.windows())
            .await
    }

    pub async fn input(
        &self,
        owner: &str,
        action: InputAction,
    ) -> Result<serde_json::Value, ComputerError> {
        input::validate_action(&action).map_err(ComputerError::bad_request)?;
        self.claim(owner).await?;
        self.leased_backend_call(owner, move |backend| backend.input(action))
            .await
    }

    pub fn release(&self, owner: &str) -> serde_json::Value {
        serde_json::json!({"released": self.release_owner(owner)})
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Mutex;

    struct FakeDesktop {
        inputs: Mutex<Vec<InputAction>>,
    }

    impl FakeDesktop {
        fn new() -> Self {
            Self {
                inputs: Mutex::new(Vec::new()),
            }
        }
    }

    impl DesktopBackend for FakeDesktop {
        fn monitors(&self) -> Result<Vec<types::MonitorInfo>, String> {
            Ok(vec![types::MonitorInfo {
                id: 1,
                name: "test".into(),
                x: 0,
                y: 0,
                width: 1920,
                height: 1080,
                scale_factor: 1.0,
                primary: true,
            }])
        }

        fn windows(&self) -> Result<Vec<types::WindowInfo>, String> {
            Ok(Vec::new())
        }

        fn capture(&self, _: Option<u32>, _: u32, _: u32, _: &str) -> Result<Capture, String> {
            Err("unused".into())
        }

        fn input(&self, action: InputAction) -> Result<serde_json::Value, String> {
            self.inputs.lock().unwrap().push(action);
            Ok(serde_json::json!({"ok": true}))
        }
    }

    #[tokio::test]
    async fn input_claims_once_and_releases_for_another_owner() {
        let backend = Arc::new(FakeDesktop::new());
        let computer = ComputerUse::with_backend(backend.clone());
        computer
            .input("one", InputAction::Move { x: 1, y: 2 })
            .await
            .unwrap();
        let busy = computer
            .input("two", InputAction::Move { x: 1, y: 2 })
            .await
            .unwrap_err();
        assert_eq!(busy.kind, ComputerErrorKind::Busy);
        assert!(computer.release_owner("one"));
        computer
            .input("two", InputAction::Move { x: 1, y: 2 })
            .await
            .unwrap();
        assert_eq!(backend.inputs.lock().unwrap().len(), 2);
    }

    #[tokio::test]
    async fn disabled_computer_rejects_control_but_status_still_reports() {
        let backend = Arc::new(FakeDesktop::new());
        let computer = ComputerUse::with_backend(backend).scoped_server_enabled(false);
        let status = computer.status("one").await;
        assert_eq!(status["enabled"], false);
        let error = computer
            .input("one", InputAction::Move { x: 1, y: 2 })
            .await
            .unwrap_err();
        assert_eq!(error.kind, ComputerErrorKind::Disabled);
    }

    #[tokio::test]
    async fn unavailable_desktop_does_not_keep_the_lease() {
        struct BrokenDesktop;
        impl DesktopBackend for BrokenDesktop {
            fn monitors(&self) -> Result<Vec<types::MonitorInfo>, String> {
                Ok(Vec::new())
            }
            fn windows(&self) -> Result<Vec<types::WindowInfo>, String> {
                Ok(Vec::new())
            }
            fn capture(&self, _: Option<u32>, _: u32, _: u32, _: &str) -> Result<Capture, String> {
                Err("unused".into())
            }
            fn input(&self, _: InputAction) -> Result<serde_json::Value, String> {
                Err("no desktop".into())
            }
        }
        let computer = ComputerUse::with_backend(Arc::new(BrokenDesktop));
        let error = computer
            .input("one", InputAction::Move { x: 1, y: 2 })
            .await
            .unwrap_err();
        assert_eq!(error.kind, ComputerErrorKind::Unavailable);
        let error = computer
            .input("two", InputAction::Move { x: 1, y: 2 })
            .await
            .unwrap_err();
        assert_eq!(error.kind, ComputerErrorKind::Unavailable);
    }

    #[tokio::test]
    async fn invalid_input_does_not_claim_the_desktop() {
        let backend = Arc::new(FakeDesktop::new());
        let computer = ComputerUse::with_backend(backend);
        assert!(computer
            .input("one", InputAction::Key { keys: vec![] })
            .await
            .is_err());
        computer
            .input("two", InputAction::Move { x: 1, y: 2 })
            .await
            .unwrap();
    }

    #[tokio::test]
    async fn invalid_screenshot_does_not_claim_the_desktop() {
        let backend = Arc::new(FakeDesktop::new());
        let computer = ComputerUse::with_backend(backend);
        assert!(computer
            .capture("one", None, 1, 100, "jpeg".into())
            .await
            .is_err());
        computer
            .input("two", InputAction::Move { x: 1, y: 2 })
            .await
            .unwrap();
    }

    #[tokio::test]
    async fn scoped_server_settings_share_ownership_and_local_opt_out() {
        let backend = Arc::new(FakeDesktop::new());
        let base = ComputerUse::with_backend(backend);
        let enabled = base.scoped_server_enabled(true);
        let disabled = base.scoped_server_enabled(false);
        enabled
            .input("one", InputAction::Move { x: 1, y: 2 })
            .await
            .unwrap();
        let other_enabled = base.scoped_server_enabled(true);
        let busy = other_enabled
            .input("two", InputAction::Move { x: 1, y: 2 })
            .await
            .unwrap_err();
        assert_eq!(busy.kind, ComputerErrorKind::Busy);
        assert!(base.release_owner("one"));
        let error = disabled
            .input("two", InputAction::Move { x: 1, y: 2 })
            .await
            .unwrap_err();
        assert_eq!(error.kind, ComputerErrorKind::Disabled);
        base.set_local_enabled(false);
        let error = enabled
            .input("two", InputAction::Move { x: 1, y: 2 })
            .await
            .unwrap_err();
        assert_eq!(error.kind, ComputerErrorKind::Disabled);
    }

    #[tokio::test]
    async fn local_opt_out_wins_over_the_server_setting() {
        let backend = Arc::new(FakeDesktop::new());
        let computer = ComputerUse::with_backend(backend);
        computer.set_local_enabled(false);
        let error = computer
            .input("one", InputAction::Move { x: 1, y: 2 })
            .await
            .unwrap_err();
        assert_eq!(error.kind, ComputerErrorKind::Disabled);
        let status = computer.status("one").await;
        assert_eq!(status["enabled"], false);
        assert_eq!(status["server_enabled"], true);
        assert_eq!(status["local_enabled"], false);
    }
}
