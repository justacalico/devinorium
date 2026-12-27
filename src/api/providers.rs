//! Provider API routes: list configured providers, test a command, and
//! report version information for the current user's provider.

use axum::extract::State;
use axum::response::{IntoResponse, Response};
use axum::routing::{get, post, Router};
use axum::Json;
use futures::StreamExt;
use serde::{Deserialize, Serialize};

use crate::auth::session::CurrentUser;
use crate::providers;
use crate::providers::status::ProviderStatus;
use crate::AppState;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/api/providers", get(list))
        .route("/api/providers/version", get(version))
        .route("/api/providers/health", post(health))
}

/// One instance entry in `GET /api/providers`, kept as the compatibility
/// alias for `/api/provider-instances`.
#[derive(Debug, Serialize)]
pub struct ProviderEntry {
    pub id: String,
    pub name: String,
    pub driver: String,
    pub display_name: String,
    pub enabled: bool,
    pub capabilities: crate::providers::drivers::ProviderCapabilities,
    #[serde(flatten)]
    pub status: ProviderStatus,
}

async fn list(State(state): State<AppState>, CurrentUser(user): CurrentUser) -> Response {
    let rows = match state.db.list_provider_instances().await {
        Ok(rows) => rows,
        Err(e) => return crate::api::map_err_internal(e).into_response(),
    };
    let probes = rows
        .into_iter()
        .filter(|row| user.is_owner || row.enabled)
        .map(|row| {
            let state = &state;
            async move {
                match crate::providers::instances::ProviderInstance::from_row(&row) {
                    Ok(instance) => {
                        let status = if instance.enabled {
                            state.provider_status.status_for_instance(&instance).await
                        } else {
                            ProviderStatus {
                                installed: false,
                                version: None,
                                status: "disabled",
                                message: Some("instance is disabled".into()),
                            }
                        };
                        let capabilities = instance.capabilities();
                        ProviderEntry {
                            id: instance.id,
                            name: instance.display_name.clone(),
                            driver: instance.driver,
                            display_name: instance.display_name,
                            enabled: instance.enabled,
                            capabilities,
                            status,
                        }
                    }
                    Err(e) => ProviderEntry {
                        id: row.id.clone(),
                        name: row.display_name.clone(),
                        driver: row.driver.clone(),
                        display_name: row.display_name.clone(),
                        enabled: row.enabled,
                        capabilities: crate::providers::drivers::capabilities_for_driver(
                            &row.driver,
                        )
                        .unwrap_or_else(
                            crate::providers::drivers::ProviderCapabilities::conservative,
                        ),
                        status: ProviderStatus {
                            installed: false,
                            version: None,
                            status: "error",
                            message: Some(e.to_string()),
                        },
                    },
                }
            }
        });
    let entries = futures::stream::iter(probes)
        .buffered(8)
        .collect::<Vec<_>>()
        .await;
    axum::Json(entries).into_response()
}

#[derive(Debug, Serialize)]
pub struct ProviderVersionResponse {
    pub provider_id: String,
    pub provider_name: String,
    pub installed_version: Option<String>,
    pub latest_version: Option<String>,
    pub update_available: bool,
}

#[derive(Debug, Deserialize)]
pub struct VersionQuery {
    /// Provider to report versions for. Defaults to the user's configured
    /// provider.
    pub provider: Option<String>,
}

/// Report the installed and latest versions for a provider. Best effort:
/// when the binary or the update manifest is unreachable the corresponding
/// fields are null.
async fn version(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    axum::extract::Query(query): axum::extract::Query<VersionQuery>,
) -> Response {
    let provider_id = query
        .provider
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(&user.provider_id);
    match providers::instances::enabled_instance_exists(&state.db, provider_id).await {
        Ok(true) => {}
        Ok(false) => {
            return (
                axum::http::StatusCode::BAD_REQUEST,
                Json(crate::api::ApiError::new(
                    "unknown or disabled provider instance",
                )),
            )
                .into_response()
        }
        Err(e) => return crate::api::map_err_internal(e).into_response(),
    }
    let provider = match state.provider_for(&user, provider_id).await {
        Ok(provider) => provider,
        Err(e) => {
            return (
                axum::http::StatusCode::BAD_REQUEST,
                Json(crate::api::ApiError::new(e.to_string())),
            )
                .into_response()
        }
    };
    let info = provider.version_info().await;
    let update_available = info.update_available();
    Json(ProviderVersionResponse {
        provider_id: provider.id().to_string(),
        provider_name: provider.name().to_string(),
        installed_version: info.installed,
        latest_version: info.latest,
        update_available,
    })
    .into_response()
}

#[derive(Debug, Deserialize)]
pub struct HealthRequest {
    pub provider_id: Option<String>,
    pub command: Option<String>,
}

async fn health(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Json(req): Json<HealthRequest>,
) -> Response {
    // The command is spawned on the host; only the owner may probe binaries.
    if !user.is_owner {
        return (
            axum::http::StatusCode::FORBIDDEN,
            Json(crate::api::ApiError::new("forbidden")),
        )
            .into_response();
    }

    let provider_id = req.provider_id.as_deref().unwrap_or("").trim();
    let command = req.command.as_deref().unwrap_or("").trim();

    if provider_id.is_empty() || command.is_empty() {
        return (
            axum::http::StatusCode::BAD_REQUEST,
            Json(crate::api::ApiError::new(
                "provider_id and command are required",
            )),
        )
            .into_response();
    }

    let instance = match providers::instances::resolve(&state.db, provider_id).await {
        Ok(Some(instance)) => instance,
        Ok(None) => {
            return (
                axum::http::StatusCode::BAD_REQUEST,
                Json(crate::api::ApiError::new("unknown provider instance")),
            )
                .into_response()
        }
        Err(e) => return crate::api::map_err_internal(e).into_response(),
    };
    let mut launch =
        providers::ProviderLaunch::from_instance(&instance, state.config.default_model.clone());
    launch.command_path = command.to_string();
    let provider = match providers::build_launch_provider(launch) {
        Ok(p) => p,
        Err(e) => {
            return (
                axum::http::StatusCode::BAD_REQUEST,
                Json(crate::api::ApiError::new(format!(
                    "failed to build provider: {e}"
                ))),
            )
                .into_response()
        }
    };

    let result = provider.health_check().await;
    // The check just exercised the binary: re-probe on the next list so a
    // command the user just fixed or installed does not stay greyed out.
    state.provider_status.invalidate_instance(&instance);
    match result {
        Ok(()) => Json(serde_json::json!({"ok": true})).into_response(),
        Err(e) => (
            axum::http::StatusCode::BAD_GATEWAY,
            Json(crate::api::ApiError::new(format!(
                "provider health check failed: {e}"
            ))),
        )
            .into_response(),
    }
}
