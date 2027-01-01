#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

bash -n scripts/build-flatpak.sh
bash -n scripts/build-flatpak-repo.sh

python3 - <<'PY'
import re
import subprocess
import xml.etree.ElementTree as ET
from pathlib import Path

root = Path.cwd()
app_id = "gitlab.openlyst.devinorium"
fingerprint_path = root / "packaging/flatpak/devinorium-flatpak.fingerprint"
key_path = root / "packaging/flatpak/devinorium-flatpak.asc"
manifest_path = root / "packaging/flatpak/gitlab.openlyst.devinorium.yml"
metainfo_path = root / "packaging/flatpak/gitlab.openlyst.devinorium.metainfo.xml.in"

fingerprint = fingerprint_path.read_text().strip()
if not re.fullmatch(r"[0-9A-F]{40}", fingerprint):
    raise SystemExit("invalid Flatpak signing key fingerprint")

key_text = key_path.read_text()
if not key_text.startswith("-----BEGIN PGP PUBLIC KEY BLOCK-----"):
    raise SystemExit("Flatpak public key is not ASCII armored")
shown = subprocess.run(
    ["gpg", "--batch", "--show-keys", "--with-colons", str(key_path)],
    check=True,
    capture_output=True,
    text=True,
).stdout
key_fingerprint = next(
    (line.split(":")[9] for line in shown.splitlines() if line.startswith("fpr:")),
    "",
)
if key_fingerprint != fingerprint:
    raise SystemExit("Flatpak public key and fingerprint do not match")

builder_script = (root / "scripts/build-flatpak.sh").read_text()
repo_script = (root / "scripts/build-flatpak-repo.sh").read_text()
if '--collection-id="com.gitlab.httpanimations.devinorium"' not in builder_script:
    raise SystemExit("Flatpak builder does not bind commits to the collection")
if '--collection-id="com.gitlab.httpanimations.devinorium"' not in repo_script:
    raise SystemExit("Flatpak repository does not deploy the collection")

manifest = manifest_path.read_text()
for required in (
    f"app-id: {app_id}",
    "runtime: org.gnome.Platform",
    "sdk: org.gnome.Sdk",
    "command: devinorium",
    "branch: stable",
    "path: LICENSE",
    "path: app",
    "dest: app",
    "gitlab.openlyst.devinorium.metainfo.xml",
):
    if required not in manifest:
        raise SystemExit(f"Flatpak manifest is missing {required}")

metainfo = metainfo_path.read_text().replace("@VERSION@", "0.0.0").replace("@DATE@", "2027-01-01")
ET.fromstring(metainfo)
if app_id not in metainfo:
    raise SystemExit("metainfo app id mismatch")

workflow = (root / ".github/workflows/build.yml").read_text()
for required in (
    "scripts/build-flatpak.sh",
    "devinorium-linux-x86_64.flatpak",
    "devinorium-linux-arm64.flatpak",
    "scripts/build-flatpak-repo.sh",
    "devinorium-flatpak-repo.tar.gz",
):
    if required not in workflow:
        raise SystemExit(f"GitHub workflow is missing {required}")

gitlab_ci = (root / ".gitlab-ci.yml").read_text()
for required in (
    "devinorium-flatpak-repo.tar.gz",
    "public/flatpak/repo/summary",
    "public/flatpak/devinorium.flatpakrepo",
):
    if required not in gitlab_ci:
        raise SystemExit(f"GitLab CI is missing {required}")

landing = (root / "landing/app.js").read_text()
if "flatpak" not in landing or "devinorium.flatpakrepo" not in (root / "landing/index.html").read_text():
    raise SystemExit("landing page Flatpak download wiring is incomplete")

print("flatpak packaging checks passed")
PY
