# Devinorium

Run coding agents, review their changes, and ship the result from one self-hosted app.

<p align="center">
  <img src="flutter/test/goldens/agents-conversation/dark-en.png" width="100%" alt="Devinorium agent conversation" />
</p>

## What you can do

- Run several agent threads across multiple projects.
- Use Devin CLI, OpenCode, Codex, Grok Code, Gemini CLI, Antigravity CLI, or a custom ACP-compatible agent.
- Choose the provider, model, reasoning effort, and permission behavior for each thread.
- Answer agent questions, approve requests, stop runs, and pick up finished work.
- Edit files, inspect diffs, manage branches, and commit without leaving the app.
- Review GitLab merge requests, GitHub pull requests, issues, and pipelines, then hand follow-up work back to an agent.
- Keep terminals and agent-controlled browser sessions next to the conversation.
- Run projects on paired machines while keeping accounts and history on your main server.
- Give agents controlled access to registered SSH or VNC machines when a task needs them.
- Use the same server from desktop, mobile, and browser clients.
- Add plugins, MCP servers, voice input, notifications, and delegated background work when you need them.

<p>
  <img src="flutter/test/goldens/editor-file/dark-en.png" width="49%" alt="Editor with agent panel" />
  <img src="flutter/test/goldens/agents-git-panel/dark-en.png" width="49%" alt="Git panel" />
</p>

<p>
  <img src="flutter/test/goldens/agents-terminal-grid/dark-en.png" width="66%" alt="Terminal grid" />
  <img src="flutter/test/goldens/agents-narrow-sidebar/dark-en.png" width="24%" alt="Mobile layout" />
</p>

## Install

Linux and macOS server:

```sh
curl -fsSL https://gitlab.com/HttpAnimations/devinorium/-/releases/permalink/latest/downloads/install.sh | sh
```

Windows PowerShell server:

```powershell
irm https://gitlab.com/HttpAnimations/devinorium/-/releases/permalink/latest/downloads/install.ps1 | iex
```

The installer downloads the current stable server, verifies it, installs it for the current user, and starts it on all network interfaces so machine pairing and port forwarding work. Open `http://localhost:7878` and finish the setup wizard. Prebuilt servers cover Linux x86_64/arm64, macOS arm64, and Windows x86_64/arm64. Other systems need a source build. The server serves plain HTTP, so use HTTPS when exposing it beyond a trusted network.

Desktop and mobile apps are available from [Releases](https://gitlab.com/HttpAnimations/devinorium/-/releases). Desktop builds include a local server and can also connect to another Devinorium server.

Linux desktop x86_64 and arm64 builds are also published as signed Flatpaks. Add the repository and install the app:

```sh
flatpak remote-add --user --if-not-exists devinorium https://devinorium-5e99e4.gitlab.io/flatpak/devinorium.flatpakrepo
flatpak install --user devinorium gitlab.openlyst.devinorium
flatpak run gitlab.openlyst.devinorium
```

The repository is GPG signed with fingerprint `EDFE06EBDDA5973008E01CC69D23170822EDF465`. Signed single-file `.flatpak` installers, the public key, and checksums are attached to each release. The Flatpak uses host filesystem access so projects can be opened, but agent provider CLIs still run inside the Flatpak environment; use a paired machine or a normal server installation when a provider is not available there.

Docker is available for container deployments:

```sh
git clone https://gitlab.com/HttpAnimations/devinorium.git
cd devinorium
docker compose up -d --build
```

## Sign in to an agent provider

Install and authenticate the provider on the machine that will run the agent. If a project runs on a paired machine, authenticate the provider there.

| Provider | Sign-in command |
|---|---|
| Devin CLI | `devin auth login` |
| OpenCode | `opencode auth login` |
| Codex | `codex login` |
| Grok Code | `grok login` |
| Gemini CLI | Run `gemini` once, or set `GEMINI_API_KEY` |
| Antigravity CLI | `agy login` |

Then add a project in Devinorium and start a thread. Additional provider instances, including custom ACP-compatible agents, can be configured under **Settings → Providers**.

## Connect GitLab or GitHub

Install `glab` or `gh` on the server and sign in with `glab auth login` or `gh auth login`. Then connect the host under **Settings → Git**. Devinorium uses the CLI's existing sign-in instead of asking for a token in the browser.

## Use other machines

Devinorium can run projects on other computers without moving your repositories or accounts.

On the computer that should run agents, open its desktop app or its own Devinorium server page. Go to **Settings → Servers → This computer** and choose **Let this computer run agents**. When the app is connected to your main server, it can pair the computer automatically. Otherwise open **Settings → Servers → Machines → Pair machine** on the main server, then select the computer, scan its QR code, or enter its address and pairing code.

For machines you only reach over SSH, use **Set up with SSH** in the pairing dialog. See [docs/federation.md](docs/federation.md) for the full setup and manual options.

Paired machines are different from controlled machines. Add SSH or VNC machines under **Settings → Servers → Controlled machines** when an agent should sometimes operate them, then reference one with `@` in a message.

## Server settings

Most server settings live under **Settings → Servers** and are stored in `config.toml` in the server data directory. Host and port changes apply after restart.

Useful command line flags:

| Flag | Purpose |
|---|---|
| `--data-dir <path>` | Choose the database and configuration directory |
| `--host <addr>` | Override the listen address |
| `--port <port>` | Override the listen port |

## Notifications, browsing, and voice input

Notifications are available under **Settings → Personalization**. For background push notifications, set a contact URI you control in **Settings → Servers**.

The browser panel opens on the right side of a thread and uses the native webview on the client device. People control the pages. Agents can open or close tabs, but cannot read page content.

Voice input uses a speech model on the server. Download or select a model under **Settings → Speech**.

Isolated workspaces are off until you turn them on under **Settings → Personalization**. New threads can then run in a private Linux container. See [docs/isolated-workspaces.md](docs/isolated-workspaces.md).

## Plugins and MCP

Plugins add skills, slash commands, MCP servers, and lifecycle hooks. Install them under **Settings → Plugins** from a git URL or local directory. Project repositories can also ship prompt-only plugins in `.devinorium/plugins`.

Individual MCP servers and `.mcpb` bundles are managed under **Settings → MCP servers**. See [docs/plugins.md](docs/plugins.md) for the plugin format.

Only install plugins and tool servers you trust. They can run code on the server.

## Production use

Devinorium serves plain HTTP. Keep port `7878` private and put HTTPS in front of it with nginx, Cloudflare Tunnel, or Tailscale. Do not expose the plain HTTP port directly to the internet.

See [docs/deployment.md](docs/deployment.md) for reverse proxy examples, Docker, systemd, backups, and updates.

## Build from source

Source builds need Rust, CMake, and Flutter:

```sh
git clone https://gitlab.com/HttpAnimations/devinorium.git
cd devinorium
./scripts/build-flutter.sh
cargo build --release
./target/release/devinorium
```

For a throwaway development instance without login, run the backend with `--dev --local`.

## Documentation

- [Deployment](docs/deployment.md)
- [Isolated workspaces](docs/isolated-workspaces.md)
- [Running agents on other machines](docs/federation.md)
- [Plugins](docs/plugins.md)
- [Adding an agent provider](docs/providers.md)
- [Contributing](CONTRIBUTING.md)
- [Security policy](SECURITY.md)

## License

AGPL-3.0-only. See [LICENSE](LICENSE).
