use axum::extract::Query;
use axum::response::{IntoResponse, Response};
use axum::routing::{get, Router};
use axum::Json;
use serde::Deserialize;

use crate::api::{bad_request, ApiError};
use crate::link_metadata::{fetch_metadata, MetadataError};
use crate::AppState;

pub fn router() -> Router<AppState> {
    Router::new().route("/api/link-metadata", get(metadata))
}

#[derive(Debug, Deserialize)]
struct LinkMetadataQuery {
    url: String,
}

async fn metadata(Query(query): Query<LinkMetadataQuery>) -> Response {
    match fetch_metadata(&query.url).await {
        Ok(metadata) => Json(metadata).into_response(),
        Err(MetadataError::InvalidUrl) => bad_request("invalid or private URL"),
        Err(MetadataError::FetchFailed) => (
            axum::http::StatusCode::BAD_GATEWAY,
            Json(ApiError::new("could not fetch link metadata")),
        )
            .into_response(),
    }
}
