pub mod tools;

use serde_json::{json, Value};
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};

const MAX_LINE_BYTES: usize = 1024 * 1024;
const CALL_TIMEOUT: std::time::Duration = std::time::Duration::from_secs(315);

pub async fn run_stdio() -> anyhow::Result<()> {
    let stdin = BufReader::new(tokio::io::stdin());
    let stdout = tokio::io::stdout();
    tokio::select! {
        r = serve(stdin, stdout) => r,
        _ = shutdown_signal() => Ok(()),
    }
}

async fn shutdown_signal() {
    #[cfg(unix)]
    {
        use tokio::signal::unix::{signal, SignalKind};
        if let Ok(mut term) = signal(SignalKind::terminate()) {
            term.recv().await;
            return;
        }
    }
    let _ = tokio::signal::ctrl_c().await;
}

fn rpc_error(id: &Value, code: i64, message: impl Into<String>) -> Value {
    json!({
        "jsonrpc": "2.0",
        "id": id,
        "error": {"code": code, "message": message.into()},
    })
}

fn rpc_ok(id: &Value, result: Value) -> Value {
    json!({"jsonrpc": "2.0", "id": id, "result": result})
}

fn tool_result(result: Result<Value, String>) -> Value {
    match result {
        Ok(value) => {
            if value
                .get("content")
                .is_some_and(|content| content.is_array())
            {
                return json!({
                    "content": value["content"],
                    "structuredContent": value.get("structuredContent").cloned().unwrap_or(Value::Null),
                });
            }
            json!({
                "content": [{"type": "text", "text": serde_json::to_string_pretty(&value).unwrap_or_else(|_| value.to_string())}],
                "structuredContent": value,
            })
        }
        Err(e) => json!({
            "content": [{"type": "text", "text": e}],
            "isError": true,
        }),
    }
}

async fn handle(msg: &Value) -> Option<Value> {
    let id = msg.get("id").cloned().unwrap_or(Value::Null);
    let is_notification = msg.get("id").is_none();
    let method = msg.get("method").and_then(Value::as_str).unwrap_or("");
    let params = msg.get("params").cloned().unwrap_or(Value::Null);
    if is_notification {
        return None;
    }
    Some(match method {
        "initialize" => rpc_ok(
            &id,
            json!({
                "protocolVersion": tools::PROTOCOL_VERSION,
                "capabilities": {"tools": {"listChanged": false}},
                "serverInfo": {
                    "name": "devinorium-orchestrator",
                    "version": env!("CARGO_PKG_VERSION"),
                },
                "instructions": "Use these tools to inspect projects, providers, threads, delegated work, usage, and browser tabs. Prefer thread_launch or delegate_task for new work, then thread_wait or task_status. New threads inherit the current thread provider and model unless provider_id or model is explicitly set. Browser tools can only open or close tabs in the user's panel; they cannot read pages. Computer tools control the desktop of the machine running this thread. Take a screenshot before choosing coordinates, scale image positions with coordinate_width and coordinate_height, then add the monitor x and y offset before input, and release ownership when the desktop task is done. Never ask the user for provider secrets; configured credentials stay server-side. Permission and interaction mode ceilings are enforced by the server."
            }),
        ),
        "ping" => rpc_ok(&id, json!({})),
        "tools/list" => rpc_ok(&id, json!({"tools": tools::tools()})),
        "tools/call" => {
            let name = params.get("name").and_then(Value::as_str).unwrap_or("");
            let args = params
                .get("arguments")
                .cloned()
                .unwrap_or_else(|| json!({}));
            rpc_ok(&id, tool_result(call_hub(name, args).await))
        }
        "resources/list" => rpc_ok(&id, json!({"resources": []})),
        "prompts/list" => rpc_ok(&id, json!({"prompts": []})),
        _ => rpc_error(&id, -32601, format!("method not found: {method}")),
    })
}

