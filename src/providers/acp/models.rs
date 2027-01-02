use once_cell::sync::Lazy;
use serde::Deserialize;

use agent_client_protocol::{
    schema::v1::{
        InitializeRequest, NewSessionRequest, SessionConfigKind, SessionConfigOption,
        SessionConfigSelectOptions,
    },
    schema::ProtocolVersion as ProtocolVersionEnum,
    AcpAgent, AcpAgentConfig, Agent, Client, ConnectionTo,
};

use super::provider::client_capabilities;
use super::spec::AgentKind;
use crate::providers::ModelInfo;

/// Static model catalog used when the provider CLI cannot be queried.
pub fn static_models(kind: AgentKind) -> Vec<ModelInfo> {
    match kind {
        AgentKind::Devin => vec![
            ModelInfo {
                id: "glm-5-2".into(),
                label: "GLM-5.2 High".into(),
                cost_tier: "low".into(),
                family: "glm".into(),
                cost_summary: "Free".into(),
                max_context_tokens: 1_000_000,
                max_output_tokens: 128_000,
                is_new: false,
                is_beta: false,
                default_reasoning_effort: None,
                supported_reasoning_efforts: vec![],
            },
            ModelInfo {
                id: "claude-opus-5-medium".into(),
                label: "Claude Opus 5 Medium".into(),
                cost_tier: "high".into(),
                family: "claude".into(),
                cost_summary: "$5 / MTok In · $25 / MTok Out".into(),
                max_context_tokens: 1_000_000,
                max_output_tokens: 128_000,
                is_new: false,
                is_beta: false,
                default_reasoning_effort: None,
                supported_reasoning_efforts: vec![],
            },
        ],
        AgentKind::Opencode => vec![ModelInfo {
            id: "opencode/big-pickle".into(),
            label: "Big Pickle".into(),
            cost_tier: "free".into(),
            family: "opencode".into(),
            cost_summary: "Free".into(),
            max_context_tokens: 200_000,
            max_output_tokens: 32_000,
            is_new: false,
            is_beta: false,
            default_reasoning_effort: None,
            supported_reasoning_efforts: vec![],
        }],
        AgentKind::Grok => vec![ModelInfo {
            id: "grok-4.6".into(),
            label: "Grok 4.6".into(),
            cost_tier: String::new(),
            family: "xai".into(),
            cost_summary: String::new(),
            max_context_tokens: 500_000,
            max_output_tokens: 0,
            is_new: false,
            is_beta: false,
            default_reasoning_effort: Some("high".into()),
            supported_reasoning_efforts: vec![
                "low".into(),
                "medium".into(),
                "high".into(),
                "xhigh".into(),
            ],
        }],
        AgentKind::Gemini => vec![
            gemini_model("auto", "Auto", false),
            gemini_model("gemini-3.1-pro-preview", "Gemini 3.1 Pro (Preview)", true),
            gemini_model("gemini-3-pro-preview", "Gemini 3 Pro (Preview)", false),
            gemini_model("gemini-3-flash-preview", "Gemini 3 Flash (Preview)", false),
            gemini_model("gemini-2.5-pro", "Gemini 2.5 Pro", false),
            gemini_model("gemini-2.5-flash", "Gemini 2.5 Flash", false),
            gemini_model("gemini-2.5-flash-lite", "Gemini 2.5 Flash-Lite", false),
        ],
        // `agy models` prints one row per family and thinking level; group them
        // by family so thinking level uses the composer's effort picker.
        AgentKind::Antigravity => vec![
            agy_model(
                "gemini-helium",
                "Gemini Helium",
                Some("high"),
                &["low", "medium", "high", "xhigh"],
            ),
            agy_model(
                "gemini-4-hydrogen",
                "Gemini Hydrogen",
                Some("high"),
                &["low", "medium", "high", "xhigh"],
            ),
        ],
        AgentKind::Generic => Vec::new(),
    }
}

fn agy_model(
    id: &str,
    label: &str,
    default_reasoning_effort: Option<&str>,
    supported_reasoning_efforts: &[&str],
) -> ModelInfo {
    ModelInfo {
        id: id.into(),
        label: label.into(),
        cost_tier: String::new(),
        family: "gemini".into(),
        cost_summary: String::new(),
        max_context_tokens: 0,
        max_output_tokens: 0,
        is_new: false,
        is_beta: false,
        default_reasoning_effort: default_reasoning_effort.map(str::to_string),
        supported_reasoning_efforts: supported_reasoning_efforts
            .iter()
            .map(|e| (*e).to_string())
            .collect(),
    }
}

