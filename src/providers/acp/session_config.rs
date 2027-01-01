use agent_client_protocol::schema::v1::{
    SessionConfigId, SessionConfigKind, SessionConfigOption, SessionConfigOptionValue,
    SessionConfigSelectOptions, SessionId, SetSessionConfigOptionRequest,
};

use agent_client_protocol::{Agent, ConnectionTo};

use super::{AcpProvider, AgentKind};
use crate::providers::SendOptions;

impl AcpProvider {
    /// Prepend a mode instruction to the prompt so the agent behaves
    /// according to the selected composer mode (plan/ask/code).
    /// This is the fallback for ACP agents that do not expose a native
    /// `interaction_mode` session config option, and a supplement for those
    /// that do: the markup conventions are devinorium's own.
    pub fn apply_interaction_mode_prefix(prompt: String, mode: &str) -> String {
        // A leading / is a native slash command (a skill, /compact, ...) —
        // prepending a mode preamble would stop the agent from resolving it.
        if prompt.starts_with('/') {
            return prompt;
        }
        crate::providers::apply_interaction_mode_prefix(prompt, mode)
    }
}

pub(crate) async fn apply_session_config(
    connection: &ConnectionTo<Agent>,
    session_id: &str,
    kind: AgentKind,
    options: &SendOptions,
    config_options: Option<&[SessionConfigOption]>,
) -> anyhow::Result<()> {
    let config_options = match config_options {
        Some(c) => c,
        None => return Ok(()),
    };

    let session_id = SessionId::new(session_id.to_string());

    if let Some(model_opt) = config_options.iter().find(|o| o.id.0.as_ref() == "model") {
        let choices = select_values(model_opt);
        let requested = options.model.trim();
        // Devin's ACP model list is one entry per family (`swe-2-1-medium`),
        // while `devin models list` ids are variants (`swe-2.1`, `swe-2-1-max`).
        // An exact miss used to fall through to the first choice, which is the
        // paid Adaptive model, and that then dies on an empty Pro quota.
        let devin_pick = if kind == AgentKind::Devin && !requested.is_empty() {
            let thought_choices = config_options
                .iter()
                .find(|o| o.id.0.as_ref() == "thought_level")
                .map(select_values)
                .unwrap_or_default();
            let speed_choices = config_options
                .iter()
                .find(|o| o.id.0.as_ref() == "speed")
                .map(select_values)
                .unwrap_or_default();
            resolve_devin_model(requested, &choices, &thought_choices, &speed_choices)
        } else {
            None
        };
        let agy_pick = if kind == AgentKind::Antigravity && !requested.is_empty() {
            let thought_choices = config_options
                .iter()
                .find(|o| o.id.0.as_ref() == "thought_level")
                .map(select_values)
                .unwrap_or_default();
            resolve_antigravity_model(requested, &choices, &thought_choices)
        } else {
            None
        };

        if let Some(pick) = devin_pick {
            set_select_option(connection, &session_id, "model", &pick.model).await;
            if let Some(thought) = pick.thought {
                set_select_option(connection, &session_id, "thought_level", &thought).await;
            }
            if let Some(speed) = pick.speed {
                set_select_option(connection, &session_id, "speed", &speed).await;
            }
        } else if let Some((model, thought)) = agy_pick {
            set_select_option(connection, &session_id, "model", &model).await;
            if let Some(thought) = thought {
                set_select_option(connection, &session_id, "thought_level", &thought).await;
            }
        } else if (kind == AgentKind::Devin || kind == AgentKind::Antigravity)
            && !requested.is_empty()
        {
            tracing::warn!(
                session_id = %session_id,
                requested = %requested,
                "requested model did not match an ACP model, leaving the current one"
            );
        } else if !requested.is_empty() && choices.iter().any(|v| v == requested) {
            set_select_option(connection, &session_id, "model", requested).await;
        } else if !requested.is_empty() {
            tracing::warn!(
                session_id = %session_id,
                requested = %requested,
                "requested model not in ACP choices, leaving the current one"
            );
        }
    }

    // Antigravity's `mode` select is the same set as its session modes.
    // Set it here so a resumed session does not keep a stale config value
    // after `session/set_mode`.
    if kind == AgentKind::Antigravity {
        if let Some(mode_id) =
            kind.session_mode_id(&options.interaction_mode, &options.permission_mode)
        {
            let mode = mode_id.0.to_string();
            if let Some(mode_opt) = config_options.iter().find(|o| o.id.0.as_ref() == "mode") {
                let choices = select_values(mode_opt);
                if choices.iter().any(|v| v == &mode) {
                    set_select_option(connection, &session_id, "mode", &mode).await;
                }
            }
        }
    }

    // Agents that expose a `reasoning_effort` select option (Grok) get the
    // composer's effort choice applied here. Antigravity names the same
    // knob `thought_level`. An effort the agent does not advertise is
    // dropped rather than silently remapped, so the session keeps the
    // agent's own default. When the model id already carried a level, an
    // explicit composer choice replaces it.
    if let Some(requested) = options.reasoning_effort.as_deref() {
        let requested = requested.trim();
        let effort_opt = config_options
            .iter()
            .find(|o| o.id.0.as_ref() == "reasoning_effort")
            .or_else(|| {
                if kind == AgentKind::Antigravity {
                    config_options
                        .iter()
                        .find(|o| o.id.0.as_ref() == "thought_level")
                } else {
                    None
                }
            });
        if let Some(effort_opt) = effort_opt {
            let choices = select_values(effort_opt);
            let option_id = effort_opt.id.0.to_string();
            if !requested.is_empty() && choices.iter().any(|v| v == requested) {
                tracing::info!(session_id = %session_id, effort = %requested, "setting acp reasoning effort");
                if let Err(e) = connection
                    .send_request(SetSessionConfigOptionRequest::new(
                        session_id.clone(),
                        SessionConfigId::new(option_id),
                        SessionConfigOptionValue::value_id(requested.to_string()),
                    ))
                    .block_task()
                    .await
                {
                    tracing::warn!(session_id = %session_id, error = %e, "failed to set acp reasoning effort");
                }
            } else if !requested.is_empty() {
                tracing::warn!(
                    session_id = %session_id,
                    requested = %requested,
                    "reasoning effort not in ACP choices, keeping agent default"
                );
            }
        }
    }

    // An agent that advertises a select option for the output cap gets the
    // thread's override applied verbatim. ACP has no free-form number input,
    // so the cap is only sent when the requested value is one of the
    // agent's own choices; otherwise it stays display-only.
    if let Some(cap) = options.max_output_tokens {
        match output_token_option(config_options, cap) {
            Some(opt) => {
                let opt_id = opt.id.clone();
                tracing::info!(session_id = %session_id, value = %cap, "setting acp output token cap");
                if let Err(e) = connection
                    .send_request(SetSessionConfigOptionRequest::new(
                        session_id.clone(),
                        opt_id,
                        SessionConfigOptionValue::value_id(cap.to_string()),
                    ))
                    .block_task()
                    .await
                {
                    tracing::warn!(session_id = %session_id, error = %e, "failed to set acp output token cap");
                }
            }
            None => {
                tracing::debug!(
                    session_id = %session_id,
                    value = %cap,
                    "agent exposes no output-token option; cap is advisory only"
                );
            }
        }
    }

    if let Some(option_id) = kind.interaction_mode_option() {
        if let Some(interaction_opt) = config_options.iter().find(|o| o.id.0.as_ref() == option_id)
        {
            let choices = select_values(interaction_opt);
            let requested = options.interaction_mode.trim();
            let value = match kind.interaction_mode_value(requested, &choices) {
                Some(v) => v,
                None => {
                    if let Some(first) = choices.first() {
                        tracing::warn!(
                            session_id = %session_id,
                            requested = %requested,
                            value = %first,
                            "interaction mode not in ACP choices, using fallback"
                        );
                        first.clone()
                    } else {
                        tracing::warn!(
                            session_id = %session_id,
                            requested = %requested,
                            "ACP agent has no interaction mode choices, skipping"
                        );
                        return Ok(());
                    }
                }
            };

            if value != requested {
                tracing::info!(
                    session_id = %session_id,
                    requested = %requested,
                    value = %value,
                    "mapped interaction mode to provider value"
                );
            }

            tracing::info!(session_id = %session_id, value = %value, "setting acp interaction mode");
            if let Err(e) = connection
                .send_request(SetSessionConfigOptionRequest::new(
                    session_id.clone(),
                    SessionConfigId::new(option_id),
                    SessionConfigOptionValue::value_id(value),
                ))
                .block_task()
                .await
            {
                tracing::warn!(session_id = %session_id, error = %e, "failed to set acp interaction mode");
            }
        }
    }

    if let Some(option_id) = kind.permission_mode_option() {
        if let Some(mode_opt) = config_options.iter().find(|o| o.id.0.as_ref() == option_id) {
            let choices = select_values(mode_opt);
            let requested = options.permission_mode.trim();

            let mode = if choices.iter().any(|v| v == requested) {
                requested.to_string()
            } else if requested == "bypass" || requested == "yolo" {
                if let Some(v) = choices
                    .iter()
                    .find(|v| *v == "dangerous" || *v == "autonomous")
                {
                    tracing::warn!(
                        session_id = %session_id,
                        requested = %requested,
                        mode = %v,
                        "mapping permission mode alias to ACP mode"
                    );
                    v.clone()
                } else {
                    tracing::warn!(
                        session_id = %session_id,
                        requested = %requested,
                        "ACP agent has no auto-run mode, falling back"
                    );
                    if let Some(first) = choices.first() {
                        first.clone()
                    } else {
                        return Ok(());
                    }
                }
            } else if ["normal", "accept-edits", "smart", "ask", "plan"].contains(&requested) {
                if let Some(fallback) = choices
                    .iter()
                    .find(|v| *v == "normal")
                    .or_else(|| choices.first())
                {
                    tracing::warn!(
                        session_id = %session_id,
                        requested = %requested,
                        fallback = %fallback,
                        "permission mode not in ACP choices, falling back"
                    );
                    fallback.clone()
                } else {
                    return Ok(());
                }
            } else if let Some(first) = choices.first() {
                tracing::warn!(
                    session_id = %session_id,
                    requested = %requested,
                    first = %first,
                    "unknown permission mode, falling back to first available"
                );
                first.clone()
            } else {
                return Ok(());
            };

            tracing::info!(session_id = %session_id, mode = %mode, "setting acp mode");
            if let Err(e) = connection
                .send_request(SetSessionConfigOptionRequest::new(
                    session_id.clone(),
                    SessionConfigId::new(option_id),
                    SessionConfigOptionValue::value_id(mode),
                ))
                .block_task()
                .await
            {
                tracing::warn!(session_id = %session_id, error = %e, "failed to set acp mode");
            }
        }
    }

    Ok(())
}

