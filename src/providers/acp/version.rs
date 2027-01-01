//! Version detection and update checks for ACP providers.

use once_cell::sync::Lazy;
use serde::Deserialize;

use super::provider::AcpProvider;
use super::spec::AgentKind;
use crate::providers::version::{fetch_latest_version, parse_version_output, ProviderVersion};

fn execution_cache_key(provider: &AcpProvider) -> String {
    use sha2::Digest;
    let raw = serde_json::to_string(&(&provider.bin, &provider.launch_args, &provider.env))
        .unwrap_or_else(|_| provider.bin.clone());
    hex::encode(sha2::Sha256::digest(raw.as_bytes()))
}

/// Platform release document for the Antigravity CLI. Each file's
/// `version` field is the latest published build for that OS and arch.
pub(crate) fn antigravity_manifest_url(os: &str, arch: &str) -> String {
    let platform = match (os, arch) {
        ("macos", "aarch64") => "darwin_arm64",
        ("macos", _) => "darwin_amd64",
        ("windows", "aarch64") => "windows_arm64",
        ("windows", _) => "windows_amd64",
        ("android", "aarch64") => "android_arm64",
        ("android", _) => "android_amd64",
        (_, "aarch64") => "linux_arm64",
        _ => "linux_amd64",
    };
    format!(
        "https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests/{platform}.json"
    )
}

/// `--version` results keyed by command, so revisiting Settings does not
/// spawn a process every time.
static INSTALLED_CACHE: Lazy<mini_moka::sync::Cache<String, String>> = Lazy::new(|| {
    mini_moka::sync::Cache::builder()
        .max_capacity(64)
        .time_to_live(std::time::Duration::from_secs(60))
        .build()
});

impl AcpProvider {
    /// Report the installed binary version and the latest published
    /// version. Both are best effort: a missing binary or an unreachable
    /// manifest leaves the field empty rather than failing.
    pub async fn check_version(&self) -> ProviderVersion {
        if self.kind == AgentKind::Grok {
            // Grok has no published manifest; `grok update --check --json`
            // reports the latest release for the configured channel.
            let (installed, latest) =
                tokio::join!(self.installed_version(), self.grok_latest_version());
            return ProviderVersion { installed, latest };
        }
        if self.kind == AgentKind::Antigravity {
            let url = antigravity_manifest_url(std::env::consts::OS, std::env::consts::ARCH);
            return self.check_version_at(Some(&url)).await;
        }
        self.check_version_at(self.kind.version_manifest_url())
            .await
    }

    async fn grok_latest_version(&self) -> Option<String> {
        let output = tokio::time::timeout(
            std::time::Duration::from_secs(10),
            crate::shell_path::provider_command(&self.bin)
                .args(["update", "--check", "--json"])
                .envs(self.env.iter().cloned())
                .kill_on_drop(true)
                .output(),
        )
        .await
        .ok()?
        .ok()?;
        if !output.status.success() {
            return None;
        }

        #[derive(Deserialize)]
        struct UpdateCheck {
            #[serde(default, rename = "latestVersion")]
            latest_version: Option<String>,
        }

        serde_json::from_slice::<UpdateCheck>(&output.stdout)
            .ok()
            .and_then(|u| u.latest_version)
            .filter(|v| !v.is_empty())
    }

    /// Same as [`check_version`] but against an explicit manifest URL, so
    /// tests can point the check at a local server.
    async fn check_version_at(&self, manifest_url: Option<&str>) -> ProviderVersion {
        let (installed, latest) = match manifest_url {
            Some(url) => {
                tokio::join!(self.installed_version(), fetch_latest_version(url))
            }
            None => (self.installed_version().await, None),
        };
        ProviderVersion { installed, latest }
    }

