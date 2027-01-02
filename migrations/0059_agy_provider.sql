-- Antigravity CLI (`agy`) is a built-in ACP driver. The driver check has
-- to be rebuilt before the seeded row can be inserted.

CREATE TABLE provider_instances_new (
    id            TEXT PRIMARY KEY,
    driver        TEXT NOT NULL CHECK (driver IN ('devin', 'opencode', 'grok', 'gemini', 'codex', 'acp', 'agy')),
    display_name  TEXT NOT NULL,
    enabled       INTEGER NOT NULL DEFAULT 1,
    command_path  TEXT NOT NULL,
    command_args  TEXT NOT NULL DEFAULT '[]',
    environment   TEXT NOT NULL DEFAULT '[]',
    config        TEXT NOT NULL DEFAULT '{}',
    icon          TEXT NOT NULL DEFAULT '',
    accent_color  TEXT NOT NULL DEFAULT '',
    sort_order    INTEGER NOT NULL DEFAULT 0,
    builtin       INTEGER NOT NULL DEFAULT 0,
    created_at    TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
    updated_at    TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);

INSERT INTO provider_instances_new
    (id, driver, display_name, enabled, command_path, command_args, environment, config, icon, accent_color, sort_order, builtin, created_at, updated_at)
SELECT
    id, driver, display_name, enabled, command_path, command_args, environment, config, icon, accent_color, sort_order, builtin, created_at, updated_at
FROM provider_instances;

DROP TABLE provider_instances;
ALTER TABLE provider_instances_new RENAME TO provider_instances;

CREATE UNIQUE INDEX provider_instances_display_name_ci
    ON provider_instances(display_name COLLATE NOCASE);
CREATE INDEX provider_instances_enabled_order
    ON provider_instances(enabled, sort_order, display_name);

INSERT INTO provider_instances
    (id, driver, display_name, enabled, command_path, command_args, config, icon, sort_order, builtin)
SELECT 'agy', 'agy', 'Antigravity CLI', 1, 'agy', '["acp"]', '{"customModels":[]}', 'agy', 50, 1
WHERE NOT EXISTS (SELECT 1 FROM provider_instances WHERE id = 'agy');
