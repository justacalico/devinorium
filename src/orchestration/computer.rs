use serde_json::Value;

use super::service::{OrchestrationContext, OrchestrationError, ToolResult};
use crate::computer::{ComputerError, ComputerErrorKind};

fn map_error(error: ComputerError) -> OrchestrationError {
    match error.kind {
        ComputerErrorKind::Disabled => OrchestrationError {
            status: 403,
            code: "computer_disabled",
            message: error.message,
        },
        ComputerErrorKind::Busy => OrchestrationError {
            status: 409,
            code: "computer_busy",
            message: error.message,
        },
        ComputerErrorKind::Unavailable => OrchestrationError {
            status: 503,
            code: "computer_unavailable",
            message: error.message,
        },
        ComputerErrorKind::BadRequest => OrchestrationError::bad_request(error.message),
        ComputerErrorKind::Internal => OrchestrationError::internal(error.message),
    }
}

pub async fn invoke(ctx: &OrchestrationContext, tool: &str, arguments: Value) -> ToolResult<Value> {
    if !ctx.user.is_owner {
        return Err(OrchestrationError::forbidden(
            "computer use is restricted to the server owner",
        ));
    }
    if ctx.grant.node_id.is_some() {
        return Err(OrchestrationError::conflict(
            "computer use is handled by the machine running this thread",
        ));
    }
    let enabled = ctx.state.db.get_computer_use_enabled().await.map_err(|e| {
        tracing::error!(error = %e, "computer use setting lookup failed");
        OrchestrationError::internal("internal error")
    })?;
    let owner = format!("thread:{}", ctx.grant.thread_id);
    let computer = ctx.state.computer.scoped_server_enabled(enabled);
    crate::computer::orchestration::invoke(&computer, &owner, tool, arguments)
        .await
        .map_err(map_error)
}
