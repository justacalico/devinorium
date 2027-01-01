//! User data access.

use sqlx::SqlitePool;

use super::UserRow;

/// Password hash stored for the bundled local-mode account. It is not a valid
/// argon2 encoding, so interactive login against that row always fails.
pub(crate) const LOCAL_PASSWORD_SENTINEL: &str = "!local-mode";

pub struct NewUser {
    pub username: String,
    pub password_hash: String,
    pub is_owner: bool,
}

impl super::Db {
    pub async fn create_user(&self, new: NewUser) -> anyhow::Result<UserRow> {
        sqlx::query_as::<_, UserRow>(
            "INSERT INTO users (username, password_hash, is_owner, clone_root)
             VALUES (?, ?, ?, '~')
             RETURNING *",
        )
        .bind(&new.username)
        .bind(&new.password_hash)
        .bind(new.is_owner)
        .fetch_one(self.pool())
        .await
        .map_err(Into::into)
    }

    pub async fn set_user_owner(&self, user_id: i64, is_owner: bool) -> anyhow::Result<()> {
        sqlx::query("UPDATE users SET is_owner = ? WHERE id = ?")
            .bind(is_owner)
            .bind(user_id)
            .execute(self.pool())
            .await?;
        Ok(())
    }

    /// Apply account settings in a single statement so independent fields can
    /// never end up half-updated. `commands_patch` is merged into
    /// `provider_commands` with `json_patch`; null values remove keys.
    pub async fn update_user_settings(
        &self,
        user_id: i64,
        provider_id: Option<&str>,
        provider_command: Option<&str>,
        commands_patch: &serde_json::Map<String, serde_json::Value>,
        default_thread_env_mode: Option<&str>,
        favorite_models: Option<&[String]>,
    ) -> anyhow::Result<()> {
        let favorite_models = favorite_models.map(serde_json::to_string).transpose()?;
        sqlx::query(
            "UPDATE users
             SET provider_id = COALESCE(?, provider_id),
                 provider_command = COALESCE(?, provider_command),
                 provider_commands = json_patch(provider_commands, ?),
                 default_thread_env_mode = COALESCE(?, default_thread_env_mode),
                 favorite_models = COALESCE(?, favorite_models)
             WHERE id = ?",
        )
        .bind(provider_id)
        .bind(provider_command)
        .bind(serde_json::Value::Object(commands_patch.clone()).to_string())
        .bind(default_thread_env_mode)
        .bind(favorite_models)
        .bind(user_id)
        .execute(self.pool())
        .await?;
        Ok(())
    }

    pub async fn set_isolated_workspaces(
        &self,
        user_id: i64,
        enabled: Option<bool>,
        default_isolation: Option<&str>,
    ) -> anyhow::Result<()> {
        if let Some(enabled) = enabled {
            sqlx::query("UPDATE users SET isolated_workspaces_enabled = ? WHERE id = ?")
                .bind(enabled)
                .bind(user_id)
                .execute(self.pool())
                .await?;
        }
        if let Some(default_isolation) = default_isolation {
            sqlx::query("UPDATE users SET default_thread_isolation = ? WHERE id = ?")
                .bind(default_isolation)
                .bind(user_id)
                .execute(self.pool())
                .await?;
        }
        Ok(())
    }

    /// The user's MCP server list, parsed from the JSON column. A corrupt
    /// stored value reads as empty rather than failing the call.
    pub async fn get_mcp_servers(
        &self,
        user_id: i64,
    ) -> anyhow::Result<Vec<crate::mcp::McpServerConfig>> {
        let row: Option<(String,)> = sqlx::query_as("SELECT mcp_servers FROM users WHERE id = ?")
            .bind(user_id)
            .fetch_optional(self.pool())
            .await?;
        let servers = row
            .map(|(s,)| serde_json::from_str(&s).unwrap_or_default())
            .unwrap_or_default();
        Ok(servers)
    }

