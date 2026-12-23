class VoiceDraftSnapshot {
  final String ownerKey;
  final String text;
  final ({int start, int end}) selection;

  const VoiceDraftSnapshot({
    required this.ownerKey,
    required this.text,
    required this.selection,
  });
}

sealed class TranscriptCommitResult {
  const TranscriptCommitResult();
}

class TranscriptCommit extends TranscriptCommitResult {
  final String text;
  final ({int start, int end}) selection;

  const TranscriptCommit({required this.text, required this.selection});
}

class TranscriptCommitStale extends TranscriptCommitResult {
  const TranscriptCommitStale();
}

class TranscriptCommitEmpty extends TranscriptCommitResult {
  const TranscriptCommitEmpty();
}

({String text, int cursor}) replaceTextRange(
  String text,
  int rangeStart,
  int rangeEnd,
  String replacement,
) {
  final safeStart = rangeStart.clamp(0, text.length);
  final safeEnd = rangeEnd.clamp(safeStart, text.length);
  final nextText =
      text.substring(0, safeStart) + replacement + text.substring(safeEnd);
  return (text: nextText, cursor: safeStart + replacement.length);
}

const _wordSpacelessLanguages = {
  'ja',
  'zh',
  'cmn',
  'yue',
  'th',
  'lo',
  'km',
  'my',
};

bool _isHighSurrogate(int code) => code >= 0xd800 && code <= 0xdbff;
bool _isLowSurrogate(int code) => code >= 0xdc00 && code <= 0xdfff;

int _mapPosition(String before, String text, int position, bool suffixFirst) {
  final shared = before.length < text.length ? before.length : text.length;
  var prefix = 0;
  var suffix = 0;
  bool matchesFromEnd(int offset) =>
      before[before.length - 1 - offset] == text[text.length - 1 - offset];
  void scanSuffix(int limit) {
    while (suffix < limit && matchesFromEnd(suffix)) {
      suffix += 1;
    }
    if (suffix > 0 &&
        _isLowSurrogate(before.codeUnitAt(before.length - suffix))) {
      suffix -= 1;
    }
  }

  if (suffixFirst) scanSuffix(shared);
  while (prefix < shared - suffix && before[prefix] == text[prefix]) {
    prefix += 1;
  }
  if (prefix > 0 && _isHighSurrogate(before.codeUnitAt(prefix - 1))) {
    prefix -= 1;
  }
  if (!suffixFirst) scanSuffix(shared - prefix);
  if (position < prefix) return position;
  if (position >= before.length - suffix) {
    return position + text.length - before.length;
  }
  return text.length - suffix;
}

