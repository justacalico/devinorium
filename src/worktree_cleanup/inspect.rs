use std::path::PathBuf;

use crate::api::threads::worktree as wt_helpers;
use crate::db::ThreadRow;
use crate::git::service::worktree as wt;
use crate::AppState;

use super::{same_path, Candidate, Inspection, Safety, WARNING_DIRTY, WARNING_UNPUSHED};

pub(super) async fn inspect_thread(
    state: &AppState,
    thread: &ThreadRow,
) -> anyhow::Result<Inspection> {
    let Some(raw_path) = thread
        .worktree_path
        .as_deref()
        .map(str::trim)
        .filter(|p| !p.is_empty())
    else {
        return Ok(Inspection::Ineligible);
    };
    let Some(branch) = thread
        .branch
        .as_deref()
        .map(str::trim)
        .filter(|b| !b.is_empty())
    else {
        return Ok(Inspection::Ineligible);
    };
    if !wt::is_temporary_worktree_branch(branch) {
        return Ok(Inspection::Ineligible);
    }
    let Some(project_id) = thread.project_id else {
        return Ok(Inspection::Ineligible);
    };
    let Some(project) = state.db.get_project(project_id, thread.user_id).await? else {
        return Ok(Inspection::Ineligible);
    };
    let (target, project_path) =
        wt_helpers::target_for_thread_execution(state, thread.user_id, thread, &project).await?;
    let worktree_path = PathBuf::from(raw_path);

    let mut resolved = None;
    for candidate in [&project_path, &worktree_path] {
        if let Ok(worktrees) = target.git.worktrees(candidate, true).await {
            if let Some(main) = worktrees.iter().find(|w| w.is_main) {
                resolved = Some((main.path.clone(), worktrees));
                break;
            }
        }
    }
    let Some((repo_path, worktrees)) = resolved else {
        return Ok(Inspection::Ineligible);
    };

    let (exists, is_dir, is_symlink, canonical, _) =
        wt_helpers::fs_stat(&target, &worktree_path).await;
    if !exists {
        return Ok(Inspection::Missing);
    }
    if !is_dir || is_symlink {
        return Ok(Inspection::Ineligible);
    }
    let canonical_worktree = canonical.unwrap_or_else(|| worktree_path.clone());

    let mut registered = None;
    for worktree in &worktrees {
        if worktree.is_main || worktree.branch.as_deref() != Some(branch) {
            continue;
        }
        if same_path(&target, &worktree.path, &canonical_worktree).await
            || same_path(&target, &worktree.path, &worktree_path).await
        {
            registered = Some(worktree.clone());
            break;
        }
    }
    let Some(worktree) = registered else {
        return Ok(Inspection::Ineligible);
    };

    let root = wt_helpers::worktree_root(&target, state, thread.user_id, &repo_path).await?;
    let managed_root = wt::managed_worktrees_root(&repo_path, &root);
    if !wt_helpers::fs_is_real_dir(&target, &managed_root).await {
        return Ok(Inspection::Ineligible);
    }
    let managed_root = wt_helpers::fs_canonicalize(&target, &managed_root).await;
    if canonical_worktree == managed_root || !canonical_worktree.starts_with(&managed_root) {
        return Ok(Inspection::Ineligible);
    }

    Ok(Inspection::Eligible(Box::new(Candidate {
        target,
        repo_path,
        worktree,
        worktree_path,
        canonical_worktree,
        managed_root,
        branch: branch.to_string(),
    })))
}

/// Shared cleanup safety gate. `merged_local` is computed once because it
/// also answers the local half of merge detection.
pub(super) async fn safety_check(candidate: &Candidate) -> anyhow::Result<Safety> {
    let path = candidate.worktree_path.as_path();
    if candidate
        .target
        .git
        .worktree_dirty(path)
        .await
        .unwrap_or(true)
    {
        return Ok(Safety {
            warning: Some(WARNING_DIRTY),
            merged_local: false,
        });
    }
    let mut merged_local = candidate
        .target
        .git
        .branch_merged(path, &candidate.branch)
        .await
        .unwrap_or(false);
    let mut pushed = candidate
        .target
        .git
        .branch_pushed_anywhere(path, &candidate.branch)
        .await
        .unwrap_or(false);
    if !merged_local && !pushed {
        let _ = candidate.target.git.fetch(&candidate.repo_path).await;
        merged_local = candidate
            .target
            .git
            .branch_merged(path, &candidate.branch)
            .await
            .unwrap_or(false);
        pushed = candidate
            .target
            .git
            .branch_pushed_anywhere(path, &candidate.branch)
            .await
            .unwrap_or(false);
    }
    let warning = (!merged_local && !pushed).then_some(WARNING_UNPUSHED);
    Ok(Safety {
        warning,
        merged_local,
    })
}
