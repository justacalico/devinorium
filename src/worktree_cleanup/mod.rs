mod inspect;
mod manual;
mod merge;
mod policy;
mod removal;
#[cfg(test)]
mod tests;

pub use manual::{delete_thread_worktree, ManualDeleteError};

use std::collections::HashMap;
use std::path::{Path, PathBuf};

use chrono::{DateTime, Utc};

use crate::api::threads::worktree as wt_helpers;
use crate::git::service::worktree as wt;
use crate::git::Worktree;
use crate::AppState;

const WARNING_DIRTY: &str = "dirty";
const WARNING_UNPUSHED: &str = "unpushed";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CleanupReason {
    Merged,
    Idle,
    DiskPressure,
    Manual,
}

impl CleanupReason {
    fn label(self) -> &'static str {
        match self {
            CleanupReason::Merged => "merge cleanup",
            CleanupReason::Idle => "idle cleanup",
            CleanupReason::DiskPressure => "disk-pressure cleanup",
            CleanupReason::Manual => "manual cleanup",
        }
    }
}

#[derive(Debug, Default, Clone, Copy, PartialEq, Eq)]
pub struct CleanupReport {
    pub candidates: usize,
    pub deleted: usize,
    pub unsafe_skipped: usize,
    pub missing: usize,
    pub errors: usize,
}

struct Candidate {
    target: wt_helpers::Target,
    repo_path: PathBuf,
    worktree: Worktree,
    worktree_path: PathBuf,
    canonical_worktree: PathBuf,
    managed_root: PathBuf,
    branch: String,
}

enum Inspection {
    Missing,
    Ineligible,
    Eligible(Box<Candidate>),
}

struct Safety {
    warning: Option<&'static str>,
    merged_local: bool,
}

fn parse_time(raw: &str) -> Option<DateTime<Utc>> {
    DateTime::parse_from_rfc3339(raw)
        .ok()
        .map(|dt| dt.with_timezone(&Utc))
}

fn older_than_days(raw: &str, now: DateTime<Utc>, days: u32) -> bool {
    let Some(ts) = parse_time(raw) else {
        return false;
    };
    let seconds = i64::from(days) * 86_400;
    (now - ts).num_seconds() >= seconds
}

async fn filesystem_usage_for(
    target: &wt_helpers::Target,
    path: &Path,
) -> Option<(u64, u64, Option<u64>)> {
    match &target.node {
        Some(client) => {
            let raw = path.to_string_lossy().to_string();
            let mut results = client
                .fs_stat(None, std::slice::from_ref(&raw))
                .await
                .ok()?;
            let stat = results.remove(&raw)?;
            Some((
                stat.filesystem_total?,
                stat.filesystem_available?,
                stat.filesystem_id,
            ))
        }
        None => crate::fs_usage::filesystem_usage(path)
            .map(|(total, available)| (total, available, crate::fs_usage::filesystem_id(path))),
    }
}

async fn same_path(target: &wt_helpers::Target, a: &Path, b: &Path) -> bool {
    if a == b {
        return true;
    }
    wt_helpers::fs_canonicalize(target, a).await == wt_helpers::fs_canonicalize(target, b).await
}

pub(super) async fn emit_cleanup_thread_update(state: &AppState, thread_id: &str, user_id: i64) {
    let (Some(run), Ok(Some(thread))) = (
        state.thread_runner.get(thread_id).await,
        state.db.get_thread(thread_id, user_id).await,
    ) else {
        return;
    };
    if let Ok(json) = serde_json::to_string(&crate::api::threads::runs::thread_git_update_payload(
        &thread,
    )) {
        run.emit("thread_update", &json);
    }
}

async fn activity_sort_key(state: &AppState, thread: &crate::db::ThreadRow) -> String {
    let mut latest = thread.last_activity_at.clone();
    let (Some(branch), Some(worktree_path), Some(project_id)) = (
        thread.branch.as_deref(),
        thread.worktree_path.as_deref(),
        thread.project_id,
    ) else {
        return latest;
    };
    if !wt::is_temporary_worktree_branch(branch) {
        return latest;
    }
    let Some(project) = state
        .db
        .get_project(project_id, thread.user_id)
        .await
        .ok()
        .flatten()
    else {
        return latest;
    };
    let Ok((target, _)) =
        wt_helpers::target_for_thread_execution(state, thread.user_id, thread, &project).await
    else {
        return latest;
    };
    if let Ok(Some(committed_at)) = target
        .git
        .branch_unique_committed_at(Path::new(worktree_path), branch)
        .await
    {
        let newer = match (parse_time(&committed_at), parse_time(&latest)) {
            (Some(committed), Some(activity)) => committed > activity,
            (Some(_), None) => true,
            _ => false,
        };
        if newer {
            latest = committed_at;
        }
    }
    latest
}

fn cleanup_time_key(raw: &str) -> i64 {
    parse_time(raw).map(|ts| ts.timestamp_millis()).unwrap_or(0)
}

pub(crate) async fn run_cleanup_once(state: &AppState) -> CleanupReport {
    let settings = state
        .db
        .get_worktree_cleanup_settings()
        .await
        .unwrap_or_default();
    let mut report = CleanupReport::default();
    let threads = match state.db.list_worktree_cleanup_candidates().await {
        Ok(t) => t,
        Err(e) => {
            tracing::warn!(error = %e, "worktree cleanup candidate query failed");
            report.errors += 1;
            return report;
        }
    };
    let mut threads = threads;
    if settings.disk_enabled {
        let mut keyed = Vec::with_capacity(threads.len());
        for thread in threads {
            let activity = activity_sort_key(state, &thread).await;
            keyed.push((activity, thread));
        }
        keyed.sort_by(|(a_activity, a), (b_activity, b)| {
            cleanup_time_key(a_activity)
                .cmp(&cleanup_time_key(b_activity))
                .then_with(|| a.updated_at.cmp(&b.updated_at))
                .then_with(|| a.id.cmp(&b.id))
        });
        threads = keyed.into_iter().map(|(_, thread)| thread).collect();
    }
    report.candidates = threads.len();
    let now = Utc::now();
    let mut pressure = HashMap::new();
    for thread in threads {
        match policy::process_thread(state, &thread, settings, &mut pressure, now).await {
            Ok((deleted, missing, unsafe_skipped)) => {
                report.deleted += usize::from(deleted);
                report.missing += usize::from(missing);
                report.unsafe_skipped += usize::from(unsafe_skipped);
            }
            Err(e) => {
                report.errors += 1;
                tracing::warn!(error = %e, thread_id = %thread.id, "worktree cleanup failed");
            }
        }
    }
    report
}

pub fn spawn_janitor(state: AppState) {
    tokio::spawn(async move {
        let mut interval = tokio::time::interval(std::time::Duration::from_secs(60 * 60));
        loop {
            interval.tick().await;
            let report = run_cleanup_once(&state).await;
            if report.deleted > 0 || report.errors > 0 || report.unsafe_skipped > 0 {
                tracing::info!(
                    candidates = report.candidates,
                    deleted = report.deleted,
                    unsafe_skipped = report.unsafe_skipped,
                    missing = report.missing,
                    errors = report.errors,
                    "worktree cleanup pass finished"
                );
            }
        }
    });
}

fn disk_pressure_active(percent: u8, already_active: bool, threshold: u8, target: u8) -> bool {
    (already_active || percent >= threshold) && percent > target
}
