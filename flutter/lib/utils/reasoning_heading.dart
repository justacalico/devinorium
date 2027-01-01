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

  final lines = src.split('\n');
  var offset = 0;
  String? prev;
  var prevStart = 0;
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i];
    if (line.endsWith('\r')) {
      line = line.substring(0, line.length - 1);
    }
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
    offset += lines[i].length + 1;
  }
  if (best != null) return best;
  if (setext != null && prevStart >= 0) return setext;
  return null;
}

String? _parseAtxHeading(String line) {
  var indent = 0;
  var offset = 0;
  for (final ch in line.split('')) {
    if (indent < 3 && (ch == ' ' || ch == '\t')) {
      indent++;
      offset += ch.length;
    } else {
      break;
    }
  }
  final rest = line.substring(offset);
  var hashes = 0;
  while (hashes < rest.length && rest.codeUnitAt(hashes) == 0x23) {
    hashes++;
  }
  if (hashes < 1 || hashes > 6) return null;
  if (hashes >= rest.length) return null;
  final first = rest.codeUnitAt(hashes);
  if (first != 0x20 && first != 0x09) return null;
  final content = rest.substring(hashes).replaceFirst(RegExp(r'^[ \t]+'), '');
  final trimmed = content.replaceFirst(RegExp(r'[ \t]+$'), '');
  if (trimmed.isEmpty) return null;
  final withoutHashes = trimmed.replaceFirst(RegExp(r'#+ $'), '');
  final result = withoutHashes != trimmed && withoutHashes.endsWith(' ')
      ? withoutHashes.replaceFirst(RegExp(r'[ \t]+$'), '')
      : trimmed.replaceFirst(RegExp(r'[ \t]+$'), '');
  return result.isEmpty ? null : result;
}

String? _parseStrongHeading(String line) {
  final trimmed = line.trim();
  if (trimmed.startsWith('**') &&
      trimmed.endsWith('**') &&
      trimmed.length > 4) {
    final inner = trimmed.substring(2, trimmed.length - 2);
    if (inner.isNotEmpty && !inner.contains('**')) return inner;
  }
  if (trimmed.startsWith('__') &&
      trimmed.endsWith('__') &&
      trimmed.length > 4) {
    final inner = trimmed.substring(2, trimmed.length - 2);
    if (inner.isNotEmpty && !inner.contains('__')) return inner;
  }
  return null;
}

bool _isSetextUnderline(String line) {
  final trimmed = line.replaceFirst(RegExp(r'[ \t]+$'), '');
  if (trimmed.isEmpty) return false;
  return trimmed.split('').every((c) => c == '=') ||
      trimmed.split('').every((c) => c == '-');
}

String _cleanHeading(String raw) {
  final noCode = _stripInlineCode(raw);
  final noLinks = _stripMarkdownLinks(noCode);
  final buf = StringBuffer();
  var space = false;
  for (final ch in noLinks.split('')) {
    if (ch == '*' || ch == '_' || ch == '~') continue;
    if (ch.trim().isEmpty) {
      if (buf.isNotEmpty) space = true;
      continue;
    }
    if (space) {
      buf.write(' ');
      space = false;
    }
    buf.write(ch);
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