    /// Replace the user's MCP server list. Callers validate first.
    pub async fn set_mcp_servers(
        &self,
        user_id: i64,
        servers: &[crate::mcp::McpServerConfig],
    ) -> anyhow::Result<()> {
        sqlx::query("UPDATE users SET mcp_servers = ? WHERE id = ?")
            .bind(serde_json::to_string(servers)?)
            .bind(user_id)
            .execute(self.pool())
            .await?;
        Ok(())
    }

    pub async fn get_user_by_username(&self, username: &str) -> anyhow::Result<Option<UserRow>> {
        sqlx::query_as::<_, UserRow>("SELECT * FROM users WHERE username = ?")
            .bind(username)
            .fetch_optional(self.pool())
            .await
            .map_err(Into::into)
    }

    pub async fn get_user_by_id(&self, id: i64) -> anyhow::Result<Option<UserRow>> {
        sqlx::query_as::<_, UserRow>("SELECT * FROM users WHERE id = ?")
            .bind(id)
            .fetch_optional(self.pool())
            .await
            .map_err(Into::into)
    }

    pub async fn count_users(&self) -> anyhow::Result<i64> {
        let (n,): (i64,) = sqlx::query_as("SELECT COUNT(*) FROM users")
            .fetch_one(self.pool())
            .await?;
        Ok(n)
    }

    /// Count accounts that can sign in interactively. The passwordless
    /// bundled-local row is technical infrastructure, not an owner account.
    pub async fn count_interactive_users(&self) -> anyhow::Result<i64> {
        let (n,): (i64,) = sqlx::query_as(
            "SELECT COUNT(*) FROM users
             WHERE NOT (username = 'local' AND password_hash = ?)",
        )
        .bind(LOCAL_PASSWORD_SENTINEL)
        .fetch_one(self.pool())
        .await?;
        Ok(n)
    }

    pub async fn set_totp(
        &self,
        user_id: i64,
        secret: Option<String>,
        enabled: bool,
    ) -> anyhow::Result<()> {
        sqlx::query(
            "UPDATE users SET totp_secret = ?, totp_enabled = ?, \
             totp_pending_secret = NULL WHERE id = ?",
        )
        .bind(secret)
        .bind(enabled)
        .bind(user_id)
        .execute(self.pool())
        .await?;
        Ok(())
    }

    pub async fn set_user_password(&self, user_id: i64, hash: String) -> anyhow::Result<()> {
        sqlx::query("UPDATE users SET password_hash = ? WHERE id = ?")
            .bind(hash)
            .bind(user_id)
            .execute(self.pool())
            .await?;
        Ok(())
    }

    /// Stage (or clear) the pending TOTP secret produced by `/totp/setup`
    /// without touching the active factor.
    pub async fn set_totp_pending(
        &self,
        user_id: i64,
        secret: Option<String>,
    ) -> anyhow::Result<()> {
        sqlx::query("UPDATE users SET totp_pending_secret = ? WHERE id = ?")
            .bind(secret)
            .bind(user_id)
            .execute(self.pool())
            .await?;
        Ok(())
    }

    pub async fn set_user_disabled(&self, user_id: i64, disabled: bool) -> anyhow::Result<()> {
        sqlx::query("UPDATE users SET disabled = ? WHERE id = ?")
            .bind(disabled)
            .bind(user_id)
            .execute(self.pool())
            .await?;
        Ok(())
    }

    pub async fn list_users(&self) -> anyhow::Result<Vec<UserRow>> {
        sqlx::query_as::<_, UserRow>("SELECT * FROM users ORDER BY id")
            .fetch_all(self.pool())
            .await
            .map_err(Into::into)
    }

