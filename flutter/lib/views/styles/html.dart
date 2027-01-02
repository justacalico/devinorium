import 'package:flutter/material.dart';

import 'palette.dart';
import 'tokenizer.dart';

final _htmlRegex = RegExp(r'<!--[\s\S]*?-->|<\/?\w+[^>]*>|[^<]+');
final _htmlTagRegex = RegExp(
  r'<\/?(\w+)|(\w+)=|("[^"]*")|('
  r"'[^']*'"
  r')|>',
);

TextSpan highlightHtml(String code, HighlightPalette palette) {
  final spans = <TextSpan>[];
  tokenize(code, _htmlRegex, spans, palette, (match) {
    final t = match[0]!;
    if (t.startsWith('<!--')) {
      return span(t, palette.comment, style: FontStyle.italic);
    }
    if (t.codeUnitAt(0) == 0x3C) {
      final tagSpans = <TextSpan>[];
      tokenize(t, _htmlTagRegex, tagSpans, palette, (m) {
        final mt = m[0]!;
        final first = mt.codeUnitAt(0);
        if (first == 0x3C || mt == '>') return span(mt, palette.keyword);
        if (mt.endsWith('=')) return span(mt, palette.variable);
        if (first == 0x22 || first == 0x27) return span(mt, palette.string);
        return span(mt, palette.function);
      });
      return TextSpan(children: tagSpans);
    }
    return span(t, palette.base);
  });
  return TextSpan(children: spans);
}
