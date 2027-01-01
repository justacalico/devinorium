//! Authentication API routes: login, logout, `me`, TOTP setup/verify/disable.
//!
//! Registration is now owner-managed via the accounts API.

use axum::extract::State;
use axum::http::StatusCode;
use axum::response::{IntoResponse, Response};
use axum::routing::{post, Router};
use axum::Json;
use serde::{Deserialize, Serialize};

use crate::auth::{self, password, session::CurrentUser, totp};
use crate::AppState;

/// Public (unauthenticated) auth routes.
pub fn router() -> Router<AppState> {
    Router::new()
        .route("/api/auth/login", post(login))
        .route("/api/auth/logout", post(logout))
}

#[derive(Debug, Deserialize)]
pub struct LoginRequest {
    pub username: Option<String>,
    pub password: Option<String>,
    #[serde(default)]
    pub totp: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct LoginResponse {
    pub ok: bool,
    #[serde(default)]
    pub totp_required: bool,
    pub username: String,
    pub token: String,
}

async fn login(State(state): State<AppState>, Json(req): Json<LoginRequest>) -> Response {
    let username = match req.username.as_deref().filter(|s| !s.trim().is_empty()) {
        Some(u) => u,
        None if state.config.is_local_mode() => auth::bootstrap::LOCAL_USERNAME,
        None => {
            return (
                StatusCode::BAD_REQUEST,
                Json(auth_json_err("username is required")),
            )
                .into_response()
        }
    };
    let password = match req.password.as_deref().filter(|s| !s.is_empty()) {
        Some(p) => p,
        None => {
            return (
                StatusCode::BAD_REQUEST,
                Json(auth_json_err("password is required")),
            )
                .into_response()
        }
    };
    // Per-username throttle on top of the per-IP one: rotating source IPs
    // cannot spray guesses at one account faster than this bucket refills.
    // The block runs before argon2 so a dry bucket costs the attacker no
    // verify work and the server no CPU; a targeted sender can throttle a
    // known username, which is the accepted price of stuffing protection
    // on a self-hosted install (the in-memory bucket resets on restart).
    let uname_key = username.trim().to_lowercase();
    if !state
        .rate_limiter
        .check("login-user", &uname_key, 25.0)
        .await
    {
        return (
            StatusCode::TOO_MANY_REQUESTS,
            Json(auth_json_err("rate limited")),
        )
            .into_response();
    }

    // Load user by username. To avoid user-enumeration timing, we always do
    // a dummy hash verify even when the user doesn't exist.
    let user = state.db.get_user_by_username(username).await.ok().flatten();
    let dummy_hash =
        "$argon2id$v=19$m=19456,t=2,p=1$AAAAAAAAAAAAAAAAAAAAAAA$AAAAAAAAAAAAAAAAAAAAAAA";
    let stored = user
        .as_ref()
        .map(|u| u.password_hash.as_str())
        .unwrap_or(dummy_hash);
    let pw_ok = password::verify(password, stored).unwrap_or(false);

    let Some(user) = user else {
        return (
            StatusCode::UNAUTHORIZED,
            Json(auth_json_err("invalid credentials")),
        )
            .into_response();
    };
    if !pw_ok || user.disabled {
        return (
            StatusCode::UNAUTHORIZED,
            Json(auth_json_err("invalid credentials")),
        )
            .into_response();
    }

    // TOTP check.
    if user.totp_enabled {
        let Some(code) = req.totp.as_deref().filter(|c| !c.is_empty()) else {
            return Json(LoginResponse {
                ok: false,
                totp_required: true,
                username: user.username,
                token: String::new(),
            })
            .into_response();
        };
        let secret = user.totp_secret.as_deref().unwrap_or("");
        if !totp::verify(secret, code) {
            return (
                StatusCode::UNAUTHORIZED,
                Json(auth_json_err("invalid totp")),
            )
                .into_response();
        }
    }

    // Create session.
    let sess = match state.db.create_session(user.id, 30, None, None).await {
        Ok(s) => s,
        Err(e) => return crate::api::map_err_internal(e).into_response(),
    };
    let cookie = auth::set_cookie(&sess.token, state.config.secure_cookie);

    let _ = state
        .db
        .audit(Some(user.id), "login", &serde_json::json!({}), None)
        .await;

    (
        [(axum::http::header::SET_COOKIE, cookie)],
        Json(LoginResponse {
            ok: true,
            totp_required: false,
            username: user.username,
            token: sess.token,
        }),
    )
        .into_response()
}

async fn logout(State(state): State<AppState>, req: axum::extract::Request) -> Response {
    for token in [
        auth::session::extract_bearer_token(&req),
        auth::session::extract_cookie_token(&req),
    ]
    .into_iter()
    .flatten()
    {
        let _ = state.db.delete_session(&token).await;
    }
    let cookie = auth::clear_cookie(state.config.secure_cookie);
    (
        [(axum::http::header::SET_COOKIE, cookie)],
        Json(serde_json::json!({"ok": true})),
    )
        .into_response()
}

#[derive(Debug, Serialize)]
pub struct MeResponse {
    pub id: i64,
    pub username: String,
    pub role: String,
    pub is_owner: bool,
    pub totp_enabled: bool,
    pub provider_id: String,
    pub provider_command: String,
    pub default_thread_env_mode: String,
    /// CLI command configured per provider id. Providers absent from the map
    /// use their built-in default command.
    pub provider_commands: std::collections::HashMap<String, String>,
    pub favorite_models: Vec<String>,
    pub isolated_workspaces_enabled: bool,
    pub default_thread_isolation: String,
}

fn me_response(user: crate::db::UserRow) -> MeResponse {
    let provider_commands = user.provider_commands_map();
    let favorite_models = user.favorite_models_vec();
    MeResponse {
        id: user.id,
        username: user.username,
        role: user.role,
        is_owner: user.is_owner,
        totp_enabled: user.totp_enabled,
        provider_id: user.provider_id,
        provider_command: user.provider_command,
        default_thread_env_mode: user.default_thread_env_mode,
        provider_commands,
        favorite_models,
        isolated_workspaces_enabled: user.isolated_workspaces_enabled,
        default_thread_isolation: user.default_thread_isolation,
    }
}

pub async fn me(CurrentUser(user): CurrentUser) -> Response {
    Json(me_response(user)).into_response()
}

#[derive(Debug, Deserialize)]
pub struct UpdateMeRequest {
    #[serde(default)]
    pub provider_id: Option<String>,
    #[serde(default)]
    pub provider_command: Option<String>,
    /// Optional per-provider command overrides, applied on top of the stored
    /// map. An empty command removes the override.
    #[serde(default)]
    pub provider_commands: Option<std::collections::HashMap<String, String>>,
    #[serde(default)]
    pub default_thread_env_mode: Option<String>,
    #[serde(default)]
    pub favorite_models: Option<Vec<String>>,
    #[serde(default)]
    pub isolated_workspaces_enabled: Option<bool>,
    #[serde(default)]
    pub default_thread_isolation: Option<String>,
}

pub async fn update_me(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Json(req): Json<UpdateMeRequest>,
) -> Response {
    // Provider commands execute as the server user; only the owner may set
    // them. Non-owners can still pick which provider a thread uses.
    if !user.is_owner && (req.provider_command.is_some() || req.provider_commands.is_some()) {
        return (StatusCode::FORBIDDEN, Json(auth_json_err("forbidden"))).into_response();
    }

    let provider_id = req
        .provider_id
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());
    if req.provider_id.is_some() && provider_id.is_none() {
        return (
            StatusCode::BAD_REQUEST,
            Json(auth_json_err("provider_id is required")),
        )
            .into_response();
    }