/// Session-config option ids an agent might use for an output token cap.
const OUTPUT_TOKEN_OPTION_IDS: &[&str] = &[
    "max_output_tokens",
    "max_output_token",
    "output_tokens",
    "max_tokens",
];

/// The config option to set for an output-cap request: a select whose
/// choices contain the value verbatim. `None` when the agent exposes no
/// matching option.
fn output_token_option(
    config_options: &[SessionConfigOption],
    value: u64,
) -> Option<&SessionConfigOption> {
    let want = value.to_string();
    config_options.iter().find(|o| {
        OUTPUT_TOKEN_OPTION_IDS.contains(&o.id.0.as_ref()) && select_values(o).contains(&want)
    })
}

async fn set_select_option(
    connection: &ConnectionTo<Agent>,
    session_id: &SessionId,
    config_id: &str,
    value: &str,
) {
    tracing::info!(session_id = %session_id, config_id, value, "setting acp config option");
    if let Err(e) = connection
        .send_request(SetSessionConfigOptionRequest::new(
            session_id.clone(),
            SessionConfigId::new(config_id),
            SessionConfigOptionValue::value_id(value.to_string()),
        ))
        .block_task()
        .await
    {
        tracing::warn!(
            session_id = %session_id,
            config_id,
            error = %e,
            "failed to set acp config option"
        );
    }
}

