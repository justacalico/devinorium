use std::time::Duration;

use serde_json::Value;
use tokio::sync::{broadcast, mpsc};
use tokio::time::{sleep_until, Instant};

use crate::providers::{append_output_tail, output_tail, TOOL_OUTPUT_TAIL_BYTES};
use crate::thread_runner::RunEvent;

pub const COALESCE_WINDOW: Duration = Duration::from_millis(50);
pub const COALESCE_MAX: usize = 512;

pub fn is_coalescable(event: &str) -> bool {
    matches!(event, "part" | "part_update" | "plan_update")
}

pub fn absorb_live_event(pending: &mut Vec<RunEvent>, incoming: RunEvent) {
    match incoming.event.as_str() {
        "plan_update" => {
            if let Some(existing) = pending.iter_mut().rev().find(|e| e.event == "plan_update") {
                existing.data = incoming.data;
                existing.seq = incoming.seq;
                return;
            }
        }
        "part" | "part_update" => {
            if let Some(id) = part_tool_id(&incoming.data) {
                if let Some(existing) = pending.iter_mut().rev().find(|e| {
                    (e.event == "part" || e.event == "part_update")
                        && part_tool_id(&e.data).as_deref() == Some(id.as_str())
                }) {
                    existing.event = incoming.event.clone();
                    existing.data =
                        merge_tool_frames(&existing.data, &incoming.data).unwrap_or(incoming.data);
                    existing.seq = incoming.seq;
                    return;
                }
            } else if incoming.event == "part" {
                if let Some(last) = pending.last_mut() {
                    if last.event == "part" {
                        if let Some(merged) = merge_text_parts(&last.data, &incoming.data) {
                            last.data = merged;
                            last.seq = incoming.seq;
                            return;
                        }
                    }
                }
            }
        }
        _ => {}
    }
    pending.push(incoming);
}

pub fn flush_live_events(tx: &broadcast::Sender<RunEvent>, pending: &mut Vec<RunEvent>) {
    for ev in pending.drain(..) {
        let _ = tx.send(ev);
    }
}

pub async fn run_live_emit(
    mut rx: mpsc::UnboundedReceiver<RunEvent>,
    tx: broadcast::Sender<RunEvent>,
) {
    let mut pending: Vec<RunEvent> = Vec::new();
    let mut deadline: Option<Instant> = None;
    loop {
        if pending.is_empty() {
            match rx.recv().await {
                None => break,
                Some(ev) if is_coalescable(&ev.event) => {
                    pending.push(ev);
                    deadline = Some(Instant::now() + COALESCE_WINDOW);
                }
                Some(ev) => {
                    let _ = tx.send(ev);
                }
            }
            continue;
        }
        let until = deadline.unwrap_or_else(|| Instant::now() + COALESCE_WINDOW);
        tokio::select! {
            msg = rx.recv() => {
                match msg {
                    None => {
                        flush_live_events(&tx, &mut pending);
                        break;
                    }
                    Some(ev) if is_coalescable(&ev.event) => {
                        absorb_live_event(&mut pending, ev);
                        if pending.len() >= COALESCE_MAX {
                            flush_live_events(&tx, &mut pending);
                            deadline = None;
                        }
                    }
                    Some(ev) => {
                        flush_live_events(&tx, &mut pending);
                        deadline = None;
                        let _ = tx.send(ev);
                    }
                }
            }
            _ = sleep_until(until) => {
                flush_live_events(&tx, &mut pending);
                deadline = None;
            }
        }
    }
}

fn part_tool_id(data: &str) -> Option<String> {
    let v: Value = serde_json::from_str(data).ok()?;
    let typ = v.get("type")?.as_str()?;
    if typ != "tool_call" {
        return None;
    }
    v.get("id")?.as_str().map(str::to_string)
}