    if let Some(pid) = provider_id {
        match crate::providers::instances::enabled_instance_exists(&state.db, pid).await {
            Ok(true) => {}
            Ok(false) => {
                return (
                    StatusCode::BAD_REQUEST,
                    Json(auth_json_err("unknown or disabled provider instance")),
                )
                    .into_response()
            }
            Err(e) => return crate::api::map_err_internal(e).into_response(),
        }
    }

    let provider_command = req
        .provider_command
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());
    if req.provider_command.is_some() && provider_command.is_none() {
        return (
            StatusCode::BAD_REQUEST,
            Json(auth_json_err("provider_command is required")),
        )
            .into_response();
    }

    let default_thread_env_mode = match req.default_thread_env_mode.as_deref() {
        Some(raw) => {
            let mode = raw.trim();
            if !matches!(mode, "local" | "worktree") {
                return (
                    StatusCode::BAD_REQUEST,
                    Json(auth_json_err("invalid default_thread_env_mode")),
                )
                    .into_response();
            }
            Some(mode.to_string())
        }
        None => None,
    };

    let favorite_models = req.favorite_models.map(|models| {
        models
            .into_iter()
            .map(|model| model.trim().to_string())
            .filter(|model| !model.is_empty())
            .collect::<std::collections::BTreeSet<_>>()
            .into_iter()
            .collect::<Vec<_>>()
    });

    // The provider the command applies to: the requested one, or the current
    // default when only a command update was sent.
    let effective_id = provider_id.unwrap_or(&user.provider_id);

    let mut legacy_command_sync_ids = std::collections::HashSet::new();
    if req.provider_command.is_some() {
        legacy_command_sync_ids.insert(effective_id.to_string());
    }
    if let Some(commands) = &req.provider_commands {
        legacy_command_sync_ids.extend(commands.keys().map(|id| id.trim().to_string()));
    }

    // Build the command-map patch. Explicit entries win; an empty command
    // removes the override (json_patch treats null as key removal).
    let mut patch = serde_json::Map::new();
    if let Some(commands) = &req.provider_commands {
        for (pid, command) in commands {
            let pid = pid.trim();
            match crate::providers::instances::resolve(&state.db, pid).await {
                Ok(Some(_)) => {}
                Ok(None) => {
                    return (
                        StatusCode::BAD_REQUEST,
                        Json(auth_json_err("unknown provider in provider_commands")),
                    )
                        .into_response()
                }
                Err(e) => return crate::api::map_err_internal(e).into_response(),
            }
            let command = command.trim();
            patch.insert(
                pid.to_string(),
                if command.is_empty() {
                    serde_json::Value::Null
                } else {
                    serde_json::Value::String(command.to_string())
                },
            );
        }
    }

    // When the default provider changes without an explicit command, prefer
    // the stored (or newly patched) override for it and fall back to the
    // built-in default command.
    let provider_command = match provider_command {
        Some(c) => Some(c.to_string()),
        None if provider_id.is_some() => {
            let resolved = patch
                .get(effective_id)
                .and_then(|v| v.as_str())
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(String::from)
                .unwrap_or_else(|| {
                    let stored = user.command_for_provider(effective_id);
                    if stored.is_empty() {
                        crate::providers::default_command(effective_id).to_string()
                    } else {
                        stored
                    }
                });
            Some(resolved)
        }
        None => None,
    };

    if let Some(command) = &provider_command {
        // Keep the map in sync with the legacy column so the default
        // provider's command is recorded under its own id.
        patch.insert(
            effective_id.to_string(),
            serde_json::Value::String(command.clone()),
        );
        // Preserve the outgoing provider's command under its own id so a
        // custom binary path is not lost when the default provider changes.
        if provider_id.is_some() && effective_id != user.provider_id {
            let outgoing = user.provider_command.trim();
            if !outgoing.is_empty() {
                patch.insert(
                    user.provider_id.clone(),
                    serde_json::Value::String(outgoing.to_string()),
                );
            }
        }
    }

    if provider_id.is_some()
        || provider_command.is_some()
        || !patch.is_empty()
        || default_thread_env_mode.is_some()
        || favorite_models.is_some()
    {
        if let Err(e) = state
            .db
            .update_user_settings(
                user.id,
                provider_id,
                provider_command.as_deref(),
                &patch,
                default_thread_env_mode.as_deref(),
                favorite_models.as_deref(),
            )
            .await
        {
            return crate::api::map_err_internal(e).into_response();
        }
        if user.is_owner {
            for (pid, value) in &patch {
                if !legacy_command_sync_ids.contains(pid) {
                    continue;
                }
                if crate::providers::drivers::driver_for_legacy_instance(pid).is_none() {
                    continue;
                }
                let command = value
                    .as_str()
                    .map(str::trim)
                    .filter(|command| !command.is_empty())
                    .unwrap_or_else(|| crate::providers::default_command(pid));
                match state.db.set_provider_instance_command(pid, command).await {
                    Ok(true) => {
                        let _ = state
                            .db
                            .audit(
                                Some(user.id),
                                "provider_instance.update",
                                &serde_json::json!({
                                    "id": pid,
                                    "source": "legacy_provider_command",
                                }),
                                None,
                            )
                            .await;
                    }
                    Ok(false) => {}
                    Err(e) => return crate::api::map_err_internal(e).into_response(),
                }
            }
        }
        // The stored probe result belongs to the previous launch; drop it so
        // the next provider list re-checks the new one.
        for pid in legacy_command_sync_ids.iter().chain(patch.keys()) {
            if let Ok(Some(instance)) = crate::providers::instances::resolve(&state.db, pid).await {
                state.provider_status.invalidate_instance(&instance);
            }
        }
    }

    if req.isolated_workspaces_enabled == Some(true) {
        if let Err(message) = crate::api::isolated::prepare_enable(&state, &user).await {
            return (
                StatusCode::BAD_REQUEST,
                Json(auth_json_err(&message)),
            )
                .into_response();
        }
    }
    let default_thread_isolation = match req.default_thread_isolation.as_deref() {
        Some(raw) => {
            let mode = raw.trim();
            if !matches!(mode, "host" | "isolated") {
                return (
                    StatusCode::BAD_REQUEST,
                    Json(auth_json_err("invalid default_thread_isolation")),
                )
                    .into_response();
            }
            let enabling = req.isolated_workspaces_enabled.unwrap_or(user.isolated_workspaces_enabled);
            if mode == "isolated" && !enabling {
                return (
                    StatusCode::BAD_REQUEST,
                    Json(auth_json_err(crate::isolated_workspace::DISABLED)),
                )
                    .into_response();
            }
            Some(mode)
        }
        None => None,
    };
    if req.isolated_workspaces_enabled.is_some() || default_thread_isolation.is_some() {
        if let Err(e) = state
            .db
            .set_isolated_workspaces(
                user.id,
                req.isolated_workspaces_enabled,
                default_thread_isolation,
            )
            .await
        {
            return crate::api::map_err_internal(e).into_response();
        }
    }

    let user = match state.db.get_user_by_id(user.id).await {
        Ok(Some(u)) => u,
        Ok(None) => {
            return (StatusCode::NOT_FOUND, Json(auth_json_err("user not found"))).into_response();
        }
        Err(e) => return crate::api::map_err_internal(e).into_response(),
    };
    Json(me_response(user)).into_response()
}