struct DevinModelPick {
    model: String,
    thought: Option<String>,
    speed: Option<String>,
}

/// Map a `devin models list` uid onto the ACP family select plus thought and
/// speed. Exact ACP ids only set the model and force standard speed, so a
/// previous Ultrafast choice cannot keep a free model on the paid meter.
fn resolve_devin_model(
    requested: &str,
    model_choices: &[String],
    thought_choices: &[String],
    speed_choices: &[String],
) -> Option<DevinModelPick> {
    let requested = requested.trim();
    if requested.is_empty() {
        return None;
    }
    if let Some(exact) = model_choices.iter().find(|v| v.as_str() == requested) {
        return Some(DevinModelPick {
            model: exact.clone(),
            thought: None,
            speed: map_speed(false, speed_choices),
        });
    }

    let normalized = normalize_model_id(requested);
    let (family, effort, fast) = split_devin_variant(&normalized);
    if family.is_empty() {
        return None;
    }
    let model = pick_family_choice(&family, model_choices)?;
    Some(DevinModelPick {
        model: model.clone(),
        thought: effort.and_then(|e| map_thought(&e, thought_choices)),
        speed: map_speed(fast, speed_choices),
    })
}

/// Map an `agy models` id onto the ACP family select plus thought level.
/// `gemini-helium-low` becomes model `gemini-helium` and thought `low`.
/// An id that is already a family choice only sets the model.
fn resolve_antigravity_model(
    requested: &str,
    model_choices: &[String],
    thought_choices: &[String],
) -> Option<(String, Option<String>)> {
    let requested = requested.trim();
    if requested.is_empty() {
        return None;
    }
    if let Some(exact) = model_choices.iter().find(|v| v.as_str() == requested) {
        return Some((exact.clone(), None));
    }
    // `xhigh` has to be tried before `high`, but a non-matching family is
    // skipped, so a shorter suffix cannot steal `gemini-helium-xhigh`.
    for effort in ["xhigh", "medium", "high", "low"] {
        let Some(family) = requested.strip_suffix(&format!("-{effort}")) else {
            continue;
        };
        if family.is_empty() {
            continue;
        }
        if let Some(model) = model_choices.iter().find(|v| v.as_str() == family) {
            let thought = thought_choices
                .iter()
                .find(|choice| choice.as_str() == effort)
                .cloned();
            return Some((model.clone(), thought));
        }
    }
    None
}

