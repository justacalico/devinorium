import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

class WindowDragChannel {
  static const _channel = MethodChannel('devinorium/window_drag');
  static Completer<void>? _end;
  static var _bound = false;

  static bool get nativeEnabled =>
      Platform.environment['FLUTTER_TEST'] != 'true' &&
      (Platform.isLinux || Platform.isWindows);

  static void _ensure() {
    if (_bound) return;
    _bound = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'ended') return;
      final end = _end;
      _end = null;
      if (end != null && !end.isCompleted) end.complete();
    });
  }

  static Future<bool> start(String path) async {
    _ensure();
    final end = Completer<void>();
    _end = end;
    bool started;
    try {
      started =
          await _channel.invokeMethod<bool>('start', {'path': path}) == true;
    } catch (_) {
      started = false;
    }
    if (!started) {
      if (identical(_end, end)) _end = null;
      return false;
    }
    if (!end.isCompleted) {
      try {
        await end.future.timeout(const Duration(minutes: 10));
      } on TimeoutException {
        if (identical(_end, end)) _end = null;
      }
    }
    return true;
  }
}
