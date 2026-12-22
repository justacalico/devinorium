use std::sync::Arc;

use serde::{Deserialize, Serialize};

use super::ToolCallEvent;
use crate::plan;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum MessagePart {
    Text {
        content: String,
    },
    Thinking {
        content: String,
    },
    #[serde(rename = "tool_call")]
    ToolCall {
        #[serde(flatten)]
        payload: Box<ToolCallEvent>,
    },
}

impl MessagePart {
    pub fn text(content: impl Into<String>) -> Self {
        Self::Text {
            content: content.into(),
        }
    }

    pub fn thinking(content: impl Into<String>) -> Self {
        Self::Thinking {
            content: content.into(),
        }
    }

    pub fn tool_call(payload: impl Into<Box<ToolCallEvent>>) -> Self {
        Self::ToolCall {
            payload: payload.into(),
        }
    }

    pub fn tool_id(&self) -> Option<&str> {
        match self {
            Self::ToolCall { payload } => Some(&payload.id),
            _ => None,
        }
    }

    pub fn text_content(&self) -> Option<&str> {
        match self {
            Self::Text { content } => Some(content.as_str()),
            _ => None,
        }
    }

    pub fn thinking_content(&self) -> Option<&str> {
        match self {
            Self::Thinking { content } => Some(content.as_str()),
            _ => None,
        }
    }

    /// Return a copy with `<proposed_plan>` and `<update_plan>` blocks removed
    /// from text and thinking content. Tool-call parts are unchanged.
    pub fn strip_plan_markup(self) -> Self {
        match self {
            Self::Text { content } => Self::Text {
                content: plan::strip_plan_markup(&content),
            },
            Self::Thinking { content } => Self::Thinking {
                content: plan::strip_plan_markup(&content),
            },
            Self::ToolCall { .. } => self,
        }
    }
}

#[derive(Debug, Clone)]
pub enum PartEvent {
    New(MessagePart),
    Update(MessagePart),
}

impl PartEvent {
    pub fn part(&self) -> &MessagePart {
        match self {
            Self::New(p) | Self::Update(p) => p,
        }
    }

    pub fn is_update(&self) -> bool {
        matches!(self, Self::Update(_))
    }
}

pub type PartCallback = Arc<dyn Fn(PartEvent) + Send + Sync + 'static>;

/// Maximum command output retained in a message part. Output is a tail, not
/// the head: the most recent lines are what matter while a command is live.
/// Bounding it keeps long-running commands from turning every stream update
/// into an unbounded copy of everything they have printed.
pub const TOOL_OUTPUT_TAIL_BYTES: usize = 64 * 1024;

/// Return the trailing `max_bytes` of `s` on a UTF-8 boundary, plus whether
/// anything was dropped from the front.
pub fn output_tail(s: &str, max_bytes: usize) -> (String, bool) {
    if s.len() <= max_bytes {
        return (s.to_string(), false);
    }
    let mut start = s.len() - max_bytes;
    while !s.is_char_boundary(start) {
        start += 1;
    }
    (s[start..].to_string(), true)
}

/// Append `delta` to `output`, keeping only the bounded tail. Returns true
/// when bytes have ever been dropped from the front.
pub fn append_output_tail(output: &mut String, delta: &str, truncated: bool) -> bool {
    output.push_str(delta);
    if output.len() <= TOOL_OUTPUT_TAIL_BYTES {
        return truncated;
    }
    let mut start = output.len() - TOOL_OUTPUT_TAIL_BYTES;
    while !output.is_char_boundary(start) {
        start += 1;
    }
    output.drain(..start);
    true
}

/// Infer the appended portion between two bounded output tails. Before the
/// tail limit only a strict prefix is trustworthy. After truncation, the old
/// and new tails overlap instead, so find the new tail's anchor in the old one.
/// Returning `None` means the output must be sent as a complete snapshot.
pub fn output_append_delta(
    existing: &str,
    updated: &str,
    existing_truncated: bool,
) -> Option<String> {
    if existing.is_empty() {
        return None;
    }
    if let Some(stripped) = updated.strip_prefix(existing) {
        return Some(stripped.to_string());
    }
    if !existing_truncated && existing.len() < TOOL_OUTPUT_TAIL_BYTES {
        return None;
    }

    let mut anchor_len = existing.len().min(updated.len()).min(32);
    while anchor_len > 0 && !updated.is_char_boundary(anchor_len) {
        anchor_len -= 1;
    }
    if anchor_len == 0 {
        return None;
    }
    let pos = existing.find(&updated[..anchor_len])?;
    let overlap = existing.len() - pos;
    if overlap > updated.len() || !updated.is_char_boundary(overlap) {
        return None;
    }
    if updated.as_bytes()[..overlap] != existing.as_bytes()[pos..] {
        return None;
    }
    Some(updated[overlap..].to_string())
}

