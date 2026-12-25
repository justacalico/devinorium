pub fn valid_permission_mode(mode: &str) -> bool {
    matches!(mode, "normal" | "accept-edits" | "smart" | "bypass")
}

pub fn valid_interaction_mode(mode: &str) -> bool {
    matches!(mode, "code" | "plan" | "ask")
}

pub fn permission_rank(mode: &str) -> Option<u8> {
    match mode {
        "normal" => Some(0),
        "accept-edits" => Some(1),
        "smart" => Some(2),
        "bypass" => Some(3),
        _ => None,
    }
}

pub fn interaction_rank(mode: &str) -> Option<u8> {
    match mode {
        "ask" => Some(0),
        "plan" => Some(1),
        "code" => Some(2),
        _ => None,
    }
}

pub fn permission_allowed(ceiling: &str, requested: &str) -> bool {
    match (permission_rank(ceiling), permission_rank(requested)) {
        (Some(ceiling), Some(requested)) => requested <= ceiling,
        _ => false,
    }
}

pub fn interaction_allowed(ceiling: &str, requested: &str) -> bool {
    match (interaction_rank(ceiling), interaction_rank(requested)) {
        (Some(ceiling), Some(requested)) => requested <= ceiling,
        _ => false,
    }
}

pub fn valid_idempotency_key(key: &str) -> bool {
    !key.is_empty()
        && key.len() <= 128
        && key
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.' | b':'))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn permission_modes_are_ordered() {
        assert!(permission_allowed("bypass", "normal"));
        assert!(permission_allowed("smart", "accept-edits"));
        assert!(!permission_allowed("normal", "smart"));
        assert!(!permission_allowed("smart", "bypass"));
    }

    #[test]
    fn interaction_modes_are_ordered() {
        assert!(interaction_allowed("code", "ask"));
        assert!(interaction_allowed("code", "plan"));
        assert!(!interaction_allowed("plan", "code"));
        assert!(!interaction_allowed("ask", "plan"));
    }

    #[test]
    fn idempotency_keys_are_bounded() {
        assert!(valid_idempotency_key("launch:abc-1"));
        assert!(!valid_idempotency_key(""));
        assert!(!valid_idempotency_key("bad key"));
        assert!(!valid_idempotency_key(&"x".repeat(129)));
    }
}
