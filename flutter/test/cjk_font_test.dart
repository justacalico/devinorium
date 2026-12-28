import 'dart:io';

import 'package:devinorium_frontend/theme/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Noto Sans SC is bundled and non-empty', () async {
    final data = await rootBundle.load('assets/fonts/NotoSansSC-Regular.otf');
    expect(data.lengthInBytes, greaterThan(1000000));
  });

  test('pubspec carries NotoSansSC as a deferred asset', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, isNot(contains('family: NotoSansSC')));
    expect(pubspec, contains('assets/fonts/NotoSansSC-Regular.otf'));
  });

  test('bundled CJK font loads outside the web', () async {
    await AppFonts.loadBundledCjkFont();
  });

  test('bundled OFL names Adobe copyright and reserved font name', () {
    final ofl = File('assets/fonts/OFL.txt').readAsStringSync();
    expect(ofl, contains('Copyright 2014-2021 Adobe'));
    expect(ofl, contains("Reserved Font Name 'Source'"));
    expect(ofl, contains('SIL Open Font License'));
  });

  test('built-in themes fall back to the bundled CJK font', () {
    for (final theme in [
      BuiltInThemes.light,
      BuiltInThemes.dark,
      BuiltInThemes.oled,
    ]) {
      for (final brightness in Brightness.values) {
        final data = theme.toThemeData(brightness);
        expect(
          data.textTheme.bodyMedium?.fontFamilyFallback,
          contains(AppFonts.cjkFamily),
        );
        expect(
          data.primaryTextTheme.bodyMedium?.fontFamilyFallback,
          contains(AppFonts.cjkFamily),
        );
      }
    }
  });
}
