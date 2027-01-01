//! Database access layer (SQLite via sqlx).
//!
//! This module owns the connection pool, migrations, and all data-access
//! functions. Higher layers (auth, api) call into here and never touch SQL
//! directly.

use std::str::FromStr;
use std::time::Duration;

use anyhow::{Context, Result};
use serde::{Deserialize, Serialize};
use sqlx::{
    sqlite::{SqliteConnectOptions, SqlitePoolOptions},
    Connection as _, SqliteConnection, SqlitePool,
};

pub mod attachments;
pub mod audit;
pub mod federation_nodes;
pub mod machines;
pub mod messages;
pub mod plans;
pub mod project_groups;
pub mod projects;
pub mod provider_instances;
pub mod push;
pub mod server_settings;
pub mod sessions;
pub mod thread_groups;
pub mod thread_shares;
pub mod threads;
pub mod usage;
pub mod users;

pub use messages::{DuplicateClientMessageId, NewMessage, MAX_CLIENT_MESSAGE_ID_LEN};
pub use plans::{NewPlan, PlanRow};
pub use project_groups::NewProjectGroup;
pub use projects::NewProject;
pub use thread_groups::NewThreadGroup;
pub use threads::{NewThread, ThreadSettingsUpdate};
pub use usage::{NewUsageEvent, UsageBucket, UsageTotals};
pub use users::NewUser;

/// A typed handle to the SQLite pool plus app-wide db config.
#[derive(Clone)]
pub struct Db {
    pool: SqlitePool,
}

impl Db {
    /// Open the database, run migrations, and return a handle.
    pub async fn connect(url: &str) -> Result<Self> {
        let opts = SqliteConnectOptions::from_str(url)?
            .create_if_missing(true)
            .foreign_keys(true)
            .journal_mode(sqlx::sqlite::SqliteJournalMode::Wal);

        // Open a one-off connection with a short busy timeout to verify no
        // other process is actively holding a write lock before we start.
        let probe_opts = opts
            .clone()
            .busy_timeout(Duration::from_millis(100))
            .read_only(false);
        let mut probe = SqliteConnection::connect_with(&probe_opts)
            .await
            .with_context(|| format!("connecting to sqlite at {url}"))?;
        sqlx::query("BEGIN IMMEDIATE")
            .execute(&mut probe)
            .await
            .context("database is locked by another process; close any database viewers or other Devinorium instances before starting")?;
        sqlx::query("ROLLBACK").execute(&mut probe).await?;
        probe.close().await?;

        let pool_opts = SqlitePoolOptions::new();
        let pool = if is_in_memory_url(url) {
            // Each fresh `sqlite::memory:` connection is a separate empty
            // database, so pin the pool to a single permanent connection.
            // The default lifetime limits would recycle it and silently
            // wipe all data.
            pool_opts
                .max_connections(1)
                .min_connections(1)
                .max_lifetime(None)
                .idle_timeout(None)
                .connect_with(opts)
                .await
        } else {
            pool_opts.max_connections(8).connect_with(opts).await
        }
        .with_context(|| format!("connecting to sqlite at {url}"))?;

        sqlx::migrate!("./migrations")
            .run(&pool)
            .await
            .context("running migrations")?;

        let db = Self { pool };
        provider_instances::migrate_legacy_provider_commands(&db).await?;

        // The db holds node tokens, machine credentials, push keys and TOTP
        // secrets in plaintext; keep the file owner-only. WAL companions
        // carry the same data and get the same treatment when present.
        #[cfg(unix)]
        if let Some(path) = db_path_from_url(url) {
            use std::os::unix::fs::PermissionsExt;
            if let Err(e) = std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o600))
            {
                tracing::warn!("failed to restrict database file permissions: {e}");
            }
            for p in [path.with_extension("db-wal"), path.with_extension("db-shm")] {
                let _ = std::fs::set_permissions(&p, std::fs::Permissions::from_mode(0o600));
            }
        }

        Ok(db)
    }

    pub fn pool(&self) -> &SqlitePool {
        &self.pool
    }
}

/// Filesystem path behind an on-disk SQLite URL, or `None` for in-memory
/// databases and unparsable URLs.
pub(crate) fn db_path_from_url(url: &str) -> Option<std::path::PathBuf> {
    if is_in_memory_url(url) {
        return None;
    }
    let rest = url.strip_prefix("sqlite:")?;
    let mut path_part = rest.split('?').next()?.to_string();
    if path_part.starts_with("//") {
        let without_leading = &path_part[2..];
        let idx = without_leading.find('/')?;
        path_part = without_leading[idx..].to_string();
    }
    if path_part.is_empty() {
        return None;
    }
    Some(std::path::PathBuf::from(path_part))
}

/// Whether a SQLite URL points at a database that lives only in process
/// memory (`sqlite::memory:` or a `mode=memory` query parameter).
pub(crate) fn is_in_memory_url(url: &str) -> bool {
    let rest = url.strip_prefix("sqlite:").unwrap_or(url);
    let (path, query) = rest.split_once('?').unwrap_or((rest, ""));
    if path.eq_ignore_ascii_case(":memory:") || path.eq_ignore_ascii_case("file::memory:") {
        return true;
    }
    query
        .split('&')
        .any(|param| param.eq_ignore_ascii_case("mode=memory"))
}

