use std::path::Path;
use std::sync::Arc;

use async_trait::async_trait;
use tokio::sync::Mutex;

use crate::api::threads::worktree::{ensure_thread_worktree, worktree_repo_lock_key, Target};
use crate::config::Config;
use crate::db::server_settings::WorktreeCleanupSettings;
use crate::db::{NewProject, NewThread, NewUser, UserRow};
use crate::git::{GitRemoteService, GitService};
use crate::node_client::GitBackend;
use crate::providers::{
    ModelInfo, Provider, SendRequest, SendResponse, StartRequest, StartResponse,
};
use crate::{db, AppState};

struct StubProvider;

#[async_trait]
impl Provider for StubProvider {
    fn id(&self) -> &str {
        "stub"
    }

    fn name(&self) -> &str {
        "Stub"
    }

    async fn list_models(&self) -> anyhow::Result<Vec<ModelInfo>> {
        Ok(vec![])
    }

    async fn start(&self, _req: StartRequest) -> anyhow::Result<StartResponse> {
        std::future::pending().await
    }

    async fn send(&self, _req: SendRequest) -> anyhow::Result<SendResponse> {
        std::future::pending().await
    }

    async fn health_check(&self) -> anyhow::Result<()> {
        Ok(())
    }
}

fn git(repo: &Path, args: &[&str]) {
    let out = std::process::Command::new("git")
        .args(args)
        .current_dir(repo)
        .env("GIT_AUTHOR_NAME", "Test")
        .env("GIT_AUTHOR_EMAIL", "test@example.com")
        .env("GIT_COMMITTER_NAME", "Test")
        .env("GIT_COMMITTER_EMAIL", "test@example.com")
        .output()
        .unwrap();
    assert!(
        out.status.success(),
        "git {:?}: {}",
        args,
        String::from_utf8_lossy(&out.stderr)
    );
}

async fn cleanup_state() -> (AppState, db::Db, UserRow, tempfile::TempDir) {
    let dir = tempfile::tempdir().unwrap();
    let db_url = format!("sqlite:{}?mode=rwc", dir.path().join("test.db").display());
    let database = db::Db::connect(&db_url).await.unwrap();
    let user = database
        .create_user(NewUser {
            username: "owner".into(),
            password_hash: "x".into(),
            is_owner: true,
        })
        .await
        .unwrap();
    database
        .set_worktree_root(user.id, &dir.path().join("worktrees").to_string_lossy())
        .await
        .unwrap();

    let home_dir = dir.path().join("home");
    std::fs::create_dir_all(&home_dir).unwrap();
    let cfg = Config {
        host: "127.0.0.1".into(),
        port: 0,
        session_key: b"test-key-test-key-test-key-test-key".to_vec(),
        db_url,
        bootstrap_username: "owner".into(),
        bootstrap_password: "supersecret123".into(),
        home_dir: home_dir.clone(),
        default_model: "stub-1".into(),
        trust_proxy: false,
        max_body_bytes: 20 * 1024 * 1024,
        secure_cookie: false,
        allowed_origin: None,
        local_token: None,
        tailscale_bin: "tailscale".into(),
        dev_mode: false,
        push_contact: "mailto:test@localhost".into(),
        satellite: false,
        node_name: String::new(),
        stdin_eof_wait_for_runs: false,
    };
    let state = AppState {
        config: Arc::new(cfg.clone()),
        db: database.clone(),
        provider: Arc::new(StubProvider),
        provider_status: crate::providers::ProviderStatusCache::new(),
        pending_permission_requests: Arc::new(Mutex::new(std::collections::HashMap::new())),
        pending_ask_requests: Arc::new(Mutex::new(std::collections::HashMap::new())),
        thread_runner: crate::thread_runner::ThreadRunner::new(),
        terminal_manager: crate::terminal::manager::TerminalManager::new(
            std::time::Duration::from_secs(30 * 60),
            std::time::Duration::from_secs(60),
        ),
        git: Arc::new(GitService::new()),
        git_remote: Arc::new(GitRemoteService::new(home_dir)),
        tailscale: crate::tailscale::Tailscale::new("tailscale"),
        machine_grants: crate::machine_grants::MachineGrants::new(),
        orchestration_grants: crate::orchestration_grants::OrchestrationGrants::new(),
        push: crate::push::PushService::disabled(),
        bound_addr: Arc::new(std::sync::OnceLock::new()),
        http_client: reqwest::Client::new(),
        remote_terminals: Arc::new(std::sync::Mutex::new(std::collections::HashMap::new())),
        rate_limiter: crate::security::RateLimiter::new(500, 2.0),
        speech: crate::speech::SpeechService::production(
            &cfg,
            database.clone(),
            reqwest::Client::new(),
        ),
        browser_sessions: crate::browser_sessions::BrowserSessions::default(),
        computer: crate::computer::ComputerUse::new(),
        tunnels: crate::federation_tunnel::TunnelRegistry::default(),
        ssh_transports: crate::ssh_transport::SshTransportRegistry::default(),
        machine_sharing: crate::machine_sharing::MachineSharing::default(),
        local_webui: crate::local_webui::LocalWebuiControl::default(),
    };
    (state, database, user, dir)
}

