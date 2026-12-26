# Deploying Devinorium

Devinorium is a single self-contained binary. It serves HTTP only — for
public exposure, put it behind a reverse proxy or tunnel that terminates
TLS. This guide covers the common deployment patterns.

## Prerequisites

- `git`, because repositories are cloned and managed through the git CLI
- The agent provider CLIs you plan to use, installed and authenticated
- A directory for the SQLite database

Speech transcription uses CPU inference by default. Source builds can opt into `cuda`, `vulkan`, or `openmp` Cargo features when the matching system SDK is installed.

## 1. Install

Linux and macOS:

```sh
curl -fsSL https://gitlab.com/HttpAnimations/devinorium/-/releases/permalink/latest/downloads/install.sh | sh
```

Windows PowerShell:

```powershell
irm https://gitlab.com/HttpAnimations/devinorium/-/releases/permalink/latest/downloads/install.ps1 | iex
```

The installer downloads the current stable server, verifies its checksum, installs it for the current user, and starts it. Open `http://localhost:7878` and finish the setup wizard.

## 2. Build from source instead

Most installs do not need Rust, CMake, or Flutter. For source builds, build the frontend first because the backend embeds `frontend/dist/` at compile time:

```sh
./scripts/build-flutter.sh
cargo build --release
```

The binary is at `target/release/devinorium`.

## 3. Configure and run

Open the web UI and finish the setup wizard. The first step creates the owner account. The second step reviews network and browser settings. Existing installations importing old settings only see the review steps they still need.

Settings are stored in `config.toml` and the SQLite database inside the data directory. They can be changed later under Settings → Servers. Host and port changes apply after restart.

Run a manually installed binary with:

```sh
devinorium-server --data-dir /var/lib/devinorium/data
```

### Upgrading from env-based releases

Stop the old server first so the SQLite copy is clean. Start the new binary once with the same user and working directory the old service used. Values from the old `.env`, `/etc/devinorium/devinorium.env`, or legacy service environment are imported once into `config.toml`. The old SQLite database is copied into the new data directory when needed. Sign in as the owner and finish the setup review. Afterward the legacy files are no longer used and can be removed manually.

## 4. Expose securely

### Option A: Reverse proxy (nginx + Let's Encrypt)

Devinorium listens on `127.0.0.1:7878`. Put nginx in front for TLS.

```nginx
server {
    listen 443 ssl http2;
    server_name devinorium.example;

    ssl_certificate     /etc/letsencrypt/live/devinorium.example/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/devinorium.example/privkey.pem;

    # Devinorium handles its own security headers; we just proxy.
    location / {
        proxy_pass http://127.0.0.1:7878;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;

        # WebSocket support — required by the terminal view and by
        # federation node links.
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";

        # Allow large file uploads
        client_max_body_size 20m;
    }
}

# Redirect HTTP -> HTTPS
server {
    listen 80;
    server_name devinorium.example;
    return 301 https://$host$request_uri;
}
```

Then enable these settings in Settings → Servers:

- Trust reverse proxy headers
- Use secure cookies
- Allowed browser origin: `https://devinorium.example`

Restart the server after saving network settings.

Get a certificate with certbot:
```sh
sudo certbot certonly --nginx -d devinorium.example
```

### Option B: Cloudflare Tunnel (no open ports)

Cloudflare Tunnel connects your local Devinorium to Cloudflare's edge
without opening any inbound ports on your router/firewall.

```sh
# Install cloudflared
curl -L https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64 -o /usr/local/bin/cloudflared
chmod +x /usr/local/bin/cloudflared

# Authenticate (one-time)
cloudflared tunnel login

# Create a tunnel
cloudflared tunnel create devinorium

# Route DNS
cloudflared tunnel route dns devinorium devinorium.example

# Run the tunnel pointing at Devinorium
cloudflared tunnel run --url http://127.0.0.1:7878 devinorium
```

Then enable these settings in Settings → Servers:

- Trust reverse proxy headers
- Use secure cookies
- Allowed browser origin: `https://devinorium.example`

Restart the server after saving network settings.

**Why this is safe:** No inbound ports are opened on your machine.
Cloudflare terminates TLS at the edge and authenticates the tunnel via a
per-tunnel credential file. You can add Cloudflare Access policies for
an additional authentication layer in front of Devinorium's own login.

### Option C: Port forwarding (NOT recommended for production)

If you must forward a port directly from your router:

1. Forward port 443 (or your chosen port) to `127.0.0.1:7878`.
2. **You still need TLS.** Use a reverse proxy (Option A) in front of
   Devinorium even with port forwarding — never expose the HTTP port
   directly to the internet, because:
   - Session cookies would be sent in cleartext.
   - The `Secure` cookie flag cannot be set over HTTP.
   - Login credentials would be sniffable.

**Port-forward safety checklist:**
- [ ] TLS is terminated by a reverse proxy, not Devinorium directly.
- [ ] Secure cookies are enabled in Settings → Servers
- [ ] Reverse proxy headers are trusted in Settings → Servers
- [ ] The allowed browser origin is your public HTTPS URL.
- [ ] Your router forwards only 443 → the reverse proxy, not 7878 → Devinorium.
- [ ] The firewall on the host blocks direct access to port 7878 from the LAN/WAN.
- [ ] The owner account uses a strong password and ideally TOTP.
- [ ] Only the owner account can create and manage other user accounts.

### Option D: Tailscale (private tailnet access)

