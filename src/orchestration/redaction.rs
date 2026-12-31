use serde_json::Value;

use crate::providers::instances::InstanceEnvVar;
use crate::AppState;

pub struct RedactionSet {
    secrets: Vec<String>,
}

impl RedactionSet {
    pub async fn load(state: &AppState, user_id: i64) -> Self {
        let mut secrets = Vec::new();
        if let Some(token) = state.config.local_token.as_deref() {
            push_secret(&mut secrets, token);
        }
        if let Ok(rows) = state.db.list_provider_instances().await {
            for row in rows {
                if let Ok(environment) =
                    serde_json::from_str::<Vec<InstanceEnvVar>>(&row.environment)
                {
                    for variable in environment {
                        push_secret(&mut secrets, &variable.value);
                    }
                }
            }
        }
        if let Ok(servers) = state.db.get_mcp_servers(user_id).await {
            for server in servers {
                for value in server.env.values().chain(server.headers.values()) {
                    push_secret(&mut secrets, value);
                }
            }
        }
        if let Ok(machines) = state.db.list_machines().await {
            for machine in machines {
                push_secret(&mut secrets, &machine.password);
                push_secret(&mut secrets, &machine.ssh_key);
            }
        }
        if let Ok(Some(user)) = state.db.get_user_by_id(user_id).await {
            push_secret(&mut secrets, &user.password_hash);
            if let Some(secret) = user.totp_secret.as_deref() {
                push_secret(&mut secrets, secret);
            }
            if let Some(secret) = user.totp_pending_secret.as_deref() {
                push_secret(&mut secrets, secret);
            }
        }
        secrets.sort_by_key(|secret| std::cmp::Reverse(secret.len()));
        Self { secrets }
    }

    pub fn redact_value(&self, value: &mut Value) {
        match value {
            Value::String(text) => *text = self.redact_text(text),
            Value::Array(items) => items.iter_mut().for_each(|item| self.redact_value(item)),
            Value::Object(map) => {
                let image_data = map.get("type").and_then(Value::as_str) == Some("image");
                for (key, item) in map.iter_mut() {
                    if !(image_data && key == "data") {
                        self.redact_value(item);
                    }
                }
            }
            _ => {}
        }
    }

    pub fn redact_text(&self, text: &str) -> String {
        let mut out = text.to_string();
        for secret in &self.secrets {
            out = replace_secret(&out, secret);
        }
        out = redact_session_cookies(&out);
        redact_private_keys(&out)
    }
}

pub async fn redact_output(state: &AppState, user_id: i64, value: &mut Value) {
    crate::machine_grants::redact_value(value);
    crate::orchestration_grants::redact_value(value);
    RedactionSet::load(state, user_id).await.redact_value(value);
}

fn push_secret(secrets: &mut Vec<String>, value: &str) {
    let value = value.trim();
    if !value.is_empty() && !secrets.iter().any(|existing| existing == value) {
        secrets.push(value.to_string());
    }
}

fn replace_secret(text: &str, secret: &str) -> String {
    if secret.len() >= 8 || !secret.is_ascii() {
        return text.replace(secret, "[redacted]");
    }
    let mut out = String::with_capacity(text.len());
    let mut rest = text;
    while let Some(index) = rest.find(secret) {
        let before = rest[..index].chars().next_back();
        let after = rest[index + secret.len()..].chars().next();
        let bounded = before.is_some_and(|c| c.is_ascii_alphanumeric() || c == '_')
            || after.is_some_and(|c| c.is_ascii_alphanumeric() || c == '_');
        if bounded {
            out.push_str(&rest[..index + secret.len()]);
        } else {
            out.push_str(&rest[..index]);
            out.push_str("[redacted]");
        }
        rest = &rest[index + secret.len()..];
    }
    out.push_str(rest);
    out
}

fn redact_session_cookies(text: &str) -> String {
    let regex = session_cookie_regex();
    regex.replace_all(text, "$1[redacted]").into_owned()
}

fn redact_private_keys(text: &str) -> String {
    let regex = private_key_regex();
    regex.replace_all(text, "[redacted]").into_owned()
}

fn session_cookie_regex() -> &'static regex::Regex {
    static REGEX: std::sync::OnceLock<regex::Regex> = std::sync::OnceLock::new();
    REGEX.get_or_init(|| regex::Regex::new(r"(?i)(devinorium_session=)[^;\s]+").unwrap())
}

fn private_key_regex() -> &'static regex::Regex {
    static REGEX: std::sync::OnceLock<regex::Regex> = std::sync::OnceLock::new();
    REGEX.get_or_init(|| {
        regex::Regex::new(
            r"(?s)-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----.*?-----END [A-Z0-9 ]*PRIVATE KEY-----",
        )
        .unwrap()
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn short_secrets_only_redact_as_tokens() {
        assert_eq!(
            replace_secret("abc abc123 xabc abc", "abc"),
            "[redacted] abc123 xabc [redacted]"
        );
    }

    #[test]
    fn image_data_is_not_corrupted_by_secret_replacement() {
        let redaction = RedactionSet {
            secrets: vec!["abc12345".into()],
        };
        let mut value = serde_json::json!({
            "type": "image",
            "data": "abc12345moreimagedata",
            "mimeType": "image/jpeg",
        });
        redaction.redact_value(&mut value);
        assert_eq!(value["data"], "abc12345moreimagedata");

        let mut text = serde_json::json!({"type": "text", "text": "abc12345"});
        redaction.redact_value(&mut text);
        assert_eq!(text["text"], "[redacted]");
    }

    #[test]
    fn long_secrets_redact_inside_larger_text() {
        assert_eq!(
            replace_secret("xxsecretvalueyy", "secretvalue"),
            "xx[redacted]yy"
        );
    }

    #[test]
    fn cookie_and_private_key_shapes_are_redacted() {
        let text = "devinorium_session=abc123; other=1\n-----BEGIN OPENSSH PRIVATE KEY-----\nsecret\n-----END OPENSSH PRIVATE KEY-----";
        let out = redact_private_keys(&redact_session_cookies(text));
        assert!(out.contains("devinorium_session=[redacted]"));
        assert!(!out.contains("abc123"));
        assert!(!out.contains("secret"));
    }
}
