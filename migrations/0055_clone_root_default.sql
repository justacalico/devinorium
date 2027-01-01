-- Align clone_root with worktree_root and project_root: default to `~`
-- (the server home directory). Existing unset rows land on `~`.

UPDATE users SET clone_root = '~' WHERE clone_root IS NULL OR clone_root = '';
