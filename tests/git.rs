//! Integration tests for Git branch and worktree support.

#![cfg(test)]

use std::os::unix::fs::PermissionsExt;
use std::path::Path;
use std::process::Command;
use std::time::Duration;

use tempfile::TempDir;

use devinorium::git::{GitRemoteService, GitService, IssueAction, MergeRequestAction};

fn git_cli(args: &[&str], cwd: &Path) {
    let out = Command::new("git")
        .args(args)
        .current_dir(cwd)
        .env("GIT_AUTHOR_NAME", "Test")
        .env("GIT_AUTHOR_EMAIL", "test@example.com")
        .env("GIT_COMMITTER_NAME", "Test")
        .env("GIT_COMMITTER_EMAIL", "test@example.com")
        .output()
        .expect("git command failed");
    assert!(
        out.status.success(),
        "{}",
        String::from_utf8_lossy(&out.stderr)
    );
}

fn make_repo() -> TempDir {
    let tmp = TempDir::new().unwrap();
    git_cli(&["init"], tmp.path());
    // Local identity so commits through GitService work without a global config.
    git_cli(&["config", "user.email", "test@example.com"], tmp.path());
    git_cli(&["config", "user.name", "Test"], tmp.path());
    std::fs::write(tmp.path().join("file.txt"), "hello").unwrap();
    git_cli(&["add", "file.txt"], tmp.path());
    git_cli(&["commit", "-m", "initial"], tmp.path());
    tmp
}

#[tokio::test]
async fn detects_git_repository() {
    let tmp = make_repo();
    let svc = GitService::new();
    let status = svc.repo_status(tmp.path(), false).await.unwrap();
    assert!(status.is_repo);
    assert!(!status.branch.is_empty());
}

#[tokio::test]
async fn repo_status_force_refreshes_after_external_branch_switch() {
    let tmp = make_repo();
    git_cli(&["checkout", "-b", "main"], tmp.path());
    let svc = GitService::new();

    let status = svc.repo_status(tmp.path(), false).await.unwrap();
    assert_eq!(status.branch, "main");

    // Switch branch outside the service (e.g. an AI agent).
    git_cli(&["checkout", "-b", "ai-switch"], tmp.path());

    // Cached status still reports the old branch.
    let cached = svc.repo_status(tmp.path(), false).await.unwrap();
    assert_eq!(cached.branch, "main");

    // Forced status picks up the new branch.
    let forced = svc.repo_status(tmp.path(), true).await.unwrap();
    assert_eq!(forced.branch, "ai-switch");
}

#[tokio::test]
async fn branches_force_refreshes_after_external_branch_switch() {
    let tmp = make_repo();
    git_cli(&["checkout", "-b", "main"], tmp.path());
    let svc = GitService::new();

    let branches = svc.branches(tmp.path(), None, None, false).await.unwrap();
    let current = branches.iter().find(|b| b.is_current).map(|b| &b.name);
    assert_eq!(current, Some(&"main".to_string()));

    git_cli(&["checkout", "-b", "ai-switch"], tmp.path());

    // Forced branch list reflects the new current branch.
    let forced = svc.branches(tmp.path(), None, None, true).await.unwrap();
    let current = forced.iter().find(|b| b.is_current).map(|b| &b.name);
    assert_eq!(current, Some(&"ai-switch".to_string()));
}

#[tokio::test]
async fn non_repo_returns_not_repo() {
    let tmp = TempDir::new().unwrap();
    let svc = GitService::new();
    let status = svc.repo_status(tmp.path(), false).await.unwrap();
    assert!(!status.is_repo);
}

#[tokio::test]
async fn lists_branches_sorted_by_current_first() {
    let tmp = make_repo();
    git_cli(&["checkout", "-b", "feature-1"], tmp.path());
    git_cli(&["checkout", "-b", "feature-2"], tmp.path());

    let svc = GitService::new();
    let branches = svc.branches(tmp.path(), None, None, false).await.unwrap();

    assert!(!branches.is_empty());
    let current = branches.iter().find(|b| b.is_current).map(|b| &b.name);
    assert_eq!(current, Some(&"feature-2".to_string()));
    assert!(branches[0].is_current);
}

#[tokio::test]
async fn lists_branches_marks_default_from_origin_head() {
    let tmp = make_repo();
    git_cli(&["branch", "-M", "main"], tmp.path());
    git_cli(&["checkout", "-b", "feature"], tmp.path());

    let origin = TempDir::new().unwrap();
    git_cli(&["init", "--bare"], origin.path());
    let origin_url = origin.path().to_str().unwrap();
    git_cli(&["remote", "add", "origin", origin_url], tmp.path());
    git_cli(&["push", "origin", "main"], tmp.path());
    git_cli(&["symbolic-ref", "HEAD", "refs/heads/main"], origin.path());
    git_cli(&["remote", "set-head", "origin", "-a"], tmp.path());

    let svc = GitService::new();
    let branches = svc.branches(tmp.path(), None, None, false).await.unwrap();

    let current = branches.iter().find(|b| b.is_current).unwrap();
    assert_eq!(current.name, "feature");

    let default = branches.iter().find(|b| b.is_default).unwrap();
    assert_eq!(default.name, "main");
}

#[tokio::test]
async fn filters_branches_by_query() {
    let tmp = make_repo();
    git_cli(&["checkout", "-b", "feature-a"], tmp.path());
    git_cli(&["checkout", "-b", "feature-b"], tmp.path());

    let svc = GitService::new();
    let branches = svc
        .branches(tmp.path(), Some("feature-a"), None, false)
        .await
        .unwrap();
    assert_eq!(branches.len(), 1);
    assert_eq!(branches[0].name, "feature-a");
}

#[tokio::test]
async fn creates_branch_without_switch() {
    let tmp = make_repo();
    let svc = GitService::new();
    let name = svc
        .create_branch(tmp.path(), "new-branch", None, false)
        .await
        .unwrap();
    assert_eq!(name, "new-branch");

    let out = Command::new("git")
        .args(["rev-parse", "--verify", "new-branch"])
        .current_dir(tmp.path())
        .output()
        .unwrap();
    assert!(out.status.success());
}

#[tokio::test]
async fn creates_and_switches_branch() {
    let tmp = make_repo();
    let svc = GitService::new();
    svc.create_branch(tmp.path(), "switched", None, true)
        .await
        .unwrap();
    let head = Command::new("git")
        .args(["rev-parse", "--abbrev-ref", "HEAD"])
        .current_dir(tmp.path())
        .output()
        .unwrap();
    assert_eq!(String::from_utf8_lossy(&head.stdout).trim(), "switched");
}

#[tokio::test]
async fn rejects_path_traversal_in_worktree_name() {
    let tmp = make_repo();
    let svc = GitService::new();
    let err = svc
        .create_worktree(tmp.path(), "../escape", "HEAD", false)
        .await
        .unwrap_err();
    assert!(matches!(err, devinorium::git::GitError::Other(_)));
    assert!(!tmp.path().parent().unwrap().join("escape").exists());
}

#[tokio::test]
async fn rejects_invalid_branch_name() {
    let tmp = make_repo();
    let svc = GitService::new();
    let err = svc
        .create_branch(tmp.path(), "../bad", None, false)
        .await
        .unwrap_err();
    assert!(matches!(err, devinorium::git::GitError::Other(_)));
}

#[tokio::test]
async fn cannot_remove_main_worktree() {
    let tmp = make_repo();
    let svc = GitService::new();
    let err = svc
        .remove_worktree(tmp.path(), tmp.path())
        .await
        .unwrap_err();
    assert!(matches!(err, devinorium::git::GitError::Other(_)));
}

#[tokio::test]
async fn cannot_remove_unknown_worktree() {
    let tmp = make_repo();
    let svc = GitService::new();
    let err = svc
        .remove_worktree(tmp.path(), Path::new("/tmp/nowhere"))
        .await
        .unwrap_err();
    assert!(matches!(err, devinorium::git::GitError::Other(_)));
}

#[tokio::test]
async fn worktree_create_and_remove() {
    let tmp = make_repo();
    let svc = GitService::new();
    let wt = svc
        .create_worktree(tmp.path(), "wt1", "HEAD", true)
        .await
        .unwrap();
    assert!(wt.path.exists());

    let worktrees = svc.worktrees(tmp.path(), false).await.unwrap();
    assert!(worktrees.iter().any(|w| w.path == wt.path));

    svc.remove_worktree(tmp.path(), &wt.path).await.unwrap();
    let worktrees = svc.worktrees(tmp.path(), false).await.unwrap();
    assert!(!worktrees.iter().any(|w| w.path == wt.path));
}

#[tokio::test]
async fn delete_branch_removes_and_tolerates_missing() {
    let tmp = make_repo();
    let svc = GitService::new();
    svc.create_branch(tmp.path(), "gone", None, false)
        .await
        .unwrap();
    svc.delete_branch(tmp.path(), "gone").await.unwrap();

    let out = Command::new("git")
        .args(["rev-parse", "--verify", "gone"])
        .current_dir(tmp.path())
        .output()
        .unwrap();
    assert!(!out.status.success());

    // Deleting twice is not an error.
    svc.delete_branch(tmp.path(), "gone").await.unwrap();

    // An unsafe name is still rejected.
    let err = svc.delete_branch(tmp.path(), "../bad").await.unwrap_err();
    assert!(matches!(err, devinorium::git::GitError::Other(_)));
}

#[tokio::test]
async fn prune_worktrees_drops_stale_registration() {
    let tmp = make_repo();
    let svc = GitService::new();
    let wt = svc
        .create_worktree(tmp.path(), "wt-stale", "HEAD", true)
        .await
        .unwrap();
    std::fs::remove_dir_all(&wt.path).unwrap();

    svc.prune_worktrees(tmp.path()).await.unwrap();
    let worktrees = svc.worktrees(tmp.path(), true).await.unwrap();
    assert!(!worktrees.iter().any(|w| w.path == wt.path));
}