    async fn installed_version(&self) -> Option<String> {
        let cache_key = execution_cache_key(self);
        if let Some(cached) = INSTALLED_CACHE.get(&cache_key) {
            return Some(cached);
        }

        // ExecutableFileBusy can fire when exec'ing a binary that was written
        // moments ago (installer mid-copy, tests); retry briefly.
        let mut output = None;
        for attempt in 0..5 {
            match tokio::time::timeout(
                std::time::Duration::from_secs(10),
                crate::shell_path::provider_command(&self.bin)
                    .arg("--version")
                    .envs(self.env.iter().cloned())
                    .kill_on_drop(true)
                    .output(),
            )
            .await
            {
                Ok(Ok(out)) => {
                    output = Some(out);
                    break;
                }
                Ok(Err(e))
                    if e.kind() == std::io::ErrorKind::ExecutableFileBusy && attempt + 1 < 5 =>
                {
                    tokio::time::sleep(std::time::Duration::from_millis(50)).await;
                }
                _ => return None,
            }
        }

        let output = output?;
        if !output.status.success() {
            return None;
        }
        // Some CLIs print their version to stderr; try stdout first.
        let stdout = String::from_utf8_lossy(&output.stdout);
        let text = if stdout.trim().is_empty() {
            String::from_utf8_lossy(&output.stderr)
        } else {
            stdout
        };
        let version = parse_version_output(&text);
        if let Some(ref v) = version {
            INSTALLED_CACHE.insert(cache_key, v.clone());
        }
        version
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::providers::acp::AgentKind;
    use std::fs;
    use std::future::IntoFuture;
    #[cfg(unix)]
    use std::os::unix::fs::PermissionsExt;

    fn fake_cli(version_line: &str) -> (tempfile::TempDir, String) {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("fake-cli");
        fs::write(&path, format!("#!/bin/sh\necho '{version_line}'\n")).unwrap();
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            fs::set_permissions(&path, std::fs::Permissions::from_mode(0o755)).unwrap();
        }
        (dir, path.to_string_lossy().to_string())
    }

