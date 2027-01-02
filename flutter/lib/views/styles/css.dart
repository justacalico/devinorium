import 'package:flutter/material.dart';

import 'palette.dart';
import 'tokenizer.dart';

final _cssRegex = RegExp(
  r'/\*[\s\S]*?\*/|[\w-]+\s*:|#[\w-]+|\.[\w-]+|"[^"]*"|'
  r"'[^']*'"
  r'|\b\d+\.?\d*(px|em|rem|%|vh|vw|s|ms)?\b|[{};:]',
);

TextSpan highlightCss(String code, HighlightPalette palette) {
  final spans = <TextSpan>[];
  tokenize(code, _cssRegex, spans, palette, (match) {
    final t = match[0]!;
    final first = t.codeUnitAt(0);
    if (t.startsWith('/*')) {
      return span(t, palette.comment, style: FontStyle.italic);
    }
    if (t.endsWith(':') && first != 0x22) return span(t, palette.keyword);
    if (first == 0x23) return span(t, palette.type);
    if (first == 0x2E) return span(t, palette.function);
    if (first == 0x22 || first == 0x27) return span(t, palette.string);
    if (first >= 0x30 && first <= 0x39) return span(t, palette.number);
    if (t.length == 1 &&
        (first == 0x7B || first == 0x7D || first == 0x3B || first == 0x3A)) {
      return span(t, palette.variable);
    }
    return span(t, palette.base);
  });
  return TextSpan(children: spans);
}
