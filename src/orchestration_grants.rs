use std::collections::HashMap;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

const GRANT_TTL: Duration = Duration::from_secs(24 * 60 * 60);
const GRANT_TABLE_CAP: usize = 4096;

#[derive(Debug)]
struct Grant {
    user_id: i64,
    thread_id: String,
    run_id: String,
    permission_mode: String,
    interaction_mode: String,
    node_id: Option<String>,
    created_at: Instant,
}

#[derive(Debug, Clone)]
pub struct OrchestrationGrantInfo {
    pub user_id: i64,
    pub thread_id: String,
    pub run_id: String,
    pub permission_mode: String,
    pub interaction_mode: String,
    pub node_id: Option<String>,
}

#[derive(Clone, Default)]
pub struct OrchestrationGrants {
    inner: Arc<Mutex<HashMap<String, Grant>>>,
}

impl OrchestrationGrants {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn create(
        &self,
        user_id: i64,
        thread_id: String,
        run_id: String,
        permission_mode: String,
        interaction_mode: String,
        node_id: Option<String>,
    ) -> String {
        let mut bytes = [0u8; 32];
        use rand::RngCore;
        rand::thread_rng().fill_bytes(&mut bytes);
        let token = format!("dorc_{}", hex::encode(bytes));
        let mut map = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        if map.len() >= GRANT_TABLE_CAP {
            let now = Instant::now();
            map.retain(|_, g| now.duration_since(g.created_at) < GRANT_TTL);
            while map.len() >= GRANT_TABLE_CAP {
                match map
                    .iter()
                    .min_by_key(|(_, g)| g.created_at)
                    .map(|(k, _)| k.clone())
                {
                    Some(oldest) => {
                        map.remove(&oldest);
                    }
                    None => break,
                }
            }
        }
        map.insert(
            token.clone(),
            Grant {
                user_id,
                thread_id,
                run_id,
                permission_mode,
                interaction_mode,
                node_id,
                created_at: Instant::now(),
            },
        );
        token
    }

    pub fn lookup(&self, token: &str) -> Option<OrchestrationGrantInfo> {
        let mut map = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        match map.get(token) {
            Some(grant) if Instant::now().duration_since(grant.created_at) < GRANT_TTL => {
                Some(OrchestrationGrantInfo {
                    user_id: grant.user_id,
                    thread_id: grant.thread_id.clone(),
                    run_id: grant.run_id.clone(),
                    permission_mode: grant.permission_mode.clone(),
                    interaction_mode: grant.interaction_mode.clone(),
                    node_id: grant.node_id.clone(),
                })
            }
            Some(_) => {
                map.remove(token);
                None
            }
            None => None,
        }
    }

    pub fn revoke_thread(&self, thread_id: &str) {
        let mut map = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        map.retain(|_, g| g.thread_id != thread_id);
    }
}

pub fn redact_tokens(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut rest = text;
    while let Some(idx) = rest.find("dorc_") {
        let after = &rest[idx + 5..];
        let hex_len = after.chars().take_while(|c| c.is_ascii_hexdigit()).count();
        if hex_len >= 32 {
            out.push_str(&rest[..idx]);
            out.push_str("dorc_[redacted]");
            rest = &after[hex_len..];
        } else {
            out.push_str(&rest[..idx + 5]);
            rest = after;
        }
    }
    out.push_str(rest);
    out
}

pub fn redact_value(v: &mut serde_json::Value) {
    match v {
        serde_json::Value::String(s) => *s = redact_tokens(s),
        serde_json::Value::Array(items) => items.iter_mut().for_each(redact_value),
        serde_json::Value::Object(map) => map.values_mut().for_each(redact_value),
        _ => {}
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn grant_carries_run_scope() {
        let grants = OrchestrationGrants::new();
        let token = grants.create(
            7,
            "t1".into(),
            "r1".into(),
            "smart".into(),
            "plan".into(),
            None,
        );
        let info = grants.lookup(&token).unwrap();
        assert_eq!(info.user_id, 7);
        assert_eq!(info.thread_id, "t1");
        assert_eq!(info.run_id, "r1");
        assert_eq!(info.permission_mode, "smart");
        assert_eq!(info.interaction_mode, "plan");
    }

    #[test]
    fn expired_grants_stop_resolving() {
        let grants = OrchestrationGrants::new();
        let token = grants.create(
            1,
            "t".into(),
            "r".into(),
            "normal".into(),
            "code".into(),
            None,
        );
        grants
            .inner
            .lock()
            .unwrap()
            .get_mut(&token)
            .unwrap()
            .created_at = Instant::now() - GRANT_TTL - Duration::from_secs(1);
        assert!(grants.lookup(&token).is_none());
    }

    #[test]
    fn revoke_thread_drops_its_grants() {
        let grants = OrchestrationGrants::new();
        let token = grants.create(
            1,
            "t".into(),
            "r".into(),
            "normal".into(),
            "code".into(),
            None,
        );
        grants.revoke_thread("t");
        assert!(grants.lookup(&token).is_none());
    }

    #[test]
    fn grant_table_stays_bounded() {
        let grants = OrchestrationGrants::new();
        for _ in 0..GRANT_TABLE_CAP + 10 {
            grants.create(
                1,
                "t".into(),
                "r".into(),
                "normal".into(),
                "code".into(),
                None,
            );
        }
        assert!(grants.inner.lock().unwrap().len() <= GRANT_TABLE_CAP);
    }

    #[test]
    fn redact_strips_grant_tokens_only() {
        let token = format!("dorc_{}", "a".repeat(64));
        let text = format!("Bearer {token} dorc_short");
        let out = redact_tokens(&text);
        assert!(out.contains("Bearer dorc_[redacted]"));
        assert!(out.contains("dorc_short"));
        assert!(!out.contains(&token));
    }
}
