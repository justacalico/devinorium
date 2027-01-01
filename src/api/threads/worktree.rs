//! Auto worktree creation for threads.
//!
//! Every operation goes through a [`GitBackend`] plus (for node-bound
//! threads) a [`NodeClient`] for filesystem checks, so worktrees work the
//! same whether the repo is local or on a paired satellite.

use std::collections::HashSet;
use std::path::{Path, PathBuf};

use crate::api::settings;
use crate::db::{ProjectRow, ThreadRow, UserRow};
use crate::git::service::worktree as wt;
use crate::git::GitError;
use crate::node_client::{GitBackend, NodeClient, RemoteGit};
use crate::AppState;

/// The git backend for a thread's project plus the node client when the
/// project lives on a satellite.
pub(crate) struct Target {
    pub(crate) git: GitBackend,
    pub(crate) node: Option<NodeClient>,
    pub(crate) node_id: Option<String>,
}

impl Target {
    pub(crate) fn is_remote(&self) -> bool {
        self.node.is_some()
    }
}

async fn target_for_execution(
    state: &AppState,
    execution: &crate::thread_machines::ExecutionProject,
) -> anyhow::Result<Target> {
    match &execution.node {
        Some(node) => {
            let Some(client) = NodeClient::for_node(state, node) else {
                anyhow::bail!("node has no pairing credential");
            };
            Ok(Target {
                git: GitBackend::Remote(RemoteGit::new(client.clone())),
                node: Some(client),
                node_id: Some(node.id.clone()),
            })
        }
        None => Ok(Target {
            git: GitBackend::Local(state.git.clone()),
            node: None,
            node_id: None,
        }),
    }
}

pub(crate) async fn target_for_thread_execution(
    state: &AppState,
    user_id: i64,
    thread: &ThreadRow,
    project: &ProjectRow,
) -> anyhow::Result<(Target, PathBuf)> {
    let execution =
        crate::thread_machines::execution_project(state, user_id, thread, project).await?;
    let path = execution.path.clone();
    Ok((target_for_execution(state, &execution).await?, path))
}

/// Resolve the backend pair for a project. `Ok(None)` keeps the caller on
/// the local service.
async fn target_for(state: &AppState, project: &ProjectRow) -> anyhow::Result<Target> {
    match crate::node_client::bound_node(state, project).await {
        Ok(Some(node)) => {
            let Some(client) = NodeClient::for_node(state, &node) else {
                anyhow::bail!("node has no pairing credential");
            };
            Ok(Target {
                git: GitBackend::Remote(RemoteGit::new(client.clone())),
                node: Some(client),
                node_id: Some(node.id.clone()),
            })
        }
        Ok(None) => Ok(Target {
            git: GitBackend::Local(state.git.clone()),
            node: None,
            node_id: None,
        }),
        Err(e) => Err(e),
    }
}

/// Stat a path wherever it lives. Returns `(exists, is_dir, is_symlink,
/// canonical, mtime_secs)`.
pub(crate) async fn fs_stat(
    target: &Target,
    path: &Path,
) -> (bool, bool, bool, Option<PathBuf>, Option<i64>) {
    match &target.node {
        Some(client) => {
            let raw = path.to_string_lossy().to_string();
            match client.fs_stat(None, std::slice::from_ref(&raw)).await {
                Ok(mut map) => match map.remove(&raw) {
                    Some(s) => (
                        s.exists,
                        s.is_dir,
                        s.is_symlink,
                        s.canonical.map(PathBuf::from),
                        s.modified,
                    ),
                    None => (false, false, false, None, None),
                },
                Err(_) => (false, false, false, None, None),
            }
        }
        None => {
            let meta = tokio::fs::symlink_metadata(path).await;
            match meta {
                Ok(m) => {
                    let canon = tokio::fs::canonicalize(path).await.ok();
                    let modified = m
                        .modified()
                        .ok()
                        .and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok())
                        .map(|d| d.as_secs() as i64);
                    (
                        true,
                        m.is_dir(),
                        m.file_type().is_symlink(),
                        canon,
                        modified,
                    )
                }
                Err(_) => (false, false, false, None, None),
            }
        }
    }
}

/// Canonicalize a path on its host filesystem, falling back to the input.
pub(crate) async fn fs_canonicalize(target: &Target, path: &Path) -> PathBuf {
    fs_stat(target, path)
        .await
        .3
        .unwrap_or_else(|| path.to_path_buf())
}