async fn call_hub(tool: &str, arguments: Value) -> Result<Value, String> {
    if !tool.starts_with("devinorium_") {
        return Err(format!("unknown orchestration tool: {tool}"));
    }
    let url = std::env::var("DEVINORIUM_ORCHESTRATION_URL")
        .ok()
        .filter(|v| !v.trim().is_empty());
    let token = std::env::var("DEVINORIUM_ORCHESTRATION_TOKEN")
        .ok()
        .filter(|v| !v.trim().is_empty());
    let (Some(url), Some(token)) = (url, token) else {
        return Err("Devinorium orchestration is unavailable for this run: the provider session did not receive a reachable orchestration endpoint and token".into());
    };
    let client = reqwest::Client::builder()
        .timeout(CALL_TIMEOUT)
        .build()
        .map_err(|e| format!("failed to build orchestration client: {e}"))?;
    let mut request = client
        .post(&url)
        .bearer_auth(token)
        .json(&json!({"tool": tool, "arguments": arguments}));
    if let Ok(channel) = std::env::var("DEVINORIUM_ORCHESTRATION_CHANNEL") {
        if !channel.trim().is_empty() {
            request = request.header("x-devinorium-orchestration-channel", channel);
        }
    }
    let response = request
        .send()
        .await
        .map_err(|e| format!("orchestration request failed: {e}"))?;
    let status = response.status();
    let body = response
        .text()
        .await
        .map_err(|e| format!("failed to read orchestration response: {e}"))?;
    let value = serde_json::from_str::<Value>(&body)
        .map_err(|_| format!("orchestration returned invalid JSON with status {status}"))?;
    if status.is_success() {
        Ok(value)
    } else {
        Err(value
            .get("error")
            .and_then(|error| {
                error
                    .get("message")
                    .and_then(Value::as_str)
                    .or_else(|| error.as_str())
            })
            .unwrap_or("orchestration request failed")
            .to_string())
    }
}

async fn serve<R, W>(mut reader: R, mut writer: W) -> anyhow::Result<()>
where
    R: tokio::io::AsyncBufRead + Unpin,
    W: tokio::io::AsyncWrite + Unpin,
{
    let mut lines = String::new();
    loop {
        lines.clear();
        let read = read_bounded_line(&mut reader, &mut lines).await?;
        if read == 0 {
            return Ok(());
        }
        if lines.len() > MAX_LINE_BYTES {
            write_response(
                &mut writer,
                rpc_error(&Value::Null, -32700, "message too large"),
            )
            .await?;
            continue;
        }
        let line = lines.trim();
        if line.is_empty() {
            continue;
        }
        let response = match serde_json::from_str::<Value>(line) {
            Err(_) => Some(rpc_error(&Value::Null, -32700, "parse error")),
            Ok(msg) => handle(&msg).await,
        };
        if let Some(resp) = response {
            write_response(&mut writer, resp).await?;
        }
    }
}

async fn read_bounded_line<R: tokio::io::AsyncBufRead + Unpin>(
    reader: &mut R,
    out: &mut String,
) -> std::io::Result<usize> {
    let mut total = 0usize;
    loop {
        let available = reader.fill_buf().await?;
        if available.is_empty() {
            return Ok(total);
        }
        let newline = available.iter().position(|b| *b == b'\n');
        let take = newline.map(|p| p + 1).unwrap_or(available.len());
        let room = (MAX_LINE_BYTES + 1).saturating_sub(out.len());
        let piece = &available[..take.min(room)];
        if out.len() < MAX_LINE_BYTES + 1 {
            out.push_str(&String::from_utf8_lossy(piece));
        }
        total += take;
        reader.consume(take);
        if newline.is_some() {
            return Ok(total);
        }
    }
}

async fn write_response<W: tokio::io::AsyncWrite + Unpin>(
    writer: &mut W,
    response: Value,
) -> anyhow::Result<()> {
    let mut out = serde_json::to_vec(&response)?;
    out.push(b'\n');
    writer.write_all(&out).await?;
    writer.flush().await?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Cursor;

    #[tokio::test]
    async fn initialize_and_tool_list_are_served() {
        let input = concat!(
            r#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}"#,
            "\n",
            r#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#,
            "\n"
        );
        let reader = BufReader::new(Cursor::new(input.as_bytes().to_vec()));
        let mut output = Vec::new();
        serve(reader, &mut output).await.unwrap();
        let text = String::from_utf8(output).unwrap();
        assert!(text.contains("devinorium-orchestrator"));
        assert!(text.contains("devinorium_thread_launch"));
    }

    #[test]
    fn image_tool_results_keep_mcp_content_blocks() {
        let value = tool_result(Ok(json!({
            "content": [{"type": "image", "data": "abc", "mimeType": "image/jpeg"}],
            "structuredContent": {"width": 10}
        })));
        assert_eq!(value["content"][0]["type"], "image");
        assert_eq!(value["content"][0]["data"], "abc");
        assert_eq!(value["structuredContent"]["width"], 10);
    }

    #[tokio::test]
    async fn overlong_lines_do_not_corrupt_the_stream() {
        let long = "x".repeat(MAX_LINE_BYTES + 100);
        let input = format!("{long}\n{{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"ping\"}}\n");
        let reader = BufReader::new(Cursor::new(input.into_bytes()));
        let mut output = Vec::new();
        serve(reader, &mut output).await.unwrap();
        let text = String::from_utf8(output).unwrap();
        assert!(text.contains("message too large"));
        assert!(text.contains(r#""id":1"#));
    }
}
