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

### Run the server with Docker

```bash
git clone https://gitlab.com/HttpAnimations/devinorium.git
cd devinorium
cp .env.example .env
```

Edit `.env` and set at least:

- `DEVINORIUM_SESSION_KEY` — generate one with `openssl rand -base64 48`
- `DEVINORIUM_BOOTSTRAP_PASSWORD` — the password for the first owner account

Then start it:

```bash
docker compose up -d --build
```

Open `http://127.0.0.1:7878` and sign in with the bootstrap account.

### Run without Docker

Install Rust, CMake, a C++ compiler, Flutter, `git`, and the CLI for each agent provider you want to use. Then:

```bash
git clone https://gitlab.com/HttpAnimations/devinorium.git
cd devinorium
cp .env.example .env
# Edit .env before continuing.

./scripts/build-flutter.sh
cargo build --release
./target/release/devinorium
```

The full configuration reference is in [`.env.example`](.env.example).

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

## Run agents on other machines

A normal Devinorium server can use additional machines as execution nodes. Start the same binary in satellite mode on the remote machine:

```bash
DEVINORIUM_SATELLITE=1 ./devinorium
```

It prints a pairing code. On the main server, open **Settings → Servers → Nodes**, enter the satellite address and code, and pair it. New projects can then run on that machine while accounts, history, and the interface stay on the main server.

See [docs/federation.md](docs/federation.md) for the complete setup.

## Desktop and mobile apps

Desktop and mobile builds are available from [Releases](https://gitlab.com/HttpAnimations/devinorium/-/releases). Desktop builds include a local server, so they can be used without exposing a port. Every client can also connect to a remote Devinorium server from **Settings → Servers**.

## Run it in production

Devinorium serves plain HTTP. Keep port `7878` private and put HTTPS in front of it with nginx, Cloudflare Tunnel, or Tailscale. Do not expose the port directly to the internet.

For a persistent Linux deployment, use the systemd service and hardening example in [docs/deployment.md](docs/deployment.md#6-run-as-a-systemd-service). The deployment guide also covers reverse proxies, tunnels, backups, updates, and Docker.

## More documentation

- [Deployment and production setup](docs/deployment.md)
- [Running agents on remote machines](docs/federation.md)
- [Plugins](docs/plugins.md)
- [Adding an agent provider](docs/providers.md)
- [Contributing](CONTRIBUTING.md)
- [Security policy](SECURITY.md)

## License

AGPL-3.0-only. See [LICENSE](LICENSE).
