//! Translate Codex app-server notifications into message parts.
//!
//! Codex streams text as `item/agentMessage/delta` and reasoning as
//! `item/reasoning/*Delta`, and reports tool-ish work as `item/started` /
//! `item/completed` carrying a typed [`Item`]. Each streamed item gets one
//! part that is updated in place, so the SSE consumer sees ordered
//! `New`/`Update` events just like with the ACP providers.

use std::collections::{HashMap, HashSet};

use serde_json::Value;

use crate::providers::acp::content::truncate_preview;
use crate::providers::{
    append_output_tail, bounded_output, MessagePart, PartEvent, ToolCallEvent, UsageSnapshot,
    TOOL_OUTPUT_TAIL_BYTES,
};

use super::wire::{Item, TokenBreakdown, TokenUsage};

/// Per-turn accumulator: maps codex item ids to the part they own.
#[derive(Default)]
pub struct TurnTranslator {
    tool_items: HashMap<String, usize>,
    /// Item ids whose content already arrived through deltas; the completed
    /// item is then not re-emitted.
    streamed: HashSet<String>,
    /// Bounded tail of `*/outputDelta` text for tool items that have not
    /// reported a final `aggregatedOutput` yet.
    output_buffers: HashMap<String, OutputBuffer>,
    /// Latest cumulative session usage. Cached prompt re-reads stay in
    /// `cached_read_tokens` and are left out of `input_tokens` and `total_tokens`.
    pub usage: Option<UsageSnapshot>,
}

#[derive(Default)]
struct OutputBuffer {
    text: String,
    truncated: bool,
}

impl OutputBuffer {
    fn push(&mut self, delta: &str) {
        self.truncated = append_output_tail(&mut self.text, delta, self.truncated);
    }
}

/// Codex `total.inputTokens` and `total.totalTokens` add the full prompt of
/// every model call in the thread, and cache hits are most of that prompt.
/// A long tool loop then reports tens of millions of tokens for a few
/// hundred thousand of real usage. Codex's own status line uses
/// `blended_total`: uncached input plus output. Cache hits stay visible on
/// their own counter.
fn usage_from_totals(total: &TokenBreakdown) -> UsageSnapshot {
    let uncached = total.input_tokens.saturating_sub(total.cached_input_tokens);
    UsageSnapshot {
        input_tokens: uncached,
        output_tokens: total.output_tokens,
        thought_tokens: total.reasoning_output_tokens,
        cached_read_tokens: total.cached_input_tokens,
        cached_write_tokens: total.cache_write_input_tokens,
        total_tokens: uncached.saturating_add(total.output_tokens),
        cost_amount: None,
        cost_currency: None,
        per_turn: false,
    }
}

impl TurnTranslator {
    pub fn new() -> Self {
        Self::default()
    }

    /// Feed one server notification. Returns a part event to forward, if the
    /// notification produced or updated a part.
    pub fn apply(
        &mut self,
        method: &str,
        params: &Value,
        parts: &mut Vec<MessagePart>,
    ) -> Option<PartEvent> {
        match method {
            "item/agentMessage/delta" | "item/plan/delta" => {
                let (item_id, delta) = (str_field(params, "itemId")?, str_field(params, "delta")?);
                self.streamed.insert(item_id);
                let part = MessagePart::text(delta);
                push_coalesced(parts, &part);
                Some(PartEvent::New(part))
            }
            "item/reasoning/summaryTextDelta" | "item/reasoning/textDelta" => {
                let (item_id, delta) = (str_field(params, "itemId")?, str_field(params, "delta")?);
                self.streamed.insert(item_id);
                let part = MessagePart::thinking(delta);
                push_coalesced(parts, &part);
                Some(PartEvent::New(part))
            }
            "item/commandExecution/outputDelta" | "item/fileChange/outputDelta" => {
                let (item_id, delta) = (str_field(params, "itemId")?, str_field(params, "delta")?);
                if let Some(&idx) = self.tool_items.get(&item_id) {
                    return Some(self.refresh_tool_output(parts, idx, &delta));
                }
                self.output_buffers.entry(item_id).or_default().push(&delta);
                None
            }
            "item/started" | "item/completed" => {
                let item: Item = serde_json::from_value(params.get("item")?.clone()).ok()?;
                self.apply_item(item, parts, method == "item/completed")
            }
            "thread/tokenUsage/updated" => {
                let usage: TokenUsage =
                    serde_json::from_value(params.get("tokenUsage")?.clone()).ok()?;
                self.usage = Some(usage_from_totals(&usage.total));
                None
            }
            _ => None,
        }
    }

