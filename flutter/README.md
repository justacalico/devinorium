# Devinorium frontend

Flutter client for Devinorium. It builds the web UI embedded in the server and the desktop and mobile apps.

## Run against a local backend

From the repository root, build the web bundle and backend once:

```sh
./scripts/build-flutter.sh
cargo build --release
```

Then run Flutter with the server binary path:

```sh
cd flutter
flutter run --dart-define=DEVINORIUM_SERVER_BINARY="$PWD/../target/release/devinorium"
```

You can also connect the app to an existing Devinorium server from the server picker or Settings.

## Useful commands

```sh
flutter pub get
flutter analyze
flutter test
```

Build the web bundle embedded by the Rust server from the repository root:

```sh
./scripts/build-flutter.sh
```

Release builds keep icon tree-shaking on. See [Build from source](../docs/deployment.md#build-from-source) for the expected Flutter font line and when to pass `--no-tree-shake-icons`.
