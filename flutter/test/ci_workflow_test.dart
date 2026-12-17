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

  test('Builds start immediately but releases still require verification', () {
    final contents = ciContents();
    expect(contents, contains('needs: [setup]'));
    expect(
      'needs: [setup, build, verify-backend, verify-frontend]'
          .allMatches(contents)
          .length,
      2,
    );
    expect(contents, contains("needs['verify-backend'].result == 'success'"));
    expect(contents, contains("needs['verify-frontend'].result == 'success'"));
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
}