#[cfg(test)]
mod tests {
    use super::is_in_memory_url;

    #[test]
    fn detects_in_memory_urls() {
        assert!(is_in_memory_url("sqlite::memory:"));
        assert!(is_in_memory_url("sqlite::memory:?cache=shared"));
        assert!(is_in_memory_url("sqlite:file::memory:?cache=shared"));
        assert!(is_in_memory_url("sqlite:file:dev?mode=memory&cache=shared"));
    }

    #[test]
    fn rejects_on_disk_urls() {
        assert!(!is_in_memory_url("sqlite:data/devinorium.db?mode=rwc"));
        assert!(!is_in_memory_url("sqlite:data/mode=memory.db?mode=rwc"));
        assert!(!is_in_memory_url("sqlite:data/app.db?xmode=memory"));
        assert!(!is_in_memory_url("not-a-sqlite-url"));
    }

    #[test]
    fn db_path_parses_urls() {
        assert_eq!(
            super::db_path_from_url("sqlite:data/devinorium.db?mode=rwc"),
            Some(std::path::PathBuf::from("data/devinorium.db"))
        );
        assert_eq!(
            super::db_path_from_url("sqlite:///abs/dir/app.db"),
            Some(std::path::PathBuf::from("/abs/dir/app.db"))
        );
        assert_eq!(super::db_path_from_url("sqlite::memory:"), None);
    }

    #[cfg(unix)]
    #[tokio::test]
    async fn connect_creates_db_file_owner_only() {
        use std::os::unix::fs::PermissionsExt;
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("t.db");
        let url = format!("sqlite:{}?mode=rwc", path.display());
        let _db = super::Db::connect(&url).await.unwrap();
        let mode = std::fs::metadata(&path).unwrap().permissions().mode() & 0o777;
        assert_eq!(mode, 0o600);
    }
}

/// A row from the `users` table.
#[derive(Debug, Clone, Serialize, Deserialize, sqlx::FromRow)]
pub struct UserRow {
    pub id: i64,
    pub username: String,
    pub password_hash: String,
    pub totp_secret: Option<String>,
    pub totp_enabled: bool,
    /// Secret generated by `/totp/setup` that is not yet active. Promoted to
    /// `totp_secret` only after a valid code is presented, so starting a new
    /// enrollment can never downgrade an already-enabled account.
    pub totp_pending_secret: Option<String>,
    pub role: String,
    pub created_at: String,
    pub disabled: bool,
    pub is_owner: bool,
    /// Root directory cloned repositories are placed under. `~` expands to
    /// the server home directory at use time. NULL leftover rows are treated
    /// as `~`.
    pub clone_root: Option<String>,
    /// Root directory managed worktrees are created under. `~` expands to
    /// the server home directory at use time.
    pub worktree_root: String,
    /// Parent directory new project folders are created under. `~` expands
    /// to the server home directory at use time.
    pub project_root: String,
    pub provider_id: String,
    pub provider_command: String,
    pub default_thread_env_mode: String,
    /// JSON object mapping provider id -> CLI command, e.g.
    /// `{"devin-cli": "devin", "opencode": "opencode"}`.
    pub provider_commands: String,
    pub favorite_models: String,
    pub isolated_workspaces_enabled: bool,
    pub default_thread_isolation: String,
}

impl UserRow {
    /// Parse the per-provider command map. A corrupt value behaves as empty.
    pub fn provider_commands_map(&self) -> std::collections::HashMap<String, String> {
        serde_json::from_str(&self.provider_commands).unwrap_or_default()
    }

    pub fn favorite_models_vec(&self) -> Vec<String> {
        serde_json::from_str(&self.favorite_models).unwrap_or_default()
    }

    /// The command configured for `provider_id`: the per-provider map first,
    /// then the legacy single-provider command for the default provider, then
    /// the built-in default. An empty result means "use the app-level
    /// provider" (only reachable in tests that inject a stub).
    ///
    /// Non-owners can only run the built-in provider binaries: a custom
    /// command would be arbitrary code execution as the server user.
    pub fn command_for_provider(&self, provider_id: &str) -> String {
        let command = if let Some(command) = self
            .provider_commands_map()
            .get(provider_id)
            .map(|c| c.trim())
            .filter(|c| !c.is_empty())
        {
            command.to_string()
        } else if provider_id == self.provider_id {
            self.provider_command.trim().to_string()
        } else {
            crate::providers::default_command(provider_id).to_string()
        };
        if !self.is_owner
            && !command.is_empty()
            && command != crate::providers::default_command(provider_id)
        {
            return crate::providers::default_command(provider_id).to_string();
        }
        command
    }
}

