use serde::{Deserialize, Serialize};
use sqlx::Row;

use crate::db::{Db, ThreadRow};

#[derive(Debug, Clone, Serialize, Deserialize, sqlx::FromRow)]
pub struct OrchestrationTaskRow {
    pub id: String,
    pub user_id: i64,
    pub parent_thread_id: String,
    pub thread_id: String,
    pub relationship_type: String,
    pub status: String,
    pub result_delivery_state: String,
    pub result_message_id: Option<i64>,
    pub created_at: String,
    pub updated_at: String,
}

#[derive(Debug, Clone, Serialize, sqlx::FromRow)]
pub struct UsageBreakdownRow {
    pub project_id: Option<i64>,
    pub project_name: Option<String>,
    pub thread_id: String,
    pub thread_title: String,
    pub provider_id: String,
    pub model: String,
    pub records: i64,
    pub input_tokens: i64,
    pub output_tokens: i64,
    pub thought_tokens: i64,
    pub cached_read_tokens: i64,
    pub cached_write_tokens: i64,
    pub total_tokens: i64,
    pub cost_amount: Option<f64>,
    pub cost_currency: Option<String>,
}

pub struct OrchestrationThreadPage<'a> {
    pub project_id: Option<i64>,
    pub provider_id: Option<&'a str>,
    pub title_contains: Option<&'a str>,
    pub updated_since: Option<&'a str>,
    pub limit: i64,
    pub offset: i64,
}

const THREAD_SELECT: &str = "SELECT threads.*, (SELECT role FROM messages WHERE messages.thread_id = threads.id ORDER BY id DESC LIMIT 1) AS last_message_role,
EXISTS(SELECT 1 FROM messages unseen WHERE unseen.thread_id = threads.id AND unseen.role IN ('assistant', 'error') AND unseen.id > threads.viewed_message_id) AS unread,
(SELECT id FROM thread_shares WHERE thread_shares.thread_id = threads.id) AS share_id
FROM threads";

impl Db {
    pub async fn orchestration_idempotent_response(
        &self,
        user_id: i64,
        tool: &str,
        key: &str,
    ) -> anyhow::Result<Option<serde_json::Value>> {
        let row: Option<(String,)> = sqlx::query_as(
            "SELECT response_json FROM orchestration_requests WHERE user_id = ? AND tool = ? AND idempotency_key = ?",
        )
        .bind(user_id)
        .bind(tool)
        .bind(key)
        .fetch_optional(self.pool())
        .await?;
        Ok(row.and_then(|(raw,)| serde_json::from_str(&raw).ok()))
    }

    pub async fn store_orchestration_idempotent_response(
        &self,
        user_id: i64,
        key: &str,
        tool: &str,
        response: &serde_json::Value,
    ) -> anyhow::Result<()> {
        sqlx::query(
            "INSERT OR IGNORE INTO orchestration_requests (user_id, idempotency_key, tool, response_json)
             VALUES (?, ?, ?, ?)",
        )
        .bind(user_id)
        .bind(key)
        .bind(tool)
        .bind(response.to_string())
        .execute(self.pool())
        .await?;
        Ok(())
    }

    pub async fn orchestration_project_page(
        &self,
        user_id: i64,
        query: Option<&str>,
        limit: i64,
        offset: i64,
    ) -> anyhow::Result<Vec<crate::db::ProjectRow>> {
        let mut sql = "SELECT * FROM projects WHERE user_id = ?".to_string();
        if query.is_some() {
            sql.push_str(" AND (lower(name) LIKE ? ESCAPE '\' OR lower(path) LIKE ? ESCAPE '\')");
        }
        sql.push_str(" ORDER BY pinned DESC, position ASC, id ASC LIMIT ? OFFSET ?");
        let mut q = sqlx::query_as::<_, crate::db::ProjectRow>(&sql).bind(user_id);
        if let Some(query) = query {
            let needle = format!("%{}%", like_escape(&query.to_lowercase()));
            q = q.bind(needle.clone()).bind(needle);
        }
        q.bind(limit)
            .bind(offset)
            .fetch_all(self.pool())
            .await
            .map_err(Into::into)
    }

