import 'package:flutter/material.dart';

import 'palette.dart';
import 'tokenizer.dart';

final _jsonRegex = RegExp(
  r'"(?:[^"\\]|\\.)*"\s*:|"(?:[^"\\]|\\.)*"|\b(?:true|false|null)\b|-?\d+\.?\d*([eE][+-]?\d+)?|[{}\[\],:]',
);

/// Highlights JSON code: keys, string values, booleans, null, numbers,
/// and structural punctuation.
TextSpan highlightJson(String code, HighlightPalette palette) {
  final spans = <TextSpan>[];
  tokenize(code, _jsonRegex, spans, palette, (match) {
    final t = match[0]!;
    final first = t.codeUnitAt(0);
    if (t.endsWith(':')) {
      return span(t, palette.keyword);
    } else if (first == 0x22) {
      return span(t, palette.string);
    } else if (t == 'true' || t == 'false' || t == 'null') {
      return span(t, palette.number);
    } else if ((first >= 0x30 && first <= 0x39) ||
        (first == 0x2D &&
            t.length > 1 &&
            t.codeUnitAt(1) >= 0x30 &&
            t.codeUnitAt(1) <= 0x39)) {
      return span(t, palette.number);
    } else if (t.length == 1 &&
        (first == 0x7B ||
            first == 0x7D ||
            first == 0x5B ||
            first == 0x5D ||
            first == 0x2C ||
            first == 0x3A)) {
      return span(t, palette.variable);
    }
    return span(t, palette.base);
  });
  return TextSpan(children: spans);
}
