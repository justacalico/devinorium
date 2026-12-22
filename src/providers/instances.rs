use serde::{Deserialize, Serialize};

use crate::db::provider_instances::ProviderInstanceRow;
use crate::providers::ModelInfo;

use super::drivers;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct InstanceEnvVar {
    pub name: String,
    #[serde(default)]
    pub value: String,
    #[serde(default)]
    pub sensitive: bool,
}

#[derive(Debug, Clone)]
pub struct ProviderInstance {
    pub id: String,
    pub driver: String,
    pub display_name: String,
    pub enabled: bool,
    pub command_path: String,
    pub command_args: Vec<String>,
    pub environment: Vec<InstanceEnvVar>,
    pub custom_models: Vec<ModelInfo>,
    pub config: serde_json::Value,
    pub icon: String,
    pub accent_color: String,
    pub sort_order: i64,
    pub builtin: bool,
}

impl ProviderInstance {
    pub fn from_row(row: &ProviderInstanceRow) -> anyhow::Result<Self> {
        let command_args: Vec<String> = serde_json::from_str(&row.command_args)
            .map_err(|e| anyhow::anyhow!("invalid command_args for {}: {e}", row.id))?;
        let environment: Vec<InstanceEnvVar> = serde_json::from_str(&row.environment)
            .map_err(|e| anyhow::anyhow!("invalid environment for {}: {e}", row.id))?;
        let config: serde_json::Value = serde_json::from_str(&row.config)
            .map_err(|e| anyhow::anyhow!("invalid config for {}: {e}", row.id))?;
        if !config.is_object() {
            anyhow::bail!("config for {} must be an object", row.id);
        }
        let custom_models = parse_custom_models(&config)?;
        Ok(Self {
            id: row.id.clone(),
            driver: row.driver.clone(),
            display_name: row.display_name.clone(),
            enabled: row.enabled,
            command_path: row.command_path.clone(),
            command_args,
            environment,
            custom_models,
            config,
            icon: row.icon.clone(),
            accent_color: row.accent_color.clone(),
            sort_order: row.sort_order,
            builtin: row.builtin,
        })
    }

    pub fn capabilities(&self) -> drivers::ProviderCapabilities {
        drivers::capabilities_for_driver(&self.driver)
            .unwrap_or_else(drivers::ProviderCapabilities::conservative)
    }

    pub fn process_env(&self) -> Vec<(String, String)> {
        self.environment
            .iter()
            .map(|e| (e.name.clone(), e.value.clone()))
            .collect()
    }

    pub fn has_sensitive_env(&self) -> bool {
        self.environment.iter().any(|e| e.sensitive)
    }

    pub fn execution_cache_key(&self) -> String {
        use sha2::Digest;
        let raw =
            serde_json::to_string(&(&self.command_path, &self.command_args, &self.environment))
                .unwrap_or_else(|_| self.id.clone());
        hex::encode(sha2::Sha256::digest(raw.as_bytes()))
    }

    pub fn validate(&self) -> anyhow::Result<()> {
        validate_instance(self)
    }
}

fn validate_instance(instance: &ProviderInstance) -> anyhow::Result<()> {
    let ProviderInstance {
        id,
        driver,
        display_name,
        command_path,
        command_args,
        environment,
        custom_models,
        icon,
        accent_color,
        ..
    } = instance;
    if id.len() > 64
        || id.is_empty()
        || !id
            .bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-')
        || !id.bytes().next().is_some_and(|b| b.is_ascii_lowercase())
    {
        anyhow::bail!("instance id must start with a lowercase letter and contain only lowercase letters, digits, and dashes");
    }
    if !drivers::is_known_driver(driver) {
        anyhow::bail!("unknown provider driver");
    }
    let name = display_name.trim();
    if name.is_empty() || name.len() > 80 {
        anyhow::bail!("display name must be 1-80 characters");
    }
    let command = command_path.trim();
    if command.is_empty() || command.len() > 4096 || command.contains('\0') {
        anyhow::bail!("executable path is invalid");
    }
    #[cfg(windows)]
    if command
        .rsplit('.')
        .next()
        .is_some_and(|ext| ext.eq_ignore_ascii_case("cmd") || ext.eq_ignore_ascii_case("bat"))
    {
        anyhow::bail!("shell wrapper scripts cannot be launched directly");
    }
    if command_args.len() > 128
        || command_args
            .iter()
            .any(|a| a.len() > 4096 || a.contains('\0'))
    {
        anyhow::bail!("arguments are invalid");
    }
    if environment.len() > 128 {
        anyhow::bail!("too many environment variables");
    }
    let mut seen = std::collections::HashSet::new();
    for env in environment {
        let valid = !env.name.is_empty()
            && env.name.len() <= 128
            && env.name.bytes().enumerate().all(|(i, b)| {
                b == b'_' || b.is_ascii_alphabetic() || (i > 0 && b.is_ascii_digit())
            });
        if !valid {
            anyhow::bail!("invalid environment variable name `{}`", env.name);
        }
        if !seen.insert(env.name.as_str()) {
            anyhow::bail!("duplicate environment variable `{}`", env.name);
        }
        if env.value.len() > 16384 || env.value.contains('\0') {
            anyhow::bail!("environment value for `{}` is invalid", env.name);
        }
    }
    const ICONS: &[&str] = &[
        "", "devin", "opencode", "codex", "grok", "gemini", "robot", "terminal", "code", "bolt",
        "cloud",
    ];
    if !ICONS.contains(&icon.as_str()) {
        anyhow::bail!("unknown provider icon");
    }
    let valid_color = accent_color.is_empty()
        || (accent_color.len() == 7
            && accent_color.starts_with('#')
            && accent_color[1..].bytes().all(|b| b.is_ascii_hexdigit()));
    if !valid_color {
        anyhow::bail!("accent color must be a six-digit hex color");
    }
    if custom_models.len() > 256 {
        anyhow::bail!("too many custom models");
    }
    for model in custom_models {
        if model.id.trim().is_empty()
            || model.id.len() > 200
            || model.label.trim().is_empty()
            || model.label.len() > 200
        {
            anyhow::bail!("custom models require an id and label of at most 200 characters");
        }
    }
    Ok(())
}

