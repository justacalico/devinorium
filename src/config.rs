//! Application configuration loaded from the managed per-instance config file.

use std::collections::BTreeMap;
use std::env;
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};

use anyhow::{bail, Context, Result};
use serde::{Deserialize, Serialize};

pub const CONFIG_FILE_NAME: &str = "config.toml";
pub const DATABASE_FILE_NAME: &str = "devinorium.db";
const LEGACY_MIGRATION_FILE: &str = "legacy-migration.json";

#[derive(Debug, Clone, Default)]
pub struct RuntimeArgs {
    pub dev_mode: bool,
    pub local_only: bool,
    pub data_dir: Option<PathBuf>,
    pub host: Option<String>,
    pub port: Option<u16>,
    pub satellite: bool,
    pub node_name: Option<String>,
}

pub fn parse_runtime_args<I, S>(args: I) -> RuntimeArgs
where
    I: IntoIterator<Item = S>,
    S: AsRef<std::ffi::OsStr>,
{
    let mut out = RuntimeArgs::default();
    let mut iter = args
        .into_iter()
        .map(|a| a.as_ref().to_string_lossy().into_owned());
    while let Some(arg) = iter.next() {
        match arg.as_str() {
            "--dev" | "-dev" => out.dev_mode = true,
            "--local" | "-local" => {
                out.local_only = true;
                out.dev_mode = true;
            }
            "--satellite" => out.satellite = true,
            "--data-dir" => {
                if let Some(value) = iter.next() {
                    out.data_dir = Some(PathBuf::from(value));
                }
            }
            "--host" => {
                if let Some(value) = iter.next() {
                    out.host = Some(value);
                }
            }
            "--port" => {
                if let Some(value) = iter.next() {
                    out.port = value.parse::<u16>().ok();
                }
            }
            "--node-name" => {
                if let Some(value) = iter.next() {
                    out.node_name = Some(value);
                }
            }
            _ => {
                if let Some(value) = arg.strip_prefix("--data-dir=") {
                    out.data_dir = Some(PathBuf::from(value));
                } else if let Some(value) = arg.strip_prefix("--host=") {
                    out.host = Some(value.to_string());
                } else if let Some(value) = arg.strip_prefix("--port=") {
                    out.port = value.parse::<u16>().ok();
                } else if let Some(value) = arg.strip_prefix("--node-name=") {
                    out.node_name = Some(value.to_string());
                }
            }
        }
    }
    out
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct StoredConfig {
    pub host: String,
    pub port: u16,
    pub session_key: String,
    pub default_model: String,
    pub trust_proxy: bool,
    pub max_body_bytes: usize,
    pub secure_cookie: bool,
    pub allowed_origin: Option<String>,
    pub push_contact: String,
}

impl Default for StoredConfig {
    fn default() -> Self {
        Self {
            host: "127.0.0.1".into(),
            port: 7878,
            session_key: hex::encode(rand_key(48)),
            default_model: "glm-5-2".into(),
            trust_proxy: false,
            max_body_bytes: 16 * 1024 * 1024,
            secure_cookie: false,
            allowed_origin: None,
            push_contact: "mailto:devinorium@localhost".into(),
        }
    }
}

#[derive(Debug, Clone, Serialize)]
pub struct ServerConfigValues {
    pub host: String,
    pub port: u16,
    pub default_model: String,
    pub trust_proxy: bool,
    pub max_body_bytes: usize,
    pub secure_cookie: bool,
    pub allowed_origin: Option<String>,
    pub push_contact: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LegacyMigration {
    pub imported_at: String,
    pub env_file_found: bool,
    pub imported_keys: Vec<String>,
    pub database_copied_from: Option<PathBuf>,
    pub browser_binary: Option<String>,
}

const LEGACY_BROWSER_BINARY_MIGRATED_KEY: &str = "legacy_browser_binary_migrated";

pub async fn import_legacy_browser_binary(db: &crate::db::Db, config: &Config) -> Result<()> {
    let Some(migration) = config.legacy_migration() else {
        return Ok(());
    };
    let Some(browser_binary) = migration.browser_binary.filter(|v| !v.trim().is_empty()) else {
        return Ok(());
    };
    if db
        .get_server_setting(LEGACY_BROWSER_BINARY_MIGRATED_KEY)
        .await?
        .as_deref()
        == Some("1")
    {
        return Ok(());
    }
    db.set_browser_binary(Some(&browser_binary)).await?;
    db.set_server_setting(LEGACY_BROWSER_BINARY_MIGRATED_KEY, "1")
        .await?;
    Ok(())
}

#[derive(Debug, Clone)]
pub struct Config {
    pub host: String,
    pub port: u16,
    pub session_key: Vec<u8>,
    pub db_url: String,
    pub bootstrap_username: String,
    pub bootstrap_password: String,
    pub home_dir: PathBuf,
    pub default_model: String,
    pub trust_proxy: bool,
    pub max_body_bytes: usize,
    pub secure_cookie: bool,
    pub allowed_origin: Option<String>,
    /// Fixed bearer token accepted as the passwordless `local` account.
    /// Set by the desktop app when it spawns the bundled server, so local
    /// requests never need a login while random processes still cannot call
    /// the API without knowing the token.
    pub local_token: Option<String>,
    /// Path or name of the `tailscale` binary.
    pub tailscale_bin: String,
    /// `--dev`/`--local` mode: every request runs as the passwordless
    /// `local` account with no credentials at all, on a random port with a
    /// throwaway in-memory database.
    pub dev_mode: bool,
    /// RFC 8292 VAPID `sub` contact for Web Push (a mailto: or https: URI).
    /// Push services use it to reach the operator when the instance
    /// misbehaves; a placeholder works but a real contact is kinder.
    pub push_contact: String,
    /// Satellite mode: run as a stateless execution node with no database,
    /// accounts, or UI. The process prints a pairing code at startup and
    /// serves the `/api/node/*` agent-execution surface for a hub.
    pub satellite: bool,
    /// Display name for this node, advertised to the hub and shown in node
    /// pickers. Defaults to the machine hostname.
    pub node_name: String,
    /// Bundled local mode only: when the owner's stdin pipe closes, keep the
    /// server alive until active agent runs finish instead of interrupting
    /// them. Idle servers still shut down immediately.
    pub stdin_eof_wait_for_runs: bool,
}

impl Config {
    /// Load the managed configuration, creating it and importing legacy
    /// settings on the first run. Runtime flags override the stored network
    /// values without rewriting the file.
    pub fn load(args: &RuntimeArgs) -> Result<Self> {
        let local_token = env::var("DEVINORIUM_LOCAL_TOKEN")
            .ok()
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty());
        let satellite = args.satellite || truthy_env("DEVINORIUM_SATELLITE");
        let home_dir = default_home_dir()
            .unwrap_or_else(|| env::current_dir().unwrap_or_else(|_| PathBuf::from(".")));
        let stdin_eof_wait_for_runs = truthy_env("DEVINORIUM_STDIN_EOF_WAIT_FOR_RUNS");

        if satellite {
            let host = args
                .host
                .clone()
                .or_else(|| env::var("DEVINORIUM_HOST").ok())
                .filter(|v| !v.trim().is_empty())
                .unwrap_or_else(|| "0.0.0.0".into());
            let port = args
                .port
                .or_else(|| {
                    env::var("DEVINORIUM_PORT")
                        .ok()
                        .and_then(|v| v.parse().ok())
                })
                .unwrap_or(7878);
            return Ok(Self {
                host,
                port,
                session_key: rand_key(48),
                db_url: "sqlite::memory:".into(),
                bootstrap_username: String::new(),
                bootstrap_password: String::new(),
                home_dir,
                default_model: "glm-5-2".into(),
                trust_proxy: false,
                max_body_bytes: 16 * 1024 * 1024,
                secure_cookie: false,
                allowed_origin: None,
                local_token,
                tailscale_bin: "tailscale".into(),
                dev_mode: false,
                push_contact: "mailto:devinorium@localhost".into(),
                satellite,
                node_name: args
                    .node_name
                    .clone()
                    .or_else(|| env::var("DEVINORIUM_NODE_NAME").ok())
                    .unwrap_or_default(),
                stdin_eof_wait_for_runs,
            });
        }

        if args.dev_mode {
            return Ok(Self {
                host: if args.local_only {
                    "127.0.0.1"
                } else {
                    "0.0.0.0"
                }
                .into(),
                port: 0,
                session_key: rand_key(48),
                db_url: "sqlite::memory:".into(),
                bootstrap_username: String::new(),
                bootstrap_password: String::new(),
                home_dir,
                default_model: "glm-5-2".into(),
                trust_proxy: false,
                max_body_bytes: 16 * 1024 * 1024,
                secure_cookie: false,
                allowed_origin: None,
                local_token,
                tailscale_bin: "tailscale".into(),
                dev_mode: true,
                push_contact: "mailto:devinorium@localhost".into(),
                satellite,
                node_name: args.node_name.clone().unwrap_or_default(),
                stdin_eof_wait_for_runs,
            });
        }

        let use_default_data_dir = args.data_dir.is_none();
        let data_dir = args.data_dir.clone().unwrap_or_else(default_data_dir);
        if use_default_data_dir {
            migrate_legacy_server_data(&data_dir, &platform_data_dir("devinorium"))?;
        }
        fs::create_dir_all(&data_dir)
            .with_context(|| format!("creating data directory {}", data_dir.display()))?;
        private_dir(&data_dir);

        if local_token.is_some() {
            let host = args
                .host
                .clone()
                .or_else(|| env::var("DEVINORIUM_HOST").ok())
                .unwrap_or_else(|| "127.0.0.1".into());
            let port = args
                .port
                .or_else(|| {
                    env::var("DEVINORIUM_PORT")
                        .ok()
                        .and_then(|v| v.parse().ok())
                })
                .unwrap_or(7878);
            let db_url = env::var("DEVINORIUM_DB_URL")
                .ok()
                .filter(|v| !v.trim().is_empty())
                .unwrap_or_else(|| sqlite_url(&data_dir.join(DATABASE_FILE_NAME)));
            return Ok(Self {
                host,
                port,
                session_key: rand_key(48),
                db_url,
                bootstrap_username: String::new(),
                bootstrap_password: String::new(),
                home_dir,
                default_model: "glm-5-2".into(),
                trust_proxy: false,
                max_body_bytes: 16 * 1024 * 1024,
                secure_cookie: false,
                allowed_origin: None,
                local_token,
                tailscale_bin: "tailscale".into(),
                dev_mode: false,
                push_contact: "mailto:devinorium@localhost".into(),
                satellite,
                node_name: args.node_name.clone().unwrap_or_default(),
                stdin_eof_wait_for_runs,
            });
        }

        let config_path = data_dir.join(CONFIG_FILE_NAME);
        let config_exists = config_path.is_file();
        // A failed first migration can leave a valid config behind without a
        // database. Keep looking at the legacy source while the database is
        // absent so a later start can repair that partial migration.
        let database_exists = data_dir.join(DATABASE_FILE_NAME).exists();
        let legacy = if config_exists && database_exists {
            LegacyValues::default()
        } else {
            LegacyValues::collect()
        };
        let copied_db = copy_legacy_database(&data_dir, &legacy)?;

        let mut stored = if config_exists {
            read_stored_config(&config_path)?
        } else {
            let mut seeded = StoredConfig::default();
            seeded.apply_legacy(&legacy);
            write_stored_config(&config_path, &seeded)?;
            seeded
        };
        if stored.host.trim().is_empty() {
            bail!("configured host cannot be empty");
        }
        if stored.max_body_bytes == 0 {
            bail!("configured max body size cannot be zero");
        }

        if (!config_exists && legacy.used) || copied_db.is_some() {
            let migration = LegacyMigration {
                imported_at: chrono::Utc::now().to_rfc3339(),
                env_file_found: legacy.env_file_found,
                imported_keys: legacy.keys(),
                database_copied_from: copied_db,
                browser_binary: legacy.get("DEVINORIUM_BROWSER_BINARY"),
            };
            if let Ok(json) = serde_json::to_vec_pretty(&migration) {
                let _ = fs::write(data_dir.join(LEGACY_MIGRATION_FILE), json);
            }
        }

        if let Some(host) = &args.host {
            stored.host = host.clone();
        }
        if let Some(port) = args.port {
            stored.port = port;
        }

        let bootstrap_username = legacy
            .get("DEVINORIUM_BOOTSTRAP_USERNAME")
            .filter(|s| !s.trim().is_empty())
            .unwrap_or_else(|| "owner".into());
        let bootstrap_password = legacy
            .get("DEVINORIUM_BOOTSTRAP_PASSWORD")
            .filter(|s| !s.is_empty() && s != "change-me-to-a-strong-password")
            .unwrap_or_default();

        Ok(Self {
            host: stored.host,
            port: stored.port,
            session_key: stored.session_key.into_bytes(),
            db_url: sqlite_url(&data_dir.join(DATABASE_FILE_NAME)),
            bootstrap_username,
            bootstrap_password,
            home_dir,
            default_model: stored.default_model,
            trust_proxy: stored.trust_proxy,
            max_body_bytes: stored.max_body_bytes,
            secure_cookie: stored.secure_cookie,
            allowed_origin: stored.allowed_origin,
            local_token,
            tailscale_bin: "tailscale".into(),
            dev_mode: false,
            push_contact: stored.push_contact,
            satellite,
            node_name: args.node_name.clone().unwrap_or_default(),
            stdin_eof_wait_for_runs,
        })
    }

    pub fn from_env() -> Result<Self> {
        Self::load(&RuntimeArgs::default())
    }

    pub fn server_config_values(&self) -> ServerConfigValues {
        ServerConfigValues {
            host: self.host.clone(),
            port: self.port,
            default_model: self.default_model.clone(),
            trust_proxy: self.trust_proxy,
            max_body_bytes: self.max_body_bytes,
            secure_cookie: self.secure_cookie,
            allowed_origin: self.allowed_origin.clone(),
            push_contact: self.push_contact.clone(),
        }
    }

    pub fn save_server_config(&self, values: ServerConfigValues) -> Result<()> {
        let Some(path) = self.config_file_path() else {
            bail!("this instance has no persistent configuration file");
        };
        let mut stored = read_stored_config(&path).unwrap_or_else(|_| StoredConfig {
            host: self.host.clone(),
            port: self.port,
            session_key: String::from_utf8_lossy(&self.session_key).into_owned(),
            default_model: self.default_model.clone(),
            trust_proxy: self.trust_proxy,
            max_body_bytes: self.max_body_bytes,
            secure_cookie: self.secure_cookie,
            allowed_origin: self.allowed_origin.clone(),
            push_contact: self.push_contact.clone(),
        });
        stored.host = values.host;
        stored.port = values.port;
        stored.default_model = values.default_model;
        stored.trust_proxy = values.trust_proxy;
        stored.max_body_bytes = values.max_body_bytes;
        stored.secure_cookie = values.secure_cookie;
        stored.allowed_origin = values.allowed_origin;
        stored.push_contact = values.push_contact;
        write_stored_config(&path, &stored)
    }

    pub fn config_file_path(&self) -> Option<PathBuf> {
        crate::db::db_path_from_url(&self.db_url)?
            .parent()
            .map(|p| p.join(CONFIG_FILE_NAME))
    }

    pub fn data_dir(&self) -> Option<PathBuf> {
        crate::db::db_path_from_url(&self.db_url)?
            .parent()
            .map(Path::to_path_buf)
    }

    pub fn legacy_migration(&self) -> Option<LegacyMigration> {
        let path = self.data_dir()?.join(LEGACY_MIGRATION_FILE);
        serde_json::from_slice(&fs::read(path).ok()?).ok()
    }

    /// Whether this instance runs as a satellite agent runner.
    pub fn is_satellite(&self) -> bool {
        self.satellite
    }

    /// This node's display name: configured name, else the machine hostname,
    /// else a generic label.
    pub fn display_node_name(&self) -> String {
        if !self.node_name.is_empty() {
            return self.node_name.clone();
        }
        env::var("HOSTNAME")
            .ok()
            .or_else(|| env::var("COMPUTERNAME").ok())
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| "node".to_string())
    }

    /// Switch into `--dev` mode: bind a random OS-assigned port and use a
    /// throwaway in-memory database that vanishes when the process exits.
    ///
    /// Dev mode serves the API with no authentication. It binds all
    /// interfaces so the UI can be reached from another machine; pass
    /// `local_only` (`--local`) to confine it to loopback.
    pub fn apply_dev_mode(&mut self, local_only: bool) -> Result<()> {
        self.host = if local_only { "127.0.0.1" } else { "0.0.0.0" }.to_string();
        self.port = 0;
        self.db_url = "sqlite::memory:".to_string();
        // An explicit allowed origin would pin CSRF/CORS to one origin,
        // which breaks browser access to the random dev port.
        self.allowed_origin = None;
        self.dev_mode = true;
        Ok(())
    }

    /// Refuse to start when the passwordless bearer token would be bound to
    /// a non-loopback interface: every host that can reach it would get
    /// owner-level API access. Dev mode ignores the token entirely, so the
    /// check does not apply there.
    pub fn check_local_token_bind(&self) -> Result<()> {
        if !self.dev_mode && self.local_token.is_some() && !is_loopback_host(&self.host) {
            bail!(
                "local mode requires a loopback host (got {:?}); refusing to start",
                self.host
            );
        }
        Ok(())
    }

    /// The bind address (`host:port`, with IPv6 hosts bracketed).
    pub fn bind_addr(&self) -> String {
        if self
            .host
            .parse::<std::net::IpAddr>()
            .is_ok_and(|ip| ip.is_ipv6())
        {
            format!("[{}]:{}", self.host, self.port)
        } else {
            format!("{}:{}", self.host, self.port)
        }
    }

    /// Whether the server runs in bundled local mode (fixed bearer token
    /// instead of interactive logins).
    pub fn is_local_mode(&self) -> bool {
        self.local_token.is_some()
    }
}

