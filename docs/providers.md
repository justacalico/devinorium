# Agent providers

Devinorium supports Devin CLI, OpenCode, Codex, Grok Code, Gemini CLI, Antigravity CLI, and custom agents that speak the Agent Client Protocol (ACP).

## Add an agent without changing code

Most agents should be configured as provider instances instead of added to the source tree.

Go to **Settings → Providers** and create an instance with:

- the executable path or command name
- any launch arguments
- environment variables the agent needs
- custom model entries when live model discovery is unavailable

Use the **Custom ACP** driver for a local agent that speaks ACP. Built-in drivers already know the launch arguments for the supported CLIs.

Provider instances are server-wide. Each thread records the instance it started with so changing the default provider does not rewrite existing conversations.

## Add a built-in driver

Only add a built-in driver when the agent needs first-class behavior that a custom instance cannot express.

Start with `src/providers/mod.rs`. Its module documentation is the authoritative integration guide. In practice:

1. If the agent speaks ACP, add or adjust an `AgentKind` in `src/providers/acp/spec.rs` for launch arguments, modes, model handling, and version detection.
2. If it does not speak ACP, implement the `Provider` trait in a focused module. `src/providers/codex/` is the current example.
3. Register driver metadata in `src/providers/drivers.rs`.
4. Teach `build_launch_provider` in `src/providers/mod.rs` how to construct it.
5. Add the database migration or registry entries a built-in instance needs.
6. Add tests for launch arguments, model parsing, permission behavior, and any protocol mapping you add.

Do not copy a large provider implementation for a small difference. ACP agents share most behavior through `src/providers/acp/`; put only genuine differences behind the agent-specific abstraction.

## Runtime behavior

Users choose a provider instance when starting a thread. Settings reports missing or broken provider commands so they can be fixed before work starts.

Model discovery depends on the provider. Some providers report models live, some use a static catalog, and custom instances can supply model entries manually.

## Authentication

Devinorium does not centralize provider sign-in. Sign in with the provider CLI on the machine that executes the agent. For paired worker machines, authenticate on the worker, not only on the main server.
