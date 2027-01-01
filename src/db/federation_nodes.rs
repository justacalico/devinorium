//! Satellite nodes paired with this hub.
//!
//! Rows are written when the owner pairs a node; liveness fields refresh
//! on successful info probes. `base_url` is how the hub reaches the node;
//! it is never shown to non-owner users.

/// A row from the `federation_nodes` table.
#[derive(Debug, Clone, sqlx::FromRow)]
pub struct FederationNodeRow {
    pub id: String,
    pub name: String,
    pub base_url: String,
    pub version: String,
    /// Node credential issued at pairing; sent as the bearer token on
    /// every `/api/node/*` call. Never serialized out.
    pub token: Option<String>,
    #[sqlx(default)]
    pub identity_key: String,
    pub last_seen_at: String,
    pub created_at: String,
    #[sqlx(default)]
    pub os: String,
    #[sqlx(default)]
    pub arch: String,
    #[sqlx(default)]
    pub incus: bool,
    #[sqlx(default)]
    pub incus_version: Option<String>,
    #[sqlx(default)]
    pub name_custom: bool,
}

const NODE_COLUMNS: &str = "id, name, base_url, version, token, identity_key, last_seen_at, created_at, os, arch, incus, incus_version, name_custom";

/// Input for pairing or re-pairing a satellite.
pub struct NewFederationNode<'a> {
    pub id: &'a str,
    pub name: &'a str,
    pub base_url: &'a str,
    pub version: &'a str,
    pub token: &'a str,
    pub identity_key: &'a str,
    pub name_custom: bool,
}

impl super::Db {
    /// Insert a paired node or update an existing pairing. Re-pairing (for
    /// example after the satellite moved to a new URL) updates the address,
    /// name, version and credential, and refreshes `last_seen_at`.
    pub async fn upsert_federation_node(
        &self,
        node: NewFederationNode<'_>,
    ) -> anyhow::Result<FederationNodeRow> {
        let sql = format!(
            "INSERT INTO federation_nodes
                 (id, name, base_url, version, token, identity_key, name_custom, last_seen_at)
             VALUES (?, ?, ?, ?, ?, ?, ?, strftime('%Y-%m-%dT%H:%M:%fZ','now'))
             ON CONFLICT(id) DO UPDATE SET
                 name = excluded.name,
                 base_url = excluded.base_url,
                 version = excluded.version,
                 token = excluded.token,
                 identity_key = excluded.identity_key,
                 name_custom = excluded.name_custom,
                 last_seen_at = excluded.last_seen_at
             RETURNING {NODE_COLUMNS}"
        );
        let row = sqlx::query_as::<_, FederationNodeRow>(&sql)
            .bind(node.id)
            .bind(node.name)
            .bind(node.base_url)
            .bind(node.version)
            .bind(node.token)
            .bind(node.identity_key)
            .bind(node.name_custom)
            .fetch_one(self.pool())
            .await?;
        Ok(row)
    }

    /// Refresh a node's liveness fields after a successful info probe.
    /// Failures are ignored: a dead node's stale row is the signal itself.
    pub async fn touch_federation_node(
        &self,
        id: &str,
        name: &str,
        version: &str,
        identity_key: &str,
    ) {
        let _ = sqlx::query(
            "UPDATE federation_nodes SET
                 name = CASE WHEN name_custom = 0 THEN ? ELSE name END,
                 version = ?,
                 identity_key = CASE WHEN identity_key = '' THEN ? ELSE identity_key END,
                 last_seen_at = strftime('%Y-%m-%dT%H:%M:%fZ','now')
             WHERE id = ?",
        )
        .bind(name)
        .bind(version)
        .bind(identity_key)
        .bind(id)
        .execute(self.pool())
        .await;
    }

    pub async fn rename_federation_node(
        &self,
        id: &str,
        name: &str,
    ) -> anyhow::Result<Option<FederationNodeRow>> {
        let sql = format!(
            "UPDATE federation_nodes SET name = ?, name_custom = 1 WHERE id = ?
             RETURNING {NODE_COLUMNS}"
        );
        let row = sqlx::query_as::<_, FederationNodeRow>(&sql)
            .bind(name)
            .bind(id)
            .fetch_optional(self.pool())
            .await?;
        Ok(row)
    }

    pub async fn list_federation_nodes(&self) -> anyhow::Result<Vec<FederationNodeRow>> {
        let sql = format!(
            "SELECT {NODE_COLUMNS}
             FROM federation_nodes ORDER BY name COLLATE NOCASE, id"
        );
        let rows = sqlx::query_as::<_, FederationNodeRow>(&sql)
            .fetch_all(self.pool())
            .await?;
        Ok(rows)
    }

    pub async fn get_federation_node(&self, id: &str) -> anyhow::Result<Option<FederationNodeRow>> {
        let sql = format!("SELECT {NODE_COLUMNS} FROM federation_nodes WHERE id = ?");
        let row = sqlx::query_as::<_, FederationNodeRow>(&sql)
            .bind(id)
            .fetch_optional(self.pool())
            .await?;
        Ok(row)
    }