/// Whether the path is a real (non-symlink) directory on its host.
pub(crate) async fn fs_is_real_dir(target: &Target, path: &Path) -> bool {
    let (exists, is_dir, is_symlink, _, _) = fs_stat(target, path).await;
    exists && is_dir && !is_symlink
}

/// Whether the path is a symlink on its host.
async fn fs_is_symlink(target: &Target, path: &Path) -> bool {
    fs_stat(target, path).await.2
}

/// Recursive directory removal on whichever host holds the path.
pub(crate) async fn fs_remove_dir(target: &Target, path: &Path) -> bool {
    match &target.node {
        Some(client) => {
            let (Some(parent), Some(name)) = (path.parent(), path.file_name()) else {
                return false;
            };
            let root = parent.to_string_lossy().to_string();
            let leaf = name.to_string_lossy().to_string();
            client.fs_delete(Some(&root), &leaf).await.is_ok()
        }
        None => tokio::fs::remove_dir_all(path).await.is_ok(),
    }
}

/// The directory managed worktrees are created under: the configured
/// worktree root locally, the repo's parent directory on a satellite.
pub(crate) fn worktree_repo_lock_key(target: &Target, repo_path: &Path) -> String {
    format!(
        "repo:{}:{}",
        target.node_id.as_deref().unwrap_or("local"),
        repo_path.to_string_lossy()
    )
}

pub(crate) async fn worktree_root(
    target: &Target,
    state: &AppState,
    user_id: i64,
    toplevel: &Path,
) -> anyhow::Result<PathBuf> {
    if target.is_remote() {
        return Ok(toplevel.parent().unwrap_or(toplevel).to_path_buf());
    }
    settings::worktree_root(state, user_id).await
}

/// Git repositories always run in a managed worktree. Folders without a
/// `.git` directory stay on the project path.
pub(crate) async fn env_mode_for_project(state: &AppState, project: &ProjectRow) -> String {
    let path = PathBuf::from(&project.path);
    let target = match target_for(state, project).await {
        Ok(t) => t,
        Err(_) => return "local".into(),
    };
    match target.git.repo_status(&path, true).await {
        Ok(s) if s.is_repo => "worktree".into(),
        _ => "local".into(),
    }
}

async fn persist_env_mode(state: &AppState, user: &UserRow, thread: &mut ThreadRow, mode: &str) {
    if thread.env_mode == mode {
        return;
    }
    thread.env_mode = mode.into();
    if let Err(e) = state
        .db
        .update_thread_env_mode(&thread.id, user.id, mode)
        .await
    {
        tracing::warn!(error = %e, thread = %thread.id, mode, "failed to persist env mode");
    }
}

