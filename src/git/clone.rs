//! Server-side git clone support.
//!
//! Clones a remote repository into the configured clone root using the layout
//! `$clone_root/<platform>/<owner>/<repo>/`. Paths are sanitised to prevent
//! traversal and the GitLab CLI auth context is reused for private GitLab
//! repositories.

use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::time::Duration;

use percent_encoding::percent_decode_str;
use tokio::io::{AsyncBufReadExt, BufReader};
use tokio::process::Command;
use tokio::time::timeout;

use crate::db::NewProject;
use crate::git::{GitRemoteService, GitService};
use crate::security::paths;

/// Possible errors from clone operations.
#[derive(Debug, thiserror::Error)]
pub enum CloneError {
    #[error("git support is not enabled on this backend")]
    NotEnabled,
    #[error("clone root is not configured; ask the owner to set it in Settings")]
    MissingCloneRoot,
    #[error("malformed remote URL")]
    MalformedUrl,
    #[error("remote URL has no owner")]
    NoOwner,
    #[error("invalid owner or repo name")]
    InvalidSegment,
    #[error("clone target already exists")]
    AlreadyExists,
    #[error("only the owner may clone local paths")]
    Forbidden,
    #[error("clone failed: {0}")]
    CloneFailed(String),
    #[error("timeout")]
    Timeout,
}

