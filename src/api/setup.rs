use axum::extract::State;
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::routing::{get, post, put, Router};
use axum::Json;
use rand::RngCore;
use serde::{Deserialize, Serialize};

use crate::api::{map_err_internal, ApiError};
use crate::auth::{password, session::CurrentUser};
use crate::config::ServerConfigValues;
use crate::db::NewUser;
use crate::AppState;

const SETUP_COMPLETE_KEY: &str = "setup_complete";
const BROWSER_BINARY_KEY: &str = "browser_binary";
const OWNER_RECOVERY_FILE_NAME: &str = "owner-recovery-code";

pub fn public_router() -> Router<AppState> {
    Router::new()
        .route("/api/setup", get(status))
        .route("/api/setup/status", get(status))
        .route("/api/setup/owner", post(create_owner))
        .route("/api/setup/recover-owner", post(recover_owner))
}

pub fn protected_router() -> Router<AppState> {
    Router::new()
        .route("/api/setup/complete", post(complete))
        .route("/api/server/config", get(get_config))
        .route("/api/server/config", put(save_config))
}

#[derive(Debug, Serialize)]
pub struct SetupStatus {
    pub setup_required: bool,
    pub setup_completed: bool,
    pub needs_owner_account: bool,
    pub needs_configuration: bool,
    pub owner_exists: bool,
    pub legacy_imported: bool,
    pub legacy_env_detected: bool,
    pub legacy_database_copied: bool,
    pub legacy_database_path: Option<String>,
    pub owner_recovery_available: bool,
    pub username_required: bool,
}

async fn setup_status(state: &AppState) -> anyhow::Result<SetupStatus> {
    let users = state.db.count_interactive_users().await?;
    let complete = state
        .db
        .get_server_setting(SETUP_COMPLETE_KEY)
        .await?
        .as_deref()
        == Some("1");
    let unmanaged = state.config.dev_mode || state.config.is_local_mode();
    let needs_owner_account = users == 0;
    let needs_configuration = !complete;
    let setup_required = !unmanaged && (needs_owner_account || needs_configuration);
    let migration = if setup_required {
        state.config.legacy_migration()
    } else {
        None
    };
    Ok(SetupStatus {
        setup_required,
        setup_completed: unmanaged || complete,
        needs_owner_account: !unmanaged && needs_owner_account,
        needs_configuration: !unmanaged && needs_configuration,
        owner_exists: users > 0,
        legacy_imported: migration.is_some(),
        legacy_env_detected: migration
            .as_ref()
            .is_some_and(|m| m.env_file_found || !m.imported_keys.is_empty()),
        legacy_database_copied: migration
            .as_ref()
            .is_some_and(|m| m.database_copied_from.is_some()),
        legacy_database_path: migration
            .and_then(|m| m.database_copied_from)
            .map(|p| p.display().to_string()),
        owner_recovery_available: setup_required
            && owner_recovery_path(&state.config).is_some_and(|p| p.is_file()),
        username_required: !state.config.is_local_mode(),
    })
}

async fn status(State(state): State<AppState>) -> Response {
    match setup_status(&state).await {
        Ok(status) => Json(status).into_response(),
        Err(e) => map_err_internal(e).into_response(),
    }
}