    pub async fn orchestration_thread_page(
        &self,
        user_id: i64,
        page: OrchestrationThreadPage<'_>,
    ) -> anyhow::Result<Vec<ThreadRow>> {
        let mut sql = format!("{THREAD_SELECT} WHERE user_id = ?");
        if page.project_id.is_some() {
            sql.push_str(" AND project_id = ?");
        }
        if page.provider_id.is_some() {
            sql.push_str(" AND provider_id = ?");
        }
        if page.title_contains.is_some() {
            sql.push_str(" AND lower(title) LIKE ? ESCAPE '\\'");
        }
        if page.updated_since.is_some() {
            sql.push_str(" AND updated_at >= ?");
        }
        sql.push_str(" ORDER BY pinned DESC, updated_at DESC, id DESC LIMIT ? OFFSET ?");
        let mut q = sqlx::query_as::<_, ThreadRow>(&sql).bind(user_id);
        if let Some(project_id) = page.project_id {
            q = q.bind(project_id);
        }
        if let Some(provider_id) = page.provider_id {
            q = q.bind(provider_id);
        }
        if let Some(title) = page.title_contains {
            q = q.bind(format!("%{}%", like_escape(&title.to_lowercase())));
        }
        if let Some(updated_since) = page.updated_since {
            q = q.bind(updated_since);
        }
        q.bind(page.limit)
            .bind(page.offset)
            .fetch_all(self.pool())
            .await
            .map_err(Into::into)
    }

    pub async fn orchestration_search_threads(
        &self,
        user_id: i64,
        query: &str,
        project_id: Option<i64>,
        limit: i64,
        offset: i64,
    ) -> anyhow::Result<Vec<(ThreadRow, Option<String>)>> {
        let needle = format!("%{}%", like_escape(&query.to_lowercase()));
        let mut sql = format!(
            "{THREAD_SELECT}
             WHERE user_id = ? AND EXISTS (
                 SELECT 1 FROM messages m
                 WHERE m.thread_id = threads.id AND lower(m.content) LIKE ? ESCAPE '\\'
             )"
        );
        if project_id.is_some() {
            sql.push_str(" AND project_id = ?");
        }
        sql.push_str(" ORDER BY pinned DESC, updated_at DESC, id DESC LIMIT ? OFFSET ?");
        let mut q = sqlx::query_as::<_, ThreadRow>(&sql)
            .bind(user_id)
            .bind(&needle);
        if let Some(project_id) = project_id {
            q = q.bind(project_id);
        }
        let threads = q.bind(limit).bind(offset).fetch_all(self.pool()).await?;
        let mut out = Vec::with_capacity(threads.len());
        for thread in threads {
            let excerpt: Option<String> = sqlx::query_scalar(
                "SELECT substr(content, 1, 500) FROM messages
                 WHERE thread_id = ? AND lower(content) LIKE ? ESCAPE '\\'
                 ORDER BY id DESC LIMIT 1",
            )
            .bind(&thread.id)
            .bind(&needle)
            .fetch_optional(self.pool())
            .await?;
            out.push((thread, excerpt));
        }
        Ok(out)
    }

    pub async fn orchestration_tasks_for_threads(
        &self,
        user_id: i64,
        thread_ids: &[String],
    ) -> anyhow::Result<std::collections::HashMap<String, OrchestrationTaskRow>> {
        if thread_ids.is_empty() {
            return Ok(std::collections::HashMap::new());
        }
        let mut query = sqlx::query_builder::QueryBuilder::new(
            "SELECT * FROM orchestration_tasks WHERE user_id = ",
        );
        query.push_bind(user_id).push(" AND thread_id IN (");
        let mut separated = query.separated(", ");
        for id in thread_ids {
            separated.push_bind(id);
        }
        separated.push_unseparated(")");
        Ok(query
            .build_query_as::<OrchestrationTaskRow>()
            .fetch_all(self.pool())
            .await?
            .into_iter()
            .map(|row| (row.thread_id.clone(), row))
            .collect())
    }

    pub async fn running_orchestration_tasks_for_parent(
        &self,
        user_id: i64,
        parent_thread_id: &str,
    ) -> anyhow::Result<Vec<OrchestrationTaskRow>> {
        sqlx::query_as::<_, OrchestrationTaskRow>(
            "SELECT * FROM orchestration_tasks
             WHERE user_id = ? AND parent_thread_id = ? AND status = 'running'
             ORDER BY created_at ASC",
        )
        .bind(user_id)
        .bind(parent_thread_id)
        .fetch_all(self.pool())
        .await
        .map_err(Into::into)
    }