    /// Re-emit a tool part after its output changed. The provider's canonical
    /// part carries the bounded tail for reconnects and persistence, while the
    /// wire event carries only the new delta; clients append it themselves.
    fn refresh_tool_output(
        &mut self,
        parts: &mut [MessagePart],
        idx: usize,
        delta: &str,
    ) -> PartEvent {
        if let MessagePart::ToolCall { payload } = &parts[idx] {
            let mut ev = payload.clone();
            let mut output = ev.output.take().unwrap_or_default();
            ev.output_truncated = append_output_tail(&mut output, delta, ev.output_truncated);
            ev.output = (!output.is_empty()).then_some(output);
            ev.output_preview = ev.output.as_deref().map(|o| truncate_preview(o, 120));
            ev.output_delta = None;
            let part = MessagePart::tool_call(ev.clone());
            parts[idx] = part;

            let (wire_delta, _) = crate::providers::output_tail(delta, TOOL_OUTPUT_TAIL_BYTES);
            ev.output = None;
            ev.output_delta = Some(wire_delta);
            return PartEvent::Update(MessagePart::tool_call(ev));
        }
        PartEvent::Update(parts[idx].clone())
    }

    /// Create or update the part for a completed/started item.
    fn apply_item(
        &mut self,
        item: Item,
        parts: &mut Vec<MessagePart>,
        completed: bool,
    ) -> Option<PartEvent> {
        match item.kind.as_str() {
            "agentMessage" | "plan" if completed => {
                if self.streamed.contains(&item.id) {
                    return None;
                }
                self.streamed.insert(item.id.clone());
                let text = item.fields.get("text")?.as_str()?;
                if text.is_empty() {
                    return None;
                }
                let part = MessagePart::text(text);
                parts.push(part.clone());
                Some(PartEvent::New(part))
            }
            "reasoning" if completed => {
                if self.streamed.contains(&item.id) {
                    return None;
                }
                self.streamed.insert(item.id.clone());
                let text = string_list(&item.fields, "summary")
                    .into_iter()
                    .chain(string_list(&item.fields, "content"))
                    .collect::<Vec<_>>()
                    .join("\n");
                if text.is_empty() {
                    return None;
                }
                let part = MessagePart::thinking(text);
                parts.push(part.clone());
                Some(PartEvent::New(part))
            }
            "commandExecution" => Some(self.upsert_tool(parts, command_event(&item))),
            "fileChange" => Some(self.upsert_tool(parts, file_change_event(&item))),
            "mcpToolCall" | "dynamicToolCall" | "collabAgentToolCall" => {
                Some(self.upsert_tool(parts, tool_event(&item)))
            }
            "webSearch" if completed => {
                let query = item
                    .fields
                    .get("query")
                    .and_then(Value::as_str)
                    .unwrap_or("web search");
                Some(self.upsert_tool(
                    parts,
                    ToolCallEvent {
                        id: item.id.clone(),
                        title: format!("Search: {query}"),
                        kind: "search".into(),
                        status: "completed".into(),
                        command: Some(query.to_string()),
                        output: None,
                        output_delta: None,
                        output_truncated: false,
                        output_preview: None,
                        changed_files: vec![],
                        diffs: vec![],
                    },
                ))
            }
            _ => None,
        }
    }

    fn upsert_tool(&mut self, parts: &mut Vec<MessagePart>, ev: ToolCallEvent) -> PartEvent {
        // Merge output deltas that arrived before the item did. The buffer is
        // only needed until the item exists; afterwards deltas update the part
        // directly.
        let buffered = self.output_buffers.remove(&ev.id);
        let mut ev = ev;
        if ev.output.is_none() {
            if let Some(buf) = buffered {
                ev.output = Some(buf.text);
                ev.output_truncated = buf.truncated;
                ev.output_preview = ev.output.as_deref().map(|o| truncate_preview(o, 120));
            }
        }
        if let Some(&idx) = self.tool_items.get(&ev.id) {
            if let MessagePart::ToolCall { payload } = &parts[idx] {
                let mut merged = payload.clone();
                if !matches!(merged.status.as_str(), "completed" | "failed") {
                    merged.status = ev.status;
                }
                if ev.title != "Tool call" {
                    merged.title = ev.title;
                }
                merged.command = ev.command.or(merged.command);
                if ev.output.is_some() {
                    merged.output = ev.output;
                    merged.output_truncated = ev.output_truncated;
                }
                merged.output_delta = None;
                merged.output_preview = merged.output.as_deref().map(|o| truncate_preview(o, 120));
                if !ev.changed_files.is_empty() {
                    merged.changed_files = ev.changed_files;
                }
                if !ev.diffs.is_empty() {
                    merged.diffs = ev.diffs;
                }
                let part = MessagePart::tool_call(merged);
                parts[idx] = part.clone();
                return PartEvent::Update(part);
            }
        }
        let part = MessagePart::tool_call(ev.clone());
        self.tool_items.insert(ev.id, parts.len());
        parts.push(part.clone());
        PartEvent::New(part)
    }
}

