use chrono::Utc;

use crate::api::threads::worktree as wt_helpers;
use crate::db::ThreadRow;
use crate::AppState;

use super::{Candidate, CleanupReason};

/// Remove a resolved candidate after re-checking the runtime race conditions
/// under the same per-thread lock worktree creation uses.
pub(super) async fn remove_candidate(
    state: &AppState,
    thread: &ThreadRow,
    candidate: &Candidate,
    reason: CleanupReason,
) -> anyhow::Result<bool> {
    let lock = state.git.worktree_creation_lock(&thread.id).await;
    let _guard = lock.lock().await;
    let repo_key = wt_helpers::worktree_repo_lock_key(&candidate.target, &candidate.repo_path);
    let repo_lock = state.git.worktree_creation_lock(&repo_key).await;
    let _repo_guard = repo_lock.lock().await;

    if state.thread_runner.is_running(&thread.id).await {
        return Ok(false);
    }
    let fresh = state
        .db
        .get_thread(&thread.id, thread.user_id)
        .await?
        .ok_or_else(|| anyhow::anyhow!("thread disappeared"))?;
    if fresh.worktree_path.as_deref() != Some(thread.worktree_path.as_deref().unwrap_or(""))
        || fresh.worktree_state != "active"
        || (reason != CleanupReason::Manual && fresh.last_activity_at != thread.last_activity_at)
    {
        return Ok(false);
    }
    if state
        .db
        .worktree_referenced_by_other(
            thread.user_id,
            &thread.id,
            &candidate.branch,
            Some(&candidate.worktree_path.to_string_lossy()),
        )
        .await?
    {
        return Ok(false);
    }
    if reason != CleanupReason::Manual {
        let safety = super::inspect::safety_check(candidate).await?;
        if let Some(warning) = safety.warning {
            state
                .db
                .set_worktree_cleanup_warning(&thread.id, thread.user_id, Some(warning))
                .await?;
            super::emit_cleanup_thread_update(state, &thread.id, thread.user_id).await;
            return Ok(false);
        }
    }

    let removal = candidate
        .target
        .git
        .remove_worktree(&candidate.repo_path, &candidate.worktree.path)
        .await;
    if let Err(e) = removal {
        tracing::warn!(
            error = %e,
            thread_id = %thread.id,
            path = %candidate.worktree.path.display(),
            "git worktree remove failed; trying filesystem fallback"
        );
        // The path was canonicalized and proven inside the managed root before
        // this point. Never use the raw row value for the fallback when it
        // resolves differently now.
        let canonical =
            wt_helpers::fs_canonicalize(&candidate.target, &candidate.worktree_path).await;
        if canonical == candidate.canonical_worktree
            && canonical.starts_with(&candidate.managed_root)
            && !wt_helpers::fs_remove_dir(&candidate.target, &canonical).await
        {
            anyhow::bail!("failed to remove worktree directory");
        }
    }
    let _ = candidate
        .target
        .git
        .prune_worktrees(&candidate.repo_path)
        .await;

    let (exists, _, _, _, _) =
        wt_helpers::fs_stat(&candidate.target, &candidate.worktree_path).await;
    if exists {
        anyhow::bail!("worktree directory still exists after removal");
    }

    if state
        .db
        .mark_thread_worktree_deleted(&thread.id, thread.user_id)
        .await?
        == 0
    {
        return Ok(false);
    }

    crate::isolated_workspace::lifecycle::destroy_thread_workspace(
        state,
        thread,
        crate::isolated_workspace::DestroyReason::WorktreeCleanup,
    )
    .await;
    super::emit_cleanup_thread_update(state, &thread.id, thread.user_id).await;

    let date = Utc::now().format("%Y-%m-%d").to_string();
    let content = format!(
        "worktree removed on {date} by {}; it will be recreated if you continue here",
        reason.label()
    );
    let _ = state
        .db
        .add_message(crate::db::NewMessage {
            thread_id: thread.id.clone(),
            role: "system".into(),
            content,
            thinking: None,
            parts: "[]".into(),
            attachments: "[]".into(),
            model: String::new(),
            client_message_id: None,
        })
        .await;
    let _ = state
        .db
        .audit(
            Some(thread.user_id),
            "worktree.cleanup",
            &serde_json::json!({
                "thread_id": thread.id,
                "path": candidate.worktree_path,
                "reason": reason.label(),
            }),
            None,
        )
        .await;
    Ok(true)
}
