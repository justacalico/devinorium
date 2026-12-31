#!/usr/bin/env sh
set -eu

PROJECT_URL="https://gitlab.com/HttpAnimations/devinorium"
RELEASE_BASE="$PROJECT_URL/-/releases/permalink/latest/downloads"

info() { printf '%s\n' "$*"; }
fail() { printf 'install failed: %s\n' "$*" >&2; exit 1; }

have() { command -v "$1" >/dev/null 2>&1; }

download() {
  if have curl; then
    curl -fsSL --retry 3 -o "$2" "$1"
  elif have wget; then
    wget -q -O "$2" "$1"
  else
    fail "curl or wget is required"
  fi
}

os=$(uname -s 2>/dev/null || echo unknown)
arch=$(uname -m 2>/dev/null || echo unknown)
case "$os:$arch" in
  Linux:x86_64|Linux:amd64) asset="devinorium-server-linux-x86_64" ;;
  Linux:aarch64|Linux:arm64) asset="devinorium-server-linux-arm64" ;;
  Darwin:arm64|Darwin:aarch64) asset="devinorium-server-macos-arm64" ;;
  *) fail "no prebuilt server exists for $os/$arch" ;;
esac

home_dir=${HOME:-}
[ -n "$home_dir" ] || fail "HOME is not set"
bin_dir=${DEVINORIUM_INSTALL_DIR:-"$home_dir/.local/bin"}
if [ -n "${XDG_DATA_HOME:-}" ]; then
  legacy_data_dir="$XDG_DATA_HOME/devinorium"
  data_dir="$XDG_DATA_HOME/devinorium-server"
else
  legacy_data_dir="$home_dir/.local/share/devinorium"
  data_dir="$home_dir/.local/share/devinorium-server"
fi
if [ -n "${DEVINORIUM_DATA_DIR:-}" ]; then
  data_dir=$DEVINORIUM_DATA_DIR
fi

tmp=$(mktemp -d 2>/dev/null || mktemp -d -t devinorium)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

info "Downloading Devinorium..."
download "$RELEASE_BASE/$asset" "$tmp/devinorium-server"
download "$RELEASE_BASE/SHA256SUMS.txt" "$tmp/SHA256SUMS.txt"

expected=$(awk -v name="$asset" '$2 == name || $2 == "*" name { print $1 }' "$tmp/SHA256SUMS.txt" | head -n 1)
[ -n "$expected" ] || fail "the release checksums do not include $asset"
if have sha256sum; then
  actual=$(sha256sum "$tmp/devinorium-server" | awk '{ print $1 }')
elif have shasum; then
  actual=$(shasum -a 256 "$tmp/devinorium-server" | awk '{ print $1 }')
else
  fail "sha256sum or shasum is required"
fi
[ "$actual" = "$expected" ] || fail "the downloaded binary did not match its checksum"

if [ -z "${DEVINORIUM_DATA_DIR:-}" ] && [ "$data_dir" != "$legacy_data_dir" ] && [ ! -f "$data_dir/config.toml" ] && [ ! -e "$data_dir/devinorium.db" ] && [ -f "$legacy_data_dir/config.toml" ]; then
  mkdir -p "$data_dir"
  for state_file in devinorium.db devinorium.db-wal devinorium.db-shm config.toml; do
    if [ -f "$legacy_data_dir/$state_file" ]; then
      cp "$legacy_data_dir/$state_file" "$data_dir/$state_file.migrate-copy"
    fi
  done
  for state_file in devinorium.db devinorium.db-wal devinorium.db-shm config.toml; do
    if [ -f "$data_dir/$state_file.migrate-copy" ]; then
      mv -f "$data_dir/$state_file.migrate-copy" "$data_dir/$state_file"
    fi
  done
fi

server_binary="$bin_dir/devinorium-server"
legacy_binary="$bin_dir/devinorium"

mkdir -p "$bin_dir" "$data_dir"
chmod 700 "$data_dir" 2>/dev/null || true
cp "$tmp/devinorium-server" "$bin_dir/.devinorium-server.new"
chmod 755 "$bin_dir/.devinorium-server.new"
mv -f "$bin_dir/.devinorium-server.new" "$server_binary"
if [ -e "$legacy_binary" ] || [ -L "$legacy_binary" ]; then
  legacy_backup="$data_dir/devinorium-server-legacy"
  mv -f "$legacy_binary" "$legacy_backup"
  info "Moved the old server command to $legacy_backup so it does not shadow the desktop client."
fi
info "Installed $server_binary"

port=7878
config_file="$data_dir/config.toml"
if [ -f "$config_file" ]; then
  configured_port=$(sed -n 's/^[[:space:]]*port[[:space:]]*=[[:space:]]*\([0-9][0-9]*\).*/\1/p' "$config_file" | head -n 1)
  if [ -n "$configured_port" ] && [ "$configured_port" -ge 1 ] && [ "$configured_port" -le 65535 ]; then
    port=$configured_port
  fi
fi

health() {
  if have curl; then
    curl -fsS --max-time 2 "http://127.0.0.1:$port/healthz" >/dev/null 2>&1
  else
    wget -q -T 2 -O /dev/null "http://127.0.0.1:$port/healthz" >/dev/null 2>&1
  fi
}

service_ready=0
if [ "$(uname -s 2>/dev/null)" = "Linux" ] && have systemctl && systemctl --user show-environment >/dev/null 2>&1; then
  service_dir="$home_dir/.config/systemd/user"
  mkdir -p "$service_dir"
  cat > "$service_dir/devinorium.service" <<UNIT
[Unit]
Description=Devinorium
After=network-online.target

[Service]
ExecStart="$server_binary" --data-dir "$data_dir" --host 0.0.0.0
Restart=on-failure
RestartSec=3

[Install]
WantedBy=default.target
UNIT
  systemctl --user daemon-reload >/dev/null 2>&1 || true
  if systemctl --user enable devinorium.service >/dev/null 2>&1; then
    service_ready=1
    loginctl enable-linger "$(id -un)" >/dev/null 2>&1 || true
  fi
fi

if health; then
  info "A Devinorium server is already running."
  if [ "$service_ready" -eq 1 ]; then
    info "The user service is installed and will use the new binary after the current server stops."
  else
    info "Stop it before starting the installed copy."
  fi
else
  started=0
  if [ "$service_ready" -eq 1 ] && systemctl --user start devinorium.service >/dev/null 2>&1; then
    started=1
  fi
  if [ "$started" -eq 0 ]; then
    nohup "$server_binary" --data-dir "$data_dir" --host 0.0.0.0 > "$data_dir/devinorium.log" 2>&1 &
  fi
fi

if ! health; then
  tries=0
  while [ "$tries" -lt 30 ]; do
    sleep 1
    if health; then
      break
    fi
    tries=$((tries + 1))
  done
fi

if health; then
  info ""
  info "Devinorium is running."
  info "Open http://localhost:$port to finish setup."
else
  info ""
  info "Devinorium is installed but did not answer yet."
  info "Start it with: $server_binary --data-dir $data_dir --host 0.0.0.0"
fi

case ":$PATH:" in
  *":$bin_dir:"*) ;;
  *) info "Add $bin_dir to PATH to run devinorium-server from a terminal." ;;
esac