    pub async fn undelivered_orchestration_tasks(
        &self,
    ) -> anyhow::Result<Vec<OrchestrationTaskRow>> {
        sqlx::query_as::<_, OrchestrationTaskRow>(
            "SELECT * FROM orchestration_tasks
             WHERE result_delivery_state != 'delivered'
             ORDER BY created_at ASC",
        )
        .fetch_all(self.pool())
        .await
        .map_err(Into::into)
    }

    pub async fn create_orchestration_task(
        &self,
        id: &str,
        user_id: i64,
        parent_thread_id: &str,
        thread_id: &str,
    ) -> anyhow::Result<OrchestrationTaskRow> {
        sqlx::query_as::<_, OrchestrationTaskRow>(
            "INSERT INTO orchestration_tasks (id, user_id, parent_thread_id, thread_id, status)
             VALUES (?, ?, ?, ?, 'running') RETURNING *",
        )
        .bind(id)
        .bind(user_id)
        .bind(parent_thread_id)
        .bind(thread_id)
        .fetch_one(self.pool())
        .await
        .map_err(Into::into)
    }

    pub async fn orchestration_task(
        &self,
        id: &str,
        user_id: i64,
    ) -> anyhow::Result<Option<OrchestrationTaskRow>> {
        sqlx::query_as::<_, OrchestrationTaskRow>(
            "SELECT * FROM orchestration_tasks WHERE id = ? AND user_id = ?",
        )
        .bind(id)
        .bind(user_id)
        .fetch_optional(self.pool())
        .await
        .map_err(Into::into)
    }

    pub async fn orchestration_task_for_thread(
        &self,
        thread_id: &str,
        user_id: i64,
    ) -> anyhow::Result<Option<OrchestrationTaskRow>> {
        sqlx::query_as::<_, OrchestrationTaskRow>(
            "SELECT * FROM orchestration_tasks WHERE thread_id = ? AND user_id = ?",
        )
        .bind(thread_id)
        .bind(user_id)
        .fetch_optional(self.pool())
        .await
        .map_err(Into::into)
    }

    pub async fn list_orchestration_tasks(
        &self,
        user_id: i64,
        parent_thread_id: Option<&str>,
        limit: i64,
        offset: i64,
    ) -> anyhow::Result<Vec<OrchestrationTaskRow>> {
        let mut sql = "SELECT * FROM orchestration_tasks WHERE user_id = ?".to_string();
        if parent_thread_id.is_some() {
            sql.push_str(" AND parent_thread_id = ?");
        }
        sql.push_str(" ORDER BY updated_at DESC, id DESC LIMIT ? OFFSET ?");
        let mut q = sqlx::query_as::<_, OrchestrationTaskRow>(&sql).bind(user_id);
        if let Some(parent) = parent_thread_id {
            q = q.bind(parent);
        }
        q.bind(limit)
            .bind(offset)
            .fetch_all(self.pool())
            .await
            .map_err(Into::into)
    }

    pub async fn update_orchestration_task(
        &self,
        id: &str,
        status: &str,
        delivery_state: Option<&str>,
        result_message_id: Option<i64>,
    ) -> anyhow::Result<()> {
        sqlx::query(
            "UPDATE orchestration_tasks
             SET status = ?, result_delivery_state = CASE
                     WHEN result_delivery_state = 'delivered' THEN 'delivered'
                     ELSE COALESCE(?, result_delivery_state)
                 END,
                 result_message_id = COALESCE(?, result_message_id),
                 updated_at = strftime('%Y-%m-%dT%H:%M:%fZ','now')
             WHERE id = ?",
        )
        .bind(status)
        .bind(delivery_state)
        .bind(result_message_id)
        .bind(id)
        .execute(self.pool())
        .await?;
        Ok(())
    }

