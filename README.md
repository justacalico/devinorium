# Devinorium

Run coding agents, review their changes, and ship the result from one self-hosted app.

<p align="center">
  <img src="flutter/test/goldens/agents-conversation/dark-en.png" width="100%" alt="Devinorium agent conversation" />
</p>

## What you can do

- Run several agent threads across multiple projects.
- Use Devin, OpenCode, Codex, Grok, or Gemini from the same interface.
- Choose the provider, model, reasoning effort, and permission behavior for each thread.
- Answer agent questions, approve permission requests, stop runs, and pick up finished work.
- Edit files, inspect diffs, manage branches, and commit without leaving the app.
- Keep terminals and agent-controlled browser sessions next to the conversation.
- Review GitLab merge requests, GitHub pull requests, and issues, then hand follow-up work back to an agent.
- Receive notifications when a run finishes, fails, stops, or needs input.
- Install plugins for extra skills, slash commands, MCP tools, and lifecycle hooks.
- Connect phones, tablets, desktops, and browsers to the same server.
- Pair additional machines as execution nodes and choose where each project runs.

<p>
  <img src="flutter/test/goldens/editor-file/dark-en.png" width="49%" alt="Editor with agent panel" />
  <img src="flutter/test/goldens/agents-git-panel/dark-en.png" width="49%" alt="Git panel" />
</p>

<p>
  <img src="flutter/test/goldens/agents-terminal-grid/dark-en.png" width="66%" alt="Terminal grid" />
  <img src="flutter/test/goldens/agents-narrow-sidebar/dark-en.png" width="24%" alt="Mobile layout" />
</p>

## Get started

Linux and macOS:

```sh
curl -fsSL https://gitlab.com/HttpAnimations/devinorium/-/releases/permalink/latest/downloads/install.sh | sh
```

Windows PowerShell:

```powershell
irm https://gitlab.com/HttpAnimations/devinorium/-/releases/permalink/latest/downloads/install.ps1 | iex
```

The installer downloads the current stable server, verifies its checksum, installs it for the current user, and starts it. On Linux and macOS, the standalone server command is `devinorium-server`, keeping it separate from the desktop client launcher. Open `http://localhost:7878` and finish the setup wizard.

Docker remains available for container deployments:

```bash
git clone https://gitlab.com/HttpAnimations/devinorium.git
cd devinorium
docker compose up -d --build
```

### Build from source

Most installs do not need Rust, CMake, or Flutter. Source builds are for development and packaging:

```bash
git clone https://gitlab.com/HttpAnimations/devinorium.git
cd devinorium
./scripts/build-flutter.sh
cargo build --release
./target/release/devinorium
```

For a throwaway development instance that skips login entirely, run the backend with `--dev` or `--local`.

## Use an agent provider

Install and authenticate the provider CLI on the machine that will execute the work. If agents run on your main server, authenticate there. If they run on a paired machine, authenticate on that machine instead.

| Provider | Sign-in command |
|---|---|
| Devin | `devin login` |
| OpenCode | `opencode auth login` |
| Codex | `codex login` |
| Grok Code | `grok login` |
| Gemini CLI | Run `gemini` once, or set `GEMINI_API_KEY` |

After that, add a project in Devinorium and start a thread.

## Configure the server

Server settings live in the app under Settings → Servers. They are stored in `config.toml` in the server data directory, not in `.env` files. The session key is generated automatically on first run.

The default data directory is:

- Linux: `~/.local/share/devinorium-server`
- macOS: `~/Library/Application Support/devinorium-server`
- Windows: `%APPDATA%\devinorium-server` or `%LOCALAPPDATA%\devinorium-server`

When an existing server configuration is found in the old `devinorium` directory, the server configuration and database are copied to `devinorium-server` during install or first startup. The original directory is left in place for the desktop client's bundled server.

Configurable settings include the listen address and port, default model, secure cookies, reverse proxy trust, request size limit, allowed browser origin, Web Push contact, and browser binary path. Host and port changes apply after the server restarts.

