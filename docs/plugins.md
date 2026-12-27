# Plugins

Plugins add skills, slash commands, MCP tool servers, and shell hooks to agent runs. The layout is compatible with Claude Code plugins:

```text
my-plugin/
├── .claude-plugin/plugin.json
├── skills/<name>/SKILL.md
├── commands/<name>.md
├── hooks/hooks.json
└── .mcp.json
```

Every part is optional. A plugin can contain only commands or only skills.

## Install a plugin

Go to **Settings → Plugins** and install from either:

- a git URL
- an absolute path to a local plugin directory

A repository or directory can also be a marketplace with `.claude-plugin/marketplace.json`. In that case each listed plugin is installed.

Only install plugins you trust. User plugins can run shell commands and local tool servers as the server user.

## User and project plugins

User plugins are installed from Settings and can provide skills, commands, MCP servers, and hooks.

Project plugins live in `.devinorium/plugins` inside a project. They can provide skills and commands only. Opening a repository can add prompt context, but it cannot silently add hooks or tool servers.

## Plugin metadata

`plugin.json` can be in `.claude-plugin/` or at the plugin root:

```json
{
  "name": "my-plugin",
  "version": "1.0.0",
  "description": "What it does",
  "author": "someone"
}
```

Without a manifest, the directory name is used.

## Skills and slash commands

Skills live in `skills/<name>/SKILL.md`. Commands live in `commands/<name>.md` and can use `$ARGUMENTS` in the command body.

Project skills take precedence over plugin and user skills with the same name. Provider-specific command support still applies: some providers handle slash commands themselves, while others receive the expanded text.

## MCP servers

A plugin can declare tool servers in `.mcp.json`:

```json
{
  "mcpServers": {
    "tools": {
      "command": "npx",
      "args": ["-y", "tools-mcp"]
    }
  }
}
```

Enabled user plugins merge these servers into owner runs. A server configured directly in **Settings → MCP servers** wins when the names match.

## Hooks

Hooks are shell commands that run at agent lifecycle events. Configure them in `hooks/hooks.json`:

```json
{
  "hooks": {
    "UserPromptSubmit": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "./check.sh",
            "timeout": 10
          }
        ]
      }
    ]
  }
}
```

Supported events:

- `UserPromptSubmit`: before the prompt reaches the provider
- `SessionStart`: before the first turn of a thread
- `Stop`: after the provider finishes

Hooks run in the thread working directory. `timeout` is in seconds. Hook input is a JSON object on stdin with `hook_event_name` and `cwd`; prompt hooks also receive `prompt`, `session_id`, and `thread_id`. Useful environment variables include `DEVINORIUM_PLUGIN_ROOT`, `DEVINORIUM_PROJECT_DIR`, `DEVINORIUM_PLUGIN_NAME`, and `DEVINORIUM_HOOK_EVENT`. The Claude-compatible `CLAUDE_PLUGIN_ROOT` and `CLAUDE_PROJECT_DIR` names are also set.

Hook behavior:

- Exit code `2` blocks the event. stderr is shown as the reason.
- JSON with `{"decision": "block", "reason": "..."}` also blocks.
- For prompt and session-start hooks, JSON with `additionalContext`, or plain stdout, adds context to the prompt.
- `Stop` runs after completion and cannot block.
- Other failures are logged and skipped.

Hooks belong to user plugins only. On a paired worker machine, the worker's plugins run for work executing there.

## Security

Treat a plugin like software installation. Hooks and stdio MCP servers run with the server user's permissions. Do not install a plugin just because it is convenient, and review updates before pulling them.
