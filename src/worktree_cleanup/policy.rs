use std::collections::HashMap;

use chrono::{DateTime, Utc};

use crate::db::server_settings::WorktreeCleanupSettings;
use crate::db::ThreadRow;
use crate::AppState;

use super::inspect::{inspect_thread, safety_check};
use super::merge::merge_policy_due;
use super::removal::remove_candidate;
use super::{
    disk_pressure_active, filesystem_usage_for, older_than_days, CleanupReason, Inspection,
};

pub(super) async fn process_thread(
    state: &AppState,
    thread: &ThreadRow,
    settings: WorktreeCleanupSettings,
    pressure: &mut HashMap<(String, String, u64), bool>,
    now: DateTime<Utc>,
) -> anyhow::Result<(bool, bool, bool)> {
    if state.thread_runner.is_running(&thread.id).await {
        return Ok((false, false, false));
    }
    let candidate = match inspect_thread(state, thread).await? {
        Inspection::Eligible(c) => c,
        Inspection::Missing => {
            state
                .db
                .mark_thread_worktree_deleted(&thread.id, thread.user_id)
                .await?;
            super::emit_cleanup_thread_update(state, &thread.id, thread.user_id).await;
            return Ok((false, true, false));
        }
        Inspection::Ineligible => return Ok((false, false, false)),
    };

    let safety = safety_check(&candidate).await?;
    if let Some(warning) = safety.warning {
        if thread.worktree_cleanup_warning.as_deref() != Some(warning) {
            state
                .db
                .set_worktree_cleanup_warning(&thread.id, thread.user_id, Some(warning))
                .await?;
            super::emit_cleanup_thread_update(state, &thread.id, thread.user_id).await;
        }
        return Ok((false, false, true));
    }
    if thread.worktree_cleanup_warning.is_some() {
        state
            .db
            .set_worktree_cleanup_warning(&thread.id, thread.user_id, None)
            .await?;
        super::emit_cleanup_thread_update(state, &thread.id, thread.user_id).await;
    }

    let mut last_activity = thread.last_activity_at.clone();
    if let Ok(Some(committed_at)) = candidate
        .target
        .git
        .branch_unique_committed_at(candidate.worktree_path.as_path(), &candidate.branch)
        .await
    {
        let committed_newer = match (
            super::parse_time(&committed_at),
            super::parse_time(&thread.last_activity_at),
        ) {
            (Some(committed), Some(activity)) => committed > activity,
            (Some(_), None) => true,
            _ => false,
        };
        if committed_newer {
            last_activity = committed_at;
        }
    }

    let mut disk_active = false;
    if settings.disk_enabled {
        if let Some((total, available, filesystem_id)) =
            filesystem_usage_for(&candidate.target, &candidate.managed_root).await
        {
            let percent = crate::fs_usage::usage_percent(total, available);
            let filesystem_key = filesystem_id
                .map(|id| id.to_string())
                .unwrap_or_else(|| candidate.managed_root.to_string_lossy().to_string());
            let key = (
                candidate.target.node_id.clone().unwrap_or_default(),
                filesystem_key,
                total,
            );
            disk_active = disk_pressure_active(
                percent,
                pressure.get(&key).copied().unwrap_or(false),
                settings.disk_threshold_percent,
                settings.disk_target_percent,
            );
            pressure.insert(key, disk_active);
        }
    }

    let reason = if merge_policy_due(
        state,
        thread,
        &candidate,
        settings,
        safety.merged_local,
        now,
    )
    .await
    {
        Some(CleanupReason::Merged)
    } else if settings.idle_enabled && older_than_days(&last_activity, now, settings.idle_days) {
        Some(CleanupReason::Idle)
    } else if disk_active {
        Some(CleanupReason::DiskPressure)
    } else {
        None
    };

    let Some(reason) = reason else {
        return Ok((false, false, false));
    };
    Ok((
        remove_candidate(state, thread, &candidate, reason).await?,
        false,
        false,
    ))
}
