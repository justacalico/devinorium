import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../terminal/web_socket_factory.dart';

typedef SpeechWebSocketConnector =
    WebSocketChannel Function(Uri uri, {String? token});

class SpeechTranscriptUpdate {
  final int revision;
  final String committed;
  final String tentative;

  const SpeechTranscriptUpdate({
    required this.revision,
    required this.committed,
    required this.tentative,
  });

  String get text => committed + tentative;
}

const _draftContextLimit = 1024;

bool _splitsSurrogatePair(String text, int position) =>
    position > 0 &&
    position < text.length &&
    text.codeUnitAt(position - 1) >= 0xd800 &&
    text.codeUnitAt(position - 1) <= 0xdbff &&
    text.codeUnitAt(position) >= 0xdc00 &&
    text.codeUnitAt(position) <= 0xdfff;

({String text, int selectionStart, int selectionEnd}) limitedSpeechDraftContext(
  String text,
  int selectionStart,
  int selectionEnd,
) {
  final start = selectionStart.clamp(0, text.length);
  final end = selectionEnd.clamp(start, text.length);
  var beforeStart = math.max(0, start - _draftContextLimit);
  if (_splitsSurrogatePair(text, beforeStart)) beforeStart += 1;
  var selectedEnd = math.min(end, start + _draftContextLimit);
  if (_splitsSurrogatePair(text, selectedEnd)) selectedEnd -= 1;
  var afterEnd = math.min(text.length, end + _draftContextLimit);
  if (_splitsSurrogatePair(text, afterEnd)) afterEnd -= 1;
  final before = text.substring(beforeStart, start);
  final selected = text.substring(start, selectedEnd);
  final after = text.substring(end, afterEnd);
  return (
    text: before + selected + after,
    selectionStart: before.length,
    selectionEnd: before.length + selected.length,
  );
}

class SpeechSocketException implements Exception {
  final String message;

  const SpeechSocketException(this.message);

  @override
  String toString() => message;
}

class VoiceSocketTranscriber {
  VoiceSocketTranscriber._(this._channel, this.language, this._finishTimeout);

  final WebSocketChannel _channel;
  final String language;
  final Duration _finishTimeout;
  final _updates = StreamController<SpeechTranscriptUpdate>.broadcast();
  final _postProcessing = StreamController<void>.broadcast();
  final _ready = Completer<void>();
  final _finished = Completer<String>();
  StreamSubscription<dynamic>? _subscription;
  bool _finishSent = false;
  bool _closed = false;

  static Future<VoiceSocketTranscriber> connect({
    required Uri uri,
    String? token,
    String? language,
    bool removeFillers = false,
    List<String> vocabulary = const [],
    String? draftText,
    int draftSelectionStart = 0,
    int draftSelectionEnd = 0,
    SpeechWebSocketConnector connector = connectTerminalWebSocket,
    Duration readyTimeout = const Duration(seconds: 15),
    Duration finishTimeout = const Duration(seconds: 120),
  }) async {
    final transcriber = VoiceSocketTranscriber._(
      connector(uri, token: token),
      language == null || language.isEmpty ? 'auto' : language,
      finishTimeout,
    );
    final startDraft = draftText == null
        ? null
        : limitedSpeechDraftContext(
            draftText,
            draftSelectionStart,
            draftSelectionEnd,
          );
    transcriber._listen();
    transcriber._channel.sink.add(
      jsonEncode({
        'type': 'start',
        'options': {
          if (language != null && language.isNotEmpty && language != 'auto')
            'language': language,
          'remove_fillers': removeFillers,
          if (vocabulary.isNotEmpty) 'vocabulary': vocabulary,
        },
        'audioEncoding': 'pcm16',
        'partialText': true,
        if (startDraft != null)
          'draft': {
            'text': startDraft.text,
            'selection': {
              'start': startDraft.selectionStart,
              'end': startDraft.selectionEnd,
            },
          },
      }),
    );
    try {
      await transcriber.ready.timeout(
        readyTimeout,
        onTimeout: () {
          throw const SpeechSocketException('voice transcription timed out');
        },
      );
    } catch (_) {
      unawaited(transcriber.cancel().catchError((_) {}));
      rethrow;
    }
    return transcriber;
  }

  Future<void> get ready => _ready.future;

  Stream<SpeechTranscriptUpdate> get updates => _updates.stream;

  Stream<void> get postProcessingEvents => _postProcessing.stream;

  void sendAudio(Uint8List bytes) {
    if (_closed) return;
    _channel.sink.add(bytes);
  }

  Future<String> finish({
    String? draftText,
    int draftSelectionStart = 0,
    int draftSelectionEnd = 0,
  }) {
    if (!_finishSent) {
      _finishSent = true;
      final draft = draftText == null
          ? null
          : limitedSpeechDraftContext(
              draftText,
              draftSelectionStart,
              draftSelectionEnd,
            );
      _channel.sink.add(
        jsonEncode({
          'type': 'finish',
          if (draft != null)
            'draft': {
              'text': draft.text,
              'selection': {
                'start': draft.selectionStart,
                'end': draft.selectionEnd,
              },
            },
        }),
      );
    }
    return _finished.future.timeout(
      _finishTimeout,
      onTimeout: () {
        throw const SpeechSocketException('voice transcription timed out');
      },
    );
  }

  Future<void> cancel() async {
    _closed = true;
    if (!_finished.isCompleted) {
      if (_finishSent) {
        _finished.completeError(const SpeechSocketException('cancelled'));
      } else {
        _finished.complete('');
      }
    }
    if (!_ready.isCompleted) {
      _ready.completeError(const SpeechSocketException('cancelled'));
    }
    await _subscription?.cancel();
    await _channel.sink.close();
    await _updates.close();
    await _postProcessing.close();
  }

  void _listen() {
    _subscription = _channel.stream.listen(
      (event) {
        if (event is! String) return;
        final decoded = jsonDecode(event);
        if (decoded is! Map<String, dynamic>) return;
        switch (decoded['type']) {
          case 'ready':
            if (!_ready.isCompleted) _ready.complete();
          case 'update':
            final text = decoded['text'];
            if (text is Map<String, dynamic>) {
              _updates.add(
                SpeechTranscriptUpdate(
                  revision: (decoded['revision'] as num?)?.toInt() ?? 0,
                  committed: text['committed'] as String? ?? '',
                  tentative: text['tentative'] as String? ?? '',
                ),
              );
            }
          case 'postprocessing':
            _postProcessing.add(null);
          case 'finished':
            if (!_finished.isCompleted) {
              _finished.complete(decoded['text'] as String? ?? '');
            }
          case 'error':
            final error = SpeechSocketException(
              decoded['message'] as String? ?? 'voice transcription failed',
            );
            if (!_ready.isCompleted) {
              _ready.completeError(error);
            } else if (_finishSent && !_finished.isCompleted) {
              _finished.completeError(error);
            } else {
              _updates.addError(error);
            }
        }
      },
      onError: (Object error) {
        if (!_ready.isCompleted) _ready.completeError(error);
        if (!_finished.isCompleted) _finished.completeError(error);
      },
      onDone: () {
        _closed = true;
        if (!_ready.isCompleted) {
          _ready.completeError(
            const SpeechSocketException('connection closed'),
          );
        }
        if (!_finished.isCompleted) {
          _finished.completeError(
            const SpeechSocketException('connection closed'),
          );
        }
      },
    );
  }
}