async fn thread_with_worktree(
    state: &AppState,
    database: &db::Db,
    user: &UserRow,
    dir: &Path,
    id: &str,
) -> (crate::db::ThreadRow, std::path::PathBuf) {
    let repo = dir.join(format!("repo-{id}"));
    std::fs::create_dir_all(&repo).unwrap();
    git(&repo, &["init", "-b", "main"]);
    std::fs::write(repo.join("README.md"), "test").unwrap();
    git(&repo, &["add", "README.md"]);
    git(&repo, &["commit", "-m", "initial"]);

    let project = database
        .create_project(NewProject {
            user_id: user.id,
            name: format!("project-{id}"),
            path: repo.to_string_lossy().to_string(),
            position: 0,
            project_type: "local".into(),
            node_id: None,
        })
        .await
        .unwrap();
    database
        .create_thread(NewThread {
            id: id.into(),
            user_id: user.id,
            project_id: project.id,
            thread_group_id: None,
            title: id.into(),
            title_user_set: false,
            provider_id: "stub".into(),
            model: "stub-1".into(),
            permission_mode: "normal".into(),
            reasoning_effort: String::new(),
            permissions: None,
            branch: None,
            worktree_path: None,
            env_mode: "worktree".into(),
            linked_mr: None,
            node_id: None,
        })
        .await
        .unwrap();
    let mut thread = database.get_thread(id, user.id).await.unwrap().unwrap();
    assert!(!ensure_thread_worktree(state, user, &mut thread)
        .await
        .unwrap());
    let path = std::path::PathBuf::from(thread.worktree_path.clone().unwrap());
    assert!(path.is_dir());
    (thread, path)
}

async fn make_idle(database: &db::Db, id: &str) {
    sqlx::query("UPDATE threads SET last_activity_at = '2020-01-01T00:00:00Z' WHERE id = ?")
        .bind(id)
        .execute(database.pool())
        .await
        .unwrap();
}