#[derive(Default)]
struct LegacyValues {
    values: BTreeMap<String, String>,
    env_file_found: bool,
    used: bool,
}

impl LegacyValues {
    fn collect() -> Self {
        let mut values = BTreeMap::new();
        let mut env_file_found = false;
        for path in ["/etc/devinorium/devinorium.env", ".env"] {
            if let Ok(text) = fs::read_to_string(path) {
                env_file_found = true;
                values.extend(parse_legacy_env(&text));
            }
        }
        for key in legacy_keys() {
            if let Ok(value) = env::var(key) {
                values.insert(key.to_string(), value);
            }
        }
        let used = !values.is_empty();
        Self {
            values,
            env_file_found,
            used,
        }
    }

    fn get(&self, key: &str) -> Option<String> {
        self.values
            .get(key)
            .cloned()
            .filter(|v| !v.trim().is_empty())
    }

    fn truthy(&self, key: &str) -> Option<bool> {
        self.get(key).map(|v| {
            matches!(
                v.trim().to_ascii_lowercase().as_str(),
                "1" | "true" | "yes" | "on"
            )
        })
    }

    fn keys(&self) -> Vec<String> {
        self.values.keys().cloned().collect()
    }
}

fn legacy_keys() -> &'static [&'static str] {
    &[
        "DEVINORIUM_HOST",
        "DEVINORIUM_PORT",
        "DEVINORIUM_SESSION_KEY",
        "DEVINORIUM_DB_URL",
        "DEVINORIUM_BOOTSTRAP_USERNAME",
        "DEVINORIUM_BOOTSTRAP_PASSWORD",
        "DEVINORIUM_DEFAULT_MODEL",
        "DEVINORIUM_TRUST_PROXY",
        "DEVINORIUM_MAX_BODY_BYTES",
        "DEVINORIUM_SECURE_COOKIE",
        "DEVINORIUM_ALLOWED_ORIGIN",
        "DEVINORIUM_PUSH_CONTACT",
        "DEVINORIUM_BROWSER_BINARY",
    ]
}

