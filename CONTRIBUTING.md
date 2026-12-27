# Contributing

## Development setup

- Backend: Rust. Run `cargo test` before submitting changes.
- Frontend: Flutter under `flutter/`. Run `flutter analyze` and `flutter test` from that directory.
- Development server: `cargo run -- --dev --local` binds a random loopback port, skips login, and uses an in-memory database.
- Build the embedded web UI with `./scripts/build-flutter.sh` before building a release binary.

## Commits

All commits must follow Conventional Commits: `<type>: <description>`. Valid types are `feat`, `fix`, `chore`, `ci`, `docs`, `refactor`, `style`, `test`, `perf`, `revert`, `build`, and `misc`.

Install the commit message hook:

```sh
git config core.hooksPath .githooks
```

## Tests

Before opening a merge request:

```sh
cargo test
cd flutter
flutter test
```

Add tests for new behavior in the Rust backend and Flutter frontend. Do not rely on CI instead of local verification.

## Merge requests

Keep modules focused and merge with a regular merge commit. Do not squash, because the changelog is generated from individual conventional commits.
