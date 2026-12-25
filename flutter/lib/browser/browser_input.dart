import 'package:flutter/services.dart';

String normalizeBrowserAddress(String input) {
  final value = input.trim();
  if (value.isEmpty) return value;
  final looksLocal =
      value == 'localhost' ||
      value.startsWith('localhost:') ||
      value.startsWith('localhost/') ||
      value.startsWith('127.') ||
      value.startsWith('[::1]');
  final scheme = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:');
  if (!looksLocal && scheme.hasMatch(value)) return value;
  final looksLikeHost =
      !value.contains(RegExp(r'\s')) &&
      (value.contains('.') || value.contains(':') || looksLocal);
  if (looksLikeHost) {
    return '${looksLocal ? 'http' : 'https'}://$value';
  }
  return 'https://www.google.com/search?q=${Uri.encodeComponent(value)}';
}

String? browserKeyName(LogicalKeyboardKey key) {
  if (key == LogicalKeyboardKey.enter ||
      key == LogicalKeyboardKey.numpadEnter) {
    return 'Enter';
  }
  if (key == LogicalKeyboardKey.tab) return 'Tab';
  if (key == LogicalKeyboardKey.escape) return 'Escape';
  if (key == LogicalKeyboardKey.backspace) return 'Backspace';
  if (key == LogicalKeyboardKey.delete) return 'Delete';
  if (key == LogicalKeyboardKey.arrowUp) return 'ArrowUp';
  if (key == LogicalKeyboardKey.arrowDown) return 'ArrowDown';
  if (key == LogicalKeyboardKey.arrowLeft) return 'ArrowLeft';
  if (key == LogicalKeyboardKey.arrowRight) return 'ArrowRight';
  if (key == LogicalKeyboardKey.home) return 'Home';
  if (key == LogicalKeyboardKey.end) return 'End';
  if (key == LogicalKeyboardKey.pageUp) return 'PageUp';
  if (key == LogicalKeyboardKey.pageDown) return 'PageDown';
  if (key == LogicalKeyboardKey.space) return ' ';
  final label = key.keyLabel;
  if (label.length == 1) return label.toLowerCase();
  return null;
}

Map<String, bool> browserModifiers() {
  final keyboard = HardwareKeyboard.instance;
  bool pressed(Set<LogicalKeyboardKey> keys) =>
      keys.any(keyboard.isLogicalKeyPressed);
  return {
    'ctrl': pressed({
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.controlRight,
    }),
    'shift': pressed({
      LogicalKeyboardKey.shiftLeft,
      LogicalKeyboardKey.shiftRight,
    }),
    'alt': pressed({LogicalKeyboardKey.altLeft, LogicalKeyboardKey.altRight}),
    'meta': pressed({
      LogicalKeyboardKey.metaLeft,
      LogicalKeyboardKey.metaRight,
    }),
  };
}
