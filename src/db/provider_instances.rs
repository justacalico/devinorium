//! Provider instance persistence.

use serde::{Deserialize, Serialize};

/// A stored provider instance. `command_args`, `environment`, and `config`
/// are JSON documents owned by the provider registry layer.
#[derive(Debug, Clone, Serialize, Deserialize, sqlx::FromRow)]
pub struct ProviderInstanceRow {
    pub id: String,
    pub driver: String,
    pub display_name: String,
    pub enabled: bool,
    pub command_path: String,
    pub command_args: String,
    pub environment: String,
    pub config: String,
    pub icon: String,
    pub accent_color: String,
    pub sort_order: i64,
    pub builtin: bool,
    pub created_at: String,
    pub updated_at: String,
}

#[derive(Debug, Clone)]
pub struct ProviderInstanceWrite {
    pub id: String,
    pub driver: String,
    pub display_name: String,
    pub enabled: bool,
    pub command_path: String,
    pub command_args: String,
    pub environment: String,
    pub config: String,
    pub icon: String,
    pub accent_color: String,
    pub sort_order: i64,
}

impl super::Db {
    pub async fn list_provider_instances(&self) -> anyhow::Result<Vec<ProviderInstanceRow>> {
        sqlx::query_as::<_, ProviderInstanceRow>(
            "SELECT * FROM provider_instances
             ORDER BY sort_order, display_name COLLATE NOCASE, id",
        )
        .fetch_all(self.pool())
        .await
        .map_err(Into::into)
    }

    pub async fn list_enabled_provider_instances(
        &self,
    ) -> anyhow::Result<Vec<ProviderInstanceRow>> {
        sqlx::query_as::<_, ProviderInstanceRow>(
            "SELECT * FROM provider_instances WHERE enabled = 1
             ORDER BY sort_order, display_name COLLATE NOCASE, id",
        )
        .fetch_all(self.pool())
        .await
        .map_err(Into::into)
    }

    pub async fn get_provider_instance(
        &self,
        id: &str,
    ) -> anyhow::Result<Option<ProviderInstanceRow>> {
        sqlx::query_as::<_, ProviderInstanceRow>("SELECT * FROM provider_instances WHERE id = ?")
            .bind(id)
            .fetch_optional(self.pool())
            .await
            .map_err(Into::into)
    }

    pub async fn provider_instance_name_exists(
        &self,
        display_name: &str,
        except_id: Option<&str>,
    ) -> anyhow::Result<bool> {
        let row: Option<(String,)> = sqlx::query_as(
            "SELECT id FROM provider_instances WHERE display_name = ? COLLATE NOCASE LIMIT 1",
        )
        .bind(display_name)
        .fetch_optional(self.pool())
        .await?;
        Ok(match (row, except_id) {
            (Some((id,)), Some(except)) => id != except,
            (Some(_), None) => true,
            _ => false,
        })
    }

