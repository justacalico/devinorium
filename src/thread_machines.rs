use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::sync::{Arc, Mutex as StdMutex, Weak};
use std::time::Duration;

use anyhow::bail;
use once_cell::sync::Lazy;
use tokio::sync::Mutex;

use crate::db::{ProjectRow, ThreadRow};
use crate::git::clone::{clone_auth, parse_remote_url, run_git_clone, split_url_credentials};
use crate::node_client::GitBackend;
use crate::AppState;

pub const THREAD_NODE_LOCAL: &str = "local";

static THREAD_MIRROR_LOCKS: Lazy<StdMutex<HashMap<String, Weak<Mutex<()>>>>> =
    Lazy::new(|| StdMutex::new(HashMap::new()));

fn thread_mirror_lock(thread_id: &str) -> Arc<Mutex<()>> {
    let mut map = THREAD_MIRROR_LOCKS.lock().expect("thread mirror locks");
    if let Some(lock) = map.get(thread_id).and_then(Weak::upgrade) {
        return lock;
    }
    if map.len() >= 4096 {
        map.retain(|_, v| v.strong_count() > 0);
    }
    let lock = Arc::new(Mutex::new(()));
    map.insert(thread_id.to_string(), Arc::downgrade(&lock));
    lock
}

pub struct ExecutionProject {
    pub node: Option<crate::db::federation_nodes::FederationNodeRow>,
    pub path: PathBuf,
    pub mirrored: bool,
}

