ALTER TABLE users ADD COLUMN default_thread_env_mode TEXT NOT NULL DEFAULT 'worktree' CHECK (default_thread_env_mode IN ('local', 'worktree'));
