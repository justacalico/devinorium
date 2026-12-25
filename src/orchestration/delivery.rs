use crate::db::{NewMessage, ThreadRow};
use crate::AppState;

fn bounded(text: &str, max: usize) -> String {
    if text.chars().count() <= max {
        return text.to_string();
    }
    text.chars().take(max).collect::<String>() + "…"
}

pub async fn deliver_delegation_result(
    state: &AppState,
    thread: &ThreadRow,
    status: &str,
    result: &str,
) {
    let task = match state
        .db
        .orchestration_task_for_thread(&thread.id, thread.user_id)
        .await
    {
        Ok(Some(task)) => task,
        _ => return,
    };
    if task.relationship_type != "delegation" || task.result_message_id.is_some() {
        let _ = state
            .db
            .update_orchestration_task(&task.id, status, None, None)
            .await;
        return;
    }
    let result = bounded(result.trim(), 3_000);
    let content = if result.is_empty() {
        format!("Delegated task {status}: {}", thread.title)
    } else {
        format!("Delegated task {status}: {}\n\n{result}", thread.title)
    };
    let message = match state
        .db
        .add_message(NewMessage {
            thread_id: task.parent_thread_id.clone(),
            role: "system".into(),
            content,
            thinking: None,
            parts: "[]".into(),
            attachments: "[]".into(),
            model: String::new(),
            client_message_id: None,
        })
        .await
    {
        Ok(message) => message,
        Err(error) => {
            tracing::warn!(error = %error, task_id = %task.id, "failed to deliver delegated result");
            return;
        }
    };
    let _ = state.db.touch_thread(&task.parent_thread_id).await;
    if let Err(error) = state
        .db
        .update_orchestration_task(&task.id, status, Some("delivered"), Some(message.id))
        .await
    {
        tracing::warn!(error = %error, task_id = %task.id, "failed to mark delegated result delivered");
    }
}

pub async fn reconcile_undelivered_results(state: &AppState) -> usize {
    let tasks = match state.db.undelivered_orchestration_tasks().await {
        Ok(tasks) => tasks,
        Err(error) => {
            tracing::warn!(error = %error, "failed to load undelivered delegated results");
            return 0;
        }
    };
    let mut delivered = 0;
    for task in tasks {
        let thread = match state.db.get_thread(&task.thread_id, task.user_id).await {
            Ok(Some(thread)) => thread,
            _ => continue,
        };
        let messages = match state
            .db
            .list_recent_message_excerpts(&thread.id, 3, 8_000)
            .await
        {
            Ok(messages) => messages,
            Err(_) => continue,
        };
        let terminal = messages.iter().rev().find(|message| {
            matches!(message.role.as_str(), "assistant" | "error")
                || (message.role == "system" && message.content.trim() == "stopped by user")
        });
        let Some(terminal) = terminal else {
            continue;
        };
        let status = if terminal.role == "assistant" {
            "completed"
        } else if terminal.role == "system" {
            "stopped"
        } else {
            "failed"
        };
        deliver_delegation_result(state, &thread, status, &terminal.content).await;
        delivered += 1;
    }
    delivered
}
