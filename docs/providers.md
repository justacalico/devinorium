# Adding a new AI provider

Devinorium talks to agent backends through a single trait defined in
`src/providers/mod.rs`:

```rust
#[async_trait]
pub trait Provider: Send + Sync {
    fn id(&self) -> &str;
    fn name(&self) -> &str;
    async fn list_models(&self) -> anyhow::Result<Vec<ModelInfo>>;
    async fn start(&self, req: StartRequest) -> anyhow::Result<StartResponse>;
    async fn send(&self, req: SendRequest) -> anyhow::Result<SendResponse>;
    async fn health_check(&self) -> anyhow::Result<()>;
    // Optional: report installed/latest versions for the Settings card.
    // The default implementation reports nothing.
    async fn version_info(&self) -> ProviderVersion { ProviderVersion::default() }
}
```

## Adding a provider is exactly two changes

### 1. Create one new file

`src/providers/my_provider.rs`:

```rust
use async_trait::async_trait;
use super::*;

pub struct MyProvider;

#[async_trait]
impl Provider for MyProvider {
    fn id(&self) -> &str { "my-provider" }
    fn name(&self) -> &str { "My Provider" }
    async fn list_models(&self) -> anyhow::Result<Vec<ModelInfo>> { /* ... */ }
    async fn start(&self, req: StartRequest) -> anyhow::Result<StartResponse> { /* ... */ }
    async fn send(&self, req: SendRequest) -> anyhow::Result<SendResponse> { /* ... */ }
    async fn health_check(&self) -> anyhow::Result<()> { /* ... */ }
}
```

### 2. Edit one line in the registry

In `src/providers/mod.rs`:

- Add `pub mod my_provider;` at the top.
- Return it early in `build_provider` (ACP-speaking providers instead add one
  `AgentKind` arm to the match):

```rust
pub fn build_provider(cfg: ProviderConfig) -> anyhow::Result<Box<dyn Provider>> {
    if cfg.id == "my-provider" {
        return Ok(Box::new(my_provider::MyProvider));   // <- two lines
    }
    let kind = match cfg.id.as_str() {
        "devin-cli" => acp::AgentKind::Devin,
        "opencode" => acp::AgentKind::Opencode,
        "grok" => acp::AgentKind::Grok,
        "gemini" => acp::AgentKind::Gemini,
        "cursor" => acp::AgentKind::Cursor,
        other => anyhow::bail!("unknown provider: {other}"),
    };
    Ok(Box::new(acp::AcpProvider::new(kind, cfg.command, cfg.default_model)))
}
```

- Append a `ProviderInfo { id: "my-provider", name: "My Provider" }` entry to `available_providers()`.

That is the entire surface area of the change. No other file in the project
needs to be touched — the rest of Devinorium only depends on the `Provider`
trait.

The Devin CLI and OpenCode providers both speak ACP (`<bin> acp`) and share the
implementation in `src/providers/acp/`. Grok Code speaks the same protocol over
`grok agent stdio`; the per-agent argv lives in `AgentKind::acp_args`, and its
model catalog is read from the `initialize` response's
`_meta.modelState.availableModels` (including the `reasoning_effort` session
config option it advertises). The Gemini CLI speaks ACP over
`gemini --experimental-acp`: its session modes are its approval modes
(`default`/`autoEdit`/`yolo`/`plan`), so the thread's permission mode maps
onto `session/set_mode` (with the plan interaction mode selecting `plan`),
and because it advertises no `model` session config option the requested
model goes on the command line as `--model <id>`; its model list comes from
the static catalog in `acp/models.rs`. The Cursor CLI speaks ACP over
`agent acp` (the `cursor-agent` binary is the same program). Sign in with
`agent login` before starting a thread — Cursor keeps that login on the
machine and does not open a browser from a thread. Its session modes are
`agent` / `plan` / `ask` (composer code/plan/ask), the model catalog comes
from `agent --list-models`, and `agent about` reports the installed and
latest CLI versions. Codex CLI has no `acp` subcommand, so
`src/providers/codex/` drives `codex app-server --stdio` — the JSON-RPC
transport built into the Codex CLI — for threads, turns, streaming items,
approvals, and `model/list`.

## Selecting a provider at runtime

Users can pick their default provider from **Settings**, and each thread can
pick its own provider from the composer dropdown. The list is exposed through
the `GET /api/providers` endpoint, the user's default is stored on the user
record, and a thread's provider is stored in `threads.provider_id`. Once a
thread has started a provider session the provider is locked, because the
stored session id only means something to the provider that created it.

At startup the backend probes each registered provider's default command with
`<command> --version` and caches the result briefly. `GET /api/providers`
reports it per entry as `installed`, `version`, `status` (`"ready"` or
`"error"`), and `message`, evaluated against the command the requesting user
configured for that provider. The frontend lists every provider but greys out
and disables the ones whose binary is missing. Saving a provider command or
running the health check invalidates the cached probe so a fixed command is
picked up on the next fetch.

`GET /api/models?provider=<id>` returns the model catalog for a specific
provider. When the provider is omitted the user's default provider is used.

Each user also sets the provider **command** (e.g. `devin` or `opencode`) in
Settings. `users.provider_command` holds the command for the default provider
and `users.provider_commands` is a JSON map of per-provider overrides; the
effective command is resolved by `UserRow::command_for_provider`, falling back
to `providers::default_command` when no override exists. The **Test** button
calls `POST /api/providers/health`, which opens the ACP connection and sends
`InitializeRequest`, then immediately closes. It does not create a session or
run a prompt.

The Settings card also shows the provider's installed and latest versions via
`GET /api/providers/version`, which calls the optional `Provider::version_info`
(default: reports nothing). `devin-cli` implements it by running
`<command> --version` for the installed version and reading the published
release manifest for the latest.