pub fn parse_legacy_env(text: &str) -> BTreeMap<String, String> {
    let mut out = BTreeMap::new();
    for (key, value) in dotenvy::from_read_iter(text.as_bytes()).flatten() {
        out.entry(key).or_insert(value);
    }
    out
}

impl StoredConfig {
    fn apply_legacy(&mut self, legacy: &LegacyValues) {
        if let Some(host) = legacy.get("DEVINORIUM_HOST") {
            self.host = host;
        }
        if let Some(port) = legacy
            .get("DEVINORIUM_PORT")
            .and_then(|v| v.parse::<u16>().ok())
        {
            self.port = port;
        }
        if let Some(key) = legacy.get("DEVINORIUM_SESSION_KEY").filter(|v| {
            v.len() >= 32 && *v != "change-me-to-a-long-random-secret-please-64-chars-min"
        }) {
            self.session_key = key;
        }
        if let Some(model) = legacy.get("DEVINORIUM_DEFAULT_MODEL") {
            self.default_model = model;
        }
        if let Some(v) = legacy.truthy("DEVINORIUM_TRUST_PROXY") {
            self.trust_proxy = v;
        }
        if let Some(v) = legacy
            .get("DEVINORIUM_MAX_BODY_BYTES")
            .and_then(|v| v.parse::<usize>().ok())
            .filter(|v| *v > 0)
        {
            self.max_body_bytes = v;
        }
        if let Some(v) = legacy.truthy("DEVINORIUM_SECURE_COOKIE") {
            self.secure_cookie = v;
        }
        if let Some(v) = legacy.get("DEVINORIUM_ALLOWED_ORIGIN") {
            self.allowed_origin = Some(v);
        }
        if let Some(v) = legacy.get("DEVINORIUM_PUSH_CONTACT") {
            self.push_contact = v;
        }
    }
}

