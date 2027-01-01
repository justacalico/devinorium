mod bootstrap;
mod exec;
mod image;
pub(crate) mod incus;
mod limits;

pub mod lifecycle;

use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

pub use bootstrap::prepare;
pub use exec::IsolatedLaunch;
pub use incus::{IncusCli, Probe};

pub const HOST: &str = "host";
pub const ISOLATED: &str = "isolated";
pub const CANNOT_RUN: &str = "this machine cannot run isolated workspaces.";
pub const DISABLED: &str = "isolated workspaces are disabled";
pub const AT_CAPACITY: &str = "Isolated workspaces are at capacity on this machine.";
pub const PROVIDER_UNSUPPORTED: &str = "this provider cannot run isolated";
pub const START_NEW_THREAD: &str = "Start a new thread on a Linux machine.";
pub const NEEDS_LINUX: &str = "Needs a Linux machine with Incus.";
pub const SESSION_HINT: &str =
    "You are in an isolated Linux workspace. If a tool is missing, install it. Do not wait for a password.";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DestroyReason {
    ThreadDelete,
    ProjectDelete,
    WorktreeCleanup,
    SwitchHost,
    ReconcileOrphan,
    EmptyThread,
}

impl DestroyReason {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::ThreadDelete => "thread_delete",
            Self::ProjectDelete => "project_delete",
            Self::WorktreeCleanup => "worktree_cleanup",
            Self::SwitchHost => "switch_host",
            Self::ReconcileOrphan => "reconcile_orphan",
            Self::EmptyThread => "empty_thread",
        }
    }
}

pub fn resolve_create_isolation(
    enabled: bool,
    default_isolation: &str,
    requested: Option<&str>,
    node_incus: bool,
) -> Result<&'static str, &'static str> {
    if !enabled {
        return Ok(HOST);
    }
    let requested = requested.map(str::trim).filter(|s| !s.is_empty());
    let explicit = requested == Some(ISOLATED);
    let want = match requested {
        Some(HOST) => return Ok(HOST),
        Some(ISOLATED) => true,
        Some(_) => return Err("invalid isolation"),
        None => default_isolation == ISOLATED,
    };
    if !want {
        return Ok(HOST);
    }
    if node_incus {
        Ok(ISOLATED)
    } else if explicit {
        Err(CANNOT_RUN)
    } else {
        Ok(HOST)
    }
}

pub fn filter_mcp(servers: &mut Vec<crate::mcp::McpServerConfig>) {
    servers.retain(|server| {
        if server.command.trim() == crate::mcp::BUILTIN_ORCHESTRATOR_COMMAND {
            return true;
        }
        if server.transport == "stdio" {
            return false;
        }
        if matches!(server.transport.as_str(), "http" | "sse") {
            return !loopback_url(&server.url);
        }
        true
    });
}

pub fn retarget_builtin(servers: &mut [crate::mcp::McpServerConfig], url: &str) {
    for server in servers {
        if server.name != crate::mcp::BUILTIN_ORCHESTRATOR_NAME {
            continue;
        }
        server.command = exec::ORCHESTRATOR_BIN.to_string();
        server.args = vec!["orchestrator-mcp".into()];
        server.env.insert(
            crate::mcp::ORCHESTRATION_URL_ENV.to_string(),
            url.to_string(),
        );
    }
}

fn loopback_url(url: &str) -> bool {
    let Ok(parsed) = reqwest::Url::parse(url) else {
        return false;
    };
    matches!(
        parsed.host_str(),
        Some("localhost") | Some("127.0.0.1") | Some("::1") | Some("[::1]")
    )
}

fn paths() -> &'static Mutex<HashSet<PathBuf>> {
    static PATHS: OnceLock<Mutex<HashSet<PathBuf>>> = OnceLock::new();
    PATHS.get_or_init(|| Mutex::new(HashSet::new()))
}

pub fn register_isolated_cwd(path: &Path) {
    if path.as_os_str().is_empty() {
        return;
    }
    if let Ok(mut guard) = paths().lock() {
        guard.insert(path.to_path_buf());
    }
}

pub fn unregister_isolated_cwd(path: &Path) {
    if let Ok(mut guard) = paths().lock() {
        guard.remove(path);
    }
}

fn thread_paths() -> &'static Mutex<HashMap<String, PathBuf>> {
    static PATHS: OnceLock<Mutex<HashMap<String, PathBuf>>> = OnceLock::new();
    PATHS.get_or_init(|| Mutex::new(HashMap::new()))
}

pub fn register_thread_cwd(thread_id: &str, path: &Path) {
    register_isolated_cwd(path);
    if thread_id.is_empty() {
        return;
    }
    if let Ok(mut guard) = thread_paths().lock() {
        if let Some(previous) = guard.insert(thread_id.to_string(), path.to_path_buf()) {
            if previous != path {
                unregister_isolated_cwd(&previous);
            }
        }
    }
}

pub fn unregister_thread_cwd(thread_id: &str) {
    let Some(path) = thread_paths()
        .lock()
        .ok()
        .and_then(|mut guard| guard.remove(thread_id))
    else {
        return;
    };
    unregister_isolated_cwd(&path);
}

pub fn cwd_is_isolated(cwd: &Path) -> bool {
    let Ok(guard) = paths().lock() else {
        return false;
    };
    guard
        .iter()
        .any(|registered| cwd == registered || cwd.starts_with(registered))
}

fn vnc_ports() -> &'static Mutex<HashMap<String, u16>> {
    static PORTS: OnceLock<Mutex<HashMap<String, u16>>> = OnceLock::new();
    PORTS.get_or_init(|| Mutex::new(HashMap::new()))
}