#[derive(Debug, Deserialize)]
pub struct CreateOwnerRequest {
    pub username: Option<String>,
    pub password: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct CreateOwnerResponse {
    pub ok: bool,
    pub username: String,
    pub token: String,
}

async fn create_owner(
    State(state): State<AppState>,
    Json(req): Json<CreateOwnerRequest>,
) -> Response {
    if state.config.dev_mode || state.config.is_local_mode() {
        return (
            StatusCode::CONFLICT,
            Json(ApiError::new("setup is not required")),
        )
            .into_response();
    }
    match state.db.count_interactive_users().await {
        Ok(0) => {}
        Ok(_) => {
            return (
                StatusCode::CONFLICT,
                Json(ApiError::new("an owner already exists")),
            )
                .into_response()
        }
        Err(e) => return map_err_internal(e).into_response(),
    }

    let username = req.username.as_deref().map(str::trim).unwrap_or_default();
    let password = req.password.as_deref().unwrap_or_default();
    if !crate::api::accounts::is_valid_username(username) {
        return (
            StatusCode::BAD_REQUEST,
            Json(ApiError::new(
                "username must be 3-32 characters and contain only alphanumeric, _, -, or .",
            )),
        )
            .into_response();
    }
    if !password::is_valid(password) {
        return (
            StatusCode::BAD_REQUEST,
            Json(ApiError::new("password must be 12-1024 characters")),
        )
            .into_response();
    }
    let hash = match password::hash(password) {
        Ok(hash) => hash,
        Err(e) => return map_err_internal(e).into_response(),
    };
    let user = match state
        .db
        .create_user(NewUser {
            username: username.to_string(),
            password_hash: hash,
            is_owner: true,
        })
        .await
    {
        Ok(user) => user,
        Err(e) => return map_err_internal(e).into_response(),
    };
    let session = match state.db.create_session(user.id, 30, None, None).await {
        Ok(session) => session,
        Err(e) => return map_err_internal(e).into_response(),
    };
    let cookie = crate::auth::set_cookie(&session.token, state.config.secure_cookie);
    let _ = state
        .db
        .audit(
            Some(user.id),
            "setup.owner_created",
            &serde_json::json!({"username": user.username}),
            None,
        )
        .await;
    (
        [(axum::http::header::SET_COOKIE, cookie)],
        Json(CreateOwnerResponse {
            ok: true,
            username: user.username,
            token: session.token,
        }),
    )
        .into_response()
}

fn owner_recovery_path(config: &crate::config::Config) -> Option<std::path::PathBuf> {
    config
        .data_dir()
        .map(|dir| dir.join(OWNER_RECOVERY_FILE_NAME))
}

/// Keep a one-time owner recovery code on disk while setup is incomplete.
/// Only someone who can already read the server data directory can use it,
/// which makes it suitable for repairing a migrated install without opening
/// an unauthenticated remote account-creation path.
pub async fn sync_owner_recovery_file(
    db: &crate::db::Db,
    config: &crate::config::Config,
) -> anyhow::Result<()> {
    let Some(path) = owner_recovery_path(config) else {
        return Ok(());
    };
    let unmanaged = config.dev_mode || config.is_local_mode();
    let complete = db.get_server_setting(SETUP_COMPLETE_KEY).await?.as_deref() == Some("1");
    let needed = !unmanaged && (db.count_interactive_users().await? == 0 || !complete);
    if !needed {
        if path.exists() {
            std::fs::remove_file(&path)?;
        }
        return Ok(());
    }
    if path.exists() {
        return Ok(());
    }
    let mut bytes = [0u8; 32];
    rand::thread_rng().fill_bytes(&mut bytes);
    std::fs::write(&path, hex::encode(bytes))?;
    crate::config::private_file(&path);
    Ok(())
}

fn remove_owner_recovery_file(config: &crate::config::Config) {
    if let Some(path) = owner_recovery_path(config) {
        let _ = std::fs::remove_file(path);
    }
}

#[derive(Debug, Deserialize)]
pub struct RecoverOwnerRequest {
    pub username: Option<String>,
    pub password: Option<String>,
    pub recovery_code: Option<String>,
}

async fn recover_owner(
    State(state): State<AppState>,
    Json(req): Json<RecoverOwnerRequest>,
) -> Response {
    if state.config.dev_mode || state.config.is_local_mode() {
        return (
            StatusCode::CONFLICT,
            Json(ApiError::new("setup is not required")),
        )
            .into_response();
    }
    match setup_status(&state).await {
        Ok(status) if status.setup_required => {}
        Ok(_) => {
            return (
                StatusCode::CONFLICT,
                Json(ApiError::new("setup is already complete")),
            )
                .into_response()
        }
        Err(e) => return map_err_internal(e).into_response(),
    }

    let expected =
        owner_recovery_path(&state.config).and_then(|path| std::fs::read_to_string(path).ok());
    let supplied = req.recovery_code.as_deref().unwrap_or_default();
    if expected
        .as_deref()
        .map(str::trim)
        .is_none_or(|expected| !password::ct_eq(expected.as_bytes(), supplied.trim().as_bytes()))
    {
        return (
            StatusCode::UNAUTHORIZED,
            Json(ApiError::new("invalid recovery code")),
        )
            .into_response();
    }

    let username = req.username.as_deref().map(str::trim).unwrap_or_default();
    let password = req.password.as_deref().unwrap_or_default();
    if !crate::api::accounts::is_valid_username(username) {
        return (
            StatusCode::BAD_REQUEST,
            Json(ApiError::new(
                "username must be 3-32 characters and contain only alphanumeric, _, -, or .",
            )),
        )
            .into_response();
    }
    if !password::is_valid(password) {
        return (
            StatusCode::BAD_REQUEST,
            Json(ApiError::new("password must be 12-1024 characters")),
        )
            .into_response();
    }
    let hash = match password::hash(password) {
        Ok(hash) => hash,
        Err(e) => return map_err_internal(e).into_response(),
    };

    let user = match state.db.get_user_by_username(username).await {
        Ok(Some(existing)) => {
            if let Err(e) = state.db.set_user_password(existing.id, hash).await {
                return map_err_internal(e).into_response();
            }
            if !existing.is_owner {
                if let Err(e) = state.db.set_user_owner(existing.id, true).await {
                    return map_err_internal(e).into_response();
                }
            }
            if let Err(e) = state.db.delete_user_sessions(existing.id).await {
                return map_err_internal(e).into_response();
            }
            existing
        }
        Ok(None) => match state
            .db
            .create_user(NewUser {
                username: username.to_string(),
                password_hash: hash,
                is_owner: true,
            })
            .await
        {
            Ok(user) => user,
            Err(e) => return map_err_internal(e).into_response(),
        },
        Err(e) => return map_err_internal(e).into_response(),
    };

    let session = match state.db.create_session(user.id, 30, None, None).await {
        Ok(session) => session,
        Err(e) => return map_err_internal(e).into_response(),
    };
    remove_owner_recovery_file(&state.config);
    let cookie = crate::auth::set_cookie(&session.token, state.config.secure_cookie);
    let _ = state
        .db
        .audit(
            Some(user.id),
            "setup.owner_recovered",
            &serde_json::json!({"username": username}),
            None,
        )
        .await;
    (
        [(axum::http::header::SET_COOKIE, cookie)],
        Json(CreateOwnerResponse {
            ok: true,
            username: username.to_string(),
            token: session.token,
        }),
    )
        .into_response()
}

#[derive(Debug, Deserialize)]
pub struct CompleteSetupRequest {
    #[serde(default)]
    pub config: Option<ServerConfigRequest>,
}

async fn complete(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Json(req): Json<CompleteSetupRequest>,
) -> Response {
    if !user.is_owner {
        return (StatusCode::FORBIDDEN, Json(ApiError::new("forbidden"))).into_response();
    }
    let mut restart_required = false;
    if let Some(config) = req.config {
        match persist_config(&state, &user, config).await {
            Ok(required) => restart_required = required,
            Err(response) => return response,
        }
    }
    if let Err(e) = state.db.set_server_setting(SETUP_COMPLETE_KEY, "1").await {
        return map_err_internal(e).into_response();
    }
    remove_owner_recovery_file(&state.config);
    let _ = state
        .db
        .audit(
            Some(user.id),
            "setup.completed",
            &serde_json::json!({}),
            None,
        )
        .await;
    Json(serde_json::json!({"ok": true, "restart_required": restart_required})).into_response()
}

#[derive(Debug, Clone, Deserialize)]
pub struct ServerConfigRequest {
    pub host: Option<String>,
    pub port: Option<u16>,
    pub default_model: Option<String>,
    pub trust_proxy: Option<bool>,
    pub max_body_bytes: Option<usize>,
    pub secure_cookie: Option<bool>,
    pub allowed_origin: Option<String>,
    pub push_contact: Option<String>,
    #[serde(default, deserialize_with = "explicit_nullable_string")]
    pub browser_binary_path: Option<Option<String>>,
}

fn explicit_nullable_string<'de, D>(deserializer: D) -> Result<Option<Option<String>>, D::Error>
where
    D: serde::Deserializer<'de>,
{
    Option::<String>::deserialize(deserializer).map(Some)
}

#[derive(Debug, Serialize)]
pub struct ServerConfigResponse {
    pub host: String,
    pub port: u16,
    pub default_model: String,
    pub trust_proxy: bool,
    pub max_body_bytes: usize,
    pub secure_cookie: bool,
    pub allowed_origin: Option<String>,
    pub push_contact: String,
    pub browser_binary_path: Option<String>,
    pub data_dir: Option<String>,
    pub setup_completed: bool,
}

async fn config_response(state: &AppState) -> anyhow::Result<ServerConfigResponse> {
    let values = state.config.server_config_values();
    let browser_binary = state
        .db
        .get_server_setting(BROWSER_BINARY_KEY)
        .await?
        .filter(|v| !v.trim().is_empty());
    Ok(ServerConfigResponse {
        host: values.host,
        port: values.port,
        default_model: values.default_model,
        trust_proxy: values.trust_proxy,
        max_body_bytes: values.max_body_bytes,
        secure_cookie: values.secure_cookie,
        allowed_origin: values.allowed_origin,
        push_contact: values.push_contact,
        browser_binary_path: browser_binary,
        data_dir: state.config.data_dir().map(|p| p.display().to_string()),
        setup_completed: state
            .db
            .get_server_setting(SETUP_COMPLETE_KEY)
            .await?
            .as_deref()
            == Some("1"),
    })
}

async fn get_config(State(state): State<AppState>, CurrentUser(user): CurrentUser) -> Response {
    if !user.is_owner {
        return (StatusCode::FORBIDDEN, Json(ApiError::new("forbidden"))).into_response();
    }
    match config_response(&state).await {
        Ok(config) => Json(config).into_response(),
        Err(e) => map_err_internal(e).into_response(),
    }
}

fn bad(message: &'static str) -> Response {
    (StatusCode::BAD_REQUEST, Json(ApiError::new(message))).into_response()
}

fn valid_origin(value: &str) -> bool {
    let Ok(url) = reqwest::Url::parse(value) else {
        return false;
    };
    matches!(url.scheme(), "http" | "https")
        && !url.host_str().unwrap_or_default().is_empty()
        && matches!(url.path(), "" | "/")
        && url.query().is_none()
        && url.fragment().is_none()
}

#[allow(clippy::result_large_err)]
async fn persist_config(
    state: &AppState,
    user: &crate::db::UserRow,
    req: ServerConfigRequest,
) -> Result<bool, Response> {
    let current = state.config.server_config_values();
    let host = req
        .host
        .as_deref()
        .map(str::trim)
        .filter(|v| !v.is_empty())
        .unwrap_or(&current.host)
        .to_string();
    if host.chars().any(char::is_whitespace) {
        return Err(bad("host cannot contain whitespace"));
    }
    let port = req.port.unwrap_or(current.port);
    if port == 0 {
        return Err(bad("port must be between 1 and 65535"));
    }
    let default_model = req
        .default_model
        .as_deref()
        .map(str::trim)
        .filter(|v| !v.is_empty())
        .unwrap_or(&current.default_model)
        .to_string();
    if default_model.is_empty() {
        return Err(bad("default model is required"));
    }
    let max_body_bytes = req.max_body_bytes.unwrap_or(current.max_body_bytes);
    if !(1024 * 1024..=1024 * 1024 * 1024).contains(&max_body_bytes) {
        return Err(bad("max body size must be between 1 MiB and 1 GiB"));
    }
    let allowed_origin = match req.allowed_origin.as_deref().map(str::trim) {
        None => current.allowed_origin.clone(),
        Some("") => None,
        Some(value) if valid_origin(value) => Some(value.trim_end_matches('/').to_string()),
        Some(_) => {
            return Err(bad(
                "allowed origin must be an http or https origin without a path",
            ))
        }
    };
    let push_contact = req
        .push_contact
        .as_deref()
        .map(str::trim)
        .filter(|v| !v.is_empty())
        .unwrap_or(&current.push_contact)
        .to_string();
    if !push_contact.starts_with("mailto:") && !push_contact.starts_with("https:") {
        return Err(bad("push contact must be a mailto: or https: URI"));
    }

    let values = ServerConfigValues {
        host,
        port,
        default_model,
        trust_proxy: req.trust_proxy.unwrap_or(current.trust_proxy),
        max_body_bytes,
        secure_cookie: req.secure_cookie.unwrap_or(current.secure_cookie),
        allowed_origin,
        push_contact,
    };
    let restart_required = values.host != current.host
        || values.port != current.port
        || values.default_model != current.default_model
        || values.trust_proxy != current.trust_proxy
        || values.max_body_bytes != current.max_body_bytes
        || values.secure_cookie != current.secure_cookie
        || values.allowed_origin != current.allowed_origin
        || values.push_contact != current.push_contact;
    if let Err(e) = state.config.save_server_config(values) {
        return Err(map_err_internal(e).into_response());
    }

    if let Some(browser_binary) = req.browser_binary_path {
        let value = browser_binary
            .as_deref()
            .map(str::trim)
            .filter(|v| !v.is_empty());
        if let Err(e) = state.db.set_browser_binary(value).await {
            return Err(map_err_internal(e).into_response());
        }
    }

    let _ = state
        .db
        .audit(
            Some(user.id),
            "server.configured",
            &serde_json::json!({"restart_required": restart_required}),
            None,
        )
        .await;
    Ok(restart_required)
}

async fn save_config(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Json(req): Json<ServerConfigRequest>,
) -> Response {
    if !user.is_owner {
        return (StatusCode::FORBIDDEN, Json(ApiError::new("forbidden"))).into_response();
    }
    match persist_config(&state, &user, req).await {
        Ok(restart_required) => {
            Json(serde_json::json!({"ok": true, "restart_required": restart_required}))
                .into_response()
        }
        Err(response) => response,
    }
}
