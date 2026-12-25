use crate::AppState;

pub async fn stop_running_children(state: &AppState, user_id: i64, parent_thread_id: &str) {
    let rows = match state
        .db
        .running_orchestration_tasks_for_parent(user_id, parent_thread_id)
        .await
    {
        Ok(rows) => rows,
        Err(error) => {
            tracing::warn!(error = %error, parent_thread_id, "failed to load delegated children");
            return;
        }
    };
    for row in rows {
        if state.thread_runner.stop(&row.thread_id).await.is_none() {
            let _ = state
                .db
                .update_orchestration_task(&row.id, "stopped", Some("available"), None)
                .await;
        }
    }
}