    pub async fn create_provider_instance(
        &self,
        write: &ProviderInstanceWrite,
    ) -> anyhow::Result<ProviderInstanceRow> {
        sqlx::query_as::<_, ProviderInstanceRow>(
            "INSERT INTO provider_instances
             (id, driver, display_name, enabled, command_path, command_args, environment,
              config, icon, accent_color, sort_order, builtin)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0)
             RETURNING *",
        )
        .bind(&write.id)
        .bind(&write.driver)
        .bind(&write.display_name)
        .bind(write.enabled)
        .bind(&write.command_path)
        .bind(&write.command_args)
        .bind(&write.environment)
        .bind(&write.config)
        .bind(&write.icon)
        .bind(&write.accent_color)
        .bind(write.sort_order)
        .fetch_one(self.pool())
        .await
        .map_err(Into::into)
    }

    pub async fn update_provider_instance(
        &self,
        id: &str,
        write: &ProviderInstanceWrite,
    ) -> anyhow::Result<Option<ProviderInstanceRow>> {
        sqlx::query_as::<_, ProviderInstanceRow>(
            "UPDATE provider_instances SET
                driver = ?, display_name = ?, enabled = ?, command_path = ?,
                command_args = ?, environment = ?, config = ?, icon = ?,
                accent_color = ?, sort_order = ?,
                updated_at = strftime('%Y-%m-%dT%H:%M:%fZ','now')
             WHERE id = ?
             RETURNING *",
        )
        .bind(&write.driver)
        .bind(&write.display_name)
        .bind(write.enabled)
        .bind(&write.command_path)
        .bind(&write.command_args)
        .bind(&write.environment)
        .bind(&write.config)
        .bind(&write.icon)
        .bind(&write.accent_color)
        .bind(write.sort_order)
        .bind(id)
        .fetch_optional(self.pool())
        .await
        .map_err(Into::into)
    }

    pub async fn set_provider_instance_command(
        &self,
        id: &str,
        command_path: &str,
    ) -> anyhow::Result<bool> {
        let result = sqlx::query(
            "UPDATE provider_instances
             SET command_path = ?, updated_at = strftime('%Y-%m-%dT%H:%M:%fZ','now')
             WHERE id = ?",
        )
        .bind(command_path)
        .bind(id)
        .execute(self.pool())
        .await?;
        Ok(result.rows_affected() > 0)
    }

    pub async fn delete_provider_instance(&self, id: &str) -> anyhow::Result<bool> {
        let result = sqlx::query("DELETE FROM provider_instances WHERE id = ?")
            .bind(id)
            .execute(self.pool())
            .await?;
        Ok(result.rows_affected() > 0)
    }
}

