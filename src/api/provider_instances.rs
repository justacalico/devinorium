use axum::extract::{Path, Query, State};
use axum::response::{IntoResponse, Response};
use axum::routing::{get, post, Router};
use axum::Json;
use futures::StreamExt;
use serde::{Deserialize, Serialize};

use crate::api::{bad_request, forbidden, map_err_internal, not_found};
use crate::auth::session::CurrentUser;
use crate::db::provider_instances::{ProviderInstanceRow, ProviderInstanceWrite};
use crate::providers::drivers;
use crate::providers::instances::{parse_custom_models, InstanceEnvVar, ProviderInstance};
use crate::providers::status::ProviderStatus;
use crate::providers::{ModelInfo, ProviderLaunch};
use crate::AppState;

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/api/provider-drivers", get(list_drivers))
        .route(
            "/api/provider-instances",
            get(list_instances).post(create_instance),
        )
        .route(
            "/api/provider-instances/:id",
            get(get_instance)
                .patch(update_instance)
                .delete(delete_instance),
        )
        .route("/api/provider-instances/:id/test", post(test_instance))
        .route("/api/provider-instances/:id/probe", post(probe_instance))
}

#[derive(Debug, Deserialize)]
pub struct EnvironmentInput {
    pub name: String,
    #[serde(default)]
    pub value: Option<String>,
    #[serde(default)]
    pub sensitive: bool,
}

#[derive(Debug, Deserialize)]
pub struct CreateInstanceRequest {
    #[serde(default)]
    pub id: Option<String>,
    pub driver: String,
    pub display_name: String,
    #[serde(default = "default_enabled")]
    pub enabled: bool,
    #[serde(alias = "commandPath")]
    pub command_path: String,
    #[serde(default, alias = "commandArgs")]
    pub command_args: Option<Vec<String>>,
    #[serde(default)]
    pub environment: Vec<EnvironmentInput>,
    #[serde(default = "default_config")]
    pub config: serde_json::Value,
    #[serde(default)]
    pub icon: String,
    #[serde(default)]
    pub accent_color: String,
    #[serde(default)]
    pub sort_order: i64,
}

fn default_enabled() -> bool {
    true
}

fn default_config() -> serde_json::Value {
    serde_json::json!({})
}

#[derive(Debug, Deserialize)]
pub struct UpdateInstanceRequest {
    #[serde(default)]
    pub driver: Option<String>,
    #[serde(default)]
    pub display_name: Option<String>,
    #[serde(default)]
    pub enabled: Option<bool>,
    #[serde(default, alias = "commandPath")]
    pub command_path: Option<String>,
    #[serde(default, alias = "commandArgs")]
    pub command_args: Option<Vec<String>>,
    #[serde(default)]
    pub environment: Option<Vec<EnvironmentInput>>,
    #[serde(default)]
    pub config: Option<serde_json::Value>,
    #[serde(default)]
    pub icon: Option<String>,
    #[serde(default)]
    pub accent_color: Option<String>,
    #[serde(default)]
    pub sort_order: Option<i64>,
}

