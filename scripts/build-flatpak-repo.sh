#!/usr/bin/env bash
set -euo pipefail

OUTPUT_DIR="${1:?usage: build-flatpak-repo.sh <output-dir> <bundle> [bundle...]}"
shift
if [ "$#" -eq 0 ]; then
  echo "build-flatpak-repo: at least one bundle is required" >&2
  exit 1
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FLATPAK_DIR="$REPO_ROOT/packaging/flatpak"
GPG_HOME="${FLATPAK_GPG_HOMEDIR:-${GNUPGHOME:-$HOME/.gnupg}}"
EXPECTED_FPR="$(tr -d '[:space:]' < "$FLATPAK_DIR/devinorium-flatpak.fingerprint")"
KEY_ID="$(GNUPGHOME="$GPG_HOME" gpg --batch --with-colons --list-secret-keys 2>/dev/null | awk -F: '$1=="fpr" {print $10; exit}')"
REPO_URL="${FLATPAK_REPO_URL:-https://devinorium-5e99e4.gitlab.io/flatpak/repo/}"
PAGES_URL="${FLATPAK_PAGES_URL:-https://devinorium-5e99e4.gitlab.io/}"

if [ -z "$KEY_ID" ]; then
  echo "build-flatpak-repo: no secret key available in $GPG_HOME" >&2
  exit 1
fi
if [ "$KEY_ID" != "$EXPECTED_FPR" ]; then
  echo "build-flatpak-repo: signing key fingerprint does not match packaging/flatpak/devinorium-flatpak.fingerprint" >&2
  exit 1
fi

command -v flatpak >/dev/null || { echo "build-flatpak-repo: flatpak not found" >&2; exit 1; }
command -v ostree >/dev/null || { echo "build-flatpak-repo: ostree not found" >&2; exit 1; }

if [ -e "$OUTPUT_DIR" ] && [ "$(find "$OUTPUT_DIR" -mindepth 1 -print -quit 2>/dev/null)" ]; then
  echo "build-flatpak-repo: output directory is not empty: $OUTPUT_DIR" >&2
  exit 1
fi
mkdir -p "$OUTPUT_DIR/repo"
ostree --repo="$OUTPUT_DIR/repo" init --mode=archive-z2

for bundle in "$@"; do
  if [ ! -f "$bundle" ]; then
    echo "build-flatpak-repo: missing bundle: $bundle" >&2
    exit 1
  fi
  flatpak build-import-bundle \
    --gpg-sign="$KEY_ID" \
    --gpg-homedir="$GPG_HOME" \
    "$OUTPUT_DIR/repo" \
    "$bundle"
done

flatpak build-update-repo \
  --generate-static-deltas \
  --collection-id="com.gitlab.httpanimations.devinorium" \
  --deploy-collection-id \
  --gpg-sign="$KEY_ID" \
  --gpg-homedir="$GPG_HOME" \
  --title="Devinorium" \
  --homepage="$PAGES_URL" \
  --description="Devinorium stable releases for x86_64 and aarch64 Linux" \
  "$OUTPUT_DIR/repo"

cp "$FLATPAK_DIR/devinorium-flatpak.asc" "$OUTPUT_DIR/devinorium-flatpak.asc"
printf '%s\n' "$KEY_ID" > "$OUTPUT_DIR/devinorium-flatpak.fingerprint"
GPG_KEY="$(GNUPGHOME="$GPG_HOME" gpg --batch --export "$KEY_ID" | base64 -w0)"
cat > "$OUTPUT_DIR/devinorium.flatpakrepo" <<REPOEOF
[Flatpak Repo]
Title=Devinorium
Url=$REPO_URL
Homepage=$PAGES_URL
Comment=Signed Devinorium Flatpak repository
Description=Devinorium stable releases for x86_64 and aarch64 Linux
Icon=${PAGES_URL}assets/icon.svg
GPGKey=$GPG_KEY
REPOEOF

find "$OUTPUT_DIR" -maxdepth 2 -type f -printf '%P\n' | sort
