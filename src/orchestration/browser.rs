use serde_json::Value;

use super::service::{OrchestrationContext, OrchestrationError, ToolResult};
use super::types::{BrowserCloseTabArgs, BrowserOpenTabArgs};

pub fn open_tab(ctx: &OrchestrationContext, args: BrowserOpenTabArgs) -> ToolResult<Value> {
    let session = ctx.state.browser_sessions.for_thread(&ctx.parent_thread.id);
    let tab = session
        .open_tab(args.url.as_deref().unwrap_or(""))
        .map_err(OrchestrationError::bad_request)?;
    let panel_open = session.viewer_count() > 0;
    let mut result = serde_json::json!({
        "tab_id": tab.id,
        "url": tab.url,
        "panel_open": panel_open,
    });
    if !panel_open {
        result["message"] = serde_json::json!(
            "The browser panel is not open. The tab exists; ask the user to open the browser panel to see it."
        );
    }
    Ok(result)
}

pub fn close_tab(ctx: &OrchestrationContext, args: BrowserCloseTabArgs) -> ToolResult<Value> {
    let session = ctx.state.browser_sessions.for_thread(&ctx.parent_thread.id);
    let closed = session
        .close_tab(args.tab_id.as_deref())
        .map_err(OrchestrationError::bad_request)?;
    Ok(serde_json::json!({
        "closed": true,
        "tab_id": closed.id,
    }))
}