When every device that needs access is on the same
[Tailscale](https://tailscale.com) tailnet, Devinorium can publish itself as
`https://<machine>.<tailnet>.ts.net` via `tailscale serve`. Tailscale
provisions the certificate and WireGuard encrypts the traffic, so no reverse
proxy, open inbound port, or public DNS record is needed.

Requirements:

- `tailscaled` running on the server host with the node logged in
  (`tailscale up`).
- MagicDNS enabled on the tailnet (Tailscale admin console → DNS).
- The `tailscale` CLI on `PATH`.

Enable it at runtime via Settings → Servers → Tailscale → "Tailscale HTTPS"
(owner only). The tailnet-side HTTPS port can be changed in the port field
next to the toggle (default 443). The card also lists the tailnet IP and
MagicDNS HTTP endpoints that other devices on the tailnet can use to reach
the server.

The setting is stored in the server database: an enabled mapping is
re-applied on startup, and it is removed again on graceful shutdown.
Disabling the toggle removes every serve mapping that points at this server
without touching mappings other services own, and the server refuses to
enable serve on a port already mapped by something else.

Notes:

- Both the server and the connecting device must be on the same tailnet.
- The HTTPS endpoint works with the default `127.0.0.1`
  loopback bind: `tailscale serve` proxies to localhost. The plain HTTP
  tailnet-IP endpoints only answer when the bind covers the tailnet
  interface (`0.0.0.0` or the `100.x` address).
- Because browsers see a real HTTPS URL, secure cookies are compatible
  with tailscale-serve access and recommended when you do not also log in
  over plain LAN HTTP.
- The bundled desktop server cannot use Tailscale; its loopback-only server
  must not be republished, and the settings card is greyed out there.

## 5. Deploy with Docker

The repo ships a multi-stage `Dockerfile` that builds the Flutter web
bundle, compiles the server with the assets embedded, and produces a slim
runtime image:

```sh
docker build -t devinorium .
```

Run it with a named volume for the SQLite database:

```sh
docker run -d --name devinorium \
  -p 127.0.0.1:7878:7878 \
  -v devinorium-data:/home/devinorium/data \
  devinorium
```

Or use the bundled `docker-compose.yml`:

```sh
docker compose up -d
```

Notes:

- The image exposes plain HTTP on 7878. For anything beyond localhost,
  terminate TLS in front of it (see §4), then enable proxy trust and secure
  cookies in Settings → Servers.
- The database lives at `/home/devinorium/data/devinorium.db` inside the
  volume. Project, worktree, and clone roots default to the container's
  home directory, which is *not* in the volume — set the project root
  under `/home/devinorium/data` (Settings → Servers) or widen the volume
  to `/home/devinorium` if projects must survive container recreation.
- Agent provider CLIs (e.g. `devin`) are not part of the image. Threads
  that need a provider CLI require it to be installed into the image or
  mounted, and any credentials the CLI needs (config directories, SSH
  keys) must be mounted as well.
- Release pipelines build and push the image to the project's GitLab
  container registry as `devinorium:<tag>` and `devinorium:latest`.

## 6. Run as a systemd service

Create the service user, install the binary, and write the unit:

```sh
sudo useradd --system --create-home --shell /usr/sbin/nologin devinorium
sudo install -m 755 target/release/devinorium /usr/bin/devinorium-server
```

```ini
# /etc/systemd/system/devinorium.service
[Unit]
Description=Devinorium
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=devinorium
Group=devinorium
StateDirectory=devinorium devinorium/data
WorkingDirectory=/var/lib/devinorium
ExecStart=/usr/bin/devinorium-server --data-dir /var/lib/devinorium/data
Restart=on-failure
RestartSec=5

# Hardening — deliberately limited: agents must be able to clone
# repositories and edit files outside /var/lib/devinorium, so no
# ProtectHome or ReadWritePaths restriction.
NoNewPrivileges=true
ProtectSystem=full
PrivateTmp=true

[Install]
WantedBy=multi-user.target
```

```sh
sudo systemctl daemon-reload
sudo systemctl enable --now devinorium
```

## 7. Post-deployment

- **Create accounts** for other users via the user menu → Accounts (owner only).
  Non-owner accounts are a trust reduction, not full isolation: they are
  confined to the managed project/worktree/clone roots and the project
  scopes you give them, but those managed roots are *shared* — every
  non-owner can read, write, and delete inside them. Create non-owner
  accounts only for people you would trust with every project's files;
  there is no per-user file isolation today.
- **Enable TOTP** (2FA) on your account via the user menu → Enable 2FA.
- **Backups:** back up the SQLite database (`data/devinorium.db`) and
  `config.toml` from the data directory. Project paths can live anywhere
  on the filesystem, so back those up separately if desired. Stop
  the service before copying the db file, or use `sqlite3 ... ".backup"`.
- **Health checks:** `GET /healthz` returns `{"status": "ok"}` and needs no
  credentials — point uptime monitors, load balancer probes, or a Docker
  `HEALTHCHECK` at it.
- **Updates:** self-hosted servers can update in-app via Settings →
  Servers → Server update. The card checks stable releases automatically;
  clicking Update downloads the release asset for your platform, verifies
  its SHA-256, swaps the binary, and restarts. For source builds,
  pull the latest main, rebuild the frontend with
  `./scripts/build-flutter.sh`, then `cargo build --release`, and restart
  the service. Migrations run automatically on startup.
