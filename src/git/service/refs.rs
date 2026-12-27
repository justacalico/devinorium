//! Ref existence, containment, and cleanliness checks used by worktree cleanup.

use std::path::Path;
use std::time::Duration;

use super::branch::is_safe_branch_name;
use super::{GitError, GitService};

fn valid_ref(name: &str) -> bool {
    is_safe_branch_name(name) || name == "HEAD"
}

impl GitService {
    /// Whether the working tree or index has any uncommitted change.
    pub async fn worktree_dirty(&self, path: &Path) -> Result<bool, GitError> {
        self.repo_status(path, true).await?;
        let out = self
            .run_with(
                path,
                &["status", "--porcelain", "--untracked-files=normal"],
                Duration::from_secs(8),
            )
            .await?;
        Ok(!out.trim().is_empty())
    }

    /// Whether `reference` resolves to a commit in this repository.
    pub async fn ref_exists(&self, path: &Path, reference: &str) -> Result<bool, GitError> {
        if !valid_ref(reference) {
            return Ok(false);
        }
        self.repo_status(path, false).await?;
        let mut cmd = self.git_cmd(path);
        cmd.args(["rev-parse", "--verify", "--quiet"])
            .arg(format!("{reference}^{{commit}}"));
        match tokio::time::timeout(Duration::from_secs(5), cmd.output()).await {
            Ok(Ok(out)) => Ok(out.status.success()),
            Ok(Err(e)) => Err(GitError::Other(e.to_string())),
            Err(_) => Err(GitError::Timeout),
        }
    }

    /// Whether every commit reachable from `branch` is already reachable
    /// from `target`.
    pub async fn branch_contained_in(
        &self,
        path: &Path,
        branch: &str,
        target: &str,
    ) -> Result<bool, GitError> {
        if !valid_ref(branch) || !valid_ref(target) {
            return Ok(false);
        }
        self.repo_status(path, false).await?;
        let mut cmd = self.git_cmd(path);
        cmd.args(["merge-base", "--is-ancestor", branch, target]);
        match tokio::time::timeout(Duration::from_secs(5), cmd.output()).await {
            Ok(Ok(out)) => Ok(out.status.success()),
            Ok(Err(e)) => Err(GitError::Other(e.to_string())),
            Err(_) => Err(GitError::Timeout),
        }
    }

    /// Whether any remote-tracking ref contains the branch tip. Without one
    /// the worktree may hold commits that exist nowhere else.
    pub async fn branch_pushed_anywhere(
        &self,
        path: &Path,
        branch: &str,
    ) -> Result<bool, GitError> {
        if !valid_ref(branch) {
            return Ok(false);
        }
        self.repo_status(path, false).await?;
        let out = self
            .run_with(
                path,
                &[
                    "for-each-ref",
                    "--format=%(refname)",
                    "--contains",
                    branch,
                    "refs/remotes/",
                ],
                Duration::from_secs(8),
            )
            .await?;
        Ok(!out.trim().is_empty())
    }

    /// The remote-tracking ref for `branch`, preferring `origin` when more
    /// than one remote carries it.
    pub async fn remote_branch_ref(
        &self,
        path: &Path,
        branch: &str,
    ) -> Result<Option<String>, GitError> {
        if !valid_ref(branch) {
            return Ok(None);
        }
        self.repo_status(path, false).await?;
        let out = self
            .run_with(
                path,
                &["for-each-ref", "--format=%(refname:short)", "refs/remotes/"],
                Duration::from_secs(5),
            )
            .await?;
        let mut refs: Vec<String> = out
            .lines()
            .map(str::trim)
            .filter(|r| {
                r.split_once('/')
                    .map(|(_, name)| name == branch)
                    .unwrap_or(false)
            })
            .map(str::to_string)
            .collect();
        refs.sort();
        refs.dedup();
        Ok(refs
            .iter()
            .find(|r| r.starts_with("origin/"))
            .cloned()
            .or_else(|| refs.into_iter().next()))
    }

