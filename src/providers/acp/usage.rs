use agent_client_protocol::schema::v1::{Meta, PromptResponse};

use super::spec::AgentKind;
use crate::providers::UsageSnapshot;

pub(crate) fn usage_from_prompt_response(
    kind: AgentKind,
    response: &PromptResponse,
) -> Option<UsageSnapshot> {
    if kind == AgentKind::Grok {
        if let Some(usage) = response.meta.as_ref().and_then(grok_usage_from_meta) {
            return Some(usage);
        }
    }
    response.usage.as_ref().map(|usage| {
        let mut snap = usage_from_acp(usage);
        // Antigravity advertises turn usage and the counters on a follow-up
        // turn are that turn only, not a session total.
        if kind == AgentKind::Antigravity {
            snap.per_turn = true;
        }
        snap
    })
}

fn usage_from_acp(usage: &agent_client_protocol::schema::v1::Usage) -> UsageSnapshot {
    UsageSnapshot {
        input_tokens: usage.input_tokens,
        output_tokens: usage.output_tokens,
        thought_tokens: usage.thought_tokens.unwrap_or(0),
        cached_read_tokens: usage.cached_read_tokens.unwrap_or(0),
        cached_write_tokens: usage.cached_write_tokens.unwrap_or(0),
        total_tokens: usage.total_tokens,
        cost_amount: None,
        cost_currency: None,
        per_turn: false,
    }
}

fn grok_usage_from_meta(meta: &Meta) -> Option<UsageSnapshot> {
    let usage = meta.get("usage")?.as_object()?;
    let number = |key: &str| usage.get(key).and_then(|v| v.as_u64()).unwrap_or(0);
    let input_tokens = number("inputTokens");
    let output_tokens = number("outputTokens");
    let total_tokens = number("totalTokens");
    let cached_read_tokens = number("cachedReadTokens");
    let cached_write_tokens = number("cacheCreationTokens");
    let thought_tokens = number("reasoningTokens");
    let ticks = usage.get("costUsdTicks").and_then(|v| v.as_u64());

    if input_tokens == 0
        && output_tokens == 0
        && total_tokens == 0
        && cached_read_tokens == 0
        && cached_write_tokens == 0
        && thought_tokens == 0
        && ticks.unwrap_or(0) == 0
    {
        return None;
    }

    Some(UsageSnapshot {
        input_tokens,
        output_tokens,
        thought_tokens,
        cached_read_tokens,
        cached_write_tokens,
        total_tokens: if total_tokens == 0 {
            input_tokens + output_tokens
        } else {
            total_tokens
        },
        cost_amount: ticks.map(|t| t as f64 / 10_000_000_000.0),
        cost_currency: ticks.map(|_| "USD".to_string()),
        per_turn: true,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn grok_meta_usage_becomes_turn_scoped_snapshot() {
        let meta: Meta = serde_json::from_value(serde_json::json!({
            "usage": {
                "inputTokens": 18673,
                "outputTokens": 24,
                "totalTokens": 18697,
                "cachedReadTokens": 18432,
                "cacheCreationTokens": 12,
                "reasoningTokens": 23,
                "costUsdTicks": 98420000
            }
        }))
        .unwrap();

        let usage = grok_usage_from_meta(&meta).unwrap();
        assert!(usage.per_turn);
        assert_eq!(usage.input_tokens, 18673);
        assert_eq!(usage.output_tokens, 24);
        assert_eq!(usage.total_tokens, 18697);
        assert_eq!(usage.cached_read_tokens, 18432);
        assert_eq!(usage.cached_write_tokens, 12);
        assert_eq!(usage.thought_tokens, 23);
        assert!((usage.cost_amount.unwrap() - 0.009842).abs() < 1e-12);
        assert_eq!(usage.cost_currency.as_deref(), Some("USD"));
    }

    #[test]
    fn grok_meta_without_usage_or_counters_has_no_snapshot() {
        let empty: Meta = serde_json::Map::new();
        assert!(grok_usage_from_meta(&empty).is_none());

        let zero: Meta = serde_json::from_value(serde_json::json!({
            "usage": {
                "inputTokens": 0,
                "outputTokens": 0,
                "totalTokens": 0
            }
        }))
        .unwrap();
        assert!(grok_usage_from_meta(&zero).is_none());
    }

    #[test]
    fn grok_wire_response_preserves_usage_meta() {
        let response: PromptResponse = serde_json::from_value(serde_json::json!({
            "stopReason": "end_turn",
            "_meta": {
                "usage": {
                    "inputTokens": 10,
                    "outputTokens": 4,
                    "totalTokens": 14,
                    "costUsdTicks": 1000000
                }
            }
        }))
        .unwrap();

        let usage = usage_from_prompt_response(AgentKind::Grok, &response).unwrap();
        assert!(usage.per_turn);
        assert_eq!(usage.input_tokens, 10);
        assert_eq!(usage.output_tokens, 4);
        assert!(usage.cost_amount.is_some());
        assert!(usage_from_prompt_response(AgentKind::Devin, &response).is_none());
    }

    #[test]
    fn antigravity_wire_usage_is_per_turn() {
        let response: PromptResponse = serde_json::from_value(serde_json::json!({
            "stopReason": "end_turn",
            "usage": {
                "inputTokens": 2290,
                "outputTokens": 22,
                "cachedReadTokens": 10266,
                "cachedWriteTokens": 0,
                "thoughtTokens": 20,
                "totalTokens": 12578
            }
        }))
        .unwrap();

        let usage = usage_from_prompt_response(AgentKind::Antigravity, &response).unwrap();
        assert!(usage.per_turn);
        assert_eq!(usage.input_tokens, 2290);
        assert_eq!(usage.output_tokens, 22);
        assert_eq!(usage.cached_read_tokens, 10266);
        assert_eq!(usage.thought_tokens, 20);
        assert_eq!(usage.total_tokens, 12578);

        let cumulative = usage_from_prompt_response(AgentKind::Devin, &response).unwrap();
        assert!(!cumulative.per_turn);
        assert_eq!(cumulative.input_tokens, 2290);
    }

    #[test]
    fn grok_meta_wins_over_typed_usage() {
        let meta: Meta = serde_json::from_value(serde_json::json!({
            "usage": {
                "inputTokens": 10,
                "outputTokens": 4,
                "totalTokens": 14,
                "costUsdTicks": 1000000
            }
        }))
        .unwrap();
        let response = PromptResponse::new(agent_client_protocol::schema::v1::StopReason::EndTurn)
            .usage(agent_client_protocol::schema::v1::Usage::new(30, 20, 10))
            .meta(meta);

        let usage = usage_from_prompt_response(AgentKind::Grok, &response).unwrap();
        assert!(usage.per_turn);
        assert_eq!(usage.input_tokens, 10);
        assert!(usage.cost_amount.is_some());
    }
}