fn normalize_model_id(id: &str) -> String {
    id.trim().to_ascii_lowercase().replace('.', "-")
}

fn split_devin_variant(id: &str) -> (String, Option<String>, bool) {
    let mut rest = id.to_string();
    let mut fast = false;
    for suffix in ["-lightning", "-priority", "-ultrafast"] {
        if let Some(stripped) = rest.strip_suffix(suffix) {
            if !stripped.is_empty() {
                rest = stripped.to_string();
                fast = true;
                break;
            }
        }
    }
    for effort in ["xhigh", "medium", "high", "low", "max", "none"] {
        let suffix = format!("-{effort}");
        if let Some(stripped) = rest.strip_suffix(&suffix) {
            if !stripped.is_empty() {
                return (stripped.to_string(), Some(effort.to_string()), fast);
            }
        }
    }
    (rest, None, fast)
}

fn pick_family_choice<'a>(family: &str, choices: &'a [String]) -> Option<&'a String> {
    let matches: Vec<&String> = choices
        .iter()
        .filter(|choice| split_devin_variant(choice).0 == family)
        .collect();
    if matches.is_empty() {
        return None;
    }
    for prefer in [
        format!("{family}-medium"),
        format!("{family}-high"),
        format!("{family}-max"),
        family.to_string(),
    ] {
        if let Some(choice) = matches.iter().find(|choice| choice.as_str() == prefer) {
            return Some(*choice);
        }
    }
    matches.into_iter().next()
}

