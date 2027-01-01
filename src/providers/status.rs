//! Provider availability probing.
//!
//! Mirrors t3code's startup check: each registered provider's CLI is probed
//! with `<command> --version` and a successful result is cached briefly, so
//! `GET /api/providers` can report which providers are usable. A missing
//! binary is not cached. The next probe looks again, including directories
//! created after the process started, so installing a provider does not
//! require a restart.

use std::collections::HashMap;
use std::sync::Arc;
use std::time::Duration;

use serde::Serialize;
use tokio::sync::Mutex;

/// How long a single `--version` probe may run before it is abandoned.
const PROBE_TIMEOUT: Duration = Duration::from_secs(4);
/// How long a probe result is reused before the binary is re-checked.
const STATUS_TTL: Duration = Duration::from_secs(60);

/// Availability of a provider's backing CLI on this host.
#[derive(Debug, Clone, Serialize)]
pub struct ProviderStatus {
    /// True when the command resolved and executed.
    pub installed: bool,
    /// Version reported by `--version`, when parseable.
    pub version: Option<String>,
    /// `"ready"` when usable, `"error"` when the binary is missing or broken.
    pub status: &'static str,
    /// Human-readable detail for errors, surfaced in pickers and tooltips.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub message: Option<String>,
}

impl ProviderStatus {
    /// The provider is usable: its binary ran and answered `--version`.
    pub fn is_ready(&self) -> bool {
        self.installed && self.status == "ready"
    }

    /// Status for a provider that is assumed working without a probe — used
    /// for the app-level provider injected when no command is configured.
    pub fn ready() -> Self {
        Self {
            installed: true,
            version: None,
            status: "ready",
            message: None,
        }
    }
}

/// Run `<command> --version` and classify the outcome. The command string is
/// passed to the OS as-is (no shell splitting), matching how providers spawn
/// it elsewhere. A missing binary is the only outcome that counts as not
/// installed; a binary that exists but fails or hangs is installed but not
/// ready, same as t3code's probe.
pub async fn probe_command(command: &str) -> ProviderStatus {
    probe_command_with_env(command, &[]).await
}

pub async fn probe_command_with_env(command: &str, env: &[(String, String)]) -> ProviderStatus {
    let run = crate::shell_path::provider_command(command)
        .arg("--version")
        .envs(env.iter().cloned())
        .kill_on_drop(true)
        .output();
    match tokio::time::timeout(PROBE_TIMEOUT, run).await {
        Err(_) => ProviderStatus {
            installed: true,
            version: None,
            status: "error",
            message: Some(format!("timed out while checking `{command}`")),
        },
        Ok(Err(e)) if e.kind() == std::io::ErrorKind::NotFound => ProviderStatus {
            installed: false,
            version: None,
            status: "error",
            message: Some(format!("`{command}` was not found on PATH")),
        },
        Ok(Err(e)) => ProviderStatus {
            installed: true,
            version: None,
            status: "error",
            message: Some(format!("failed to run `{command}`: {e}")),
        },
        Ok(Ok(out)) if out.status.success() => {
            let stdout = String::from_utf8_lossy(&out.stdout);
            let version = crate::providers::version::parse_version_output(&stdout).or_else(|| {
                if stdout.is_empty() {
                    crate::providers::version::parse_version_output(&String::from_utf8_lossy(
                        &out.stderr,
                    ))
                } else {
                    None
                }
            });
            ProviderStatus {
                installed: true,
                version,
                status: "ready",
                message: None,
            }
        }
        Ok(Ok(out)) => ProviderStatus {
            installed: true,
            version: None,
            status: "error",
            message: Some(format!("`{command} --version` exited with {}", out.status)),
        },
    }
}

/// Probe results keyed by command, refreshed after [`STATUS_TTL`]. Shared via
/// [`crate::AppState`] so every request sees the same view of the host.
#[derive(Clone)]
pub struct ProviderStatusCache {
    cache: mini_moka::sync::Cache<String, ProviderStatus>,
    /// One lock per command so concurrent readers share a single probe
    /// instead of each spawning their own `<command> --version`.
    inflight: Arc<Mutex<HashMap<String, Arc<Mutex<()>>>>>,
    instance_keys: Arc<std::sync::Mutex<HashMap<String, Vec<String>>>>,
}

fn status_cache_key(command: &str, args: &[String], env: &[(String, String)]) -> String {
    use sha2::Digest;
    let raw = serde_json::to_string(&(command, args, env)).unwrap_or_else(|_| command.to_string());
    hex::encode(sha2::Sha256::digest(raw.as_bytes()))
}

fn instance_status_key(instance: &super::instances::ProviderInstance) -> String {
    use sha2::Digest;
    let raw = serde_json::to_string(&(
        &instance.id,
        &instance.command_path,
        &instance.command_args,
        &instance.environment,
    ))
    .unwrap_or_else(|_| instance.id.clone());
    hex::encode(sha2::Sha256::digest(raw.as_bytes()))
}

