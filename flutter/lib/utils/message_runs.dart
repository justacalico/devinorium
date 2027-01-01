import '../models/models.dart';

/// One visual row derived from a message's ordered parts.
///
/// Providers stream text and thinking as token-sized fragments, so
/// [buildMessageRuns] merges consecutive same-kind fragments into a single run
/// while tool calls always stand alone as their own rows. Consecutive
/// finished tool calls collapse into a [ToolGroupRun] summary.
sealed class MessageRun {
  const MessageRun(this.id);

  /// Stable identity for widget keys across rebuilds.
  final String id;
}

final class TextRun extends MessageRun {
  const TextRun(super.id, this.text);
  final String text;
}

final class ThinkingRun extends MessageRun {
  const ThinkingRun(super.id, this.text);
  final String text;
}

final class ToolRun extends MessageRun {
  const ToolRun(super.id, this.tool);
  final ToolCallData tool;
}

final class ToolGroupRun extends MessageRun {
  const ToolGroupRun(super.id, this.tools);
  final List<ToolCallData> tools;
}

bool toolCallTerminal(ToolCallData tool) =>
    tool.status == 'completed' || tool.status == 'failed';

/// Projects ordered message parts into visual rows.
///
/// Consecutive text parts merge into one [TextRun] and consecutive thinking
/// parts into one [ThinkingRun]; each tool call becomes its own [ToolRun].
/// Thinking is plain text, so when a merged chunk clearly starts a new
/// utterance (buffer ends a sentence, chunk starts like a new one) a blank
/// line is inserted to keep separate narration runs visually distinct. Text
/// parts merge raw so markdown structure is never mutated. The leading
/// finished stretch of a tool streak folds into a [ToolGroupRun] while an
/// in-progress tail stays expanded.
List<MessageRun> buildMessageRuns(List<MessagePart> parts) =>
    projectMessageRuns(parts).rows;

typedef MessageRunSpan = ({int start, int end});

class MessageRunsProjection {
  final List<MessageRun> rows;
  final List<MessageRunSpan> spans;

  const MessageRunsProjection(this.rows, this.spans);
}

/// Projects ordered message parts into visual rows.
///
/// Consecutive text parts merge into one [TextRun] and consecutive thinking
/// parts into one [ThinkingRun]; each tool call becomes its own [ToolRun].
/// Thinking is plain text, so when a merged chunk clearly starts a new
/// utterance (buffer ends a sentence, chunk starts like a new one) a blank
/// line is inserted to keep separate narration runs visually distinct. Text
/// parts merge raw so markdown structure is never mutated. The leading
/// finished stretch of a tool streak folds into a [ToolGroupRun] while an
/// in-progress tail stays expanded.
MessageRunsProjection projectMessageRuns(
  List<MessagePart> parts, {
  int partOffset = 0,
}) {
  final rows = <MessageRun>[];
  final spans = <MessageRunSpan>[];
  var runType = '';
  var runStart = 0;
  var runEnd = 0;
  var lastChar = 0;
  final buf = StringBuffer();

  void flush() {
    if (buf.isEmpty) return;
    final text = buf.toString();
    buf.clear();
    lastChar = 0;
    rows.add(
      runType == 'thinking'
          ? ThinkingRun('thinking:$runStart', text)
          : TextRun('text:$runStart', text),
    );
    spans.add((start: runStart, end: runEnd));
  }

  for (var i = 0; i < parts.length; i++) {
    final partIndex = i + partOffset;
    final part = parts[i];
    switch (part.type) {
      case 'tool_call':
        flush();
        runType = '';
        final tool = part.toolCall;
        if (tool != null) {
          rows.add(ToolRun('tool:$partIndex:${tool.id}', tool));
          spans.add((start: partIndex, end: partIndex));
        }
      case 'text' || 'thinking':
        final content = part.content ?? '';
        if (content.isEmpty) continue;
        if (content.trim().isEmpty) {
          // Whitespace-only fragments never open a new run; inside a run they
          // are just spacing.
          if (part.type == runType) {
            buf.write(content);
            runEnd = partIndex;
          }
          continue;
        }
        if (part.type != runType) {
          flush();
          runType = part.type;
          runStart = partIndex;
          buf.write(content);
        } else if (runType == 'thinking' &&
            utteranceBreakAfter(lastChar, content)) {
          final trimmed = buf.toString().trimRight();
          buf
            ..clear()
            ..write(trimmed)
            ..write('\n\n')
            ..write(content.trimLeft());
        } else {
          buf.write(content);
        }
        runEnd = partIndex;
        final tail = content.trimRight();
        if (tail.isNotEmpty) lastChar = tail.codeUnitAt(tail.length - 1);
    }
  }
  flush();
  return _groupTools(rows, spans);
}

