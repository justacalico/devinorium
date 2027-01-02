final _htmlHeading = RegExp(
  r'<h([1-6])\b[^>]*>(.*?)</h\1>',
  caseSensitive: false,
  dotAll: true,
);

/// Latest completed heading in a reasoning body, matching OpenCode desktop:
/// HTML `<h1..6>`, ATX `#` headings, standalone `**...**` / `__...__` lines,
/// then the last setext underline. An unclosed bold line at the tail is
/// ignored so the previous heading stays put while tokens arrive.
String? reasoningHeading(String src) {
  var bestIndex = -1;
  String? best;
  String? setext;

  void consider(int index, String candidate) {
    if (candidate.isEmpty) return;
    if (bestIndex < 0 || index >= bestIndex) {
      bestIndex = index;
      best = candidate;
    }
  }

  if (src.contains('<')) {
    for (final match in _htmlHeading.allMatches(src)) {
      consider(match.start, _cleanHeading(match.group(2) ?? ''));
    }
  }

  var offset = 0;
  String? prev;
  var prevStart = 0;
  final length = src.length;
  while (offset <= length) {
    final newline = src.indexOf('\n', offset);
    final lineEnd = newline < 0 ? length : newline;
    final trimmedEnd = (lineEnd > offset && src.codeUnitAt(lineEnd - 1) == 0x0D)
        ? lineEnd - 1
        : lineEnd;
    final line = src.substring(offset, trimmedEnd);

    final atx = _parseAtxHeading(line);
    if (atx != null) consider(offset, _cleanHeading(atx));
    final strong = _parseStrongHeading(line);
    if (strong != null) consider(offset, _cleanHeading(strong));
    if (prev != null && prev.isNotEmpty && _isSetextUnderline(line)) {
      final cleaned = _cleanHeading(prev);
      if (cleaned.isNotEmpty) setext = cleaned;
    }
    prev = line;
    prevStart = offset;
    if (newline < 0) break;
    offset = newline + 1;
  }
  if (best != null) return best;
  if (setext != null && prevStart >= 0) return setext;
  return null;
}

bool _isSpaceOrTab(int unit) => unit == 0x20 || unit == 0x09;

String? _parseAtxHeading(String line) {
  final len = line.length;
  var offset = 0;
  while (offset < len && offset < 3 && _isSpaceOrTab(line.codeUnitAt(offset))) {
    offset++;
  }
  var hashes = 0;
  while (offset + hashes < len && line.codeUnitAt(offset + hashes) == 0x23) {
    hashes++;
  }
  if (hashes < 1 || hashes > 6) return null;
  var start = offset + hashes;
  if (start >= len || !_isSpaceOrTab(line.codeUnitAt(start))) return null;
  while (start < len && _isSpaceOrTab(line.codeUnitAt(start))) {
    start++;
  }
  var end = len;
  while (end > start && _isSpaceOrTab(line.codeUnitAt(end - 1))) {
    end--;
  }
  if (end <= start) return null;

  // Strip optional closing sequence of `#` preceded by a space/tab.
  var close = end;
  while (close > start && line.codeUnitAt(close - 1) == 0x23) {
    close--;
  }
  if (close < end && close > start && line.codeUnitAt(close - 1) == 0x20) {
    end = close - 1;
    while (end > start && _isSpaceOrTab(line.codeUnitAt(end - 1))) {
      end--;
    }
  }
  return end <= start ? null : line.substring(start, end);
}

String? _parseStrongHeading(String line) {
  final trimmed = line.trim();
  if (trimmed.length <= 4) return null;
  if (trimmed.startsWith('**') && trimmed.endsWith('**')) {
    final inner = trimmed.substring(2, trimmed.length - 2);
    if (inner.isNotEmpty && !inner.contains('**')) return inner;
  }
  if (trimmed.startsWith('__') && trimmed.endsWith('__')) {
    final inner = trimmed.substring(2, trimmed.length - 2);
    if (inner.isNotEmpty && !inner.contains('__')) return inner;
  }
  return null;
}

bool _isSetextUnderline(String line) {
  var end = line.length;
  while (end > 0 && _isSpaceOrTab(line.codeUnitAt(end - 1))) {
    end--;
  }
  if (end == 0) return false;
  final first = line.codeUnitAt(0);
  if (first != 0x3D && first != 0x2D) return false; // '=' or '-'
  for (var i = 1; i < end; i++) {
    if (line.codeUnitAt(i) != first) return false;
  }
  return true;
}

bool _isWhitespaceUnit(int unit) =>
    unit == 0x20 ||
    unit == 0x09 ||
    unit == 0x0A ||
    unit == 0x0D ||
    unit == 0x0B ||
    unit == 0x0C;

String _cleanHeading(String raw) {
  final noCode = raw.contains('`') ? _stripInlineCode(raw) : raw;
  final noLinks = noCode.contains('[') ? _stripMarkdownLinks(noCode) : noCode;
  final buf = StringBuffer();
  var space = false;
  for (var i = 0; i < noLinks.length; i++) {
    final unit = noLinks.codeUnitAt(i);
    if (unit == 0x2A || unit == 0x5F || unit == 0x7E) continue; // * _ ~
    if (_isWhitespaceUnit(unit)) {
      if (buf.isNotEmpty) space = true;
      continue;
    }
    if (space) {
      buf.writeCharCode(0x20);
      space = false;
    }
    buf.writeCharCode(unit);
  }
  return buf.toString();
}

String _stripInlineCode(String src) {
  final buf = StringBuffer();
  var rest = src;
  while (true) {
    final start = rest.indexOf('`');
    if (start < 0) {
      buf.write(rest);
      break;
    }
    buf.write(rest.substring(0, start));
    final after = rest.substring(start + 1);
    final end = after.indexOf('`');
    if (end > 0) {
      buf.write(after.substring(0, end));
      rest = after.substring(end + 1);
    } else {
      buf.write('`');
      rest = after;
    }
  }
  return buf.toString();
}

String _stripMarkdownLinks(String src) {
  final buf = StringBuffer();
  var rest = src;
  while (true) {
    final open = rest.indexOf('[');
    if (open < 0) {
      buf.write(rest);
      break;
    }
    buf.write(rest.substring(0, open));
    final afterOpen = rest.substring(open + 1);
    final close = afterOpen.indexOf(']');
    if (close > 0 &&
        close + 1 < afterOpen.length &&
        afterOpen[close + 1] == '(') {
      final parenEnd = afterOpen.indexOf(')', close + 2);
      if (parenEnd > close) {
        buf.write(afterOpen.substring(0, close));
        rest = afterOpen.substring(parenEnd + 1);
        continue;
      }
    }
    buf.write('[');
    rest = afterOpen;
  }
  return buf.toString();
}
