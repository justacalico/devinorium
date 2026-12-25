# Security

## Reporting a vulnerability

Do not open a public issue for security reports. Email the maintainers
privately or use the repository's private vulnerability reporting if it is
enabled on the hosting platform.

Include:

- A description of the issue and its impact.
- Steps to reproduce or a proof of concept.
- Affected versions, if known.

## Deployment notes

Devinorium runs AI agents that can read and write files on the host. Treat
the server as privileged:

- Put it behind TLS and a strong password in production.
- Keep `config.toml` private. It contains the session signing key generated
  on first run.
- Treat hub node tokens as full-access credentials for their satellites.
  They are stored in the hub database; satellite state files store only
  token hashes, but those files also contain the machine identity private
  key and must remain owner-only.
- Do not expose the plain `--dev` mode on a network interface; it disables
  authentication.

See `docs/deployment.md` and `docs/federation.md` for the full hardening
guidance.