#[tokio::test]
async fn auto_worktree_uses_slashed_branch_and_external_path() {
    let tmp = make_repo();
    git_cli(&["checkout", "-b", "main"], tmp.path());
    let svc = GitService::new();
    let branch = devinorium::git::service::worktree::temporary_worktree_branch_name();
    let worktree_path = devinorium::git::service::worktree::managed_worktree_path(
        tmp.path(),
        &branch,
        tmp.path().parent().unwrap(),
    );
    let wt = svc
        .create_worktree_at(tmp.path(), &branch, "HEAD", &worktree_path, true)
        .await
        .unwrap();

    assert!(wt.path.exists());
    assert_eq!(wt.branch, Some(branch.clone()));
    assert!(devinorium::git::service::worktree::is_temporary_worktree_branch(&branch));

    let head = std::process::Command::new("git")
        .args(["rev-parse", "--abbrev-ref", "HEAD"])
        .current_dir(&wt.path)
        .output()
        .unwrap();
    assert_eq!(std::str::from_utf8(&head.stdout).unwrap().trim(), branch);
}

#[tokio::test]
async fn repo_status_includes_ahead_and_behind() {
    let local = make_repo();
    git_cli(&["checkout", "-b", "main"], local.path());

    let remote = TempDir::new().unwrap();
    git_cli(&["init", "--bare"], remote.path());
    git_cli(
        &["remote", "add", "origin", remote.path().to_str().unwrap()],
        local.path(),
    );
    git_cli(&["push", "-u", "origin", "main"], local.path());

    std::fs::write(local.path().join("file2.txt"), "hello2").unwrap();
    git_cli(&["add", "file2.txt"], local.path());
    git_cli(&["commit", "-m", "second"], local.path());

    let svc = GitService::new();
    let status = svc.repo_status(local.path(), false).await.unwrap();
    assert_eq!(status.branch, "main");
    assert_eq!(status.ahead, 1);
    assert_eq!(status.behind, 0);

    let branches = svc.branches(local.path(), None, None, false).await.unwrap();
    let main = branches.iter().find(|b| b.name == "main").unwrap();
    assert_eq!(main.ahead, 1);
    assert_eq!(main.behind, 0);

    svc.push(local.path()).await.unwrap();
    let status = svc.repo_status(local.path(), false).await.unwrap();
    assert_eq!(status.ahead, 0);
    assert_eq!(status.behind, 0);
}

#[tokio::test]
async fn list_branches_dedupes_local_and_remote_with_same_name() {
    let local = make_repo();
    git_cli(&["checkout", "-b", "main"], local.path());

    let remote = TempDir::new().unwrap();
    git_cli(&["init", "--bare"], remote.path());
    git_cli(
        &["remote", "add", "origin", remote.path().to_str().unwrap()],
        local.path(),
    );
    git_cli(&["push", "-u", "origin", "main"], local.path());

    // Create a remote-only branch with no local counterpart so it should
    // still appear in the list.
    let other = TempDir::new().unwrap();
    git_cli(
        &["clone", remote.path().to_str().unwrap(), "."],
        other.path(),
    );
    git_cli(&["checkout", "-b", "feature", "origin/main"], other.path());
    std::fs::write(other.path().join("f.txt"), "x").unwrap();
    git_cli(&["add", "f.txt"], other.path());
    git_cli(&["commit", "-m", "feature"], other.path());
    git_cli(&["push", "-u", "origin", "feature"], other.path());
    git_cli(&["fetch", "origin"], local.path());

    let svc = GitService::new();
    let branches = svc.branches(local.path(), None, None, false).await.unwrap();

    // `main` exists both locally and as `origin/main`; only one entry.
    let main_entries = branches.iter().filter(|b| b.name == "main").count();
    assert_eq!(main_entries, 1);
    // No `origin/main` entry should leak through.
    assert!(branches.iter().all(|b| b.name != "origin/main"));

    // `feature` has no local branch, so the remote ref is kept.
    let feature = branches.iter().find(|b| b.name == "origin/feature");
    assert!(feature.is_some(), "remote-only branch should be listed");
    assert!(feature.unwrap().is_remote);

    // `origin/HEAD` is a symbolic ref, not a real branch, and must not appear.
    assert!(branches.iter().all(|b| b.name != "origin/HEAD"));
}

#[tokio::test]
async fn list_branches_dedupes_slashed_branch_name() {
    let local = make_repo();
    git_cli(&["checkout", "-b", "main"], local.path());

    let remote = TempDir::new().unwrap();
    git_cli(&["init", "--bare"], remote.path());
    git_cli(
        &["remote", "add", "origin", remote.path().to_str().unwrap()],
        local.path(),
    );
    git_cli(&["push", "-u", "origin", "main"], local.path());

    // Create a slashed branch both locally and on the remote.
    git_cli(&["checkout", "-b", "feature/foo", "main"], local.path());
    git_cli(&["push", "-u", "origin", "feature/foo"], local.path());
    git_cli(&["checkout", "main"], local.path());
    git_cli(&["fetch", "origin"], local.path());

    let svc = GitService::new();
    let branches = svc.branches(local.path(), None, None, false).await.unwrap();

    // Only one entry for `feature/foo`; no `origin/feature/foo` duplicate.
    let foo_entries = branches.iter().filter(|b| b.name == "feature/foo").count();
    assert_eq!(foo_entries, 1);
    assert!(branches.iter().all(|b| b.name != "origin/feature/foo"));
}

#[tokio::test]
async fn pull_fast_forwards_behind_commits() {
    let local = make_repo();
    git_cli(&["checkout", "-b", "main"], local.path());

    let remote = TempDir::new().unwrap();
    git_cli(&["init", "--bare"], remote.path());
    git_cli(
        &["remote", "add", "origin", remote.path().to_str().unwrap()],
        local.path(),
    );
    git_cli(&["push", "-u", "origin", "main"], local.path());

    let other = TempDir::new().unwrap();
    git_cli(
        &["clone", remote.path().to_str().unwrap(), "."],
        other.path(),
    );
    git_cli(&["checkout", "-b", "main", "origin/main"], other.path());
    std::fs::write(other.path().join("file2.txt"), "from other").unwrap();
    git_cli(&["add", "file2.txt"], other.path());
    git_cli(&["commit", "-m", "remote commit"], other.path());
    git_cli(&["push", "-u", "origin", "main"], other.path());
    git_cli(&["fetch", "origin"], local.path());

    let svc = GitService::new();
    let status = svc.repo_status(local.path(), false).await.unwrap();
    assert_eq!(status.branch, "main");
    assert_eq!(status.behind, 1);
    assert_eq!(status.ahead, 0);

    svc.pull(local.path()).await.unwrap();
    let status = svc.repo_status(local.path(), false).await.unwrap();
    assert_eq!(status.behind, 0);
    assert_eq!(status.ahead, 0);
    assert!(local.path().join("file2.txt").exists());
}

#[tokio::test]
async fn pulls_non_current_branch_without_checking_out() {
    let local = make_repo();
    git_cli(&["checkout", "-b", "main"], local.path());

    let remote = TempDir::new().unwrap();
    git_cli(&["init", "--bare"], remote.path());
    git_cli(
        &["remote", "add", "origin", remote.path().to_str().unwrap()],
        local.path(),
    );
    git_cli(&["push", "-u", "origin", "main"], local.path());

    let other = TempDir::new().unwrap();
    git_cli(
        &["clone", remote.path().to_str().unwrap(), "."],
        other.path(),
    );
    git_cli(&["checkout", "-b", "feature", "origin/main"], other.path());
    std::fs::write(other.path().join("file2.txt"), "from other").unwrap();
    git_cli(&["add", "file2.txt"], other.path());
    git_cli(&["commit", "-m", "feature commit"], other.path());
    git_cli(&["push", "-u", "origin", "feature"], other.path());

    git_cli(&["fetch", "origin", "feature"], local.path());
    git_cli(&["branch", "feature", "main"], local.path());
    git_cli(
        &["branch", "--set-upstream-to=origin/feature", "feature"],
        local.path(),
    );

    let svc = GitService::new();

    let branches = svc.branches(local.path(), None, None, false).await.unwrap();
    let feature = branches.iter().find(|b| b.name == "feature").unwrap();
    assert_eq!(feature.behind, 1);

    svc.pull_branch(local.path(), "feature").await.unwrap();

    let origin_feature = Command::new("git")
        .args(["rev-parse", "origin/feature"])
        .current_dir(local.path())
        .output()
        .unwrap();
    let local_feature = Command::new("git")
        .args(["rev-parse", "feature"])
        .current_dir(local.path())
        .output()
        .unwrap();
    assert_eq!(origin_feature.stdout, local_feature.stdout);

    let head = Command::new("git")
        .args(["rev-parse", "--abbrev-ref", "HEAD"])
        .current_dir(local.path())
        .output()
        .unwrap();
    assert_eq!(String::from_utf8_lossy(&head.stdout).trim(), "main");
    assert!(!local.path().join("file2.txt").exists());
}

#[tokio::test]
async fn fetch_updates_remote_tracking_and_reveals_behind() {
    let local = make_repo();
    git_cli(&["checkout", "-b", "main"], local.path());

    let remote = TempDir::new().unwrap();
    git_cli(&["init", "--bare"], remote.path());
    git_cli(
        &["remote", "add", "origin", remote.path().to_str().unwrap()],
        local.path(),
    );
    git_cli(&["push", "-u", "origin", "main"], local.path());

    let other = TempDir::new().unwrap();
    git_cli(
        &["clone", remote.path().to_str().unwrap(), "."],
        other.path(),
    );
    git_cli(&["checkout", "-b", "main", "origin/main"], other.path());
    std::fs::write(other.path().join("file2.txt"), "from other").unwrap();
    git_cli(&["add", "file2.txt"], other.path());
    git_cli(&["commit", "-m", "remote commit"], other.path());
    git_cli(&["push", "origin", "main"], other.path());

    let svc = GitService::new();
    let status = svc.repo_status(local.path(), false).await.unwrap();
    assert_eq!(status.behind, 0);

    svc.fetch(local.path()).await.unwrap();
    let status = svc.repo_status(local.path(), false).await.unwrap();
    assert_eq!(status.behind, 1);
    assert_eq!(status.ahead, 0);
}