pub fn valid_thread_node_selection(selection: &str) -> bool {
    selection == THREAD_NODE_LOCAL
        || (!selection.is_empty()
            && selection.len() <= 128
            && selection
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_'))
}

pub async fn selected_node(
    state: &AppState,
    selection: Option<&str>,
) -> anyhow::Result<Option<crate::db::federation_nodes::FederationNodeRow>> {
    match selection.map(str::trim).filter(|s| !s.is_empty()) {
        None | Some(THREAD_NODE_LOCAL) => Ok(None),
        Some(id) => {
            let node = state
                .db
                .get_federation_node(id)
                .await?
                .ok_or_else(|| anyhow::anyhow!("selected machine is no longer paired"))?;
            Ok(Some(node))
        }
    }
}

fn same_machine(selection: Option<&str>, project: &ProjectRow) -> bool {
    match selection.map(str::trim).filter(|s| !s.is_empty()) {
        None => true,
        Some(THREAD_NODE_LOCAL) => project.node_id.is_none(),
        Some(id) => project.node_id.as_deref() == Some(id),
    }
}

fn local_mirror_root(state: &AppState) -> PathBuf {
    state
        .config
        .home_dir
        .join(".devinorium")
        .join("thread-mirrors")
}

async fn clone_local_mirror(
    state: &AppState,
    user_id: i64,
    remote_url: &str,
) -> anyhow::Result<PathBuf> {
    let parsed = parse_remote_url(remote_url)?;
    let root = local_mirror_root(state);
    let target = root
        .join(&parsed.platform)
        .join(&parsed.owner)
        .join(&parsed.repo);
    if tokio::fs::try_exists(&target).await.unwrap_or(false) {
        if matches!(
            state.git.repo_status(&target, false).await,
            Ok(status) if status.is_repo
        ) {
            return Ok(target);
        }
        bail!("thread mirror target already exists and is not a repository");
    }
    if let Some(parent) = target.parent() {
        tokio::fs::create_dir_all(parent).await?;
    }
    let Some(git_bin) = state.git.binary().map(|b| b.to_path_buf()) else {
        bail!("git support is not enabled on this server");
    };
    let mut cmd = tokio::process::Command::new(git_bin);
    cmd.env("LC_ALL", "C")
        .env("GCM_INTERACTIVE", "never")
        .env("GIT_TERMINAL_PROMPT", "0")
        .env("SSH_ASKPASS_REQUIRE", "never")
        .env("GIT_ASKPASS", "false")
        .env("HOME", &state.config.home_dir)
        .stdout(Stdio::null())
        .stderr(Stdio::piped())
        .arg("clone")
        .arg("--");
    let (clone_url, url_auth) = split_url_credentials(&parsed.clean_url);
    let host_auth = clone_auth(&state.git_remote, user_id, true, &parsed).await;
    let auth = url_auth.or(host_auth);
    cmd.arg(&clone_url).arg(&target);
    if let Some(header) = &auth {
        let scheme = if clone_url.starts_with("http://") {
            "http"
        } else {
            "https"
        };
        cmd.env("GIT_CONFIG_COUNT", "1")
            .env(
                "GIT_CONFIG_KEY_0",
                format!("http.{scheme}://{}/.extraHeader", parsed.host_with_port),
            )
            .env("GIT_CONFIG_VALUE_0", header);
    }
    if let Err(e) = run_git_clone(&mut cmd, Duration::from_secs(300)).await {
        let _ = tokio::fs::remove_dir_all(&target).await;
        return Err(e.into());
    }
    Ok(tokio::fs::canonicalize(&target).await.unwrap_or(target))
}

async fn create_mirror(
    state: &AppState,
    user_id: i64,
    thread: &ThreadRow,
    project: &ProjectRow,
    destination: Option<&crate::db::federation_nodes::FederationNodeRow>,
) -> anyhow::Result<PathBuf> {
    let source = crate::node_client::git_backend_for_project(state, project).await?;
    let remote_url = source
        .remote_url(Path::new(&project.path))
        .await
        .map_err(|e| anyhow::anyhow!("could not read the project remote: {e}"))?;
    if remote_url.trim().is_empty() {
        bail!("this project needs a git remote before it can run on another machine");
    }

    let parsed = parse_remote_url(remote_url.trim())?;
    let (_, url_auth) = split_url_credentials(&parsed.clean_url);
    let auth_header = if url_auth.is_some() {
        None
    } else {
        clone_auth(&state.git_remote, user_id, true, &parsed).await
    };
    let path = match destination {
        Some(node) => {
            let client = crate::node_client::NodeClient::for_node(state, node)
                .ok_or_else(|| anyhow::anyhow!("selected machine has no pairing credential"))?;
            PathBuf::from(
                client
                    .ensure_clone_repo(remote_url.trim(), auth_header.as_deref())
                    .await?,
            )
        }
        None => clone_local_mirror(state, user_id, remote_url.trim()).await?,
    };
    state
        .db
        .update_thread_mirror_path(&thread.id, user_id, &path.to_string_lossy())
        .await?;
    Ok(path)
}

pub async fn execution_project(
    state: &AppState,
    user_id: i64,
    thread: &ThreadRow,
    project: &ProjectRow,
) -> anyhow::Result<ExecutionProject> {
    let selection = thread.node_id.as_deref();
    if same_machine(selection, project) {
        let node = match project.node_id.as_deref() {
            Some(id) => Some(state.db.get_federation_node(id).await?.ok_or_else(|| {
                anyhow::anyhow!("project is bound to a machine that is no longer paired")
            })?),
            None => None,
        };
        return Ok(ExecutionProject {
            node,
            path: PathBuf::from(&project.path),
            mirrored: false,
        });
    }

    let node = selected_node(state, selection).await?;
    if let Some(path) = thread
        .mirror_path
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        return Ok(ExecutionProject {
            node,
            path: PathBuf::from(path),
            mirrored: true,
        });
    }
    let lock = thread_mirror_lock(&thread.id);
    let _guard = lock.lock().await;
    if let Some(fresh) = state.db.get_thread(&thread.id, user_id).await? {
        if let Some(path) = fresh
            .mirror_path
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
        {
            return Ok(ExecutionProject {
                node,
                path: PathBuf::from(path),
                mirrored: true,
            });
        }
    }
    let path = create_mirror(state, user_id, thread, project, node.as_ref()).await?;
    Ok(ExecutionProject {
        node,
        path,
        mirrored: true,
    })
}

pub async fn git_backend_for_execution(
    state: &AppState,
    target: &ExecutionProject,
) -> anyhow::Result<GitBackend> {
    match &target.node {
        Some(node) => {
            let client = crate::node_client::NodeClient::for_node(state, node)
                .ok_or_else(|| anyhow::anyhow!("selected machine has no pairing credential"))?;
            Ok(GitBackend::Remote(crate::node_client::RemoteGit::new(
                client,
            )))
        }
        None => Ok(GitBackend::Local(state.git.clone())),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn validates_thread_machine_selection() {
        assert!(valid_thread_node_selection("local"));
        assert!(valid_thread_node_selection(
            "550e8400-e29b-41d4-a716-446655440000"
        ));
        assert!(!valid_thread_node_selection(""));
        assert!(!valid_thread_node_selection("bad/machine"));
        assert!(!valid_thread_node_selection("bad machine"));
    }
}