/// Bound an optional complete output value for wire/storage use.
pub fn bounded_output(output: Option<String>) -> (Option<String>, bool) {
    match output {
        Some(output) => {
            let (tail, truncated) = output_tail(&output, TOOL_OUTPUT_TAIL_BYTES);
            (Some(tail), truncated)
        }
        None => (None, false),
    }
}

/// Return a copy of `part` with any complete output or output delta bounded
/// to the canonical tail. Providers can report large raw results; everything
/// downstream should only ever carry the renderable tail.
pub fn bound_tool_output_part(part: MessagePart) -> MessagePart {
    let MessagePart::ToolCall { mut payload } = part else {
        return part;
    };
    if payload.output.is_some() {
        let (output, truncated) = bounded_output(payload.output.take());
        payload.output = output;
        payload.output_truncated |= truncated;
    }
    if let Some(delta) = payload.output_delta.take() {
        let (delta, delta_truncated) = output_tail(&delta, TOOL_OUTPUT_TAIL_BYTES);
        payload.output_delta = Some(delta);
        payload.output_truncated |= delta_truncated;
    }
    MessagePart::ToolCall { payload }
}

pub fn collect_text(parts: &[MessagePart]) -> String {
    parts
        .iter()
        .filter_map(|p| match p {
            MessagePart::Text { content } => Some(content.as_str()),
            _ => None,
        })
        .collect()
}

pub fn collect_thinking(parts: &[MessagePart]) -> String {
    parts
        .iter()
        .filter_map(|p| match p {
            MessagePart::Thinking { content } => Some(content.as_str()),
            _ => None,
        })
        .collect()
}

/// Coalesce consecutive text and thinking parts, then strip any plan markup.
///
/// This handles plan blocks that are split across multiple streamed parts while
/// keeping tool-call parts in place and preserving the overall message order.
/// Tool calls still marked pending/in-progress when the run ends are clamped
/// to `failed`: the run is over, so they can never finish.
pub fn strip_plan_markup_from_parts(parts: Vec<MessagePart>) -> Vec<MessagePart> {
    let mut out = Vec::with_capacity(parts.len());
    let mut text_buf = String::new();
    let mut thinking_buf = String::new();

    for part in parts {
        match part {
            MessagePart::Text { content } => {
                if content.trim().is_empty() {
                    // Transparent when no text run is open: whitespace must not
                    // flush the thinking buffer and split a run (which could
                    // break plan markup spanning the boundary).
                    if !text_buf.is_empty() {
                        text_buf.push_str(&content);
                    }
                    continue;
                }
                flush_thinking(&mut thinking_buf, &mut out);
                text_buf.push_str(&content);
            }
            MessagePart::Thinking { content } => {
                if content.trim().is_empty() {
                    if !thinking_buf.is_empty() {
                        thinking_buf.push_str(&content);
                    }
                    continue;
                }
                flush_text(&mut text_buf, &mut out);
                push_thinking_chunk(&mut thinking_buf, &content);
            }
            MessagePart::ToolCall { mut payload } => {
                flush_text(&mut text_buf, &mut out);
                flush_thinking(&mut thinking_buf, &mut out);
                if payload.status != "completed" && payload.status != "failed" {
                    payload.status = "failed".into();
                }
                out.push(MessagePart::ToolCall { payload });
            }
        }
    }
    flush_text(&mut text_buf, &mut out);
    flush_thinking(&mut thinking_buf, &mut out);
    out
}

/// Append a streamed thinking chunk to the coalescing buffer. When the chunk
/// clearly starts a new utterance (the buffered text ends a sentence and the
/// chunk starts like a new one) the boundary is kept as a blank line so
/// separate narration runs still render as distinct paragraphs after merging.
/// Thinking renders as plain text, so the injected break is display-only.
fn push_thinking_chunk(buf: &mut String, content: &str) {
    if starts_new_utterance(buf, content) {
        let trimmed_len = buf.trim_end().len();
        buf.truncate(trimmed_len);
        buf.push_str("\n\n");
        buf.push_str(content.trim_start());
    } else {
        buf.push_str(content);
    }
}

