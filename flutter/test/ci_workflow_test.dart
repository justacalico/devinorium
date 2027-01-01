import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String ciContents() {
  final workflow = File('../.github/workflows/build.yml').readAsStringSync();
  final apple = File('../scripts/build-apple-ci.sh').readAsStringSync();
  return '$workflow\n$apple';
}

void main() {
  test('Apple targets are consolidated on a pinned macOS runner', () {
    final contents = ciContents();
    expect(
      contents,
      contains('{"target":"apple","os":"macos-15","flutter_arch":"arm64"}'),
    );
    expect(contents, isNot(contains('{"target":"server-macos"')));
    expect(contents, isNot(contains('{"target":"macos"')));
    expect(contents, isNot(contains('{"target":"ios"')));
    expect(contents, isNot(contains('macos-latest')));
    expect(contents, contains('run: bash scripts/build-apple-ci.sh'));
  });

  test('Full platform builds are limited to version releases', () {
    final workflow = File('../.github/workflows/build.yml').readAsStringSync();
    expect(workflow, contains('        default: false\n      create_release:'));
    expect(
      workflow,
      contains(
        r'elif [[ "${{ github.ref }}" =~ ^refs/tags/v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then',
      ),
    );
    expect(
      workflow,
      contains(r'if [ "${{ inputs.create_release }}" = "true" ]; then'),
    );
    expect(workflow, isNot(contains('schedule:')));
    expect(workflow, isNot(contains('cron:')));
  });

  test('Merge request pipelines only build the server target', () {
    final gitlab = File('../.gitlab-ci.yml').readAsStringSync();
    expect(
      gitlab,
      contains(
        r'bash scripts/trigger-github-build.sh "$CI_MERGE_REQUEST_SOURCE_BRANCH_NAME" false false "$CI_COMMIT_SHA"',
      ),
    );
    final trigger = File(
      '../scripts/trigger-github-build.sh',
    ).readAsStringSync();
    expect(trigger, contains(r'BUILD_ALL="${2:-false}"'));
  });

  test('Linux webview dependencies are installed and packaged', () {
    final workflow = File('../.github/workflows/build.yml').readAsStringSync();
    expect(workflow, contains('libwebkit2gtk-4.1-dev'));
    expect(
      workflow,
      contains('Depends: libgtk-3-0, libwebkit2gtk-4.1-0, libepoxy0, git'),
    );

    final rpm = File('../scripts/build-rpm.sh').readAsStringSync();
    expect(rpm, contains('Requires: webkit2gtk4.1'));
    for (final path in [
      '../packaging/aur/devinorium/PKGBUILD',
      '../packaging/aur/devinorium-git/PKGBUILD',
    ]) {
      final contents = File(path).readAsStringSync();
      expect(
        contents,
        contains("depends=('gtk3' 'webkit2gtk-4.1'"),
        reason: 'missing webkit dependency in $path',
      );
    }
  });

  test('macOS deployment target supports the native webview', () {
    final project = File(
      'macos/Runner.xcodeproj/project.pbxproj',
    ).readAsStringSync();
    expect(project, isNot(contains('MACOSX_DEPLOYMENT_TARGET = 10.15;')));
    expect(
      'MACOSX_DEPLOYMENT_TARGET = 11.0;'.allMatches(project).length,
      greaterThanOrEqualTo(3),
    );
  });

  test('Builds start immediately but releases still require verification', () {
    final contents = ciContents();
    expect(contents, contains('needs: [setup]'));
    expect(
      'needs: [setup, build, verify-backend, verify-backend-windows, verify-frontend, validate-packaging]'
          .allMatches(contents)
          .length,
      1,
    );
    expect(contents, contains("needs['verify-backend'].result == 'success'"));
    expect(
      contents,
      contains("needs['verify-backend-windows'].result == 'success'"),
    );
    expect(contents, contains("needs['verify-frontend'].result == 'success'"));
  });

  test(
    'Signed Flatpak builds and repository cover both Linux architectures',
    () {
      final workflow = File(
        '../.github/workflows/build.yml',
      ).readAsStringSync();
      for (final required in [
        'flatpak-builder',
        'org.gnome.Platform//51',
        'FLATPAK_GPG_PRIVATE_KEY',
        'scripts/build-flatpak.sh',
        'devinorium-linux-x86_64.flatpak',
        'devinorium-linux-arm64.flatpak',
        'scripts/build-flatpak-repo.sh',
        'devinorium-flatpak-repo.tar.gz',
      ]) {
        expect(workflow, contains(required), reason: 'missing $required');
      }

      final manifest = File(
        '../packaging/flatpak/gitlab.openlyst.devinorium.yml',
      ).readAsStringSync();
      for (final required in [
        'app-id: gitlab.openlyst.devinorium',
        'runtime: org.gnome.Platform',
        "runtime-version: '51'",
        'branch: stable',
        '--filesystem=host',
      ]) {
        expect(manifest, contains(required), reason: 'missing $required');
      }

      final gitlab = File('../.gitlab-ci.yml').readAsStringSync();
      expect(gitlab, contains('devinorium-flatpak-repo.tar.gz'));
      expect(gitlab, contains('public/flatpak/repo/summary'));

      final readme = File('../README.md').readAsStringSync();
      expect(readme, contains('flatpak remote-add'));
      expect(readme, contains('EDFE06EBDDA5973008E01CC69D23170822EDF465'));

      final landing = File('../landing/index.html').readAsStringSync();
      expect(landing, contains('devinorium.flatpakrepo'));
      expect(landing, contains('flatpak install --user devinorium'));
    },
  );

  test('Backend CI checks Windows compilation', () {
    final contents = ciContents();
    expect(contents, contains('verify-backend-windows:'));
    expect(contents, contains('name: Verify Windows backend compilation'));
    expect(contents, contains('runs-on: windows-latest'));
    expect(contents, contains('run: cargo check --locked'));
  });

  test('Apple job outputs every Apple artifact', () {
    final contents = ciContents();
    for (final artifact in [
      'devinorium-server-macos-arm64',
      'devinorium-macos-arm64.zip',
      'devinorium-macos-arm64.dmg',
      'devinorium-ios-arm64-unsigned.ipa',
    ]) {
      expect(contents, contains(artifact), reason: 'missing $artifact');
    }
    expect(contents, contains('Expected Apple artifact'));
  });
  test('stable releases ship simple installers without nightly assets', () {
    final workflow = File('../.github/workflows/build.yml').readAsStringSync();
    expect(workflow, isNot(contains('nightly')));
    expect(workflow, contains('cp install.sh install.ps1 release-assets/'));
    expect(workflow, contains('sha256sum * > ../SHA256SUMS.txt'));
    for (final artifact in [
      'devinorium-server-linux-x86_64',
      'devinorium-server-linux-arm64',
      'devinorium-server-windows-x86_64.exe',
      'devinorium-server-windows-arm64.exe',
    ]) {
      expect(workflow, contains(artifact), reason: 'missing $artifact');
    }
    expect(workflow, contains('server_asset macos-arm64'));

    final sh = File('../install.sh').readAsStringSync();
    final ps1 = File('../install.ps1').readAsStringSync();
    for (final script in [sh, ps1]) {
      expect(script, contains('/-/releases/permalink/latest/downloads'));
      expect(script, contains('SHA256SUMS.txt'));
      expect(script, contains('--data-dir'));
    }
    expect(sh, contains('devinorium-server-linux-x86_64'));
    expect(sh, contains('devinorium-server-linux-arm64'));
    expect(sh, contains('devinorium-server-macos-arm64'));
    expect(ps1, contains('devinorium-server-windows-x86_64.exe'));
    expect(ps1, contains('devinorium-server-windows-arm64.exe'));
    expect(sh, contains('XDG_DATA_HOME/devinorium-server'));
    expect(sh, contains('.local/share/devinorium-server'));
    expect(sh, contains(r'server_binary="$bin_dir/devinorium-server"'));
    expect(sh, contains(r'legacy_binary="$bin_dir/devinorium"'));
    expect(
      sh,
      contains(r'mv -f "$bin_dir/.devinorium-server.new" "$server_binary"'),
    );
    expect(sh, contains(r'ExecStart="$server_binary" --data-dir "$data_dir"'));
    expect(sh, contains(r'nohup "$server_binary" --data-dir "$data_dir"'));
    expect(sh, contains(r'legacy_backup="$data_dir/devinorium-server-legacy"'));
    expect(sh, contains(r'mv -f "$legacy_binary" "$legacy_backup"'));
    expect(sh, contains('run devinorium-server from a terminal'));
    expect(
      sh,
      isNot(
        contains(r'mv -f "$bin_dir/.devinorium.new" "$bin_dir/devinorium"'),
      ),
    );
    expect(sh, contains('legacy_data_dir'));
    expect(sh, contains('devinorium.db-wal'));
    expect(sh, contains('state_file.migrate-copy'));
    expect(sh, contains(r'[ -z "${DEVINORIUM_DATA_DIR:-}" ]'));
    expect(sh, isNot(contains('data_dir=\$legacy_data_dir')));
    expect(ps1, contains("Join-Path \$env:LOCALAPPDATA 'devinorium-server'"));
    expect(ps1, contains('LegacyDataDir'));
    expect(ps1, contains('devinorium.db-wal'));
    expect(ps1, contains('migrate-copy'));
    expect(ps1, isNot(contains('\$DataDir = \$LegacyDataDir')));
  });

  test('env file packaging is removed', () {
    for (final path in [
      '../packaging/aur/devinorium-server/PKGBUILD',
      '../packaging/aur/devinorium-server-git/PKGBUILD',
      '../packaging/aur/files/devinorium.service',
      '../scripts/aur-publish.sh',
      '../Dockerfile',
      '../docker-compose.yml',
    ]) {
      final contents = File(path).readAsStringSync();
      expect(
        contents,
        isNot(contains('devinorium.env')),
        reason: '$path still references devinorium.env',
      );
      expect(
        contents,
        isNot(contains('EnvironmentFile')),
        reason: '$path still uses EnvironmentFile',
      );
    }
  });
  test('GitLab Pages deploys the landing page instead of Openlyst', () {
    final gitlab = File('../.gitlab-ci.yml').readAsStringSync();
    expect(
      gitlab,
      contains('pages:\n  stage: deploy\n  tags: [linux-truenas]'),
    );
    expect(gitlab, contains('- cp -a landing/. public/'));
    expect(gitlab, contains('paths:\n      - public'));
    expect(gitlab, isNot(contains('openlyst-release-trigger')));
    expect(gitlab, isNot(contains('OPENLYST_TRIGGER_TOKEN')));
    expect(gitlab, isNot(contains('openlyst.ink')));
  });

  test('Landing page is self-contained localized and animated', () {
    final html = File('../landing/index.html').readAsStringSync();
    final css = File('../landing/styles.css').readAsStringSync();
    final js = File('../landing/app.js').readAsStringSync();
    expect(html, contains('<link rel="stylesheet" href="styles.css">'));
    expect(html, contains('<script src="app.js" defer></script>'));
    expect(html, contains('value="dark"'));
    expect(html, isNot(contains('value="oled"')));
    expect(html, isNot(contains('eyebrow')));
    expect(html, contains('client-downloads'));
    expect(html, contains('server-downloads'));
    expect(html, contains('assets/devin-mono.png'));
    expect(html, contains('m23.6004 9.5927'));
    for (final language in ['en', 'zh', 'ru', 'ga']) {
      expect(html, contains('value="$language"'));
    }
    expect(css, contains('@keyframes caret'));
    expect(css, isNot(contains('@keyframes marquee')));
    expect(css, isNot(contains('backdrop-filter')));
    expect(css, contains('prefers-reduced-motion'));
    expect(js, contains('IntersectionObserver'));
    expect(js, contains('gitlab.com/api/v4/projects'));
    expect(js, contains('devinorium-theme'));
    expect(js, contains('assetInfo'));
    expect(js, contains('server-linux'));
    expect(js, isNot(contains('setupConstellation')));

    final blockPattern = RegExp(
      r'  (en|zh|ru|ga): \{(.*?)\n  \}',
      dotAll: true,
    );
    final keyPattern = RegExp(r'"([^"]+)":');
    final keySets = <String, Set<String>>{};
    for (final match in blockPattern.allMatches(js)) {
      keySets[match.group(1)!] = keyPattern
          .allMatches(match.group(2)!)
          .map((key) => key.group(1)!)
          .toSet();
    }
    expect(keySets, hasLength(4));
    for (final language in ['zh', 'ru', 'ga']) {
      expect(keySets[language], keySets['en'], reason: language);
    }

    for (final asset in [
      'landing/assets/desktop.webp',
      'landing/assets/mobile-sidebar.webp',
      'landing/assets/mobile-thread.webp',
      'landing/assets/mobile-editor.webp',
      'landing/assets/icon.svg',
      'landing/assets/devin-mono.png',
      'landing/assets/opencode.svg',
      'landing/assets/codex.svg',
      'landing/assets/grok.svg',
      'landing/assets/gemini.svg',
      'landing/assets/agy.png',
      'landing/assets/platforms/linux.svg',
      'landing/assets/platforms/windows.svg',
      'landing/assets/platforms/macos.svg',
      'landing/assets/platforms/android.svg',
      'landing/assets/platforms/ios.svg',
    ]) {
      expect(File('../$asset').existsSync(), isTrue, reason: 'missing $asset');
    }
  });
}