/// A Gemini catalog entry: the current family all shares a 1M context
/// window and 64K output cap.
fn gemini_model(id: &str, label: &str, is_new: bool) -> ModelInfo {
    ModelInfo {
        id: id.into(),
        label: label.into(),
        cost_tier: String::new(),
        family: "gemini".into(),
        cost_summary: String::new(),
        max_context_tokens: 1_048_576,
        max_output_tokens: 65_536,
        is_new,
        is_beta: false,
        default_reasoning_effort: None,
        supported_reasoning_efforts: vec![],
    }
}

pub static DEVIN_MODELS: Lazy<Vec<ModelInfo>> = Lazy::new(|| static_models(AgentKind::Devin));

/// Maximum time for one opencode catalog probe.
const OPENCODE_MODELS_TIMEOUT: std::time::Duration = std::time::Duration::from_secs(15);

/// List the models `opencode` currently knows about.
///
/// `opencode models` normally talks to opencode's long-running background
/// service, which caches the configuration it loaded when it started. A model
/// added to the user's opencode config after that service started would never
/// appear in its answer. `--standalone` runs the query against a private
/// server, which reloads config on every call so newly added models show up
/// without restarting devinorium (or opencode's service).
///
/// Builds that accept `--verbose` print alternating model slugs and
/// pretty-printed JSON metadata blocks:
///
/// ```text
/// opencode/big-pickle
/// {
///   "id": "big-pickle",
///   "providerID": "opencode",
///   "name": "Big Pickle",
///   ...
/// }
/// ```
///
/// Newer builds reject `--verbose`, so the plain `opencode models` slug list
/// is tried first, followed by the older non-standalone invocations and the
/// ACP agent's advertised `model` select options.
pub async fn fetch_opencode_models(
    bin: &str,
    env: &[(String, String)],
) -> anyhow::Result<Vec<ModelInfo>> {
    let mut errors = Vec::new();
    for args in [
        &["--standalone", "models"][..],
        &["--standalone", "models", "--verbose"][..],
        &["models"][..],
        &["models", "--verbose"][..],
    ] {
        match run_opencode_models(bin, env, args).await {
            Ok(output) if output.status.success() => {
                let stdout = String::from_utf8_lossy(&output.stdout);
                let models = if args.contains(&"--verbose") {
                    let verbose = parse_opencode_models_verbose(&stdout);
                    if !verbose.is_empty() {
                        verbose
                    } else {
                        parse_opencode_models_plain(&stdout)
                    }
                } else {
                    parse_opencode_models_plain(&stdout)
                };
                if !models.is_empty() {
                    return Ok(models);
                }
                errors.push(format!("{} returned no models", args.join(" ")));
            }
            Ok(output) => errors.push(format!(
                "{} failed: {}",
                args.join(" "),
                String::from_utf8_lossy(&output.stderr).trim()
            )),
            Err(e) => errors.push(e.to_string()),
        }
    }

    // Last resort: ask the ACP agent for its advertised model choices.
    let acp_args: Vec<String> = AgentKind::Opencode
        .acp_args()
        .iter()
        .map(|s| (*s).to_string())
        .collect();
    if let Ok(models) = fetch_initialize_models(bin, &acp_args, env).await {
        if !models.is_empty() {
            return Ok(models);
        }
    }

    anyhow::bail!("opencode models unavailable: {}", errors.join("; "))
}

async fn run_opencode_models(
    bin: &str,
    env: &[(String, String)],
    args: &[&str],
) -> anyhow::Result<std::process::Output> {
    let output = tokio::time::timeout(
        OPENCODE_MODELS_TIMEOUT,
        crate::shell_path::provider_command(bin)
            .args(args.iter().copied())
            .envs(env.iter().cloned())
            .kill_on_drop(true)
            .output(),
    )
    .await
    .map_err(|_| anyhow::anyhow!("opencode models timed out"))?
    .map_err(anyhow::Error::from)?;
    Ok(output)
}