fn command_event(item: &Item) -> ToolCallEvent {
    let command = item
        .fields
        .get("command")
        .and_then(Value::as_str)
        .unwrap_or("")
        .to_string();
    let (output, output_truncated) = bounded_output(output_from(item));
    ToolCallEvent {
        id: item.id.clone(),
        title: if command.is_empty() {
            "Command".to_string()
        } else {
            truncate_preview(&command, 80)
        },
        kind: "execute".into(),
        status: map_status(item.fields.get("status")),
        command: (!command.is_empty()).then_some(command),
        output: output.clone(),
        output_delta: None,
        output_truncated,
        output_preview: output.as_deref().map(|o| truncate_preview(o, 120)),
        changed_files: vec![],
        diffs: vec![],
    }
}

fn file_change_event(item: &Item) -> ToolCallEvent {
    let changes = item
        .fields
        .get("changes")
        .and_then(Value::as_array)
        .cloned()
        .unwrap_or_default();
    let mut files = Vec::new();
    let mut diffs = Vec::new();
    for change in &changes {
        if let Some(path) = change.get("path").and_then(Value::as_str) {
            files.push(path.to_string());
        }
        if let Some(diff) = change.get("diff").and_then(Value::as_str) {
            diffs.push(diff.to_string());
        }
    }
    let (output, output_truncated) = bounded_output((!diffs.is_empty()).then(|| diffs.join("\n")));
    ToolCallEvent {
        id: item.id.clone(),
        title: if files.len() == 1 {
            format!("Edit {}", files[0])
        } else {
            format!("Edit {} files", files.len())
        },
        kind: "edit".into(),
        status: map_status(item.fields.get("status")),
        command: None,
        output: output.clone(),
        output_delta: None,
        output_truncated,
        output_preview: output.as_deref().map(|o| truncate_preview(o, 120)),
        changed_files: files,
        diffs: vec![],
    }
}

fn tool_event(item: &Item) -> ToolCallEvent {
    let server = item.fields.get("server").and_then(Value::as_str);
    let tool = item
        .fields
        .get("tool")
        .and_then(Value::as_str)
        .unwrap_or("tool call");
    let title = match server {
        Some(s) => format!("{s} · {tool}"),
        None => tool.to_string(),
    };
    let (output, output_truncated) = bounded_output(
        item.fields
            .get("result")
            .or_else(|| item.fields.get("error"))
            .or_else(|| item.fields.get("arguments"))
            .map(compact_json),
    );
    ToolCallEvent {
        id: item.id.clone(),
        title,
        kind: "other".into(),
        status: map_status(item.fields.get("status")),
        command: item
            .fields
            .get("arguments")
            .map(compact_json)
            .filter(|s| !s.is_empty()),
        output: output.clone(),
        output_delta: None,
        output_truncated,
        output_preview: output.as_deref().map(|o| truncate_preview(o, 120)),
        changed_files: vec![],
        diffs: vec![],
    }
}

fn map_status(status: Option<&Value>) -> String {
    match status.and_then(Value::as_str) {
        Some("completed") => "completed",
        Some("failed" | "declined") => "failed",
        _ => "in_progress",
    }
    .to_string()
}

fn str_field(v: &Value, key: &str) -> Option<String> {
    v.get(key)?.as_str().map(str::to_string)
}

/// Append `part` to `parts`, folding it into the tail when both are the
/// same text or thinking kind. Streams emit one part per delta; without
/// coalescing a long turn would store thousands of one-token parts.
fn push_coalesced(parts: &mut Vec<MessagePart>, part: &MessagePart) {
    match (parts.last_mut(), part) {
        (Some(MessagePart::Text { content: last }), MessagePart::Text { content })
        | (Some(MessagePart::Thinking { content: last }), MessagePart::Thinking { content }) => {
            last.push_str(content)
        }
        _ => parts.push(part.clone()),
    }
}

fn string_list(fields: &serde_json::Map<String, Value>, key: &str) -> Vec<String> {
    fields
        .get(key)
        .and_then(Value::as_array)
        .map(|a| {
            a.iter()
                .filter_map(Value::as_str)
                .map(str::to_string)
                .collect()
        })
        .unwrap_or_default()
}

