-- Runtime-configured provider instances.
--
-- Provider implementations are driver kinds; rows in this table are the
-- user-visible instances those drivers run with. The legacy built-in ids are
-- seeded here so existing users and threads keep pointing at the same
-- provider without a data rewrite.

CREATE TABLE provider_instances (
    id            TEXT PRIMARY KEY,
    driver        TEXT NOT NULL CHECK (driver IN ('devin', 'opencode', 'grok', 'gemini', 'codex', 'acp')),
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

CREATE UNIQUE INDEX provider_instances_display_name_ci
    ON provider_instances(display_name COLLATE NOCASE);
CREATE INDEX provider_instances_enabled_order
    ON provider_instances(enabled, sort_order, display_name);

INSERT INTO provider_instances
    (id, driver, display_name, enabled, command_path, command_args, config, icon, sort_order, builtin)
VALUES
    ('devin-cli', 'devin', 'Devin CLI', 1, 'devin', '["acp"]', '{"customModels":[]}', 'devin', 0, 1),
    ('opencode', 'opencode', 'OpenCode', 1, 'opencode', '["acp"]', '{"customModels":[]}', 'opencode', 10, 1),
    ('codex', 'codex', 'Codex CLI', 1, 'codex', '[]', '{"customModels":[]}', 'codex', 20, 1),
    ('grok', 'grok', 'Grok Code', 1, 'grok', '["agent","stdio"]', '{"customModels":[]}', 'grok', 30, 1),
    ('gemini', 'gemini', 'Gemini CLI', 1, 'gemini', '["--experimental-acp"]', '{"customModels":[]}', 'gemini', 40, 1);
