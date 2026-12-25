# Federation: one hub, many execution machines

Federation lets a normal Devinorium server (the *hub*) run agents on any
number of remote machines (*satellites*). A satellite is the same binary
started in satellite mode: stateless, no database, no accounts, no UI. It
exists only to execute agents and machine-local services (files, git,
terminals, clones) for the hubs that paired with it.

## Concepts

- **Hub**: your normal Devinorium instance with its database, accounts,
  projects, and UI. It pairs with satellites and routes work to them.
- **Satellite**: a Devinorium binary started with `--satellite`.
  It keeps a node identity and issued tokens in a single state file under
  the satellite user's home directory; losing the file only means
  re-pairing. Everything else is in-memory.
- **Node**: a paired satellite as the hub sees it: id, name, base URL,
  version, and an online flag from a live probe.
- **Pairing**: a one-time exchange. The satellite prints pairing codes on
  startup; the hub owner selects the discovered machine and enters the
  short code. The hub receives a per-node bearer token it stores and uses
  for every later call.

## Setup

### Satellite

On each machine that should run agents:

```sh
devinorium --satellite --host 0.0.0.0 --port 7878 --node-name workstation
```

`--node-name` is optional and defaults to the hostname. Satellite mode
listens on `0.0.0.0:7878` by default.

On startup the satellite prints:

```
Devinorium satellite (workstation) listening on 0.0.0.0:7878

  Pairing code: 123456 (valid for 10 minutes)
  Fallback pairing code: ABCD-EFGH-IJKL

  In your main instance go to Settings -> Servers -> Machines
  and pair this computer.
```

The codes pair exactly one hub. While the machine remains unpaired they
expire after ten minutes and the satellite prints replacements, so pairing
does not depend on a restart. The six digit code is the normal user-facing
code and has a small global wrong-attempt budget. The longer fallback code
remains available when a higher-entropy manual exchange is preferred.

Satellites answer signed active discovery probes on UDP port 47878. A hub
scanning the local network can therefore show nearby machines without the
owner typing an IP address or port. Discovery is only a hint: pairing still
requires the printed code, and answers are signed with the satellite's
persistent machine identity key.

The hub must be able to reach the satellite's HTTP address; nothing dials
outbound from the satellite, so it can sit anywhere the hub can connect to
(LAN, Tailnet, a tunnel). If a paired machine changes LAN address, the hub
can readdress it after a discovery answer proves possession of the same
machine identity key.

### Hub

On the hub, go to Settings -> Servers -> Machines, press "Pair machine",
select the discovered machine, and enter the six digit code it printed.
Manual URL entry remains available as an advanced fallback for machines the
hub cannot discover. The hub verifies the address is a satellite, exchanges
the code for a node token, verifies the machine identity signature, and
stores the pairing.

## Using it

When creating a project (existing path, new folder, or git clone) the
dialog offers a machine picker: this server or any paired node. All work
for that project runs on the chosen machine: agents, files, git
operations, worktrees, terminals, and model listings.

A node that stops answering shows as offline in the node list; requests to
it fail until it comes back. The hub compares satellite versions with its
own wire-protocol compatibility boundary and shows an update recommendation
when a paired machine runs a different incompatible version. Removing a
node makes the hub call the satellite's revocation endpoint when reachable,
so that hub credential stops working immediately. The hub then drops its
stored token. Revoking the final paired hub makes the satellite print a
fresh pairing code, so re-pairing does not require a restart. If the
satellite is unreachable during revocation, deleting its state file later
drops all pairings.

Non-owner accounts never see federation data: pairing, listing, and any
project bound to a node are owner-only.

## How it works

- `GET /api/node/info`: unauthenticated identity probe (`satellite: true`,
  node id, name, version, public machine identity key). A nonce query asks
  the satellite to sign that nonce, so probes can verify the endpoint
  controls the identity key before any node token is sent.
- `POST /api/node/pair`: exchanges the printed code for a node token.
  Wrong codes are rate-limited per client address and lock out briefly
  after repeated failures.
- Everything else under `/api/node/*` requires
  `Authorization: Bearer <node-token>`: runs (with server-sent events for
  session updates), provider operations, files, git, terminals, and
  clones.
- Hub-side: `GET /api/federation/nodes` (owner-only list, with a live
  online probe), `GET /api/federation/discovered` (owner-only active LAN
  scan), `POST /api/federation/nodes/pair`, and
  `DELETE /api/federation/nodes/:id`. Revocation uses authenticated
  `POST /api/node/revoke` node-side before the hub row is removed.
- `projects.node_id` binds a project to a node. The hub resolves that
  binding at request time and forwards the call to the satellite with the
  stored token; the caller's username rides along in
  `x-devinorium-proxy-user` for the satellite's logs.

## Security notes

- The pairing codes are printed in the satellite's stderr, expire after
  ten minutes while unpaired, are consumed by the first successful pair,
  and are never persisted. The six digit code has only about 20 bits of
  entropy by design, so numeric wrong attempts share a small global budget
  in addition to per-address rate limits; use the fallback code when
  exposing pairing beyond a trusted LAN. Keep the satellite's port
  firewalled to machines that may pair: pairing is an admin operation.
- The node token is a bearer credential granting full control of the
  satellite's machine-local services. It lives in the hub's database and
  in the satellite's state file (hashed there). The same state file also
  holds the machine identity private key used to prove readdressing and
  pairing identity; keep it owner-only. Proxy traffic should run
  over TLS or a trusted private path such as a Tailnet.
- A paired node has no concept of hub accounts: the hub enforces
  owner-only access before forwarding, then the satellite trusts the
  token. Revoke by deleting the node on the hub, or wipe the satellite's
  state file to drop all pairings.
