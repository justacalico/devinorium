use std::path::Path;
use std::time::{Duration, Instant};

use crate::thread_runner::IdleUpdateGuard;
use crate::update::{self, AppliedUpdate, UpdateCheck, UpdateEnv, UpdateError, UpdateService};
use crate::AppState;

const CHECK_INTERVAL: Duration = Duration::from_secs(60 * 60);

pub enum AutoUpdateCheck {
    Disabled,
    Failed,
    Current(UpdateCheck),
}

pub struct AppliedAutoUpdate {
    pub update: AppliedUpdate,
    idle: IdleUpdateGuard,
}

pub enum AutoApplyOutcome {
    ThreadsRunning,
    Applied(AppliedAutoUpdate),
    Failed(UpdateError),
}

fn env_of(state: &AppState) -> UpdateEnv {
    UpdateEnv {
        local_mode: state.config.is_local_mode(),
        dev_mode: state.config.dev_mode,
    }
}

pub async fn check_for_update(state: &AppState, service: &UpdateService) -> AutoUpdateCheck {
    let enabled = match state.db.get_auto_update_enabled().await {
        Ok(enabled) => enabled,
        Err(e) => {
            tracing::warn!(error = %e, "failed to read automatic update setting");
            return AutoUpdateCheck::Failed;
        }
    };
    if !enabled {
        return AutoUpdateCheck::Disabled;
    }
    match service.check(env_of(state)).await {
        Ok(check) => AutoUpdateCheck::Current(check),
        Err(e) => {
            tracing::warn!(error = %e, "automatic update check failed");
            AutoUpdateCheck::Failed
        }
    }
}

pub async fn apply_when_idle(
    state: &AppState,
    service: &UpdateService,
    exe: &Path,
) -> AutoApplyOutcome {
    let Some(idle) = state.thread_runner.try_lock_idle_for_update().await else {
        return AutoApplyOutcome::ThreadsRunning;
    };
    match service.apply(env_of(state), exe).await {
        Ok(applied) => {
            let _ = state
                .db
                .audit(
                    None,
                    "server.auto_update",
                    &serde_json::json!({
                        "from": env!("CARGO_PKG_VERSION"),
                        "to": applied.version,
                        "tag": applied.tag,
                    }),
                    None,
                )
                .await;
            AutoApplyOutcome::Applied(AppliedAutoUpdate {
                update: applied,
                idle,
            })
        }
        Err(e) => AutoApplyOutcome::Failed(e),
    }
}

pub fn spawn(state: AppState) {
    let env = env_of(&state);
    if env.not_updatable().is_some() {
        return;
    }
    let exe = match std::env::current_exe() {
        Ok(exe) => exe,
        Err(e) => {
            tracing::warn!(error = %e, "automatic updates disabled: cannot resolve executable");
            return;
        }
    };
    let args: Vec<std::ffi::OsString> = std::env::args_os().skip(1).collect();
    tokio::spawn(async move {
        let mut lifecycle = state.thread_runner.subscribe_lifecycle();
        let mut interval = tokio::time::interval(CHECK_INTERVAL);
        let mut last_check: Option<(Instant, Option<UpdateCheck>)> = None;
        loop {
            tokio::select! {
                _ = interval.tick() => {}
                event = lifecycle.recv() => {
                    if matches!(event, Err(tokio::sync::broadcast::error::RecvError::Closed)) {
                        return;
                    }
                }
            }

            match state.db.get_auto_update_enabled().await {
                Ok(true) => {}
                Ok(false) => {
                    last_check = None;
                    continue;
                }
                Err(e) => {
                    tracing::warn!(error = %e, "failed to read automatic update setting");
                    continue;
                }
            }
            if !state.thread_runner.running_ids().await.is_empty() {
                continue;
            }

            let cached = last_check.as_ref().and_then(|(at, check)| {
                (at.elapsed() < CHECK_INTERVAL)
                    .then(|| check.clone())
                    .flatten()
            });
            let check = match cached {
                Some(check) => Some(check),
                None => match check_for_update(&state, update::service()).await {
                    AutoUpdateCheck::Current(check) => {
                        last_check = Some((Instant::now(), Some(check.clone())));
                        Some(check)
                    }
                    AutoUpdateCheck::Disabled | AutoUpdateCheck::Failed => {
                        last_check = None;
                        None
                    }
                },
            };
            let Some(check) = check else { continue };
            if !check.update_available {
                continue;
            }

            match apply_when_idle(&state, update::service(), &exe).await {
                AutoApplyOutcome::ThreadsRunning => {}
                AutoApplyOutcome::Applied(applied) => {
                    let AppliedAutoUpdate { update, idle } = applied;
                    tracing::info!(
                        version = %update.version,
                        tag = %update.tag,
                        "automatic server update staged; restarting"
                    );
                    schedule_restart(update, args.clone(), state.clone(), idle);
                }
                AutoApplyOutcome::Failed(e) => {
                    tracing::warn!(error = %e, "automatic server update failed");
                }
            }
        }
    });
}

fn schedule_restart(
    applied: AppliedUpdate,
    args: Vec<std::ffi::OsString>,
    state: AppState,
    idle: IdleUpdateGuard,
) {
    crate::update::schedule_restart(applied.exe, applied.staged, args, async move {
        state
            .thread_runner
            .stop_all(std::time::Duration::from_secs(12))
            .await;
        state.terminal_manager.kill_all().await;
        std::mem::forget(idle);
    });
}