    async fn manifest_server(version: &str) -> String {
        // A unique path per server keeps fetch_latest_version's URL-keyed
        // cache honest: without it a freed port reassigned to the next
        // test's server would reuse the same URL and return a stale
        // version.
        static NEXT: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);
        let unique = NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        let body = serde_json::json!({"version": version, "platforms": {}});
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let port = listener.local_addr().unwrap().port();
        let path = format!("/manifest-{unique}.json");
        let app = axum::Router::new().route(
            &path,
            axum::routing::get(move || {
                let body = body.clone();
                async move { axum::Json(body) }
            }),
        );
        tokio::spawn(axum::serve(listener, app).into_future());
        format!("http://127.0.0.1:{port}{path}")
    }

    #[test]
    fn antigravity_manifest_url_follows_the_host_platform() {
        assert!(
            antigravity_manifest_url("linux", "x86_64").ends_with("/manifests/linux_amd64.json")
        );
        assert!(
            antigravity_manifest_url("linux", "aarch64").ends_with("/manifests/linux_arm64.json")
        );
        assert!(
            antigravity_manifest_url("macos", "aarch64").ends_with("/manifests/darwin_arm64.json")
        );
        assert!(
            antigravity_manifest_url("macos", "x86_64").ends_with("/manifests/darwin_amd64.json")
        );
        assert!(antigravity_manifest_url("windows", "x86_64")
            .ends_with("/manifests/windows_amd64.json"));
        assert!(antigravity_manifest_url("windows", "aarch64")
            .ends_with("/manifests/windows_arm64.json"));
        assert!(antigravity_manifest_url("android", "aarch64")
            .ends_with("/manifests/android_arm64.json"));
    }

    #[cfg(unix)]
    #[tokio::test]
    async fn check_version_reports_installed_and_update() {
        let (_dir, bin) = fake_cli("devin 1.0.0 (abc)");
        let provider = AcpProvider::new(AgentKind::Devin, bin);
        let url = manifest_server("1.2.3").await;

        let info = provider.check_version_at(Some(&url)).await;
        assert_eq!(info.installed.as_deref(), Some("1.0.0"));
        assert_eq!(info.latest.as_deref(), Some("1.2.3"));
        assert!(info.update_available());
    }

    #[cfg(unix)]
    #[tokio::test]
    async fn check_version_reports_up_to_date() {
        let (_dir, bin) = fake_cli("devin 3000.6.14 (abc)");
        let provider = AcpProvider::new(AgentKind::Devin, bin);
        let url = manifest_server("3000.6.14").await;

        let info = provider.check_version_at(Some(&url)).await;
        assert_eq!(info.installed.as_deref(), Some("3000.6.14"));
        assert!(!info.update_available());
    }

    #[cfg(unix)]
    #[tokio::test]
    async fn check_version_parses_opencode_version_output() {
        let (_dir, bin) = fake_cli("1.18.27");
        let provider = AcpProvider::new(AgentKind::Opencode, bin);
        let url = manifest_server("1.19.0").await;

        let info = provider.check_version_at(Some(&url)).await;
        assert_eq!(info.installed.as_deref(), Some("1.18.27"));
        assert_eq!(info.latest.as_deref(), Some("1.19.0"));
        assert!(info.update_available());
    }

    #[cfg(unix)]
    #[tokio::test]
    async fn check_version_retries_through_busy_binary() {
        let (_dir, bin) = fake_cli("devin 1.0.0 (abc)");

        // Keep the fake binary open for write so the first exec attempt
        // returns ExecutableFileBusy; release it before the next retry.
        let lock = fs::OpenOptions::new().write(true).open(&bin).unwrap();
        tokio::spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(10)).await;
            drop(lock);
        });

        let provider = AcpProvider::new(AgentKind::Devin, bin);
        let info = provider.check_version_at(None).await;
        assert_eq!(info.installed.as_deref(), Some("1.0.0"));
    }

    #[cfg(unix)]
    #[tokio::test]
    async fn grok_check_version_reads_update_check_json() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("fake-grok");
        fs::write(
            &path,
            "#!/bin/sh\nif [ \"$1\" = update ]; then\n echo '{\"currentVersion\":\"1.0.0\",\"latestVersion\":\"9.9.9\",\"updateAvailable\":true}'\nelse\n echo 'grok 1.0.0 (abc)'\nfi\n",
        )
        .unwrap();
        fs::set_permissions(&path, std::fs::Permissions::from_mode(0o755)).unwrap();

        let provider = AcpProvider::new(AgentKind::Grok, path.to_string_lossy().to_string());
        let info = provider.check_version().await;
        assert_eq!(info.installed.as_deref(), Some("1.0.0"));
        assert_eq!(info.latest.as_deref(), Some("9.9.9"));
        assert!(info.update_available());
    }

    #[cfg(unix)]
    #[tokio::test]
    async fn grok_check_version_tolerates_update_check_failure() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("fake-grok");
        fs::write(
            &path,
            "#!/bin/sh\nif [ \"$1\" = update ]; then\n exit 1\nelse\n echo 'grok 1.0.0 (abc)'\nfi\n",
        )
        .unwrap();
        fs::set_permissions(&path, std::fs::Permissions::from_mode(0o755)).unwrap();

        let provider = AcpProvider::new(AgentKind::Grok, path.to_string_lossy().to_string());
        let info = provider.check_version().await;
        assert_eq!(info.installed.as_deref(), Some("1.0.0"));
        assert_eq!(info.latest, None);
    }

    #[tokio::test]
    async fn missing_binary_reports_no_installed_version() {
        let provider = AcpProvider::new(AgentKind::Devin, "/nonexistent/devin-cli".into());
        let url = manifest_server("9.9.9").await;

        let info = provider.check_version_at(Some(&url)).await;
        assert_eq!(info.installed, None);
        assert_eq!(info.latest.as_deref(), Some("9.9.9"));
        assert!(!info.update_available());
    }
}
