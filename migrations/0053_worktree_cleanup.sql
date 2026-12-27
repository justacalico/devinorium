ALTER TABLE threads ADD COLUMN worktree_state TEXT NOT NULL DEFAULT 'active';
ALTER TABLE threads ADD COLUMN worktree_deleted_at TEXT;
ALTER TABLE threads ADD COLUMN worktree_merged_at TEXT;
ALTER TABLE threads ADD COLUMN worktree_cleanup_warning TEXT;
ALTER TABLE threads ADD COLUMN last_activity_at TEXT NOT NULL DEFAULT '1970-01-01T00:00:00.000Z';
UPDATE threads SET last_activity_at = updated_at WHERE last_activity_at = '1970-01-01T00:00:00.000Z';
CREATE INDEX IF NOT EXISTS idx_threads_worktree_cleanup ON threads(env_mode, worktree_state, last_activity_at);