#[tokio::test]
async fn idle_cleanup_deletes_only_the_worktree_and_continue_recreates_it() {
    let (state, database, user, dir) = cleanup_state().await;
    database
        .set_worktree_cleanup_settings(WorktreeCleanupSettings {
            merge_enabled: false,
            disk_enabled: false,
            ..WorktreeCleanupSettings::default()
        })
        .await
        .unwrap();
    let (thread, path) = thread_with_worktree(&state, &database, &user, dir.path(), "idle").await;
    let branch = thread.branch.clone().unwrap();
    make_idle(&database, "idle").await;

    let report = super::run_cleanup_once(&state).await;
    assert_eq!(report.deleted, 1, "{report:?}");
    assert!(!path.exists());

    let deleted = database.get_thread("idle", user.id).await.unwrap().unwrap();
    assert_eq!(deleted.worktree_state, "deleted");
    assert_eq!(deleted.branch.as_deref(), Some(branch.as_str()));
    assert!(deleted.worktree_deleted_at.is_some());
    let messages = database.list_messages("idle").await.unwrap();
    assert!(messages
        .iter()
        .any(|m| m.role == "system" && m.content.contains("worktree removed")));
    assert!(state
        .git
        .ref_exists(&dir.path().join("repo-idle"), &branch)
        .await
        .unwrap());

    let mut recreate = deleted;
    assert!(!ensure_thread_worktree(&state, &user, &mut recreate)
        .await
        .unwrap());
    assert_eq!(recreate.branch.as_deref(), Some(branch.as_str()));
    assert_eq!(recreate.worktree_state, "active");
    assert!(recreate.worktree_merged_at.is_none());
    let recreated = std::path::PathBuf::from(recreate.worktree_path.clone().unwrap());
    assert!(recreated.is_dir());
    let stored = database.get_thread("idle", user.id).await.unwrap().unwrap();
    assert_eq!(stored.worktree_state, "active");
    assert!(stored.worktree_deleted_at.is_none());
}

#[tokio::test]
async fn recreation_restores_a_remote_branch_when_the_local_ref_is_gone() {
    let (state, database, user, dir) = cleanup_state().await;
    database
        .set_worktree_cleanup_settings(WorktreeCleanupSettings {
            merge_enabled: false,
            disk_enabled: false,
            ..WorktreeCleanupSettings::default()
        })
        .await
        .unwrap();
    let (thread, path) = thread_with_worktree(&state, &database, &user, dir.path(), "remote").await;
    let branch = thread.branch.clone().unwrap();
    let repo = dir.path().join("repo-remote");
    let remote = dir.path().join("remote.git");
    git(dir.path(), &["init", "--bare", remote.to_str().unwrap()]);
    git(
        &repo,
        &["remote", "add", "origin", remote.to_str().unwrap()],
    );
    git(&repo, &["push", "-u", "origin", &branch]);
    make_idle(&database, "remote").await;

    let report = super::run_cleanup_once(&state).await;
    assert_eq!(report.deleted, 1, "{report:?}");
    assert!(!path.exists());
    git(&repo, &["branch", "-D", &branch]);
    assert!(!state.git.ref_exists(&repo, &branch).await.unwrap());
    assert_eq!(
        state
            .git
            .remote_branch_ref(&repo, &branch)
            .await
            .unwrap()
            .as_deref(),
        Some(format!("origin/{branch}").as_str())
    );

    let mut recreate = database
        .get_thread("remote", user.id)
        .await
        .unwrap()
        .unwrap();
    assert!(!ensure_thread_worktree(&state, &user, &mut recreate)
        .await
        .unwrap());
    assert_eq!(recreate.branch.as_deref(), Some(branch.as_str()));
    assert!(std::path::PathBuf::from(recreate.worktree_path.unwrap()).is_dir());
    assert!(state.git.ref_exists(&repo, &branch).await.unwrap());
}

#[tokio::test]
async fn merge_cleanup_fetches_the_remote_default_branch() {
    let (state, database, user, dir) = cleanup_state().await;
    database
        .set_worktree_cleanup_settings(WorktreeCleanupSettings {
            merge_grace_days: 0,
            idle_enabled: false,
            disk_enabled: false,
            ..WorktreeCleanupSettings::default()
        })
        .await
        .unwrap();
    let (thread, path) = thread_with_worktree(&state, &database, &user, dir.path(), "merged").await;
    let branch = thread.branch.clone().unwrap();
    std::fs::write(path.join("merged.txt"), "merged work").unwrap();
    git(&path, &["add", "merged.txt"]);
    git(&path, &["commit", "-m", "merged work"]);

    let repo = dir.path().join("repo-merged");
    let remote = dir.path().join("merged-remote.git");
    let remote_raw = remote.to_string_lossy().to_string();
    git(dir.path(), &["init", "--bare", "-b", "main", &remote_raw]);
    git(&repo, &["remote", "add", "origin", &remote_raw]);
    git(&repo, &["push", "origin", "main"]);
    git(&repo, &["push", "origin", &branch]);
    git(
        &repo,
        &["update-ref", "-d", &format!("refs/remotes/origin/{branch}")],
    );
    assert!(!state.git.branch_merged(&path, &branch).await.unwrap());

    let merger = dir.path().join("merger");
    let merger_raw = merger.to_string_lossy().to_string();
    git(dir.path(), &["clone", &remote_raw, &merger_raw]);
    let remote_branch = format!("origin/{branch}");
    git(&merger, &["merge", "--no-edit", &remote_branch]);
    git(&merger, &["push", "origin", "main"]);
    assert!(!state.git.branch_merged(&path, &branch).await.unwrap());

    let report = super::run_cleanup_once(&state).await;
    assert_eq!(report.deleted, 1, "{report:?}");
    assert!(!path.exists());
    let row = database
        .get_thread("merged", user.id)
        .await
        .unwrap()
        .unwrap();
    assert_eq!(row.worktree_state, "deleted");
}