/// Incrementally projects append/replace-style streaming parts.
///
/// Unchanged row objects are reused by identity. That matters in Flutter: the
/// message item can return the exact same child widget for an unchanged row,
/// so a streamed token does not rebuild every tool and markdown row before it.
class IncrementalMessageRunsProjector {
  List<MessagePart> _parts = const [];
  List<MessageRun> _rows = const [];
  List<MessageRunSpan> _spans = const [];

  List<MessageRun> project(List<MessagePart> parts) {
    if (parts.isEmpty) {
      _parts = const [];
      _rows = const [];
      _spans = const [];
      return _rows;
    }

    final changed = _firstChangedPart(parts);
    if (changed < 0) return _rows;
    if (_rows.isEmpty || changed == 0 || parts.length < _parts.length) {
      _replace(parts, projectMessageRuns(parts));
      return _rows;
    }

    final changedIndex = changed.clamp(0, parts.length - 1);
    final blockStart = _affectedBlockStart(parts, changedIndex);
    var firstRecomputedRow = 0;
    while (firstRecomputedRow < _spans.length &&
        _spans[firstRecomputedRow].end < blockStart) {
      firstRecomputedRow++;
    }

    final recomputeFrom = firstRecomputedRow < _spans.length
        ? _spans[firstRecomputedRow].start
        : blockStart;
    final suffix = projectMessageRuns(
      parts.sublist(recomputeFrom),
      partOffset: recomputeFrom,
    );
    final previousSuffix = _rows.sublist(firstRecomputedRow);
    final reusable = {for (final row in previousSuffix) row.id: row};
    final suffixRows = suffix.rows.map((row) {
      final previous = reusable[row.id];
      return sameMessageRun(previous, row) ? previous! : row;
    }).toList();
    _parts = List.of(parts);
    _rows = [..._rows.sublist(0, firstRecomputedRow), ...suffixRows];
    _spans = [..._spans.sublist(0, firstRecomputedRow), ...suffix.spans];
    return _rows;
  }

  void _replace(List<MessagePart> parts, MessageRunsProjection projection) {
    _parts = List.of(parts);
    _rows = projection.rows;
    _spans = projection.spans;
  }

  int _firstChangedPart(List<MessagePart> parts) {
    final shared = parts.length < _parts.length ? parts.length : _parts.length;
    for (var i = 0; i < shared; i++) {
      if (!identical(parts[i], _parts[i])) return i;
    }
    if (parts.length == _parts.length) return -1;
    return shared;
  }

  int _affectedBlockStart(List<MessagePart> parts, int index) {
    final types = <String>{parts[index].type};
    if (index < _parts.length) types.add(_parts[index].type);
    var start = index;
    if (types.length == 1 &&
        types.contains('tool_call') &&
        index < _parts.length &&
        parts[index].toolCall?.status == _parts[index].toolCall?.status) {
      return start;
    }
    while (start > 0 && types.contains(parts[start - 1].type)) {
      start--;
    }
    return start;
  }
}

bool sameMessageRun(MessageRun? a, MessageRun b) {
  if (a == null || a.runtimeType != b.runtimeType) return false;
  return switch ((a, b)) {
    (TextRun first, TextRun second) => first.text == second.text,
    (ThinkingRun first, ThinkingRun second) => first.text == second.text,
    (ToolRun first, ToolRun second) => first.tool == second.tool,
    (ToolGroupRun first, ToolGroupRun second) =>
      first.tools.length == second.tools.length &&
          _toolsEqual(first.tools, second.tools),
    _ => false,
  };
}