/// If the thread's project is a git repo and has no worktree yet, create one
/// under the project's managed worktree directory and persist it to the
/// thread row. Non-git projects stay in local mode.
///
/// Returns `Ok(true)` when worktree mode changed back to local before or
/// during setup. Returns an error when a worktree is needed but cannot be created.
pub(crate) async fn ensure_thread_worktree(
    state: &AppState,
    user: &UserRow,
    thread: &mut ThreadRow,
) -> anyhow::Result<bool> {
    if thread.project_id.is_none() {
        let changed = thread.env_mode != "local";
        persist_env_mode(state, user, thread, "local").await;
        return Ok(changed);
    }
    if thread.env_mode == "local" {
        return Ok(false);
    }
    persist_env_mode(state, user, thread, "worktree").await;
    // Cleanup takes this same lock before removing a checkout. Even the fast
    // path must pass through it, or a send can slip between the janitor's
    // inspection and removal.
    let lock = state.git.worktree_creation_lock(&thread.id).await;
    let _guard = lock.lock().await;

    // Another request may have won the race while we waited; refresh from DB.
    if let Some(fresh) = state.db.get_thread(&thread.id, user.id).await? {
        if fresh.env_mode != "worktree" {
            *thread = fresh;
            return Ok(thread.env_mode == "local");
        }
        *thread = fresh;
        persist_env_mode(state, user, thread, "worktree").await;
    }

    let Some(project_id) = thread.project_id else {
        persist_env_mode(state, user, thread, "local").await;
        return Ok(true);
    };
    let project = match state.db.get_project(project_id, user.id).await? {
        Some(p) => p,
        None => {
            persist_env_mode(state, user, thread, "local").await;
            return Ok(true);
        }
    };
    let (target, project_path) =
        target_for_thread_execution(state, user.id, thread, &project).await?;

    if let Some(recorded) = thread
        .worktree_path
        .as_deref()
        .filter(|path| !path.is_empty())
    {
        let (exists, is_dir, is_symlink, _, _) = fs_stat(&target, Path::new(recorded)).await;
        if exists && is_dir && !is_symlink && thread.worktree_state != "deleted" {
            return Ok(false);
        }
        if exists && thread.worktree_state != "deleted" {
            anyhow::bail!("worktree path is not a real directory");
        }
        if !exists {
            let _ = target.git.prune_worktrees(&project_path).await;
        }
    }

    let status = match target.git.repo_status(&project_path, true).await {
        Ok(s) if s.is_repo => s,
        Ok(_) => {
            persist_env_mode(state, user, thread, "local").await;
            return Ok(true);
        }
        Err(GitError::NotEnabled) => {
            persist_env_mode(state, user, thread, "local").await;
            return Ok(true);
        }
        Err(e) => return Err(e.into()),
    };

    let base = if status.branch.is_empty() {
        "HEAD".to_string()
    } else {
        status.branch
    };

    let worktree_root = worktree_root(&target, state, user.id, &status.toplevel).await?;

    // A root inside the repository would nest managed worktrees in the
    // working tree, where they show up as untracked noise and agent-visible
    // checkouts.
    let top_canon = if target.is_remote() {
        status.toplevel.clone()
    } else {
        status
            .toplevel
            .canonicalize()
            .unwrap_or_else(|_| status.toplevel.clone())
    };
    if worktree_root == top_canon || worktree_root.starts_with(&top_canon) {
        anyhow::bail!("worktree root must not be inside the repository");
    }

    // A planted `.<repo>-worktrees` symlink would redirect `git worktree add`
    // into whatever it points at.
    let managed_root = wt::managed_worktrees_root(&status.toplevel, &worktree_root);
    if fs_is_symlink(&target, &managed_root).await {
        anyhow::bail!("managed worktree root is a symlink");
    }

    let repo_key = worktree_repo_lock_key(&target, &status.toplevel);
    let repo_lock = state.git.worktree_creation_lock(&repo_key).await;
    let _repo_guard = repo_lock.lock().await;

    let restore_branch = match thread.branch.as_deref() {
        Some(branch) if wt::is_temporary_worktree_branch(branch) => {
            if target.git.ref_exists(&status.toplevel, branch).await? {
                Some((branch.to_string(), false, branch.to_string()))
            } else if let Some(remote) = target
                .git
                .remote_branch_ref(&status.toplevel, branch)
                .await?
            {
                Some((branch.to_string(), true, remote))
            } else {
                Some((branch.to_string(), true, base.clone()))
            }
        }
        _ => None,
    };

    let mut attempts = 0;
    let worktree = loop {
        let (branch, new_branch, start_point) = match &restore_branch {
            Some((branch, new_branch, start_point)) => {
                (branch.clone(), *new_branch, start_point.clone())
            }
            _ => {
                let branch = wt::temporary_worktree_branch_name();
                (branch, true, base.clone())
            }
        };
        let mut worktree_path =
            wt::managed_worktree_path(&status.toplevel, &branch, &worktree_root);
        if attempts > 0 {
            worktree_path = wt::managed_worktrees_root(&status.toplevel, &worktree_root).join(
                format!("{}-{attempts}", wt::sanitize_branch_for_path(&branch)),
            );
        }

        match target
            .git
            .create_worktree_at(
                &status.toplevel,
                &branch,
                &start_point,
                &worktree_path,
                new_branch,
            )
            .await
        {
            Ok(w) => break (branch, w, new_branch),
            Err(GitError::Other(msg)) if msg.contains("already exists") && attempts < 5 => {
                attempts += 1;
                continue;
            }
            Err(e) => anyhow::bail!("failed to create worktree: {e}"),
        }
    };

    let branch = worktree.0;
    let created_branch = worktree.2;
    let worktree_path = worktree.1.path.to_string_lossy().to_string();
    if thread.isolation == crate::isolated_workspace::ISOLATED {
        crate::isolated_workspace::register_isolated_cwd(std::path::Path::new(&worktree_path));
    }

    match state
        .db
        .update_thread_git(&thread.id, user.id, Some(&branch), Some(&worktree_path))
        .await
    {
        Ok(0) => {
            // The thread was deleted while `git worktree add` was in
            // flight; undo the worktree and its branch so they do not leak.
            let _ = target
                .git
                .remove_worktree(&status.toplevel, &worktree.1.path)
                .await;
            let _ = target.git.prune_worktrees(&status.toplevel).await;
            if created_branch {
                let _ = target.git.delete_branch(&status.toplevel, &branch).await;
            }
            anyhow::bail!("thread was deleted");
        }
        Ok(_) => {}
        Err(e) => {
            // Same rollback: the row never learned about the worktree, so
            // no cleanup path would ever find it again.
            let _ = target
                .git
                .remove_worktree(&status.toplevel, &worktree.1.path)
                .await;
            let _ = target.git.prune_worktrees(&status.toplevel).await;
            if created_branch {
                let _ = target.git.delete_branch(&status.toplevel, &branch).await;
            }
            return Err(e);
        }
    }

    // Refresh the worktree list under the project path so the UI picks it up.
    let _ = target.git.worktrees(&project_path, true).await;

    thread.branch = Some(branch);
    thread.worktree_path = Some(worktree_path);
    thread.worktree_state = "active".into();
    thread.worktree_deleted_at = None;
    thread.worktree_merged_at = None;
    thread.worktree_cleanup_warning = None;
    Ok(false)
}

