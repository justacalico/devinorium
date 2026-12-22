import 'package:flutter/widgets.dart';

/// Incremental splitting for streamed markdown.
///
/// Finished blocks are separated at blank lines outside fenced code. Once a
/// block is finished it never has to be parsed again; only the unterminated
/// tail changes as more tokens arrive.
class MarkdownStreamSplit {
  final List<String> stableBlocks;
  final String tail;

  const MarkdownStreamSplit(this.stableBlocks, this.tail);
}

class MarkdownStreamSplitter {
  static const _edgeLength = 64;

  int _sourceLength = 0;
  String _sourceEdge = '';
  final StringBuffer _pendingLine = StringBuffer();
  final StringBuffer _currentBlock = StringBuffer();
  List<String> _stableBlocks = [];
  bool _inFence = false;
  int _fenceUnit = 0;
  int _fenceLength = 0;

  MarkdownStreamSplit update(String text) {
    if (!_canAppend(text)) {
      _reset(text);
    } else if (text.length > _sourceLength) {
      _consume(text.substring(_sourceLength));
      _remember(text);
    }

    return MarkdownStreamSplit(_stableBlocks, '$_currentBlock$_pendingLine');
  }

  bool _canAppend(String text) {
    if (_sourceLength == 0) return true;
    if (text.length < _sourceLength) return false;
    if (_sourceEdge.isEmpty) return true;
    final edgeStart = _sourceLength - _sourceEdge.length;
    if (text.length < _sourceLength) return false;
    return text.substring(edgeStart, _sourceLength) == _sourceEdge;
  }

  void _reset(String text) {
    _pendingLine.clear();
    _currentBlock.clear();
    _stableBlocks = [];
    _inFence = false;
    _fenceUnit = 0;
    _fenceLength = 0;
    _consume(text);
    _remember(text);
  }

  void _remember(String text) {
    _sourceLength = text.length;
    _sourceEdge = text.length <= _edgeLength
        ? text
        : text.substring(text.length - _edgeLength);
  }

  void _consume(String chunk) {
    _pendingLine.write(chunk);
    if (!chunk.contains('\n')) return;

    final pending = _pendingLine.toString();
    _pendingLine.clear();
    var start = 0;
    while (true) {
      final newline = pending.indexOf('\n', start);
      if (newline < 0) break;
      _processLine(pending.substring(start, newline + 1));
      start = newline + 1;
    }
    if (start < pending.length) _pendingLine.write(pending.substring(start));
  }

  void _processLine(String line) {
    _currentBlock.write(line);
    final fence = _fenceMarker(line);
    if (_inFence) {
      if (fence != null &&
          fence.unit == _fenceUnit &&
          fence.length >= _fenceLength &&
          fence.closing) {
        _inFence = false;
      }
    } else if (fence != null) {
      _inFence = true;
      _fenceUnit = fence.unit;
      _fenceLength = fence.length;
    }

    if (!_inFence && line.trim().isEmpty) {
      final block = _currentBlock.toString();
      _currentBlock.clear();
      if (block.trim().isNotEmpty) {
        _stableBlocks.add(block);
      }
    }
  }

  _FenceMarker? _fenceMarker(String line) {
    final trimmedStart = line.trimLeft();
    if (trimmedStart.isEmpty) return null;
    final unit = trimmedStart.codeUnitAt(0);
    if (unit != 0x60 && unit != 0x7E) return null; // ` or ~
    var length = 0;
    while (length < trimmedStart.length &&
        trimmedStart.codeUnitAt(length) == unit) {
      length++;
    }
    if (length < 3) return null;
    final rest = trimmedStart.substring(length).trim();
    return _FenceMarker(unit, length, rest.isEmpty);
  }
}

class _FenceMarker {
  final int unit;
  final int length;
  final bool closing;

  const _FenceMarker(this.unit, this.length, this.closing);
}

MarkdownStreamSplit splitMarkdownStreamBlocks(String text) =>
    MarkdownStreamSplitter().update(text);

/// Renders incrementally split markdown. Stable blocks are cached as widget
/// instances, which is what actually lets Flutter skip rebuilding them; keys
/// alone only preserve identity, they do not stop a child from being built
/// again when its parent rebuilds.
class IncrementalMarkdownBlocks extends StatefulWidget {
  final MarkdownStreamSplit split;
  final Object? cacheKey;
  final Widget Function(String text) builder;

  const IncrementalMarkdownBlocks({
    super.key,
    required this.split,
    required this.builder,
    this.cacheKey,
  });

  @override
  State<IncrementalMarkdownBlocks> createState() =>
      _IncrementalMarkdownBlocksState();
}

class _IncrementalMarkdownBlocksState extends State<IncrementalMarkdownBlocks> {
  final Map<int, ({String text, Widget widget})> _stableCache = {};
  Object? _cacheKey;

  @override
  void didUpdateWidget(covariant IncrementalMarkdownBlocks oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.cacheKey, _cacheKey)) {
      _stableCache.clear();
      _cacheKey = widget.cacheKey;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!identical(widget.cacheKey, _cacheKey)) {
      _stableCache.clear();
      _cacheKey = widget.cacheKey;
    }
    final blocks = widget.split.stableBlocks;
    final children = <Widget>[
      for (var i = 0; i < blocks.length; i++) _stableBlock(i, blocks[i]),
      if (widget.split.tail.isNotEmpty)
        KeyedSubtree(
          key: const ValueKey('live-markdown-tail'),
          child: widget.builder(widget.split.tail),
        ),
    ];
    if (_stableCache.length > blocks.length) {
      _stableCache.removeWhere((index, _) => index >= blocks.length);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }

  Widget _stableBlock(int index, String text) {
    final cached = _stableCache[index];
    final child = cached != null && cached.text == text
        ? cached.widget
        : widget.builder(text);
    _stableCache[index] = (text: text, widget: child);
    return KeyedSubtree(key: ValueKey('stable-markdown-$index'), child: child);
  }
}
