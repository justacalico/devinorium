import 'package:flutter/material.dart';

import 'palette.dart';
import 'tokenizer.dart';

final _yamlRegex = RegExp(
  r'#.*|^\s*[\w-]+:|"(?:[^"\\]|\\.)*"|'
  r"'(?:[^'\\]|\\.)*'"
  r'|\b\d+\b|[-:]',
);

bool _isDigits(String value) {
  if (value.isEmpty) return false;
  for (var i = 0; i < value.length; i++) {
    final u = value.codeUnitAt(i);
    if (u < 0x30 || u > 0x39) return false;
  }
  return true;
}

TextSpan highlightYaml(String code, HighlightPalette palette) {
  final spans = <TextSpan>[];
  tokenize(code, _yamlRegex, spans, palette, (match) {
    final t = match[0]!;
    final first = t.codeUnitAt(0);
    if (first == 0x23) return span(t, palette.comment, style: FontStyle.italic);
    if (t.endsWith(':') && first != 0x22) return span(t, palette.keyword);
    if (first == 0x22 || first == 0x27) return span(t, palette.string);
    if (_isDigits(t)) return span(t, palette.number);
    return span(t, palette.base);
  });
  return TextSpan(children: spans);
}