/// Snapshot the set of worktree paths for a thread's project repo, so a later
/// call to [`sync_agent_created_worktree`] can tell which worktrees appeared
/// during the run. Returns `None` when the thread has no project or the repo
/// cannot be read; detection is then skipped to avoid mistaking pre-existing
/// worktrees for agent-created ones.
pub(crate) async fn snapshot_worktree_paths(
    state: &AppState,
    thread: &ThreadRow,
) -> Option<HashSet<String>> {
    let project_id = thread.project_id?;
    let project = state
        .db
        .get_project(project_id, thread.user_id)
        .await
        .ok()??;
    let (target, project_path) =
        target_for_thread_execution(state, thread.user_id, thread, &project)
            .await
            .ok()?;
    target
        .git
        .worktrees(&project_path, true)
        .await
        .ok()
        .map(|wts| {
            wts.into_iter()
                .map(|w| w.path.to_string_lossy().into_owned())
                .collect()
        })
}

/// After a run, detect worktrees the agent created on its own (e.g. via
/// `git worktree add`) and associate the thread with the newest one.
///
/// `before` is the snapshot returned by [`snapshot_worktree_paths`] taken
/// before the run. `None` means the snapshot failed and detection is skipped
/// to avoid mistaking pre-existing worktrees for new ones. Any non-main
/// worktree in the current list that was not in `before` is treated as
/// agent-created. The thread is only reassociated when it still points at the
/// main worktree (no `worktree_path`), so an explicit or auto-created worktree
/// is never overridden.
///
/// When a new worktree is found the thread is flipped to worktree mode so
/// future prompts keep running inside it. Returns `true` when the thread was
/// updated.
pub(crate) async fn sync_agent_created_worktree(
    state: &AppState,
    user: &UserRow,
    thread: &mut ThreadRow,
    before: Option<&HashSet<String>>,
) -> anyhow::Result<bool> {
    if let Some(p) = &thread.worktree_path {
        if !p.is_empty() {
            return Ok(false);
        }
    }

    let Some(before) = before else {
        return Ok(false);
    };

    let Some(project_id) = thread.project_id else {
        return Ok(false);
    };
    let project = match state.db.get_project(project_id, user.id).await? {
        Some(p) => p,
        None => return Ok(false),
    };
    let (target, project_path) =
        target_for_thread_execution(state, user.id, thread, &project).await?;

    let worktrees = match target.git.worktrees(&project_path, true).await {
        Ok(wts) => wts,
        Err(e) => {
            tracing::warn!(error = %e, "git worktree list failed during agent sync");
            return Ok(false);
        }
    };

    let new_wts: Vec<_> = worktrees
        .into_iter()
        .filter(|w| !w.is_main)
        .filter(|w| !before.contains(&w.path.to_string_lossy().into_owned()))
        .collect();
    if new_wts.is_empty() {
        return Ok(false);
    }

    // Prefer the most recently created worktree when several appear, since the
    // agent may set up a scratch worktree before the one it actually works in.
    // mtime is a heuristic; on a node it comes from the remote stat.
    let mut mtimes = Vec::with_capacity(new_wts.len());
    for w in &new_wts {
        let mtime = fs_stat(&target, &w.path).await.4;
        mtimes.push(mtime);
    }
    // Pair each worktree with its mtime, sort ascending, take the newest.
    let mut paired: Vec<_> = new_wts
        .into_iter()
        .enumerate()
        .map(|(i, w)| (mtimes.get(i).cloned().flatten(), w))
        .collect();
    paired.sort_by_key(|(mtime, _)| *mtime);
    let target_wt = paired.last().expect("filtered list is non-empty").1.clone();
    let worktree_path = target_wt.path.to_string_lossy().into_owned();
    let branch = target_wt.branch.clone();

    state
        .db
        .update_thread_git(&thread.id, user.id, branch.as_deref(), Some(&worktree_path))
        .await?;
    state
        .db
        .update_thread_env_mode(&thread.id, user.id, "worktree")
        .await?;

    // Refresh the cached worktree list so the UI menu includes the new entry.
    let _ = target.git.worktrees(&project_path, true).await;

    if thread.isolation == crate::isolated_workspace::ISOLATED {
        crate::isolated_workspace::register_isolated_cwd(std::path::Path::new(&worktree_path));
    }
    thread.worktree_path = Some(worktree_path);
    thread.branch = branch;
    thread.env_mode = "worktree".into();
    Ok(true)
}