/// A row from the `sessions` table.
#[derive(Debug, Clone, sqlx::FromRow)]
pub struct SessionRow {
    pub token: String,
    pub device_id: String,
    pub user_id: i64,
    pub created_at: String,
    pub expires_at: String,
    pub last_seen_at: String,
    pub ip_hash: Option<String>,
    pub name: Option<String>,
}

/// A row from the `threads` table.
#[derive(Debug, Clone, Serialize, sqlx::FromRow)]
pub struct ThreadRow {
    pub id: String,
    pub user_id: i64,
    pub title: String,
    /// Provider-owned session id (named `devin_session_id` for historical
    /// reasons; it holds whatever the thread's provider returned).
    pub devin_session_id: Option<String>,
    /// The provider this thread runs on. Locked once a session exists.
    pub provider_id: String,
    pub model: String,
    pub permission_mode: String,
    pub reasoning_effort: String,
    pub permissions: Option<String>,
    pub created_at: String,
    pub updated_at: String,
    pub thread_group_id: Option<i64>,
    pub project_id: Option<i64>,
    pub branch: Option<String>,
    pub worktree_path: Option<String>,
    /// Lifecycle of the managed checkout: `active` while present, `deleted`
    /// after cleanup removed only the on-disk worktree.
    pub worktree_state: String,
    pub worktree_deleted_at: Option<String>,
    /// First time the janitor observed the branch merged; merge cleanup's
    /// grace period starts here because hosts do not expose a reliable local
    /// merge timestamp.
    pub worktree_merged_at: Option<String>,
    /// Machine-readable reason cleanup is unsafe (`dirty` or `unpushed`).
    pub worktree_cleanup_warning: Option<String>,
    /// Newest user-visible activity relevant to idle cleanup.
    pub last_activity_at: String,
    pub env_mode: String,
    pub isolation: String,
    pub workspace_state: String,
    pub pinned: bool,
    pub title_user_set: bool,
    pub linked_mr: Option<String>,
    /// Newest message id the user has seen. Zero means never opened, so
    /// every existing message counts as unseen until the first view.
    pub viewed_message_id: i64,
    /// Machine the thread runs on: NULL follows the project's machine,
    /// `local` pins the hub, otherwise a federation node id.
    #[sqlx(default)]
    pub node_id: Option<String>,
    /// Repository mirror used when the selected machine differs from the
    /// project's home machine.
    #[sqlx(default)]
    pub mirror_path: Option<String>,
    /// Per-thread output token cap. `None` means the model's advertised
    /// default applies.
    #[sqlx(default)]
    pub max_output_tokens: Option<i64>,
    /// Seq watermark of the last context reset. The context estimate only
    /// counts messages with `seq` above this; the provider session is dropped
    /// at the same time so the two stay in step.
    #[sqlx(default)]
    pub context_cleared_seq: i64,
    /// Role of the thread's newest message. Not a real column — populated by
    /// a correlated subquery on the list/get queries that need it.
    #[sqlx(default)]
    pub last_message_role: Option<String>,
    /// Whether the thread has result output (an assistant or error message)
    /// above the `viewed_message_id` watermark. Not a real column —
    /// populated by the same subqueries as `last_message_role`.
    #[sqlx(default)]
    pub unread: bool,
    /// Public share id when the thread is published at `/shared/<id>`.
    /// Not a real column — populated by a subquery on the list/get queries.
    #[sqlx(default)]
    pub share_id: Option<String>,
}

/// A row from the `projects` table.
#[derive(Debug, Clone, Serialize, sqlx::FromRow)]
pub struct ProjectRow {
    pub id: i64,
    pub user_id: i64,
    pub name: String,
    pub path: String,
    pub position: i64,
    pub project_type: String,
    pub pinned: bool,
    /// Paired satellite this project's path lives on (`federation_nodes.id`),
    /// or NULL for projects on this server.
    pub node_id: Option<String>,
    /// Project group this project belongs to, if any.
    pub group_id: Option<i64>,
    pub created_at: String,
    pub updated_at: String,
}

/// A row from the `messages` table.
#[derive(Debug, Clone, Serialize, sqlx::FromRow)]
pub struct MessageRow {
    pub id: i64,
    pub thread_id: String,
    pub role: String,
    pub content: String,
    pub thinking: Option<String>,
    pub parts: Option<String>,
    pub attachments: String,
    pub model: String,
    pub client_message_id: Option<String>,
    pub created_at: String,
    pub turn_id: i64,
    pub seq: i64,
    pub content_length: i64,
    pub parts_length: Option<i64>,
}

/// A row from the `thread_groups` table.
#[derive(Debug, Clone, Serialize, sqlx::FromRow)]
pub struct ThreadGroupRow {
    pub id: i64,
    pub user_id: i64,
    pub name: String,
    pub position: i64,
    pub created_at: String,
}

/// A row from the `project_groups` table.
#[derive(Debug, Clone, Serialize, sqlx::FromRow)]
pub struct ProjectGroupRow {
    pub id: i64,
    pub user_id: i64,
    pub name: String,
    pub position: i64,
    pub created_at: String,
}
