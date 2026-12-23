import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../utils/transcript_insertion.dart';
import 'speech_recorder.dart';
import 'speech_socket.dart';

enum VoiceInputPhase {
  idle,
  preparing,
  recording,
  transcribing,
  postProcessing,
  error,
}

class VoiceInputState {
  final VoiceInputPhase phase;
  final String? error;
  final String? errorCode;
  final String? errorAction;
  final String partialText;
  final double level;

  const VoiceInputState({
    required this.phase,
    this.error,
    this.errorCode,
    this.errorAction,
    this.partialText = '',
    this.level = 0,
  });

  bool get busy =>
      phase == VoiceInputPhase.preparing ||
      phase == VoiceInputPhase.recording ||
      phase == VoiceInputPhase.transcribing ||
      phase == VoiceInputPhase.postProcessing;

  static const idle = VoiceInputState(phase: VoiceInputPhase.idle);
}

typedef VoiceDraftReader = VoiceDraftSnapshot? Function();
typedef VoiceDraftCommit =
    void Function(String text, ({int start, int end}) selection);
typedef VoiceTranscriberFactory =
    Future<VoiceSocketTranscriber> Function(VoiceDraftSnapshot draft);

class Pcm16Chunker {
  Pcm16Chunker({this.maxChunkBytes = 32000});

  final int maxChunkBytes;
  final BytesBuilder _pending = BytesBuilder(copy: false);

  List<Uint8List> add(Uint8List bytes) {
    final input = BytesBuilder(copy: false)
      ..add(_pending.takeBytes())
      ..add(bytes);
    final data = input.takeBytes();
    final chunks = <Uint8List>[];
    var offset = 0;
    while (data.length - offset >= maxChunkBytes) {
      chunks.add(
        Uint8List.fromList(data.sublist(offset, offset + maxChunkBytes)),
      );
      offset += maxChunkBytes;
    }
    if (offset < data.length) _pending.add(data.sublist(offset));
    return chunks;
  }

  Uint8List flush() => _pending.takeBytes();
}

double pcm16Level(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  var sumSquares = 0.0;
  var count = 0;
  for (var offset = 0; offset + 1 < bytes.length; offset += 2) {
    final sample = data.getInt16(offset, Endian.little) / 32768.0;
    sumSquares += sample * sample;
    count += 1;
  }
  if (count == 0) return 0;
  return math.min(1, math.sqrt(sumSquares / count) * 5);
}

class VoiceInputController extends ChangeNotifier {
  VoiceInputController({
    required VoiceDraftReader draftReader,
    required VoiceDraftCommit draftCommit,
    required VoiceTranscriberFactory createTranscriber,
    SpeechAudioRecorder? audioRecorder,
  }) : _readDraft = draftReader,
       _commitDraft = draftCommit,
       _transcriberFactory = createTranscriber,
       _recorder = audioRecorder;

  final VoiceDraftReader _readDraft;
  final VoiceDraftCommit _commitDraft;
  final VoiceTranscriberFactory _transcriberFactory;
  SpeechAudioRecorder? _recorder;

  static VoiceInputController? _active;

  static void cancelActive() {
    final active = _active;
    if (active != null && active.state.busy) {
      unawaited(active.cancel());
    }
  }

  VoiceInputState _state = VoiceInputState.idle;
  VoiceInputState get state => _state;

  VoiceSocketTranscriber? _transcriber;
  StreamSubscription<Uint8List>? _audioSubscription;
  StreamSubscription<SpeechTranscriptUpdate>? _transcriptSubscription;
  StreamSubscription<void>? _postProcessingSubscription;
  VoiceDraftSnapshot? _capturedDraft;
  Pcm16Chunker? _chunker;
  bool _stopping = false;
  bool _disposed = false;
  int _generation = 0;

  void reportError(String message, {String? code, String? action}) {
    _setError(message, code: code, action: action);
  }