These command line flags are available for service managers and containers:

| Flag | Purpose |
|---|---|
| `--data-dir <path>` | Choose the database and configuration directory |
| `--host <addr>` | Override the configured listen address |
| `--port <port>` | Override the configured listen port |
| `--satellite` | Run as a stateless execution node |
| `--node-name <name>` | Display name a satellite advertises to the hub |

When an existing installation first starts this version, values from the old `.env` or legacy environment are imported once. The old SQLite database is copied into the new data directory when needed, and browser settings move into the database. After that the legacy files and variables are ignored. The owner is shown a short setup review so imported settings can be checked before setup is finished.

## Run agents on other machines

A normal Devinorium server can use additional machines as execution nodes. Start the same binary in satellite mode on the remote machine:

```bash
devinorium --satellite
```

It prints a 6 digit pairing code. On the main server, open **Settings → Servers → Machines**, press **Pair machine**, select the discovered machine, and enter the code. Manual address entry remains available for machines outside the local network. New projects can then run on that machine while accounts, history, and the interface stay on the main server.

See [docs/federation.md](docs/federation.md) for the complete setup.

## Desktop and mobile apps

Desktop and mobile builds are available from [Releases](https://gitlab.com/HttpAnimations/devinorium/-/releases). Desktop builds include a local server, so they can be used without exposing a port. Every client can also connect to a remote Devinorium server from **Settings → Servers**.

Remote servers still work: use "Add server" in Settings → Servers to connect to a Devinorium instance running on another machine, and switch between it and the bundled "This device" server from the sidebar.

For development, the bundled server is only found inside packaged builds. To run it under `flutter run`, point the app at a binary you built yourself:

```bash
cargo build --release
flutter run --dart-define=DEVINORIUM_SERVER_BINARY="$PWD/target/release/devinorium"
```

## Notifications

Notifications cover every thread, not just the open one: run completion, failure, stops, permission prompts, and agent questions all surface through the global run-events stream. Enable them under Settings → Personalization.

Set a real push contact URI in Settings → Servers for reliable delivery.

## Agent web browsing

Agents can drive a headless Chromium on the machine that runs them, hub or satellite: navigate URLs, click, type, scroll, screenshot and read a text snapshot of the page. It is implemented as a builtin MCP server (`devinorium browser-mcp`, injected into the run's MCP list), so no client needs to be connected. The browser panel mirrors it live with tabs, page titles, favicons, navigation controls, and interactive input. Requires a Chrome/Chromium binary on the agent host; set the browser binary path in Settings → Servers when it is not one of the usual names on PATH.

## Plugins

Plugins are installable bundles, compatible with the Claude Code plugin layout, that add skills, slash commands, MCP servers, and lifecycle hooks. The owner installs them from a git URL or a local directory under Settings → Plugins; projects can also ship prompt-only plugins under `.devinorium/plugins`. See [docs/plugins.md](docs/plugins.md).

## Run it in production

Devinorium serves plain HTTP. Keep port `7878` private and put HTTPS in front of it with nginx, Cloudflare Tunnel, or Tailscale. Do not expose the port directly to the internet.

For a persistent Linux deployment, use the systemd service and hardening example in [docs/deployment.md](docs/deployment.md#6-run-as-a-systemd-service). The deployment guide also covers reverse proxies, tunnels, backups, updates, and Docker.

## Testing

```bash
cargo fmt -- --check
cargo clippy --all-targets -- -D warnings
cargo test
```

## More documentation

- [Deployment and production setup](docs/deployment.md)
- [Running agents on remote machines](docs/federation.md)
- [Plugins](docs/plugins.md)
- [Adding an agent provider](docs/providers.md)
- [Contributing](CONTRIBUTING.md)
- [Security policy](SECURITY.md)

## License

AGPL-3.0-only. See [LICENSE](LICENSE).