fn existing_legacy_database(path: PathBuf) -> Option<PathBuf> {
    if path.is_file() {
        return Some(path);
    }
    if path.is_absolute() {
        return None;
    }
    let mut roots = vec![
        PathBuf::from("/var/lib/devinorium"),
        PathBuf::from("/home/devinorium"),
    ];
    if let Some(home) = default_home_dir() {
        roots.push(home);
    }
    roots
        .into_iter()
        .map(|root| root.join(&path))
        .find(|candidate| candidate.is_file())
}

fn copy_legacy_database(data_dir: &Path, legacy: &LegacyValues) -> Result<Option<PathBuf>> {
    let target = data_dir.join(DATABASE_FILE_NAME);
    if target.exists() {
        if fs::metadata(&target).map(|m| m.len()).unwrap_or(1) == 0 {
            let backup = data_dir.join("devinorium.empty-before-legacy-import.db");
            if backup.exists() {
                fs::remove_file(&target)?;
            } else {
                fs::rename(&target, backup)?;
            }
        } else {
            return Ok(None);
        }
    }
    let mut source = legacy
        .get("DEVINORIUM_DB_URL")
        .and_then(|url| crate::db::db_path_from_url(&url))
        .and_then(existing_legacy_database);
    if source.is_none() {
        source = existing_legacy_database(PathBuf::from("data").join(DATABASE_FILE_NAME));
    }
    let Some(source) = source else {
        return Ok(None);
    };
    let source_abs = source.canonicalize().unwrap_or_else(|_| source.clone());
    let target_abs = target
        .parent()
        .and_then(|p| p.canonicalize().ok())
        .map(|p| p.join(DATABASE_FILE_NAME))
        .unwrap_or_else(|| target.clone());
    if source_abs == target_abs {
        return Ok(None);
    }

    fs::copy(&source, &target).with_context(|| {
        format!(
            "copying existing database {} to {}",
            source.display(),
            target.display()
        )
    })?;
    for sidecar in ["wal", "shm"] {
        let from = sidecar_path(&source, sidecar);
        if from.is_file() {
            let to = sidecar_path(&target, sidecar);
            fs::copy(&from, &to).with_context(|| {
                format!(
                    "copying existing database sidecar {} to {}",
                    from.display(),
                    to.display()
                )
            })?;
        }
    }
    private_file(&target);
    Ok(Some(source))
}

