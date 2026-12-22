/// Incrementally removes streamed `<proposed_plan>` and `<update_plan>` bodies.
///
/// The complete tags can be split across token boundaries, so this keeps only
/// the small undecided suffix needed to recognize them. Ordinary text is passed
/// through unchanged; once a plan tag is confirmed, everything through its
/// closing tag is dropped, including the still-unterminated tail.
class PlanMarkupStreamStripper {
  static const _edgeLength = 64;
  static const _proposedOpen = '<proposed_plan';
  static const _updateOpen = '<update_plan';
  static const _proposedClose = '</proposed_plan>';
  static const _updateClose = '</update_plan>';

  int _sourceLength = 0;
  String _sourceEdge = '';
  String _pending = '';
  int _pendingStart = 0;
  bool _inPlan = false;
  String _closeTag = '';
  String _insideTail = '';
  bool _diverged = false;
  final StringBuffer _output = StringBuffer();

  String update(String text) {
    if (!_canAppend(text)) {
      _resetState();
    }
    if (text.length > _sourceLength) {
      final start = _sourceLength;
      _consume(text.substring(start), text, start);
    }
    _remember(text);

    if (_diverged) return _output.toString();
    if (_pending.isNotEmpty) return text.substring(0, _pendingStart);
    return text;
  }

  bool _canAppend(String text) {
    if (_sourceLength == 0) return true;
    if (text.length < _sourceLength) return false;
    if (_sourceEdge.isEmpty) return true;
    final edgeStart = _sourceLength - _sourceEdge.length;
    return text.substring(edgeStart, _sourceLength) == _sourceEdge;
  }

  void _resetState() {
    _sourceLength = 0;
    _sourceEdge = '';
    _pending = '';
    _pendingStart = 0;
    _inPlan = false;
    _closeTag = '';
    _insideTail = '';
    _diverged = false;
    _output.clear();
  }

  void _remember(String text) {
    _sourceLength = text.length;
    _sourceEdge = text.length <= _edgeLength
        ? text
        : text.substring(text.length - _edgeLength);
  }

  void _consume(String chunk, String fullText, int chunkStart) {
    if (_inPlan) {
      _consumeInsidePlan(chunk, fullText);
      return;
    }

    var data = chunk;
    var dataStart = chunkStart;
    if (_pending.isNotEmpty) {
      data = _pending + data;
      dataStart = _pendingStart;
      _pending = '';
    }
    _consumeOutsidePlan(data, dataStart, fullText);
  }

  void _consumeOutsidePlan(String data, int dataStart, String fullText) {
    var pos = 0;
    while (pos < data.length) {
      if (_inPlan) {
        _consumeInsidePlan(data.substring(pos), fullText);
        return;
      }

      final openIndex = data.indexOf('<', pos);
      if (openIndex < 0) {
        if (_diverged) _output.write(data.substring(pos));
        return;
      }
      if (_diverged && openIndex > pos) {
        _output.write(data.substring(pos, openIndex));
      }

      if (!_couldBeOpenTag(data, openIndex)) {
        if (_diverged) _output.write('<');
        pos = openIndex + 1;
        continue;
      }

      final tagEnd = data.indexOf('>', openIndex + 1);
      if (tagEnd < 0) {
        _pending = data.substring(openIndex);
        _pendingStart = dataStart + openIndex;
        return;
      }

      final tag = data.substring(openIndex, tagEnd + 1);
      final closeTag = _closeTagFor(tag);
      if (closeTag == null) {
        if (_diverged) _output.write(tag);
        pos = tagEnd + 1;
        continue;
      }

      if (!_diverged) {
        _output.write(fullText.substring(0, dataStart + openIndex));
        _diverged = true;
      }
      _inPlan = true;
      _closeTag = closeTag;
      _insideTail = '';
      pos = tagEnd + 1;
    }
  }

  void _consumeInsidePlan(String data, String fullText) {
    final combined = _insideTail + data;
    final closeIndex = combined.indexOf(_closeTag);
    if (closeIndex < 0) {
      final keep = combined.length < _closeTag.length - 1
          ? combined.length
          : _closeTag.length - 1;
      _insideTail = combined.substring(combined.length - keep);
      return;
    }

    final closeLength = _closeTag.length;
    _insideTail = '';
    _inPlan = false;
    _closeTag = '';
    final rest = combined.substring(closeIndex + closeLength);
    if (rest.isNotEmpty) {
      _consumeOutsidePlan(rest, 0, fullText);
    }
  }

  bool _couldBeOpenTag(String data, int index) {
    final rest = data.substring(index);
    for (final open in const [_proposedOpen, _updateOpen]) {
      if (open.startsWith(rest)) return true;
      if (rest.startsWith(open)) {
        if (rest.length == open.length) return true;
        return _isBoundary(rest.codeUnitAt(open.length));
      }
    }
    return false;
  }

  String? _closeTagFor(String tag) {
    if (_matchesOpen(tag, _proposedOpen)) return _proposedClose;
    if (_matchesOpen(tag, _updateOpen)) return _updateClose;
    return null;
  }

  bool _matchesOpen(String tag, String open) {
    if (!tag.startsWith(open)) return false;
    if (tag.length == open.length) return false;
    return _isBoundary(tag.codeUnitAt(open.length));
  }

  bool _isBoundary(int unit) {
    final digit = unit >= 0x30 && unit <= 0x39;
    final upper = unit >= 0x41 && unit <= 0x5A;
    final lower = unit >= 0x61 && unit <= 0x7A;
    return !(digit || upper || lower || unit == 0x5F);
  }
}