impl CloneError {
    pub fn status_code(&self) -> axum::http::StatusCode {
        use axum::http::StatusCode;
        match self {
            CloneError::NotEnabled => StatusCode::NOT_FOUND,
            CloneError::MissingCloneRoot
            | CloneError::MalformedUrl
            | CloneError::NoOwner
            | CloneError::InvalidSegment => StatusCode::BAD_REQUEST,
            CloneError::AlreadyExists => StatusCode::CONFLICT,
            CloneError::Forbidden => StatusCode::FORBIDDEN,
            CloneError::Timeout => StatusCode::GATEWAY_TIMEOUT,
            CloneError::CloneFailed(_) => StatusCode::BAD_GATEWAY,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Scheme {
    Http,
    Https,
    Ssh,
    Git,
    File,
}

/// A parsed remote repository URL.
#[derive(Debug, Clone)]
pub struct ParsedRemote {
    pub clean_url: String,
    pub host: String,
    pub host_with_port: String,
    pub raw_project_path: String,
    pub owner: String,
    pub repo: String,
    pub platform: String,
    pub is_gitlab: bool,
    pub is_github: bool,
    /// True for `file://` URLs and plain absolute paths.
    pub is_file: bool,
}

/// Clone [remote_url] into the configured clone root and create a project row.
///
/// The destination is always under the owner-configured clone root, even for
/// non-owner users. The function returns the canonical absolute path of the
/// newly cloned repository.
#[allow(clippy::too_many_arguments)]
pub async fn clone_repo(
    git: &GitService,
    git_remote: &GitRemoteService,
    db: &crate::db::Db,
    config: &crate::config::Config,
    user_id: i64,
    is_owner: bool,
    remote_url: &str,
    group_id: Option<i64>,
) -> Result<PathBuf, CloneError> {
    let parsed = parse_remote_url(remote_url)?;

    // A local path or file:// URL clones any readable repository on disk
    // into a project the caller can browse. Only the owner may do that;
    // everyone else is limited to network remotes.
    if parsed.is_file && !is_owner {
        return Err(CloneError::Forbidden);
    }

    let root = db
        .get_clone_root(user_id)
        .await
        .map_err(|e| CloneError::CloneFailed(format!("database error: {e}")))?
        .ok_or(CloneError::MissingCloneRoot)?;
    let root = paths::normalize_path(&root, &config.home_dir);
    let clone_root =
        paths::resolve(Path::new(&root), None, None).ok_or(CloneError::MissingCloneRoot)?;

    let target = clone_root
        .join(&parsed.platform)
        .join(&parsed.owner)
        .join(&parsed.repo);

    let resolved_target = paths::resolve(&target, None, Some(std::slice::from_ref(&clone_root)))
        .ok_or(CloneError::InvalidSegment)?;

    if tokio::fs::try_exists(&resolved_target)
        .await
        .unwrap_or(false)
    {
        return Err(CloneError::AlreadyExists);
    }

    if db
        .get_project_by_path(user_id, &resolved_target.to_string_lossy())
        .await
        .map_err(|e| CloneError::CloneFailed(format!("database error: {e}")))?
        .is_some()
    {
        return Err(CloneError::AlreadyExists);
    }

    let project_name = unique_project_name(db, user_id, &parsed.owner, &parsed.repo).await?;
    let position = db
        .next_project_position(user_id)
        .await
        .map_err(|e| CloneError::CloneFailed(format!("database error: {e}")))?;

    let project = db
        .create_project(NewProject {
            user_id,
            name: project_name,
            path: resolved_target.to_string_lossy().to_string(),
            position,
            project_type: "generic".to_string(),
            node_id: None,
        })
        .await
        .map_err(|e| CloneError::CloneFailed(format!("failed to create project: {e}")))?;

    if group_id.is_some() {
        if let Err(e) = db.set_project_group(project.id, user_id, group_id).await {
            let _ = db.delete_project(project.id, user_id).await;
            return Err(CloneError::CloneFailed(format!(
                "failed to assign group: {e}"
            )));
        }
    }

    // Create parent directories so git clone has a place to write the repo.
    if let Some(parent) = resolved_target.parent() {
        if let Err(e) = tokio::fs::create_dir_all(parent).await {
            let _ = db.delete_project(project.id, user_id).await;
            return Err(CloneError::CloneFailed(format!(
                "cannot create parent directory: {e}"
            )));
        }
    }

    let git_bin = git.binary().ok_or(CloneError::NotEnabled)?;
    let mut cmd = Command::new(git_bin);
    cmd.env("LC_ALL", "C")
        .env("GCM_INTERACTIVE", "never")
        .env("GIT_TERMINAL_PROMPT", "0")
        .env("SSH_ASKPASS_REQUIRE", "never")
        .env("GIT_ASKPASS", "false")
        .env("HOME", &config.home_dir)
        .stdout(Stdio::null())
        .stderr(Stdio::piped())
        .arg("clone")
        .arg("--");

    // Credentials embedded in the URL are moved into an env-only
    // `http.extraHeader` so they never reach remote.origin.url, .git/config,
    // or the `clone: from <url>` entry in the HEAD reflog. Credentials the
    // caller put in the URL win over the host CLI token.
    let (clone_url, url_auth) = split_url_credentials(&parsed.clean_url);
    let auth = match url_auth {
        Some(header) => Some(header),
        None => clone_auth(git_remote, user_id, is_owner, &parsed).await,
    };
    cmd.arg(&clone_url).arg(&resolved_target);
    if let Some(header) = &auth {
        let scheme = if clone_url.starts_with("http://") {
            "http"
        } else {
            "https"
        };
        cmd.env("GIT_CONFIG_COUNT", "1")
            .env(
                "GIT_CONFIG_KEY_0",
                format!("http.{scheme}://{}/.extraHeader", parsed.host_with_port),
            )
            .env("GIT_CONFIG_VALUE_0", header);
    }

    let authed = auth.is_some();
    match run_git_clone(&mut cmd, Duration::from_secs(300)).await {
        Ok(()) => {}
        Err(e) => {
            let _ = db.delete_project(project.id, user_id).await;
            let _ = tokio::fs::remove_dir_all(&resolved_target).await;
            return Err(e);
        }
    }

    if authed {
        // Future fetch/pull/push need credentials too. Point the repo at
        // the host CLI's credential helper so the token is never stored in
        // .git/config, only the helper command is.
        let helper = if parsed.is_github {
            "!gh auth git-credential"
        } else {
            "!glab auth git-credential"
        };
        let mut cfg = Command::new(git_bin);
        cfg.current_dir(&resolved_target)
            .env("LC_ALL", "C")
            .env("HOME", &config.home_dir)
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .arg("config")
            .arg(format!(
                "credential.https://{}/.helper",
                parsed.host_with_port
            ))
            .arg(helper);
        let _ = cfg.output().await;
    }

    let final_path = tokio::fs::canonicalize(&resolved_target)
        .await
        .map_err(|e| CloneError::CloneFailed(format!("clone did not create directory: {e}")))?;
    if !paths::is_within(&final_path, &clone_root) {
        let _ = db.delete_project(project.id, user_id).await;
        return Err(CloneError::InvalidSegment);
    }

    let project_type = crate::projects::detect::detect_project_type(&final_path);
    if let Err(e) = db.set_project_type(project.id, user_id, project_type).await {
        tracing::warn!(error = %e, project_id = %project.id, "failed to set project type");
    }

    Ok(final_path)
}

pub(crate) fn parse_remote_url(url: &str) -> Result<ParsedRemote, CloneError> {
    let raw = url.trim().to_string();
    if raw.is_empty() {
        return Err(CloneError::MalformedUrl);
    }

    let clean = if let Some(i) = raw.find(['?', '#']) {
        raw[..i].to_string()
    } else {
        raw.clone()
    };
    if clean.is_empty() {
        return Err(CloneError::MalformedUrl);
    }

    let (scheme, host_with_port, raw_project_path) = parse_core(&clean)?;
    let host = host_without_port(&host_with_port)?;
    let platform = platform_for_host(&host);
    let is_gitlab = platform == "gitlab";
    let is_github = crate::git::is_github_hostname(&host);

    let project_path = raw_project_path.trim_matches('/');
    let segments: Vec<&str> = project_path.split('/').filter(|s| !s.is_empty()).collect();
    if segments.len() < 2 {
        return Err(CloneError::NoOwner);
    }

    for s in &segments {
        decode_and_validate_segment(s)?;
    }

    let owner = decode_and_validate_segment(segments.first().unwrap())?;
    let repo = {
        let last = segments.last().unwrap();
        let mut r = last.to_string();
        if r.ends_with(".git") {
            r.truncate(r.len() - 4);
        }
        decode_and_validate_segment(&r)?
    };

    Ok(ParsedRemote {
        clean_url: clean,
        host,
        host_with_port,
        raw_project_path,
        owner,
        repo,
        platform,
        is_gitlab,
        is_github,
        is_file: matches!(scheme, Scheme::File),
    })
}

/// Remove `user:pass@` from an http(s) URL. Other schemes keep their
/// userinfo: for SSH it is the login user, not a stored credential.
pub(crate) fn remote_url_without_userinfo(url: &str) -> String {
    for scheme in ["https://", "http://"] {
        if let Some(rest) = url.strip_prefix(scheme) {
            let (authority, path) = match rest.find('/') {
                Some(i) => (&rest[..i], &rest[i..]),
                None => (rest, ""),
            };
            if let Some((_, host)) = authority.rsplit_once('@') {
                return format!("{scheme}{host}{path}");
            }
            return url.to_string();
        }
    }
    url.to_string()
}

/// Split userinfo credentials out of an http(s) URL into an
/// `Authorization: Basic` header, so the clone can run against the clean
/// URL and nothing secret lands in .git/config or the reflog.
pub(crate) fn split_url_credentials(url: &str) -> (String, Option<String>) {
    let sanitized = remote_url_without_userinfo(url);
    if sanitized == url {
        return (url.to_string(), None);
    }
    for scheme in ["https://", "http://"] {
        if let Some(rest) = url.strip_prefix(scheme) {
            let end = rest.find('/').unwrap_or(rest.len());
            if let Some((userinfo, _)) = rest[..end].rsplit_once('@') {
                let decoded = percent_decode_str(userinfo).decode_utf8_lossy();
                use base64::Engine;
                let basic = base64::engine::general_purpose::STANDARD.encode(decoded.as_bytes());
                return (sanitized, Some(format!("Authorization: Basic {basic}")));
            }
        }
    }
    (sanitized, None)
}

fn parse_core(clean: &str) -> Result<(Scheme, String, String), CloneError> {
    // scp-like git@host:path
    if let Some(rest) = clean.strip_prefix("git@") {
        let (host, path) = rest.split_once(':').ok_or(CloneError::MalformedUrl)?;
        if host.is_empty() || path.is_empty() {
            return Err(CloneError::MalformedUrl);
        }
        return Ok((Scheme::Ssh, host.to_string(), path.to_string()));
    }

    // file:/// or file://host/
    if let Some(rest) = clean.strip_prefix("file://") {
        if let Some(path) = rest.strip_prefix('/') {
            if path.is_empty() {
                return Err(CloneError::MalformedUrl);
            }
            return Ok((Scheme::File, "localhost".to_string(), path.to_string()));
        }
        let (host, path) = rest.split_once('/').ok_or(CloneError::MalformedUrl)?;
        if host.is_empty() || path.is_empty() {
            return Err(CloneError::MalformedUrl);
        }
        return Ok((Scheme::File, host.to_string(), path.to_string()));
    }

    // ssh://[user@]host[:port]/path
    if let Some(rest) = clean.strip_prefix("ssh://") {
        let rest = rest.strip_prefix("git@").unwrap_or(rest);
        let (host_and_port, path) = rest.split_once('/').ok_or(CloneError::MalformedUrl)?;
        if host_and_port.is_empty() || path.is_empty() {
            return Err(CloneError::MalformedUrl);
        }
        return Ok((Scheme::Ssh, host_and_port.to_string(), path.to_string()));
    }

    // git://host[:port]/path
    if let Some(rest) = clean.strip_prefix("git://") {
        let (host_and_port, path) = rest.split_once('/').ok_or(CloneError::MalformedUrl)?;
        if host_and_port.is_empty() || path.is_empty() {
            return Err(CloneError::MalformedUrl);
        }
        return Ok((Scheme::Git, host_and_port.to_string(), path.to_string()));
    }

    // http://[auth@]host[:port]/path
    if let Some(rest) = clean.strip_prefix("http://") {
        let (host_and_port, path) = parse_httpish(rest)?;
        return Ok((Scheme::Http, host_and_port, path));
    }

    // https://[auth@]host[:port]/path
    if let Some(rest) = clean.strip_prefix("https://") {
        let (host_and_port, path) = parse_httpish(rest)?;
        return Ok((Scheme::Https, host_and_port, path));
    }

    // Plain absolute path — git accepts these as file URLs.
    if Path::new(clean).is_absolute() {
        return Ok((
            Scheme::File,
            "localhost".to_string(),
            clean.trim_start_matches('/').to_string(),
        ));
    }

    Err(CloneError::MalformedUrl)
}

fn parse_httpish(rest: &str) -> Result<(String, String), CloneError> {
    let after_auth = match rest.split_once('@') {
        Some((_, h_p)) => h_p,
        None => rest,
    };
    let (host_and_port, path) = after_auth.split_once('/').ok_or(CloneError::MalformedUrl)?;
    if host_and_port.is_empty() {
        return Err(CloneError::MalformedUrl);
    }
    Ok((host_and_port.to_string(), path.to_string()))
}

fn host_without_port(host_and_port: &str) -> Result<String, CloneError> {
    let host = if host_and_port.starts_with('[') {
        let end = host_and_port.find(']').ok_or(CloneError::MalformedUrl)?;
        let h = host_and_port[..=end].to_string();
        if h.is_empty() {
            return Err(CloneError::MalformedUrl);
        }
        h
    } else if let Some((h, p)) = host_and_port.rsplit_once(':') {
        if p.chars().all(|c| c.is_ascii_digit()) && !p.is_empty() {
            h.to_string()
        } else {
            host_and_port.to_string()
        }
    } else {
        host_and_port.to_string()
    };
    if host.is_empty() {
        return Err(CloneError::MalformedUrl);
    }
    Ok(host.to_lowercase())
}

fn platform_for_host(host: &str) -> String {
    let lower = host.to_lowercase();
    match lower.as_str() {
        "gitlab.com" => "gitlab".to_string(),
        "github.com" => "github".to_string(),
        "localhost" => "local".to_string(),
        _ => lower,
    }
}

fn decode_and_validate_segment(s: &str) -> Result<String, CloneError> {
    let decoded = percent_decode_str(s).decode_utf8_lossy().to_string();
    if decoded.is_empty() {
        return Err(CloneError::InvalidSegment);
    }
    if decoded == "." || decoded == ".." {
        return Err(CloneError::InvalidSegment);
    }
    if decoded.contains("..") || decoded.contains('/') || decoded.contains('\\') {
        return Err(CloneError::InvalidSegment);
    }
    for c in decoded.chars() {
        if c == '\0' || c == '\n' || c == '\r' || c == '\t' {
            return Err(CloneError::InvalidSegment);
        }
    }
    Ok(decoded)
}

/// Build the `Authorization` header for a private GitLab/GitHub clone over
/// HTTPS.
///
/// The token is read from the operator's `glab`/`gh` config, so only the
/// owner may borrow that identity; everyone else clones anonymously. Non-HTTPS
/// remotes get no header.
pub(crate) async fn clone_auth(
    git_remote: &GitRemoteService,
    user_id: i64,
    is_owner: bool,
    parsed: &ParsedRemote,
) -> Option<String> {
    if !is_owner
        || !(parsed.is_gitlab || parsed.is_github)
        || !parsed.clean_url.starts_with("https://")
    {
        return None;
    }
    let token = if parsed.is_github {
        git_remote
            .github_token_for_host(user_id, &parsed.host)
            .await
    } else {
        git_remote
            .gitlab_token_for_host(user_id, &parsed.host)
            .await
    };
    let token = match token {
        Ok(Some(token)) => token,
        Ok(None) => return None,
        Err(e) => {
            tracing::warn!(error = %e, "failed to get git host token; using plain clone");
            return None;
        }
    };
    use base64::Engine;
    let user = if parsed.is_github {
        "x-access-token"
    } else {
        "oauth2"
    };
    let basic = base64::engine::general_purpose::STANDARD.encode(format!("{user}:{token}"));
    Some(format!("Authorization: Basic {basic}"))
}

pub(crate) async fn unique_project_name(
    db: &crate::db::Db,
    user_id: i64,
    owner: &str,
    repo: &str,
) -> Result<String, CloneError> {
    let base = format!("{owner}/{repo}");
    if db
        .get_project_by_name(user_id, &base)
        .await
        .map_err(|e| CloneError::CloneFailed(format!("database error: {e}")))?
        .is_none()
    {
        return Ok(base);
    }
    for n in 2..1000 {
        let candidate = format!("{owner}/{repo}-{n}");
        if db
            .get_project_by_name(user_id, &candidate)
            .await
            .map_err(|e| CloneError::CloneFailed(format!("database error: {e}")))?
            .is_none()
        {
            return Ok(candidate);
        }
    }
    Err(CloneError::CloneFailed(
        "could not find a unique project name".to_string(),
    ))
}

pub(crate) async fn run_git_clone(cmd: &mut Command, max: Duration) -> Result<(), CloneError> {
    let mut child = cmd
        .spawn()
        .map_err(|e| CloneError::CloneFailed(format!("failed to spawn git: {e}")))?;
    let stderr = child
        .stderr
        .take()
        .ok_or_else(|| CloneError::CloneFailed("failed to capture stderr".to_string()))?;
    let mut reader = BufReader::new(stderr).lines();
    let mut stderr_lines: Vec<String> = Vec::with_capacity(50);

    let read_fut = async {
        loop {
            match reader.next_line().await {
                Ok(Some(line)) => {
                    let line = redact_token(&line);
                    tracing::info!(%line, "git clone progress");
                    if stderr_lines.len() >= 50 {
                        stderr_lines.remove(0);
                    }
                    stderr_lines.push(line);
                }
                Ok(None) => break,
                Err(e) => {
                    return Err(CloneError::CloneFailed(format!(
                        "failed to read git stderr: {e}"
                    )))
                }
            }
        }
        Ok(())
    };

    match timeout(max, read_fut).await {
        Ok(Ok(())) => {}
        Ok(Err(e)) => return Err(e),
        Err(_) => {
            let _ = child.start_kill();
            return Err(CloneError::Timeout);
        }
    }

    drop(reader);
    let status = child
        .wait()
        .await
        .map_err(|e| CloneError::CloneFailed(format!("failed to wait for git: {e}")))?;
    if !status.success() {
        let msg = stderr_lines.join("\n");
        return Err(CloneError::CloneFailed(msg));
    }
    Ok(())
}

fn redact_token(s: &str) -> String {
    // Redact embedded credentials in remote URLs (oauth2:, x-access-token:,
    // personal access tokens, ...) from error messages so they do not leak
    // back to the UI or tracing in plain text.
    let re = regex::Regex::new(r"([a-zA-Z][a-zA-Z0-9+.-]*://)[^/@\s:]+:[^/@\s]+@").unwrap();
    re.replace_all(s, "$1***:***@").to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_gitlab_https() {
        let p = parse_remote_url("https://gitlab.com/HttpAnimations/Avile.git").unwrap();
        assert_eq!(p.platform, "gitlab");
        assert_eq!(p.owner, "HttpAnimations");
        assert_eq!(p.repo, "Avile");
        assert_eq!(p.host_with_port, "gitlab.com");
        assert_eq!(p.raw_project_path, "HttpAnimations/Avile.git");
    }

    #[test]
    fn parses_github_ssh() {
        let p = parse_remote_url("git@github.com:Foo/Bar.git").unwrap();
        assert_eq!(p.platform, "github");
        assert_eq!(p.owner, "Foo");
        assert_eq!(p.repo, "Bar");
        assert_eq!(p.host_with_port, "github.com");
    }

    #[test]
    fn strips_git_suffix() {
        let p = parse_remote_url("https://gitlab.com/owner/repo.git").unwrap();
        assert_eq!(p.repo, "repo");
    }

    #[test]
    fn preserves_casing() {
        let p = parse_remote_url("https://gitlab.com/HttpAnimations/Avile").unwrap();
        assert_eq!(p.owner, "HttpAnimations");
        assert_eq!(p.repo, "Avile");
    }

    #[test]
    fn rejects_single_segment() {
        assert!(matches!(
            parse_remote_url("https://gitlab.com/foo"),
            Err(CloneError::NoOwner)
        ));
    }

    #[test]
    fn rejects_empty_url() {
        assert!(matches!(
            parse_remote_url(""),
            Err(CloneError::MalformedUrl)
        ));
    }

    #[test]
    fn flags_file_schemes() {
        assert!(parse_remote_url("file:///home/user/repo").unwrap().is_file);
        assert!(parse_remote_url("/home/user/repo").unwrap().is_file);
        assert!(!parse_remote_url("https://gitlab.com/o/r").unwrap().is_file);
        assert!(!parse_remote_url("git@gitlab.com:o/r").unwrap().is_file);
    }

    #[test]
    fn strips_userinfo_from_http_urls() {
        assert_eq!(
            remote_url_without_userinfo("https://oauth2:secret@gitlab.com/o/r.git"),
            "https://gitlab.com/o/r.git"
        );
        assert_eq!(
            remote_url_without_userinfo("http://user:pass@host:8080/o/r"),
            "http://host:8080/o/r"
        );
        // An '@' in the path is not userinfo.
        assert_eq!(
            remote_url_without_userinfo("https://host.com/a@b"),
            "https://host.com/a@b"
        );
        // SSH keeps its login user.
        assert_eq!(
            remote_url_without_userinfo("git@gitlab.com:o/r"),
            "git@gitlab.com:o/r"
        );
        assert_eq!(
            remote_url_without_userinfo("ssh://git@gitlab.com/o/r"),
            "ssh://git@gitlab.com/o/r"
        );
        // No userinfo -> unchanged.
        assert_eq!(
            remote_url_without_userinfo("https://gitlab.com/o/r"),
            "https://gitlab.com/o/r"
        );
    }

    #[test]
    fn split_url_credentials_moves_secrets_to_header() {
        use base64::Engine;
        let (url, auth) = split_url_credentials("https://oauth2:t0k%40n@gitlab.com/o/r.git");
        assert_eq!(url, "https://gitlab.com/o/r.git");
        let expected = base64::engine::general_purpose::STANDARD.encode("oauth2:t0k@n");
        assert_eq!(auth, Some(format!("Authorization: Basic {expected}")));

        let (url, auth) = split_url_credentials("https://gitlab.com/o/r");
        assert_eq!(url, "https://gitlab.com/o/r");
        assert!(auth.is_none());
    }

    #[test]
    fn rejects_traversal_in_owner() {
        assert!(parse_remote_url("https://gitlab.com/../foo/repo.git").is_err());
    }

    #[test]
    fn rejects_encoded_separators() {
        assert!(parse_remote_url("https://gitlab.com/foo%2Fbar/repo.git").is_err());
    }

    #[test]
    fn parses_file_url() {
        let p = parse_remote_url("file:///owner/repo.git").unwrap();
        assert_eq!(p.platform, "local");
        assert_eq!(p.owner, "owner");
        assert_eq!(p.repo, "repo");
    }

    #[test]
    fn redacts_token() {
        assert_eq!(
            redact_token("fatal: https://oauth2:abc123@gitlab.com/foo"),
            "fatal: https://***:***@gitlab.com/foo"
        );
    }

    /// Fake `glab` that answers `config get token` with a fixed token.
    #[cfg(unix)]
    fn write_token_glab(dir: &Path) -> PathBuf {
        use std::os::unix::fs::PermissionsExt;
        let bin_dir = dir.join("bin");
        std::fs::create_dir_all(&bin_dir).unwrap();
        let bin = bin_dir.join("glab");
        std::fs::write(
            &bin,
            "#!/bin/sh\nif [ \"$1\" = \"config\" ] && [ \"$2\" = \"get\" ]; then echo glpat-secret; exit 0; fi\nexit 1\n",
        )
        .unwrap();
        let mut perms = std::fs::metadata(&bin).unwrap().permissions();
        perms.set_mode(0o755);
        std::fs::set_permissions(&bin, perms).unwrap();
        bin
    }

    #[cfg(unix)]
    #[tokio::test]
    async fn clone_auth_owner_gets_basic_header() {
        let dir = tempfile::tempdir().unwrap();
        let svc = GitRemoteService::with_glab_bin(dir.path(), Some(write_token_glab(dir.path())));
        let parsed = parse_remote_url("https://gitlab.com/o/r.git").unwrap();
        let header = clone_auth(&svc, 1, true, &parsed).await.unwrap();
        let b64 = header.strip_prefix("Authorization: Basic ").unwrap();
        use base64::Engine;
        let raw = base64::engine::general_purpose::STANDARD
            .decode(b64)
            .unwrap();
        assert_eq!(String::from_utf8(raw).unwrap(), "oauth2:glpat-secret");
    }

    #[cfg(unix)]
    #[tokio::test]
    async fn clone_auth_skips_non_owner_and_non_https() {
        let dir = tempfile::tempdir().unwrap();
        let svc = GitRemoteService::with_glab_bin(dir.path(), Some(write_token_glab(dir.path())));

        // Non-owners never borrow the operator's GitLab identity.
        let parsed = parse_remote_url("https://gitlab.com/o/r.git").unwrap();
        assert!(clone_auth(&svc, 1, false, &parsed).await.is_none());

        // Tokens are only attached to HTTPS remotes.
        let ssh = parse_remote_url("git@gitlab.com:o/r.git").unwrap();
        assert!(clone_auth(&svc, 1, true, &ssh).await.is_none());
        let http = parse_remote_url("http://gitlab.com/o/r.git").unwrap();
        assert!(clone_auth(&svc, 1, true, &http).await.is_none());
    }
}