#[tokio::test]
async fn recreation_restores_the_branch_from_the_default_when_every_ref_is_gone() {
    let (state, database, user, dir) = cleanup_state().await;
    database
        .set_worktree_cleanup_settings(WorktreeCleanupSettings {
            merge_enabled: false,
            disk_enabled: false,
            ..WorktreeCleanupSettings::default()
        })
        .await
        .unwrap();
    let (thread, path) = thread_with_worktree(&state, &database, &user, dir.path(), "gone").await;
    let branch = thread.branch.clone().unwrap();
    make_idle(&database, "gone").await;

    let report = super::run_cleanup_once(&state).await;
    assert_eq!(report.deleted, 1, "{report:?}");
    assert!(!path.exists());
    let repo = dir.path().join("repo-gone");
    git(&repo, &["branch", "-D", &branch]);
    assert!(!state.git.ref_exists(&repo, &branch).await.unwrap());

    let mut recreate = database.get_thread("gone", user.id).await.unwrap().unwrap();
    assert!(!ensure_thread_worktree(&state, &user, &mut recreate)
        .await
        .unwrap());
    assert_eq!(recreate.branch.as_deref(), Some(branch.as_str()));
    assert!(std::path::PathBuf::from(recreate.worktree_path.unwrap()).is_dir());
    assert!(state.git.ref_exists(&repo, &branch).await.unwrap());
}

#[tokio::test]
async fn missing_active_worktree_is_recreated_before_a_send() {
    let (state, database, user, dir) = cleanup_state().await;
    let (thread, path) =
        thread_with_worktree(&state, &database, &user, dir.path(), "missing").await;
    let branch = thread.branch.clone().unwrap();
    std::fs::remove_dir_all(&path).unwrap();
    assert!(!path.exists());

    let mut recreate = database
        .get_thread("missing", user.id)
        .await
        .unwrap()
        .unwrap();
    assert!(!ensure_thread_worktree(&state, &user, &mut recreate)
        .await
        .unwrap());
    assert_eq!(recreate.branch.as_deref(), Some(branch.as_str()));
    assert!(std::path::PathBuf::from(recreate.worktree_path.unwrap()).is_dir());
}

#[tokio::test]
async fn dirty_then_unpushed_work_is_skipped_until_it_is_merged() {
    let (state, database, user, dir) = cleanup_state().await;
    database
        .set_worktree_cleanup_settings(WorktreeCleanupSettings {
            merge_grace_days: 0,
            disk_enabled: false,
            ..WorktreeCleanupSettings::default()
        })
        .await
        .unwrap();
    let (thread, path) = thread_with_worktree(&state, &database, &user, dir.path(), "safe").await;
    make_idle(&database, "safe").await;
    std::fs::write(path.join("work.txt"), "dirty").unwrap();

    let report = super::run_cleanup_once(&state).await;
    assert_eq!(report.deleted, 0, "{report:?}");
    assert_eq!(report.unsafe_skipped, 1);
    assert!(path.exists());
    let row = database.get_thread("safe", user.id).await.unwrap().unwrap();
    assert_eq!(row.worktree_cleanup_warning.as_deref(), Some("dirty"));

    git(&path, &["add", "work.txt"]);
    git(&path, &["commit", "-m", "work"]);
    let report = super::run_cleanup_once(&state).await;
    assert_eq!(report.deleted, 0, "{report:?}");
    assert_eq!(report.unsafe_skipped, 1);
    let row = database.get_thread("safe", user.id).await.unwrap().unwrap();
    assert_eq!(row.worktree_cleanup_warning.as_deref(), Some("unpushed"));

    let repo = dir.path().join("repo-safe");
    git(&repo, &["merge", thread.branch.as_deref().unwrap()]);
    let report = super::run_cleanup_once(&state).await;
    assert_eq!(report.deleted, 1, "{report:?}");
    assert!(!path.exists());
    let row = database.get_thread("safe", user.id).await.unwrap().unwrap();
    assert_eq!(row.worktree_state, "deleted");
}