  Future<void> start() async {
    if (_state.busy) return;
    final active = _active;
    if (active != null && active != this && active.state.busy) {
      _setError(
        'Another voice recording is already active.',
        code: 'already-recording',
        action: 'retry',
      );
      return;
    }
    final initiatingDraft = _readDraft();
    if (initiatingDraft == null) {
      _setError(
        'This draft is no longer available.',
        code: 'draft-unavailable',
        action: 'retry',
      );
      return;
    }

    _active = this;
    _stopping = false;
    final generation = ++_generation;
    _setState(const VoiceInputState(phase: VoiceInputPhase.preparing));

    VoiceSocketTranscriber? transcriber;
    Stream<Uint8List>? audioStream;
    try {
      final recorder = _recorder ??= RecordSpeechAudioRecorder();
      final permission = await recorder.requestPermission();
      if (generation != _generation) {
        await _discardStart(transcriber);
        return;
      }
      if (!permission) {
        throw const _VoiceStartException(
          'microphone-blocked',
          'Microphone access is required for voice input.',
          action: 'retry',
        );
      }
      transcriber = await _transcriberFactory(initiatingDraft);
      if (generation != _generation) {
        await _discardStart(transcriber);
        return;
      }
      final captured = _readDraft();
      if (captured == null || captured.ownerKey != initiatingDraft.ownerKey) {
        throw const _VoiceStartException(
          'draft-unavailable',
          'This draft is no longer available.',
          action: 'retry',
        );
      }
      audioStream = await recorder.start();
      if (generation != _generation) {
        await _discardStart(transcriber);
        return;
      }
      final chunker = Pcm16Chunker();
      _chunker = chunker;
      final socket = transcriber;
      _audioSubscription = audioStream.listen(
        (bytes) {
          final level = pcm16Level(bytes);
          for (final chunk in chunker.add(bytes)) {
            socket.sendAudio(chunk);
          }
          if (_state.phase == VoiceInputPhase.recording) {
            _setState(
              VoiceInputState(
                phase: VoiceInputPhase.recording,
                partialText: _state.partialText,
                level: level,
              ),
            );
          }
        },
        onError: (Object error) {
          if (!_stopping) {
            _setError(
              'The microphone disconnected.',
              code: 'microphone-disconnected',
              action: 'retry',
            );
          }
        },
      );
      _transcriber = transcriber;
      _capturedDraft = captured;
      _transcriptSubscription = transcriber.updates.listen(
        (update) {
          if (!_state.busy) return;
          _setState(
            VoiceInputState(
              phase: _state.phase,
              partialText: update.text,
              level: _state.level,
            ),
          );
        },
        onError: (Object error) {
          if (!_state.busy || _stopping) return;
          unawaited(
            _failActive(
              error is SpeechSocketException
                  ? error.message
                  : 'Voice transcription failed.',
            ),
          );
        },
      );
      _postProcessingSubscription = transcriber.postProcessingEvents.listen((
        _,
      ) {
        if (_state.phase != VoiceInputPhase.transcribing) return;
        _setState(
          VoiceInputState(
            phase: VoiceInputPhase.postProcessing,
            partialText: _state.partialText,
          ),
        );
      });
      _setState(const VoiceInputState(phase: VoiceInputPhase.recording));
    } on _VoiceStartException catch (error) {
      await _discardStart(transcriber);
      if (generation != _generation) return;
      _setError(error.message, code: error.code, action: error.action);
    } catch (error) {
      await _discardStart(transcriber);
      if (generation != _generation) return;
      _setError(
        error is SpeechSocketException
            ? error.message
            : 'Could not start voice input.',
        code: error is SpeechSocketException ? 'unavailable' : 'start-failed',
        action: 'retry',
      );
    }
  }