/// List the models `agy` can serve. `agy models` prints one
/// `id<TAB>label` row per family and thinking level, after a status line.
pub async fn fetch_agy_models(
    bin: &str,
    env: &[(String, String)],
) -> anyhow::Result<Vec<ModelInfo>> {
    let output = tokio::time::timeout(
        std::time::Duration::from_secs(15),
        crate::shell_path::provider_command(bin)
            .arg("models")
            .envs(env.iter().cloned())
            .kill_on_drop(true)
            .output(),
    )
    .await
    .map_err(|_| anyhow::anyhow!("agy models timed out"))??;

    if !output.status.success() {
        anyhow::bail!(
            "agy models failed: {}",
            String::from_utf8_lossy(&output.stderr)
        );
    }

    let models = parse_agy_models(&String::from_utf8_lossy(&output.stdout));
    if models.is_empty() {
        anyhow::bail!("agy models returned no models");
    }
    Ok(models)
}

const AGY_EFFORT_SUFFIXES: &[&str] = &["xhigh", "medium", "high", "low"];
const AGY_EFFORT_ORDER: &[&str] = &["low", "medium", "high", "xhigh"];

/// Parse `agy models` output. Status lines without a tab are ignored, and
/// thinking-level variants (`gemini-helium-high`, `gemini-helium-low`, ...)
/// are grouped under their base model with `supported_reasoning_efforts`.
pub fn parse_agy_models(out: &str) -> Vec<ModelInfo> {
    let mut models: Vec<ModelInfo> = Vec::new();
    let mut index_by_id: std::collections::HashMap<String, usize> =
        std::collections::HashMap::new();

    for line in out.lines() {
        let line = line.trim();
        let Some((id, label)) = split_agy_model_line(line) else {
            continue;
        };
        if id.is_empty() || id.chars().any(char::is_whitespace) {
            continue;
        }
        let label = if label.is_empty() { id } else { label };
        let (family_id, family_label, effort) = split_agy_variant(id, label);

        if let Some(&idx) = index_by_id.get(&family_id) {
            if let Some(effort) = effort {
                let efforts = &mut models[idx].supported_reasoning_efforts;
                if !efforts.iter().any(|e| e == effort) {
                    efforts.push(effort.to_string());
                }
            }
        } else {
            let idx = models.len();
            let supported = effort.map(|e| vec![e.to_string()]).unwrap_or_default();
            index_by_id.insert(family_id.clone(), idx);
            models.push(ModelInfo {
                id: family_id,
                label: family_label,
                cost_tier: String::new(),
                family: "gemini".into(),
                cost_summary: String::new(),
                max_context_tokens: 0,
                max_output_tokens: 0,
                is_new: false,
                is_beta: false,
                default_reasoning_effort: effort.map(str::to_string),
                supported_reasoning_efforts: supported,
            });
        }
    }

    for model in &mut models {
        model.supported_reasoning_efforts.sort_by_key(|e| {
            AGY_EFFORT_ORDER
                .iter()
                .position(|known| *known == e.as_str())
                .unwrap_or(AGY_EFFORT_ORDER.len())
        });
    }

    models
}

fn split_agy_variant(id: &str, label: &str) -> (String, String, Option<&'static str>) {
    // Check `xhigh` before `high` so a shorter suffix cannot match first.
    for &effort in AGY_EFFORT_SUFFIXES {
        let Some(family_id) = id.strip_suffix(&format!("-{effort}")) else {
            continue;
        };
        if family_id.is_empty() {
            continue;
        }
        let family_label = strip_agy_effort_label(label, effort);
        return (family_id.to_string(), family_label, Some(effort));
    }
    (id.to_string(), label.to_string(), None)
}

fn strip_agy_effort_label(label: &str, effort: &str) -> String {
    let trimmed = label.trim();
    if let Some(open) = trimmed.rfind('(') {
        if trimmed.ends_with(')') {
            let inside = trimmed[open + 1..trimmed.len() - 1]
                .trim()
                .to_ascii_lowercase();
            let normalized = inside.replace([' ', '_', '-'], "");
            if normalized == effort || (effort == "xhigh" && normalized == "extrahigh") {
                let base = trimmed[..open].trim();
                if !base.is_empty() {
                    return base.to_string();
                }
            }
        }
    }
    trimmed.to_string()
}

fn split_agy_model_line(line: &str) -> Option<(&str, &str)> {
    if let Some((id, label)) = line.split_once('\t') {
        return Some((id.trim(), label.trim()));
    }
    let (id, label) = line.split_once("  ")?;
    Some((id.trim(), label.trim()))
}