fn map_thought(effort: &str, choices: &[String]) -> Option<String> {
    let want: &[&str] = match effort {
        "max" => &["max"],
        "xhigh" => &["max", "xhigh", "high"],
        "high" => &["high"],
        "medium" => &["medium"],
        "low" => &["low", "medium"],
        "none" => &["none"],
        _ => return None,
    };
    want.iter().find_map(|name| {
        choices
            .iter()
            .find(|choice| choice.as_str() == *name)
            .cloned()
    })
}

fn map_speed(fast: bool, choices: &[String]) -> Option<String> {
    let want = if fast { "ultrafast" } else { "standard" };
    choices
        .iter()
        .find(|choice| choice.as_str() == want)
        .cloned()
}

pub(crate) fn select_values(opt: &SessionConfigOption) -> Vec<String> {
    match &opt.kind {
        SessionConfigKind::Select(select) => match &select.options {
            SessionConfigSelectOptions::Ungrouped(opts) => {
                opts.iter().map(|o| o.value.0.to_string()).collect()
            }
            SessionConfigSelectOptions::Grouped(groups) => groups
                .iter()
                .flat_map(|g| g.options.iter().map(|o| o.value.0.to_string()))
                .collect(),
            _ => Vec::new(),
        },
        _ => Vec::new(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use agent_client_protocol::schema::v1::SessionConfigSelectOption;

    #[test]
    fn devin_session_mode_id_maps_interaction_modes() {
        assert_eq!(
            AgentKind::Devin
                .session_mode_id("plan", "normal")
                .unwrap()
                .0
                .as_ref(),
            "plan"
        );
        assert_eq!(
            AgentKind::Devin
                .session_mode_id("ask", "normal")
                .unwrap()
                .0
                .as_ref(),
            "ask"
        );
        assert_eq!(
            AgentKind::Devin
                .session_mode_id("code", "normal")
                .unwrap()
                .0
                .as_ref(),
            "default"
        );
        assert_eq!(
            AgentKind::Devin
                .session_mode_id("unknown", "normal")
                .unwrap()
                .0
                .as_ref(),
            "default"
        );
    }

    #[test]
    fn opencode_uses_config_option_not_session_mode() {
        assert!(AgentKind::Opencode
            .session_mode_id("plan", "normal")
            .is_none());
        assert_eq!(AgentKind::Opencode.interaction_mode_option(), Some("mode"));
        assert!(AgentKind::Opencode.permission_mode_option().is_none());
    }

    #[test]
    fn grok_has_no_mode_options_and_stdio_args() {
        assert_eq!(AgentKind::Grok.id(), "grok");
        assert_eq!(AgentKind::Grok.name(), "Grok Code");
        assert_eq!(AgentKind::Grok.default_command(), "grok");
        assert_eq!(AgentKind::Grok.acp_args(), &["agent", "stdio"]);
        assert!(AgentKind::Grok.interaction_mode_option().is_none());
        assert!(AgentKind::Grok.permission_mode_option().is_none());
        assert!(AgentKind::Grok.session_mode_id("plan", "normal").is_none());
        assert!(AgentKind::Grok.version_manifest_url().is_none());
    }

    #[test]
    fn gemini_maps_permission_mode_to_approval_mode() {
        assert_eq!(AgentKind::Gemini.id(), "gemini");
        assert_eq!(AgentKind::Gemini.name(), "Gemini CLI");
        assert_eq!(AgentKind::Gemini.default_command(), "gemini");
        assert_eq!(AgentKind::Gemini.acp_args(), &["--experimental-acp"]);
        assert!(AgentKind::Gemini.interaction_mode_option().is_none());
        assert!(AgentKind::Gemini.permission_mode_option().is_none());
        assert!(AgentKind::Gemini.version_manifest_url().is_some());

        let mode = |interaction: &str, permission: &str| {
            AgentKind::Gemini
                .session_mode_id(interaction, permission)
                .unwrap()
                .0
                .to_string()
        };
        // The plan interaction mode picks the read-only plan mode outright.
        assert_eq!(mode("plan", "normal"), "plan");
        assert_eq!(mode("plan", "bypass"), "plan");
        // Everything else is permission-driven.
        assert_eq!(mode("code", "normal"), "default");
        assert_eq!(mode("code", "accept-edits"), "autoEdit");
        assert_eq!(mode("code", "smart"), "autoEdit");
        assert_eq!(mode("code", "bypass"), "yolo");
        assert_eq!(mode("code", "yolo"), "yolo");
        assert_eq!(mode("ask", "normal"), "default");
        assert_eq!(mode("code", "bogus"), "default");
    }

    #[test]
    fn antigravity_splits_model_id_into_family_and_thought() {
        let models = vec!["gemini-helium".to_string(), "gemini-4-hydrogen".to_string()];
        let thoughts = vec![
            "low".to_string(),
            "medium".to_string(),
            "high".to_string(),
            "xhigh".to_string(),
        ];
        assert_eq!(
            resolve_antigravity_model("gemini-helium-low", &models, &thoughts),
            Some(("gemini-helium".into(), Some("low".into())))
        );
        assert_eq!(
            resolve_antigravity_model("gemini-4-hydrogen-xhigh", &models, &thoughts),
            Some(("gemini-4-hydrogen".into(), Some("xhigh".into())))
        );
        assert_eq!(
            resolve_antigravity_model("gemini-helium", &models, &thoughts),
            Some(("gemini-helium".into(), None))
        );
        assert!(resolve_antigravity_model("gemini-3-flash", &models, &thoughts).is_none());
        assert!(resolve_antigravity_model("", &models, &thoughts).is_none());
    }

    #[test]
    fn antigravity_maps_permission_and_plan_modes() {
        assert_eq!(AgentKind::Antigravity.id(), "agy");
        assert_eq!(AgentKind::Antigravity.name(), "Antigravity CLI");
        assert_eq!(AgentKind::Antigravity.default_command(), "agy");
        assert_eq!(AgentKind::Antigravity.acp_args(), &["acp"]);
        assert!(AgentKind::Antigravity.interaction_mode_option().is_none());
        assert!(AgentKind::Antigravity.permission_mode_option().is_none());
        assert!(AgentKind::Antigravity.requires_advertised_session_mode());
        assert_eq!(
            AgentKind::Antigravity
                .session_mode_id("code", "normal")
                .unwrap()
                .0
                .as_ref(),
            "default"
        );
        assert_eq!(
            AgentKind::Antigravity
                .session_mode_id("code", "accept-edits")
                .unwrap()
                .0
                .as_ref(),
            "accept-edits"
        );
        assert_eq!(
            AgentKind::Antigravity
                .session_mode_id("code", "smart")
                .unwrap()
                .0
                .as_ref(),
            "auto"
        );
        assert_eq!(
            AgentKind::Antigravity
                .session_mode_id("code", "bypass")
                .unwrap()
                .0
                .as_ref(),
            "auto"
        );
        assert_eq!(
            AgentKind::Antigravity
                .session_mode_id("plan", "bypass")
                .unwrap()
                .0
                .as_ref(),
            "plan"
        );
        assert_eq!(
            AgentKind::Antigravity
                .session_mode_id("ask", "accept-edits")
                .unwrap()
                .0
                .as_ref(),
            "accept-edits"
        );
    }

    #[test]
    fn gemini_spawn_args_carry_the_model_flag() {
        assert_eq!(
            AgentKind::Gemini.extra_spawn_args("gemini-3.1-pro-preview"),
            vec!["--model", "gemini-3.1-pro-preview"]
        );
        assert_eq!(
            AgentKind::Gemini.extra_spawn_args("auto"),
            vec!["--model", "auto"]
        );
        // Empty or unsafe values emit no flag; a leading dash must never
        // become another CLI flag.
        assert!(AgentKind::Gemini.extra_spawn_args("").is_empty());
        assert!(AgentKind::Gemini.extra_spawn_args("  ").is_empty());
        assert!(AgentKind::Gemini.extra_spawn_args("--yolo").is_empty());
        assert!(AgentKind::Gemini.extra_spawn_args("a b").is_empty());
        // Non-Gemini agents never get extra args.
        assert!(AgentKind::Devin.extra_spawn_args("glm-5-2").is_empty());
        assert!(AgentKind::Grok.extra_spawn_args("grok-4.6").is_empty());
    }

    #[test]
    fn opencode_interaction_mode_maps_to_agent_choices() {
        let choices = vec!["build".to_string(), "plan".to_string()];
        assert_eq!(
            AgentKind::Opencode.interaction_mode_value("plan", &choices),
            Some("plan".to_string())
        );
        assert_eq!(
            AgentKind::Opencode.interaction_mode_value("code", &choices),
            Some("build".to_string())
        );
        assert_eq!(
            AgentKind::Opencode.interaction_mode_value("ask", &choices),
            Some("build".to_string())
        );
        assert_eq!(
            AgentKind::Opencode.interaction_mode_value("bogus", &choices),
            Some("build".to_string())
        );
    }

    #[test]
    fn devin_interaction_mode_prefers_requested_then_default() {
        let choices = vec!["default".to_string(), "plan".to_string(), "ask".to_string()];
        assert_eq!(
            AgentKind::Devin.interaction_mode_value("plan", &choices),
            Some("plan".to_string())
        );
        assert_eq!(
            AgentKind::Devin.interaction_mode_value("code", &choices),
            Some("default".to_string())
        );
        assert_eq!(
            AgentKind::Devin.interaction_mode_value("bogus", &choices),
            None
        );
    }

    #[test]
    fn output_token_option_matches_only_offered_values() {
        let opt = SessionConfigOption::select(
            "max_output_tokens",
            "Max output tokens",
            "4096",
            vec![
                SessionConfigSelectOption::new("2048", "2048"),
                SessionConfigSelectOption::new("4096", "4096"),
            ],
        );
        let other = SessionConfigOption::select(
            "model",
            "Model",
            "a",
            vec![SessionConfigSelectOption::new("4096", "a")],
        );
        let options = vec![other, opt];

        assert!(output_token_option(&options, 4096).is_some());
        // Not among the agent's choices: the cap is advisory, not sent.
        assert!(output_token_option(&options, 8192).is_none());
        // A select with a matching value but an unrelated id must not be hit.
        let model_only = vec![options[0].clone()];
        assert!(output_token_option(&model_only, 4096).is_none());
    }

    #[test]
    fn apply_interaction_mode_prefix_adds_plan_instruction() {
        let out = AcpProvider::apply_interaction_mode_prefix("hello".into(), "plan");
        assert!(out.contains("Plan mode"));
        assert!(out.contains("hello"));
        assert!(out.contains("do not run tools"));
        assert!(out.contains("proposed_plan"));
    }

    #[test]
    fn apply_interaction_mode_prefix_adds_ask_instruction() {
        let out = AcpProvider::apply_interaction_mode_prefix("hi".into(), "ask");
        assert!(out.contains("Ask mode"));
        assert!(out.contains("hi"));
        assert!(out.contains("do not use tools"));
    }

    #[test]
    fn apply_interaction_mode_prefix_adds_code_plan_hint() {
        let out = AcpProvider::apply_interaction_mode_prefix("go".into(), "code");
        assert!(out.starts_with("go\n\n"));
        assert!(out.contains("update_plan"));
    }

    #[test]
    fn apply_interaction_mode_prefix_leaves_slash_commands_alone() {
        // A leading / is a native ACP command — a mode preamble in front of
        // it would stop the agent from resolving the command name.
        let out = AcpProvider::apply_interaction_mode_prefix("/review src".into(), "plan");
        assert_eq!(out, "/review src");
    }

    fn devin_choices() -> (Vec<String>, Vec<String>, Vec<String>) {
        (
            vec![
                "adaptive".into(),
                "swe-2-1-medium".into(),
                "swe-2-high".into(),
                "swe-2-flash-medium".into(),
                "glm-5-2".into(),
                "kimi-k3-1-pro-max".into(),
            ],
            vec!["medium".into(), "high".into(), "max".into()],
            vec!["standard".into(), "ultrafast".into()],
        )
    }

    #[test]
    fn devin_family_slug_maps_to_free_model_not_adaptive() {
        let (models, thought, speed) = devin_choices();
        for requested in ["swe-2.1", "swe-2-1", "SWE-2.1"] {
            let pick = resolve_devin_model(requested, &models, &thought, &speed).unwrap();
            assert_eq!(pick.model, "swe-2-1-medium", "{requested}");
            assert_eq!(pick.thought, None, "{requested}");
            assert_eq!(pick.speed.as_deref(), Some("standard"), "{requested}");
        }
    }

    #[test]
    fn devin_variant_sets_thought_and_keeps_standard_speed() {
        let (models, thought, speed) = devin_choices();
        let max = resolve_devin_model("swe-2-flash-max", &models, &thought, &speed).unwrap();
        assert_eq!(max.model, "swe-2-flash-medium");
        assert_eq!(max.thought.as_deref(), Some("max"));
        assert_eq!(max.speed.as_deref(), Some("standard"));

        let high = resolve_devin_model("swe-2-1-high", &models, &thought, &speed).unwrap();
        assert_eq!(high.model, "swe-2-1-medium");
        assert_eq!(high.thought.as_deref(), Some("high"));

        let xhigh = resolve_devin_model("swe-2-1-xhigh", &models, &thought, &speed).unwrap();
        assert_eq!(xhigh.thought.as_deref(), Some("max"));

        let low = resolve_devin_model("swe-2-1-low", &models, &thought, &speed).unwrap();
        assert_eq!(low.thought.as_deref(), Some("medium"));

        let swe2 = resolve_devin_model("swe-2-max", &models, &thought, &speed).unwrap();
        assert_eq!(swe2.model, "swe-2-high");
        assert_eq!(swe2.thought.as_deref(), Some("max"));
    }

    #[test]
    fn devin_lightning_variant_selects_ultrafast() {
        let (models, thought, speed) = devin_choices();
        let pick = resolve_devin_model("swe-2-1-max-lightning", &models, &thought, &speed).unwrap();
        assert_eq!(pick.model, "swe-2-1-medium");
        assert_eq!(pick.thought.as_deref(), Some("max"));
        assert_eq!(pick.speed.as_deref(), Some("ultrafast"));
    }

    #[test]
    fn devin_exact_acp_id_does_not_rewrite_thought() {
        let (models, thought, speed) = devin_choices();
        let pick = resolve_devin_model("swe-2-high", &models, &thought, &speed).unwrap();
        assert_eq!(pick.model, "swe-2-high");
        assert_eq!(pick.thought, None);
        assert_eq!(pick.speed.as_deref(), Some("standard"));

        let kimi = resolve_devin_model("kimi-k3-1-pro-max", &models, &thought, &speed).unwrap();
        assert_eq!(kimi.model, "kimi-k3-1-pro-max");
        assert_eq!(kimi.thought, None);
    }

    #[test]
    fn devin_unknown_model_is_not_remapped_to_adaptive() {
        let (models, thought, speed) = devin_choices();
        assert!(resolve_devin_model("not-a-model", &models, &thought, &speed).is_none());
        assert!(resolve_devin_model("  ", &models, &thought, &speed).is_none());
    }
}
