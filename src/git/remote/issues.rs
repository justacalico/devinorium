//! Issue listing and state actions for GitLab and GitHub.

use std::time::Duration;

use percent_encoding::{utf8_percent_encode, NON_ALPHANUMERIC};

use super::parse::validate_project_path;
use super::{GitRemoteService, RemoteError};

/// A state change that can be applied to an issue.
///
/// The closed enum keeps the write endpoint scoped instead of exposing
/// arbitrary issue mutations through the CLI proxy.
#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum IssueAction {
    Close,
    Reopen,
}

/// A lightweight issue summary, used to surface a repo's open issues in the
/// sidebar git panel without loading the full comment payload.
#[derive(Debug, Clone, serde::Serialize)]
pub struct RemoteIssueSummary {
    pub iid: i64,
    pub title: String,
    pub state: String,
    pub web_url: String,
    pub labels: Vec<String>,
}

impl GitRemoteService {
    /// Apply a state change to a GitLab issue and return the updated JSON.
    pub async fn gitlab_issue_action(
        &self,
        user_id: i64,
        hostname: &str,
        project_path: &str,
        iid: i64,
        action: IssueAction,
    ) -> Result<serde_json::Value, RemoteError> {
        validate_issue_ref(project_path, iid)?;

        let encoded_project = utf8_percent_encode(project_path, NON_ALPHANUMERIC).to_string();
        let path = format!("projects/{encoded_project}/issues/{iid}");
        let state_event = match action {
            IssueAction::Close => "close",
            IssueAction::Reopen => "reopen",
        };
        let output = self
            .gitlab_api_write(
                user_id,
                hostname,
                "PUT",
                &path,
                &[("state_event", state_event)],
                Duration::from_secs(30),
            )
            .await?;
        parse_issue_json(&output)
    }

    /// Apply a state change to a GitHub issue and return the updated JSON.
    pub async fn github_issue_action(
        &self,
        user_id: i64,
        hostname: &str,
        project_path: &str,
        number: i64,
        action: IssueAction,
    ) -> Result<serde_json::Value, RemoteError> {
        validate_issue_ref(project_path, number)?;

        let repo = Self::github_repo_path(project_path)?;
        let path = format!("{repo}/issues/{number}");
        let state = match action {
            IssueAction::Close => "closed",
            IssueAction::Reopen => "open",
        };
        let output = self
            .github_api_write(
                user_id,
                hostname,
                "PATCH",
                &path,
                &[("state", state)],
                Duration::from_secs(30),
            )
            .await?;
        parse_issue_json(&output)
    }

    /// List a project's open issues, most recently updated first.
    pub async fn gitlab_issues(
        &self,
        user_id: i64,
        hostname: &str,
        project_path: &str,
        per_page: usize,
    ) -> Result<Vec<RemoteIssueSummary>, RemoteError> {
        if project_path.is_empty() {
            return Err(RemoteError::StatusFailed("project is required".into()));
        }

        let encoded_project = utf8_percent_encode(project_path, NON_ALPHANUMERIC).to_string();
        let path = format!(
            "projects/{encoded_project}/issues\
             ?state=opened&order_by=updated_at&per_page={per_page}"
        );

        let output = self.gitlab_api(user_id, hostname, &path).await?;
        let list: Vec<serde_json::Value> = serde_json::from_str(&output).map_err(|e| {
            RemoteError::StatusFailed(format!("gitlab returned invalid issue json: {e}"))
        })?;

        Ok(list.into_iter().map(parse_issue_summary).collect())
    }

    /// List a repository's open issues, most recently updated first.
    ///
    /// GitHub's issues endpoint returns pull requests too; anything with a
    /// `pull_request` key is dropped so the panel only lists real issues.
    pub async fn github_issues(
        &self,
        user_id: i64,
        hostname: &str,
        project_path: &str,
        per_page: usize,
    ) -> Result<Vec<RemoteIssueSummary>, RemoteError> {
        validate_project_path(project_path)?;
        let repo = Self::github_repo_path(project_path)?;
        let path =
            format!("{repo}/issues?state=open&sort=updated&direction=desc&per_page={per_page}");

        let output = self.github_api(user_id, hostname, &path).await?;
        let list: Vec<serde_json::Value> = serde_json::from_str(&output).map_err(|e| {
            RemoteError::StatusFailed(format!("github returned invalid issue json: {e}"))
        })?;

        Ok(list
            .into_iter()
            .filter(|v| v.get("pull_request").is_none())
            .map(parse_github_issue_summary)
            .collect())
    }
}

fn validate_issue_ref(project_path: &str, iid: i64) -> Result<(), RemoteError> {
    if project_path.is_empty() || iid <= 0 {
        return Err(RemoteError::StatusFailed(
            "issue reference is invalid".into(),
        ));
    }
    Ok(())
}