/// List the models `grok` can serve. `grok models` only prints ids, so this
/// opens the ACP connection, runs `initialize`, and reads
/// `_meta.modelState.availableModels` from the response — no session is
/// created and no prompt runs.
pub async fn fetch_grok_models(
    bin: &str,
    env: &[(String, String)],
) -> anyhow::Result<Vec<ModelInfo>> {
    fetch_acp_models(
        bin,
        &AgentKind::Grok
            .acp_args()
            .iter()
            .map(|s| s.to_string())
            .collect::<Vec<_>>(),
        env,
        false,
    )
    .await
}

/// Probe the initialize metadata an ACP agent exposes without creating a
/// session. Agents that publish Grok-style `modelState.availableModels`
/// metadata get a live catalog; agents that do not simply return empty.
pub async fn fetch_initialize_models(
    bin: &str,
    args: &[String],
    env: &[(String, String)],
) -> anyhow::Result<Vec<ModelInfo>> {
    fetch_acp_models(bin, args, env, true).await
}

async fn fetch_acp_models(
    bin: &str,
    args: &[String],
    env: &[(String, String)],
    probe_session: bool,
) -> anyhow::Result<Vec<ModelInfo>> {
    let agent = AcpAgent::new(
        AcpAgentConfig::new(bin.to_string())
            .args(args.iter().cloned())
            .envs(env.iter().cloned()),
    );
    let handshake = Client.builder().name("devinorium").connect_with(
        agent,
        async move |connection: ConnectionTo<Agent>| {
            let response = connection
                .send_request(
                    InitializeRequest::new(ProtocolVersionEnum::V1)
                        .client_capabilities(client_capabilities()),
                )
                .block_task()
                .await?;
            let mut models = parse_grok_models(response.meta.as_ref());
            if models.is_empty() && probe_session {
                if let Ok(session) = connection
                    .send_request(NewSessionRequest::new(std::env::temp_dir()))
                    .block_task()
                    .await
                {
                    if let Some(options) = session.config_options {
                        models = parse_session_config_models(&options);
                    }
                }
            }
            Ok(models)
        },
    );
    tokio::time::timeout(std::time::Duration::from_secs(15), handshake)
        .await
        .map_err(|_| anyhow::anyhow!("acp model list timed out"))?
        .map_err(Into::into)
}

pub fn parse_session_config_models(options: &[SessionConfigOption]) -> Vec<ModelInfo> {
    let Some(option) = options
        .iter()
        .find(|option| option.id.0.as_ref() == "model")
    else {
        return Vec::new();
    };
    let SessionConfigKind::Select(select) = &option.kind else {
        return Vec::new();
    };
    let choices: Vec<_> = match &select.options {
        SessionConfigSelectOptions::Ungrouped(options) => options.iter().collect(),
        SessionConfigSelectOptions::Grouped(groups) => groups
            .iter()
            .flat_map(|group| group.options.iter())
            .collect(),
        _ => Vec::new(),
    };
    choices
        .into_iter()
        .map(|option| ModelInfo {
            id: option.value.0.to_string(),
            label: if option.name.is_empty() {
                option.value.0.to_string()
            } else {
                option.name.clone()
            },
            family: "acp".into(),
            ..ModelInfo::default()
        })
        .collect()
}

#[derive(Deserialize)]
struct GrokModelMeta {
    #[serde(default, rename = "totalContextTokens")]
    total_context_tokens: u64,
    #[serde(default, rename = "reasoningEffort")]
    reasoning_effort: Option<String>,
    #[serde(default, rename = "reasoningEfforts")]
    reasoning_efforts: Vec<GrokReasoningEffort>,
}

#[derive(Deserialize)]
struct GrokReasoningEffort {
    #[serde(default)]
    value: String,
    #[serde(default)]
    default: bool,
}

#[derive(Deserialize)]
struct GrokAvailableModel {
    #[serde(default, rename = "modelId")]
    model_id: String,
    #[serde(default)]
    name: String,
    #[serde(default, rename = "_meta")]
    meta: Option<GrokModelMeta>,
}