/// Fold two pending frames for the same tool. Output deltas must accumulate;
/// replacing the older frame would drop every chunk except the last one. A
/// non-delta incoming frame is already a complete snapshot and replaces the
/// older one unchanged.
fn merge_tool_frames(existing: &str, incoming: &str) -> Option<String> {
    let existing_v: Value = serde_json::from_str(existing).ok()?;
    let mut incoming_v: Value = serde_json::from_str(incoming).ok()?;
    let delta = incoming_v.get("output_delta")?.as_str()?.to_string();

    if let Some(prior_delta) = existing_v.get("output_delta").and_then(Value::as_str) {
        let mut combined = prior_delta.to_string();
        combined.push_str(&delta);
        let (combined, truncated) = output_tail(&combined, TOOL_OUTPUT_TAIL_BYTES);
        incoming_v["output_delta"] = Value::String(combined);
        incoming_v["output_truncated"] = Value::Bool(
            truncated
                || existing_v
                    .get("output_truncated")
                    .and_then(Value::as_bool)
                    .unwrap_or(false)
                || incoming_v
                    .get("output_truncated")
                    .and_then(Value::as_bool)
                    .unwrap_or(false),
        );
        return serde_json::to_string(&incoming_v).ok();
    }

    if let Some(output) = existing_v.get("output").and_then(Value::as_str) {
        let mut merged = output.to_string();
        merged.push_str(&delta);
        let truncated = append_output_tail(
            &mut merged,
            "",
            existing_v
                .get("output_truncated")
                .and_then(Value::as_bool)
                .unwrap_or(false)
                || incoming_v
                    .get("output_truncated")
                    .and_then(Value::as_bool)
                    .unwrap_or(false),
        );
        incoming_v["output"] = Value::String(merged);
        incoming_v["output_truncated"] = Value::Bool(truncated);
        incoming_v.as_object_mut()?.remove("output_delta");
        return serde_json::to_string(&incoming_v).ok();
    }

    Some(incoming.to_string())
}