TranscriptCommitResult resolveTranscriptCommit(
  VoiceDraftSnapshot captured,
  VoiceDraftSnapshot? current,
  String transcript,
  String locale, {
  bool pasteEdit = false,
}) {
  if (current == null || current.ownerKey != captured.ownerKey) {
    return const TranscriptCommitStale();
  }

  final replacement = transcript.trim();
  if (replacement.isEmpty) return const TranscriptCommitEmpty();

  final text = current.text;
  final unchanged = text == captured.text;
  bool coversDraft(({int start, int end}) selection) =>
      text.isNotEmpty && selection.start == 0 && selection.end == text.length;
  final keepsDraft = unchanged && coversDraft(captured.selection);
  final selection = keepsDraft && !pasteEdit && coversDraft(current.selection)
      ? (start: text.length, end: text.length)
      : current.selection;
  final end = unchanged
      ? captured.selection.end
      : [
          _mapPosition(captured.text, text, captured.selection.end, false),
          _mapPosition(captured.text, text, captured.selection.end, true),
        ].reduce((a, b) => a > b ? a : b);
  final start = unchanged && !keepsDraft ? captured.selection.start : end;
  final pasteSpansStart =
      pasteEdit && selection.start < start && selection.end > start;
  final isEmptySelection = start == end;
  final language = locale.split(RegExp('[-_]')).first.toLowerCase();
  var insertion = replacement;

  if (isEmptySelection && !_wordSpacelessLanguages.contains(language)) {
    final auto = language == 'auto';
    final caret = pasteSpansStart ? selection.end : start;
    var leftBase = caret;
    while (leftBase > 0 &&
        RegExp(r'\p{M}', unicode: true).hasMatch(text[leftBase - 1])) {
      leftBase -= 1;
    }
    final left = text.substring(leftBase - 3 < 0 ? 0 : leftBase - 3, caret);
    final right = text.substring(
      caret,
      caret + 3 > text.length ? text.length : caret + 3,
    );
    final leftEdge = auto
        ? RegExp(
            r'(?:(?![\p{M}\p{Pd}])[\p{Script=Latin}\p{Script=Cyrillic}\p{Script=Greek}\p{Script=Hebrew}\p{Script=Hangul}\p{Script=Bengali}\p{Script=Devanagari}\p{Script=Arabic}0-9]\p{M}*|[.!?,:;)\]}'
            "'"
            r'"।॥؟،؛۔])$',
            unicode: true,
          )
        : RegExp(
            r'(?:\p{L}|\p{M}|\p{N}|[.!?,:;)\]}'
            "'"
            r'"।॥؟،؛۔])$',
            unicode: true,
          );
    final rightEdge = auto
        ? RegExp(
            r'^(?:[([{'
            "'"
            r'"]|(?!\p{P})[\p{Script=Latin}\p{Script=Cyrillic}\p{Script=Greek}\p{Script=Hebrew}\p{Script=Hangul}\p{Script=Bengali}\p{Script=Devanagari}\p{Script=Arabic}0-9])',
            unicode: true,
          )
        : RegExp(
            r'^[\p{L}\p{M}\p{N}([{'
            "'"
            r'"]',
            unicode: true,
          );
    final french = language == 'fr';
    final closesQuote = french
        ? RegExp(
            r'(?:[^\s\p{Ps}\p{Pi}](?:[“”»›…]|\p{Zs}[»›])|[«‹])$',
            unicode: true,
          )
        : RegExp(
            '[^\\s\\p{Ps}\\p{Pi}](?:[“”«»‹›…]|[\\u00A0\\u202F][»›])\$',
            unicode: true,
          );
    final opensQuote = french
        ? RegExp(r'^(?:[“”«»‹›„]|[«‹]\p{Zs})[\p{L}\p{N}]', unicode: true)
        : RegExp(
            '^(?:[“”«»‹›„]|[«‹][\\u00A0\\u202F])[\\p{L}\\p{N}]',
            unicode: true,
          );
    final replacementStartsWord = RegExp(
      r'^(?!\p{P})[\p{Script=Latin}\p{Script=Cyrillic}\p{Script=Greek}\p{Script=Hebrew}\p{Script=Hangul}\p{Script=Bengali}\p{Script=Devanagari}\p{Script=Arabic}\p{N}]',
      unicode: true,
    ).hasMatch(replacement);
    final replacementEndsWord = RegExp(
      r'(?![\p{M}\p{Pd}])[\p{Script=Latin}\p{Script=Cyrillic}\p{Script=Greek}\p{Script=Hebrew}\p{Script=Hangul}\p{Script=Bengali}\p{Script=Devanagari}\p{Script=Arabic}\p{N}]\p{M}*$',
      unicode: true,
    ).hasMatch(replacement);
    final leftNeedsBoundary =
        replacementStartsWord &&
        (leftEdge.hasMatch(left) ||
            (closesQuote.hasMatch(left) &&
                !RegExp(r'^\p{P}', unicode: true).hasMatch(replacement))) &&
        (right.isEmpty || RegExp(r'^\s').hasMatch(right));
    final rightNeedsBoundary =
        replacementEndsWord &&
        (rightEdge.hasMatch(right) || opensQuote.hasMatch(right)) &&
        (left.isEmpty || RegExp(r'\s$').hasMatch(left));
    insertion =
        '${leftNeedsBoundary ? ' ' : ''}$replacement${rightNeedsBoundary ? ' ' : ''}';
  }

  if (pasteSpansStart) {
    final tail = text.substring(end, selection.end);
    return TranscriptCommit(
      text:
          text.substring(0, start) +
          tail +
          insertion +
          text.substring(end > selection.end ? end : selection.end),
      selection: (start: selection.start, end: start + tail.length),
    );
  }

  final result = replaceTextRange(text, start, end, insertion);
  int after(int position) =>
      result.cursor + (position - end > 0 ? position - end : 0);
  final newSelection = selection.start >= start
      ? (start: after(selection.start), end: after(selection.end))
      : selection.end <= start
      ? selection
      : (start: result.cursor, end: result.cursor);
  return TranscriptCommit(text: result.text, selection: newSelection);
}