#[tokio::test]
async fn checkout_refreshes_behind_after_remote_commit() {
    let local = make_repo();
    git_cli(&["checkout", "-b", "main"], local.path());

    let remote = TempDir::new().unwrap();
    git_cli(&["init", "--bare"], remote.path());
    git_cli(
        &["remote", "add", "origin", remote.path().to_str().unwrap()],
        local.path(),
    );
    git_cli(&["push", "-u", "origin", "main"], local.path());

    let other = TempDir::new().unwrap();
    git_cli(
        &["clone", remote.path().to_str().unwrap(), "."],
        other.path(),
    );
    git_cli(&["checkout", "-b", "main", "origin/main"], other.path());
    std::fs::write(other.path().join("file2.txt"), "from other").unwrap();
    git_cli(&["add", "file2.txt"], other.path());
    git_cli(&["commit", "-m", "remote commit"], other.path());
    git_cli(&["push", "origin", "main"], other.path());

    // Start on a different local branch, then switch to main.
    git_cli(&["checkout", "-b", "feature"], local.path());

    let svc = GitService::new();
    svc.checkout(local.path(), "main", false).await.unwrap();
    let status = svc.repo_status(local.path(), false).await.unwrap();
    assert_eq!(status.branch, "main");
    assert_eq!(status.behind, 1);
    assert_eq!(status.ahead, 0);
}

#[tokio::test]
async fn checkout_succeeds_when_fetch_fails() {
    let local = make_repo();
    git_cli(&["checkout", "-b", "main"], local.path());
    git_cli(&["checkout", "-b", "feature"], local.path());

    // Add a remote that does not exist so fetch fails, but the branch exists.
    git_cli(
        &["remote", "add", "origin", "/nonexistent/bare/repo.git"],
        local.path(),
    );

    let svc = GitService::new();
    let name = svc.checkout(local.path(), "main", false).await.unwrap();
    assert_eq!(name, "main");
    let head = Command::new("git")
        .args(["rev-parse", "--abbrev-ref", "HEAD"])
        .current_dir(local.path())
        .output()
        .unwrap();
    assert_eq!(String::from_utf8_lossy(&head.stdout).trim(), "main");
}

fn write_fake_glab(dir: &Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("glab");
    let script = r#"#!/bin/sh
set -e
if [ "$1" = "config" ] && [ "$2" = "set" ]; then
  if [ "$3" = "token" ]; then
    mkdir -p "$XDG_CONFIG_HOME"
    printf '%s' "$4" > "$XDG_CONFIG_HOME/token"
  fi
  exit 0
fi
if [ "$1" = "auth" ] && [ "$2" = "status" ]; then
  host="gitlab.com"
  if [ "$3" = "--hostname" ]; then
    host="$4"
  fi
  if [ -f "$XDG_CONFIG_HOME/token" ] && [ -s "$XDG_CONFIG_HOME/token" ]; then
    echo "$host"
    echo "  Logged in to $host as testuser"
    exit 0
  else
    echo "$host"
    echo "  ! No token found"
    exit 1
  fi
fi
if [ "$1" = "auth" ] && [ "$2" = "logout" ]; then
  rm -f "$XDG_CONFIG_HOME/token"
  echo "Successfully logged out"
  exit 0
fi
if [ "$1" = "api" ]; then
  path="$2"
  host="gitlab.com"
  if [ "$3" = "--hostname" ]; then
    host="$4"
  fi
  printf '{"host":"%s","path":"%s"}\n' "$host" "$path"
  exit 0
fi
echo "unknown glab command: $*" >&2
exit 1
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

fn write_fake_gh(dir: &Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("gh");
    let script = r#"#!/bin/sh
set -e
if [ "$1" = "auth" ] && [ "$2" = "status" ]; then
  host="github.com"
  if [ "$3" = "--hostname" ]; then
    host="$4"
  fi
  if [ -f "$XDG_CONFIG_HOME/token" ] && [ -s "$XDG_CONFIG_HOME/token" ]; then
    echo "$host"
    echo "  Logged in to $host account testuser"
    echo "  - Active account: true"
    exit 0
  else
    echo "$host"
    echo "  x Not logged in to $host"
    exit 1
  fi
fi
if [ "$1" = "auth" ] && [ "$2" = "token" ]; then
  if [ -f "$XDG_CONFIG_HOME/token" ] && [ -s "$XDG_CONFIG_HOME/token" ]; then
    cat "$XDG_CONFIG_HOME/token"
    exit 0
  fi
  echo "no token" >&2
  exit 1
fi
if [ "$1" = "auth" ] && [ "$2" = "logout" ]; then
  rm -f "$XDG_CONFIG_HOME/token"
  echo "Logged out of github.com"
  exit 0
fi
if [ "$1" = "api" ]; then
  path="$2"
  host="github.com"
  if [ "$3" = "--hostname" ]; then
    host="$4"
  fi
  printf '{"host":"%s","path":"%s"}\n' "$host" "$path"
  exit 0
fi
echo "unknown gh command: $*" >&2
exit 1
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

fn write_gh_token_file(config_root: &Path, user_id: i64) {
    let token_file = config_root
        .join("gh")
        .join(user_id.to_string())
        .join(".config")
        .join("token");
    std::fs::create_dir_all(token_file.parent().unwrap()).unwrap();
    std::fs::write(&token_file, "gho-test-token").unwrap();
}

#[tokio::test]
async fn git_remote_connection_list_reflects_glab_status() {
    let tmp = TempDir::new().unwrap();
    let glab = write_fake_glab(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root, Some(glab));

    let list = svc.connections(1).await;
    assert_eq!(list.len(), 2);
    assert_eq!(list[0].id, "gitlab");
    assert!(!list[0].authed);
    assert_eq!(list[1].id, "github");
    assert!(!list[1].enabled);
    assert!(!list[1].coming_soon);
}

#[tokio::test]
async fn git_remote_gitlab_login_and_logout() {
    let tmp = TempDir::new().unwrap();
    let glab = write_fake_glab(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root.clone(), Some(glab));

    // Simulate a pre-authenticated glab CLI by writing the token it expects.
    let token_file = config_root
        .join("glab")
        .join("1")
        .join(".config")
        .join("token");
    std::fs::create_dir_all(token_file.parent().unwrap()).unwrap();
    std::fs::write(&token_file, "glpat-test-token").unwrap();

    let status = svc.login_gitlab(1, None).await.unwrap();
    assert!(status.authed);
    assert_eq!(status.account.as_deref(), Some("testuser"));
    assert_eq!(status.host, "gitlab.com");

    let after_login = svc.connections(1).await;
    assert!(after_login[0].authed);

    svc.logout_gitlab(1, None).await.unwrap();

    let after_logout = svc.connections(1).await;
    assert!(!after_logout[0].authed);
}

#[tokio::test]
async fn git_remote_gitlab_login_uses_custom_host() {
    let tmp = TempDir::new().unwrap();
    let glab = write_fake_glab(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root.clone(), Some(glab));

    let token_file = config_root
        .join("glab")
        .join("1")
        .join(".config")
        .join("token");
    std::fs::create_dir_all(token_file.parent().unwrap()).unwrap();
    std::fs::write(&token_file, "glpat-test-token").unwrap();

    let status = svc
        .login_gitlab(1, Some("gitlab.example.com"))
        .await
        .unwrap();
    assert_eq!(status.host, "gitlab.example.com");
    assert!(status.authed);
}

fn write_fake_glab_with_pipelines(dir: &std::path::Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("glab");
    let script = r#"#!/bin/sh
set -e
if [ "$1" = "config" ] && [ "$2" = "set" ]; then
  if [ "$3" = "token" ]; then
    mkdir -p "$XDG_CONFIG_HOME"
    printf '%s' "$4" > "$XDG_CONFIG_HOME/token"
  fi
  exit 0
fi
if [ "$1" = "auth" ] && [ "$2" = "status" ]; then
  host="gitlab.com"
  if [ "$3" = "--hostname" ]; then
    host="$4"
  fi
  if [ -f "$XDG_CONFIG_HOME/token" ] && [ -s "$XDG_CONFIG_HOME/token" ]; then
    echo "$host"
    echo "  Logged in to $host as testuser"
    exit 0
  else
    echo "$host"
    echo "  ! No token found"
    exit 1
  fi
fi
if [ "$1" = "api" ]; then
  path="$2"
  case "$path" in
    *"/pipelines"*)
      if echo "$path" | grep -q "empty"; then
        printf '[]\n'
      else
        printf '[{"id":42,"status":"success","name":"test-and-build","web_url":"https://gitlab.example.com/group/project/-/pipelines/42","ref":"feature"}]\n'
      fi
      exit 0
      ;;
  esac
  printf '{"host":"%s","path":"%s"}\n' "$host" "$path"
  exit 0
fi
echo "unknown glab command: $*" >&2
exit 1
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

fn write_garbage_glab(dir: &std::path::Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("glab");
    std::fs::write(&bin, "#!/bin/sh\necho 'garbage output'\nexit 1\n").unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

/// Fake `glab` that serves a single job and its trace.
fn write_fake_glab_with_job_logs(dir: &std::path::Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("glab");
    let script = r#"#!/bin/sh
if [ "$1" = "api" ]; then
  path="$2"
  case "$path" in
    *"/trace")
      printf 'line one\nline two\n'
      exit 0
      ;;
    *"/jobs/"*)
      printf '{"id":101,"name":"cargo test","status":"running","stage":"test","web_url":"https://gitlab.example.com/-/jobs/101","started_at":"2026-01-01T00:00:00Z","finished_at":"","duration":0}\n'
      exit 0
      ;;
  esac
fi
echo "unknown glab command: $*" >&2
exit 1
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

/// Fake `glab` that returns 404 for a job trace.
fn write_fake_glab_with_missing_job_trace(dir: &std::path::Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("glab");
    let script = r#"#!/bin/sh
if [ "$1" = "api" ]; then
  path="$2"
  case "$path" in
    *"/trace")
      echo '404 Not Found' >&2
      exit 1
      ;;
    *"/jobs/"*)
      printf '{"id":101,"name":"cargo test","status":"running","stage":"test","web_url":"https://gitlab.example.com/-/jobs/101","started_at":"2026-01-01T00:00:00Z","finished_at":"","duration":0}\n'
      exit 0
      ;;
  esac
fi
echo "unknown glab command: $*" >&2
exit 1
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

#[tokio::test]
async fn git_remote_gitlab_api_forwards_path_and_host() {
    let tmp = TempDir::new().unwrap();
    let glab = write_fake_glab(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root, Some(glab));

    let out = svc
        .gitlab_api(
            1,
            "gitlab.example.com",
            "projects/group%2Fproject/merge_requests/1",
        )
        .await
        .unwrap();
    let v: serde_json::Value = serde_json::from_str(&out).unwrap();
    assert_eq!(v["host"], "gitlab.example.com");
    assert_eq!(v["path"], "projects/group%2Fproject/merge_requests/1");
}

#[tokio::test]
async fn git_remote_gitlab_api_rejects_non_project_paths() {
    let tmp = TempDir::new().unwrap();
    let glab = write_fake_glab(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root, Some(glab));

    let err = svc
        .gitlab_api(1, "gitlab.com", "groups/some-group")
        .await
        .unwrap_err();
    assert!(matches!(err, devinorium::git::RemoteError::StatusFailed(_)));
}

#[tokio::test]
async fn git_remote_gitlab_pipelines_parses_and_sorts_list() {
    let tmp = TempDir::new().unwrap();
    let glab = write_fake_glab_with_pipelines(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root, Some(glab));

    let pipelines = svc
        .gitlab_pipelines(1, "gitlab.example.com", "group/project", 1)
        .await
        .unwrap();

    assert_eq!(pipelines.len(), 1);
    let pipeline = &pipelines[0];
    assert_eq!(pipeline.status, "success");
    assert_eq!(pipeline.name, "test-and-build");
    assert_eq!(
        pipeline.web_url,
        "https://gitlab.example.com/group/project/-/pipelines/42"
    );
    assert_eq!(pipeline.ref_name, "feature");
}

#[tokio::test]
async fn git_remote_gitlab_pipelines_returns_empty_list_when_none() {
    let tmp = TempDir::new().unwrap();
    let glab = write_fake_glab_with_pipelines(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root, Some(glab));

    let pipelines = svc
        .gitlab_pipelines(1, "gitlab.example.com", "empty/project", 1)
        .await
        .unwrap();

    assert!(pipelines.is_empty());
}

#[tokio::test]
async fn git_remote_gitlab_pipelines_falls_back_to_unknown_status() {
    let tmp = TempDir::new().unwrap();
    let bin_dir = tmp.path().join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("glab");
    let script = r#"#!/bin/sh
if [ "$1" = "api" ]; then
  printf '[{"id":7,"web_url":"https://gitlab.example.com/-/pipelines/7","ref":"feature"}]\n'
  exit 0
fi
echo "unknown glab command: $*" >&2
exit 1
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();

    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root, Some(bin));

    let pipelines = svc
        .gitlab_pipelines(1, "gitlab.example.com", "group/project", 1)
        .await
        .unwrap();

    assert_eq!(pipelines.len(), 1);
    assert_eq!(pipelines[0].status, "unknown");
    assert_eq!(pipelines[0].name, "feature");
    assert_eq!(
        pipelines[0].web_url,
        "https://gitlab.example.com/-/pipelines/7"
    );
    assert_eq!(pipelines[0].ref_name, "feature");
}