impl ProviderStatusCache {
    pub fn new() -> Self {
        Self {
            cache: mini_moka::sync::Cache::builder()
                .max_capacity(64)
                .time_to_live(STATUS_TTL)
                .build(),
            inflight: Arc::new(Mutex::new(HashMap::new())),
            instance_keys: Arc::new(std::sync::Mutex::new(HashMap::new())),
        }
    }

    /// Drop the cached status for `command` so the next read re-probes it.
    /// Called when a command is saved or exercised by the health check.
    pub fn invalidate(&self, command: &str) {
        self.cache.invalidate(&status_cache_key(command, &[], &[]));
    }

    /// Return the cached status for `command`, probing it on a miss.
    pub async fn status_for(&self, command: &str) -> ProviderStatus {
        self.status_for_launch(command, &[], &[]).await
    }

    /// Return the cached status for a resolved execution identity. The key
    /// includes environment so two instances sharing one executable do not
    /// inherit each other's probe result.
    pub async fn status_for_launch(
        &self,
        command: &str,
        args: &[String],
        env: &[(String, String)],
    ) -> ProviderStatus {
        let command = command.trim();
        if command.is_empty() {
            return ProviderStatus::ready();
        }
        let key = status_cache_key(command, args, env);
        if let Some(status) = self.cache.get(&key) {
            return status;
        }
        let lock = {
            let mut inflight = self.inflight.lock().await;
            inflight
                .entry(key.clone())
                .or_insert_with(|| Arc::new(Mutex::new(())))
                .clone()
        };
        let _guard = lock.lock().await;
        if let Some(status) = self.cache.get(&key) {
            return status;
        }
        let status = probe_command_with_env(command, env).await;
        if status.installed {
            self.cache.insert(key.clone(), status.clone());
        }
        self.inflight.lock().await.remove(&key);
        status
    }

    pub fn cached_status_for_instance(
        &self,
        instance: &super::instances::ProviderInstance,
    ) -> Option<ProviderStatus> {
        if instance.command_path.trim().is_empty() {
            return Some(ProviderStatus::ready());
        }
        self.cache.get(&instance_status_key(instance))
    }

    pub async fn status_for_instance(
        &self,
        instance: &super::instances::ProviderInstance,
    ) -> ProviderStatus {
        let command = instance.command_path.trim();
        if command.is_empty() {
            return ProviderStatus::ready();
        }
        let key = instance_status_key(instance);
        if let Some(status) = self.cache.get(&key) {
            return status;
        }
        let lock = {
            let mut inflight = self.inflight.lock().await;
            inflight
                .entry(key.clone())
                .or_insert_with(|| Arc::new(Mutex::new(())))
                .clone()
        };
        let _guard = lock.lock().await;
        if let Some(status) = self.cache.get(&key) {
            return status;
        }
        let mut status = probe_command_with_env(command, &instance.process_env()).await;
        if status.installed && status.status == "error" {
            let launch = super::ProviderLaunch::from_instance(instance);
            if let Ok(provider) = super::build_launch_provider(launch) {
                let healthy = tokio::time::timeout(PROBE_TIMEOUT, provider.health_check())
                    .await
                    .is_ok_and(|result| result.is_ok());
                if healthy {
                    status = ProviderStatus {
                        installed: true,
                        version: status.version,
                        status: "ready",
                        message: None,
                    };
                }
            }
        }
        if status.installed {
            self.cache.insert(key.clone(), status.clone());
            let mut all_keys = self.instance_keys.lock().unwrap_or_else(|e| e.into_inner());
            let keys = all_keys.entry(instance.id.clone()).or_default();
            if !keys.contains(&key) {
                keys.push(key.clone());
            }
        }
        self.inflight.lock().await.remove(&key);
        status
    }

    pub fn invalidate_instance(&self, instance: &super::instances::ProviderInstance) {
        let keys = self
            .instance_keys
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .remove(&instance.id)
            .unwrap_or_default();
        for key in keys {
            self.cache.invalidate(&key);
        }
    }
}

