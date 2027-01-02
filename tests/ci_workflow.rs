use std::fs;

fn ci_contents() -> String {
    let workflow =
        fs::read_to_string(".github/workflows/build.yml").expect("failed to read workflow");
    let apple =
        fs::read_to_string("scripts/build-apple-ci.sh").expect("failed to read Apple build script");
    format!("{workflow}\n{apple}")
}

#[test]
fn apple_targets_are_consolidated_on_pinned_macos_runner() {
    let workflow = ci_contents();
    assert!(workflow.contains(r#"{"target":"apple","os":"macos-15","flutter_arch":"arm64"}"#));
    assert!(!workflow.contains(r#"{"target":"server-macos""#));
    assert!(!workflow.contains(r#"{"target":"macos""#));
    assert!(!workflow.contains(r#"{"target":"ios""#));
    assert!(!workflow.contains("macos-latest"));
    assert!(workflow.contains("run: bash scripts/build-apple-ci.sh"));
}

#[test]
fn clock_constraint_accepts_the_ci_flutter_test_pin() {
    let pubspec = fs::read_to_string("flutter/pubspec.yaml").expect("failed to read pubspec");
    let constraint = pubspec
        .lines()
        .find_map(|line| line.strip_prefix("  clock: "))
        .expect("missing clock dependency");
    assert_eq!(constraint, "^1.1.3");
}

#[test]
fn flutter_version_is_consistent_across_ci_and_aur_packages() {
    let workflow =
        fs::read_to_string(".github/workflows/build.yml").expect("failed to read workflow");
    let version = workflow
        .lines()
        .filter_map(|line| line.trim().strip_prefix("FLUTTER_VERSION: "))
        .map(|line| line.trim_matches('"'))
        .next()
        .expect("missing Flutter version");

    for entry in fs::read_dir("packaging/aur").expect("failed to read AUR packages") {
        let pkgbuild = entry.unwrap().path().join("PKGBUILD");
        if !pkgbuild.exists() {
            continue;
        }
        let contents = fs::read_to_string(&pkgbuild).expect("failed to read PKGBUILD");
        let package_version = contents
            .lines()
            .find_map(|line| line.strip_prefix("_flutterver="))
            .unwrap_or_else(|| panic!("missing Flutter version in {}", pkgbuild.display()));
        assert_eq!(
            package_version,
            version,
            "Flutter version mismatch in {}",
            pkgbuild.display()
        );
    }
}

#[test]
fn desktop_packages_include_the_tui_executable() {
    let workflow = ci_contents();
    assert!(workflow.contains("dart compile exe bin/client_core_compile_guard.dart"));
    assert!(workflow.contains("dart compile exe bin/devinorium_tui.dart"));
    assert!(workflow.contains(r#"cp build/devinorium-tui "$BUNDLE/devinorium-tui""#));
    assert!(workflow.contains(r#"cp build/devinorium-tui.exe "$RELEASE_DIR/devinorium-tui.exe""#));
    assert!(workflow
        .contains(r#"ln -sf /opt/devinorium/devinorium-tui "$pkgdir/usr/bin/devinorium-tui""#));

    let rpm = fs::read_to_string("scripts/build-rpm.sh").expect("failed to read rpm script");
    assert!(rpm.contains("/usr/bin/devinorium-tui"));
    let installer = fs::read_to_string("scripts/build-windows-installer.sh")
        .expect("failed to read Windows installer script");
    assert!(installer.contains("devinorium-tui.exe"));
    let pkgbuild = fs::read_to_string("packaging/aur/devinorium/PKGBUILD")
        .expect("failed to read AUR package");
    assert!(pkgbuild.contains("devinorium-tui"));
}

#[test]
fn desktop_bundled_servers_embed_the_web_frontend() {
    let workflow =
        fs::read_to_string(".github/workflows/build.yml").expect("failed to read workflow");
    let bundled_step = workflow
        .split("name: Build bundled server binary")
        .nth(1)
        .expect("missing bundled server build step");
    let web_build = bundled_step
        .find("./scripts/build-flutter.sh")
        .expect("bundled build does not build the web frontend");
    let cargo_build = bundled_step
        .find("cargo build --release")
        .expect("bundled build does not compile the server");
    assert!(web_build < cargo_build);

    for path in [
        "packaging/aur/devinorium/PKGBUILD",
        "packaging/aur/devinorium-git/PKGBUILD",
    ] {
        let contents = fs::read_to_string(path).expect("failed to read desktop PKGBUILD");
        let web_build = contents
            .find("./scripts/build-flutter.sh")
            .expect("AUR desktop build does not build the web frontend");
        let cargo_build = contents
            .find("cargo build --release --locked")
            .expect("AUR desktop build does not compile the server");
        assert!(web_build < cargo_build, "wrong build order in {path}");
    }

    let apple =
        fs::read_to_string("scripts/build-apple-ci.sh").expect("failed to read Apple build script");
    assert!(!apple.contains("git checkout -- frontend/dist"));
}

#[test]
fn package_homepage_does_not_duplicate_repository() {
    let manifest = fs::read_to_string("Cargo.toml").expect("failed to read Cargo.toml");
    let package = manifest
        .split("\n[")
        .next()
        .expect("missing package section");
    let repository = package
        .lines()
        .find_map(|line| line.strip_prefix("repository = "))
        .expect("missing repository");
    let homepage = package
        .lines()
        .find_map(|line| line.strip_prefix("homepage = "));
    assert_ne!(
        homepage,
        Some(repository),
        "package.homepage duplicates package.repository"
    );
}

#[test]
fn release_builds_keep_icon_tree_shaking() {
    for path in [
        "scripts/build-flutter.sh",
        "scripts/build-apple-ci.sh",
        ".github/workflows/build.yml",
        "packaging/aur/devinorium/PKGBUILD",
        "packaging/aur/devinorium-git/PKGBUILD",
        "packaging/aur/devinorium-server/PKGBUILD",
        "packaging/aur/devinorium-server-git/PKGBUILD",
    ] {
        let contents = fs::read_to_string(path).expect("failed to read build file");
        assert!(
            !contents.contains("--no-tree-shake-icons"),
            "{path} disables icon tree-shaking"
        );
    }

    let docs = fs::read_to_string("docs/deployment.md").expect("failed to read deployment docs");
    assert!(docs.contains("icon tree-shaking"));
    assert!(docs.contains("--no-tree-shake-icons"));
}

#[test]
fn linux_webview_dependencies_are_installed_and_packaged() {
    let workflow =
        fs::read_to_string(".github/workflows/build.yml").expect("failed to read workflow");
    assert!(workflow.contains("libwebkit2gtk-4.1-dev"));
    assert!(workflow.contains("libpipewire-0.3-dev"));
    assert!(workflow.contains("Depends: libgtk-3-0, libwebkit2gtk-4.1-0, libepoxy0, git"));
    for dependency in ["libxkbcommon0", "libgbm1", "libwayland-client0", "libxcb1"] {
        assert!(workflow.contains(dependency), "missing {dependency}");
    }

    let rpm = fs::read_to_string("scripts/build-rpm.sh").expect("failed to read rpm script");
    assert!(rpm.contains("Requires: webkit2gtk4.1"));
    for path in [
        "packaging/aur/devinorium/PKGBUILD",
        "packaging/aur/devinorium-git/PKGBUILD",
    ] {
        let contents = fs::read_to_string(path).expect("failed to read PKGBUILD");
        assert!(
            contents.contains("depends=('gtk3' 'webkit2gtk-4.1'"),
            "missing webkit dependency in {path}"
        );
    }
}

#[test]
fn frontend_ci_uploads_golden_failure_output() {
    let workflow = ci_contents();
    assert!(workflow.contains("name: golden-test-failures"));
    assert!(workflow.contains("path: flutter/test/failures"));
    assert!(workflow.contains("if-no-files-found: ignore"));
}

#[test]
fn full_platform_builds_are_limited_to_version_releases() {
    let workflow =
        fs::read_to_string(".github/workflows/build.yml").expect("failed to read workflow");
    assert!(workflow.contains("        default: false\n      create_release:"));
    assert!(workflow.contains(
        r#"elif [[ "${{ github.ref }}" =~ ^refs/tags/v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then"#
    ));
    assert!(workflow.contains(r#"if [ "${{ inputs.create_release }}" = "true" ]; then"#));
    assert!(!workflow.contains("schedule:"));
    assert!(!workflow.contains("cron:"));
}

#[test]
fn merge_request_pipelines_only_build_the_server_target() {
    let gitlab = fs::read_to_string(".gitlab-ci.yml").expect("failed to read GitLab CI");
    assert!(gitlab.contains(
        r#"bash scripts/trigger-github-build.sh "$CI_MERGE_REQUEST_SOURCE_BRANCH_NAME" false false "$CI_COMMIT_SHA""#
    ));
    let trigger = fs::read_to_string("scripts/trigger-github-build.sh")
        .expect("failed to read GitHub trigger script");
    assert!(trigger.contains(r#"BUILD_ALL="${2:-false}""#));
}

#[test]
fn builds_start_immediately_but_releases_still_require_verification() {
    let workflow = ci_contents();
    assert!(workflow.contains("needs: [setup]"));
    assert_eq!(
        workflow
            .matches(
                "needs: [setup, build, verify-backend, verify-backend-windows, verify-frontend, validate-packaging]"
            )
            .count(),
        1
    );
    assert!(workflow.contains("needs['verify-backend'].result == 'success'"));
    assert!(workflow.contains("needs['verify-backend-windows'].result == 'success'"));
    assert!(workflow.contains("needs['verify-frontend'].result == 'success'"));
}

#[test]
fn signed_flatpak_builds_and_repository_cover_both_linux_architectures() {
    let workflow =
        fs::read_to_string(".github/workflows/build.yml").expect("failed to read workflow");
    for required in [
        "flatpak-builder",
        "org.gnome.Platform//51",
        "FLATPAK_GPG_PRIVATE_KEY",
        "scripts/build-flatpak.sh",
        "devinorium-linux-x86_64.flatpak",
        "devinorium-linux-arm64.flatpak",
        "scripts/build-flatpak-repo.sh",
        "devinorium-flatpak-repo.tar.gz",
    ] {
        assert!(workflow.contains(required), "missing {required}");
    }

    let manifest = fs::read_to_string("packaging/flatpak/gitlab.openlyst.devinorium.yml")
        .expect("failed to read Flatpak manifest");
    for required in [
        "app-id: gitlab.openlyst.devinorium",
        "runtime: org.gnome.Platform",
        "runtime-version: '51'",
        "branch: stable",
        "path: app",
        "dest: app",
        "--filesystem=host",
    ] {
        assert!(manifest.contains(required), "missing {required}");
    }

    let builder = fs::read_to_string("scripts/build-flatpak.sh")
        .expect("failed to read Flatpak build script");
    let repo_builder = fs::read_to_string("scripts/build-flatpak-repo.sh")
        .expect("failed to read Flatpak repository script");
    for script in [builder, repo_builder] {
        assert!(script.contains("--collection-id=\"com.gitlab.httpanimations.devinorium\""));
    }

    let gitlab = fs::read_to_string(".gitlab-ci.yml").expect("failed to read GitLab CI");
    assert!(gitlab.contains("devinorium-flatpak-repo.tar.gz"));
    assert!(gitlab.contains("public/flatpak/repo/summary"));

    let readme = fs::read_to_string("README.md").expect("failed to read README");
    assert!(readme.contains("flatpak remote-add"));
    assert!(readme.contains("EDFE06EBDDA5973008E01CC69D23170822EDF465"));

    let landing = fs::read_to_string("landing/index.html").expect("failed to read landing page");
    assert!(landing.contains("devinorium.flatpakrepo"));
    assert!(landing.contains("flatpak install --user devinorium"));
}

#[test]
fn backend_ci_checks_windows_compilation() {
    let workflow = ci_contents();
    assert!(workflow.contains("verify-backend-windows:"));
    assert!(workflow.contains("name: Verify Windows backend compilation"));
    assert!(workflow.contains("runs-on: windows-latest"));
    assert!(workflow.contains("run: cargo check --locked"));
}

#[test]
fn apple_job_outputs_every_apple_artifact() {
    let workflow = ci_contents();
    for artifact in [
        "devinorium-server-macos-arm64",
        "devinorium-macos-arm64.zip",
        "devinorium-macos-arm64.dmg",
        "devinorium-ios-arm64-unsigned.ipa",
    ] {
        assert!(workflow.contains(artifact), "missing {artifact}");
    }
    assert!(workflow.contains("Expected Apple artifact"));
}

#[test]
fn stable_releases_ship_simple_installers_without_nightly_assets() {
    let workflow =
        fs::read_to_string(".github/workflows/build.yml").expect("failed to read workflow");
    assert!(!workflow.contains("nightly"));
    assert!(workflow.contains("cp install.sh install.ps1 release-assets/"));
    assert!(workflow.contains("sha256sum * > ../SHA256SUMS.txt"));
    for artifact in [
        "devinorium-server-linux-x86_64",
        "devinorium-server-linux-arm64",
        "devinorium-server-windows-x86_64.exe",
        "devinorium-server-windows-arm64.exe",
    ] {
        assert!(workflow.contains(artifact), "missing {artifact}");
    }
    assert!(workflow.contains("server_asset macos-arm64"));

    let sh = fs::read_to_string("install.sh").expect("failed to read install.sh");
    let ps1 = fs::read_to_string("install.ps1").expect("failed to read install.ps1");
    assert!(sh.contains("/-/releases/permalink/latest/downloads"));
    assert!(ps1.contains("/-/releases/permalink/latest/downloads"));
    assert!(sh.contains("devinorium-server-linux-x86_64"));
    assert!(sh.contains("devinorium-server-linux-arm64"));
    assert!(sh.contains("devinorium-server-macos-arm64"));
    assert!(ps1.contains("devinorium-server-windows-x86_64.exe"));
    assert!(ps1.contains("devinorium-server-windows-arm64.exe"));
    assert!(sh.contains("SHA256SUMS.txt"));
    assert!(ps1.contains("SHA256SUMS.txt"));
    assert!(sh.contains("--data-dir"));
    assert!(ps1.contains("--data-dir"));
    assert!(sh.contains("XDG_DATA_HOME/devinorium-server"));
    assert!(sh.contains(".local/share/devinorium-server"));
    assert!(sh.contains("server_binary=\"$bin_dir/devinorium-server\""));
    assert!(sh.contains("legacy_binary=\"$bin_dir/devinorium\""));
    assert!(sh.contains("mv -f \"$bin_dir/.devinorium-server.new\" \"$server_binary\""));
    assert!(sh.contains("ExecStart=\"$server_binary\" --data-dir \"$data_dir\" --host 0.0.0.0"));
    assert!(sh.contains("nohup \"$server_binary\" --data-dir \"$data_dir\" --host 0.0.0.0"));
    assert!(ps1.contains("'--host', '0.0.0.0'"));
    assert!(sh.contains("legacy_backup=\"$data_dir/devinorium-server-legacy\""));
    assert!(sh.contains("mv -f \"$legacy_binary\" \"$legacy_backup\""));
    assert!(sh.contains("run devinorium-server from a terminal"));
    assert!(!sh.contains("mv -f \"$bin_dir/.devinorium.new\" \"$bin_dir/devinorium\""));
    assert!(sh.contains("legacy_data_dir"));
    assert!(sh.contains("devinorium.db-wal"));
    assert!(sh.contains("state_file.migrate-copy"));
    assert!(sh.contains("[ -z \"${DEVINORIUM_DATA_DIR:-}\" ]"));
    assert!(!sh.contains("data_dir=$legacy_data_dir"));
    assert!(ps1.contains("Join-Path $env:LOCALAPPDATA 'devinorium-server'"));
    assert!(ps1.contains("LegacyDataDir"));
    assert!(ps1.contains("devinorium.db-wal"));
    assert!(ps1.contains("migrate-copy"));
    assert!(!ps1.contains("$DataDir = $LegacyDataDir"));
}

#[cfg(unix)]
#[test]
fn posix_installer_has_valid_shell_syntax() {
    let status = std::process::Command::new("sh")
        .arg("-n")
        .arg("install.sh")
        .status()
        .expect("failed to syntax-check install.sh");
    assert!(status.success());
}

#[cfg(target_os = "linux")]
#[test]
fn linux_installer_renames_command_and_migrates_legacy_server() {
    use std::os::unix::fs::PermissionsExt;
    use std::process::Command;

    let temp = tempfile::tempdir().unwrap();
    let mock_bin = temp.path().join("mock-bin");
    let bin_dir = temp.path().join("bin");
    fs::create_dir_all(&mock_bin).unwrap();
    fs::create_dir_all(&bin_dir).unwrap();

    let fake_server = temp.path().join("fake-server");
    fs::write(&fake_server, b"fake devinorium server\n").unwrap();
    fs::write(bin_dir.join("devinorium"), b"legacy server\n").unwrap();

    let curl = mock_bin.join("curl");
    fs::write(
        &curl,
        r#"#!/bin/sh
out=''
url=''
while [ "$#" -gt 0 ]; do
  case "$1" in
    -o)
      shift
      out=$1
      ;;
    http://*|https://*)
      url=$1
      ;;
  esac
  shift
done
case "$url" in
  */healthz)
    exit 0
    ;;
  */SHA256SUMS.txt)
    sum=$(sha256sum "$FAKE_SERVER" | awk '{ print $1 }')
    {
      printf '%s  devinorium-server-linux-x86_64\n' "$sum"
      printf '%s  devinorium-server-linux-arm64\n' "$sum"
      printf '%s  devinorium-server-macos-arm64\n' "$sum"
    } > "$out"
    ;;
  *)
    cat "$FAKE_SERVER" > "$out"
    ;;
esac
"#,
    )
    .unwrap();
    let systemctl = mock_bin.join("systemctl");
    fs::write(&systemctl, "#!/bin/sh\nexit 0\n").unwrap();
    let loginctl = mock_bin.join("loginctl");
    fs::write(&loginctl, "#!/bin/sh\nexit 0\n").unwrap();
    for executable in [&curl, &systemctl, &loginctl] {
        let mut permissions = fs::metadata(executable).unwrap().permissions();
        permissions.set_mode(0o755);
        fs::set_permissions(executable, permissions).unwrap();
    }

    let original_path = std::env::var_os("PATH").unwrap_or_default();
    let path = std::env::join_paths(
        std::iter::once(mock_bin).chain(std::env::split_paths(&original_path)),
    )
    .unwrap();
    let output = Command::new("sh")
        .arg("install.sh")
        .env("HOME", temp.path())
        .env("DEVINORIUM_INSTALL_DIR", &bin_dir)
        .env("XDG_DATA_HOME", temp.path().join("xdg"))
        .env("FAKE_SERVER", &fake_server)
        .env("PATH", path)
        .output()
        .expect("failed to run install.sh");
    let stdout = String::from_utf8_lossy(&output.stdout);
    let stderr = String::from_utf8_lossy(&output.stderr);
    assert!(
        output.status.success(),
        "installer failed\nstdout: {stdout}\nstderr: {stderr}"
    );

    let installed = bin_dir.join("devinorium-server");
    assert_eq!(fs::read(&installed).unwrap(), b"fake devinorium server\n");
    assert!(!bin_dir.join("devinorium").exists());
    assert_eq!(
        fs::read(
            temp.path()
                .join("xdg/devinorium-server/devinorium-server-legacy")
        )
        .unwrap(),
        b"legacy server\n"
    );
    assert!(stdout.contains(&format!("Installed {}", installed.display())));
    assert!(stdout.contains("does not shadow the desktop client"));

    let unit =
        fs::read_to_string(temp.path().join(".config/systemd/user/devinorium.service")).unwrap();
    assert!(unit.contains(&format!("ExecStart=\"{}\" --data-dir", installed.display())));
    assert!(unit.contains("--host 0.0.0.0"));
    assert!(!unit.contains("/devinorium\" --data-dir"));
}

#[test]
fn env_file_packaging_is_removed() {
    for path in [
        "packaging/aur/devinorium-server/PKGBUILD",
        "packaging/aur/devinorium-server-git/PKGBUILD",
        "packaging/aur/files/devinorium.service",
        "scripts/aur-publish.sh",
        "Dockerfile",
        "docker-compose.yml",
    ] {
        let contents = fs::read_to_string(path).expect("failed to read packaging file");
        assert!(
            !contents.contains("devinorium.env"),
            "{path} still references devinorium.env"
        );
        assert!(
            !contents.contains("EnvironmentFile"),
            "{path} still uses EnvironmentFile"
        );
    }
}

#[cfg(unix)]
#[test]
fn apple_script_produces_all_artifacts_with_mocked_tools() {
    use std::os::unix::fs::PermissionsExt;
    use std::process::Command;

    let temp = tempfile::tempdir().unwrap();
    let project = temp.path().join("project");
    let fakebin = temp.path().join("fakebin");
    fs::create_dir_all(project.join("scripts")).unwrap();
    fs::create_dir_all(project.join("flutter")).unwrap();
    fs::create_dir_all(project.join("frontend/dist")).unwrap();
    fs::create_dir_all(&fakebin).unwrap();
    fs::write(
        project.join("frontend/dist/index.html"),
        "<html>placeholder</html>",
    )
    .unwrap();
    for script in ["build-apple-ci.sh", "build-flutter.sh", "bundle-server.sh"] {
        fs::copy(
            format!("scripts/{script}"),
            project.join("scripts").join(script),
        )
        .unwrap();
    }

    let write_tool = |name: &str, contents: &str| {
        let path = fakebin.join(name);
        fs::write(&path, contents).unwrap();
        let mut permissions = fs::metadata(&path).unwrap().permissions();
        permissions.set_mode(0o755);
        fs::set_permissions(&path, permissions).unwrap();
    };
    write_tool(
        "flutter",
        r#"#!/usr/bin/env bash
set -euo pipefail
case "${1:-}" in
  config|pub|clean) exit 0 ;;
  build)
    case "${2:-}" in
      web)
        rm -rf build/web
        mkdir -p build/web/icons
        echo '<html>web</html>' > build/web/index.html
        echo '{}' > build/web/manifest.json
        echo wasm > build/web/main.dart.wasm
        echo mjs > build/web/main.dart.mjs
        echo js > build/web/main.dart.js
        ;;
      ios)
        mkdir -p build/ios/iphoneos/Runner.app
        touch build/ios/iphoneos/Runner.app/Runner
        ;;
      macos)
        mkdir -p build/macos/Build/Products/Release/Devinorium.app/Contents/MacOS
        touch build/macos/Build/Products/Release/Devinorium.app/Contents/MacOS/devinorium_frontend
        ;;
    esac
    ;;
esac
"#,
    );
    write_tool(
        "dart",
        r#"#!/usr/bin/env bash
set -euo pipefail
if [ "${1:-}" = "compile" ] && [ "${2:-}" = "exe" ]; then
  out=""
  while [ $# -gt 0 ]; do
    if [ "$1" = "-o" ]; then
      out="$2"
      shift 2
    else
      shift
    fi
  done
  [ -n "$out" ]
  mkdir -p "$(dirname "$out")"
  printf '#!/usr/bin/env bash\nexit 0\n' > "$out"
  chmod +x "$out"
fi
"#,
    );
    write_tool(
        "cargo",
        r#"#!/usr/bin/env bash
set -euo pipefail
case "${1:-}" in
  build)
    mkdir -p target/release
    cp frontend/dist/index.html target/release/devinorium
    chmod +x target/release/devinorium
    ;;
  clean)
    rm -rf target/release
    ;;
esac
"#,
    );
    write_tool("codesign", "#!/usr/bin/env bash\nexit 0\n");
    write_tool(
        "hdiutil",
        "#!/usr/bin/env bash\nset -euo pipefail\ntouch \"${!#}\"\n",
    );

    let path = format!(
        "{}:{}",
        fakebin.display(),
        std::env::var("PATH").unwrap_or_default()
    );
    let output = Command::new("bash")
        .arg(project.join("scripts/build-apple-ci.sh"))
        .current_dir(&project)
        .env("VERSION", "1.0.0")
        .env("BUILD_NUMBER", "1")
        .env("PATH", path)
        .output()
        .unwrap();
    assert!(
        output.status.success(),
        "stdout:\n{}\nstderr:\n{}",
        String::from_utf8_lossy(&output.stdout),
        String::from_utf8_lossy(&output.stderr)
    );

    for artifact in [
        "artifacts/devinorium-server-macos-arm64",
        "artifacts/devinorium-macos-arm64.zip",
        "artifacts/devinorium-macos-arm64.dmg",
        "artifacts/devinorium-ios-arm64-unsigned.ipa",
    ] {
        assert!(project.join(artifact).exists(), "missing {artifact}");
    }
    let standalone =
        fs::read_to_string(project.join("artifacts/devinorium-server-macos-arm64")).unwrap();
    assert!(standalone.contains("<html>web</html>"));
    let bundled = fs::read_to_string(
        project.join(".apple-ci/macos/build/macos/Build/Products/Release/Devinorium.app/Contents/MacOS/server/devinorium"),
    )
    .unwrap();
    assert!(bundled.contains("<html>web</html>"));
    assert!(project
        .join(".apple-ci/macos/build/macos/Build/Products/Release/Devinorium.app/Contents/MacOS/devinorium-tui")
        .exists());
}

#[test]
fn gitlab_pages_deploys_the_landing_page_instead_of_openlyst() {
    let gitlab = fs::read_to_string(".gitlab-ci.yml").expect("failed to read GitLab CI");
    assert!(gitlab.contains("pages:\n  stage: deploy\n  tags: [linux-truenas]"));
    assert!(gitlab.contains("- cp -a landing/. public/"));
    assert!(gitlab.contains("paths:\n      - public"));
    assert!(!gitlab.contains("openlyst-release-trigger"));
    assert!(!gitlab.contains("OPENLYST_TRIGGER_TOKEN"));
    assert!(!gitlab.contains("openlyst.ink"));
}

#[test]
fn landing_page_is_self_contained_localized_and_animated() {
    let html = fs::read_to_string("landing/index.html").expect("failed to read landing HTML");
    let css = fs::read_to_string("landing/styles.css").expect("failed to read landing CSS");
    let js = fs::read_to_string("landing/app.js").expect("failed to read landing JavaScript");
    assert!(html.contains(r#"<link rel="stylesheet" href="styles.css">"#));
    assert!(html.contains(r#"<script src="app.js" defer></script>"#));
    assert!(html.contains(r#"value="dark""#));
    assert!(!html.contains(r#"value="oled""#));
    assert!(!html.contains("eyebrow"));
    assert!(html.contains("client-downloads"));
    assert!(html.contains("server-downloads"));
    assert!(html.contains("assets/devin-mono.png"));
    assert!(html.contains("m23.6004 9.5927"));
    for language in ["en", "zh", "ru", "ga"] {
        assert!(html.contains(&format!(r#"value="{language}""#)));
    }
    assert!(css.contains("@keyframes caret"));
    assert!(!css.contains("@keyframes marquee"));
    assert!(!css.contains("backdrop-filter"));
    assert!(css.contains("prefers-reduced-motion"));
    assert!(js.contains("IntersectionObserver"));
    assert!(js.contains("gitlab.com/api/v4/projects"));
    assert!(js.contains("devinorium-theme"));
    assert!(js.contains("assetInfo"));
    assert!(js.contains("server-linux"));
    assert!(!js.contains("setupConstellation"));

    let block_pattern = regex::Regex::new(r"(?s)  (en|zh|ru|ga): \{(.*?)\n  \}").unwrap();
    let key_pattern = regex::Regex::new(r#""([^"]+)":"#).unwrap();
    let mut key_sets = Vec::new();
    for capture in block_pattern.captures_iter(&js) {
        let keys = key_pattern
            .captures_iter(&capture[2])
            .map(|key| key[1].to_string())
            .collect::<std::collections::BTreeSet<_>>();
        key_sets.push((capture[1].to_string(), keys));
    }
    assert_eq!(key_sets.len(), 4);
    let english = &key_sets[0].1;
    for (language, keys) in &key_sets[1..] {
        assert_eq!(keys, english, "translation keys differ for {language}");
    }

    for asset in [
        "landing/assets/desktop.webp",
        "landing/assets/mobile-sidebar.webp",
        "landing/assets/mobile-thread.webp",
        "landing/assets/mobile-editor.webp",
        "landing/assets/icon.svg",
        "landing/assets/devin-mono.png",
        "landing/assets/opencode.svg",
        "landing/assets/codex.svg",
        "landing/assets/grok.svg",
        "landing/assets/gemini.svg",
        "landing/assets/agy.png",
        "landing/assets/platforms/linux.svg",
        "landing/assets/platforms/windows.svg",
        "landing/assets/platforms/macos.svg",
        "landing/assets/platforms/android.svg",
        "landing/assets/platforms/ios.svg",
    ] {
        assert!(fs::metadata(asset).is_ok(), "missing {asset}");
    }
}