#[derive(Debug, Serialize)]
pub struct TotpSetupResponse {
    pub otpauth_uri: String,
    pub secret: String,
}

/// Proof required before changing TOTP enrollment: the current TOTP code, or
/// the account password when it has a real one. Accounts with neither (the
/// bundled passwordless `local` account with no TOTP yet) pass without proof.
#[derive(Debug, Deserialize, Default)]
pub struct TotpProofRequest {
    pub password: Option<String>,
    pub code: Option<String>,
}

fn totp_proof_satisfied(user: &crate::db::UserRow, req: Option<&TotpProofRequest>) -> bool {
    if !user.totp_enabled && user.password_hash == crate::auth::bootstrap::LOCAL_PASSWORD_SENTINEL {
        return true;
    }
    let Some(req) = req else { return false };
    if user.totp_enabled {
        if let (Some(secret), Some(code)) = (user.totp_secret.as_deref(), req.code.as_deref()) {
            if totp::verify(secret, code) {
                return true;
            }
        }
    }
    if let Some(pw) = req.password.as_deref() {
        if password::verify(pw, &user.password_hash).unwrap_or(false) {
            return true;
        }
    }
    false
}

fn totp_proof_denied() -> Response {
    (
        StatusCode::UNAUTHORIZED,
        Json(auth_json_err("current password or TOTP code required")),
    )
        .into_response()
}