#[tokio::test]
async fn git_remote_gitlab_pipelines_sorts_by_updated_at_descending() {
    let tmp = TempDir::new().unwrap();
    let bin_dir = tmp.path().join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("glab");
    let script = r#"#!/bin/sh
if [ "$1" = "api" ]; then
  printf '[{"id":1,"status":"success","updated_at":"2026-01-02T00:00:00Z","ref":"old"},{"id":2,"status":"failed","updated_at":"2026-01-03T00:00:00Z","ref":"new"}]\n'
  exit 0
fi
echo "unknown glab command: $*" >&2
exit 1
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();

    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root, Some(bin));

    let pipelines = svc
        .gitlab_pipelines(1, "gitlab.example.com", "group/project", 1)
        .await
        .unwrap();

    assert_eq!(pipelines.len(), 2);
    assert_eq!(pipelines[0].status, "failed");
    assert_eq!(pipelines[0].ref_name, "new");
    assert_eq!(pipelines[1].status, "success");
    assert_eq!(pipelines[1].ref_name, "old");
}

#[tokio::test]
async fn git_remote_gitlab_pipelines_sorts_missing_timestamp_to_bottom() {
    let tmp = TempDir::new().unwrap();
    let bin_dir = tmp.path().join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("glab");
    let script = r#"#!/bin/sh
if [ "$1" = "api" ]; then
  printf '[{"id":1,"status":"failed","ref":"missing-timestamp"},{"id":2,"status":"success","updated_at":"2026-01-02T00:00:00Z","ref":"has-timestamp"}]\n'
  exit 0
fi
echo "unknown glab command: $*" >&2
exit 1
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();

    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root, Some(bin));

    let pipelines = svc
        .gitlab_pipelines(1, "gitlab.example.com", "group/project", 1)
        .await
        .unwrap();

    assert_eq!(pipelines.len(), 2);
    assert_eq!(pipelines[0].ref_name, "has-timestamp");
    assert_eq!(pipelines[1].ref_name, "missing-timestamp");
}

#[tokio::test]
async fn git_remote_gitlab_pipelines_rejects_invalid_json() {
    let tmp = TempDir::new().unwrap();
    let glab = write_garbage_glab(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root, Some(glab));

    let err = svc
        .gitlab_pipelines(1, "gitlab.com", "group/project", 1)
        .await
        .unwrap_err();
    assert!(matches!(err, devinorium::git::RemoteError::StatusFailed(_)));
}

fn write_fake_glab_with_cancelable_pipeline(dir: &std::path::Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("glab");
    let script = r#"#!/bin/sh
if [ "$1" = "api" ]; then
  path="$2"
  if [ "$path" = "graphql" ]; then
    if echo "$*" | grep -q "fullPath=group/readonly"; then
      printf '{"data":{"project":{"pipeline":{"cancelable":true,"userPermissions":{"cancelPipeline":false}}}}}\n'
    else
      printf '{"data":{"project":{"pipeline":{"cancelable":true,"userPermissions":{"cancelPipeline":true}}}}}\n'
    fi
    exit 0
  fi
  case "$path" in
    *"/merge_requests/1/pipelines"*)
      printf '[{"id":42,"iid":7,"status":"running","name":"test-and-build","web_url":"https://gitlab.example.com/group/project/-/pipelines/42","ref":"feature"}]\n'
      exit 0
      ;;
  esac
fi
echo "unknown glab command: $*" >&2
exit 1
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

#[tokio::test]
async fn git_remote_gitlab_pipelines_marks_cancel_permission_per_pipeline() {
    let tmp = TempDir::new().unwrap();
    let glab = write_fake_glab_with_cancelable_pipeline(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root, Some(glab));

    let pipelines = svc
        .gitlab_pipelines(1, "gitlab.example.com", "group/project", 1)
        .await
        .unwrap();
    assert_eq!(pipelines.len(), 1);
    assert_eq!(pipelines[0].iid, 7);
    assert!(pipelines[0].can_cancel);

    let pipelines = svc
        .gitlab_pipelines(1, "gitlab.example.com", "group/readonly", 1)
        .await
        .unwrap();
    assert_eq!(pipelines.len(), 1);
    assert!(!pipelines[0].can_cancel);
}

