//! Git branches, worktree, and working-tree change API routes.
//!
//! Every handler resolves a working directory: the project root by default,
//! or the thread's worktree when a `thread_id` names a thread running in
//! worktree mode (the same scoping rule the file API uses).

use std::path::PathBuf;

use axum::extract::{Path, Query, State};
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::routing::{delete, get, post, Router};
use axum::Json;
use serde::{Deserialize, Serialize};

use crate::auth::session::CurrentUser;
use crate::git::GitError;
use crate::AppState;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/api/projects/{id}/git", get(status))
        .route("/api/projects/{id}/git/branches", get(list_branches))
        .route("/api/projects/{id}/git/branches", post(create_branch))
        .route("/api/projects/{id}/git/checkout", post(checkout))
        .route("/api/projects/{id}/git/pull", post(pull))
        .route("/api/projects/{id}/git/branches/pull", post(pull_branch))
        .route("/api/projects/{id}/git/push", post(push))
        .route("/api/projects/{id}/git/worktrees", get(list_worktrees))
        .route("/api/projects/{id}/git/worktrees", post(create_worktree))
        .route("/api/projects/{id}/git/worktrees", delete(delete_worktree))
        .route("/api/projects/{id}/git/status", get(status_summary))
        .route("/api/projects/{id}/git/changes", get(changes))
        .route("/api/projects/{id}/git/diff", get(change_diff))
        .route("/api/projects/{id}/git/discard", post(discard))
        .route("/api/projects/{id}/git/log", get(log))
        .route("/api/projects/{id}/git/stage", post(stage))
        .route("/api/projects/{id}/git/unstage", post(unstage))
        .route("/api/projects/{id}/git/commit", post(commit))
        .route(
            "/api/projects/{id}/git/merge-request",
            get(merge_request_for_branch),
        )
        .route("/api/projects/{id}/git/remote", get(remote_info))
        .route("/api/projects/{id}/git/merge-requests", get(merge_requests))
        .route("/api/projects/{id}/git/issues", get(issues))
}