/// Begin TOTP enrollment. Returns the secret + otpauth URI. The secret is
/// staged as pending and is NOT enabled until verified with a valid code via
/// `/totp/verify`, so an existing factor keeps working in the meantime.
pub async fn totp_setup(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    body: Option<Json<TotpProofRequest>>,
) -> Response {
    if !totp_proof_satisfied(&user, body.as_ref().map(|Json(r)| r)) {
        return totp_proof_denied();
    }
    let setup = match totp::generate("devinorium", &user.username) {
        Ok(s) => s,
        Err(e) => return crate::api::map_err_internal(e).into_response(),
    };
    // Store the pending secret (not yet enabled) so verify can confirm it.
    if let Err(e) = state
        .db
        .set_totp_pending(user.id, Some(setup.secret_base32.clone()))
        .await
    {
        return crate::api::map_err_internal(e).into_response();
    }
    Json(TotpSetupResponse {
        otpauth_uri: setup.otpauth_uri,
        secret: setup.secret_base32,
    })
    .into_response()
}

#[derive(Debug, Deserialize)]
pub struct TotpVerifyRequest {
    pub code: String,
}

pub async fn totp_verify(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Json(req): Json<TotpVerifyRequest>,
) -> Response {
    let secret = match user.totp_pending_secret {
        Some(ref s) => s.clone(),
        None => {
            return (
                StatusCode::BAD_REQUEST,
                Json(auth_json_err("no pending totp setup")),
            )
                .into_response();
        }
    };
    if !totp::verify(&secret, &req.code) {
        return (
            StatusCode::UNAUTHORIZED,
            Json(auth_json_err("invalid totp code")),
        )
            .into_response();
    }
    if let Err(e) = state.db.set_totp(user.id, Some(secret), true).await {
        return crate::api::map_err_internal(e).into_response();
    }
    let _ = state
        .db
        .audit(Some(user.id), "totp.enable", &serde_json::json!({}), None)
        .await;
    Json(serde_json::json!({"ok": true})).into_response()
}

