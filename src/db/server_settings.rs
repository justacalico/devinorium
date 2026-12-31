//! Instance-level server settings.
//!
//! A single key/value table backs owner-managed options that must persist
//! across restarts. Values are stored as text and parsed by callers.

const TAILSCALE_SERVE_KEY: &str = "tailscale_serve";
const TAILSCALE_SERVE_PORT_KEY: &str = "tailscale_serve_port";
const LOCAL_WEBUI_ENABLED_KEY: &str = "local_webui_enabled";
const LOCAL_WEBUI_PORT_KEY: &str = "local_webui_port";
const WORKTREE_CLEANUP_KEY: &str = "worktree_cleanup_settings";
const AUTO_UPDATE_ENABLED_KEY: &str = "auto_update_enabled";

/// Owner-configured automatic worktree cleanup policy.
#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(default)]
pub struct WorktreeCleanupSettings {
    pub merge_enabled: bool,
    pub merge_grace_days: u32,
    pub idle_enabled: bool,
    pub idle_days: u32,
    pub disk_enabled: bool,
    pub disk_threshold_percent: u8,
    pub disk_target_percent: u8,
}

impl Default for WorktreeCleanupSettings {
    fn default() -> Self {
        Self {
            merge_enabled: true,
            merge_grace_days: 1,
            idle_enabled: true,
            idle_days: 10,
            disk_enabled: true,
            disk_threshold_percent: 90,
            disk_target_percent: 80,
        }
    }
}

impl WorktreeCleanupSettings {
    pub fn validate(&self) -> Result<(), String> {
        if self.merge_grace_days > 30 {
            return Err("merge grace period must be between 0 and 30 days".into());
        }
        if !(1..=365).contains(&self.idle_days) {
            return Err("idle period must be between 1 and 365 days".into());
        }
        if !(50..=99).contains(&self.disk_threshold_percent) {
            return Err("disk threshold must be between 50 and 99 percent".into());
        }
        if !(1..=99).contains(&self.disk_target_percent) {
            return Err("disk target must be between 1 and 99 percent".into());
        }
        if self.disk_target_percent >= self.disk_threshold_percent {
            return Err("disk target must be below the disk threshold".into());
        }
        Ok(())
    }
}

async fn upsert_setting<'e>(
    executor: impl sqlx::SqliteExecutor<'e>,
    key: &str,
    value: &str,
) -> anyhow::Result<()> {
    sqlx::query("INSERT INTO server_settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value")
        .bind(key)
        .bind(value)
        .execute(executor)
        .await?;
    Ok(())
}

impl super::Db {
    pub async fn get_server_setting(&self, key: &str) -> anyhow::Result<Option<String>> {
        let row: Option<(String,)> =
            sqlx::query_as("SELECT value FROM server_settings WHERE key = ?")
                .bind(key)
                .fetch_optional(self.pool())
                .await?;
        Ok(row.map(|r| r.0))
    }

    pub async fn set_server_setting(&self, key: &str, value: &str) -> anyhow::Result<()> {
        upsert_setting(self.pool(), key, value).await?;
        Ok(())
    }

    pub async fn get_auto_update_enabled(&self) -> anyhow::Result<bool> {
        Ok(
            match self.get_server_setting(AUTO_UPDATE_ENABLED_KEY).await? {
                Some(value) => value != "0",
                None => true,
            },
        )
    }

    pub async fn set_auto_update_enabled(&self, enabled: bool) -> anyhow::Result<()> {
        self.set_server_setting(AUTO_UPDATE_ENABLED_KEY, if enabled { "1" } else { "0" })
            .await
    }

    pub async fn get_worktree_cleanup_settings(&self) -> anyhow::Result<WorktreeCleanupSettings> {
        let raw = self.get_server_setting(WORKTREE_CLEANUP_KEY).await?;
        match raw {
            Some(raw) => Ok(serde_json::from_str(&raw).unwrap_or_default()),
            None => Ok(WorktreeCleanupSettings::default()),
        }
    }

    pub async fn set_worktree_cleanup_settings(
        &self,
        settings: WorktreeCleanupSettings,
    ) -> anyhow::Result<()> {
        let raw = serde_json::to_string(&settings)?;
        self.set_server_setting(WORKTREE_CLEANUP_KEY, &raw).await
    }

    pub async fn get_machine_sharing_enabled(&self) -> anyhow::Result<bool> {
        Ok(self
            .get_server_setting("machine_sharing_enabled")
            .await?
            .is_some_and(|v| v == "1"))
    }

    pub async fn set_machine_sharing_enabled(&self, enabled: bool) -> anyhow::Result<()> {
        self.set_server_setting("machine_sharing_enabled", if enabled { "1" } else { "0" })
            .await
    }

    pub async fn get_computer_use_enabled(&self) -> anyhow::Result<bool> {
        Ok(self
            .get_server_setting("computer_use_enabled")
            .await?
            .map(|v| v != "0")
            .unwrap_or(true))
    }

    pub async fn set_computer_use_enabled(&self, enabled: bool) -> anyhow::Result<()> {
        self.set_server_setting("computer_use_enabled", if enabled { "1" } else { "0" })
            .await
    }