bool _toolsEqual(List<ToolCallData> a, List<ToolCallData> b) {
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Whether [next] clearly begins a new utterance after [prev]: the buffered
/// text ends a sentence and the chunk starts with an uppercase letter or an
/// opening quote/marker. A leading `<` never counts so plan markup fragments
/// still merge.
bool startsNewUtterance(String prev, String next) {
  final t = prev.trimRight();
  return utteranceBreakAfter(t.isEmpty ? 0 : t.codeUnitAt(t.length - 1), next);
}

/// Char-level form of [startsNewUtterance]; [lastChar] is the last
/// non-whitespace code unit of the preceding text, or 0 when empty.
bool utteranceBreakAfter(int lastChar, String next) {
  const dot = 0x2E, bang = 0x21, question = 0x3F;
  if (lastChar != dot && lastChar != bang && lastChar != question) {
    return false;
  }
  final n = next.trimLeft();
  if (n.isEmpty || n.codeUnitAt(0) == 0x3C) return false;
  final first = n.codeUnitAt(0);
  if (first >= 0x41 && first <= 0x5A) return true;
  const openers = {'"', "'", '`', '(', '*', '#', '-'};
  return openers.contains(n[0]);
}

MessageRunsProjection _groupTools(
  List<MessageRun> rows,
  List<MessageRunSpan> spans,
) {
  final result = <MessageRun>[];
  final resultSpans = <MessageRunSpan>[];
  var i = 0;
  while (i < rows.length) {
    final row = rows[i];
    if (row is! ToolRun) {
      result.add(row);
      resultSpans.add(spans[i]);
      i++;
      continue;
    }
    var j = i;
    while (j < rows.length && rows[j] is ToolRun) {
      j++;
    }
    final streak = rows.sublist(i, j).cast<ToolRun>();
    var end = 0;
    while (end < streak.length && toolCallTerminal(streak[end].tool)) {
      end++;
    }
    if (end >= 2) {
      result.add(
        ToolGroupRun(
          'group:${streak.first.id}',
          streak.sublist(0, end).map((r) => r.tool).toList(),
        ),
      );
      resultSpans.add((start: spans[i].start, end: spans[i + end - 1].end));
      result.addAll(streak.sublist(end));
      resultSpans.addAll(spans.sublist(i + end, j));
    } else {
      result.addAll(streak);
      resultSpans.addAll(spans.sublist(i, j));
    }
    i = j;
  }
  return MessageRunsProjection(result, resultSpans);
}

/// Per-kind counts for a collapsed tool group summary.
({int reads, int edits, int commands, int searches, int others})
toolGroupCounts(List<ToolCallData> tools) {
  final facts = toolGroupFacts(tools);
  return (
    reads: facts.reads,
    edits: facts.edits,
    commands: facts.commands,
    searches: facts.searches,
    others: facts.others,
  );
}

/// Counts plus the file names an edit group can print, for OpenCode-style
/// activity labels (`Edited a.rs · Ran 2 commands · Read 2 files`).
({
  int reads,
  int edits,
  int commands,
  int searches,
  int others,
  List<String> editedNames,
})
toolGroupFacts(List<ToolCallData> tools) {
  var reads = 0, edits = 0, commands = 0, searches = 0, others = 0;
  final names = <String>[];
  final seen = <String>{};
  for (final tool in tools) {
    switch (tool.kind) {
      case 'read':
        reads++;
      case 'edit' || 'delete' || 'move':
        edits++;
        for (final path in tool.changedFiles) {
          final name = _fileName(path);
          if (name.isEmpty || !seen.add(name)) continue;
          names.add(name);
        }
      case 'execute':
        commands++;
      case 'search' || 'fetch':
        searches++;
      default:
        others++;
    }
  }
  return (
    reads: reads,
    edits: edits,
    commands: commands,
    searches: searches,
    others: others,
    editedNames: names,
  );
}

String _fileName(String path) {
  final slash = path.replaceAll('\\', '/');
  final i = slash.lastIndexOf('/');
  return i < 0 ? slash : slash.substring(i + 1);
}
