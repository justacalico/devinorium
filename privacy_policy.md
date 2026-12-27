# Privacy Policy for Devinorium

**Effective date:** 2026-12-27

## Overview

Devinorium is self-hosted. You run it on your own computer or server, and your data is stored by that installation. The Devinorium project does not operate a central service and does not receive your projects, prompts, or credentials.

If you use an installation operated by someone else, that operator controls the server and is responsible for its privacy practices.

## Data stored by your installation

Depending on the features you use, a Devinorium server and the machines it uses can store:

- Account information, including usernames, password hashes, two-factor secrets, roles, and sessions.
- Provider configuration, including commands, launch arguments, environment variables, and custom models.
- Sign-in credentials created by provider tools on the machine running those tools.
- Git host connection and account information for GitLab or GitHub. Git host sign-in tokens are stored by the `glab` or `gh` tool on the machine, not by Devinorium.
- Projects, prompts, messages, attachments, uploaded files, thread history, terminal output, and changes made by agents.
- Machine pairing and remote-control configuration for worker machines, SSH machines, and VNC machines.
- MCP server, plugin, browser, notification, speech, and server settings.
- Server logs and audit records.

## Data sent to other services

Devinorium does not sell or collect your data. Data leaves your installation only when you use a feature that needs an outside service:

- Prompts, project context, files, attachments, and tool results can be sent to the agent provider you selected.
- Repository, issue, merge request, and pipeline data is exchanged with the Git host you connected.
- Work assigned to a paired machine runs on that machine, so the machine processes the project files, prompts, terminal output, browser activity, and provider interactions for that work.
- MCP servers and plugins receive the data and access you configure for them.
- Browser push notifications use the browser or operating system's push service to reach your device.
- Speech audio is sent from the client to your Devinorium server for transcription. Transcription runs on that server. Downloading a speech model contacts the model host.
- Update checks contact the release host to learn whether a newer release exists.

The operator of the installation is responsible for any additional services connected to it.

## Agent and machine access

Agents can read and write files, run commands, use terminals, control browsers, and use configured remote machines. Only give Devinorium, plugins, MCP servers, providers, and paired machines the level of access you are comfortable with.

Machine pairing credentials and remote-control credentials allow powerful access. Keep the server, its database, and its configuration private.

## Retention and deletion

There is no central Devinorium database. Data remains on the installation until the operator deletes it. You can remove projects, threads, uploaded files, accounts, paired machines, credentials, or the entire server data directory. Backups operated by the server owner may retain deleted data for longer.

## Security

The person running the server is responsible for access control, HTTPS, system updates, backups, and account security. Use strong passwords and enable two-factor authentication where available.

## Changes to this policy

This policy may change as the project changes. The current version is available in the Devinorium repository.

## Contact

Open an issue in the repository for general privacy questions:

<https://gitlab.com/HttpAnimations/devinorium>

Do not include sensitive information or security vulnerability details in a public issue.