fn write_fake_glab_pipeline_cancel(dir: &std::path::Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("glab");
    let script = r#"#!/bin/sh
if [ "$1" = "api" ] && [ "$2" = "projects/group%2Fproject/pipelines/42/cancel" ]; then
  if ! echo "$*" | grep -q -- "--method POST"; then
    echo "cancel did not use POST: $*" >&2
    exit 1
  fi
  printf '{"id":42,"status":"canceling"}\n'
  exit 0
fi
echo "unknown glab command: $*" >&2
exit 1
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

#[tokio::test]
async fn git_remote_gitlab_cancel_pipeline_posts_to_cancel_endpoint() {
    let tmp = TempDir::new().unwrap();
    let glab = write_fake_glab_pipeline_cancel(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root, Some(glab));

    svc.gitlab_cancel_pipeline(1, "gitlab.example.com", "group/project", 42)
        .await
        .unwrap();

    let err = svc
        .gitlab_cancel_pipeline(1, "gitlab.example.com", "group/project", 0)
        .await
        .unwrap_err();
    assert!(matches!(err, devinorium::git::RemoteError::StatusFailed(_)));
}

fn write_fake_gh_pipeline_cancel(dir: &std::path::Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("gh");
    let script = r#"#!/bin/sh
if [ "$1" = "api" ] && [ "$2" = "repos/o/r/actions/runs/42/cancel" ]; then
  if ! echo "$*" | grep -q -- "--method POST"; then
    echo "cancel did not use POST: $*" >&2
    exit 1
  fi
  exit 0
fi
echo "unknown gh command: $*" >&2
exit 1
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

#[tokio::test]
async fn git_remote_github_cancel_pipeline_posts_to_cancel_endpoint() {
    let tmp = TempDir::new().unwrap();
    let gh = write_fake_gh_pipeline_cancel(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_bins(config_root, None, Some(gh));

    svc.github_cancel_pipeline(1, "github.com", "o/r", 42)
        .await
        .unwrap();

    let err = svc
        .github_cancel_pipeline(1, "github.com", "o/r", 0)
        .await
        .unwrap_err();
    assert!(matches!(err, devinorium::git::RemoteError::StatusFailed(_)));
}

fn write_fake_gh_with_cancelable_workflow(dir: &std::path::Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("gh");
    let script = r#"#!/bin/sh
if [ "$1" = "api" ]; then
  path="$2"
  case "$path" in
    "repos/o/r")
      printf '{"permissions":{"admin":false,"maintain":false,"push":true,"triage":true,"pull":true}}\n'
      exit 0
      ;;
    "repos/o/r/pulls/1")
      printf '{"number":1,"head":{"sha":"deadbeef"}}\n'
      exit 0
      ;;
    "repos/o/r/actions/runs?head_sha=deadbeef&per_page=30")
      printf '{"workflow_runs":[{"id":42,"status":"in_progress","conclusion":null,"name":"CI","html_url":"https://github.com/o/r/actions/runs/42","head_branch":"feature","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-02T00:00:00Z"}]}\n'
      exit 0
      ;;
  esac
fi
echo "unknown gh command: $*" >&2
exit 1
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

#[tokio::test]
async fn git_remote_github_pipelines_marks_active_runs_cancelable_with_write_access() {
    let tmp = TempDir::new().unwrap();
    let gh = write_fake_gh_with_cancelable_workflow(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_bins(config_root, None, Some(gh));

    let pipelines = svc
        .github_pipelines(1, "github.com", "o/r", 1)
        .await
        .unwrap();
    assert_eq!(pipelines.len(), 1);
    assert_eq!(pipelines[0].status, "running");
    assert!(pipelines[0].can_cancel);
}

#[tokio::test]
async fn git_remote_gitlab_job_log_returns_job_and_trace() {
    let tmp = TempDir::new().unwrap();
    let glab = write_fake_glab_with_job_logs(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root, Some(glab));

    let log = svc
        .gitlab_job_log(1, "gitlab.example.com", "group/project", 101)
        .await
        .unwrap();

    assert_eq!(log.job.id, 101);
    assert_eq!(log.job.name, "cargo test");
    assert_eq!(log.job.status, "running");
    assert_eq!(log.trace, "line one\nline two\n");
}

#[tokio::test]
async fn git_remote_gitlab_job_trace_treats_missing_trace_as_empty() {
    let tmp = TempDir::new().unwrap();
    let glab = write_fake_glab_with_missing_job_trace(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root, Some(glab));

    let log = svc
        .gitlab_job_log(1, "gitlab.example.com", "group/project", 101)
        .await
        .unwrap();

    assert_eq!(log.job.id, 101);
    assert!(log.trace.is_empty());
}

#[tokio::test]
async fn git_remote_gitlab_job_log_rejects_invalid_job_id() {
    let tmp = TempDir::new().unwrap();
    let glab = write_fake_glab_with_job_logs(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root, Some(glab));

    let err = svc
        .gitlab_job_log(1, "gitlab.example.com", "group/project", 0)
        .await
        .unwrap_err();
    assert!(matches!(err, devinorium::git::RemoteError::StatusFailed(_)));
}

/// Fake `glab` that succeeds for a single job but returns 500 for the trace.
fn write_fake_glab_with_trace_error(dir: &std::path::Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("glab");
    let script = r#"#!/bin/sh
if [ "$1" = "api" ]; then
  path="$2"
  case "$path" in
    *"/trace")
      echo '500 Internal Server Error' >&2
      exit 1
      ;;
    *"/jobs/"*)
      printf '{"id":101,"name":"cargo test","status":"running","stage":"test","web_url":"https://gitlab.example.com/-/jobs/101","started_at":"2026-01-01T00:00:00Z","finished_at":"","duration":0}\n'
      exit 0
      ;;
  esac
fi
echo "unknown glab command: $*" >&2
exit 1
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

#[tokio::test]
async fn git_remote_gitlab_job_trace_surfaces_non_404_errors() {
    let tmp = TempDir::new().unwrap();
    let glab = write_fake_glab_with_trace_error(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root, Some(glab));

    let err = svc
        .gitlab_job_log(1, "gitlab.example.com", "group/project", 101)
        .await
        .unwrap_err();
    assert!(matches!(err, devinorium::git::RemoteError::StatusFailed(_)));
    assert!(err.to_string().contains("500"));
}

/// Fake `glab` for the merge action polling path. The first `PUT .../merge`
/// call sleeps longer than the test timeout so the service falls back to
/// polling; the next GET returns the MR state as `merged`.
fn write_polling_glab(dir: &std::path::Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("glab");
    let script = r#"#!/bin/sh
path="$2"
case "$path" in
  */merge)
    sleep 2
    echo 'would have merged'
    exit 0
    ;;
esac
if [ ! -f "$XDG_CONFIG_HOME/mr_poll" ]; then
  echo 0 > "$XDG_CONFIG_HOME/mr_poll"
fi
count=$(cat "$XDG_CONFIG_HOME/mr_poll")
if [ "$count" -lt 2 ]; then
  echo "$((count + 1))" > "$XDG_CONFIG_HOME/mr_poll"
  printf '{"iid":7,"state":"opened","source_branch":"feature","target_branch":"main"}\n'
else
  printf '{"iid":7,"state":"merged","source_branch":"feature","target_branch":"main"}\n'
fi
exit 0
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

#[tokio::test]
async fn git_remote_merge_request_merge_polls_until_merged() {
    let tmp = TempDir::new().unwrap();
    let glab = write_polling_glab(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin_and_timeouts(
        config_root,
        Some(glab),
        Duration::from_millis(50),
        Duration::from_millis(100),
    );

    let value = svc
        .gitlab_merge_request_action(
            1,
            "gitlab.example.com",
            "group/project",
            7,
            MergeRequestAction::Merge,
        )
        .await
        .unwrap();

    assert_eq!(value["state"], "merged");
    assert_eq!(value["iid"], 7);
}

/// Fake `glab` that echoes the full `api` invocation back as JSON so tests can
/// assert on the method, path and fields it was called with.
fn write_echoing_glab(dir: &std::path::Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("glab");
    let script = r#"#!/bin/sh
if [ "$1" = "api" ]; then
  printf '{"args":"%s"}\n' "$*"
  exit 0
fi
echo "unknown glab command: $*" >&2
exit 1
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

async fn merge_request_action_args(action: MergeRequestAction) -> String {
    let tmp = TempDir::new().unwrap();
    let glab = write_echoing_glab(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root, Some(glab));

    let value = svc
        .gitlab_merge_request_action(1, "gitlab.example.com", "group/project", 7, action)
        .await
        .unwrap();
    value["args"].as_str().unwrap().to_string()
}

async fn issue_action_args(action: IssueAction) -> String {
    let tmp = TempDir::new().unwrap();
    let glab = write_echoing_glab(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root, Some(glab));

    let value = svc
        .gitlab_issue_action(1, "gitlab.example.com", "group/project", 7, action)
        .await
        .unwrap();
    value["args"].as_str().unwrap().to_string()
}

#[tokio::test]
async fn git_remote_issue_close_sends_state_event() {
    let args = issue_action_args(IssueAction::Close).await;
    assert!(args.contains("projects/group%2Fproject/issues/7"));
    assert!(args.contains("--method PUT"));
    assert!(args.contains("--field state_event=close"));
    assert!(args.contains("--hostname gitlab.example.com"));
}

#[tokio::test]
async fn git_remote_issue_reopen_sends_state_event() {
    let args = issue_action_args(IssueAction::Reopen).await;
    assert!(args.contains("--field state_event=reopen"));
}

fn write_echoing_gh(dir: &Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("gh");
    let script = r#"#!/bin/sh
if [ "$1" = "api" ]; then
  printf '{"args":"%s"}
' "$*"
  exit 0
fi
echo "unknown gh command: $*" >&2
exit 1
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

#[tokio::test]
async fn git_remote_github_issue_close_patches_closed_state() {
    let tmp = TempDir::new().unwrap();
    let gh = write_echoing_gh(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_bins(config_root, None, Some(gh));

    let value = svc
        .github_issue_action(1, "corp.ghe.com", "owner/repo", 7, IssueAction::Close)
        .await
        .unwrap();
    let args = value["args"].as_str().unwrap();
    assert!(args.contains("repos/owner/repo/issues/7"));
    assert!(args.contains("--method PATCH"));
    assert!(args.contains("--field state=closed"));
    assert!(args.contains("--hostname corp.ghe.com"));
}

#[tokio::test]
async fn git_remote_github_issue_reopen_patches_open_state() {
    let tmp = TempDir::new().unwrap();
    let gh = write_echoing_gh(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_bins(config_root, None, Some(gh));

    let value = svc
        .github_issue_action(1, "", "owner/repo", 7, IssueAction::Reopen)
        .await
        .unwrap();
    let args = value["args"].as_str().unwrap();
    assert!(args.contains("--field state=open"));
    assert!(args.contains("--hostname github.com"));
}

#[tokio::test]
async fn git_remote_merge_request_close_sends_state_event() {
    let args = merge_request_action_args(MergeRequestAction::Close).await;
    assert!(args.contains("projects/group%2Fproject/merge_requests/7"));
    assert!(!args.contains("merge_requests/7/merge"));
    assert!(args.contains("--method PUT"));
    assert!(args.contains("--field state_event=close"));
    assert!(args.contains("--hostname gitlab.example.com"));
}

#[tokio::test]
async fn git_remote_merge_request_reopen_sends_state_event() {
    let args = merge_request_action_args(MergeRequestAction::Reopen).await;
    assert!(args.contains("--field state_event=reopen"));
}

#[tokio::test]
async fn git_remote_merge_request_merge_calls_merge_endpoint() {
    let args = merge_request_action_args(MergeRequestAction::Merge).await;
    assert!(args.contains("projects/group%2Fproject/merge_requests/7/merge"));
    assert!(args.contains("--method PUT"));
    assert!(!args.contains("--field"));
}

#[tokio::test]
async fn git_remote_merge_request_merge_when_pipeline_succeeds_sets_field() {
    let args = merge_request_action_args(MergeRequestAction::MergeWhenPipelineSucceeds).await;
    assert!(args.contains("projects/group%2Fproject/merge_requests/7/merge"));
    assert!(args.contains("--field merge_when_pipeline_succeeds=true"));
}

/// Fake `glab` that returns a successful cancel response and logs every
/// `api` invocation to `glab.log` in the temp directory.
fn write_cancelling_glab(dir: &std::path::Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("glab");
    let log_file = dir.join("glab.log");
    let script = format!(
        r#"#!/bin/sh
log_file="{}"
if [ "$1" = "api" ]; then
  echo "$*" >> "$log_file"
  case "$2" in
    *"cancel_merge_when_pipeline_succeeds"*)
      printf '{{"status":"success"}}\n'
      exit 0
      ;;
  esac
fi
echo "unknown glab command: $*" >&2
exit 1
"#,
        log_file.display()
    );
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

#[tokio::test]
async fn git_remote_merge_request_cancel_auto_merge_posts_to_cancel_endpoint() {
    let tmp = TempDir::new().unwrap();
    let glab = write_cancelling_glab(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root, Some(glab));

    let value = svc
        .gitlab_merge_request_action(
            1,
            "gitlab.example.com",
            "group/project",
            7,
            MergeRequestAction::CancelAutoMerge,
        )
        .await
        .unwrap();

    assert_eq!(value["status"], "success");

    let log = std::fs::read_to_string(tmp.path().join("glab.log")).unwrap();
    let first = log.lines().next().unwrap();
    assert!(first
        .contains("projects/group%2Fproject/merge_requests/7/cancel_merge_when_pipeline_succeeds"));
    assert!(first.contains("--method POST"));
    assert!(first.contains("--hostname gitlab.example.com"));
}

#[tokio::test]
async fn git_remote_merge_request_action_rejects_invalid_json() {
    let tmp = TempDir::new().unwrap();
    let glab = write_garbage_glab(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root, Some(glab));

    let err = svc
        .gitlab_merge_request_action(
            1,
            "gitlab.com",
            "group/project",
            1,
            MergeRequestAction::Merge,
        )
        .await
        .unwrap_err();
    assert!(matches!(err, devinorium::git::RemoteError::StatusFailed(_)));
}

#[tokio::test]
async fn git_remote_merge_request_action_reports_glab_failure() {
    let tmp = TempDir::new().unwrap();
    let bin_dir = tmp.path().join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("glab");
    std::fs::write(
        &bin,
        "#!/bin/sh\necho '405 Method Not Allowed' >&2\nexit 1\n",
    )
    .unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();

    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root, Some(bin));

    let err = svc
        .gitlab_merge_request_action(
            1,
            "gitlab.com",
            "group/project",
            1,
            MergeRequestAction::Close,
        )
        .await
        .unwrap_err();
    assert!(format!("{err}").contains("405"));
}

#[tokio::test]
async fn git_remote_gitlab_status_fails_on_unparseable_output() {
    let tmp = TempDir::new().unwrap();
    let glab = write_garbage_glab(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root, Some(glab));

    let err = svc.gitlab_status(1).await.unwrap_err();
    assert!(matches!(err, devinorium::git::RemoteError::StatusFailed(_)));
}

#[test]
fn parse_git_remote_url_handles_scp_style() {
    let r = devinorium::git::parse_git_remote_url("git@gitlab.com:group/project.git").unwrap();
    assert_eq!(r.hostname, "gitlab.com");
    assert_eq!(r.project_path, "group/project");

    let r =
        devinorium::git::parse_git_remote_url("git@gitlab.example.com:group/subgroup/project.git")
            .unwrap();
    assert_eq!(r.hostname, "gitlab.example.com");
    assert_eq!(r.project_path, "group/subgroup/project");
}

#[test]
fn parse_git_remote_url_handles_https() {
    let r = devinorium::git::parse_git_remote_url("https://gitlab.com/group/project.git").unwrap();
    assert_eq!(r.hostname, "gitlab.com");
    assert_eq!(r.project_path, "group/project");

    let r = devinorium::git::parse_git_remote_url(
        "https://user:token@gitlab.example.com/group/subgroup/project.git",
    )
    .unwrap();
    assert_eq!(r.hostname, "gitlab.example.com");
    assert_eq!(r.project_path, "group/subgroup/project");
}

#[test]
fn parse_git_remote_url_handles_ssh_scheme_with_port() {
    let r =
        devinorium::git::parse_git_remote_url("ssh://git@gitlab.com:22/group/project.git").unwrap();
    assert_eq!(r.hostname, "gitlab.com");
    assert_eq!(r.project_path, "group/project");
}

#[test]
fn parse_git_remote_url_strips_trailing_dot_git_and_slash() {
    let r = devinorium::git::parse_git_remote_url("https://gitlab.com/group/project/").unwrap();
    assert_eq!(r.project_path, "group/project");
}

#[test]
fn parse_git_remote_url_rejects_garbage() {
    assert!(devinorium::git::parse_git_remote_url("").is_none());
    assert!(devinorium::git::parse_git_remote_url("not a url").is_none());
    assert!(devinorium::git::parse_git_remote_url("https://gitlab.com/").is_none());
    // Non-gitlab hostnames still parse; the caller decides whether the host
    // is acceptable. But a path with traversal is rejected.
    assert!(devinorium::git::parse_git_remote_url("https://gitlab.com/../project").is_none());
}

#[tokio::test]
async fn remote_url_returns_origin_fetch_url() {
    let tmp = make_repo();
    git_cli(
        &[
            "remote",
            "add",
            "origin",
            "git@gitlab.com:group/project.git",
        ],
        tmp.path(),
    );

    let svc = GitService::new();
    let url = svc.remote_url(tmp.path()).await.unwrap();
    assert_eq!(url, "git@gitlab.com:group/project.git");
}

#[tokio::test]
async fn remote_url_errors_when_no_remote_configured() {
    let tmp = make_repo();
    let svc = GitService::new();
    let err = svc.remote_url(tmp.path()).await.unwrap_err();
    assert!(matches!(err, devinorium::git::GitError::Other(_)));
}

#[tokio::test]
async fn remote_url_errors_when_not_a_repo() {
    let tmp = TempDir::new().unwrap();
    let svc = GitService::new();
    let err = svc.remote_url(tmp.path()).await.unwrap_err();
    assert!(matches!(err, devinorium::git::GitError::NotRepo));
}

fn write_fake_glab_with_merge_requests(dir: &std::path::Path) -> std::path::PathBuf {
    let bin_dir = dir.join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let bin = bin_dir.join("glab");
    let script = r#"#!/bin/sh
set -e
if [ "$1" = "api" ]; then
  path="$2"
  case "$path" in
    *"merge_requests?source_branch=feature%2Fbranch"*"state=opened"*)
      printf '[{"iid":12,"title":"Add feature","state":"opened","source_branch":"feature/branch","target_branch":"main","web_url":"https://gitlab.example.com/group/project/-/merge_requests/12","draft":false}]\n'
      exit 0
      ;;
    *"merge_requests?source_branch=empty"*"state=opened"*)
      printf '[]\n'
      exit 0
      ;;
  esac
  printf '{"host":"%s","path":"%s"}\n' "$3" "$path"
  exit 0
fi
echo "unknown glab command: $*" >&2
exit 1
"#;
    std::fs::write(&bin, script).unwrap();
    let mut perms = std::fs::metadata(&bin).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&bin, perms).unwrap();
    bin
}

#[tokio::test]
async fn gitlab_merge_request_for_branch_returns_match() {
    let tmp = TempDir::new().unwrap();
    let glab = write_fake_glab_with_merge_requests(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root, Some(glab));

    let mr = svc
        .gitlab_merge_request_for_branch(1, "gitlab.example.com", "group/project", "feature/branch")
        .await
        .unwrap()
        .unwrap();
    assert_eq!(mr.iid, 12);
    assert_eq!(mr.title, "Add feature");
    assert_eq!(mr.source_branch, "feature/branch");
    assert_eq!(mr.target_branch, "main");
    assert_eq!(
        mr.web_url,
        "https://gitlab.example.com/group/project/-/merge_requests/12"
    );
    assert!(!mr.draft);
}

#[tokio::test]
async fn gitlab_merge_request_for_branch_returns_none_when_no_match() {
    let tmp = TempDir::new().unwrap();
    let glab = write_fake_glab_with_merge_requests(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root, Some(glab));

    let mr = svc
        .gitlab_merge_request_for_branch(1, "gitlab.example.com", "group/project", "empty")
        .await
        .unwrap();
    assert!(mr.is_none());
}

#[tokio::test]
async fn gitlab_merge_request_for_branch_rejects_empty_inputs() {
    let tmp = TempDir::new().unwrap();
    let glab = write_fake_glab_with_merge_requests(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_glab_bin(config_root, Some(glab));

    let err = svc
        .gitlab_merge_request_for_branch(1, "gitlab.example.com", "", "feature")
        .await
        .unwrap_err();
    assert!(matches!(err, devinorium::git::RemoteError::StatusFailed(_)));

    let err = svc
        .gitlab_merge_request_for_branch(1, "gitlab.example.com", "group/project", "")
        .await
        .unwrap_err();
    assert!(matches!(err, devinorium::git::RemoteError::StatusFailed(_)));
}

fn status_porcelain(cwd: &Path) -> String {
    let out = Command::new("git")
        .args(["status", "--porcelain=1"])
        .current_dir(cwd)
        .output()
        .expect("git status failed");
    String::from_utf8_lossy(&out.stdout).to_string()
}

#[tokio::test]
async fn changes_lists_staged_unstaged_and_untracked() {
    let tmp = make_repo();
    let svc = GitService::new();

    // Staged modification, unstaged modification, and an untracked file.
    std::fs::write(tmp.path().join("file.txt"), "changed").unwrap();
    git_cli(&["add", "file.txt"], tmp.path());
    std::fs::write(tmp.path().join("staged.txt"), "s").unwrap();
    git_cli(&["add", "staged.txt"], tmp.path());
    std::fs::write(tmp.path().join("untracked.txt"), "u").unwrap();

    let list = svc.changes(tmp.path(), false).await.unwrap();
    assert!(!list.branch.is_empty());
    assert_eq!(list.staged.len(), 2);
    assert!(list.staged.iter().any(|e| e.path == "file.txt"));
    assert!(list.staged.iter().any(|e| e.path == "staged.txt"));
    assert_eq!(list.unstaged.len(), 1);
    assert_eq!(list.unstaged[0].path, "untracked.txt");
    assert_eq!(list.unstaged[0].status, "untracked");
}

#[tokio::test]
async fn changes_reports_file_in_both_lists_when_partially_staged() {
    let tmp = make_repo();
    let svc = GitService::new();

    std::fs::write(tmp.path().join("file.txt"), "one").unwrap();
    git_cli(&["add", "file.txt"], tmp.path());
    std::fs::write(tmp.path().join("file.txt"), "two").unwrap();

    let list = svc.changes(tmp.path(), false).await.unwrap();
    assert_eq!(list.staged.len(), 1);
    assert_eq!(list.unstaged.len(), 1);
    assert_eq!(list.staged[0].path, "file.txt");
    assert_eq!(list.unstaged[0].path, "file.txt");
}

#[tokio::test]
async fn stage_and_unstage_specific_paths() {
    let tmp = make_repo();
    let svc = GitService::new();

    std::fs::write(tmp.path().join("a.txt"), "a").unwrap();
    std::fs::write(tmp.path().join("b.txt"), "b").unwrap();

    svc.stage(tmp.path(), &["a.txt".to_string()], false)
        .await
        .unwrap();
    let out = status_porcelain(tmp.path());
    assert!(out.contains("A  a.txt"), "{out}");
    assert!(out.contains("?? b.txt"), "{out}");

    svc.unstage(tmp.path(), &["a.txt".to_string()], false)
        .await
        .unwrap();
    let out = status_porcelain(tmp.path());
    assert!(out.contains("?? a.txt"), "{out}");
}

#[tokio::test]
async fn stage_all_and_unstage_all() {
    let tmp = make_repo();
    let svc = GitService::new();

    std::fs::write(tmp.path().join("a.txt"), "a").unwrap();
    std::fs::write(tmp.path().join("file.txt"), "modified").unwrap();

    svc.stage(tmp.path(), &[], true).await.unwrap();
    let list = svc.changes(tmp.path(), true).await.unwrap();
    assert_eq!(list.staged.len(), 2);
    assert!(list.unstaged.is_empty());

    svc.unstage(tmp.path(), &[], true).await.unwrap();
    let list = svc.changes(tmp.path(), true).await.unwrap();
    assert!(list.staged.is_empty());
    assert_eq!(list.unstaged.len(), 2);
}

#[tokio::test]
async fn unstage_works_on_unborn_head() {
    let tmp = TempDir::new().unwrap();
    git_cli(&["init"], tmp.path());
    std::fs::write(tmp.path().join("new.txt"), "n").unwrap();
    git_cli(&["add", "new.txt"], tmp.path());

    let svc = GitService::new();
    svc.unstage(tmp.path(), &["new.txt".to_string()], false)
        .await
        .unwrap();
    let out = status_porcelain(tmp.path());
    assert!(out.contains("?? new.txt"), "{out}");

    // Unstage-all on an unborn HEAD must not fail either.
    git_cli(&["add", "new.txt"], tmp.path());
    svc.unstage(tmp.path(), &[], true).await.unwrap();
    let out = status_porcelain(tmp.path());
    assert!(out.contains("?? new.txt"), "{out}");
}

#[tokio::test]
async fn status_works_on_unborn_head() {
    let tmp = TempDir::new().unwrap();
    git_cli(&["init"], tmp.path());
    std::fs::write(tmp.path().join("new.txt"), "n").unwrap();
    git_cli(&["add", "new.txt"], tmp.path());

    let svc = GitService::new();
    let out = svc.status(tmp.path(), true).await.unwrap();
    assert_eq!(out["insertions"], 1);
    assert_eq!(out["changed_files"], 1);
}

#[tokio::test]
async fn checkout_does_not_clobber_path_colliding_unstaged_changes() {
    let tmp = make_repo();
    let svc = GitService::new();

    // `git checkout file.txt` would restore the tracked path and erase the
    // unstaged edit; the ref operand must never be read as a pathspec.
    std::fs::write(tmp.path().join("file.txt"), "dirty").unwrap();

    let err = svc
        .checkout(tmp.path(), "file.txt", false)
        .await
        .unwrap_err();
    assert!(matches!(err, devinorium::git::GitError::Other(_)));
    assert_eq!(
        std::fs::read_to_string(tmp.path().join("file.txt")).unwrap(),
        "dirty"
    );
}

#[tokio::test]
async fn checkout_track_switches_to_remote_branch() {
    let remote = TempDir::new().unwrap();
    git_cli(&["init", "--bare"], remote.path());
    let remote_url = remote.path().to_str().unwrap();
    let tmp = make_repo();
    git_cli(&["branch", "-M", "main"], tmp.path());
    git_cli(&["remote", "add", "origin", remote_url], tmp.path());
    git_cli(&["push", "-u", "origin", "main"], tmp.path());

    // A remote-only branch pushed from a second clone.
    let other = TempDir::new().unwrap();
    git_cli(&["clone", remote_url, "."], other.path());
    git_cli(&["config", "user.email", "test@example.com"], other.path());
    git_cli(&["config", "user.name", "Test"], other.path());
    git_cli(&["checkout", "-b", "feature"], other.path());
    std::fs::write(other.path().join("f.txt"), "f").unwrap();
    git_cli(&["add", "f.txt"], other.path());
    git_cli(&["commit", "-m", "f"], other.path());
    git_cli(&["push", "origin", "feature"], other.path());
    git_cli(&["fetch", "origin"], tmp.path());

    let svc = GitService::new();
    svc.checkout(tmp.path(), "origin/feature", true)
        .await
        .unwrap();
    let status = svc.repo_status(tmp.path(), true).await.unwrap();
    assert_eq!(status.branch, "feature");
    assert!(tmp.path().join("f.txt").exists());
}

#[tokio::test]
async fn commit_creates_commit_and_returns_sha() {
    let tmp = make_repo();
    let svc = GitService::new();

    std::fs::write(tmp.path().join("file.txt"), "v2").unwrap();
    svc.stage(tmp.path(), &["file.txt".to_string()], false)
        .await
        .unwrap();
    let result = svc.commit(tmp.path(), "update file", false).await.unwrap();
    assert_eq!(result.subject, "update file");
    assert_eq!(result.sha.len(), 40);

    let list = svc.changes(tmp.path(), true).await.unwrap();
    assert!(list.staged.is_empty());
    assert!(list.unstaged.is_empty());
}

#[tokio::test]
async fn commit_all_stages_everything_first() {
    let tmp = make_repo();
    let svc = GitService::new();

    std::fs::write(tmp.path().join("file.txt"), "v2").unwrap();
    std::fs::write(tmp.path().join("new.txt"), "n").unwrap();

    let result = svc.commit(tmp.path(), "wip", true).await.unwrap();
    assert_eq!(result.subject, "wip");

    let out = status_porcelain(tmp.path());
    assert!(out.trim().is_empty(), "{out}");
}

#[tokio::test]
async fn commit_rejects_empty_message_and_empty_tree() {
    let tmp = make_repo();
    let svc = GitService::new();

    let err = svc.commit(tmp.path(), "   ", false).await.unwrap_err();
    assert!(matches!(err, devinorium::git::GitError::Other(_)));

    // Nothing staged: git commit must fail rather than create an empty commit.
    let err = svc.commit(tmp.path(), "nope", false).await.unwrap_err();
    assert!(matches!(err, devinorium::git::GitError::Other(_)));
}

#[tokio::test]
async fn changes_in_worktree_are_scoped_to_it() {
    let tmp = make_repo();
    let svc = GitService::new();
    let wt = svc
        .create_worktree(tmp.path(), "wt1", "HEAD", true)
        .await
        .unwrap();

    // A change inside the worktree shows up only for that path.
    std::fs::write(wt.path.join("wt-only.txt"), "w").unwrap();
    let wt_list = svc.changes(&wt.path, true).await.unwrap();
    assert_eq!(wt_list.unstaged.len(), 1);
    assert_eq!(wt_list.unstaged[0].path, "wt-only.txt");

    let main_list = svc.changes(tmp.path(), true).await.unwrap();
    assert!(main_list.unstaged.is_empty());
    assert!(main_list.staged.is_empty());

    // The worktree branch is reported, not the main checkout's.
    assert_ne!(wt_list.branch, main_list.branch);
}

#[tokio::test]
async fn commit_inside_worktree() {
    let tmp = make_repo();
    let svc = GitService::new();
    let wt = svc
        .create_worktree(tmp.path(), "wt2", "HEAD", true)
        .await
        .unwrap();

    std::fs::write(wt.path.join("wt.txt"), "w").unwrap();
    let result = svc
        .commit(&wt.path, "work in worktree", true)
        .await
        .unwrap();
    assert_eq!(result.subject, "work in worktree");

    // The commit lands on the worktree branch, not on main.
    let head = Command::new("git")
        .args(["rev-list", "--max-parents=0", "HEAD"])
        .current_dir(tmp.path())
        .output()
        .unwrap();
    let root_sha = String::from_utf8_lossy(&head.stdout).trim().to_string();
    let main_log = Command::new("git")
        .args(["log", "--format=%s"])
        .current_dir(tmp.path())
        .output()
        .unwrap();
    assert_eq!(String::from_utf8_lossy(&main_log.stdout).trim(), "initial");
    assert_ne!(result.sha, root_sha);
}

#[tokio::test]
async fn stage_all_skips_nested_worktrees() {
    let tmp = make_repo();
    let svc = GitService::new();
    // create_worktree places the worktree inside the repo at <repo>/<name>.
    let wt = svc
        .create_worktree(tmp.path(), "nested-wt", "HEAD", true)
        .await
        .unwrap();
    assert!(wt.path.join(".git").exists());

    std::fs::write(tmp.path().join("real.txt"), "r").unwrap();

    // The nested worktree is hidden from the change list.
    let list = svc.changes(tmp.path(), true).await.unwrap();
    assert_eq!(list.unstaged.len(), 1);
    assert_eq!(list.unstaged[0].path, "real.txt");

    // stage -A must not record a gitlink for it.
    svc.stage(tmp.path(), &[], true).await.unwrap();
    let staged = status_porcelain(tmp.path());
    assert!(staged.contains("A  real.txt"), "{staged}");
    assert!(staged.contains("?? nested-wt/"), "{staged}");
    assert!(!staged.contains("A  nested-wt"), "{staged}");
}

#[tokio::test]
async fn stage_paths_work_when_project_is_repo_subdir() {
    // Repo at tmp/, "project" pointing at tmp/sub: porcelain paths are
    // repo-relative so staging must run from the toplevel.
    let tmp = make_repo();
    let sub = tmp.path().join("sub");
    std::fs::create_dir(&sub).unwrap();
    std::fs::write(tmp.path().join("root.txt"), "r").unwrap();
    std::fs::write(sub.join("inner.txt"), "i").unwrap();

    let svc = GitService::new();
    svc.stage(&sub, &["root.txt".to_string()], false)
        .await
        .unwrap();
    svc.stage(&sub, &["sub/inner.txt".to_string()], false)
        .await
        .unwrap();
    let out = status_porcelain(tmp.path());
    assert!(out.contains("A  root.txt"), "{out}");
    assert!(out.contains("A  sub/inner.txt"), "{out}");

    svc.unstage(&sub, &["sub/inner.txt".to_string()], false)
        .await
        .unwrap();
    let out = status_porcelain(tmp.path());
    assert!(out.contains("A  root.txt"), "{out}");
    // porcelain v1 collapses untracked dirs: inner.txt shows as "?? sub/".
    assert!(out.contains("?? sub/"), "{out}");
    assert!(!out.contains("A  sub/inner.txt"), "{out}");
}

#[tokio::test]
async fn stage_treats_glob_like_filenames_literally() {
    let tmp = make_repo();
    // A filename that is valid pathspec magic must not expand.
    std::fs::write(tmp.path().join(":(exclude)root.txt"), "x").unwrap();
    std::fs::write(tmp.path().join("root.txt"), "x").unwrap();

    let svc = GitService::new();
    svc.stage(tmp.path(), &[":(exclude)root.txt".to_string()], false)
        .await
        .unwrap();
    let out = status_porcelain(tmp.path());
    assert!(out.contains("A  :(exclude)root.txt"), "{out}");
    // The magic name must not have staged anything else.
    assert!(out.contains("?? root.txt"), "{out}");
}

#[tokio::test]
async fn stage_rejects_paths_outside_the_repo() {
    let tmp = make_repo();
    std::fs::write(tmp.path().join("in.txt"), "x").unwrap();
    let svc = GitService::new();
    let err = svc
        .stage(tmp.path(), &["../outside.txt".to_string()], false)
        .await
        .unwrap_err();
    assert!(
        matches!(err, devinorium::git::GitError::Other(_)),
        "{err:?}"
    );
}

#[tokio::test]
async fn stage_all_skips_repo_nested_in_untracked_dir() {
    let tmp = make_repo();
    // vendor/ is untracked; vendor/repo/ is a clone inside it.
    let nested = tmp.path().join("vendor/repo");
    std::fs::create_dir_all(&nested).unwrap();
    git_cli(&["init", "-q"], &nested);
    std::fs::write(tmp.path().join("real.txt"), "r").unwrap();

    let svc = GitService::new();
    svc.stage(tmp.path(), &[], true).await.unwrap();
    let out = status_porcelain(tmp.path());
    assert!(out.contains("A  real.txt"), "{out}");
    // vendor/repo must stay untracked, not staged as a gitlink.
    assert!(!out.contains("A  vendor"), "{out}");
    assert!(out.contains("?? vendor/"), "{out}");
}

#[tokio::test]
async fn git_remote_github_login_and_logout() {
    let tmp = TempDir::new().unwrap();
    let gh = write_fake_gh(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_bins(config_root.clone(), None, Some(gh));

    write_gh_token_file(&config_root, 1);

    let status = svc.login_github(1, None).await.unwrap();
    assert!(status.authed);
    assert_eq!(status.account.as_deref(), Some("testuser"));
    assert_eq!(status.host, "github.com");

    svc.logout_github(1, None).await.unwrap();
    let status = svc.github_status(1).await.unwrap();
    assert!(!status.authed);
}

#[tokio::test]
async fn git_remote_github_login_fails_without_auth() {
    let tmp = TempDir::new().unwrap();
    let gh = write_fake_gh(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_bins(config_root, None, Some(gh));

    let err = svc.login_github(1, None).await.unwrap_err();
    assert!(matches!(err, devinorium::git::RemoteError::LoginFailed(_)));
}

#[tokio::test]
async fn git_remote_github_status_uninstalled() {
    let tmp = TempDir::new().unwrap();
    let svc = GitRemoteService::with_bins(tmp.path(), None, None);
    let err = svc.github_status(1).await.unwrap_err();
    assert!(matches!(
        err,
        devinorium::git::RemoteError::GitHubNotAvailable
    ));
}

#[tokio::test]
async fn git_remote_github_token_for_host() {
    let tmp = TempDir::new().unwrap();
    let gh = write_fake_gh(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_bins(config_root.clone(), None, Some(gh));

    assert!(svc
        .github_token_for_host(1, "github.com")
        .await
        .unwrap()
        .is_none());

    write_gh_token_file(&config_root, 1);
    let token = svc
        .github_token_for_host(1, "github.com")
        .await
        .unwrap()
        .unwrap();
    assert_eq!(token, "gho-test-token");
}

#[tokio::test]
async fn git_remote_connections_reports_github_when_installed() {
    let tmp = TempDir::new().unwrap();
    let gh = write_fake_gh(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_bins(config_root.clone(), None, Some(gh));

    write_gh_token_file(&config_root, 1);
    let list = svc.connections(1).await;
    let github = list.iter().find(|c| c.id == "github").unwrap();
    assert!(github.enabled);
    assert!(github.authed);
    assert_eq!(github.account.as_deref(), Some("testuser"));
    assert!(!github.coming_soon);
}

#[tokio::test]
async fn git_remote_github_api_proxies_and_defaults_host() {
    let tmp = TempDir::new().unwrap();
    let gh = write_fake_gh(tmp.path());
    let config_root = tmp.path().join("config");
    std::fs::create_dir_all(&config_root).unwrap();
    let svc = GitRemoteService::with_bins(config_root, None, Some(gh));

    let out = svc
        .github_api(1, "", "repos/owner/repo/pulls/1")
        .await
        .unwrap();
    let v: serde_json::Value = serde_json::from_str(&out).unwrap();
    assert_eq!(v["host"], "github.com");
    assert_eq!(v["path"], "repos/owner/repo/pulls/1");

    let err = svc.github_api(1, "", "projects/foo").await.unwrap_err();
    assert!(matches!(err, devinorium::git::RemoteError::StatusFailed(_)));
}

#[tokio::test]
async fn git_remote_github_issues_filters_pull_requests() {
    let tmp = TempDir::new().unwrap();
    let bin_dir = tmp.path().join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let gh = bin_dir.join("gh");
    let script = r#"#!/bin/sh
set -e
if [ "$1" = "api" ]; then
  printf '[{"number":1,"title":"bug","state":"open","html_url":"https://github.com/o/r/issues/1","labels":[{"name":"bug"}]},{"number":2,"title":"a pr","state":"open","html_url":"https://github.com/o/r/pull/2","pull_request":{}}]\n'
  exit 0
fi
exit 1
"#;
    std::fs::write(&gh, script).unwrap();
    let mut perms = std::fs::metadata(&gh).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&gh, perms).unwrap();

    let svc = GitRemoteService::with_bins(tmp.path(), None, Some(gh));
    let issues = svc.github_issues(1, "", "o/r", 10).await.unwrap();
    assert_eq!(issues.len(), 1);
    assert_eq!(issues[0].iid, 1);
    assert_eq!(issues[0].labels, vec!["bug"]);
}

#[tokio::test]
async fn git_remote_github_pull_requests_parses_list() {
    let tmp = TempDir::new().unwrap();
    let bin_dir = tmp.path().join("bin");
    std::fs::create_dir_all(&bin_dir).unwrap();
    let gh = bin_dir.join("gh");
    let script = r#"#!/bin/sh
set -e
if [ "$1" = "api" ]; then
  case "$2" in
    *"/pulls/7/merge"*)
      printf '{"merged":true}\n'
      exit 0
      ;;
    *"/pulls/7"*)
      printf '{"number":7,"title":"pr","state":"open","head":{"ref":"f"},"base":{"ref":"main"},"html_url":"https://github.com/o/r/pull/7","node_id":"PR_1"}\n'
      exit 0
      ;;
    *"/pulls"*)
      printf '[{"number":7,"title":"pr","state":"open","head":{"ref":"f"},"base":{"ref":"main"},"html_url":"https://github.com/o/r/pull/7"}]\n'
      exit 0
      ;;
  esac
fi
exit 1
"#;
    std::fs::write(&gh, script).unwrap();
    let mut perms = std::fs::metadata(&gh).unwrap().permissions();
    perms.set_mode(0o755);
    std::fs::set_permissions(&gh, perms).unwrap();

    let svc = GitRemoteService::with_bins(tmp.path(), None, Some(gh));

    let list = svc.github_pull_requests(1, "", "o/r", 10).await.unwrap();
    assert_eq!(list.len(), 1);
    assert_eq!(list[0].iid, 7);
    assert_eq!(list[0].provider, devinorium::git::GitHost::GitHub);
    assert_eq!(list[0].web_url, "https://github.com/o/r/pull/7");

    let pr = svc
        .github_pull_request_for_branch(1, "", "o/r", "f")
        .await
        .unwrap()
        .unwrap();
    assert_eq!(pr.iid, 7);

    use devinorium::git::MergeRequestAction;
    let v = svc
        .github_pull_request_action(1, "", "o/r", 7, MergeRequestAction::Merge)
        .await
        .unwrap();
    assert_eq!(v["merged"], true);

    let v = svc
        .github_pull_request_action(1, "", "o/r", 7, MergeRequestAction::Close)
        .await
        .unwrap();
    assert_eq!(v["number"], 7);
}