fn merge_text_parts(a: &str, b: &str) -> Option<String> {
    let mut va: Value = serde_json::from_str(a).ok()?;
    let vb: Value = serde_json::from_str(b).ok()?;
    let ta = va.get("type")?.as_str()?;
    let tb = vb.get("type")?.as_str()?;
    if ta != tb || (ta != "text" && ta != "thinking") {
        return None;
    }
    let ca = va.get("content")?.as_str()?.to_string();
    let cb = vb.get("content")?.as_str()?;
    va["content"] = Value::String(ca + cb);
    serde_json::to_string(&va).ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn part(seq: u64, typ: &str, content: &str) -> RunEvent {
        RunEvent {
            event: "part".into(),
            data: format!(r#"{{"type":"{typ}","content":"{content}"}}"#),
            seq,
        }
    }

    fn tool(seq: u64, event: &str, id: &str, status: &str) -> RunEvent {
        RunEvent {
            event: event.into(),
            data: format!(
                r#"{{"type":"tool_call","id":"{id}","title":"t","kind":"read","status":"{status}","changed_files":[],"diffs":[]}}"#
            ),
            seq,
        }
    }

    async fn recv_one(rx: &mut broadcast::Receiver<RunEvent>) -> RunEvent {
        for _ in 0..16 {
            tokio::task::yield_now().await;
            if let Ok(got) = rx.try_recv() {
                return got;
            }
        }
        panic!("expected an event on the broadcast");
    }

    fn tool_delta(seq: u64, id: &str, delta: &str) -> RunEvent {
        RunEvent {
            event: "part_update".into(),
            data: format!(
                r#"{{"type":"tool_call","id":"{id}","title":"t","kind":"execute","status":"in_progress","output_delta":"{delta}","changed_files":[],"diffs":[]}}"#
            ),
            seq,
        }
    }

    #[test]
    fn accumulates_pending_output_deltas_for_the_same_tool() {
        let mut pending = vec![tool(1, "part", "cmd", "in_progress")];
        absorb_live_event(&mut pending, tool_delta(2, "cmd", "one"));
        absorb_live_event(&mut pending, tool_delta(3, "cmd", "two"));

        assert_eq!(pending.len(), 1);
        assert_eq!(pending[0].seq, 3);
        let json: Value = serde_json::from_str(&pending[0].data).unwrap();
        assert_eq!(json["output_delta"].as_str(), Some("onetwo"));
        assert!(json.get("output").is_none());
    }

    #[test]
    fn folds_a_delta_into_a_pending_complete_output_frame() {
        let mut pending = vec![RunEvent {
            event: "part_update".into(),
            data: r#"{"type":"tool_call","id":"cmd","title":"t","kind":"execute","status":"in_progress","output":"first","changed_files":[],"diffs":[]}"#.into(),
            seq: 1,
        }];
        absorb_live_event(&mut pending, tool_delta(2, "cmd", "second"));

        assert_eq!(pending.len(), 1);
        let json: Value = serde_json::from_str(&pending[0].data).unwrap();
        assert_eq!(json["output"].as_str(), Some("firstsecond"));
        assert!(json.get("output_delta").is_none());
    }

    #[test]
    fn concatenates_consecutive_text_deltas() {
        let mut pending = vec![part(1, "text", "hel")];
        absorb_live_event(&mut pending, part(2, "text", "lo"));
        assert_eq!(pending.len(), 1);
        assert_eq!(pending[0].seq, 2);
        assert!(pending[0].data.contains("hello"), "{}", pending[0].data);
    }

    #[test]
    fn concatenates_consecutive_thinking_deltas() {
        let mut pending = vec![part(1, "thinking", "hmm")];
        absorb_live_event(&mut pending, part(2, "thinking", "mm"));
        assert_eq!(pending.len(), 1);
        assert!(pending[0].data.contains("hmmm"));
    }

    #[test]
    fn does_not_merge_text_into_thinking() {
        let mut pending = vec![part(1, "thinking", "hmm")];
        absorb_live_event(&mut pending, part(2, "text", "hi"));
        assert_eq!(pending.len(), 2);
    }

    #[test]
    fn keeps_latest_tool_update_by_id() {
        let mut pending = vec![tool(1, "part", "tc-1", "in_progress")];
        absorb_live_event(&mut pending, tool(2, "part_update", "tc-1", "completed"));
        assert_eq!(pending.len(), 1);
        assert_eq!(pending[0].event, "part_update");
        assert_eq!(pending[0].seq, 2);
        assert!(pending[0].data.contains("completed"));
    }

    #[test]
    fn keeps_distinct_tool_ids() {
        let mut pending = vec![tool(1, "part", "a", "in_progress")];
        absorb_live_event(&mut pending, tool(2, "part", "b", "in_progress"));
        assert_eq!(pending.len(), 2);
    }

    #[test]
    fn replaces_plan_updates() {
        let mut pending = vec![RunEvent {
            event: "plan_update".into(),
            data: r#"{"explanation":"old","steps":[]}"#.into(),
            seq: 1,
        }];
        absorb_live_event(
            &mut pending,
            RunEvent {
                event: "plan_update".into(),
                data: r#"{"explanation":"new","steps":[]}"#.into(),
                seq: 4,
            },
        );
        assert_eq!(pending.len(), 1);
        assert_eq!(pending[0].seq, 4);
        assert!(pending[0].data.contains("new"));
    }

    #[tokio::test(start_paused = true)]
    async fn flushes_coalesced_text_after_the_window() {
        let (in_tx, in_rx) = mpsc::unbounded_channel();
        let (out_tx, mut out_rx) = broadcast::channel(16);
        tokio::spawn(run_live_emit(in_rx, out_tx));

        in_tx.send(part(1, "text", "hel")).unwrap();
        in_tx.send(part(2, "text", "lo")).unwrap();
        tokio::task::yield_now().await;
        assert!(out_rx.try_recv().is_err());

        tokio::time::advance(COALESCE_WINDOW).await;
        let ev = recv_one(&mut out_rx).await;
        assert_eq!(ev.seq, 2);
        assert!(ev.data.contains("hello"), "{}", ev.data);
        assert!(out_rx.try_recv().is_err());
    }

    #[tokio::test(start_paused = true)]
    async fn flushes_on_the_window_while_tokens_keep_arriving() {
        let (in_tx, in_rx) = mpsc::unbounded_channel();
        let (out_tx, mut out_rx) = broadcast::channel(16);
        tokio::spawn(run_live_emit(in_rx, out_tx));

        in_tx.send(part(1, "text", "a")).unwrap();
        tokio::task::yield_now().await;
        for seq in 2..=5 {
            tokio::time::advance(Duration::from_millis(10)).await;
            in_tx.send(part(seq, "text", "x")).unwrap();
            tokio::task::yield_now().await;
        }
        assert!(out_rx.try_recv().is_err());

        tokio::time::advance(Duration::from_millis(10)).await;
        let ev = recv_one(&mut out_rx).await;
        assert_eq!(ev.seq, 5);
        assert!(ev.data.contains("axxxx"), "{}", ev.data);
        assert!(out_rx.try_recv().is_err());
    }

    #[tokio::test(start_paused = true)]
    async fn control_events_flush_pending_immediately() {
        let (in_tx, in_rx) = mpsc::unbounded_channel();
        let (out_tx, mut out_rx) = broadcast::channel(16);
        tokio::spawn(run_live_emit(in_rx, out_tx));

        in_tx.send(part(1, "text", "hi")).unwrap();
        in_tx
            .send(RunEvent {
                event: "permission_request".into(),
                data: r#"{"request_id":"p1"}"#.into(),
                seq: 2,
            })
            .unwrap();

        let mut got = Vec::new();
        for _ in 0..16 {
            tokio::task::yield_now().await;
            while let Ok(ev) = out_rx.try_recv() {
                got.push(ev);
            }
            if got.len() >= 2 {
                break;
            }
        }
        assert_eq!(got.len(), 2, "expected text then permission, got {got:?}");
        let text = &got[0];
        let perm = &got[1];
        assert_eq!(text.event, "part");
        assert!(text.data.contains("hi"));
        assert_eq!(perm.event, "permission_request");
    }
}
