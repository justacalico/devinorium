import 'dart:io';

import 'package:devinorium_frontend/models/composer_mode.dart';
import 'package:devinorium_frontend/state/app_state.dart';
import 'package:devinorium_frontend/theme/theme.dart';
import 'package:devinorium_frontend/views/settings/topics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'goldens/golden_harness.dart';
import 'goldens/golden_scenarios.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final scenarios = buildGoldenScenarios();
  const themes = [
    BuiltInThemes.lightId,
    BuiltInThemes.darkId,
    BuiltInThemes.oledId,
  ];
  const languages = ['en', 'zh'];

  setUpAll(() async {
    installTolerantGoldenComparator();
    await loadGoldenFonts();
  });

  setUp(prepareGoldenTestEnvironment);

  for (final scenario in scenarios) {
    group(scenario.id, () {
      for (final theme in themes) {
        for (final language in languages) {
          testWidgets('$theme-$language', (tester) async {
            await pumpGoldenScenario(
              tester,
              scenario,
              themeId: theme,
              languageTag: language,
            );
          });
        }
      }
    });
  }

  group('scenario catalog', () {
    test('ids are unique', () {
      final ids = scenarios.map((scenario) => scenario.id).toList();
      expect(ids.toSet(), hasLength(ids.length));
    });

    test('golden directories match the catalog', () {
      final ids = scenarios.map((scenario) => scenario.id).toSet();
      final directories = Directory('test/goldens')
          .listSync()
          .whereType<Directory>()
          .map(
            (entry) =>
                entry.uri.pathSegments[entry.uri.pathSegments.length - 2],
          )
          .toSet();
      expect(directories, ids);
    });

    test('every settings topic has a scenario', () {
      final ids = scenarios.map((scenario) => scenario.id).toSet();
      for (final topic in SettingsTopic.values) {
        expect(ids, contains('settings-${topic.name}'));
      }
    });

    test('every dialog kind has a scenario', () {
      final ids = scenarios.map((scenario) => scenario.id).toSet();
      for (final dialog in DialogKind.values) {
        if (dialog == DialogKind.none) continue;
        if (dialog == DialogKind.permissionRequest) {
          expect(ids, contains('agents-permission-request'));
          continue;
        }
        final scenarioName = dialog.name.replaceAllMapped(
          RegExp(r'[A-Z]'),
          (match) => '-${match.group(0)!.toLowerCase()}',
        );
        expect(ids, contains('dialog-$scenarioName'));
      }
    });

    test('app modes and main pages are represented', () {
      final ids = scenarios.map((scenario) => scenario.id).toSet();
      expect(ids, contains('startup-loading'));
      expect(ids, contains('agents-conversation'));
      expect(ids, contains('editor-empty'));
      expect(ids, contains('settings-account'));
      expect(ids, contains('agents-connection-checking'));
      expect(ids, contains('agents-disconnected-error'));
    });

    test('every composer mode has a scenario', () {
      final ids = scenarios.map((scenario) => scenario.id).toSet();
      for (final mode in ComposerMode.values) {
        final scenarioId = switch (mode) {
          ComposerMode.code => 'agents-conversation',
          ComposerMode.plan => 'agents-composer-draft',
          ComposerMode.ask => 'agents-composer-ask-mode',
        };
        expect(ids, contains(scenarioId));
      }
    });
  });
}