fn sidecar_path(path: &Path, kind: &str) -> PathBuf {
    let name = path
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_else(|| DATABASE_FILE_NAME.into());
    path.with_file_name(format!("{name}-{kind}"))
}

fn read_stored_config(path: &Path) -> Result<StoredConfig> {
    let text = fs::read_to_string(path)
        .with_context(|| format!("reading configuration {}", path.display()))?;
    toml::from_str(&text).with_context(|| format!("parsing configuration {}", path.display()))
}

fn write_stored_config(path: &Path, config: &StoredConfig) -> Result<()> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }
    let text = toml::to_string_pretty(config)?;
    let mut tmp = tempfile::NamedTempFile::new_in(path.parent().unwrap_or_else(|| Path::new(".")))?;
    tmp.write_all(text.as_bytes())?;
    tmp.as_file().sync_all()?;
    private_file(tmp.path());
    tmp.persist(path)
        .map_err(|e| anyhow::anyhow!("writing {}: {}", path.display(), e.error))?;
    private_file(path);
    Ok(())
}

pub fn sqlite_url(path: &Path) -> String {
    let path = path.to_string_lossy().replace('\\', "/");
    format!("sqlite:{path}?mode=rwc")
}

fn platform_data_dir(name: &str) -> PathBuf {
    #[cfg(target_os = "windows")]
    {
        if let Some(base) = env::var_os("APPDATA").or_else(|| env::var_os("LOCALAPPDATA")) {
            return PathBuf::from(base).join(name);
        }
    }
    #[cfg(target_os = "macos")]
    {
        if let Some(home) = default_home_dir() {
            return home.join("Library").join("Application Support").join(name);
        }
    }
    #[cfg(all(unix, not(target_os = "macos")))]
    {
        if let Some(xdg) = env::var_os("XDG_DATA_HOME").filter(|p| !p.is_empty()) {
            return PathBuf::from(xdg).join(name);
        }
        if let Some(home) = default_home_dir() {
            return home.join(".local").join("share").join(name);
        }
    }
    env::current_dir()
        .unwrap_or_else(|_| PathBuf::from("."))
        .join("data")
}

pub fn default_data_dir() -> PathBuf {
    platform_data_dir("devinorium-server")
}

fn legacy_server_migration_needed(dir: &Path, legacy: &Path) -> bool {
    dir != legacy
        && legacy.join(CONFIG_FILE_NAME).is_file()
        && !dir.join(CONFIG_FILE_NAME).is_file()
        && !dir.join(DATABASE_FILE_NAME).exists()
}

fn migrate_legacy_server_data(dir: &Path, legacy: &Path) -> Result<()> {
    if !legacy_server_migration_needed(dir, legacy) {
        return Ok(());
    }

    fs::create_dir_all(dir)
        .with_context(|| format!("creating data directory {}", dir.display()))?;
    private_dir(dir);
    let _lock = crate::lock::BlockingFileLock::acquire(&dir.join(".migrate.lock"))?;
    if !legacy_server_migration_needed(dir, legacy) {
        return Ok(());
    }

    let mut copied = Vec::new();
    for name in [
        DATABASE_FILE_NAME,
        "devinorium.db-wal",
        "devinorium.db-shm",
        CONFIG_FILE_NAME,
    ] {
        let source = legacy.join(name);
        if !source.is_file() {
            continue;
        }
        let target = dir.join(name);
        let staging = dir.join(format!("{name}.migrate-copy"));
        fs::copy(&source, &staging).with_context(|| {
            format!(
                "copying existing server state {} to {}",
                source.display(),
                target.display()
            )
        })?;
        copied.push((staging, target));
    }
    for (staging, target) in copied {
        fs::rename(&staging, &target).with_context(|| {
            format!(
                "moving copied server state {} into {}",
                staging.display(),
                target.display()
            )
        })?;
    }
    Ok(())
}

pub(crate) fn is_loopback_host(host: &str) -> bool {
    // Accept bracketed IPv6 too; `bind_addr` tolerates either form.
    let host = host.trim_start_matches('[').trim_end_matches(']');
    if host.eq_ignore_ascii_case("localhost") {
        return true;
    }
    host.parse::<std::net::IpAddr>()
        .map(|ip| ip.is_loopback())
        .unwrap_or(false)
}