    /// Return the clone root for this user, or the first owner if the
    /// caller is not an owner. Non-owner users can see where clones will
    /// land but cannot change it. The column defaults to `~` (the server
    /// home directory), which is also the fallback when no owner row exists.
    pub async fn get_clone_root(&self, user_id: i64) -> anyhow::Result<String> {
        if let Some(user) = self.get_user_by_id(user_id).await? {
            if user.is_owner {
                return Ok(clone_root_or_home(user.clone_root));
            }
        }
        let row: Option<(Option<String>,)> =
            sqlx::query_as("SELECT clone_root FROM users WHERE is_owner = 1 ORDER BY id LIMIT 1")
                .fetch_optional(self.pool())
                .await?;
        Ok(clone_root_or_home(row.and_then(|r| r.0)))
    }

    pub async fn set_clone_root(&self, user_id: i64, path: &str) -> anyhow::Result<()> {
        if let Some(user) = self.get_user_by_id(user_id).await? {
            if !user.is_owner {
                anyhow::bail!("only the owner can set the clone root");
            }
        } else {
            anyhow::bail!("user not found");
        }
        sqlx::query("UPDATE users SET clone_root = ? WHERE id = ?")
            .bind(path)
            .bind(user_id)
            .execute(self.pool())
            .await?;
        Ok(())
    }

    /// Return the worktree root for this user, or the first owner if the
    /// caller is not an owner. Non-owner users can see where worktrees will
    /// land but cannot change it. The column defaults to `~` (the server
    /// home directory), which is also the fallback when no owner row exists.
    pub async fn get_worktree_root(&self, user_id: i64) -> anyhow::Result<String> {
        if let Some(user) = self.get_user_by_id(user_id).await? {
            if user.is_owner {
                return Ok(user.worktree_root);
            }
        }
        let row: Option<(String,)> = sqlx::query_as(
            "SELECT worktree_root FROM users WHERE is_owner = 1 ORDER BY id LIMIT 1",
        )
        .fetch_optional(self.pool())
        .await?;
        Ok(row.map(|r| r.0).unwrap_or_else(|| "~".to_string()))
    }

    pub async fn set_worktree_root(&self, user_id: i64, path: &str) -> anyhow::Result<()> {
        if let Some(user) = self.get_user_by_id(user_id).await? {
            if !user.is_owner {
                anyhow::bail!("only the owner can set the worktree root");
            }
        } else {
            anyhow::bail!("user not found");
        }
        sqlx::query("UPDATE users SET worktree_root = ? WHERE id = ?")
            .bind(path)
            .bind(user_id)
            .execute(self.pool())
            .await?;
        Ok(())
    }

    /// Return the project root for this user, or the first owner if the
    /// caller is not an owner. Non-owner users can see where new project
    /// folders will land but cannot change it. The column defaults to `~`
    /// (the server home directory), which is also the fallback when no
    /// owner row exists.
    pub async fn get_project_root(&self, user_id: i64) -> anyhow::Result<String> {
        if let Some(user) = self.get_user_by_id(user_id).await? {
            if user.is_owner {
                return Ok(user.project_root);
            }
        }
        let row: Option<(String,)> =
            sqlx::query_as("SELECT project_root FROM users WHERE is_owner = 1 ORDER BY id LIMIT 1")
                .fetch_optional(self.pool())
                .await?;
        Ok(row.map(|r| r.0).unwrap_or_else(|| "~".to_string()))
    }

    pub async fn set_project_root(&self, user_id: i64, path: &str) -> anyhow::Result<()> {
        if let Some(user) = self.get_user_by_id(user_id).await? {
            if !user.is_owner {
                anyhow::bail!("only the owner can set the project root");
            }
        } else {
            anyhow::bail!("user not found");
        }
        sqlx::query("UPDATE users SET project_root = ? WHERE id = ?")
            .bind(path)
            .bind(user_id)
            .execute(self.pool())
            .await?;
        Ok(())
    }
}

fn clone_root_or_home(path: Option<String>) -> String {
    path.filter(|s| !s.is_empty())
        .unwrap_or_else(|| "~".to_string())
}

#[allow(dead_code)]
fn _ensure_pool_used(_: &SqlitePool) {}