    async fn default_merge_targets(&self, path: &Path, branch: &str) -> Vec<String> {
        let mut targets = Vec::new();
        if let Ok(branches) = self.branches(path, None, None, true).await {
            if let Some(default) = branches.iter().find(|b| b.is_default) {
                targets.push(default.name.clone());
                if let Some(symref) = &default.symref {
                    targets.push(symref.clone());
                }
            }
        }
        for target in ["main", "master", "origin/main", "origin/master"] {
            if !targets.iter().any(|t| t == target) {
                targets.push(target.to_string());
            }
        }
        targets.retain(|target| target != branch);
        targets
    }

    pub async fn branch_unique_committed_at(
        &self,
        path: &Path,
        branch: &str,
    ) -> Result<Option<String>, GitError> {
        if !valid_ref(branch) {
            return Ok(None);
        }
        for target in self.default_merge_targets(path, branch).await {
            if !self.ref_exists(path, &target).await.unwrap_or(false) {
                continue;
            }
            let range = format!("{target}..{branch}");
            if let Ok(out) = self
                .run_with(
                    path,
                    &["log", "-1", "--format=%cI", &range],
                    Duration::from_secs(5),
                )
                .await
            {
                let ts = out.trim();
                if !ts.is_empty() {
                    return Ok(Some(ts.to_string()));
                }
            }
        }
        Ok(None)
    }

    /// Whether the branch tip is contained in the repository's default
    /// branch. Local `main`/`master` and their origin counterparts are the
    /// fallback when origin HEAD is unavailable.
    pub async fn branch_merged(&self, path: &Path, branch: &str) -> Result<bool, GitError> {
        if !valid_ref(branch) {
            return Ok(false);
        }
        for target in self.default_merge_targets(path, branch).await {
            if self.ref_exists(path, &target).await.unwrap_or(false)
                && self.branch_contained_in(path, branch, &target).await?
            {
                return Ok(true);
            }
        }
        Ok(false)
    }
}

#[cfg(test)]
mod tests {
    use std::process::Command;

    use super::GitService;

    fn git(args: &[&str], cwd: &std::path::Path) {
        let out = Command::new("git")
            .args(args)
            .current_dir(cwd)
            .env("GIT_AUTHOR_NAME", "Test")
            .env("GIT_AUTHOR_EMAIL", "test@example.com")
            .env("GIT_COMMITTER_NAME", "Test")
            .env("GIT_COMMITTER_EMAIL", "test@example.com")
            .output()
            .unwrap();
        assert!(
            out.status.success(),
            "{}",
            String::from_utf8_lossy(&out.stderr)
        );
    }

    #[tokio::test]
    async fn cleanliness_push_and_merge_checks_follow_branch_ancestry() {
        let tmp = tempfile::tempdir().unwrap();
        git(&["init", "-b", "main"], tmp.path());
        git(&["config", "user.email", "test@example.com"], tmp.path());
        git(&["config", "user.name", "Test"], tmp.path());
        std::fs::write(tmp.path().join("f"), "one").unwrap();
        git(&["add", "f"], tmp.path());
        git(&["commit", "-m", "initial"], tmp.path());
        git(&["checkout", "-b", "devinorium/test"], tmp.path());

        let svc = GitService::new();
        assert!(!svc.worktree_dirty(tmp.path()).await.unwrap());
        std::fs::write(tmp.path().join("untracked"), "x").unwrap();
        assert!(svc.worktree_dirty(tmp.path()).await.unwrap());
        std::fs::remove_file(tmp.path().join("untracked")).unwrap();

        assert!(svc
            .branch_merged(tmp.path(), "devinorium/test")
            .await
            .unwrap());
        std::fs::write(tmp.path().join("f"), "two").unwrap();
        git(&["commit", "-am", "work"], tmp.path());
        assert!(!svc
            .branch_merged(tmp.path(), "devinorium/test")
            .await
            .unwrap());
        assert!(svc
            .branch_unique_committed_at(tmp.path(), "devinorium/test")
            .await
            .unwrap()
            .is_some());
        assert!(!svc
            .branch_pushed_anywhere(tmp.path(), "devinorium/test")
            .await
            .unwrap());

        git(&["checkout", "main"], tmp.path());
        git(&["merge", "devinorium/test"], tmp.path());
        assert!(svc
            .branch_merged(tmp.path(), "devinorium/test")
            .await
            .unwrap());
        assert!(svc
            .branch_unique_committed_at(tmp.path(), "devinorium/test")
            .await
            .unwrap()
            .is_none());
    }
}
