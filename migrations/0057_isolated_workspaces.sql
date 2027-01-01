ALTER TABLE users ADD COLUMN isolated_workspaces_enabled INTEGER NOT NULL DEFAULT 0;
ALTER TABLE users ADD COLUMN default_thread_isolation TEXT NOT NULL DEFAULT 'isolated'
  CHECK (default_thread_isolation IN ('host', 'isolated'));

ALTER TABLE threads ADD COLUMN isolation TEXT NOT NULL DEFAULT 'host'
  CHECK (isolation IN ('host', 'isolated'));
ALTER TABLE threads ADD COLUMN workspace_state TEXT NOT NULL DEFAULT 'absent'
  CHECK (workspace_state IN ('absent', 'running', 'stopped', 'missing'));

ALTER TABLE federation_nodes ADD COLUMN os TEXT NOT NULL DEFAULT '';
ALTER TABLE federation_nodes ADD COLUMN arch TEXT NOT NULL DEFAULT '';
ALTER TABLE federation_nodes ADD COLUMN incus INTEGER NOT NULL DEFAULT 0;
ALTER TABLE federation_nodes ADD COLUMN incus_version TEXT;
