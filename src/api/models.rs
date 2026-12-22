//! Models API route: list models offered by a provider.

use axum::extract::{Query, State};
use axum::response::{IntoResponse, Response};
use axum::routing::get;
use axum::routing::Router;
use serde::Deserialize;

use crate::auth::session::CurrentUser;
use crate::AppState;

pub fn router() -> Router<AppState> {
    Router::new().route("/api/models", get(list))
}

#[derive(Debug, Deserialize)]
pub struct ListModels {
    /// Provider whose models to list. Defaults to the user's configured
    /// provider.
    pub provider: Option<String>,
    /// Paired node to list models on. Absent lists this server's models.
    #[serde(default)]
    pub node_id: Option<String>,
}

async fn list(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Query(query): Query<ListModels>,
) -> Response {
    let provider_id = query
        .provider
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(&user.provider_id);
    match crate::providers::instances::enabled_instance_exists(&state.db, provider_id).await {
        Ok(true) => {}
        Ok(false) => {
            return (
                axum::http::StatusCode::BAD_REQUEST,
                axum::Json(crate::api::ApiError::new(
                    "unknown or disabled provider instance",
                )),
            )
                .into_response()
        }
        Err(e) => return crate::api::map_err_internal(e).into_response(),
    }

    let provider: std::sync::Arc<dyn crate::providers::Provider> = match query
        .node_id
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        Some(nid) => {
            if !user.is_owner {
                return (
                    axum::http::StatusCode::FORBIDDEN,
                    axum::Json(crate::api::ApiError::new("paired machines are owner-only")),
                )
                    .into_response();
            }
            let node = match state.db.get_federation_node(nid).await {
                Ok(Some(n)) => n,
                _ => {
                    return (
                        axum::http::StatusCode::BAD_REQUEST,
                        axum::Json(crate::api::ApiError::new("invalid node_id")),
                    )
                        .into_response()
                }
            };
            let Some(client) = crate::node_client::NodeClient::for_node_stream(&state, &node)
            else {
                return crate::node_client::node_bad_gateway("node unreachable");
            };
            let instance = match crate::providers::instances::resolve(&state.db, provider_id).await
            {
                Ok(Some(instance)) => instance,
                Ok(None) => {
                    return (
                        axum::http::StatusCode::BAD_REQUEST,
                        axum::Json(crate::api::ApiError::new("unknown provider instance")),
                    )
                        .into_response()
                }
                Err(e) => return crate::api::map_err_internal(e).into_response(),
            };
            if instance.has_sensitive_env() {
                return (
                    axum::http::StatusCode::BAD_REQUEST,
                    axum::Json(crate::api::ApiError::new(
                        "instances with sensitive environment are hub-only",
                    )),
                )
                    .into_response();
            }
            std::sync::Arc::new(crate::providers::RemoteProvider::from_instance(
                client.with_proxy_user(&user.username),
                &instance,
                &state.config.default_model,
                user.is_owner,
            ))
        }
        None => match state.provider_for(&user, provider_id).await {
            Ok(provider) => provider,
            Err(e) => {
                return (
                    axum::http::StatusCode::BAD_REQUEST,
                    axum::Json(crate::api::ApiError::new(e.to_string())),
                )
                    .into_response()
            }
        },
    };

    match provider.list_models().await {
        Ok(models) => axum::Json(models).into_response(),
        Err(e) => crate::api::map_err_internal(e).into_response(),
    }
}