    /// The persisted Tailscale serve preference: whether the owner wants the
    /// mapping up and which tailnet HTTPS port to request when creating it.
    pub async fn get_tailscale_serve(&self) -> anyhow::Result<(bool, u16)> {
        let enabled = self
            .get_server_setting(TAILSCALE_SERVE_KEY)
            .await?
            .map(|v| v == "1")
            .unwrap_or(false);
        let port = self
            .get_server_setting(TAILSCALE_SERVE_PORT_KEY)
            .await?
            .and_then(|v| v.parse::<u16>().ok())
            .filter(|p| *p > 0)
            .unwrap_or(crate::tailscale::DEFAULT_SERVE_PORT);
        Ok((enabled, port))
    }

    pub async fn get_local_webui(&self) -> anyhow::Result<(bool, u16)> {
        let enabled = self
            .get_server_setting(LOCAL_WEBUI_ENABLED_KEY)
            .await?
            .map(|v| v == "1")
            .unwrap_or(false);
        let port = self
            .get_server_setting(LOCAL_WEBUI_PORT_KEY)
            .await?
            .and_then(|v| v.parse::<u16>().ok())
            .filter(|p| *p > 0)
            .unwrap_or(crate::local_webui::DEFAULT_PORT);
        Ok((enabled, port))
    }

    pub async fn set_local_webui(&self, enabled: bool, port: Option<u16>) -> anyhow::Result<()> {
        let mut tx = self.pool().begin().await?;
        upsert_setting(
            &mut *tx,
            LOCAL_WEBUI_ENABLED_KEY,
            if enabled { "1" } else { "0" },
        )
        .await?;
        if let Some(port) = port {
            upsert_setting(&mut *tx, LOCAL_WEBUI_PORT_KEY, &port.to_string()).await?;
        }
        tx.commit().await?;
        Ok(())
    }

    /// Store the desired serve state; `port` is only written when given so a
    /// disable does not forget the configured port. Both keys land in one
    /// transaction so a crash cannot persist enabled with a stale port.
    pub async fn set_tailscale_serve(
        &self,
        enabled: bool,
        port: Option<u16>,
    ) -> anyhow::Result<()> {
        let mut tx = self.pool().begin().await?;
        upsert_setting(
            &mut *tx,
            TAILSCALE_SERVE_KEY,
            if enabled { "1" } else { "0" },
        )
        .await?;
        if let Some(port) = port {
            upsert_setting(&mut *tx, TAILSCALE_SERVE_PORT_KEY, &port.to_string()).await?;
        }
        tx.commit().await?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    #[tokio::test]
    async fn computer_use_defaults_on_and_roundtrips() {
        let db = crate::db::Db::connect("sqlite::memory:").await.unwrap();
        assert!(db.get_computer_use_enabled().await.unwrap());
        db.set_computer_use_enabled(false).await.unwrap();
        assert!(!db.get_computer_use_enabled().await.unwrap());
        db.set_computer_use_enabled(true).await.unwrap();
        assert!(db.get_computer_use_enabled().await.unwrap());
    }

    #[tokio::test]
    async fn local_webui_settings_default_and_keep_the_port_when_disabled() {
        let db = crate::db::Db::connect("sqlite::memory:").await.unwrap();
        assert_eq!(
            db.get_local_webui().await.unwrap(),
            (false, crate::local_webui::DEFAULT_PORT)
        );

        db.set_local_webui(true, Some(9001)).await.unwrap();
        assert_eq!(db.get_local_webui().await.unwrap(), (true, 9001));

        db.set_local_webui(false, None).await.unwrap();
        assert_eq!(db.get_local_webui().await.unwrap(), (false, 9001));
    }

    #[tokio::test]
    async fn auto_update_defaults_on_and_roundtrips() {
        let db = crate::db::Db::connect("sqlite::memory:").await.unwrap();
        assert!(db.get_auto_update_enabled().await.unwrap());

        db.set_auto_update_enabled(false).await.unwrap();
        assert!(!db.get_auto_update_enabled().await.unwrap());

        db.set_auto_update_enabled(true).await.unwrap();
        assert!(db.get_auto_update_enabled().await.unwrap());
    }

    #[tokio::test]
    async fn worktree_cleanup_settings_default_roundtrip_and_validate() {
        let db = crate::db::Db::connect("sqlite::memory:").await.unwrap();
        let defaults = super::WorktreeCleanupSettings::default();
        assert_eq!(db.get_worktree_cleanup_settings().await.unwrap(), defaults);
        assert!(defaults.validate().is_ok());

        let custom = super::WorktreeCleanupSettings {
            merge_grace_days: 0,
            idle_days: 3,
            disk_threshold_percent: 95,
            disk_target_percent: 75,
            ..defaults
        };
        db.set_worktree_cleanup_settings(custom).await.unwrap();
        assert_eq!(db.get_worktree_cleanup_settings().await.unwrap(), custom);

        assert!(super::WorktreeCleanupSettings {
            merge_grace_days: 31,
            ..defaults
        }
        .validate()
        .is_err());
        assert!(super::WorktreeCleanupSettings {
            disk_target_percent: 95,
            ..custom
        }
        .validate()
        .is_err());
        assert!(super::WorktreeCleanupSettings {
            disk_target_percent: 0,
            ..custom
        }
        .validate()
        .is_err());
        assert!(super::WorktreeCleanupSettings {
            disk_target_percent: 100,
            ..custom
        }
        .validate()
        .is_err());
    }
}