#[derive(Debug, Serialize)]
pub struct EnvironmentOut {
    pub name: String,
    pub sensitive: bool,
    pub redacted: bool,
    pub value: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct ProviderInstanceOut {
    pub id: String,
    pub driver: String,
    pub driver_name: String,
    pub display_name: String,
    pub enabled: bool,
    pub command_path: String,
    pub command_args: Vec<String>,
    pub environment: Vec<EnvironmentOut>,
    pub config: serde_json::Value,
    pub custom_models: Vec<ModelInfo>,
    pub capabilities: drivers::ProviderCapabilities,
    pub icon: String,
    pub accent_color: String,
    pub sort_order: i64,
    pub builtin: bool,
    pub created_at: String,
    pub updated_at: String,
    #[serde(flatten)]
    pub status: ProviderStatus,
}

fn public_config(config: &serde_json::Value) -> serde_json::Value {
    let mut out = serde_json::Map::new();
    if let Some(models) = config.get("customModels") {
        out.insert("customModels".into(), models.clone());
    }
    serde_json::Value::Object(out)
}

fn env_out(environment: &[InstanceEnvVar]) -> Vec<EnvironmentOut> {
    environment
        .iter()
        .map(|env| EnvironmentOut {
            name: env.name.clone(),
            sensitive: env.sensitive,
            redacted: env.sensitive,
            value: (!env.sensitive).then(|| env.value.clone()),
        })
        .collect()
}

async fn instance_out(
    state: &AppState,
    row: &ProviderInstanceRow,
) -> anyhow::Result<ProviderInstanceOut> {
    instance_out_on_machine(state, row, None).await
}

fn probe_error(message: String) -> ProviderStatus {
    ProviderStatus {
        installed: false,
        version: None,
        status: "error",
        message: Some(message),
    }
}

async fn remote_instance_status(
    state: &AppState,
    client: &crate::node_client::NodeClient,
    instance: &ProviderInstance,
) -> ProviderStatus {
    if instance.has_sensitive_env() {
        return probe_error("instances with sensitive environment are hub-only".into());
    }
    if instance.command_path.trim().is_empty() {
        return ProviderStatus::ready();
    }
    let launch = ProviderLaunch::from_instance(instance, state.config.default_model.clone());
    let wire = crate::node::wire_provider(&launch);
    match client.provider_probe(&wire).await {
        Ok(status) => status,
        Err(e) => probe_error(e.to_string()),
    }
}

async fn instance_out_on_machine(
    state: &AppState,
    row: &ProviderInstanceRow,
    machine: Option<&crate::node_client::NodeClient>,
) -> anyhow::Result<ProviderInstanceOut> {
    let parsed = ProviderInstance::from_row(row);
    let (status, custom_models, capabilities, command_args, environment, config) = match parsed {
        Ok(instance) => {
            let status = if instance.enabled {
                match machine {
                    Some(client) => remote_instance_status(state, client, &instance).await,
                    None => state.provider_status.status_for_instance(&instance).await,
                }
            } else {
                ProviderStatus {
                    installed: false,
                    version: None,
                    status: "disabled",
                    message: Some("instance is disabled".into()),
                }
            };
            let capabilities = instance.capabilities();
            (
                status,
                instance.custom_models,
                capabilities,
                instance.command_args,
                instance.environment,
                instance.config,
            )
        }
        Err(e) => (
            ProviderStatus {
                installed: false,
                version: None,
                status: "error",
                message: Some(e.to_string()),
            },
            Vec::new(),
            drivers::capabilities_for_driver(&row.driver)
                .unwrap_or_else(drivers::ProviderCapabilities::conservative),
            Vec::new(),
            Vec::new(),
            serde_json::json!({}),
        ),
    };
    Ok(ProviderInstanceOut {
        id: row.id.clone(),
        driver: row.driver.clone(),
        driver_name: drivers::driver_name(&row.driver)
            .unwrap_or("Unknown driver")
            .to_string(),
        display_name: row.display_name.clone(),
        enabled: row.enabled,
        command_path: row.command_path.clone(),
        command_args,
        environment: env_out(&environment),
        config: public_config(&config),
        custom_models,
        capabilities,
        icon: row.icon.clone(),
        accent_color: row.accent_color.clone(),
        sort_order: row.sort_order,
        builtin: row.builtin,
        created_at: row.created_at.clone(),
        updated_at: row.updated_at.clone(),
        status,
    })
}

fn normalize_config(input: Option<serde_json::Value>) -> anyhow::Result<serde_json::Value> {
    let mut config = input.unwrap_or_else(|| serde_json::json!({}));
    if !config.is_object() {
        anyhow::bail!("config must be an object");
    }
    if let Some(models) = config.get("custom_models").cloned() {
        config.as_object_mut().unwrap().remove("custom_models");
        config["customModels"] = models;
    }
    if let Some(models) = config.get("customModels") {
        if !models.is_array() {
            anyhow::bail!("customModels must be an array");
        }
    } else {
        config["customModels"] = serde_json::json!([]);
    }
    if let Some(object) = config.as_object() {
        if let Some(key) = object
            .keys()
            .find(|key| key.as_str() != "customModels" && key.as_str() != "legacyCommandOverrides")
        {
            anyhow::bail!("unsupported provider config key `{key}`");
        }
    }
    parse_custom_models(&config)?;
    Ok(config)
}

fn environment_for_create(input: &[EnvironmentInput]) -> Vec<InstanceEnvVar> {
    input
        .iter()
        .map(|env| InstanceEnvVar {
            name: env.name.clone(),
            value: env.value.clone().unwrap_or_default(),
            sensitive: env.sensitive,
        })
        .collect()
}

fn environment_for_update(
    input: &[EnvironmentInput],
    existing: &[InstanceEnvVar],
) -> Vec<InstanceEnvVar> {
    input
        .iter()
        .map(|env| {
            let preserved = env
                .sensitive
                .then(|| env.value.clone())
                .flatten()
                .or_else(|| {
                    if env.sensitive && env.value.is_none() {
                        existing
                            .iter()
                            .find(|old| old.name == env.name)
                            .map(|old| old.value.clone())
                    } else {
                        None
                    }
                });
            InstanceEnvVar {
                name: env.name.clone(),
                value: preserved.unwrap_or_else(|| env.value.clone().unwrap_or_default()),
                sensitive: env.sensitive,
            }
        })
        .collect()
}

fn audit_environment(environment: &[InstanceEnvVar]) -> Vec<serde_json::Value> {
    environment
        .iter()
        .map(|env| {
            serde_json::json!({
                "name": env.name,
                "sensitive": env.sensitive,
            })
        })
        .collect()
}

fn slugify(display_name: &str) -> String {
    let mut slug = String::new();
    let mut dash = false;
    for ch in display_name.chars().flat_map(char::to_lowercase) {
        if ch.is_ascii_lowercase() || ch.is_ascii_digit() {
            slug.push(ch);
            dash = false;
        } else if !slug.is_empty() && !dash {
            slug.push('-');
            dash = true;
        }
    }
    let slug = slug.trim_matches('-');
    let mut slug = if slug.is_empty() { "provider" } else { slug }.to_string();
    if !slug.bytes().next().is_some_and(|b| b.is_ascii_lowercase()) {
        slug = format!("provider-{slug}");
    }
    slug.chars().take(64).collect()
}

async fn write_instance(
    state: &AppState,
    row: ProviderInstanceRow,
    input: CreateInstanceRequest,
) -> Result<ProviderInstanceWrite, Box<Response>> {
    let environment = environment_for_create(&input.environment);
    let command_args = input
        .command_args
        .clone()
        .filter(|args| !args.is_empty())
        .unwrap_or_else(|| drivers::default_command_args(&input.driver));
    let config = match normalize_config(Some(input.config)) {
        Ok(config) => config,
        Err(e) => return Err(Box::new(bad_request(e.to_string()))),
    };
    let custom_models = match parse_custom_models(&config) {
        Ok(models) => models,
        Err(e) => return Err(Box::new(bad_request(e.to_string()))),
    };
    let candidate = ProviderInstance {
        id: row.id.clone(),
        driver: input.driver.clone(),
        display_name: input.display_name.clone(),
        enabled: input.enabled,
        command_path: input.command_path.clone(),
        command_args: command_args.clone(),
        environment: environment.clone(),
        custom_models,
        config: config.clone(),
        icon: input.icon.clone(),
        accent_color: input.accent_color.clone(),
        sort_order: input.sort_order,
        builtin: false,
    };
    if let Err(e) = candidate.validate() {
        return Err(Box::new(bad_request(e.to_string())));
    }
    match state
        .db
        .provider_instance_name_exists(input.display_name.trim(), None)
        .await
    {
        Ok(true) => return Err(Box::new(bad_request("display name is already in use"))),
        Ok(false) => {}
        Err(e) => return Err(Box::new(map_err_internal(e).into_response())),
    }
    Ok(ProviderInstanceWrite {
        id: row.id,
        driver: input.driver,
        display_name: input.display_name.trim().to_string(),
        enabled: input.enabled,
        command_path: input.command_path.trim().to_string(),
        command_args: serde_json::to_string(&command_args).unwrap(),
        environment: serde_json::to_string(&environment).unwrap(),
        config: config.to_string(),
        icon: input.icon,
        accent_color: input.accent_color,
        sort_order: input.sort_order,
    })
}

async fn list_drivers() -> Json<Vec<drivers::ProviderDriverInfo>> {
    Json(drivers::available_drivers())
}

#[derive(Debug, Deserialize)]
pub struct ListInstancesQuery {
    #[serde(default)]
    pub node_id: Option<String>,
}

async fn list_instances(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Query(query): Query<ListInstancesQuery>,
) -> Response {
    let machine = match query
        .node_id
        .as_deref()
        .map(str::trim)
        .filter(|id| !id.is_empty())
    {
        Some(node_id) => {
            if !user.is_owner {
                return forbidden();
            }
            let node = match state.db.get_federation_node(node_id).await {
                Ok(Some(node)) => node,
                Ok(None) => return bad_request("invalid node_id"),
                Err(e) => return map_err_internal(e).into_response(),
            };
            match crate::node_client::NodeClient::for_node_short(&state, &node) {
                Some(client) => Some(client),
                None => return bad_request("invalid node_id"),
            }
        }
        None => None,
    };
    let rows = match state.db.list_provider_instances().await {
        Ok(rows) => rows,
        Err(e) => return map_err_internal(e).into_response(),
    };
    let probes = rows
        .into_iter()
        .filter(|row| user.is_owner || row.enabled)
        .map(|row| {
            let machine = machine.clone();
            let state = state.clone();
            async move {
                match machine {
                    Some(client) => instance_out_on_machine(&state, &row, Some(&client)).await,
                    None => instance_out(&state, &row).await,
                }
            }
        });
    let results = futures::stream::iter(probes)
        .buffered(8)
        .collect::<Vec<_>>()
        .await;
    let mut out = Vec::new();
    for result in results {
        match result {
            Ok(instance) => out.push(instance),
            Err(e) => return map_err_internal(e).into_response(),
        }
    }
    Json(out).into_response()
}

async fn create_instance(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Json(req): Json<CreateInstanceRequest>,
) -> Response {
    if !user.is_owner {
        return forbidden();
    }
    let explicit_id = req.id.is_some();
    let base = req
        .id
        .clone()
        .unwrap_or_else(|| slugify(&req.display_name))
        .trim()
        .to_string();
    if base.is_empty() {
        return bad_request("instance id is required");
    }
    let mut id = base.clone();
    if explicit_id {
        match state.db.get_provider_instance(&id).await {
            Ok(None) => {}
            Ok(Some(_)) => return bad_request("instance id is already in use"),
            Err(e) => return map_err_internal(e).into_response(),
        }
    } else {
        for suffix in 2..100 {
            match state.db.get_provider_instance(&id).await {
                Ok(None) => break,
                Ok(Some(_)) => {
                    id = format!("{}-{suffix}", base.chars().take(56).collect::<String>())
                }
                Err(e) => return map_err_internal(e).into_response(),
            }
        }
    }
    let row = ProviderInstanceRow {
        id,
        driver: req.driver.clone(),
        display_name: req.display_name.clone(),
        enabled: req.enabled,
        command_path: req.command_path.clone(),
        command_args: "[]".into(),
        environment: "[]".into(),
        config: "{}".into(),
        icon: req.icon.clone(),
        accent_color: req.accent_color.clone(),
        sort_order: req.sort_order,
        builtin: false,
        created_at: String::new(),
        updated_at: String::new(),
    };
    let write = match write_instance(&state, row, req).await {
        Ok(write) => write,
        Err(response) => return *response,
    };
    if state
        .db
        .get_provider_instance(&write.id)
        .await
        .ok()
        .flatten()
        .is_some()
    {
        return bad_request("instance id is already in use");
    }
    let created = match state.db.create_provider_instance(&write).await {
        Ok(row) => row,
        Err(e) if e.to_string().contains("UNIQUE") => {
            return bad_request("instance id or display name is already in use")
        }
        Err(e) => return map_err_internal(e).into_response(),
    };
    let detail_env = serde_json::from_str::<Vec<InstanceEnvVar>>(&created.environment)
        .map(|env| audit_environment(&env))
        .unwrap_or_default();
    let _ = state
        .db
        .audit(
            Some(user.id),
            "provider_instance.create",
            &serde_json::json!({
                "id": created.id,
                "driver": created.driver,
                "display_name": created.display_name,
                "environment": detail_env,
            }),
            None,
        )
        .await;
    match instance_out(&state, &created).await {
        Ok(out) => (axum::http::StatusCode::CREATED, Json(out)).into_response(),
        Err(e) => map_err_internal(e).into_response(),
    }
}

async fn get_instance(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
) -> Response {
    let row = match state.db.get_provider_instance(&id).await {
        Ok(Some(row)) => row,
        Ok(None) => return not_found(),
        Err(e) => return map_err_internal(e).into_response(),
    };
    if !user.is_owner && !row.enabled {
        return not_found();
    }
    match instance_out(&state, &row).await {
        Ok(out) => Json(out).into_response(),
        Err(e) => map_err_internal(e).into_response(),
    }
}

async fn update_instance(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
    Json(req): Json<UpdateInstanceRequest>,
) -> Response {
    if !user.is_owner {
        return forbidden();
    }
    let row = match state.db.get_provider_instance(&id).await {
        Ok(Some(row)) => row,
        Ok(None) => return not_found(),
        Err(e) => return map_err_internal(e).into_response(),
    };
    let existing = match ProviderInstance::from_row(&row) {
        Ok(instance) => instance,
        Err(e) => return bad_request(format!("stored instance is invalid: {e}")),
    };
    if let Some(driver) = &req.driver {
        if driver != &row.driver {
            return bad_request("provider driver cannot be changed");
        }
    }
    let display_name = req
        .display_name
        .unwrap_or_else(|| row.display_name.clone())
        .trim()
        .to_string();
    let enabled = req.enabled.unwrap_or(row.enabled);
    let command_path = req
        .command_path
        .unwrap_or_else(|| row.command_path.clone())
        .trim()
        .to_string();
    let command_args = req.command_args.unwrap_or(existing.command_args.clone());
    let environment = req
        .environment
        .as_deref()
        .map(|input| environment_for_update(input, &existing.environment))
        .unwrap_or_else(|| existing.environment.clone());
    let config = match normalize_config(req.config.or(Some(existing.config.clone()))) {
        Ok(config) => config,
        Err(e) => return bad_request(e.to_string()),
    };
    let icon = req.icon.clone().unwrap_or_else(|| row.icon.clone());
    let accent_color = req
        .accent_color
        .clone()
        .unwrap_or_else(|| row.accent_color.clone());
    let sort_order = req.sort_order.unwrap_or(row.sort_order);
    let custom_models = match parse_custom_models(&config) {
        Ok(models) => models,
        Err(e) => return bad_request(e.to_string()),
    };
    let candidate = ProviderInstance {
        id: id.clone(),
        driver: row.driver.clone(),
        display_name: display_name.clone(),
        enabled,
        command_path: command_path.clone(),
        command_args: command_args.clone(),
        environment: environment.clone(),
        custom_models,
        config: config.clone(),
        icon: icon.clone(),
        accent_color: accent_color.clone(),
        sort_order,
        builtin: row.builtin,
    };
    if let Err(e) = candidate.validate() {
        return bad_request(e.to_string());
    }
    match state
        .db
        .provider_instance_name_exists(&display_name, Some(&id))
        .await
    {
        Ok(true) => return bad_request("display name is already in use"),
        Ok(false) => {}
        Err(e) => return map_err_internal(e).into_response(),
    }
    let write = ProviderInstanceWrite {
        id: id.clone(),
        driver: row.driver.clone(),
        display_name,
        enabled,
        command_path,
        command_args: serde_json::to_string(&command_args).unwrap(),
        environment: serde_json::to_string(&environment).unwrap(),
        config: config.to_string(),
        icon,
        accent_color,
        sort_order,
    };
    let updated = match state.db.update_provider_instance(&id, &write).await {
        Ok(Some(row)) => row,
        Ok(None) => return not_found(),
        Err(e) if e.to_string().contains("UNIQUE") => {
            return bad_request("display name is already in use")
        }
        Err(e) => return map_err_internal(e).into_response(),
    };
    if let Ok(instance) = ProviderInstance::from_row(&updated) {
        state.provider_status.invalidate_instance(&instance);
    }
    let _ = state
        .db
        .audit(
            Some(user.id),
            "provider_instance.update",
            &serde_json::json!({
                "id": updated.id,
                "driver": updated.driver,
                "display_name": updated.display_name,
                "enabled": updated.enabled,
                "environment": audit_environment(&environment),
            }),
            None,
        )
        .await;
    match instance_out(&state, &updated).await {
        Ok(out) => Json(out).into_response(),
        Err(e) => map_err_internal(e).into_response(),
    }
}

async fn delete_instance(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
) -> Response {
    if !user.is_owner {
        return forbidden();
    }
    let row = match state.db.get_provider_instance(&id).await {
        Ok(Some(row)) => row,
        Ok(None) => return not_found(),
        Err(e) => return map_err_internal(e).into_response(),
    };
    if row.builtin {
        return bad_request("built-in instances cannot be deleted; disable them instead");
    }
    match state.db.delete_provider_instance(&id).await {
        Ok(true) => {}
        Ok(false) => return not_found(),
        Err(e) => return map_err_internal(e).into_response(),
    }
    let _ = state
        .db
        .audit(
            Some(user.id),
            "provider_instance.delete",
            &serde_json::json!({
                "id": row.id,
                "driver": row.driver,
                "display_name": row.display_name,
            }),
            None,
        )
        .await;
    Json(serde_json::json!({"ok": true})).into_response()
}

fn launch_for_row(
    row: &ProviderInstanceRow,
    default_model: String,
) -> Result<ProviderLaunch, Box<Response>> {
    let instance =
        ProviderInstance::from_row(row).map_err(|e| Box::new(bad_request(e.to_string())))?;
    instance
        .validate()
        .map_err(|e| Box::new(bad_request(e.to_string())))?;
    Ok(ProviderLaunch::from_instance(&instance, default_model))
}

async fn test_instance(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
) -> Response {
    if !user.is_owner {
        return forbidden();
    }
    let row = match state.db.get_provider_instance(&id).await {
        Ok(Some(row)) => row,
        Ok(None) => return not_found(),
        Err(e) => return map_err_internal(e).into_response(),
    };
    let launch = match launch_for_row(&row, state.config.default_model.clone()) {
        Ok(launch) => launch,
        Err(response) => return *response,
    };
    let provider = match crate::providers::build_launch_provider(launch) {
        Ok(provider) => provider,
        Err(e) => return bad_request(e.to_string()),
    };
    match provider.health_check().await {
        Ok(()) => {
            if let Ok(instance) = ProviderInstance::from_row(&row) {
                state.provider_status.invalidate_instance(&instance);
            }
            Json(serde_json::json!({"ok": true})).into_response()
        }
        Err(e) => (
            axum::http::StatusCode::BAD_GATEWAY,
            Json(crate::api::ApiError::new(format!(
                "provider health check failed: {e}"
            ))),
        )
            .into_response(),
    }
}

#[derive(Debug, Serialize)]
struct ProbeOut {
    healthy: bool,
    health_error: Option<String>,
    installed_version: Option<String>,
    latest_version: Option<String>,
    models: Vec<ModelInfo>,
}

async fn probe_instance(
    State(state): State<AppState>,
    CurrentUser(user): CurrentUser,
    Path(id): Path<String>,
) -> Response {
    if !user.is_owner {
        return forbidden();
    }
    let row = match state.db.get_provider_instance(&id).await {
        Ok(Some(row)) => row,
        Ok(None) => return not_found(),
        Err(e) => return map_err_internal(e).into_response(),
    };
    let launch = match launch_for_row(&row, state.config.default_model.clone()) {
        Ok(launch) => launch,
        Err(response) => return *response,
    };
    let provider = match crate::providers::build_launch_provider(launch) {
        Ok(provider) => provider,
        Err(e) => return bad_request(e.to_string()),
    };
    let (health, version, models) = tokio::join!(
        provider.health_check(),
        provider.version_info(),
        provider.list_models()
    );
    if let Ok(instance) = ProviderInstance::from_row(&row) {
        state.provider_status.invalidate_instance(&instance);
    }
    Json(ProbeOut {
        healthy: health.is_ok(),
        health_error: health.err().map(|e| e.to_string()),
        installed_version: version.installed,
        latest_version: version.latest,
        models: models.unwrap_or_default(),
    })
    .into_response()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sensitive_update_preserves_existing_value_when_omitted() {
        let updated = environment_for_update(
            &[EnvironmentInput {
                name: "TOKEN".into(),
                value: None,
                sensitive: true,
            }],
            &[InstanceEnvVar {
                name: "TOKEN".into(),
                value: "secret".into(),
                sensitive: true,
            }],
        );
        assert_eq!(updated[0].value, "secret");
    }

    #[test]
    fn sensitive_output_is_redacted() {
        let out = env_out(&[InstanceEnvVar {
            name: "TOKEN".into(),
            value: "secret".into(),
            sensitive: true,
        }]);
        assert!(out[0].redacted);
        assert_eq!(out[0].value, None);
    }

    #[test]
    fn omitted_create_config_defaults_to_an_object() {
        let config = normalize_config(Some(default_config())).unwrap();
        assert!(config.is_object());
        assert!(config["customModels"].is_array());
    }

    #[test]
    fn snake_case_custom_models_normalize_to_driver_config() {
        let config = normalize_config(Some(serde_json::json!({
            "custom_models": [{"id":"m","label":"M"}]
        })))
        .unwrap();
        assert!(config.get("customModels").unwrap().is_array());
        assert!(config.get("custom_models").is_none());
    }

    #[test]
    fn generated_slugs_are_valid_instance_ids() {
        assert_eq!(slugify("My Local Agent"), "my-local-agent");
        assert_eq!(slugify("123 agent"), "provider-123-agent");
    }
}