pub async fn totp_disable(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    body: Option<Json<TotpProofRequest>>,
) -> Response {
    if !totp_proof_satisfied(&user, body.as_ref().map(|Json(r)| r)) {
        return totp_proof_denied();
    }
    if state.config.is_local_mode()
        && user.username == crate::auth::bootstrap::LOCAL_USERNAME
        && state
            .db
            .get_local_webui()
            .await
            .map(|(enabled, _)| enabled)
            .unwrap_or(false)
    {
        return (
            StatusCode::CONFLICT,
            Json(auth_json_err(
                "disable the web UI before disabling two-factor authentication",
            )),
        )
            .into_response();
    }
    if let Err(e) = state.db.set_totp(user.id, None, false).await {
        return crate::api::map_err_internal(e).into_response();
    }
    let _ = state
        .db
        .audit(Some(user.id), "totp.disable", &serde_json::json!({}), None)
        .await;
    Json(serde_json::json!({"ok": true})).into_response()
}

fn auth_json_err(msg: &str) -> serde_json::Value {
    serde_json::json!({ "error": msg })
}

#[derive(Debug, Deserialize)]
pub struct ChangePasswordRequest {
    pub current_password: Option<String>,
    pub new_password: Option<String>,
}

/// `PATCH /api/auth/me/password` — change the caller's own password. Requires
/// the current password. The passwordless bundled `local` account may set its
/// first password without one; the desktop app uses that credential to protect
/// its optional LAN web UI. Every session is revoked, so browser clients must
/// log in again.
pub async fn change_password(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Json(req): Json<ChangePasswordRequest>,
) -> Response {
    let first_local_password = state.config.is_local_mode()
        && user.password_hash == crate::auth::bootstrap::LOCAL_PASSWORD_SENTINEL
        && user.username == crate::auth::bootstrap::LOCAL_USERNAME;
    let current = match req.current_password.as_deref().filter(|s| !s.is_empty()) {
        Some(p) => p,
        None if first_local_password => "",
        None => {
            return (
                StatusCode::BAD_REQUEST,
                Json(auth_json_err("current password is required")),
            )
                .into_response()
        }
    };
    let new_password = match req.new_password.as_deref().filter(|s| !s.is_empty()) {
        Some(p) => p,
        None => {
            return (
                StatusCode::BAD_REQUEST,
                Json(auth_json_err("new password is required")),
            )
                .into_response()
        }
    };
    if !password::is_valid(new_password) {
        return (
            StatusCode::BAD_REQUEST,
            Json(auth_json_err("password must be 12-1024 characters")),
        )
            .into_response();
    }
    if !first_local_password && !password::verify(current, &user.password_hash).unwrap_or(false) {
        return (
            StatusCode::UNAUTHORIZED,
            Json(auth_json_err("current password is incorrect")),
        )
            .into_response();
    }
    let hash = match password::hash(new_password) {
        Ok(h) => h,
        Err(e) => return crate::api::map_err_internal(e).into_response(),
    };
    if let Err(e) = state.db.set_user_password(user.id, hash).await {
        return crate::api::map_err_internal(e).into_response();
    }
    if let Err(e) = state.db.delete_user_sessions(user.id).await {
        return crate::api::map_err_internal(e).into_response();
    }
    let _ = state
        .db
        .audit(
            Some(user.id),
            "user.password_change",
            &serde_json::json!({}),
            None,
        )
        .await;
    Json(serde_json::json!({"ok": true})).into_response()
}
