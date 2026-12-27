# Security

## Reporting a vulnerability

Do not open a public issue for security reports. Open a confidential issue in the repository or use private vulnerability reporting when it is available.

Include:

- A description of the issue and its impact.
- Steps to reproduce or a proof of concept.
- Affected versions, if known.

## Running Devinorium safely

Devinorium runs agents that can read files, edit files, use terminals, and access configured services. Treat the server as privileged:

- Put it behind HTTPS in production.
- Use strong passwords and enable two-factor authentication.
- Keep `config.toml`, the database, machine pairing state, and provider credentials private.
- Pair only machines you control, and remove machines you no longer use.
- Remember that additional users share managed project directories.
- Install only plugins, MCP servers, and tool bundles you trust.
- Never expose `--dev` mode on a network. It disables authentication.

See `docs/deployment.md` and `docs/federation.md` for deployment and machine-sharing guidance.