/// Read a boolean env flag: `1`, `true`, `yes`, `on` (any case) count as
/// enabled, everything else as off.
fn truthy_env(key: &str) -> bool {
    match env::var(key) {
        Ok(v) => matches!(
            v.trim().to_ascii_lowercase().as_str(),
            "1" | "true" | "yes" | "on"
        ),
        Err(_) => false,
    }
}

/// Parse the dev-mode CLI flags, returning `(dev_mode, local_only)`.
/// `--dev` (or `-dev`) enables dev mode on all interfaces; `--local` (or
/// `-local`) implies dev mode and confines it to loopback.
pub fn parse_dev_args<I, S>(args: I) -> (bool, bool)
where
    I: IntoIterator<Item = S>,
    S: AsRef<std::ffi::OsStr>,
{
    let parsed = parse_runtime_args(args);
    (parsed.dev_mode, parsed.local_only)
}

pub fn default_home_dir() -> Option<PathBuf> {
    // Prefer $HOME on Unix, $USERPROFILE on Windows.
    env::var_os("HOME")
        .or_else(|| env::var_os("USERPROFILE"))
        .map(PathBuf::from)
        .filter(|p| !p.as_os_str().is_empty())
}

fn rand_key(n: usize) -> Vec<u8> {
    use rand::RngCore;
    let mut buf = vec![0u8; n];
    rand::thread_rng().fill_bytes(&mut buf);
    buf
}

fn private_dir(path: &Path) {
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = fs::set_permissions(path, fs::Permissions::from_mode(0o700));
    }
}

