#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ARTIFACTS_DIR="$ROOT/artifacts"
WORK="$ROOT/.apple-ci"
mkdir -p "$ARTIFACTS_DIR"
rm -rf "$WORK"
mkdir -p "$WORK/ios" "$WORK/macos"

tar -C "$ROOT/flutter" -cf - . | tar -C "$WORK/ios" -xf -
tar -C "$ROOT/flutter" -cf - . | tar -C "$WORK/macos" -xf -

DART_DEFINES=()
if [ -n "${MERGE_REQUEST_ID:-}" ]; then
  DART_DEFINES+=(--dart-define=MERGE_REQUEST_ID="$MERGE_REQUEST_ID")
  DART_DEFINES+=(--dart-define=MERGE_REQUEST_URL="$MERGE_REQUEST_URL")
fi

ios_pid=""
mac_pid=""
kill_tree() {
  local pid="$1"
  local child
  for child in $(pgrep -P "$pid" 2>/dev/null || true); do
    kill_tree "$child"
  done
  kill "$pid" 2>/dev/null || true
}
cleanup() {
  for pid in "$ios_pid" "$mac_pid"; do
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
      kill_tree "$pid"
    fi
  done
}
trap cleanup EXIT

flutter config --no-analytics >/dev/null
flutter config --enable-macos-desktop >/dev/null

(
  cd "$WORK/ios"
  flutter pub get
  flutter build ios --release --no-codesign --build-name="$VERSION" --build-number="$BUILD_NUMBER" "${DART_DEFINES[@]+"${DART_DEFINES[@]}"}"
  rm -rf Payload
  mkdir -p Payload
  cp -R build/ios/iphoneos/Runner.app Payload/
  zip -r "$ARTIFACTS_DIR/devinorium-ios-arm64-unsigned.ipa" Payload >/dev/null
) >"$WORK/ios.log" 2>&1 &
ios_pid=$!

cd "$ROOT"
./scripts/build-flutter.sh
cargo build --release
cp target/release/devinorium "$ARTIFACTS_DIR/devinorium-server-macos-arm64"

(
  cd "$WORK/macos"
  flutter pub get
  flutter build macos --release --build-name="$VERSION" --build-number="$BUILD_NUMBER" "${DART_DEFINES[@]+"${DART_DEFINES[@]}"}"
  dart compile exe bin/devinorium_tui.dart -o "$WORK/macos/devinorium-tui"
) >"$WORK/macos.log" 2>&1 &
mac_pid=$!

rm -rf frontend/dist
git checkout -- frontend/dist
cargo clean -p devinorium
cargo build --release

ios_status=0
mac_status=0
wait "$ios_pid" || ios_status=$?
wait "$mac_pid" || mac_status=$?
cat "$WORK/ios.log"
cat "$WORK/macos.log"
if [ "$ios_status" -ne 0 ] || [ "$mac_status" -ne 0 ]; then
  echo "Apple Flutter build failed (ios=$ios_status macos=$mac_status)" >&2
  exit 1
fi

APP="$WORK/macos/build/macos/Build/Products/Release/Devinorium.app"
if [ ! -d "$APP" ]; then
  echo "Expected macOS build output at $APP is missing" >&2
  exit 1
fi
scripts/bundle-server.sh target/release/devinorium "$APP/Contents/MacOS"
cp "$WORK/macos/devinorium-tui" "$APP/Contents/MacOS/devinorium-tui"
chmod +x "$APP/Contents/MacOS/devinorium-tui"
codesign --force --deep --sign - "$APP"
(cd "$(dirname "$APP")" && zip -r "$ARTIFACTS_DIR/devinorium-macos-arm64.zip" "Devinorium.app" >/dev/null)
hdiutil create -volname "Devinorium" -srcfolder "$APP" -ov -format UDZO "$ARTIFACTS_DIR/devinorium-macos-arm64.dmg" >/dev/null

for artifact in devinorium-server-macos-arm64 devinorium-macos-arm64.zip devinorium-macos-arm64.dmg devinorium-ios-arm64-unsigned.ipa; do
  if [ ! -f "$ARTIFACTS_DIR/$artifact" ]; then
    echo "Expected Apple artifact $artifact is missing" >&2
    exit 1
  fi
done

trap - EXIT