    pub async fn orchestration_usage_summary(
        &self,
        user_id: i64,
        since_day: &str,
        tz_offset_minutes: i64,
        project_id: Option<i64>,
        thread_id: Option<&str>,
    ) -> anyhow::Result<(Vec<crate::db::UsageBucket>, crate::db::UsageTotals)> {
        let tz_modifier = format!("{tz_offset_minutes:+} minutes");
        let mut sql =
            "SELECT date(u.created_at, ?) AS day, u.provider_id, u.model, u.cost_currency,
            COUNT(*) AS records,
            SUM(u.input_tokens) AS input_tokens,
            SUM(u.output_tokens) AS output_tokens,
            SUM(u.thought_tokens) AS thought_tokens,
            SUM(u.cached_read_tokens) AS cached_read_tokens,
            SUM(u.cached_write_tokens) AS cached_write_tokens,
            SUM(u.total_tokens) AS total_tokens,
            SUM(u.cost_amount) AS cost_amount
            FROM usage_events u JOIN threads t ON t.id = u.thread_id
            WHERE u.user_id = ? AND date(u.created_at, ?) >= ?"
                .to_string();
        if project_id.is_some() {
            sql.push_str(" AND t.project_id = ?");
        }
        if thread_id.is_some() {
            sql.push_str(" AND u.thread_id = ?");
        }
        sql.push_str(" GROUP BY day, u.provider_id, u.model, u.cost_currency ORDER BY day, u.provider_id, u.model, u.cost_currency");
        let mut query = sqlx::query(&sql)
            .bind(&tz_modifier)
            .bind(user_id)
            .bind(&tz_modifier)
            .bind(since_day);
        if let Some(project_id) = project_id {
            query = query.bind(project_id);
        }
        if let Some(thread_id) = thread_id {
            query = query.bind(thread_id);
        }
        let rows = query.fetch_all(self.pool()).await?;
        let mut buckets = Vec::with_capacity(rows.len());
        let mut totals = crate::db::UsageTotals::default();
        for row in rows {
            let bucket = crate::db::UsageBucket {
                day: row.get("day"),
                provider_id: row.get("provider_id"),
                model: row.get("model"),
                records: row.get("records"),
                input_tokens: row.get("input_tokens"),
                output_tokens: row.get("output_tokens"),
                thought_tokens: row.get("thought_tokens"),
                cached_read_tokens: row.get("cached_read_tokens"),
                cached_write_tokens: row.get("cached_write_tokens"),
                total_tokens: row.get("total_tokens"),
                cost_amount: row.get("cost_amount"),
                cost_currency: row.get("cost_currency"),
            };
            totals.records += bucket.records;
            totals.input_tokens += bucket.input_tokens;
            totals.output_tokens += bucket.output_tokens;
            totals.thought_tokens += bucket.thought_tokens;
            totals.cached_read_tokens += bucket.cached_read_tokens;
            totals.cached_write_tokens += bucket.cached_write_tokens;
            totals.total_tokens += bucket.total_tokens;
            if let Some(amount) = bucket.cost_amount {
                let currency = bucket.cost_currency.clone().unwrap_or_default();
                match totals
                    .costs
                    .iter_mut()
                    .find(|cost| cost.currency == currency)
                {
                    Some(cost) => cost.amount += amount,
                    None => totals
                        .costs
                        .push(crate::db::usage::UsageCost { currency, amount }),
                }
            }
            buckets.push(bucket);
        }
        Ok((buckets, totals))
    }

    pub async fn orchestration_usage_breakdown(
        &self,
        user_id: i64,
        since_day: &str,
        tz_offset_minutes: i64,
        project_id: Option<i64>,
        thread_id: Option<&str>,
    ) -> anyhow::Result<Vec<UsageBreakdownRow>> {
        let tz_modifier = format!("{tz_offset_minutes:+} minutes");
        let mut sql = "SELECT t.project_id, p.name AS project_name, u.thread_id,
            t.title AS thread_title, u.provider_id, u.model, u.cost_currency,
            COUNT(*) AS records,
            COALESCE(SUM(u.input_tokens), 0) AS input_tokens,
            COALESCE(SUM(u.output_tokens), 0) AS output_tokens,
            COALESCE(SUM(u.thought_tokens), 0) AS thought_tokens,
            COALESCE(SUM(u.cached_read_tokens), 0) AS cached_read_tokens,
            COALESCE(SUM(u.cached_write_tokens), 0) AS cached_write_tokens,
            COALESCE(SUM(u.total_tokens), 0) AS total_tokens,
            SUM(u.cost_amount) AS cost_amount
            FROM usage_events u
            JOIN threads t ON t.id = u.thread_id
            LEFT JOIN projects p ON p.id = t.project_id
            WHERE u.user_id = ? AND date(u.created_at, ?) >= ?"
            .to_string();
        if project_id.is_some() {
            sql.push_str(" AND t.project_id = ?");
        }
        if thread_id.is_some() {
            sql.push_str(" AND u.thread_id = ?");
        }
        sql.push_str(
            " GROUP BY t.project_id, p.name, u.thread_id, t.title, u.provider_id, u.model, u.cost_currency
             ORDER BY total_tokens DESC, records DESC LIMIT 100",
        );
        let mut query = sqlx::query_as::<_, UsageBreakdownRow>(&sql)
            .bind(user_id)
            .bind(&tz_modifier)
            .bind(since_day);
        if let Some(project_id) = project_id {
            query = query.bind(project_id);
        }
        if let Some(thread_id) = thread_id {
            query = query.bind(thread_id);
        }
        query.fetch_all(self.pool()).await.map_err(Into::into)
    }