#[tokio::test]
async fn active_run_is_never_cleaned_up() {
    let (state, database, user, dir) = cleanup_state().await;
    database
        .set_worktree_cleanup_settings(WorktreeCleanupSettings {
            merge_enabled: false,
            disk_enabled: false,
            ..WorktreeCleanupSettings::default()
        })
        .await
        .unwrap();
    let (_thread, path) = thread_with_worktree(&state, &database, &user, dir.path(), "run").await;
    make_idle(&database, "run").await;
    state
        .thread_runner
        .start("run".into(), user.id, |_run| async move {
            std::future::pending::<()>().await;
            Ok(())
        })
        .await
        .unwrap();

    let report = super::run_cleanup_once(&state).await;
    assert_eq!(report.deleted, 0, "{report:?}");
    assert!(path.exists());
    state.thread_runner.stop("run").await;
}

#[tokio::test]
async fn shared_worktree_reference_is_never_cleaned_up() {
    let (state, database, user, dir) = cleanup_state().await;
    database
        .set_worktree_cleanup_settings(WorktreeCleanupSettings {
            merge_enabled: false,
            disk_enabled: false,
            ..WorktreeCleanupSettings::default()
        })
        .await
        .unwrap();
    let (thread, path) = thread_with_worktree(&state, &database, &user, dir.path(), "shared").await;
    let repo = dir.path().join("repo-shared");
    let project = database
        .get_project_by_path(user.id, &repo.to_string_lossy())
        .await
        .unwrap()
        .unwrap();
    database
        .create_thread(NewThread {
            id: "shared-other".into(),
            user_id: user.id,
            project_id: project.id,
            thread_group_id: None,
            title: "shared-other".into(),
            title_user_set: false,
            provider_id: "stub".into(),
            model: "stub-1".into(),
            permission_mode: "normal".into(),
            reasoning_effort: String::new(),
            permissions: None,
            branch: thread.branch.clone(),
            worktree_path: thread.worktree_path.clone(),
            env_mode: "worktree".into(),
            linked_mr: None,
            node_id: None,
        })
        .await
        .unwrap();
    make_idle(&database, "shared").await;
    make_idle(&database, "shared-other").await;

    let report = super::run_cleanup_once(&state).await;
    assert_eq!(report.deleted, 0, "{report:?}");
    assert!(path.exists());
}

#[tokio::test]
async fn new_unsafe_work_before_removal_cancels_the_delete() {
    let (state, database, user, dir) = cleanup_state().await;
    let (thread, path) =
        thread_with_worktree(&state, &database, &user, dir.path(), "dirty-race").await;
    let candidate = match super::inspect::inspect_thread(&state, &thread)
        .await
        .unwrap()
    {
        super::Inspection::Eligible(candidate) => candidate,
        _ => panic!("expected an eligible worktree"),
    };
    std::fs::write(path.join("dirty.txt"), "dirty").unwrap();

    let deleted =
        super::removal::remove_candidate(&state, &thread, &candidate, super::CleanupReason::Idle)
            .await
            .unwrap();
    assert!(!deleted);
    assert!(path.exists());
    let row = database
        .get_thread("dirty-race", user.id)
        .await
        .unwrap()
        .unwrap();
    assert_eq!(row.worktree_cleanup_warning.as_deref(), Some("dirty"));
}

