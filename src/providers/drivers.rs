use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub struct ProviderCapabilities {
    pub native_slash_commands: bool,
    pub session_resume: bool,
    pub plugin_mcp_injection: bool,
    pub structured_ask: bool,
    pub usage_metadata: bool,
    pub rate_limit_auto_retry: bool,
    pub reasoning_effort: bool,
    pub dynamic_model_discovery: bool,
    pub exact_instance_continuity: bool,
}

impl ProviderCapabilities {
    pub const fn conservative() -> Self {
        Self {
            native_slash_commands: false,
            session_resume: true,
            plugin_mcp_injection: true,
            structured_ask: true,
            usage_metadata: false,
            rate_limit_auto_retry: false,
            reasoning_effort: true,
            dynamic_model_discovery: true,
            exact_instance_continuity: true,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DriverField {
    pub key: String,
    pub label: String,
    pub description: String,
    pub field_type: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub placeholder: Option<String>,
    #[serde(default)]
    pub secret: bool,
    #[serde(default)]
    pub required: bool,
    pub order: i64,
}

#[derive(Debug, Clone, Serialize)]
pub struct ProviderDriverInfo {
    pub id: &'static str,
    pub name: &'static str,
    pub description: &'static str,
    pub capabilities: ProviderCapabilities,
    pub config_schema: Vec<DriverField>,
    pub custom_acp: bool,
}

pub const DRIVER_DEVIN: &str = "devin";
pub const DRIVER_OPENCODE: &str = "opencode";
pub const DRIVER_GROK: &str = "grok";
pub const DRIVER_GEMINI: &str = "gemini";
pub const DRIVER_AGY: &str = "agy";
pub const DRIVER_CODEX: &str = "codex";
pub const DRIVER_ACP: &str = "acp";

fn launch_fields() -> Vec<DriverField> {
    vec![
        DriverField {
            key: "commandPath".into(),
            label: "Executable".into(),
            description: "Executable path or command resolved from PATH".into(),
            field_type: "path".into(),
            placeholder: Some("agent".into()),
            secret: false,
            required: true,
            order: 0,
        },
        DriverField {
            key: "commandArgs".into(),
            label: "Arguments".into(),
            description: "Literal arguments passed in order without a shell".into(),
            field_type: "string_list".into(),
            placeholder: Some("--acp".into()),
            secret: false,
            required: false,
            order: 10,
        },
        DriverField {
            key: "customModels".into(),
            label: "Custom models".into(),
            description: "Models shown when live discovery is unavailable or incomplete".into(),
            field_type: "model_list".into(),
            placeholder: None,
            secret: false,
            required: false,
            order: 20,
        },
    ]
}

pub fn capabilities_for_driver(driver: &str) -> Option<ProviderCapabilities> {
    let mut caps = ProviderCapabilities::conservative();
    match driver {
        DRIVER_DEVIN => {
            caps.native_slash_commands = true;
            caps.usage_metadata = true;
            caps.rate_limit_auto_retry = true;
        }
        DRIVER_AGY => {
            caps.native_slash_commands = true;
            caps.usage_metadata = true;
        }
        DRIVER_OPENCODE | DRIVER_GROK | DRIVER_GEMINI => {
            caps.usage_metadata = true;
        }
        DRIVER_CODEX => {
            caps.dynamic_model_discovery = true;
        }
        DRIVER_ACP => {}
        _ => return None,
    }
    Some(caps)
}

pub fn driver_name(driver: &str) -> Option<&'static str> {
    match driver {
        DRIVER_DEVIN => Some("Devin"),
        DRIVER_OPENCODE => Some("OpenCode"),
        DRIVER_GROK => Some("Grok Code"),
        DRIVER_GEMINI => Some("Gemini"),
        DRIVER_AGY => Some("Antigravity"),
        DRIVER_CODEX => Some("Codex"),
        DRIVER_ACP => Some("Custom ACP"),
        _ => None,
    }
}

pub fn is_known_driver(driver: &str) -> bool {
    driver_name(driver).is_some()
}

pub fn available_drivers() -> Vec<ProviderDriverInfo> {
    [
        (DRIVER_DEVIN, "Devin", "Devin CLI ACP integration", false),
        (
            DRIVER_OPENCODE,
            "OpenCode",
            "OpenCode ACP integration",
            false,
        ),
        (DRIVER_GROK, "Grok Code", "Grok Code ACP integration", false),
        (DRIVER_GEMINI, "Gemini", "Gemini CLI ACP integration", false),
        (
            DRIVER_AGY,
            "Antigravity",
            "Antigravity CLI ACP integration",
            false,
        ),
        (DRIVER_CODEX, "Codex", "Codex app-server integration", false),
        (
            DRIVER_ACP,
            "Custom ACP",
            "Any local agent that speaks the Agent Client Protocol",
            true,
        ),
    ]
    .into_iter()
    .map(|(id, name, description, custom_acp)| ProviderDriverInfo {
        id,
        name,
        description,
        capabilities: capabilities_for_driver(id).unwrap(),
        config_schema: launch_fields(),
        custom_acp,
    })
    .collect()
}

pub fn default_command_args(driver: &str) -> Vec<String> {
    let kind = match driver {
        DRIVER_DEVIN => super::acp::AgentKind::Devin,
        DRIVER_OPENCODE => super::acp::AgentKind::Opencode,
        DRIVER_GROK => super::acp::AgentKind::Grok,
        DRIVER_GEMINI => super::acp::AgentKind::Gemini,
        DRIVER_AGY => super::acp::AgentKind::Antigravity,
        _ => return Vec::new(),
    };
    kind.acp_args().iter().map(|arg| arg.to_string()).collect()
}

pub fn driver_for_legacy_instance(id: &str) -> Option<&'static str> {
    match id {
        "devin-cli" => Some(DRIVER_DEVIN),
        "opencode" => Some(DRIVER_OPENCODE),
        "grok" => Some(DRIVER_GROK),
        "gemini" => Some(DRIVER_GEMINI),
        "agy" => Some(DRIVER_AGY),
        "codex" => Some(DRIVER_CODEX),
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn all_drivers_have_unique_metadata() {
        let drivers = available_drivers();
        assert_eq!(drivers.len(), 7);
        let mut ids: Vec<_> = drivers.iter().map(|d| d.id).collect();
        ids.sort_unstable();
        ids.dedup();
        assert_eq!(ids.len(), 7);
        assert!(drivers.iter().all(|d| !d.config_schema.is_empty()));
    }

    #[test]
    fn devin_declares_retry_and_native_skills() {
        let caps = capabilities_for_driver(DRIVER_DEVIN).unwrap();
        assert!(caps.native_slash_commands);
        assert!(caps.rate_limit_auto_retry);
        assert!(
            !capabilities_for_driver(DRIVER_ACP)
                .unwrap()
                .rate_limit_auto_retry
        );
    }
}