fn output_from(item: &Item) -> Option<String> {
    item.fields
        .get("aggregatedOutput")
        .and_then(Value::as_str)
        .map(str::to_string)
}

fn compact_json(v: &Value) -> String {
    match v {
        Value::String(s) => s.clone(),
        other => serde_json::to_string(other).unwrap_or_default(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn message_deltas_stream_as_new_parts() {
        let mut t = TurnTranslator::new();
        let mut parts = vec![];
        for delta in ["Hel", "lo"] {
            let ev = t
                .apply(
                    "item/agentMessage/delta",
                    &json!({"threadId":"th","turnId":"tu","itemId":"m1","delta":delta}),
                    &mut parts,
                )
                .unwrap();
            assert!(matches!(ev, PartEvent::New(_)));
        }
        // Each delta still emits a part event, but the stored vec folds
        // consecutive text into one part so long turns stay bounded.
        assert_eq!(parts.len(), 1);
        assert_eq!(parts[0].text_content(), Some("Hello"));
    }

    #[test]
    fn reasoning_deltas_become_thinking() {
        let mut t = TurnTranslator::new();
        let mut parts = vec![];
        let ev = t.apply(
            "item/reasoning/textDelta",
            &json!({"itemId":"r1","delta":"hmm"}),
            &mut parts,
        );
        assert!(matches!(ev, Some(PartEvent::New(_))));
        t.apply(
            "item/reasoning/summaryTextDelta",
            &json!({"itemId":"r1","delta":"!"}),
            &mut parts,
        );
        assert_eq!(parts.len(), 1);
        assert_eq!(parts[0].thinking_content(), Some("hmm!"));
    }

    #[test]
    fn coalescing_breaks_at_kind_and_tool_boundaries() {
        let mut parts = vec![];
        push_coalesced(&mut parts, &MessagePart::text("a"));
        push_coalesced(&mut parts, &MessagePart::thinking("t"));
        push_coalesced(
            &mut parts,
            &MessagePart::tool_call(ToolCallEvent {
                id: "c1".into(),
                title: "Cmd".into(),
                kind: "execute".into(),
                status: "completed".into(),
                command: None,
                output: None,
                output_delta: None,
                output_truncated: false,
                output_preview: None,
                changed_files: vec![],
                diffs: vec![],
            }),
        );
        push_coalesced(&mut parts, &MessagePart::text("b"));
        assert_eq!(parts.len(), 4);
        assert_eq!(parts[3].text_content(), Some("b"));
        push_coalesced(&mut parts, &MessagePart::text("c"));
        assert_eq!(parts.len(), 4);
        assert_eq!(parts[3].text_content(), Some("bc"));
    }

    #[test]
    fn completed_agent_message_not_duplicated_after_deltas() {
        let mut t = TurnTranslator::new();
        let mut parts = vec![];
        t.apply(
            "item/agentMessage/delta",
            &json!({"itemId":"m1","delta":"hi"}),
            &mut parts,
        );
        t.apply(
            "item/completed",
            &json!({"item":{"id":"m1","type":"agentMessage","text":"hi"}}),
            &mut parts,
        );
        assert_eq!(parts.len(), 1);
    }

    #[test]
    fn completed_command_becomes_tool_call() {
        let mut t = TurnTranslator::new();
        let mut parts = vec![];
        t.apply(
            "item/completed",
            &json!({"item":{
                "id":"c1","type":"commandExecution","command":"ls -la",
                "status":"completed","exitCode":0,"aggregatedOutput":"total 4"
            }}),
            &mut parts,
        );
        let MessagePart::ToolCall { payload } = &parts[0] else {
            panic!("expected tool call")
        };
        assert_eq!(payload.kind, "execute");
        assert_eq!(payload.status, "completed");
        assert_eq!(payload.command.as_deref(), Some("ls -la"));
        assert_eq!(payload.output.as_deref(), Some("total 4"));
    }

    #[test]
    fn output_delta_updates_tool_output() {
        let mut t = TurnTranslator::new();
        let mut parts = vec![];
        t.apply(
            "item/started",
            &json!({"item":{"id":"c1","type":"commandExecution","command":"ls","status":"inProgress"}}),
            &mut parts,
        );
        let event = t
            .apply(
                "item/commandExecution/outputDelta",
                &json!({"itemId":"c1","delta":"file.txt\n"}),
                &mut parts,
            )
            .expect("output delta should emit an update");
        let MessagePart::ToolCall { payload } = &parts[0] else {
            panic!("expected tool call")
        };
        assert_eq!(payload.output.as_deref(), Some("file.txt\n"));
        assert_eq!(payload.status, "in_progress");

        let MessagePart::ToolCall { payload: wire } = event.part() else {
            panic!("expected tool call")
        };
        assert_eq!(wire.output, None);
        assert_eq!(wire.output_delta.as_deref(), Some("file.txt\n"));
    }

    #[test]
    fn output_delta_before_the_item_is_merged_when_it_starts() {
        let mut t = TurnTranslator::new();
        let mut parts = vec![];
        let early = t.apply(
            "item/commandExecution/outputDelta",
            &json!({"itemId":"c1","delta":"early\n"}),
            &mut parts,
        );
        assert!(early.is_none());

        t.apply(
            "item/started",
            &json!({"item":{"id":"c1","type":"commandExecution","command":"ls","status":"inProgress"}}),
            &mut parts,
        );
        let MessagePart::ToolCall { payload } = &parts[0] else {
            panic!("expected tool call")
        };
        assert_eq!(payload.output.as_deref(), Some("early\n"));

        let event = t
            .apply(
                "item/commandExecution/outputDelta",
                &json!({"itemId":"c1","delta":"late\n"}),
                &mut parts,
            )
            .expect("later delta should update the part");
        let MessagePart::ToolCall { payload: wire } = event.part() else {
            panic!("expected tool call")
        };
        assert_eq!(wire.output_delta.as_deref(), Some("late\n"));
    }

    #[test]
    fn file_change_collects_paths_and_diffs() {
        let mut t = TurnTranslator::new();
        let mut parts = vec![];
        t.apply(
            "item/completed",
            &json!({"item":{"id":"f1","type":"fileChange","status":"completed","changes":[
                {"path":"a.rs","kind":{"type":"update"},"diff":"@@ -1 +1 @@"},
                {"path":"b.rs","kind":{"type":"add"},"diff":"+new"}
            ]}}),
            &mut parts,
        );
        let MessagePart::ToolCall { payload } = &parts[0] else {
            panic!("expected tool call")
        };
        assert_eq!(payload.kind, "edit");
        assert_eq!(payload.changed_files, vec!["a.rs", "b.rs"]);
        assert!(payload.output.as_deref().unwrap().contains("@@ -1 +1 @@"));
    }

    #[test]
    fn token_usage_updates_snapshot() {
        let mut t = TurnTranslator::new();
        let mut parts = vec![];
        t.apply(
            "thread/tokenUsage/updated",
            &json!({"tokenUsage":{"total":{
                "inputTokens":10,"outputTokens":5,"reasoningOutputTokens":2,
                "cachedInputTokens":3,"cacheWriteInputTokens":0,"totalTokens":15
            }}}),
            &mut parts,
        );
        let u = t.usage.unwrap();
        assert_eq!(u.input_tokens, 7);
        assert_eq!(u.output_tokens, 5);
        assert_eq!(u.cached_read_tokens, 3);
        assert_eq!(u.total_tokens, 12);
        assert_eq!(u.thought_tokens, 2);
        assert!(!u.per_turn);
    }

    #[test]
    fn token_usage_does_not_count_cached_prompt_rereads() {
        let mut t = TurnTranslator::new();
        let mut parts = vec![];
        t.apply(
            "thread/tokenUsage/updated",
            &json!({"tokenUsage":{"total":{
                "inputTokens":1_000_000,"outputTokens":2_000,"reasoningOutputTokens":400,
                "cachedInputTokens":990_000,"cacheWriteInputTokens":0,"totalTokens":1_002_000
            },"last":{
                "inputTokens":180_000,"outputTokens":300,"reasoningOutputTokens":40,
                "cachedInputTokens":179_000,"totalTokens":180_300
            }}}),
            &mut parts,
        );
        let u = t.usage.unwrap();
        assert_eq!(u.input_tokens, 10_000);
        assert_eq!(u.cached_read_tokens, 990_000);
        assert_eq!(u.output_tokens, 2_000);
        assert_eq!(u.thought_tokens, 400);
        assert_eq!(u.total_tokens, 12_000);
    }

    #[test]
    fn token_usage_clamps_when_cached_exceeds_input() {
        let mut t = TurnTranslator::new();
        let mut parts = vec![];
        t.apply(
            "thread/tokenUsage/updated",
            &json!({"tokenUsage":{"total":{
                "inputTokens":100,"outputTokens":5,"cachedInputTokens":150,"totalTokens":105
            }}}),
            &mut parts,
        );
        let u = t.usage.unwrap();
        assert_eq!(u.input_tokens, 0);
        assert_eq!(u.cached_read_tokens, 150);
        assert_eq!(u.total_tokens, 5);
    }
}
