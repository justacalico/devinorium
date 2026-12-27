use crate::db::UserRow;
use crate::AppState;

use super::inspect::{inspect_thread, safety_check};
use super::removal::remove_candidate;
use super::{CleanupReason, Inspection};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ManualDeleteError {
    NotFound,
    NoWorktree,
    NotManaged,
    ActiveRun,
    Unsafe(&'static str),
    Internal,
}

/// Manual per-thread deletion. `force` is the UI's explicit confirmation for
/// dirty or unpushed work; automatic cleanup never gets that override.
pub async fn delete_thread_worktree(
    state: &AppState,
    user: &UserRow,
    thread_id: &str,
    force: bool,
) -> Result<bool, ManualDeleteError> {
    let thread = state
        .db
        .get_thread(thread_id, user.id)
        .await
        .map_err(|_| ManualDeleteError::Internal)?
        .ok_or(ManualDeleteError::NotFound)?;
    if thread
        .worktree_path
        .as_deref()
        .map(str::is_empty)
        .unwrap_or(true)
    {
        return Err(ManualDeleteError::NoWorktree);
    }
    if state.thread_runner.is_running(thread_id).await {
        return Err(ManualDeleteError::ActiveRun);
    }
    let candidate = match inspect_thread(state, &thread)
        .await
        .map_err(|_| ManualDeleteError::Internal)?
    {
        Inspection::Eligible(c) => c,
        Inspection::Missing => return Err(ManualDeleteError::NoWorktree),
        Inspection::Ineligible => return Err(ManualDeleteError::NotManaged),
    };
    let safety = safety_check(&candidate)
        .await
        .map_err(|_| ManualDeleteError::Internal)?;
    if let Some(warning) = safety.warning {
        let _ = state
            .db
            .set_worktree_cleanup_warning(thread_id, user.id, Some(warning))
            .await;
        if !force {
            super::emit_cleanup_thread_update(state, thread_id, user.id).await;
            return Err(ManualDeleteError::Unsafe(warning));
        }
    }
    remove_candidate(state, &thread, &candidate, CleanupReason::Manual)
        .await
        .map_err(|_| ManualDeleteError::Internal)
}