#[tokio::test]
async fn activity_during_removal_cancels_the_delete() {
    let (state, database, user, dir) = cleanup_state().await;
    let (thread, path) = thread_with_worktree(&state, &database, &user, dir.path(), "race").await;
    sqlx::query("UPDATE threads SET last_activity_at = '2099-01-01T00:00:00Z' WHERE id = 'race'")
        .execute(database.pool())
        .await
        .unwrap();
    let candidate = match super::inspect::inspect_thread(&state, &thread)
        .await
        .unwrap()
    {
        super::Inspection::Eligible(candidate) => candidate,
        _ => panic!("expected an eligible worktree"),
    };

    let deleted =
        super::removal::remove_candidate(&state, &thread, &candidate, super::CleanupReason::Idle)
            .await
            .unwrap();
    assert!(!deleted);
    assert!(path.exists());
}

#[test]
fn age_checks_use_configured_day_granularity() {
    let now = chrono::DateTime::parse_from_rfc3339("2026-01-11T00:00:00Z")
        .unwrap()
        .with_timezone(&chrono::Utc);
    assert!(super::older_than_days("2026-01-01T00:00:00Z", now, 10));
    assert!(!super::older_than_days("2026-01-01T00:00:01Z", now, 10));
    assert!(super::older_than_days("2026-01-10T00:00:00Z", now, 1));
    assert!(!super::older_than_days("not-a-date", now, 1));
    assert!(
        super::cleanup_time_key("2026-01-01T00:00:00Z")
            < super::cleanup_time_key("2026-01-02T00:00:00Z")
    );
    assert_eq!(super::cleanup_time_key("not-a-date"), 0);
}

#[test]
fn disk_pressure_continues_until_the_lower_target() {
    assert!(super::disk_pressure_active(90, false, 90, 80));
    assert!(super::disk_pressure_active(85, true, 90, 80));
    assert!(!super::disk_pressure_active(85, false, 90, 80));
    assert!(!super::disk_pressure_active(80, true, 90, 80));
}

#[test]
fn worktree_repo_lock_keys_are_scoped_to_the_host() {
    let git = Arc::new(GitService::new());
    let local = Target {
        git: GitBackend::Local(git.clone()),
        node: None,
        node_id: None,
    };
    let remote = Target {
        git: GitBackend::Local(git),
        node: None,
        node_id: Some("node-1".into()),
    };
    let repo = Path::new("/tmp/project");

    assert_eq!(
        worktree_repo_lock_key(&local, repo),
        worktree_repo_lock_key(&local, repo)
    );
    assert_ne!(
        worktree_repo_lock_key(&local, repo),
        worktree_repo_lock_key(&remote, repo)
    );
}

#[tokio::test]
async fn removal_waits_for_the_repository_worktree_lock() {
    let (state, database, user, dir) = cleanup_state().await;
    let (thread, path) = thread_with_worktree(&state, &database, &user, dir.path(), "locked").await;
    let candidate = match super::inspect::inspect_thread(&state, &thread)
        .await
        .unwrap()
    {
        super::Inspection::Eligible(candidate) => candidate,
        _ => panic!("expected an eligible worktree"),
    };
    let key = worktree_repo_lock_key(&candidate.target, &candidate.repo_path);
    let repo_lock = state.git.worktree_creation_lock(&key).await;
    let guard = repo_lock.lock().await;

    let removal_state = state.clone();
    let removal_thread = thread.clone();
    let mut removal = tokio::spawn(async move {
        super::removal::remove_candidate(
            &removal_state,
            &removal_thread,
            &candidate,
            super::CleanupReason::Manual,
        )
        .await
    });
    tokio::select! {
        result = &mut removal => panic!("removal bypassed the repository lock: {result:?}"),
        () = tokio::time::sleep(std::time::Duration::from_millis(100)) => {}
    }
    drop(guard);

    assert!(removal.await.unwrap().unwrap());
    assert!(!path.exists());
}