pub(crate) fn private_file(path: &Path) {
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = fs::set_permissions(path, fs::Permissions::from_mode(0o600));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn loopback_detection_accepts_local_addresses() {
        assert!(is_loopback_host("127.0.0.1"));
        assert!(is_loopback_host("127.0.0.2"));
        assert!(is_loopback_host("::1"));
        assert!(is_loopback_host("localhost"));
        assert!(is_loopback_host("LOCALHOST"));
    }

    #[test]
    fn loopback_detection_rejects_remote_and_wildcard_addresses() {
        assert!(!is_loopback_host("0.0.0.0"));
        assert!(!is_loopback_host("::"));
        assert!(!is_loopback_host("192.168.1.10"));
        assert!(!is_loopback_host("example.com"));
        assert!(!is_loopback_host(""));
    }

    fn cfg_with(host: &str, token: Option<&str>, dev_mode: bool) -> Config {
        Config {
            host: host.into(),
            port: 7878,
            session_key: vec![0; 48],
            db_url: "sqlite::memory:".into(),
            bootstrap_username: "owner".into(),
            bootstrap_password: "x".into(),
            home_dir: PathBuf::from("."),
            default_model: "m".into(),
            trust_proxy: false,
            max_body_bytes: 1024,
            secure_cookie: false,
            allowed_origin: None,
            local_token: token.map(str::to_string),
            tailscale_bin: "tailscale".into(),
            dev_mode,
            push_contact: "mailto:devinorium@localhost".into(),
            satellite: false,
            node_name: String::new(),
            stdin_eof_wait_for_runs: false,
        }
    }

    #[test]
    fn local_token_bind_check_rejects_public_host() {
        assert!(cfg_with("0.0.0.0", Some("tok"), false)
            .check_local_token_bind()
            .is_err());
    }

    #[test]
    fn local_token_bind_check_allows_loopback_dev_and_no_token() {
        assert!(cfg_with("127.0.0.1", Some("tok"), false)
            .check_local_token_bind()
            .is_ok());
        // Dev mode ignores the token, so a public bind is fine.
        assert!(cfg_with("0.0.0.0", Some("tok"), true)
            .check_local_token_bind()
            .is_ok());
        assert!(cfg_with("0.0.0.0", None, false)
            .check_local_token_bind()
            .is_ok());
    }

    #[test]
    fn satellite_flag_defaults_off() {
        assert!(!cfg_with("127.0.0.1", None, false).is_satellite());
        let mut cfg = cfg_with("0.0.0.0", None, false);
        cfg.satellite = true;
        assert!(cfg.is_satellite());
    }

    #[test]
    fn dev_args_parse_flag_combinations() {
        let parse = |args: &[&str]| parse_dev_args(args.iter().copied());
        assert_eq!(parse(&[]), (false, false));
        assert_eq!(parse(&["--dev"]), (true, false));
        assert_eq!(parse(&["-dev"]), (true, false));
        assert_eq!(parse(&["--local"]), (true, true));
        assert_eq!(parse(&["-local"]), (true, true));
        assert_eq!(parse(&["--dev", "--local"]), (true, true));
        assert_eq!(parse(&["-dev", "-local"]), (true, true));
        assert_eq!(parse(&["--other"]), (false, false));
    }

    #[test]
    fn runtime_args_parse_operational_options() {
        let args = parse_runtime_args([
            "--data-dir",
            "/tmp/data",
            "--host=0.0.0.0",
            "--port",
            "9000",
            "--satellite",
            "--node-name",
            "workstation",
        ]);
        assert_eq!(args.data_dir, Some(PathBuf::from("/tmp/data")));
        assert_eq!(args.host.as_deref(), Some("0.0.0.0"));
        assert_eq!(args.port, Some(9000));
        assert!(args.satellite);
        assert_eq!(args.node_name.as_deref(), Some("workstation"));
    }

    #[test]
    fn satellite_cli_options_win_over_legacy_environment() {
        let previous = env::var_os("DEVINORIUM_NODE_NAME");
        env::set_var("DEVINORIUM_NODE_NAME", "legacy-node");
        let cfg = Config::load(&RuntimeArgs {
            satellite: true,
            node_name: Some("cli-node".into()),
            ..RuntimeArgs::default()
        })
        .unwrap();
        match previous {
            Some(value) => env::set_var("DEVINORIUM_NODE_NAME", value),
            None => env::remove_var("DEVINORIUM_NODE_NAME"),
        }
        assert_eq!(cfg.node_name, "cli-node");
    }

    #[test]
    fn legacy_env_parser_reads_plain_exported_and_quoted_values() {
        let values = parse_legacy_env(
            "# comment\nDEVINORIUM_PORT=9000\nexport DEVINORIUM_HOST=0.0.0.0\nDEVINORIUM_ALLOWED_ORIGIN=\"https://example.test\"\nDEVINORIUM_BOOTSTRAP_PASSWORD=\"escaped \\$pa\\\"ss\"\n",
        );
        assert_eq!(values["DEVINORIUM_PORT"], "9000");
        assert_eq!(values["DEVINORIUM_HOST"], "0.0.0.0");
        assert_eq!(values["DEVINORIUM_ALLOWED_ORIGIN"], "https://example.test");
        assert_eq!(values["DEVINORIUM_BOOTSTRAP_PASSWORD"], "escaped $pa\"ss");
    }

    #[test]
    fn default_data_dir_uses_server_specific_name() {
        assert!(default_data_dir().ends_with("devinorium-server"));
    }

    #[test]
    fn server_data_migration_ignores_client_only_legacy_directory() {
        let dir = tempfile::tempdir().unwrap();
        let server = dir.path().join("devinorium-server");
        let legacy = dir.path().join("devinorium");
        std::fs::create_dir_all(&legacy).unwrap();
        std::fs::write(legacy.join(DATABASE_FILE_NAME), b"client database").unwrap();

        migrate_legacy_server_data(&server, &legacy).unwrap();

        assert!(!server.join(DATABASE_FILE_NAME).exists());
        assert!(!server.join(CONFIG_FILE_NAME).exists());
    }

    #[test]
    fn server_data_migration_copies_configured_legacy_install() {
        let dir = tempfile::tempdir().unwrap();
        let server = dir.path().join("devinorium-server");
        let legacy = dir.path().join("devinorium");
        std::fs::create_dir_all(&legacy).unwrap();
        std::fs::write(legacy.join(CONFIG_FILE_NAME), b"port = 7878").unwrap();
        std::fs::write(legacy.join(DATABASE_FILE_NAME), b"server database").unwrap();
        std::fs::write(legacy.join("devinorium.db-wal"), b"wal").unwrap();

        migrate_legacy_server_data(&server, &legacy).unwrap();

        assert_eq!(
            std::fs::read(server.join(CONFIG_FILE_NAME)).unwrap(),
            b"port = 7878"
        );
        assert_eq!(
            std::fs::read(server.join(DATABASE_FILE_NAME)).unwrap(),
            b"server database"
        );
        assert_eq!(
            std::fs::read(server.join("devinorium.db-wal")).unwrap(),
            b"wal"
        );
        assert!(legacy.join(CONFIG_FILE_NAME).is_file());
        assert!(legacy.join(DATABASE_FILE_NAME).is_file());
    }

    #[test]
    fn concurrent_server_data_migration_completes_without_staging_conflicts() {
        let dir = tempfile::tempdir().unwrap();
        let server = dir.path().join("devinorium-server");
        let legacy = dir.path().join("devinorium");
        std::fs::create_dir_all(&legacy).unwrap();
        std::fs::write(legacy.join(CONFIG_FILE_NAME), b"port = 7878").unwrap();
        std::fs::write(legacy.join(DATABASE_FILE_NAME), b"server database").unwrap();

        let mut threads = Vec::new();
        for _ in 0..6 {
            let server = server.clone();
            let legacy = legacy.clone();
            threads.push(std::thread::spawn(move || {
                migrate_legacy_server_data(&server, &legacy)
            }));
        }
        for thread in threads {
            thread.join().unwrap().unwrap();
        }

        assert_eq!(
            std::fs::read(server.join(DATABASE_FILE_NAME)).unwrap(),
            b"server database"
        );
        assert!(!server.join("devinorium.db.migrate-copy").exists());
    }

    #[test]
    fn server_data_migration_preserves_existing_new_server_state() {
        let dir = tempfile::tempdir().unwrap();
        let server = dir.path().join("devinorium-server");
        let legacy = dir.path().join("devinorium");
        std::fs::create_dir_all(&server).unwrap();
        std::fs::create_dir_all(&legacy).unwrap();
        std::fs::write(server.join(DATABASE_FILE_NAME), b"new database").unwrap();
        std::fs::write(legacy.join(CONFIG_FILE_NAME), b"port = 7878").unwrap();
        std::fs::write(legacy.join(DATABASE_FILE_NAME), b"old database").unwrap();

        migrate_legacy_server_data(&server, &legacy).unwrap();

        assert_eq!(
            std::fs::read(server.join(DATABASE_FILE_NAME)).unwrap(),
            b"new database"
        );
        assert!(!server.join(CONFIG_FILE_NAME).exists());
    }

    #[test]
    fn sqlite_url_uses_forward_slashes() {
        assert_eq!(
            sqlite_url(&Path::new("data").join(DATABASE_FILE_NAME)),
            "sqlite:data/devinorium.db?mode=rwc"
        );
    }

    #[test]
    fn first_run_writes_private_config_in_data_dir() {
        let dir = tempfile::tempdir().unwrap();
        let data_dir = dir.path().join("instance");
        std::fs::create_dir_all(&data_dir).unwrap();
        std::fs::write(data_dir.join(DATABASE_FILE_NAME), b"").unwrap();
        let cfg = Config::load(&RuntimeArgs {
            data_dir: Some(data_dir.clone()),
            ..RuntimeArgs::default()
        })
        .unwrap();
        let expected_host = env::var("DEVINORIUM_HOST")
            .ok()
            .filter(|v| !v.trim().is_empty())
            .unwrap_or_else(|| "127.0.0.1".into());
        let expected_port = env::var("DEVINORIUM_PORT")
            .ok()
            .and_then(|v| v.parse::<u16>().ok())
            .unwrap_or(7878);
        assert_eq!(cfg.host, expected_host);
        assert_eq!(cfg.port, expected_port);
        assert!(cfg.session_key.len() >= 32);
        assert!(data_dir.join(CONFIG_FILE_NAME).is_file());
        assert!(cfg.db_url.contains("devinorium.db"));
    }

    #[test]
    fn stored_config_is_reused_on_later_starts() {
        let dir = tempfile::tempdir().unwrap();
        let data_dir = dir.path().join("instance");
        let first = Config::load(&RuntimeArgs {
            data_dir: Some(data_dir.clone()),
            ..RuntimeArgs::default()
        })
        .unwrap();
        let second = Config::load(&RuntimeArgs {
            data_dir: Some(data_dir),
            ..RuntimeArgs::default()
        })
        .unwrap();
        assert_eq!(first.session_key, second.session_key);
        assert_eq!(first.port, second.port);
    }

    #[test]
    fn dev_mode_does_not_create_persistent_state() {
        let dir = tempfile::tempdir().unwrap();
        let data_dir = dir.path().join("instance");
        let cfg = Config::load(&RuntimeArgs {
            dev_mode: true,
            data_dir: Some(data_dir.clone()),
            ..RuntimeArgs::default()
        })
        .unwrap();
        assert!(cfg.dev_mode);
        assert_eq!(cfg.port, 0);
        assert_eq!(cfg.db_url, "sqlite::memory:");
        assert!(!data_dir.exists());
    }

    #[test]
    fn legacy_values_seed_stored_config() {
        let mut values = BTreeMap::new();
        values.insert("DEVINORIUM_HOST".to_string(), "0.0.0.0".to_string());
        values.insert("DEVINORIUM_PORT".to_string(), "9000".to_string());
        values.insert(
            "DEVINORIUM_SESSION_KEY".to_string(),
            "a-legacy-key-with-more-than-32-characters".to_string(),
        );
        values.insert("DEVINORIUM_SECURE_COOKIE".to_string(), "true".to_string());
        values.insert(
            "DEVINORIUM_ALLOWED_ORIGIN".to_string(),
            "https://devinorium.example".to_string(),
        );
        let legacy = LegacyValues {
            values,
            env_file_found: true,
            used: true,
        };
        let mut stored = StoredConfig::default();
        stored.apply_legacy(&legacy);
        assert_eq!(stored.host, "0.0.0.0");
        assert_eq!(stored.port, 9000);
        assert_eq!(
            stored.session_key,
            "a-legacy-key-with-more-than-32-characters"
        );
        assert!(stored.secure_cookie);
        assert_eq!(
            stored.allowed_origin.as_deref(),
            Some("https://devinorium.example")
        );
    }

    #[test]
    fn legacy_database_copy_includes_sqlite_sidecars() {
        let dir = tempfile::tempdir().unwrap();
        let source_dir = dir.path().join("old");
        let target_dir = dir.path().join("new");
        std::fs::create_dir_all(&source_dir).unwrap();
        std::fs::create_dir_all(&target_dir).unwrap();
        let source = source_dir.join(DATABASE_FILE_NAME);
        std::fs::write(&source, b"database").unwrap();
        std::fs::write(sidecar_path(&source, "wal"), b"wal").unwrap();
        std::fs::write(sidecar_path(&source, "shm"), b"shm").unwrap();
        let mut values = BTreeMap::new();
        values.insert("DEVINORIUM_DB_URL".to_string(), sqlite_url(&source));
        let legacy = LegacyValues {
            values,
            env_file_found: true,
            used: true,
        };
        let copied = copy_legacy_database(&target_dir, &legacy).unwrap();
        assert_eq!(copied, Some(source));
        let target = target_dir.join(DATABASE_FILE_NAME);
        assert_eq!(std::fs::read(&target).unwrap(), b"database");
        assert_eq!(std::fs::read(sidecar_path(&target, "wal")).unwrap(), b"wal");
        assert_eq!(std::fs::read(sidecar_path(&target, "shm")).unwrap(), b"shm");
    }

    #[test]
    fn legacy_database_copy_replaces_only_empty_targets() {
        let dir = tempfile::tempdir().unwrap();
        let source_dir = dir.path().join("old");
        let target_dir = dir.path().join("new");
        std::fs::create_dir_all(&source_dir).unwrap();
        std::fs::create_dir_all(&target_dir).unwrap();
        let source = source_dir.join(DATABASE_FILE_NAME);
        std::fs::write(&source, b"database").unwrap();
        let target = target_dir.join(DATABASE_FILE_NAME);
        std::fs::write(&target, b"").unwrap();
        let mut values = BTreeMap::new();
        values.insert("DEVINORIUM_DB_URL".to_string(), sqlite_url(&source));
        let legacy = LegacyValues {
            values,
            env_file_found: true,
            used: true,
        };

        let copied = copy_legacy_database(&target_dir, &legacy).unwrap();
        assert_eq!(copied, Some(source));
        assert_eq!(std::fs::read(&target).unwrap(), b"database");
        assert!(target_dir
            .join("devinorium.empty-before-legacy-import.db")
            .is_file());
    }

    #[test]
    fn stored_config_round_trips_without_leaking_defaults() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join(CONFIG_FILE_NAME);
        let stored = StoredConfig::default();
        write_stored_config(&path, &stored).unwrap();
        let loaded = read_stored_config(&path).unwrap();
        assert_eq!(loaded.port, stored.port);
        assert_eq!(loaded.session_key, stored.session_key);
    }
}
