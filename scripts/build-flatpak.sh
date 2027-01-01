#!/usr/bin/env bash
set -euo pipefail

BUNDLE_DIR="${1:?usage: build-flatpak.sh <bundle-dir> <version> <arch> <output-dir> [build-number]}"
VERSION="${2:?usage: build-flatpak.sh <bundle-dir> <version> <arch> <output-dir> [build-number]}"
ARCH="${3:?usage: build-flatpak.sh <bundle-dir> <version> <arch> <output-dir> [build-number]}"
OUTPUT_DIR="${4:?usage: build-flatpak.sh <bundle-dir> <version> <arch> <output-dir> [build-number]}"
BUILD_NUMBER="${5:-1}"

if [ "$ARCH" != "x86_64" ] && [ "$ARCH" != "arm64" ]; then
  echo "build-flatpak: unsupported arch: $ARCH" >&2
  exit 1
fi
FLATPAK_ARCH="$ARCH"
if [ "$ARCH" = "arm64" ]; then
  FLATPAK_ARCH="aarch64"
fi
if [ ! -f "$BUNDLE_DIR/devinorium_frontend" ]; then
  echo "build-flatpak: missing Flutter executable in $BUNDLE_DIR" >&2
  exit 1
fi
if [ ! -f "$BUNDLE_DIR/server/devinorium" ]; then
  echo "build-flatpak: missing bundled server in $BUNDLE_DIR" >&2
  exit 1
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_ID="gitlab.openlyst.devinorium"
FLATPAK_DIR="$REPO_ROOT/packaging/flatpak"
GPG_HOME="${FLATPAK_GPG_HOMEDIR:-${GNUPGHOME:-$HOME/.gnupg}}"
EXPECTED_FPR="$(tr -d '[:space:]' < "$FLATPAK_DIR/devinorium-flatpak.fingerprint")"
KEY_ID="$(GNUPGHOME="$GPG_HOME" gpg --batch --with-colons --list-secret-keys 2>/dev/null | awk -F: '$1=="fpr" {print $10; exit}')"

if [ -z "$KEY_ID" ]; then
  echo "build-flatpak: no secret key available in $GPG_HOME" >&2
  exit 1
fi
if [ "$KEY_ID" != "$EXPECTED_FPR" ]; then
  echo "build-flatpak: signing key fingerprint does not match packaging/flatpak/devinorium-flatpak.fingerprint" >&2
  exit 1
fi

command -v flatpak-builder >/dev/null || { echo "build-flatpak: flatpak-builder not found" >&2; exit 1; }
command -v flatpak >/dev/null || { echo "build-flatpak: flatpak not found" >&2; exit 1; }

mkdir -p "$OUTPUT_DIR"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT
mkdir -p "$WORK_DIR/app"
cp -a "$BUNDLE_DIR/." "$WORK_DIR/app/"
chmod +x "$WORK_DIR/app/devinorium_frontend" "$WORK_DIR/app/server/devinorium" 2>/dev/null || true

sed 's/^Icon=devinorium$/Icon=gitlab.openlyst.devinorium/' \
  "$REPO_ROOT/packaging/linux/devinorium.desktop" > "$WORK_DIR/devinorium.desktop"
cp "$REPO_ROOT/packaging/linux/devinorium.svg" "$WORK_DIR/devinorium.svg"
cp "$REPO_ROOT/LICENSE" "$WORK_DIR/LICENSE"
sed -e "s/@VERSION@/$VERSION/g" -e "s/@DATE@/$(date -u +%F)/g" \
  "$FLATPAK_DIR/gitlab.openlyst.devinorium.metainfo.xml.in" \
  > "$WORK_DIR/gitlab.openlyst.devinorium.metainfo.xml"
cp "$FLATPAK_DIR/gitlab.openlyst.devinorium.yml" "$WORK_DIR/manifest.yml"

python3 - "$WORK_DIR/gitlab.openlyst.devinorium.metainfo.xml" <<'PYCHECK'
import sys
import xml.etree.ElementTree as ET
path = sys.argv[1]
ET.parse(path)
text = open(path, encoding="utf-8").read()
if "@VERSION@" in text or "@DATE@" in text:
    raise SystemExit("unsubstituted metainfo placeholder")
PYCHECK

flatpak-builder \
  --arch="$FLATPAK_ARCH" \
  --force-clean \
  --disable-rofiles-fuse \
  --collection-id="com.gitlab.httpanimations.devinorium" \
  --repo="$WORK_DIR/repo" \
  --gpg-sign="$KEY_ID" \
  --gpg-homedir="$GPG_HOME" \
  "$WORK_DIR/build" \
  "$WORK_DIR/manifest.yml"

flatpak build-update-repo \
  --generate-static-deltas \
  --collection-id="com.gitlab.httpanimations.devinorium" \
  --deploy-collection-id \
  --gpg-sign="$KEY_ID" \
  --gpg-homedir="$GPG_HOME" \
  "$WORK_DIR/repo"

REPO_URL="${FLATPAK_REPO_URL:-https://devinorium-5e99e4.gitlab.io/flatpak/repo/}"
OUT="$OUTPUT_DIR/devinorium-linux-$ARCH.flatpak"
flatpak build-bundle \
  --arch="$FLATPAK_ARCH" \
  --repo-url="$REPO_URL" \
  --runtime-repo="https://flathub.org/repo/flathub.flatpakrepo" \
  --gpg-keys="$FLATPAK_DIR/devinorium-flatpak.asc" \
  "$WORK_DIR/repo" \
  "$OUT" \
  "$APP_ID" \
  stable

printf 'build-flatpak: %s (%s, build %s)\n' "$OUT" "$ARCH" "$BUILD_NUMBER"