  Future<void> stop() async {
    if (_state.phase != VoiceInputPhase.recording || _stopping) return;
    _stopping = true;
    final generation = _generation;
    final transcriber = _transcriber;
    final captured = _capturedDraft;
    _setState(
      VoiceInputState(
        phase: VoiceInputPhase.transcribing,
        partialText: _state.partialText,
      ),
    );
    try {
      await _recorder?.stop();
      await _audioSubscription?.cancel();
      if (generation != _generation) return;
      _audioSubscription = null;
      final tail = _chunker?.flush() ?? Uint8List(0);
      if (tail.isNotEmpty) transcriber?.sendAudio(tail);
      _chunker = null;
      if (transcriber == null || captured == null) {
        throw const SpeechSocketException('voice transcription unavailable');
      }
      final finishDraft = _readDraft();
      final contextDraft = finishDraft?.ownerKey == captured.ownerKey
          ? finishDraft!
          : captured;
      final transcript = await transcriber.finish(
        draftText: contextDraft.text,
        draftSelectionStart: contextDraft.selection.start,
        draftSelectionEnd: contextDraft.selection.end,
      );
      if (generation != _generation) return;
      await _transcriptSubscription?.cancel();
      _transcriptSubscription = null;
      await _postProcessingSubscription?.cancel();
      _postProcessingSubscription = null;
      final result = resolveTranscriptCommit(
        captured,
        _readDraft(),
        transcript,
        transcriber.language,
      );
      switch (result) {
        case TranscriptCommit():
          _commitDraft(result.text, result.selection);
          _resetIdle();
        case TranscriptCommitStale():
          _setError(
            'The draft changed while voice input was running. The transcript was not added.',
            code: 'draft-changed',
          );
        case TranscriptCommitEmpty():
          _setError('No speech was recognized.', code: 'no-speech');
      }
    } catch (error) {
      if (generation == _generation) {
        _setError(
          error is SpeechSocketException
              ? error.message
              : 'Could not transcribe this recording.',
          code: 'transcription-failed',
          action: 'retry',
        );
      }
    } finally {
      _stopping = false;
      if (generation == _generation) {
        await _releaseTranscriptionObjects();
      }
    }
  }

  Future<void> cancel() async {
    _generation += 1;
    if (!_state.busy) {
      if (_state.phase == VoiceInputPhase.error) _resetIdle();
      return;
    }
    await _audioSubscription?.cancel();
    _audioSubscription = null;
    await _transcriptSubscription?.cancel();
    _transcriptSubscription = null;
    await _postProcessingSubscription?.cancel();
    _postProcessingSubscription = null;
    try {
      await _recorder?.cancel();
    } catch (_) {}
    final transcriber = _transcriber;
    _transcriber = null;
    if (transcriber != null) {
      unawaited(transcriber.cancel().catchError((_) {}));
    }
    _resetIdle();
  }

  Future<void> _failActive(String message) async {
    if (!_state.busy) return;
    final generation = ++_generation;
    await _audioSubscription?.cancel();
    _audioSubscription = null;
    await _transcriptSubscription?.cancel();
    _transcriptSubscription = null;
    await _postProcessingSubscription?.cancel();
    _postProcessingSubscription = null;
    try {
      await _recorder?.cancel();
    } catch (_) {}
    final transcriber = _transcriber;
    _transcriber = null;
    if (transcriber != null) {
      unawaited(transcriber.cancel().catchError((_) {}));
    }
    if (generation == _generation) {
      _setError(message, code: 'transcription-failed', action: 'retry');
    }
  }

  Future<void> _discardStart(VoiceSocketTranscriber? transcriber) async {
    try {
      await _recorder?.cancel();
    } catch (_) {}
    if (transcriber != null) {
      unawaited(transcriber.cancel().catchError((_) {}));
    }
  }

  Future<void> _releaseTranscriptionObjects() async {
    await _transcriptSubscription?.cancel();
    _transcriptSubscription = null;
    await _postProcessingSubscription?.cancel();
    _postProcessingSubscription = null;
    final transcriber = _transcriber;
    _transcriber = null;
    if (transcriber != null) {
      unawaited(transcriber.cancel().catchError((_) {}));
    }
    if (identical(_active, this)) _active = null;
  }

  void _resetIdle() {
    _capturedDraft = null;
    if (identical(_active, this)) _active = null;
    _setState(VoiceInputState.idle);
  }

  void _setError(String message, {String? code, String? action}) {
    _capturedDraft = null;
    _chunker = null;
    if (identical(_active, this)) _active = null;
    _setState(
      VoiceInputState(
        phase: VoiceInputPhase.error,
        error: message,
        errorCode: code,
        errorAction: action,
      ),
    );
  }

  void _setState(VoiceInputState state) {
    _state = state;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation += 1;
    if (_state.busy) unawaited(cancel());
    final recorder = _recorder;
    if (recorder != null) unawaited(recorder.dispose());
    super.dispose();
  }
}

class _VoiceStartException implements Exception {
  final String code;
  final String message;
  final String? action;

  const _VoiceStartException(this.code, this.message, {this.action});
}
