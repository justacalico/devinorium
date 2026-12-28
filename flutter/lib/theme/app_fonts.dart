import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

abstract final class AppFonts {
  static const cjkFamily = 'NotoSansSC';
  static const fallback = [cjkFamily];

  static Future<void> loadBundledCjkFont() async {
    if (kIsWeb) return;
    final loader = FontLoader(cjkFamily)
      ..addFont(rootBundle.load('assets/fonts/NotoSansSC-Regular.otf'));
    await loader.load();
  }
}