/// Parse the `modelState.availableModels` list from an initialize response
/// `_meta` blob into the shared model catalog shape.
pub fn parse_grok_models(
    meta: Option<&serde_json::Map<String, serde_json::Value>>,
) -> Vec<ModelInfo> {
    let Some(models) = meta
        .and_then(|m| m.get("modelState"))
        .and_then(|s| s.get("availableModels"))
        .and_then(|a| a.as_array())
    else {
        return Vec::new();
    };

    models
        .iter()
        .filter_map(|m| serde_json::from_value::<GrokAvailableModel>(m.clone()).ok())
        .filter(|m| !m.model_id.is_empty())
        .map(|m| {
            let meta = m.meta.unwrap_or(GrokModelMeta {
                total_context_tokens: 0,
                reasoning_effort: None,
                reasoning_efforts: Vec::new(),
            });
            let supported: Vec<String> = meta
                .reasoning_efforts
                .iter()
                .map(|e| e.value.clone())
                .filter(|v| !v.is_empty())
                .collect();
            let default_effort = meta
                .reasoning_efforts
                .iter()
                .find(|e| e.default)
                .map(|e| e.value.clone())
                .or(meta.reasoning_effort)
                .filter(|v| supported.iter().any(|s| s == v));
            ModelInfo {
                id: m.model_id.clone(),
                label: if m.name.is_empty() {
                    m.model_id
                } else {
                    m.name
                },
                cost_tier: String::new(),
                family: "xai".into(),
                cost_summary: String::new(),
                max_context_tokens: meta.total_context_tokens,
                max_output_tokens: 0,
                is_new: false,
                is_beta: false,
                default_reasoning_effort: default_effort,
                supported_reasoning_efforts: supported,
            }
        })
        .collect()
}

#[derive(Deserialize)]
struct OpencodeModelMeta {
    #[serde(default)]
    name: String,
    #[serde(default, rename = "providerID")]
    provider_id: String,
    #[serde(default)]
    family: String,
    #[serde(default)]
    cost: OpencodeCost,
    #[serde(default)]
    limit: OpencodeLimit,
}

#[derive(Deserialize, Default)]
struct OpencodeCost {
    #[serde(default)]
    input: f64,
    #[serde(default)]
    output: f64,
}

#[derive(Deserialize, Default)]
struct OpencodeLimit {
    #[serde(default)]
    context: u64,
    #[serde(default)]
    output: u64,
}

/// Parse `opencode models --verbose` output: a bare slug line followed by a
/// pretty-printed JSON object, repeated per model.
pub fn parse_opencode_models_verbose(out: &str) -> Vec<ModelInfo> {
    let mut models = Vec::new();
    let mut slug: Option<&str> = None;
    let mut json = String::new();
    let mut depth = 0i32;

    for line in out.lines() {
        if depth == 0 && !line.trim_start().starts_with('{') {
            // A non-JSON line names the model whose metadata follows.
            if !line.trim().is_empty() {
                slug = Some(line.trim());
            }
            continue;
        }
        json.push_str(line);
        json.push('\n');
        depth += line.matches('{').count() as i32;
        depth -= line.matches('}').count() as i32;
        if depth <= 0 {
            if let (Some(slug), Ok(meta)) = (
                slug.take(),
                serde_json::from_str::<OpencodeModelMeta>(&json),
            ) {
                models.push(opencode_model_info(slug, meta));
            }
            json.clear();
            depth = 0;
        }
    }
    models
}

/// Parse plain `opencode models` output: one `provider/model` slug per line.
pub fn parse_opencode_models_plain(out: &str) -> Vec<ModelInfo> {
    out.lines()
        .map(str::trim)
        .filter(|l| !l.is_empty() && l.contains('/') && !l.contains(char::is_whitespace))
        .map(|slug| ModelInfo {
            id: slug.to_string(),
            label: slug
                .split_once('/')
                .map(|(_, m)| m.to_string())
                .unwrap_or_else(|| slug.to_string()),
            cost_tier: String::new(),
            family: slug
                .split_once('/')
                .map(|(p, _)| p.to_string())
                .unwrap_or_default(),
            cost_summary: String::new(),
            max_context_tokens: 0,
            max_output_tokens: 0,
            is_new: false,
            is_beta: false,
            default_reasoning_effort: None,
            supported_reasoning_efforts: vec![],
        })
        .collect()
}

