import 'dart:typed_data';

class FrameTooLargeException implements Exception {
  final int maxBytes;
  FrameTooLargeException(this.maxBytes);

  @override
  String toString() => 'frame exceeded $maxBytes bytes';
}

class NdjsonFrameSplitter {
  NdjsonFrameSplitter({this.maxFrameBytes = 8 * 1024 * 1024});

  final int maxFrameBytes;
  final _buffer = <int>[];
  var _discardingFrame = false;

  List<Uint8List> push(List<int> chunk) {
    final frames = <Uint8List>[];
    var start = 0;
    for (var i = 0; i < chunk.length; i++) {
      if (_discardingFrame) {
        if (chunk[i] == 10) {
          _discardingFrame = false;
          start = i + 1;
        }
        continue;
      }
      if (chunk[i] != 10) continue;
      final length = _buffer.length + i - start;
      if (length > maxFrameBytes) {
        _buffer.clear();
        start = i + 1;
        throw FrameTooLargeException(maxFrameBytes);
      }
      final frame = <int>[..._buffer, ...chunk.sublist(start, i)];
      if (frame.isNotEmpty && frame.last == 13) frame.removeLast();
      _buffer.clear();
      start = i + 1;
      if (frame.isNotEmpty) frames.add(Uint8List.fromList(frame));
    }
    if (start < chunk.length && !_discardingFrame) {
      _buffer.addAll(chunk.sublist(start));
    }
    if (_buffer.length > maxFrameBytes) {
      _buffer.clear();
      _discardingFrame = true;
      throw FrameTooLargeException(maxFrameBytes);
    }
    return frames;
  }
}
