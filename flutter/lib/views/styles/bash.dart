import 'package:flutter/material.dart';

import 'palette.dart';
import 'tokenizer.dart';

final _bashRegex = RegExp(
  r'#[^\n]*|"(?:[^"\\]|\\.)*"|'
  r"'(?:[^'\\]|\\.)*'"
  r'|\$\w+|\b(?:if|then|else|fi|for|while|do|done|case|esac|function|return|export|echo|cd|ls|mkdir|rm|cp|mv|cat|sudo|apt|brew|npm|cargo|flutter|dart|git)\b',
);

TextSpan highlightBash(String code, HighlightPalette palette) {
  final spans = <TextSpan>[];
  tokenize(code, _bashRegex, spans, palette, (match) {
    final t = match[0]!;
    final first = t.codeUnitAt(0);
    if (first == 0x23) return span(t, palette.comment, style: FontStyle.italic);
    if (first == 0x22 || first == 0x27) return span(t, palette.string);
    if (first == 0x24) return span(t, palette.variable);
    return span(t, palette.keyword);
  });
  return TextSpan(children: spans);
}