fn parse_issue_json(output: &str) -> Result<serde_json::Value, RemoteError> {
    serde_json::from_str(output)
        .map_err(|e| RemoteError::StatusFailed(format!("git host returned invalid json: {e}")))
}

pub(super) fn parse_issue_summary(value: serde_json::Value) -> RemoteIssueSummary {
    let iid = value["iid"]
        .as_i64()
        .or_else(|| value["iid"].as_str().and_then(|s| s.parse().ok()))
        .unwrap_or(0);
    let labels = value["labels"]
        .as_array()
        .map(|labels| {
            labels
                .iter()
                .filter_map(|l| l.as_str().map(str::to_string))
                .collect()
        })
        .unwrap_or_default();
    RemoteIssueSummary {
        iid,
        title: value["title"].as_str().unwrap_or("").to_string(),
        state: value["state"].as_str().unwrap_or("").to_string(),
        web_url: value["web_url"].as_str().unwrap_or("").to_string(),
        labels,
    }
}

/// Convert a GitHub issue JSON object into the shared summary shape.
///
/// Labels arrive as objects with a `name` field, but plain strings are
/// accepted too since previews and older payloads used that form.
pub(super) fn parse_github_issue_summary(value: serde_json::Value) -> RemoteIssueSummary {
    let iid = value["number"]
        .as_i64()
        .or_else(|| value["number"].as_str().and_then(|s| s.parse().ok()))
        .unwrap_or(0);
    let labels = value["labels"]
        .as_array()
        .map(|labels| {
            labels
                .iter()
                .filter_map(|l| {
                    l.as_str()
                        .map(str::to_string)
                        .or_else(|| l["name"].as_str().map(str::to_string))
                })
                .collect()
        })
        .unwrap_or_default();
    RemoteIssueSummary {
        iid,
        title: value["title"].as_str().unwrap_or("").to_string(),
        state: value["state"].as_str().unwrap_or("").to_string(),
        web_url: value["html_url"].as_str().unwrap_or("").to_string(),
        labels,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_issue_summary_reads_all_fields() {
        let value = serde_json::json!({
            "iid": 42,
            "title": "Fix the thing",
            "state": "opened",
            "web_url": "https://gitlab.example.com/group/project/-/issues/42",
            "labels": ["bug", "backend"],
        });
        let issue = parse_issue_summary(value);
        assert_eq!(issue.iid, 42);
        assert_eq!(issue.title, "Fix the thing");
        assert_eq!(issue.state, "opened");
        assert_eq!(
            issue.web_url,
            "https://gitlab.example.com/group/project/-/issues/42"
        );
        assert_eq!(issue.labels, vec!["bug", "backend"]);
    }

    #[test]
    fn parse_issue_summary_tolerates_missing_labels_and_string_iid() {
        let value = serde_json::json!({
            "iid": "7",
            "title": "Sparse",
            "state": "opened",
        });
        let issue = parse_issue_summary(value);
        assert_eq!(issue.iid, 7);
        assert!(issue.labels.is_empty());
        assert_eq!(issue.web_url, "");
    }

    #[test]
    fn parse_github_issue_summary_reads_all_fields() {
        let value = serde_json::json!({
            "number": 12,
            "title": "Bug report",
            "state": "open",
            "html_url": "https://github.com/owner/repo/issues/12",
            "labels": [{"name": "bug"}, {"name": "ui"}],
        });
        let issue = parse_github_issue_summary(value);
        assert_eq!(issue.iid, 12);
        assert_eq!(issue.title, "Bug report");
        assert_eq!(issue.state, "open");
        assert_eq!(issue.web_url, "https://github.com/owner/repo/issues/12");
        assert_eq!(issue.labels, vec!["bug", "ui"]);
    }

    #[test]
    fn parse_github_issue_summary_accepts_string_labels() {
        let value = serde_json::json!({
            "number": "5",
            "title": "Legacy",
            "state": "open",
            "labels": ["wontfix"],
        });
        let issue = parse_github_issue_summary(value);
        assert_eq!(issue.iid, 5);
        assert_eq!(issue.labels, vec!["wontfix"]);
        assert_eq!(issue.web_url, "");
    }

    #[test]
    fn validate_issue_ref_rejects_empty_project_and_nonpositive_iid() {
        assert!(validate_issue_ref("", 1).is_err());
        assert!(validate_issue_ref("group/project", 0).is_err());
        assert!(validate_issue_ref("group/project", -1).is_err());
        assert!(validate_issue_ref("group/project", 1).is_ok());
    }

    #[test]
    fn parse_issue_json_rejects_invalid_json() {
        assert!(parse_issue_json("not json").is_err());
        assert_eq!(
            parse_issue_json(r#"{"state":"closed"}"#).unwrap()["state"],
            "closed"
        );
    }
}
