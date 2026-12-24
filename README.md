# Devinorium

A self-hosted web UI for AI coding agents.

- Backend: Rust
- Frontend: Flutter web

<p align="center">
  <img src="docs/images/running.png" width="100%" alt="Devinorium running" />
</p>

<p align="center">
  <img src="docs/images/mobile-3.png" width="30%" alt="Devinorium sidebar on mobile" />
  <img src="docs/images/mobile-2.png" width="30%" alt="Devinorium thread view on mobile" />
  <img src="docs/images/mobile-1.png" width="30%" alt="Devinorium code editor on mobile" />
</p>

## What it is

Devinorium lets you use coding agents from a browser. The Rust backend handles authentication, sessions, files, and provider calls; the provider layer is pluggable, so new backends can be added without touching the rest of the app.

## Supported providers

- [Devin CLI](https://devin.ai)
- [OpenCode](https://opencode.ai)
- [Codex CLI](https://github.com/openai/codex)
- [Grok Code](https://grok.com)
- [Gemini CLI](https://github.com/google-gemini/gemini-cli)

## Quick start

Linux and macOS:

```sh
curl -fsSL https://gitlab.com/HttpAnimations/devinorium/-/releases/permalink/latest/downloads/install.sh | sh
```

Windows PowerShell:

```powershell
irm https://gitlab.com/HttpAnimations/devinorium/-/releases/permalink/latest/downloads/install.ps1 | iex
```

The installer downloads the current stable server, verifies its checksum, installs it for the current user, and starts it. Open `http://localhost:7878` and finish the short setup wizard.

Install and authenticate the CLI for each agent provider you want to use on the server. For the Devin provider, authenticate with `devin login`; for OpenCode, authenticate with `opencode auth login`; for Codex, authenticate with `codex login`; for Grok Code, authenticate with `grok login`; for Gemini CLI, run `gemini` once to sign in with Google or set `GEMINI_API_KEY`.

For a throwaway development instance that skips login entirely, run the backend with `--dev` or `--local`.

## Configuration

Server settings live in the app under Settings → Servers. They are stored in `config.toml` in the server data directory, not in `.env` files. The session key is generated automatically on first run.

The default data directory is:

- Linux: `~/.local/share/devinorium`
- macOS: `~/Library/Application Support/devinorium`
- Windows: `%APPDATA%\devinorium` or `%LOCALAPPDATA%\devinorium`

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

Federation lets one hub run agents on many machines: satellites print a
pairing code on startup and the hub owner pairs by URL and code under
Settings → Servers → Nodes. See [docs/federation.md](docs/federation.md).

Tailscale serve is configured from the UI: Settings → Servers → Tailscale
(owner only). See `docs/deployment.md` Option D.

Database migrations run automatically on startup.

## Desktop apps (Linux, macOS, Windows)

Desktop builds bundle the `devinorium` server binary inside the app package
(`server/` next to the app executable). On launch the app spawns it on a
random loopback port with a fresh `DEVINORIUM_LOCAL_TOKEN`, so no login is
needed and other user accounts on the machine cannot use the API. The server
exits automatically when the app closes.

Remote servers still work: use "Add server" in Settings → Servers to connect
to a Devinorium instance running on another machine, and switch between it
and the bundled "This device" server from the sidebar. Tailscale remote
access is unavailable on the bundled server (it binds to loopback only), so
the Tailscale card in Settings → Servers is greyed out there.

Windows releases ship both an Inno Setup installer
(`devinorium-windows-*-setup.exe`) and a portable zip. The installer defaults
to a per-user install (no admin needed) and can also install for all users.

For development, the bundled server is only found inside packaged builds. To
run it under `flutter run`, point the app at a binary you built yourself:

```bash
cargo build --release
flutter run --dart-define=DEVINORIUM_SERVER_BINARY="$PWD/target/release/devinorium"
```

## Notifications

Notifications cover every thread, not just the open one: run completion,
failure, stops, permission prompts, and agent questions all surface through
the global run-events stream. Enable them under Settings → Personalization.

- **Foreground/backgrounded app**: local notifications via the OS
  (`flutter_local_notifications` on Android and iOS, `notify-send` /
  `osascript` / PowerShell on desktop, the Notifications API on web). On
  Android 13+ the app requests `POST_NOTIFICATIONS` at runtime.

Set a real push contact URI in Settings → Servers for reliable delivery.

## Agent web browsing

Agents can drive a headless Chromium on the machine that runs them, hub or
satellite: navigate URLs, click, type, scroll, screenshot and read a text
snapshot of the page. It is implemented as a builtin MCP server
(`devinorium browser-mcp`, injected into the run's MCP list), so no client
needs to be connected. Requires a Chrome/Chromium binary on the agent host;
set the browser binary path in Settings → Servers when it is not one of the usual names on PATH.

## Plugins

Plugins are installable bundles, compatible with the Claude Code plugin
layout, that add skills, slash commands, MCP servers, and lifecycle
hooks. The owner installs them from a git URL or a local directory under
Settings → Plugins; projects can also ship prompt-only plugins under
`.devinorium/plugins`. See [docs/plugins.md](docs/plugins.md).

## Testing

```bash
cargo fmt -- --check
cargo clippy --all-targets -- -D warnings
cargo test
```

## Deployment

Devinorium serves HTTP only. For remote or public access, put it behind a reverse proxy or tunnel that terminates TLS. See [docs/deployment.md](docs/deployment.md) for detailed examples.

## License

AGPL-3.0-only. See [LICENSE](LICENSE).
