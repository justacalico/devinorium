# Deploying Devinorium

Devinorium runs as one server binary. It serves plain HTTP, so use HTTPS in front of it whenever people reach it from another machine or the internet.

## Before you start

Install `git` on every machine that will run projects. Install and sign in to each agent provider on the machine that will run agents.

## Install

Linux and macOS:

```sh
curl -fsSL https://gitlab.com/HttpAnimations/devinorium/-/releases/permalink/latest/downloads/install.sh | sh
```

Windows PowerShell:

```powershell
irm https://gitlab.com/HttpAnimations/devinorium/-/releases/permalink/latest/downloads/install.ps1 | iex
```

Open `http://localhost:7878` and finish setup. The installer creates the server data directory, installs `devinorium-server`, starts it for the current user, and binds it to `0.0.0.0` so other machines can pair with it or reach it through port forwarding. On Linux it also creates a user systemd service when systemd user services are available.

To run a manually installed server:

```sh
devinorium-server
```

Use `--data-dir` when the server state should live somewhere other than the default data directory.

## Build from source

Build the frontend first because the server embeds it:

```sh
./scripts/build-flutter.sh
cargo build --release
```

The binary is `target/release/devinorium`.

Release builds keep Flutter icon tree-shaking on. Flutter prints that an icon font was reduced and that `--no-tree-shake-icons` can turn that off. That line is expected. Icons in this app are constant `Icons` and `CupertinoIcons` values, so the smaller fonts still include every icon a release build can draw.

Pass `--no-tree-shake-icons` to `flutter build` only when a release build shows a blank icon because the icon comes from a runtime value the compiler cannot see, such as a code point loaded from configuration. Web, desktop, and mobile release builds leave the flag off.

## Expose it safely

A manually started server listens on `127.0.0.1:7878` by default, while the installers bind it to `0.0.0.0`. The server serves plain HTTP, so only expose it on a trusted network or put HTTPS in front of it.

### nginx with Let's Encrypt

```nginx
server {
    listen 443 ssl http2;
    server_name devinorium.example;

    ssl_certificate     /etc/letsencrypt/live/devinorium.example/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/devinorium.example/privkey.pem;

    location / {
        proxy_pass http://127.0.0.1:7878;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;

        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection "upgrade";
        client_max_body_size 20m;
    }
}

server {
    listen 80;
    server_name devinorium.example;
    return 301 https://$host$request_uri;
}
```

The certificate paths in the example are the standard Let's Encrypt locations. Issue the certificate before loading this nginx configuration. On Debian and Ubuntu, `certbot --nginx` is the usual way to do that.

Then open **Settings → Servers** and enable:

- **Trust reverse proxy headers**
- **Use secure cookies**
- **Allowed browser origin**: `https://devinorium.example`

Restart the server after changing network settings.

### Cloudflare Tunnel

Cloudflare Tunnel exposes the server without opening inbound router ports:

```sh
cloudflared tunnel login
cloudflared tunnel create devinorium
cloudflared tunnel route dns devinorium devinorium.example
```

Create `~/.cloudflared/config.yml` with the tunnel id and credentials path printed by the create command:

```yaml
tunnel: <tunnel-id>
credentials-file: /home/you/.cloudflared/<tunnel-id>.json
url: http://127.0.0.1:7878
```

Then run it:

```sh
cloudflared tunnel run devinorium
```

Enable the same proxy settings listed in the nginx section. Cloudflare Access can add another sign-in layer if you want one.

### Tailscale

Install and connect Tailscale on the server, then enable **Settings → Servers → Tailscale → Tailscale HTTPS**. Tailscale provides the certificate and encrypts traffic between devices. HTTPS certificates must be enabled for the tailnet.

The bundled desktop server cannot be shared this way. Run a standalone server when you want Tailscale access.

### Direct port forwarding

Do not forward plain HTTP port `7878` to the internet. If you use port forwarding, forward HTTPS to a reverse proxy and let that proxy talk to Devinorium locally.

## Docker

Build and run:

```sh
docker compose up -d --build
```

Or build the image yourself:

```sh
docker build -t devinorium .
docker run -d --name devinorium \
  -p 127.0.0.1:7878:7878 \
  -v devinorium-data:/home/devinorium/data \
  devinorium
```

The database and server configuration are in `/home/devinorium/data`. Project files are not guaranteed to be in that volume. Put project roots below `/home/devinorium/data` or mount another volume if projects must survive container replacement.

This image is a hub. Isolated workspaces run on a Linux host or a paired Linux machine, not inside this container. See [Isolated workspaces](isolated-workspaces.md).

Provider CLIs and their credentials are not included in the image. Install or mount them separately if agents need them inside the container.

## systemd service

Example system service:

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
NoNewPrivileges=true
ProtectSystem=full
PrivateTmp=true

[Install]
WantedBy=multi-user.target
```

Enable it:

```sh
sudo systemctl daemon-reload
sudo systemctl enable --now devinorium
```

Agents often need access to project directories outside the service data directory, so do not lock the service down in a way that blocks the work you expect it to do.

Isolated workspaces use Incus on the Linux machine that runs the thread. Turning the setting on tries to install and start Incus for you. The service unit does not need membership in `incus-admin` to start. If Incus is already installed, add the service user to `incus-admin` (or `incus` on older packages) and restart the service. The server also tries `sudo -n incus` when the direct client is denied.

## Accounts and backups

Create additional users under **Settings → Manage**. Additional users have their own projects, but they share the managed project directories. Create accounts only for people you trust with those files.

Enable two-factor authentication under **Settings → Account**.

Back up these items:

- `devinorium.db` in the server data directory
- `config.toml` in the server data directory
- project directories you care about

The data directory is the `--data-dir` value in your service or launch command. Without that flag, the default is `~/.local/share/devinorium-server` on Linux, `~/Library/Application Support/devinorium-server` on macOS, and `%APPDATA%\devinorium-server` on Windows.

Stop the server before copying the database, or use SQLite's online backup command.

## Updates

Stable standalone servers can update from **Settings → Servers → Server update**. The updater downloads the correct release asset, verifies it, swaps the binary, and restarts.

For source builds, pull the repository, run `./scripts/build-flutter.sh`, run `cargo build --release`, and restart the service. Database migrations run at startup.

A health check for monitors is available at `/healthz`.
