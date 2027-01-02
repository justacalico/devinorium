import 'package:flutter/material.dart';

import 'palette.dart';

final _styleCache = Expando<Map<Object, TextStyle>>('highlight_style_cache');

/// Creates a [TextSpan] with monospace font and the given color, reusing
/// cached [TextStyle] instances per [Color] to avoid allocating thousands of
/// identical styles per code block.
TextSpan span(
  String text,
  Color color, {
  FontStyle? style,
  FontWeight? weight,
}) {
  final key = style == null && weight == null ? color : (color, style, weight);
  final map = _styleCache[color] ??= <Object, TextStyle>{};
  final textStyle = map[key] ??= TextStyle(
    color: color,
    fontFamily: 'monospace',
    fontStyle: style,
    fontWeight: weight,
  );
  return TextSpan(text: text, style: textStyle);
}

/// Splits [code] by [regex] matches, calling [onMatch] for each match and
/// filling gaps with plain base-colored spans.
void tokenize(
  String code,
  RegExp regex,
  List<TextSpan> spans,
  HighlightPalette palette,
  TextSpan Function(Match) onMatch,
) {
  var lastEnd = 0;
  for (final match in regex.allMatches(code)) {
    if (match.start > lastEnd) {
      spans.add(span(code.substring(lastEnd, match.start), palette.base));
    }
    spans.add(onMatch(match));
    lastEnd = match.end;
  }
  if (lastEnd < code.length) {
    spans.add(span(code.substring(lastEnd), palette.base));
  }
}