pub fn remember_vnc(thread_id: &str, port: u16) {
    if let Ok(mut guard) = vnc_ports().lock() {
        guard.insert(thread_id.to_string(), port);
    }
}

pub fn vnc_port(thread_id: &str) -> Option<u16> {
    vnc_ports()
        .lock()
        .ok()
        .and_then(|guard| guard.get(thread_id).copied())
}

pub fn forget_vnc(thread_id: &str) {
    if let Ok(mut guard) = vnc_ports().lock() {
        guard.remove(thread_id);
    }
}

fn viewers() -> &'static Mutex<HashMap<String, Instant>> {
    static VIEWERS: OnceLock<Mutex<HashMap<String, Instant>>> = OnceLock::new();
    VIEWERS.get_or_init(|| Mutex::new(HashMap::new()))
}

pub fn note_display_view(thread_id: &str) {
    if let Ok(mut guard) = viewers().lock() {
        guard.insert(thread_id.to_string(), Instant::now());
    }
}

pub fn display_fresh(thread_id: &str) -> bool {
    viewers()
        .lock()
        .ok()
        .and_then(|guard| guard.get(thread_id).copied())
        .is_some_and(|seen| seen.elapsed() < Duration::from_secs(15))
}

pub(crate) fn local_client() -> IncusCli {
    IncusCli::from_env()
}

pub async fn local_probe() -> Probe {
    incus::cached_probe().await
}

pub async fn local_incus() -> bool {
    local_probe().await.incus
}

pub fn display_path(host_work: &Path, host_file: &Path) -> Option<PathBuf> {
    host_file
        .strip_prefix(host_work)
        .ok()
        .map(|rel| PathBuf::from(exec::CONTAINER_CWD).join(rel))
}

pub async fn publish_config(
    thread_id: &str,
    host_dir: &Path,
    container_dir: &str,
) -> anyhow::Result<()> {
    incus::push_dir(&local_client(), thread_id, host_dir, container_dir)
        .await
        .map_err(|err| anyhow::anyhow!(err.message))
}

pub async fn shell_command(thread_id: &str) -> (String, Vec<String>) {
    let name = exec::container_name(thread_id);
    let env = vec![
        ("HOME".into(), "/home/agent".into()),
        ("USER".into(), exec::AGENT_USER.into()),
        ("SHELL".into(), "/bin/bash".into()),
        ("TERM".into(), "xterm-256color".into()),
    ];
    let mut args = exec::exec_prefix(&name, exec::CONTAINER_CWD, &env, None);
    args.push("/bin/bash".into());
    if incus::incus_needs_sudo().await {
        let mut sudo_args = vec!["-n".into(), "incus".into()];
        sudo_args.extend(args);
        ("sudo".into(), sudo_args)
    } else {
        ("incus".into(), args)
    }
}

pub async fn kill_agent(thread_id: &str) {
    let client = local_client();
    let _ = incus::kill_agent_processes(&client, thread_id).await;
    incus::restore_display(&client, thread_id).await;
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::mcp::McpServerConfig;
    use std::collections::BTreeMap;

    fn server(name: &str, transport: &str, command: &str, url: &str) -> McpServerConfig {
        McpServerConfig {
            name: name.into(),
            enabled: true,
            transport: transport.into(),
            command: command.into(),
            args: Vec::new(),
            env: BTreeMap::new(),
            url: url.into(),
            headers: BTreeMap::new(),
        }
    }

    #[test]
    fn create_rule_stays_on_the_resolved_node() {
        assert_eq!(
            resolve_create_isolation(false, ISOLATED, Some(ISOLATED), true).unwrap(),
            HOST
        );
        assert_eq!(
            resolve_create_isolation(true, ISOLATED, None, true).unwrap(),
            ISOLATED
        );
        assert_eq!(
            resolve_create_isolation(true, ISOLATED, Some(HOST), true).unwrap(),
            HOST
        );
        assert_eq!(
            resolve_create_isolation(true, HOST, Some(ISOLATED), false).unwrap_err(),
            CANNOT_RUN
        );
        assert_eq!(
            resolve_create_isolation(true, ISOLATED, None, false).unwrap(),
            HOST
        );
    }

    #[test]
    fn isolated_mcp_drops_host_stdio_and_loopback() {
        let mut servers = vec![
            server(
                "devinorium-orchestrator",
                "stdio",
                crate::mcp::BUILTIN_ORCHESTRATOR_COMMAND,
                "",
            ),
            server("blender", "stdio", "blender", ""),
            server("local", "http", "", "http://127.0.0.1:9999/mcp"),
            server("remote", "http", "", "https://example.com/mcp"),
        ];
        filter_mcp(&mut servers);
        assert_eq!(servers.len(), 2);
        assert_eq!(servers[0].name, "devinorium-orchestrator");
        assert_eq!(servers[1].name, "remote");
        retarget_builtin(
            &mut servers,
            "http://127.0.0.1:9/api/internal/orchestration/call",
        );
        assert_eq!(servers[0].command, exec::ORCHESTRATOR_BIN);
        assert_eq!(
            servers[0]
                .env
                .get(crate::mcp::ORCHESTRATION_URL_ENV)
                .map(String::as_str),
            Some("http://127.0.0.1:9/api/internal/orchestration/call")
        );
    }

    #[test]
    fn registered_worktree_is_isolated() {
        let path = PathBuf::from("/tmp/devinorium-isolated-test-work");
        register_isolated_cwd(&path);
        assert!(cwd_is_isolated(&path));
        assert!(cwd_is_isolated(&path.join("src")));
        unregister_isolated_cwd(&path);
        assert!(!cwd_is_isolated(&path));
    }
}