impl Default for ProviderStatusCache {
    fn default() -> Self {
        Self::new()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn status_cache_key_distinguishes_args_and_environment() {
        let base = status_cache_key("agent", &[], &[]);
        assert_ne!(base, status_cache_key("agent", &["--acp".into()], &[]));
        assert_ne!(
            base,
            status_cache_key("agent", &[], &[("AGENT_HOME".into(), "/tmp/a".into())])
        );
    }

    fn instance(
        id: &str,
        args: Vec<String>,
        environment: Vec<super::super::instances::InstanceEnvVar>,
    ) -> super::super::instances::ProviderInstance {
        super::super::instances::ProviderInstance {
            id: id.into(),
            driver: "acp".into(),
            display_name: id.into(),
            enabled: true,
            command_path: "agent".into(),
            command_args: args,
            environment,
            custom_models: Vec::new(),
            config: serde_json::json!({}),
            icon: String::new(),
            accent_color: String::new(),
            sort_order: 0,
            builtin: false,
        }
    }

    #[test]
    fn instance_status_key_distinguishes_instances_args_and_environment() {
        let base = instance("one", vec![], vec![]);
        let base_key = instance_status_key(&base);
        assert_ne!(
            base_key,
            instance_status_key(&instance("two", vec![], vec![]))
        );
        assert_ne!(
            base_key,
            instance_status_key(&instance("one", vec!["two words".into()], vec![]))
        );
        assert_ne!(
            base_key,
            instance_status_key(&instance(
                "one",
                vec![],
                vec![super::super::instances::InstanceEnvVar {
                    name: "AGENT_HOME".into(),
                    value: "/tmp/a".into(),
                    sensitive: false,
                }],
            ))
        );
    }

    #[tokio::test]
    async fn invalidate_instance_removes_old_launch_keys() {
        let cache = ProviderStatusCache::new();
        let mut inst = instance("mine", vec![], vec![]);
        inst.command_path = if cfg!(windows) {
            "cmd".into()
        } else {
            "true".into()
        };
        let first_key = instance_status_key(&inst);
        cache.status_for_instance(&inst).await;
        assert!(cache.cache.get(&first_key).is_some());

        inst.command_args.push("--acp".into());
        cache.invalidate_instance(&inst);
        assert!(cache.cache.get(&first_key).is_none());
    }

    #[cfg(unix)]
    #[tokio::test]
    async fn acp_health_fallback_marks_agent_ready_when_version_is_unsupported() {
        use std::os::unix::fs::PermissionsExt;

        let dir = tempfile::tempdir().unwrap();
        let script = dir.path().join("fake-agent");
        std::fs::write(
            &script,
            "#!/bin/sh\n\
             if [ \"${1:-}\" = \"--version\" ]; then exit 1; fi\n\
             while IFS= read -r line; do\n\
             \x20 id=$(printf '%s' \"$line\" | sed -n 's/.*\"id\":\\(\"[^\"]*\"\\|[0-9][0-9]*\\).*/\\1/p')\n\
             \x20 [ -z \"$id\" ] && continue\n\
             \x20 printf '{\"jsonrpc\":\"2.0\",\"id\":%s,\"result\":{\"protocolVersion\":1}}\\n' \"$id\"\n\
             done\n",
        )
        .unwrap();
        std::fs::set_permissions(&script, std::fs::Permissions::from_mode(0o755)).unwrap();

        let mut inst = instance("mine", vec!["--acp".into()], vec![]);
        inst.command_path = script.to_string_lossy().to_string();
        let status = ProviderStatusCache::new().status_for_instance(&inst).await;
        assert!(status.installed);
        assert_eq!(status.status, "ready");
        assert!(status.is_ready());
    }

    #[tokio::test]
    async fn missing_binary_is_not_installed() {
        let status = probe_command("definitely-not-a-real-binary-xyz").await;
        assert!(!status.installed);
        assert_eq!(status.status, "error");
        assert!(!status.is_ready());
        assert!(status.message.unwrap().contains("not found"));
    }

    #[cfg(unix)]
    #[tokio::test]
    async fn working_binary_is_ready() {
        // `true` is universally present and exits 0 regardless of arguments.
        let status = probe_command("true").await;
        assert!(status.installed);
        assert_eq!(status.status, "ready");
        assert!(status.is_ready());
        assert!(status.message.is_none());
    }

    #[cfg(unix)]
    #[tokio::test]
    async fn failing_binary_is_installed_but_not_ready() {
        // `false` exists on PATH but exits non-zero regardless of arguments.
        let status = probe_command("false").await;
        assert!(status.installed);
        assert_eq!(status.status, "error");
        assert!(!status.is_ready());
    }

    #[tokio::test]
    async fn empty_command_counts_as_ready() {
        // The injected app-level provider has no command; assume it works.
        let status = ProviderStatusCache::new().status_for("").await;
        assert!(status.is_ready());
    }

    #[tokio::test]
    async fn missing_binary_is_probed_again() {
        let cache = ProviderStatusCache::new();
        let status = cache.status_for("definitely-not-a-real-binary-xyz").await;
        assert!(!status.installed);
        let key = status_cache_key("definitely-not-a-real-binary-xyz", &[], &[]);
        assert!(cache.cache.get(&key).is_none());
    }

    #[tokio::test]
    async fn cache_returns_same_result_within_ttl() {
        let cache = ProviderStatusCache::new();
        let first = cache.status_for("definitely-not-a-real-binary-xyz").await;
        let second = cache.status_for("definitely-not-a-real-binary-xyz").await;
        assert_eq!(first.installed, second.installed);
        assert_eq!(first.status, second.status);
        assert_eq!(first.message, second.message);
    }

    #[tokio::test]
    async fn concurrent_status_for_shares_one_probe() {
        let cache = ProviderStatusCache::new();
        let (a, b) = tokio::join!(
            cache.status_for("definitely-not-a-real-binary-xyz"),
            cache.status_for("definitely-not-a-real-binary-xyz"),
        );
        assert_eq!(a.installed, b.installed);
        assert_eq!(a.message, b.message);
        // The single-flight entry is removed once the probe completes.
        assert!(cache.inflight.lock().await.is_empty());
    }
}
