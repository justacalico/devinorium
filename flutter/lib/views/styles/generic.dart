import 'package:flutter/material.dart';

import 'palette.dart';
import 'tokenizer.dart';

final _genericRegex = RegExp(
  r'//[^\n]*|#[^\n]*|/\*[\s\S]*?\*/|"(?:[^"\\]|\\.)*"|'
  r"'(?:[^'\\]|\\.)*'"
  r'|`(?:[^`\\]|\\.)*`|\b\d+\.?\d*\b|\b[A-Z]\w*\b|\b\w+\b|[^\s\w]',
);

/// Generic highlighter for C-style languages. Colorizes comments, strings,
/// numbers, keywords, types, and capitalized identifiers.
TextSpan highlightGeneric(
  String code,
  HighlightPalette palette, {
  required Set<String> keywords,
  required Set<String> types,
}) {
  final spans = <TextSpan>[];
  tokenize(code, _genericRegex, spans, palette, (match) {
    final t = match[0]!;
    final first = t.codeUnitAt(0);
    if (first == 0x23 || t.startsWith('//') || t.startsWith('/*')) {
      return span(t, palette.comment, style: FontStyle.italic);
    }
    if (first == 0x22 || first == 0x27 || first == 0x60) {
      return span(t, palette.string);
    }
    if (first >= 0x30 && first <= 0x39) {
      return span(t, palette.number);
    }
    if (keywords.contains(t)) {
      return span(t, palette.keyword, weight: FontWeight.w600);
    }
    if (types.contains(t) || (first >= 0x41 && first <= 0x5A)) {
      return span(t, palette.type);
    }
    return span(t, palette.base);
  });
  return TextSpan(children: spans);
}