fn opencode_model_info(slug: &str, meta: OpencodeModelMeta) -> ModelInfo {
    let free = meta.cost.input == 0.0 && meta.cost.output == 0.0;
    ModelInfo {
        id: slug.to_string(),
        label: if meta.name.is_empty() {
            slug.to_string()
        } else {
            meta.name
        },
        cost_tier: if free { "free" } else { "paid" }.to_string(),
        family: if meta.family.is_empty() {
            meta.provider_id
        } else {
            meta.family
        },
        cost_summary: if free {
            "Free".to_string()
        } else {
            format!(
                "${} / MTok In · ${} / MTok Out",
                meta.cost.input, meta.cost.output
            )
        },
        max_context_tokens: meta.limit.context,
        max_output_tokens: meta.limit.output,
        is_new: false,
        is_beta: false,
        default_reasoning_effort: None,
        supported_reasoning_efforts: vec![],
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn static_models_includes_known_entries() {
        let models = static_models(AgentKind::Devin);
        assert_eq!(models.len(), 2);
        assert!(models.iter().any(|m| m.id == "glm-5-2"));
        assert!(models.iter().any(|m| m.id == "claude-opus-5-medium"));
    }

    #[test]
    fn models_lazy_static_matches_static_models() {
        assert_eq!(DEVIN_MODELS.len(), static_models(AgentKind::Devin).len());
        assert_eq!(DEVIN_MODELS[0].id, "glm-5-2");
    }

    #[test]
    fn static_models_opencode_has_free_zen_model() {
        let models = static_models(AgentKind::Opencode);
        assert_eq!(models.len(), 1);
        assert_eq!(models[0].id, "opencode/big-pickle");
        assert_eq!(models[0].cost_tier, "free");
    }

    #[test]
    fn static_models_antigravity_groups_thinking_levels() {
        let models = static_models(AgentKind::Antigravity);
        assert_eq!(models.len(), 2);
        assert_eq!(models[0].id, "gemini-helium");
        assert_eq!(models[0].label, "Gemini Helium");
        assert_eq!(models[0].default_reasoning_effort.as_deref(), Some("high"));
        assert_eq!(
            models[0].supported_reasoning_efforts,
            vec!["low", "medium", "high", "xhigh"]
        );
        assert_eq!(models[1].id, "gemini-4-hydrogen");
        assert_eq!(models[1].label, "Gemini Hydrogen");
        assert_eq!(models[1].default_reasoning_effort.as_deref(), Some("high"));
        assert_eq!(
            models[1].supported_reasoning_efforts,
            vec!["low", "medium", "high", "xhigh"]
        );
        assert!(models.iter().all(|m| m.family == "gemini"));
    }

    #[test]
    fn parse_agy_models_groups_variants_and_skips_status() {
        let out = "\
Fetching available models...
gemini-helium-high\tGemini Helium (High)
gemini-helium-xhigh\tGemini Helium (XHigh)
gemini-helium-medium\tGemini Helium (Medium)
gemini-helium-low\tGemini Helium (Low)
gemini-4-hydrogen-medium  Gemini Hydrogen (Medium)
gemini-4-hydrogen-high\tGemini Hydrogen (High)
gemini-4-hydrogen-low\tGemini Hydrogen (Low)
gemini-plain\tGemini Plain
not a model line
";
        let models = parse_agy_models(out);
        assert_eq!(
            models.iter().map(|m| m.id.as_str()).collect::<Vec<_>>(),
            vec!["gemini-helium", "gemini-4-hydrogen", "gemini-plain"]
        );
        assert_eq!(models[0].label, "Gemini Helium");
        assert_eq!(models[0].default_reasoning_effort.as_deref(), Some("high"));
        assert_eq!(
            models[0].supported_reasoning_efforts,
            vec!["low", "medium", "high", "xhigh"]
        );
        assert_eq!(models[1].label, "Gemini Hydrogen");
        assert_eq!(
            models[1].default_reasoning_effort.as_deref(),
            Some("medium")
        );
        assert_eq!(
            models[1].supported_reasoning_efforts,
            vec!["low", "medium", "high"]
        );
        assert_eq!(models[2].label, "Gemini Plain");
        assert_eq!(models[2].default_reasoning_effort, None);
        assert!(models[2].supported_reasoning_efforts.is_empty());
    }

    #[test]
    fn parse_agy_models_deduplicates_duplicate_efforts_and_strips_extra_high_label() {
        let out = "\
gemini-helium-xhigh\tGemini Helium (Extra High)
gemini-helium-xhigh\tGemini Helium (XHigh)
gemini-helium-low\tGemini Helium (Low)
";
        let models = parse_agy_models(out);
        assert_eq!(models.len(), 1);
        assert_eq!(models[0].id, "gemini-helium");
        assert_eq!(models[0].label, "Gemini Helium");
        assert_eq!(models[0].default_reasoning_effort.as_deref(), Some("xhigh"));
        assert_eq!(models[0].supported_reasoning_efforts, vec!["low", "xhigh"]);
    }

    #[test]
    fn static_models_grok_lists_reasoning_efforts() {
        let models = static_models(AgentKind::Grok);
        assert_eq!(models.len(), 1);
        assert_eq!(models[0].id, "grok-4.6");
        assert_eq!(models[0].default_reasoning_effort.as_deref(), Some("high"));
        assert!(models[0]
            .supported_reasoning_efforts
            .contains(&"low".to_string()));
    }

    #[test]
    fn parse_grok_models_reads_initialize_meta() {
        let meta = serde_json::json!({
            "modelState": {
                "currentModelId": "grok-4.6",
                "availableModels": [{
                    "modelId": "grok-4.6",
                    "name": "Grok 4.6",
                    "description": "SpaceXAI's latest frontier model",
                    "_meta": {
                        "totalContextTokens": 500000,
                        "supportsReasoningEffort": true,
                        "reasoningEffort": "high",
                        "reasoningEfforts": [
                            {"id": "xhigh", "value": "xhigh", "label": "Extra High Effort", "default": false},
                            {"id": "high", "value": "high", "label": "High Effort", "default": true},
                            {"id": "medium", "value": "medium", "label": "Medium Effort", "default": false},
                            {"id": "low", "value": "low", "label": "Low Effort", "default": false}
                        ]
                    }
                }]
            }
        })
        .as_object()
        .unwrap()
        .clone();

        let models = parse_grok_models(Some(&meta));
        assert_eq!(models.len(), 1);
        let m = &models[0];
        assert_eq!(m.id, "grok-4.6");
        assert_eq!(m.label, "Grok 4.6");
        assert_eq!(m.max_context_tokens, 500_000);
        assert_eq!(m.default_reasoning_effort.as_deref(), Some("high"));
        assert_eq!(
            m.supported_reasoning_efforts,
            vec!["xhigh", "high", "medium", "low"]
        );
    }

    #[test]
    fn parse_grok_models_handles_missing_meta() {
        assert!(parse_grok_models(None).is_empty());
        let meta = serde_json::Map::new();
        assert!(parse_grok_models(Some(&meta)).is_empty());
    }

    #[test]
    fn parse_grok_models_falls_back_to_id_and_declared_effort() {
        let meta = serde_json::json!({
            "modelState": {
                "availableModels": [{
                    "modelId": "grok-x",
                    "_meta": {"reasoningEffort": "medium"}
                }]
            }
        })
        .as_object()
        .unwrap()
        .clone();

        let models = parse_grok_models(Some(&meta));
        assert_eq!(models.len(), 1);
        assert_eq!(models[0].label, "grok-x");
        // A declared effort that is not in the advertised list is dropped.
        assert_eq!(models[0].default_reasoning_effort, None);
        assert!(models[0].supported_reasoning_efforts.is_empty());
    }

    #[test]
    fn session_config_models_read_wire_select_options() {
        let options: Vec<SessionConfigOption> = serde_json::from_value(serde_json::json!([{
            "id": "model",
            "name": "Model",
            "type": "select",
            "currentValue": "alpha",
            "options": [
                {"value": "alpha", "name": "Alpha"},
                {"value": "beta two", "name": "Beta Two"}
            ]
        }]))
        .unwrap();
        let models = parse_session_config_models(&options);
        assert_eq!(models.len(), 2);
        assert_eq!(models[0].id, "alpha");
        assert_eq!(models[1].label, "Beta Two");
    }

    #[test]
    fn parse_verbose_models_reads_slug_and_metadata() {
        let out = "opencode/big-pickle\n{\n  \"id\": \"big-pickle\",\n  \"providerID\": \"opencode\",\n  \"name\": \"Big Pickle\",\n  \"family\": \"big-pickle\",\n  \"cost\": { \"input\": 0, \"output\": 0 },\n  \"limit\": { \"context\": 200000, \"output\": 32000 }\n}\nopenai/gpt-5\n{\n  \"id\": \"gpt-5\",\n  \"providerID\": \"openai\",\n  \"name\": \"GPT-5\",\n  \"cost\": { \"input\": 1.25, \"output\": 10 },\n  \"limit\": { \"context\": 400000, \"output\": 128000 }\n}\n";
        let models = parse_opencode_models_verbose(out);
        assert_eq!(models.len(), 2);
        assert_eq!(models[0].id, "opencode/big-pickle");
        assert_eq!(models[0].label, "Big Pickle");
        assert_eq!(models[0].cost_tier, "free");
        assert_eq!(models[0].cost_summary, "Free");
        assert_eq!(models[0].max_context_tokens, 200_000);
        assert_eq!(models[0].max_output_tokens, 32_000);
        assert_eq!(models[1].id, "openai/gpt-5");
        assert_eq!(models[1].family, "openai");
        assert_eq!(models[1].cost_tier, "paid");
        assert!(models[1].cost_summary.contains("1.25"));
    }

    #[test]
    fn parse_verbose_models_skips_unparseable_blocks() {
        let out = "opencode/good\n{\n  \"name\": \"Good\"\n}\nopencode/bad\n{ not json }\n";
        let models = parse_opencode_models_verbose(out);
        assert_eq!(models.len(), 1);
        assert_eq!(models[0].id, "opencode/good");
    }

    #[test]
    fn parse_plain_models_reads_slugs() {
        let out = "opencode/big-pickle\nopenai/gpt-5\n\n  \nnot a slug line with spaces\n";
        let models = parse_opencode_models_plain(out);
        assert_eq!(models.len(), 2);
        assert_eq!(models[0].id, "opencode/big-pickle");
        assert_eq!(models[0].family, "opencode");
        assert_eq!(models[0].label, "big-pickle");
        assert_eq!(models[1].id, "openai/gpt-5");
    }

    #[test]
    fn parse_verbose_models_empty_input() {
        assert!(parse_opencode_models_verbose("").is_empty());
        assert!(parse_opencode_models_verbose("no models here").is_empty());
    }

    #[cfg(unix)]
    fn fake_opencode(dir: &std::path::Path, standalone_supported: bool) -> std::path::PathBuf {
        let bin = dir.join("opencode");
        let supported = if standalone_supported { "1" } else { "0" };
        let script = format!(
            r#"#!/bin/sh
for arg in "$@"; do
  if [ "$arg" = "--verbose" ]; then
    echo "Unrecognized flag: --verbose" >&2
    exit 1
  fi
  if [ "$arg" = "--standalone" ]; then
    standalone=1
  fi
done
echo "$*" >> "__DIR__/calls"
if [ "${{standalone:-0}}" = 1 ]; then
  if [ "{supported}" = "1" ]; then
    cat "__DIR__/models"
  else
    echo "Unrecognized flag: --standalone" >&2
    exit 1
  fi
else
  # Mimics opencode's background service serving a stale config cache.
  echo "opencode/big-pickle"
fi
"#
        )
        .replace("__DIR__", &dir.display().to_string());
        std::fs::write(&bin, script).unwrap();
        use std::os::unix::fs::PermissionsExt;
        std::fs::set_permissions(&bin, std::fs::Permissions::from_mode(0o755)).unwrap();
        bin
    }

    #[cfg(unix)]
    #[tokio::test]
    async fn standalone_probe_sees_models_added_after_first_list() {
        let dir = tempfile::tempdir().unwrap();
        let models_file = dir.path().join("models");
        std::fs::write(&models_file, "opencode/big-pickle\n").unwrap();
        let bin = fake_opencode(dir.path(), true);
        let bin = bin.to_str().unwrap();

        let first = fetch_opencode_models(bin, &[]).await.unwrap();
        assert_eq!(first.len(), 1);
        assert_eq!(first[0].id, "opencode/big-pickle");

        // User adds a model to their opencode config well after startup.
        std::fs::write(
            &models_file,
            "opencode/big-pickle\npolystrata/qwen4-35b-a3b-abliterated-ud-iq2_xs\n",
        )
        .unwrap();
        let second = fetch_opencode_models(bin, &[]).await.unwrap();
        assert_eq!(second.len(), 2);
        assert_eq!(
            second[1].id,
            "polystrata/qwen4-35b-a3b-abliterated-ud-iq2_xs"
        );
        assert_eq!(second[1].family, "polystrata");

        let calls = std::fs::read_to_string(dir.path().join("calls")).unwrap();
        assert_eq!(calls, "--standalone models\n--standalone models\n");
    }

    #[cfg(unix)]
    #[tokio::test]
    async fn fetch_opencode_models_falls_back_to_plain_cli_on_older_builds() {
        let dir = tempfile::tempdir().unwrap();
        let bin = fake_opencode(dir.path(), false);
        let bin = bin.to_str().unwrap();

        let models = fetch_opencode_models(bin, &[]).await.unwrap();
        assert_eq!(models.len(), 1);
        assert_eq!(models[0].id, "opencode/big-pickle");
    }
}
