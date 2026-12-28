import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:devinorium_frontend/layout/layout_store.dart';
import 'package:devinorium_frontend/main.dart';
import 'package:devinorium_frontend/state/app_state.dart';
import 'package:devinorium_frontend/state/zoom_controller.dart';
import 'package:devinorium_frontend/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'golden_fixture.dart';

class TolerantGoldenFileComparator extends LocalFileComparator {
  TolerantGoldenFileComparator(
    super.testFile, {
    required this.precisionTolerance,
  });

  final double precisionTolerance;

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final result = await GoldenFileComparator.compareLists(
      imageBytes,
      await getGoldenBytes(golden),
    );
    final passed = result.passed || result.diffPercent <= precisionTolerance;
    if (passed) {
      result.dispose();
      return true;
    }
    final error = await generateFailureOutput(result, golden, basedir);
    result.dispose();
    throw FlutterError(error);
  }
}

void installTolerantGoldenComparator() {
  final testFile = Uri.file(
    p.join(Directory.current.path, 'test', 'golden_matrix_test.dart'),
  );
  goldenFileComparator = TolerantGoldenFileComparator(
    testFile,
    precisionTolerance: 0.002,
  );
}

typedef GoldenStateBuilder =
    AppState Function(GoldenApiService api, Locale locale);
typedef GoldenArrange =
    FutureOr<void> Function(AppState state, WidgetTester tester);

class GoldenScenario {
  const GoldenScenario({
    required this.id,
    required this.build,
    this.arrange,
    this.size = const Size(1440, 900),
    this.view = AppView.app,
  });

  final String id;
  final GoldenStateBuilder build;
  final GoldenArrange? arrange;
  final Size size;
  final AppView view;
}

class GoldenTestThemeProvider extends ThemeProvider {
  GoldenTestThemeProvider({required String themeId})
    : super(
        initialChoice: BuiltInThemeChoice(themeId),
        platformBrightness: themeId == BuiltInThemes.lightId
            ? Brightness.light
            : Brightness.dark,
      );
}

Future<void> loadGoldenFonts() async {
  final cjkBytes = rootBundle.load('assets/fonts/NotoSansSC-Regular.otf');
  final appLoader = FontLoader(AppFonts.cjkFamily)..addFont(cjkBytes);
  await appLoader.load();

  final materialFonts = _materialFontsDirectory();
  if (materialFonts == null) {
    throw StateError('Flutter material fonts directory not found');
  }
  Future<ByteData> artifactBytes(String name) async {
    final bytes = await File(p.join(materialFonts, name)).readAsBytes();
    return ByteData.view(bytes.buffer);
  }

  final robotoBytes = artifactBytes('Roboto-Regular.ttf');
  final roboto = FontLoader('Roboto')..addFont(robotoBytes);
  await roboto.load();
  final monospaceBytes = File(
    'assets/fonts/NotoSansMono-Regular.ttf',
  ).readAsBytes().then((bytes) => ByteData.sublistView(bytes));
  final monospace = FontLoader('monospace')..addFont(monospaceBytes);
  await monospace.load();
  final icons = FontLoader('MaterialIcons')
    ..addFont(artifactBytes('MaterialIcons-Regular.otf'));
  await icons.load();
}

String? _materialFontsDirectory() {
  final roots = <String>[?Platform.environment['FLUTTER_ROOT']];
  var directory = p.dirname(Platform.resolvedExecutable);
  for (var i = 0; i < 10; i++) {
    roots.add(directory);
    final parent = p.dirname(directory);
    if (parent == directory) break;
    directory = parent;
  }
  for (final root in roots) {
    final candidate = p.join(
      root,
      'bin',
      'cache',
      'artifacts',
      'material_fonts',
    );
    if (Directory(candidate).existsSync()) return candidate;
  }
  return null;
}

void prepareGoldenTestEnvironment() {
  SharedPreferences.setMockInitialValues({});
  PackageInfo.setMockInitialValues(
    appName: 'Devinorium',
    packageName: 'devinorium_frontend',
    version: '0.122.0',
    buildNumber: '122',
    buildSignature: '',
  );
}

Future<void> pumpGoldenScenario(
  WidgetTester tester,
  GoldenScenario scenario, {
  required String themeId,
  required String languageTag,
}) {
  return withClock(
    Clock.fixed(DateTime(2026, 1, 2, 12)),
    () => _pumpGoldenScenario(
      tester,
      scenario,
      themeId: themeId,
      languageTag: languageTag,
    ),
  );
}

Future<void> _pumpGoldenScenario(
  WidgetTester tester,
  GoldenScenario scenario, {
  required String themeId,
  required String languageTag,
}) async {
  tester.view.physicalSize = scenario.size;
  tester.view.devicePixelRatio = 1;
  tester.view.padding = FakeViewPadding.zero;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPadding);

  final api = GoldenApiService();
  final state = scenario.build(api, Locale(languageTag));
  state.setView(scenario.view);
  final themeProvider = GoldenTestThemeProvider(themeId: themeId);
  final zoomController = ZoomController();
  final layoutStore = LayoutStore();
  await layoutStore.load();

  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
    themeProvider.dispose();
    zoomController.dispose();
    layoutStore.dispose();
  });

  await tester.pumpWidget(
    DevinoriumApp(
      appState: state,
      themeProvider: themeProvider,
      zoomController: zoomController,
      layoutStore: layoutStore,
    ),
  );
  await tester.pump();

  await scenario.arrange?.call(state, tester);
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 100));
  });
  await tester.pump();

  await expectLater(
    find.byType(DevinoriumApp),
    matchesGoldenFile('goldens/${scenario.id}/$themeId-$languageTag.png'),
  );
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(seconds: 1));
  }
}
