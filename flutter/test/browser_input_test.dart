import 'package:devinorium_frontend/browser/browser_input.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('normalizes urls, localhost, hosts, and searches', () {
    expect(
      normalizeBrowserAddress('https://example.com/a'),
      'https://example.com/a',
    );
    expect(normalizeBrowserAddress('example.com'), 'https://example.com');
    expect(normalizeBrowserAddress('localhost:3000'), 'http://localhost:3000');
    expect(normalizeBrowserAddress('localhost/api'), 'http://localhost/api');
    expect(normalizeBrowserAddress('127.0.0.1:8080'), 'http://127.0.0.1:8080');
    expect(
      normalizeBrowserAddress('what is devinorium'),
      'https://www.google.com/search?q=what%20is%20devinorium',
    );
    expect(normalizeBrowserAddress('  '), '');
  });

  test('maps physical keys to chromium key names', () {
    expect(browserKeyName(LogicalKeyboardKey.enter), 'Enter');
    expect(browserKeyName(LogicalKeyboardKey.arrowDown), 'ArrowDown');
    expect(browserKeyName(LogicalKeyboardKey.space), ' ');
    expect(browserKeyName(LogicalKeyboardKey.keyA), 'a');
    expect(browserKeyName(LogicalKeyboardKey.controlLeft), isNull);
  });
}