    pub async fn usage_totals_for_scope(
        &self,
        user_id: i64,
        project_id: Option<i64>,
        thread_id: Option<&str>,
    ) -> anyhow::Result<crate::db::UsageTotals> {
        let mut sql = "SELECT COUNT(*) AS records,
            COALESCE(SUM(u.input_tokens), 0) AS input_tokens,
            COALESCE(SUM(u.output_tokens), 0) AS output_tokens,
            COALESCE(SUM(u.thought_tokens), 0) AS thought_tokens,
            COALESCE(SUM(u.cached_read_tokens), 0) AS cached_read_tokens,
            COALESCE(SUM(u.cached_write_tokens), 0) AS cached_write_tokens,
            COALESCE(SUM(u.total_tokens), 0) AS total_tokens
            FROM usage_events u JOIN threads t ON t.id = u.thread_id
            WHERE u.user_id = ?"
            .to_string();
        if project_id.is_some() {
            sql.push_str(" AND t.project_id = ?");
        }
        if thread_id.is_some() {
            sql.push_str(" AND u.thread_id = ?");
        }
        let mut q = sqlx::query(&sql).bind(user_id);
        if let Some(project_id) = project_id {
            q = q.bind(project_id);
        }
        if let Some(thread_id) = thread_id {
            q = q.bind(thread_id);
        }
        let row = q.fetch_one(self.pool()).await?;

        let mut cost_sql =
            "SELECT COALESCE(u.cost_currency, '') AS cost_currency, SUM(u.cost_amount) AS amount
            FROM usage_events u JOIN threads t ON t.id = u.thread_id
            WHERE u.user_id = ? AND u.cost_amount IS NOT NULL"
                .to_string();
        if project_id.is_some() {
            cost_sql.push_str(" AND t.project_id = ?");
        }
        if thread_id.is_some() {
            cost_sql.push_str(" AND u.thread_id = ?");
        }
        cost_sql.push_str(" GROUP BY COALESCE(u.cost_currency, '')");
        let mut cq = sqlx::query(&cost_sql).bind(user_id);
        if let Some(project_id) = project_id {
            cq = cq.bind(project_id);
        }
        if let Some(thread_id) = thread_id {
            cq = cq.bind(thread_id);
        }
        let cost_rows = cq.fetch_all(self.pool()).await?;

        Ok(crate::db::UsageTotals {
            records: row.get("records"),
            input_tokens: row.get("input_tokens"),
            output_tokens: row.get("output_tokens"),
            thought_tokens: row.get("thought_tokens"),
            cached_read_tokens: row.get("cached_read_tokens"),
            cached_write_tokens: row.get("cached_write_tokens"),
            total_tokens: row.get("total_tokens"),
            costs: cost_rows
                .iter()
                .map(|r| crate::db::usage::UsageCost {
                    currency: r.get::<String, _>("cost_currency"),
                    amount: r.get("amount"),
                })
                .collect(),
        })
    }
}

fn like_escape(value: &str) -> String {
    value
        .replace('\\', "\\\\")
        .replace('%', "\\%")
        .replace('_', "\\_")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn like_escape_escapes_wildcards() {
        assert_eq!(like_escape("a%b_c\\d"), "a\\%b\\_c\\\\d");
    }
}
