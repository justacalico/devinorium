import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Maven mirror init script is discoverable and wired', () {
    const scriptPath = '../.github/gradle/maven-central-mirror.init.gradle';
    expect(scriptPath, endsWith('.init.gradle'));

    final script = File(scriptPath).readAsStringSync();
    expect(
      script,
      contains('https://maven-central.storage-download.googleapis.com/maven2/'),
    );
    expect(script, contains('https://repo.maven.apache.org/maven2/'));

    final workflow = File('../.github/workflows/build.yml').readAsStringSync();
    const workflowScriptPath =
        '.github/gradle/maven-central-mirror.init.gradle';
    expect(
      workflow,
      contains('cp $workflowScriptPath "\$HOME/.gradle/init.d/"'),
    );
  });
}