    /// Replace the hub-side address after a cryptographic identity check.
    pub async fn set_federation_node_platform(
        &self,
        id: &str,
        os: &str,
        arch: &str,
        incus: bool,
        incus_version: Option<&str>,
    ) -> anyhow::Result<()> {
        sqlx::query(
            "UPDATE federation_nodes SET os = ?, arch = ?, incus = ?, incus_version = ? WHERE id = ?",
        )
        .bind(os)
        .bind(arch)
        .bind(incus)
        .bind(incus_version)
        .bind(id)
        .execute(self.pool())
        .await?;
        Ok(())
    }

    pub async fn update_federation_node_base_url(
        &self,
        id: &str,
        base_url: &str,
    ) -> anyhow::Result<()> {
        sqlx::query("UPDATE federation_nodes SET base_url = ? WHERE id = ?")
            .bind(base_url)
            .bind(id)
            .execute(self.pool())
            .await?;
        Ok(())
    }

    pub async fn delete_federation_node(&self, id: &str) -> anyhow::Result<bool> {
        let res = sqlx::query("DELETE FROM federation_nodes WHERE id = ?")
            .bind(id)
            .execute(self.pool())
            .await?;
        Ok(res.rows_affected() > 0)
    }
}

#[cfg(test)]
mod tests {
    use super::NewFederationNode;
    use crate::db::Db;

    async fn db() -> Db {
        Db::connect("sqlite::memory:").await.unwrap()
    }

    #[tokio::test]
    async fn federation_node_roundtrip() {
        let db = db().await;
        let n = db
            .upsert_federation_node(NewFederationNode {
                id: "id-1",
                name: "box",
                base_url: "http://10.0.0.2:7878",
                version: "0.1.0",
                token: "tok1",
                identity_key: "identity",
                name_custom: false,
            })
            .await
            .unwrap();
        assert_eq!(n.name, "box");
        assert_eq!(n.base_url, "http://10.0.0.2:7878");

        let listed = db.list_federation_nodes().await.unwrap();
        assert_eq!(listed.len(), 1);

        // Re-registering keeps the row and refreshes the address.
        let n2 = db
            .upsert_federation_node(NewFederationNode {
                id: "id-1",
                name: "box2",
                base_url: "http://10.0.0.9:7878",
                version: "0.2.0",
                token: "tok2",
                identity_key: "identity2",
                name_custom: false,
            })
            .await
            .unwrap();
        assert_eq!(n2.name, "box2");
        assert_eq!(n2.base_url, "http://10.0.0.9:7878");
        assert_eq!(n2.version, "0.2.0");
        assert_eq!(n2.created_at, n.created_at);
        assert_eq!(db.list_federation_nodes().await.unwrap().len(), 1);

        assert!(db.get_federation_node("id-1").await.unwrap().is_some());
        db.upsert_federation_node(NewFederationNode {
            id: "legacy",
            name: "legacy",
            base_url: "http://10.0.0.8:7878",
            version: "",
            token: "t",
            identity_key: "",
            name_custom: false,
        })
        .await
        .unwrap();
        db.touch_federation_node(
            "legacy",
            "HP Laptop 45-24562xvd",
            "0.3.0",
            "learned-identity",
        )
        .await;
        assert_eq!(
            db.get_federation_node("legacy")
                .await
                .unwrap()
                .unwrap()
                .name,
            "HP Laptop 45-24562xvd"
        );
        assert_eq!(
            db.get_federation_node("legacy")
                .await
                .unwrap()
                .unwrap()
                .identity_key,
            "learned-identity"
        );
        let renamed = db
            .rename_federation_node("id-1", "AMD Desktop")
            .await
            .unwrap()
            .unwrap();
        assert_eq!(renamed.name, "AMD Desktop");
        assert!(renamed.name_custom);
        db.touch_federation_node("id-1", "box2", "0.9.0", "other-identity")
            .await;
        let kept = db.get_federation_node("id-1").await.unwrap().unwrap();
        assert_eq!(kept.name, "AMD Desktop");
        assert_eq!(kept.version, "0.9.0");
        assert!(kept.name_custom);
        assert_eq!(kept.identity_key, "identity2");
        assert!(db
            .rename_federation_node("missing", "nope")
            .await
            .unwrap()
            .is_none());
        db.update_federation_node_base_url("id-1", "http://10.0.0.10:7878")
            .await
            .unwrap();
        assert_eq!(
            db.get_federation_node("id-1")
                .await
                .unwrap()
                .unwrap()
                .base_url,
            "http://10.0.0.10:7878"
        );
        assert!(db.delete_federation_node("id-1").await.unwrap());
        assert!(db.get_federation_node("id-1").await.unwrap().is_none());
        assert!(!db.delete_federation_node("id-1").await.unwrap());
    }

    #[tokio::test]
    async fn list_federation_nodes_orders_by_name() {
        let db = db().await;
        db.upsert_federation_node(NewFederationNode {
            id: "a",
            name: "zeta",
            base_url: "http://a",
            version: "",
            token: "t",
            identity_key: "",
            name_custom: false,
        })
        .await
        .unwrap();
        db.upsert_federation_node(NewFederationNode {
            id: "b",
            name: "Alpha",
            base_url: "http://b",
            version: "",
            token: "t",
            identity_key: "",
            name_custom: false,
        })
        .await
        .unwrap();
        let names: Vec<String> = db
            .list_federation_nodes()
            .await
            .unwrap()
            .into_iter()
            .map(|n| n.name)
            .collect();
        assert_eq!(names, ["Alpha", "zeta"]);
    }
}