pub fn parse_custom_models(config: &serde_json::Value) -> anyhow::Result<Vec<ModelInfo>> {
    let Some(value) = config.get("customModels") else {
        return Ok(Vec::new());
    };
    serde_json::from_value(value.clone()).map_err(|e| anyhow::anyhow!("invalid customModels: {e}"))
}

pub fn config_with_custom_models(
    existing: Option<&serde_json::Value>,
    models: &[ModelInfo],
) -> serde_json::Value {
    let mut config = existing.cloned().unwrap_or_else(|| serde_json::json!({}));
    if !config.is_object() {
        config = serde_json::json!({});
    }
    config["customModels"] = serde_json::to_value(models).unwrap_or_else(|_| serde_json::json!([]));
    config
}

pub async fn resolve(
    db: &crate::db::Db,
    instance_id: &str,
) -> anyhow::Result<Option<ProviderInstance>> {
    db.get_provider_instance(instance_id)
        .await?
        .map(|row| ProviderInstance::from_row(&row))
        .transpose()
}

pub async fn enabled_instance_exists(
    db: &crate::db::Db,
    instance_id: &str,
) -> anyhow::Result<bool> {
    Ok(match resolve(db, instance_id).await? {
        Some(instance) => instance.enabled && instance.validate().is_ok(),
        None => false,
    })
}

pub fn legacy_instance(
    instance_id: &str,
    command: String,
    default_model: String,
) -> Option<super::ProviderLaunch> {
    let driver = drivers::driver_for_legacy_instance(instance_id)?.to_string();
    Some(super::ProviderLaunch {
        instance_id: instance_id.to_string(),
        driver: driver.clone(),
        display_name: drivers::driver_name(&driver)
            .unwrap_or("Provider")
            .to_string(),
        command_path: command,
        command_args: drivers::default_command_args(&driver),
        env: Vec::new(),
        custom_models: Vec::new(),
        default_model,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn model(id: &str) -> ModelInfo {
        ModelInfo {
            id: id.into(),
            label: id.into(),
            cost_tier: "unknown".into(),
            family: "custom".into(),
            cost_summary: String::new(),
            max_context_tokens: 0,
            max_output_tokens: 0,
            is_new: false,
            is_beta: false,
            default_reasoning_effort: None,
            supported_reasoning_efforts: Vec::new(),
        }
    }

    fn instance(
        args: Vec<String>,
        environment: Vec<InstanceEnvVar>,
        custom_models: Vec<ModelInfo>,
    ) -> ProviderInstance {
        ProviderInstance {
            id: "mine".into(),
            driver: "acp".into(),
            display_name: "Mine".into(),
            enabled: true,
            command_path: "agent".into(),
            command_args: args,
            environment,
            custom_models,
            config: serde_json::json!({}),
            icon: String::new(),
            accent_color: String::new(),
            sort_order: 0,
            builtin: false,
        }
    }

    #[test]
    fn validation_rejects_duplicate_environment() {
        let err = instance(
            vec![],
            vec![
                InstanceEnvVar {
                    name: "HOME".into(),
                    value: "a".into(),
                    sensitive: false,
                },
                InstanceEnvVar {
                    name: "HOME".into(),
                    value: "b".into(),
                    sensitive: false,
                },
            ],
            vec![],
        )
        .validate()
        .unwrap_err();
        assert!(err.to_string().contains("duplicate"));
    }

    #[test]
    fn validation_accepts_lowercase_environment_names() {
        instance(
            vec![],
            vec![InstanceEnvVar {
                name: "npm_config_cache".into(),
                value: "/tmp/cache".into(),
                sensitive: false,
            }],
            vec![],
        )
        .validate()
        .unwrap();
    }

    #[test]
    fn validation_preserves_literal_args_with_spaces() {
        instance(
            vec!["--prompt".into(), "two words".into()],
            vec![],
            vec![model("two words")],
        )
        .validate()
        .unwrap();
    }

    #[test]
    fn custom_model_config_round_trips() {
        let config = config_with_custom_models(None, &[model("m1")]);
        let models = parse_custom_models(&config).unwrap();
        assert_eq!(models[0].id, "m1");
    }
}
