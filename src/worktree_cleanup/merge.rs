use chrono::{DateTime, Utc};

use crate::db::server_settings::WorktreeCleanupSettings;
use crate::db::ThreadRow;
use crate::git::{GitHost, LinkedMergeRequest};
use crate::AppState;

use super::{older_than_days, Candidate};

pub(super) async fn linked_mr_merged(
    state: &AppState,
    thread: &ThreadRow,
    candidate: &Candidate,
) -> bool {
    let Some(raw) = thread.linked_mr.as_deref() else {
        return false;
    };
    let Ok(linked) = serde_json::from_str::<LinkedMergeRequest>(raw) else {
        return false;
    };
    let summary = match linked.provider {
        GitHost::GitLab => {
            state
                .git_remote
                .gitlab_merge_request(
                    thread.user_id,
                    &linked.hostname,
                    &linked.project_path,
                    linked.iid,
                )
                .await
        }
        GitHost::GitHub => {
            state
                .git_remote
                .github_pull_request(
                    thread.user_id,
                    &linked.hostname,
                    &linked.project_path,
                    linked.iid,
                )
                .await
        }
    };
    let Ok(summary) = summary else {
        return false;
    };
    if summary.state != "merged" || summary.target_branch.trim().is_empty() {
        return false;
    }
    let path = candidate.worktree_path.as_path();
    let target = summary.target_branch.trim();
    if candidate
        .target
        .git
        .branch_contained_in(path, &candidate.branch, target)
        .await
        .unwrap_or(false)
    {
        return true;
    }
    let remote_target = format!("origin/{target}");
    candidate
        .target
        .git
        .branch_contained_in(path, &candidate.branch, &remote_target)
        .await
        .unwrap_or(false)
}

pub(super) async fn merge_policy_due(
    state: &AppState,
    thread: &ThreadRow,
    candidate: &Candidate,
    settings: WorktreeCleanupSettings,
    merged_local: bool,
    now: DateTime<Utc>,
) -> bool {
    if !settings.merge_enabled {
        return false;
    }
    let merged = if merged_local {
        true
    } else {
        let _ = candidate.target.git.fetch(&candidate.repo_path).await;
        candidate
            .target
            .git
            .branch_merged(candidate.worktree_path.as_path(), &candidate.branch)
            .await
            .unwrap_or(false)
            || linked_mr_merged(state, thread, candidate).await
    };
    if !merged {
        if thread.worktree_merged_at.is_some() {
            let _ = state
                .db
                .clear_thread_worktree_merged(&thread.id, thread.user_id)
                .await;
        }
        return false;
    }
    if settings.merge_grace_days == 0 {
        return true;
    }
    let merged_at = match thread.worktree_merged_at.as_deref() {
        Some(ts) => ts.to_string(),
        None => {
            let _ = state
                .db
                .mark_thread_worktree_merged(&thread.id, thread.user_id)
                .await;
            return false;
        }
    };
    older_than_days(&merged_at, now, settings.merge_grace_days)
}