fn starts_new_utterance(prev: &str, next: &str) -> bool {
    let Some(last) = prev.trim_end().chars().last() else {
        return false;
    };
    if !matches!(last, '.' | '!' | '?') {
        return false;
    }
    let Some(first) = next.trim_start().chars().next() else {
        return false;
    };
    if first == '<' {
        return false;
    }
    first.is_ascii_uppercase() || matches!(first, '"' | '\'' | '`' | '(' | '*' | '#' | '-')
}

fn flush_text(buf: &mut String, out: &mut Vec<MessagePart>) {
    if !buf.is_empty() {
        let content = plan::strip_plan_markup(buf);
        buf.clear();
        if !content.is_empty() {
            out.push(MessagePart::text(content));
        }
    }
}

fn flush_thinking(buf: &mut String, out: &mut Vec<MessagePart>) {
    if !buf.is_empty() {
        let content = plan::strip_plan_markup(buf);
        buf.clear();
        if !content.is_empty() {
            out.push(MessagePart::thinking(content));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::super::ToolCallEvent;
    use super::*;

    #[test]
    fn text_and_thinking_round_trip() {
        let parts = vec![
            MessagePart::text("hello "),
            MessagePart::thinking("hmm"),
            MessagePart::text("world"),
        ];
        let json = serde_json::to_string(&parts).unwrap();
        let decoded: Vec<MessagePart> = serde_json::from_str(&json).unwrap();
        assert_eq!(parts, decoded);
        assert_eq!(collect_text(&parts), "hello world");
        assert_eq!(collect_thinking(&parts), "hmm");
    }

    #[test]
    fn output_tail_keeps_utf8_boundaries() {
        let text = format!("{}é", "a".repeat(TOOL_OUTPUT_TAIL_BYTES));
        let (tail, truncated) = output_tail(&text, TOOL_OUTPUT_TAIL_BYTES);
        assert!(truncated);
        assert!(tail.len() <= TOOL_OUTPUT_TAIL_BYTES);
        assert!(tail.ends_with('é'));
    }

    #[test]
    fn append_output_tail_marks_truncation_after_crossing_the_bound() {
        let mut output = "a".repeat(TOOL_OUTPUT_TAIL_BYTES - 1);
        let truncated = append_output_tail(&mut output, "bc", false);
        assert!(truncated);
        assert_eq!(output.len(), TOOL_OUTPUT_TAIL_BYTES);
        assert!(output.ends_with("bc"));
    }

    #[test]
    fn output_append_delta_uses_a_strict_prefix_before_the_tail_limit() {
        assert_eq!(
            output_append_delta("first", "firstsecond", false).as_deref(),
            Some("second")
        );
        assert_eq!(output_append_delta("first", "rewritten", false), None);
        assert_eq!(
            output_append_delta("same", "same", false).as_deref(),
            Some("")
        );
    }

    #[test]
    fn output_append_delta_infers_overlap_after_truncation() {
        let delta = "new output";
        let existing = (0..TOOL_OUTPUT_TAIL_BYTES)
            .map(|i| char::from(b'a' + (i % 26) as u8))
            .collect::<String>();
        let updated = format!("{}{}", &existing[delta.len()..], delta);
        assert_eq!(
            output_append_delta(&existing, &updated, true).as_deref(),
            Some(delta)
        );
    }

    #[test]
    fn output_append_delta_rejects_unrelated_truncated_output() {
        let existing = "x".repeat(TOOL_OUTPUT_TAIL_BYTES);
        assert_eq!(output_append_delta(&existing, "completely new", true), None);
    }

    #[test]
    fn bound_tool_output_part_bounds_complete_output_and_deltas() {
        let large = "x".repeat(TOOL_OUTPUT_TAIL_BYTES + 8);
        let part = bound_tool_output_part(MessagePart::tool_call(ToolCallEvent {
            id: "cmd".into(),
            title: "Run".into(),
            kind: "execute".into(),
            status: "in_progress".into(),
            command: None,
            output: Some(large.clone()),
            output_delta: None,
            output_truncated: false,
            output_preview: None,
            changed_files: vec![],
            diffs: vec![],
        }));
        let MessagePart::ToolCall { payload } = part else {
            panic!("expected tool call")
        };
        assert_eq!(
            payload.output.as_deref().map(str::len),
            Some(TOOL_OUTPUT_TAIL_BYTES)
        );
        assert!(payload.output_truncated);

        let part = bound_tool_output_part(MessagePart::tool_call(ToolCallEvent {
            output: None,
            output_delta: Some(large),
            output_truncated: false,
            ..*payload
        }));
        let MessagePart::ToolCall { payload } = part else {
            panic!("expected tool call")
        };
        assert_eq!(
            payload.output_delta.as_deref().map(str::len),
            Some(TOOL_OUTPUT_TAIL_BYTES)
        );
        assert!(payload.output_truncated);
    }

    #[test]
    fn bound_tool_output_part_preserves_an_existing_truncation_flag() {
        let part = bound_tool_output_part(MessagePart::tool_call(ToolCallEvent {
            id: "cmd".into(),
            title: "Run".into(),
            kind: "execute".into(),
            status: "completed".into(),
            command: None,
            output: Some("tail".into()),
            output_delta: None,
            output_truncated: true,
            output_preview: None,
            changed_files: vec![],
            diffs: vec![],
        }));
        let MessagePart::ToolCall { payload } = part else {
            panic!("expected tool call")
        };
        assert!(payload.output_truncated);
    }

    #[test]
    fn tool_call_flattens_payload_fields() {
        let part = MessagePart::tool_call(ToolCallEvent {
            id: "tc-1".into(),
            title: "Read file".into(),
            kind: "read".into(),
            status: "completed".into(),
            command: Some("cat file.txt".into()),
            output: Some("hello".into()),
            output_delta: None,
            output_truncated: false,
            output_preview: Some("hello".into()),
            changed_files: vec!["file.txt".into()],
            diffs: vec![],
        });
        let json = serde_json::to_string(&part).unwrap();
        assert!(json.contains("\"type\":\"tool_call\""));
        assert!(json.contains("\"id\":\"tc-1\""));
        let decoded: MessagePart = serde_json::from_str(&json).unwrap();
        assert_eq!(part, decoded);
    }

    #[test]
    fn part_event_picks_right_payload() {
        let p = MessagePart::text("x");
        let ev = PartEvent::Update(p.clone());
        assert_eq!(ev.part(), &p);
        assert!(ev.is_update());
    }

    #[test]
    fn strip_plan_markup_cleans_text_and_thinking() {
        let text =
            MessagePart::text(r#"<update_plan explanation="Build"><step>A</step></update_plan>"#)
                .strip_plan_markup();
        assert_eq!(text.text_content(), Some(""));

        let thinking =
            MessagePart::thinking("Plan: <proposed_plan><step>X</step></proposed_plan> done")
                .strip_plan_markup();
        assert_eq!(thinking.thinking_content(), Some("Plan:  done"));

        let tool = MessagePart::tool_call(ToolCallEvent {
            id: "tc-1".into(),
            title: "Read".into(),
            kind: "read".into(),
            status: "completed".into(),
            command: None,
            output: None,
            output_delta: None,
            output_truncated: false,
            output_preview: None,
            changed_files: vec![],
            diffs: vec![],
        });
        assert_eq!(tool.clone().strip_plan_markup(), tool);
    }

    #[test]
    fn strip_plan_markup_from_parts_coalesces_split_blocks() {
        let parts = vec![
            MessagePart::text("<update_plan explanation=\"Build\">"),
            MessagePart::text("<step status=\"completed\">A</step>"),
            MessagePart::text("<step status=\"in_progress\">B</step>"),
            MessagePart::text("</update_plan>"),
            MessagePart::tool_call(ToolCallEvent {
                id: "tc-1".into(),
                title: "Read".into(),
                kind: "read".into(),
                status: "completed".into(),
                command: None,
                output: None,
                output_delta: None,
                output_truncated: false,
                output_preview: None,
                changed_files: vec![],
                diffs: vec![],
            }),
            MessagePart::text("Done."),
        ];
        let stripped = strip_plan_markup_from_parts(parts);
        assert_eq!(stripped.len(), 2);
        assert_eq!(stripped[0].tool_id(), Some("tc-1"));
        assert_eq!(collect_text(&stripped), "Done.");
        assert!(collect_thinking(&stripped).is_empty());
    }

    #[test]
    fn strip_plan_markup_merges_token_fragments() {
        let parts = vec![
            MessagePart::thinking("The"),
            MessagePart::thinking(" user wants me"),
            MessagePart::thinking(" to rebase the branch"),
            MessagePart::thinking(", so I should check the status first"),
        ];
        let stripped = strip_plan_markup_from_parts(parts);
        assert_eq!(stripped.len(), 1);
        assert_eq!(
            stripped[0].thinking_content(),
            Some("The user wants me to rebase the branch, so I should check the status first")
        );
    }

    #[test]
    fn strip_plan_markup_breaks_at_sentence_boundary() {
        let parts = vec![
            MessagePart::thinking("Rebase the branch."),
            MessagePart::thinking(" I should check the status first"),
        ];
        let stripped = strip_plan_markup_from_parts(parts);
        assert_eq!(
            stripped[0].thinking_content(),
            Some("Rebase the branch.\n\nI should check the status first")
        );
    }

    #[test]
    fn strip_plan_markup_keeps_utterance_boundaries() {
        let parts = vec![
            MessagePart::thinking("Hello, let me look at this repo."),
            MessagePart::thinking(" Alright, now I know it."),
            MessagePart::thinking(" Let me do the change."),
            MessagePart::thinking("the file needs edits"),
        ];
        let stripped = strip_plan_markup_from_parts(parts);
        assert_eq!(stripped.len(), 1);
        assert_eq!(
            stripped[0].thinking_content(),
            Some(
                "Hello, let me look at this repo.\n\nAlright, now I know it.\n\nLet me do the change.the file needs edits"
            )
        );
    }

    #[test]
    fn strip_plan_markup_still_strips_block_split_at_sentence_boundary() {
        let parts = vec![
            MessagePart::text("All done."),
            MessagePart::text("<update_plan><step>A</step></update_plan>"),
        ];
        let stripped = strip_plan_markup_from_parts(parts);
        assert_eq!(stripped.len(), 1);
        assert_eq!(stripped[0].text_content(), Some("All done."));
    }

    #[test]
    fn strip_plan_markup_never_mutates_text_runs() {
        // Text renders as markdown; inserting breaks could corrupt ordered
        // lists or code, so text parts merge verbatim.
        let parts = vec![
            MessagePart::text("1. First item\n2."),
            MessagePart::text(" Second item"),
        ];
        let stripped = strip_plan_markup_from_parts(parts);
        assert_eq!(stripped.len(), 1);
        assert_eq!(
            stripped[0].text_content(),
            Some("1. First item\n2. Second item")
        );
    }

    #[test]
    fn strip_plan_markup_whitespace_parts_stay_transparent() {
        // A whitespace-only part of the other kind must not flush the open
        // buffer: the run stays whole and plan markup spanning the boundary
        // still strips.
        let parts = vec![
            MessagePart::text("a"),
            MessagePart::thinking(" "),
            MessagePart::text("b"),
        ];
        let stripped = strip_plan_markup_from_parts(parts);
        assert_eq!(stripped.len(), 1);
        assert_eq!(stripped[0].text_content(), Some("ab"));

        let parts = vec![
            MessagePart::text("<update_plan><step>A"),
            MessagePart::thinking(" \n "),
            MessagePart::text("</step></update_plan>"),
        ];
        let stripped = strip_plan_markup_from_parts(parts);
        assert!(stripped.is_empty());
    }

    #[test]
    fn strip_plan_markup_drops_whitespace_only_parts() {
        let parts = vec![
            MessagePart::thinking("   "),
            MessagePart::text(" \n "),
            MessagePart::thinking("real work"),
        ];
        let stripped = strip_plan_markup_from_parts(parts);
        assert_eq!(stripped.len(), 1);
        assert_eq!(stripped[0].thinking_content(), Some("real work"));
        assert!(collect_text(&stripped).is_empty());
    }

    #[test]
    fn strip_plan_markup_marks_unfinished_tools_failed() {
        let tool = |id: &str, status: &str| {
            MessagePart::tool_call(ToolCallEvent {
                id: id.into(),
                title: id.into(),
                kind: "other".into(),
                status: status.into(),
                command: None,
                output: None,
                output_delta: None,
                output_truncated: false,
                output_preview: None,
                changed_files: vec![],
                diffs: vec![],
            })
        };
        let parts = vec![
            tool("tc-1", "in_progress"),
            tool("tc-2", "pending"),
            tool("tc-3", "completed"),
        ];
        let stripped = strip_plan_markup_from_parts(parts);
        let statuses: Vec<&str> = stripped
            .iter()
            .filter_map(|p| match p {
                MessagePart::ToolCall { payload } => Some(payload.status.as_str()),
                _ => None,
            })
            .collect();
        assert_eq!(statuses, ["failed", "failed", "completed"]);
    }
}