/// Copy legacy per-user command overrides into the seeded server-wide
/// instances exactly once. Every override is also copied into each row's
/// `legacyCommandOverrides` config array, including values from users that
/// lost the deterministic first-owner conflict resolution, so hand-edited
/// databases do not silently lose data.
pub(crate) async fn migrate_legacy_provider_commands(db: &super::Db) -> anyhow::Result<()> {
    const DONE_KEY: &str = "provider_instances_legacy_migration";
    if db.get_server_setting(DONE_KEY).await?.is_some() {
        return Ok(());
    }

    let users = db.list_users().await?;
    let instances = db.list_provider_instances().await?;
    for instance in instances.into_iter().filter(|i| i.builtin) {
        let mut entries = Vec::new();
        let builtin_command = crate::providers::default_command(&instance.id);
        for user in &users {
            if let Some(command) = user
                .provider_commands_map()
                .get(&instance.id)
                .map(|s| s.trim())
                .filter(|s| !s.is_empty() && *s != builtin_command)
            {
                entries.push(serde_json::json!({
                    "user_id": user.id,
                    "username": user.username,
                    "command": command,
                    "source": "provider_commands",
                }));
            }
            if user.provider_id == instance.id {
                let command = user.provider_command.trim();
                if !command.is_empty()
                    && command != builtin_command
                    && !entries.iter().any(|e: &serde_json::Value| {
                        e["user_id"].as_i64() == Some(user.id)
                            && e["command"].as_str() == Some(command)
                    })
                {
                    entries.push(serde_json::json!({
                        "user_id": user.id,
                        "username": user.username,
                        "command": command,
                        "source": "provider_command",
                    }));
                }
            }
        }
        if entries.is_empty() {
            continue;
        }

        let chosen = users
            .iter()
            .filter(|u| u.is_owner)
            .min_by_key(|u| u.id)
            .and_then(|owner| {
                entries
                    .iter()
                    .find(|e| e["user_id"].as_i64() == Some(owner.id))
                    .and_then(|e| e["command"].as_str())
            })
            .unwrap_or(&instance.command_path)
            .to_string();

        let mut config: serde_json::Value =
            serde_json::from_str(&instance.config).unwrap_or_else(|_| serde_json::json!({}));
        if !config.is_object() {
            config = serde_json::json!({});
        }
        config["legacyCommandOverrides"] = serde_json::Value::Array(entries);

        sqlx::query(
            "UPDATE provider_instances
             SET command_path = ?, config = ?, updated_at = strftime('%Y-%m-%dT%H:%M:%fZ','now')
             WHERE id = ?",
        )
        .bind(chosen)
        .bind(config.to_string())
        .bind(&instance.id)
        .execute(db.pool())
        .await?;
    }

    db.set_server_setting(DONE_KEY, "1").await?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::db::{Db, NewUser};

    async fn db() -> Db {
        Db::connect("sqlite::memory:").await.unwrap()
    }

    #[tokio::test]
    async fn migration_seeds_builtin_instances() {
        let db = db().await;
        let rows = db.list_provider_instances().await.unwrap();
        assert_eq!(rows.len(), 6);
        assert!(rows
            .iter()
            .any(|r| r.id == "devin-cli" && r.driver == "devin"));
        assert!(rows
            .iter()
            .any(|r| r.id == "grok" && r.command_path == "grok"));
        assert!(rows.iter().any(|r| {
            r.id == "agy"
                && r.driver == "agy"
                && r.command_path == "agy"
                && r.command_args == "[\"acp\"]"
                && r.builtin
        }));
    }

    #[tokio::test]
    async fn instance_crud_round_trips() {
        let db = db().await;
        let write = ProviderInstanceWrite {
            id: "my-agent".into(),
            driver: "acp".into(),
            display_name: "My Agent".into(),
            enabled: true,
            command_path: "agent".into(),
            command_args: "[\"--acp\"]".into(),
            environment: "[]".into(),
            config: "{}".into(),
            icon: "".into(),
            accent_color: "".into(),
            sort_order: 50,
        };
        db.create_provider_instance(&write).await.unwrap();
        let row = db.get_provider_instance("my-agent").await.unwrap().unwrap();
        assert_eq!(row.display_name, "My Agent");
        assert!(db.delete_provider_instance("my-agent").await.unwrap());
        assert!(db
            .get_provider_instance("my-agent")
            .await
            .unwrap()
            .is_none());
    }

    #[tokio::test]
    async fn legacy_override_migration_preserves_conflicts() {
        let dir = tempfile::tempdir().unwrap();
        let url = format!("sqlite:{}?mode=rwc", dir.path().join("x.db").display());
        let db = Db::connect(&url).await.unwrap();
        let owner = db
            .create_user(NewUser {
                username: "owner".into(),
                password_hash: "x".into(),
                is_owner: true,
            })
            .await
            .unwrap();
        let other = db
            .create_user(NewUser {
                username: "other".into(),
                password_hash: "x".into(),
                is_owner: false,
            })
            .await
            .unwrap();
        sqlx::query("UPDATE users SET provider_commands = ? WHERE id = ?")
            .bind(r#"{"devin-cli":"/opt/devin-owner"}"#)
            .bind(owner.id)
            .execute(db.pool())
            .await
            .unwrap();
        sqlx::query("UPDATE users SET provider_commands = ? WHERE id = ?")
            .bind(r#"{"devin-cli":"/opt/devin-other"}"#)
            .bind(other.id)
            .execute(db.pool())
            .await
            .unwrap();

        sqlx::query(
            "DELETE FROM server_settings WHERE key = 'provider_instances_legacy_migration'",
        )
        .execute(db.pool())
        .await
        .unwrap();
        migrate_legacy_provider_commands(&db).await.unwrap();

        let row = db
            .get_provider_instance("devin-cli")
            .await
            .unwrap()
            .unwrap();
        assert_eq!(row.command_path, "/opt/devin-owner");
        let config: serde_json::Value = serde_json::from_str(&row.config).unwrap();
        let overrides = config["legacyCommandOverrides"].as_array().unwrap();
        assert_eq!(overrides.len(), 2);
    }
}