#[derive(Debug, Deserialize)]
pub struct BranchQuery {
    pub query: Option<String>,
    #[serde(default = "default_limit")]
    pub limit: usize,
    pub cursor: Option<String>,
    #[serde(default)]
    pub force: bool,
    #[serde(default)]
    pub thread_id: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct RepoQuery {
    #[serde(default)]
    pub force: bool,
    #[serde(default)]
    pub thread_id: Option<String>,
}

fn default_limit() -> usize {
    100
}

/// Resolve the machine and directory git commands run against for a
/// request.
///
/// A non-empty `thread_id` takes precedence over the project: the root
/// becomes the thread's working directory — its worktree in worktree mode,
/// or the project root otherwise — matching the file API's scoping. When
/// the resolved project is bound to a satellite node the returned backend
/// is the node's remote git service and the path lives on that machine;
/// remote operations stay owner-only.
async fn git_target(
    state: &AppState,
    user: &crate::db::UserRow,
    project_id: i64,
    thread_id: Option<&str>,
) -> Result<(crate::node_client::GitBackend, PathBuf), Box<Response>> {
    let local = || crate::node_client::GitBackend::Local(state.git.clone());
    let remote = |node: &crate::db::federation_nodes::FederationNodeRow| {
        crate::node_client::NodeClient::for_node(state, node).map(|c| {
            crate::node_client::GitBackend::Remote(crate::node_client::RemoteGit::new(
                c.with_proxy_user(&user.username),
            ))
        })
    };
    let owner_only = || {
        Box::new(
            (
                StatusCode::FORBIDDEN,
                Json(crate::api::ApiError::new("paired machines are owner-only")),
            )
                .into_response(),
        )
    };

    if let Some(tid) = thread_id.map(str::trim).filter(|s| !s.is_empty()) {
        return match state.db.get_thread(tid, user.id).await {
            Ok(Some(t)) => {
                // A thread with no project — or whose project row was
                // deleted — would fall back to the home dir, where git
                // mutations must never run. Reject instead.
                let project_exists = match t.project_id {
                    Some(pid) => {
                        matches!(state.db.get_project(pid, user.id).await, Ok(Some(_)))
                    }
                    None => false,
                };
                if !project_exists {
                    return Err(Box::new(
                        (
                            StatusCode::BAD_REQUEST,
                            Json(crate::api::ApiError::new("invalid thread_id")),
                        )
                            .into_response(),
                    ));
                }
                let target = match crate::api::threads::plan::thread_target(state, &t).await {
                    Ok(t) => t,
                    Err(e) => {
                        return Err(Box::new(crate::api::map_err_internal(e).into_response()))
                    }
                };
                match target.node {
                    Some(node) => {
                        if !user.is_owner {
                            return Err(owner_only());
                        }
                        match remote(&node) {
                            Some(backend) => Ok((backend, target.dir)),
                            None => Err(Box::new(
                                (
                                    StatusCode::BAD_GATEWAY,
                                    Json(crate::api::ApiError::new("node unreachable")),
                                )
                                    .into_response(),
                            )),
                        }
                    }
                    None => Ok((local(), target.dir)),
                }
            }
            _ => Err(Box::new(
                (
                    StatusCode::BAD_REQUEST,
                    Json(crate::api::ApiError::new("invalid thread_id")),
                )
                    .into_response(),
            )),
        };
    }
    match state.db.get_project(project_id, user.id).await {
        Ok(Some(p)) => {
            let node = match crate::node_client::bound_node(state, &p).await {
                Ok(n) => n,
                Err(e) => {
                    return Err(Box::new(crate::node_client::node_bad_gateway(
                        e.to_string(),
                    )))
                }
            };
            if let Some(node) = node {
                if !user.is_owner {
                    return Err(owner_only());
                }
                return match remote(&node) {
                    Some(backend) => Ok((backend, PathBuf::from(&p.path))),
                    None => Err(Box::new(
                        (
                            StatusCode::BAD_GATEWAY,
                            Json(crate::api::ApiError::new("node unreachable")),
                        )
                            .into_response(),
                    )),
                };
            }
            Ok((local(), PathBuf::from(&p.path)))
        }
        _ => Err(Box::new(
            (
                StatusCode::NOT_FOUND,
                Json(crate::api::ApiError::new("project not found")),
            )
                .into_response(),
        )),
    }
}

#[derive(Debug, Deserialize)]
pub struct CreateBranchRequest {
    pub name: String,
    pub base: Option<String>,
    #[serde(default)]
    pub switch: bool,
    #[serde(default)]
    pub thread_id: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct CheckoutRequest {
    pub ref_name: String,
    #[serde(default)]
    pub track: bool,
    #[serde(default)]
    pub thread_id: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct CreateWorktreeRequest {
    pub name: String,
    pub base: String,
    #[serde(default)]
    pub new_branch: bool,
    #[serde(default)]
    pub thread_id: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct DeleteWorktreeRequest {
    pub worktree_path: String,
    #[serde(default)]
    pub thread_id: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct PullBranchRequest {
    pub name: String,
    #[serde(default)]
    pub thread_id: Option<String>,
}

/// Optional body for pull/push so the action can run inside a worktree.
#[derive(Debug, Default, Deserialize)]
#[serde(default)]
pub struct ScopedRequest {
    pub thread_id: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct StageRequest {
    #[serde(default)]
    pub paths: Vec<String>,
    #[serde(default)]
    pub all: bool,
    #[serde(default)]
    pub thread_id: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct CommitRequest {
    pub message: String,
    #[serde(default)]
    pub all: bool,
    #[serde(default)]
    pub thread_id: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct DiffQuery {
    pub path: Option<String>,
    #[serde(default)]
    pub staged: bool,
    #[serde(default)]
    pub orig_path: Option<String>,
    #[serde(default)]
    pub force: bool,
    #[serde(default)]
    pub thread_id: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct DiscardRequest {
    #[serde(default)]
    pub paths: Vec<String>,
    /// True when discarding staged entries (index and worktree reset to
    /// `HEAD`); false restores the worktree from the index.
    #[serde(default)]
    pub staged: bool,
    #[serde(default)]
    pub thread_id: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct LogQuery {
    #[serde(default = "default_log_limit")]
    pub limit: usize,
    #[serde(default)]
    pub offset: usize,
    #[serde(default)]
    pub force: bool,
    #[serde(default)]
    pub thread_id: Option<String>,
}

fn default_log_limit() -> usize {
    30
}

/// Largest single log page; keeps `limit=999999` clients from dumping the
/// whole history into one response.
pub(crate) const MAX_LOG_LIMIT: usize = 200;

#[derive(Debug, Deserialize)]
pub struct MergeRequestQuery {
    pub branch: Option<String>,
    pub iid: Option<i64>,
}

#[derive(Debug, Serialize)]
pub struct RepoStatusOut {
    pub is_repo: bool,
    pub branch: String,
    pub worktree_path: String,
    pub toplevel: String,
    pub common_dir: String,
    pub ahead: i64,
    pub behind: i64,
}

#[derive(Debug, Serialize)]
pub struct BranchesOut {
    pub branches: Vec<crate::git::Branch>,
    pub current: String,
    pub default: String,
}

async fn status(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<i64>,
    Query(q): Query<RepoQuery>,
) -> Response {
    let (git, path) = match git_target(&state, &user, id, q.thread_id.as_deref()).await {
        Ok(p) => p,
        Err(r) => return *r,
    };

    match git.repo_status(path.as_path(), q.force).await {
        Ok(s) => Json(RepoStatusOut {
            is_repo: s.is_repo,
            branch: s.branch,
            worktree_path: s.worktree_path.to_string_lossy().to_string(),
            toplevel: s.toplevel.to_string_lossy().to_string(),
            common_dir: s.common_dir.to_string_lossy().to_string(),
            ahead: s.ahead,
            behind: s.behind,
        })
        .into_response(),
        Err(GitError::NotEnabled) => not_enabled(),
        Err(GitError::NotRepo) => not_repo(),
        Err(e) => error_response(e),
    }
}

async fn status_summary(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<i64>,
    Query(q): Query<RepoQuery>,
) -> Response {
    let (git, path) = match git_target(&state, &user, id, q.thread_id.as_deref()).await {
        Ok(p) => p,
        Err(r) => return *r,
    };

    match git.status(path.as_path(), q.force).await {
        Ok(v) => Json(v).into_response(),
        Err(GitError::NotEnabled) => not_enabled(),
        Err(GitError::NotRepo) => not_repo(),
        Err(e) => error_response(e),
    }
}

async fn changes(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<i64>,
    Query(q): Query<RepoQuery>,
) -> Response {
    let (git, path) = match git_target(&state, &user, id, q.thread_id.as_deref()).await {
        Ok(p) => p,
        Err(r) => return *r,
    };

    match git.changes(path.as_path(), q.force).await {
        Ok(v) => Json(v).into_response(),
        Err(GitError::NotEnabled) => not_enabled(),
        Err(GitError::NotRepo) => not_repo(),
        Err(e) => error_response(e),
    }
}

/// Inline diff for one change-list entry, for the panel's expanded row.
///
/// `staged` selects the comparison base (index vs HEAD for staged entries,
/// working tree vs index for unstaged ones). Returns `{"diff": null}` when
/// there is nothing renderable — binary files, oversized content, or an
/// unchanged pair.
async fn change_diff(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<i64>,
    Query(q): Query<DiffQuery>,
) -> Response {
    let rel = q.path.as_deref().unwrap_or("");
    if rel.is_empty() {
        return (
            StatusCode::BAD_REQUEST,
            Json(crate::api::ApiError::new("path is required")),
        )
            .into_response();
    }
    let (git, path) = match git_target(&state, &user, id, q.thread_id.as_deref()).await {
        Ok(p) => p,
        Err(r) => return *r,
    };

    match git
        .change_diff(
            path.as_path(),
            rel,
            q.orig_path.as_deref(),
            q.staged,
            q.force,
        )
        .await
    {
        Ok(diff) => Json(serde_json::json!({"diff": diff})).into_response(),
        Err(GitError::NotEnabled) => not_enabled(),
        Err(GitError::NotRepo) => not_repo(),
        Err(e) => error_response(e),
    }
}

/// Largest path list a single discard accepts; each path costs a few git
/// subprocesses, so an unbounded list could occupy a request slot for a
/// very long time.
const MAX_DISCARD_PATHS: usize = 256;

/// Discard changes for a list of repo-relative paths.
///
/// Staged entries reset index and worktree to `HEAD`; unstaged entries
/// restore the worktree from the index. Untracked files are deleted either
/// way. The frontend confirms with the user first — this is irreversible.
async fn discard(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<i64>,
    Json(req): Json<DiscardRequest>,
) -> Response {
    if req.paths.is_empty() || req.paths.len() > MAX_DISCARD_PATHS {
        return (
            StatusCode::BAD_REQUEST,
            Json(crate::api::ApiError::new("invalid paths")),
        )
            .into_response();
    }
    let (git, path) = match git_target(&state, &user, id, req.thread_id.as_deref()).await {
        Ok(p) => p,
        Err(r) => return *r,
    };

    match git.discard(path.as_path(), &req.paths, req.staged).await {
        Ok(()) => StatusCode::NO_CONTENT.into_response(),
        Err(GitError::NotEnabled) => not_enabled(),
        Err(GitError::NotRepo) => not_repo(),
        Err(e) => error_response(e),
    }
}

/// Commit history for the panel's history section, newest first.
async fn log(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<i64>,
    Query(q): Query<LogQuery>,
) -> Response {
    let (git, path) = match git_target(&state, &user, id, q.thread_id.as_deref()).await {
        Ok(p) => p,
        Err(r) => return *r,
    };
    let limit = q.limit.clamp(1, MAX_LOG_LIMIT);

    match git.log(path.as_path(), limit, q.offset, q.force).await {
        Ok(page) => Json(page).into_response(),
        Err(GitError::NotEnabled) => not_enabled(),
        Err(GitError::NotRepo) => not_repo(),
        Err(e) => error_response(e),
    }
}

async fn stage(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<i64>,
    Json(req): Json<StageRequest>,
) -> Response {
    let (git, path) = match git_target(&state, &user, id, req.thread_id.as_deref()).await {
        Ok(p) => p,
        Err(r) => return *r,
    };

    match git.stage(path.as_path(), &req.paths, req.all).await {
        Ok(()) => StatusCode::NO_CONTENT.into_response(),
        Err(GitError::NotEnabled) => not_enabled(),
        Err(GitError::NotRepo) => not_repo(),
        Err(e) => error_response(e),
    }
}

async fn unstage(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<i64>,
    Json(req): Json<StageRequest>,
) -> Response {
    let (git, path) = match git_target(&state, &user, id, req.thread_id.as_deref()).await {
        Ok(p) => p,
        Err(r) => return *r,
    };

    match git.unstage(path.as_path(), &req.paths, req.all).await {
        Ok(()) => StatusCode::NO_CONTENT.into_response(),
        Err(GitError::NotEnabled) => not_enabled(),
        Err(GitError::NotRepo) => not_repo(),
        Err(e) => error_response(e),
    }
}

async fn commit(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<i64>,
    Json(req): Json<CommitRequest>,
) -> Response {
    if req.message.trim().is_empty() {
        return (
            StatusCode::BAD_REQUEST,
            Json(crate::api::ApiError::new("commit message is required")),
        )
            .into_response();
    }
    let (git, path) = match git_target(&state, &user, id, req.thread_id.as_deref()).await {
        Ok(p) => p,
        Err(r) => return *r,
    };

    match git.commit(path.as_path(), &req.message, req.all).await {
        Ok(r) => Json(r).into_response(),
        Err(GitError::NotEnabled) => not_enabled(),
        Err(GitError::NotRepo) => not_repo(),
        Err(e) => error_response(e),
    }
}

async fn list_branches(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<i64>,
    Query(q): Query<BranchQuery>,
) -> Response {
    let (git, path) = match git_target(&state, &user, id, q.thread_id.as_deref()).await {
        Ok(p) => p,
        Err(r) => return *r,
    };

    match git
        .branches(path.as_path(), q.query.as_deref(), Some(q.limit), q.force)
        .await
    {
        Ok(branches) => {
            let current = branches
                .iter()
                .find(|b| b.is_current)
                .map(|b| b.name.clone())
                .unwrap_or_default();
            let default = branches
                .iter()
                .find(|b| b.is_default)
                .map(|b| b.name.clone())
                .unwrap_or_default();
            Json(BranchesOut {
                branches,
                current,
                default,
            })
            .into_response()
        }
        Err(GitError::NotEnabled) => not_enabled(),
        Err(GitError::NotRepo) => not_repo(),
        Err(e) => error_response(e),
    }
}

async fn create_branch(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<i64>,
    Json(req): Json<CreateBranchRequest>,
) -> Response {
    let name = req.name.trim();
    if name.is_empty() {
        return (
            StatusCode::BAD_REQUEST,
            Json(crate::api::ApiError::new("branch name is required")),
        )
            .into_response();
    }
    let (git, path) = match git_target(&state, &user, id, req.thread_id.as_deref()).await {
        Ok(p) => p,
        Err(r) => return *r,
    };

    match git
        .create_branch(path.as_path(), name, req.base.as_deref(), req.switch)
        .await
    {
        Ok(name) => (StatusCode::CREATED, Json(serde_json::json!({"name": name}))).into_response(),
        Err(GitError::NotEnabled) => not_enabled(),
        Err(GitError::NotRepo) => not_repo(),
        Err(e) => error_response(e),
    }
}

async fn checkout(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<i64>,
    Json(req): Json<CheckoutRequest>,
) -> Response {
    let ref_name = req.ref_name.trim();
    if ref_name.is_empty() {
        return (
            StatusCode::BAD_REQUEST,
            Json(crate::api::ApiError::new("ref name is required")),
        )
            .into_response();
    }
    let (git, path) = match git_target(&state, &user, id, req.thread_id.as_deref()).await {
        Ok(p) => p,
        Err(r) => return *r,
    };

    match git.checkout(path.as_path(), ref_name, req.track).await {
        Ok(name) => Json(serde_json::json!({"name": name})).into_response(),
        Err(GitError::NotEnabled) => not_enabled(),
        Err(GitError::NotRepo) => not_repo(),
        Err(e) => error_response(e),
    }
}

async fn pull(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<i64>,
    body: Option<Json<ScopedRequest>>,
) -> Response {
    let thread_id = body.and_then(|b| b.0.thread_id);
    let (git, path) = match git_target(&state, &user, id, thread_id.as_deref()).await {
        Ok(p) => p,
        Err(r) => return *r,
    };

    match git.pull(path.as_path()).await {
        Ok(()) => StatusCode::NO_CONTENT.into_response(),
        Err(GitError::NotEnabled) => not_enabled(),
        Err(GitError::NotRepo) => not_repo(),
        Err(e) => error_response(e),
    }
}

async fn pull_branch(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<i64>,
    Json(req): Json<PullBranchRequest>,
) -> Response {
    let name = req.name.trim();
    if name.is_empty() {
        return (
            StatusCode::BAD_REQUEST,
            Json(crate::api::ApiError::new("branch name is required")),
        )
            .into_response();
    }
    let (git, path) = match git_target(&state, &user, id, req.thread_id.as_deref()).await {
        Ok(p) => p,
        Err(r) => return *r,
    };

    match git.pull_branch(path.as_path(), name).await {
        Ok(()) => StatusCode::NO_CONTENT.into_response(),
        Err(GitError::NotEnabled) => not_enabled(),
        Err(GitError::NotRepo) => not_repo(),
        Err(e) => error_response(e),
    }
}

async fn push(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<i64>,
    body: Option<Json<ScopedRequest>>,
) -> Response {
    let thread_id = body.and_then(|b| b.0.thread_id);
    let (git, path) = match git_target(&state, &user, id, thread_id.as_deref()).await {
        Ok(p) => p,
        Err(r) => return *r,
    };

    match git.push(path.as_path()).await {
        Ok(()) => StatusCode::NO_CONTENT.into_response(),
        Err(GitError::NotEnabled) => not_enabled(),
        Err(GitError::NotRepo) => not_repo(),
        Err(e) => error_response(e),
    }
}

async fn list_worktrees(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<i64>,
    Query(q): Query<RepoQuery>,
) -> Response {
    let (git, path) = match git_target(&state, &user, id, q.thread_id.as_deref()).await {
        Ok(p) => p,
        Err(r) => return *r,
    };

    match git.worktrees(path.as_path(), q.force).await {
        Ok(worktrees) => Json(worktrees).into_response(),
        Err(GitError::NotEnabled) => not_enabled(),
        Err(GitError::NotRepo) => not_repo(),
        Err(e) => error_response(e),
    }
}

async fn create_worktree(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<i64>,
    Json(req): Json<CreateWorktreeRequest>,
) -> Response {
    let name = req.name.trim();
    let base = req.base.trim();
    if name.is_empty() {
        return (
            StatusCode::BAD_REQUEST,
            Json(crate::api::ApiError::new("worktree name is required")),
        )
            .into_response();
    }
    if base.is_empty() {
        return (
            StatusCode::BAD_REQUEST,
            Json(crate::api::ApiError::new("base branch is required")),
        )
            .into_response();
    }
    let (git, path) = match git_target(&state, &user, id, req.thread_id.as_deref()).await {
        Ok(p) => p,
        Err(r) => return *r,
    };

    match git
        .create_worktree(path.as_path(), name, base, req.new_branch)
        .await
    {
        Ok(w) => (StatusCode::CREATED, Json(w)).into_response(),
        Err(GitError::NotEnabled) => not_enabled(),
        Err(GitError::NotRepo) => not_repo(),
        Err(e) => error_response(e),
    }
}

async fn delete_worktree(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<i64>,
    Json(req): Json<DeleteWorktreeRequest>,
) -> Response {
    let (git, path) = match git_target(&state, &user, id, req.thread_id.as_deref()).await {
        Ok(p) => p,
        Err(r) => return *r,
    };

    match git
        .remove_worktree(path.as_path(), PathBuf::from(&req.worktree_path).as_path())
        .await
    {
        Ok(()) => StatusCode::NO_CONTENT.into_response(),
        Err(GitError::NotEnabled) => not_enabled(),
        Err(GitError::NotRepo) => not_repo(),
        Err(e) => error_response(e),
    }
}

/// Rows returned by the merge-request and issue list endpoints; a sidebar
/// panel only ever shows the first page.
const REMOTE_LIST_PER_PAGE: usize = 20;

/// The git host a repository's remote points at, for the panel's remote
/// sections. `provider` names the host kind so the frontend can gate
/// GitLab-only features today and grow later.
#[derive(Debug, Serialize)]
pub struct RemoteInfoOut {
    pub provider: &'static str,
    pub hostname: String,
    pub project_path: String,
    pub web_url: String,
}

/// Resolve the scoped working directory's git remote to a host and project.
///
/// Runs the same `thread_id` scoping as every other git route: a worktree
/// thread resolves its own checkout's remote. The error is a ready response —
/// `404` when the scope is not a repo, has no usable remote, or the remote is
/// not a supported git host.
pub(crate) async fn remote_project(
    state: &AppState,
    user: &crate::db::UserRow,
    project_id: i64,
    thread_id: Option<&str>,
) -> Result<(crate::git::GitHost, crate::git::RemoteProjectRef), Box<Response>> {
    let (git, path) = git_target(state, user, project_id, thread_id).await?;

    let url = match git.remote_url(path.as_path()).await {
        Ok(url) => url,
        Err(GitError::NotEnabled) => return Err(Box::new(not_enabled())),
        Err(GitError::NotRepo) => return Err(Box::new(not_repo())),
        // A repo without a configured remote — or a remote the command
        // cannot read — means "no git host" as far as the panel cares, so
        // it gets the same 404 the not-GitLab case uses.
        Err(GitError::Other(msg)) => {
            return Err(Box::new(
                (StatusCode::NOT_FOUND, Json(crate::api::ApiError::new(msg))).into_response(),
            ))
        }
        Err(e) => return Err(Box::new(error_response(e))),
    };

    crate::git::detect_remote(&url).ok_or_else(|| {
        Box::new(
            (
                StatusCode::NOT_FOUND,
                Json(crate::api::ApiError::new(
                    "project remote is not a supported git host",
                )),
            )
                .into_response(),
        )
    })
}

fn remote_error(e: crate::git::RemoteError) -> Response {
    match e {
        crate::git::RemoteError::GitLabNotAvailable => (
            StatusCode::NOT_FOUND,
            Json(crate::api::ApiError::new("gitlab cli is not installed")),
        )
            .into_response(),
        crate::git::RemoteError::GitHubNotAvailable => (
            StatusCode::NOT_FOUND,
            Json(crate::api::ApiError::new("github cli is not installed")),
        )
            .into_response(),
        e => (
            e.status_code(),
            Json(crate::api::ApiError::new(e.to_string())),
        )
            .into_response(),
    }
}

/// Describe the repository's git host remote.
///
/// Returns `404` when the scope is not a repository or the remote is not a
/// supported host (GitLab or GitHub).
async fn remote_info(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<i64>,
    Query(q): Query<RepoQuery>,
) -> Response {
    match remote_project(&state, &user, id, q.thread_id.as_deref()).await {
        Ok((host, g)) => Json(RemoteInfoOut {
            provider: host.id(),
            web_url: format!("https://{}/{}", g.hostname, g.project_path),
            hostname: g.hostname,
            project_path: g.project_path,
        })
        .into_response(),
        Err(r) => *r,
    }
}

/// The repo's open merge/pull requests for the sidebar git panel.
async fn merge_requests(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<i64>,
    Query(q): Query<RepoQuery>,
) -> Response {
    let (host, remote) = match remote_project(&state, &user, id, q.thread_id.as_deref()).await {
        Ok(g) => g,
        Err(r) => return *r,
    };

    let result = match host {
        crate::git::GitHost::GitLab => {
            state
                .git_remote
                .gitlab_merge_requests(
                    user.id,
                    &remote.hostname,
                    &remote.project_path,
                    REMOTE_LIST_PER_PAGE,
                )
                .await
        }
        crate::git::GitHost::GitHub => {
            state
                .git_remote
                .github_pull_requests(
                    user.id,
                    &remote.hostname,
                    &remote.project_path,
                    REMOTE_LIST_PER_PAGE,
                )
                .await
        }
    };

    match result {
        Ok(mrs) => Json(mrs).into_response(),
        Err(e) => remote_error(e),
    }
}

/// The repo's open issues for the sidebar git panel.
async fn issues(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<i64>,
    Query(q): Query<RepoQuery>,
) -> Response {
    let (host, remote) = match remote_project(&state, &user, id, q.thread_id.as_deref()).await {
        Ok(g) => g,
        Err(r) => return *r,
    };

    let result = match host {
        crate::git::GitHost::GitLab => {
            state
                .git_remote
                .gitlab_issues(
                    user.id,
                    &remote.hostname,
                    &remote.project_path,
                    REMOTE_LIST_PER_PAGE,
                )
                .await
        }
        crate::git::GitHost::GitHub => {
            state
                .git_remote
                .github_issues(
                    user.id,
                    &remote.hostname,
                    &remote.project_path,
                    REMOTE_LIST_PER_PAGE,
                )
                .await
        }
    };

    match result {
        Ok(issues) => Json(issues).into_response(),
        Err(e) => remote_error(e),
    }
}

/// Find a merge/pull request linked to the project.
///
/// Resolves the project's git remote URL to its host and project. With
/// `branch`, returns the open MR/PR for that source branch. With `iid`,
/// returns the one with that number regardless of state. Returns the summary,
/// `204` when none exists, or an error when the remote is not a supported git
/// host or the host CLI is unavailable.
async fn merge_request_for_branch(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<i64>,
    Query(mut q): Query<MergeRequestQuery>,
) -> Response {
    if q.branch
        .as_deref()
        .map(str::trim)
        .is_some_and(|s| s.is_empty())
    {
        q.branch = None;
    }
    if q.branch.is_none() && q.iid.is_none() {
        return (
            StatusCode::BAD_REQUEST,
            Json(crate::api::ApiError::new("branch or iid is required")),
        )
            .into_response();
    }
    if q.branch.is_some() && q.iid.is_some() {
        return (
            StatusCode::BAD_REQUEST,
            Json(crate::api::ApiError::new(
                "branch and iid cannot both be set",
            )),
        )
            .into_response();
    }

    let (host, remote) = match remote_project(&state, &user, id, None).await {
        Ok(g) => g,
        Err(r) => return *r,
    };

    let result = if let Some(iid) = q.iid {
        match host {
            crate::git::GitHost::GitLab => state
                .git_remote
                .gitlab_merge_request(user.id, &remote.hostname, &remote.project_path, iid)
                .await
                .map(Some),
            crate::git::GitHost::GitHub => state
                .git_remote
                .github_pull_request(user.id, &remote.hostname, &remote.project_path, iid)
                .await
                .map(Some),
        }
    } else {
        let branch = q.branch.as_deref().unwrap_or("");
        match host {
            crate::git::GitHost::GitLab => {
                state
                    .git_remote
                    .gitlab_merge_request_for_branch(
                        user.id,
                        &remote.hostname,
                        &remote.project_path,
                        branch,
                    )
                    .await
            }
            crate::git::GitHost::GitHub => {
                state
                    .git_remote
                    .github_pull_request_for_branch(
                        user.id,
                        &remote.hostname,
                        &remote.project_path,
                        branch,
                    )
                    .await
            }
        }
    };

    match result {
        Ok(Some(mr)) => Json(mr).into_response(),
        Ok(None) => StatusCode::NO_CONTENT.into_response(),
        Err(e) => remote_error(e),
    }
}

fn not_enabled() -> Response {
    (
        StatusCode::NOT_FOUND,
        Json(crate::api::ApiError::new(
            "git support is not enabled on this backend",
        )),
    )
        .into_response()
}

fn not_repo() -> Response {
    (
        StatusCode::NOT_FOUND,
        Json(crate::api::ApiError::new("not a git repository")),
    )
        .into_response()
}

fn error_response(e: GitError) -> Response {
    (
        e.status_code(),
        Json(crate::api::ApiError::new(e.to_string())),
    )
        .into_response()
}