/// Best-effort removal of the worktree and branch a deleted thread leaves
/// behind.
///
/// Only resources this backend created are touched, identified by the
/// generated `devinorium/*` branch name: a worktree still checked out on
/// the thread's branch is removed wherever it lives, a leftover directory
/// inside the managed worktrees root is deleted, and the branch itself is
/// deleted. A worktree on any other branch is left alone, even when the
/// thread row points at it: `branch` and `worktree_path` are writable
/// through the API and cannot be trusted on their own. Errors are logged,
/// never returned; the thread row is already gone by the time this runs.
pub(crate) async fn cleanup_thread_worktree(
    state: &AppState,
    thread: &ThreadRow,
    repo_hint: Option<&Path>,
    node_hint: Option<&crate::db::federation_nodes::FederationNodeRow>,
) {
    let reason = if thread.workspace_state == "absent" {
        crate::isolated_workspace::DestroyReason::EmptyThread
    } else {
        crate::isolated_workspace::DestroyReason::ThreadDelete
    };
    crate::isolated_workspace::lifecycle::destroy_thread_workspace(state, thread, reason).await;
    let branch = thread
        .branch
        .as_deref()
        .map(str::trim)
        .filter(|b| !b.is_empty());
    let Some(branch) = branch else { return };
    if !wt::is_temporary_worktree_branch(branch) {
        return;
    }
    let wt_path = thread
        .worktree_path
        .as_deref()
        .map(str::trim)
        .filter(|p| !p.is_empty())
        .map(PathBuf::from);

    // `branch` and `worktree_path` are writable through the API, so one
    // thread can be pointed at another's managed worktree. If a surviving
    // thread still claims either, leave the worktree and branch alone.
    match state
        .db
        .worktree_still_referenced(thread.user_id, branch, thread.worktree_path.as_deref())
        .await
    {
        Ok(true) => return,
        Ok(false) => {}
        Err(e) => {
            tracing::warn!(error = %e, thread_id = %thread.id, "worktree reference check failed; skipping cleanup");
            return;
        }
    }

    // Resolve the machine first so remote worktrees clean up on the node
    // they were created on. The project row may already be deleted (the
    // project-delete path removes threads in the same transaction), so the
    // caller's node_hint is the fallback.
    let project = match thread.project_id {
        Some(pid) => state
            .db
            .get_project(pid, thread.user_id)
            .await
            .ok()
            .flatten(),
        None => None,
    };
    let target = match &project {
        Some(p) => match target_for_thread_execution(state, thread.user_id, thread, p).await {
            Ok((t, _)) => t,
            Err(e) => {
                tracing::warn!(error = %e, thread_id = %thread.id, "worktree cleanup: node unreachable");
                return;
            }
        },
        None => match node_hint {
            Some(node) => match NodeClient::for_node(state, node) {
                Some(client) => Target {
                    git: GitBackend::Remote(RemoteGit::new(client.clone())),
                    node: Some(client),
                    node_id: Some(node.id.clone()),
                },
                None => {
                    tracing::warn!(thread_id = %thread.id, "worktree cleanup: node has no credential");
                    return;
                }
            },
            None => Target {
                git: GitBackend::Local(state.git.clone()),
                node: None,
                node_id: None,
            },
        },
    };

    // The repo to run cleanup in: the project checkout while the project
    // row still resolves, then the caller's hint, then the thread's stored
    // worktree path. `git worktree list` yields the main checkout as its
    // first entry, which anchors the managed root for linked worktrees.
    let mut candidates: Vec<PathBuf> = Vec::new();
    if let Some(project) = &project {
        candidates.push(PathBuf::from(&project.path));
    }
    if let Some(hint) = repo_hint {
        candidates.push(hint.to_path_buf());
    }
    if let Some(path) = &wt_path {
        candidates.push(path.clone());
    }
    let mut resolved = None;
    for cand in candidates {
        if let Ok(worktrees) = target.git.worktrees(&cand, true).await {
            if let Some(main) = worktrees.iter().find(|w| w.is_main) {
                resolved = Some((main.path.clone(), worktrees));
                break;
            }
        }
    }
    let Some((repo, worktrees)) = resolved else {
        return;
    };
    // Git commands run from the main checkout: a linked worktree cannot
    // remove itself, and the main path always resolves. Leftover directories
    // can sit under the configured root or the repo-sibling location used
    // before the root became a setting.
    let mut candidate_roots: Vec<PathBuf> = Vec::new();
    if !target.is_remote() {
        match settings::worktree_root(state, thread.user_id).await {
            Ok(root) => candidate_roots.push(wt::managed_worktrees_root(&repo, &root)),
            Err(e) => {
                tracing::warn!(error = %e, thread_id = %thread.id, "worktree root lookup failed during cleanup")
            }
        }
    }
    let sibling_root = wt::managed_worktrees_root(&repo, repo.parent().unwrap_or(repo.as_path()));
    if !candidate_roots.contains(&sibling_root) {
        candidate_roots.push(sibling_root);
    }

    // Only sweep real, non-symlink directories: `worktree_path` is writable
    // through the API and `remove_dir_all` follows a symlinked parent, so a
    // planted `.<repo>-worktrees` link would turn the sweep into arbitrary
    // directory deletion. Roots are kept canonical so the containment check
    // below compares resolved paths.
    let mut managed_roots: Vec<PathBuf> = Vec::new();
    for root in candidate_roots {
        if !fs_is_real_dir(&target, &root).await {
            continue;
        }
        let canon = fs_canonicalize(&target, &root).await;
        if !managed_roots.contains(&canon) {
            managed_roots.push(canon);
        }
    }

    // A worktree checked out on the thread's temp branch is provably ours:
    // remove it wherever it is, covering `git worktree move` and a stored
    // path that diverged from the deterministic managed location.
    for w in &worktrees {
        if !w.is_main && w.branch.as_deref() == Some(branch) {
            if let Err(e) = target.git.remove_worktree(&repo, &w.path).await {
                tracing::warn!(error = %e, thread_id = %thread.id, path = %w.path.display(), "thread worktree removal failed");
            }
        }
    }

    // Directories inside a managed root that are not registered worktrees
    // are leftovers, for example a registration pruned while the directory
    // stayed behind. Re-list first: a worktree registered at the same path
    // since the snapshot above belongs to someone else and must survive.
    // When the re-list fails the stale snapshot cannot tell them apart, so
    // the sweep is skipped; the branch delete below still runs.
    if let Ok(worktrees_now) = target.git.worktrees(&repo, true).await {
        let managed_paths = managed_roots
            .iter()
            .map(|root| root.join(wt::sanitize_branch_for_path(branch)));
        for candidate in wt_path.iter().cloned().chain(managed_paths) {
            let path = candidate.as_path();
            // Canonicalize the candidate: a stored path that reaches a
            // managed root only through a symlinked component must not pass,
            // and the registered-worktree check compares resolved paths so
            // a differently spelled entry is still recognized.
            let canon = fs_canonicalize(&target, path).await;
            if !managed_roots
                .iter()
                .any(|root| canon.parent() == Some(root.as_path()))
                || worktrees_now.iter().any(|w| w.path == canon)
            {
                continue;
            }
            fs_remove_dir(&target, path).await;
        }
    }

    // Clear stale registrations so the branch delete cannot fail with
    // "checked out at" for a worktree whose directory is already gone.
    let _ = target.git.prune_worktrees(&repo).await;
    if let Err(e) = target.git.delete_branch(&repo, branch).await {
        tracing::warn!(error = %e, thread_id = %thread.id, "thread branch removal failed");
    }

    let _ = target.git.worktrees(&repo, true).await;
}
