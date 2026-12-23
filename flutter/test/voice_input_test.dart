import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:async/async.dart';
import 'package:devinorium_frontend/services/speech_recorder.dart';
import 'package:devinorium_frontend/services/speech_socket.dart';
import 'package:devinorium_frontend/services/voice_input_controller.dart';
import 'package:devinorium_frontend/utils/transcript_insertion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _RecordingSink extends DelegatingStreamSink<dynamic>
    implements WebSocketSink {
  final StreamController<dynamic> controller;
  final sent = <dynamic>[];
  bool closed = false;

  _RecordingSink(this.controller) : super(controller.sink);

  @override
  void add(dynamic data) {
    if (closed) return;
    sent.add(data);
    super.add(data);
  }

  @override
  Future close([int? closeCode, String? closeReason]) async {
    closed = true;
    await controller.close();
  }
}

class _FakeWebSocketChannel extends StreamChannelMixin<dynamic>
    implements WebSocketChannel {
  final incoming = StreamController<dynamic>(sync: true);
  final sentController = StreamController<dynamic>(sync: true);
  late final recordingSink = _RecordingSink(sentController);
  List<dynamic> get sent => recordingSink.sent;

  @override
  String? get protocol => null;

  @override
  int? get closeCode => null;

  @override
  String? get closeReason => null;

  @override
  Future<void> get ready => Future.value();

  @override
  Stream get stream => incoming.stream;

  @override
  WebSocketSink get sink => recordingSink;

  Future<void> dispose() async {
    await incoming.close();
    await sentController.close();
  }
}

class _FakeRecorder implements SpeechAudioRecorder {
  final audio = StreamController<Uint8List>(sync: true);
  bool permission;
  bool started = false;
  bool stopped = false;
  bool cancelled = false;

  _FakeRecorder({this.permission = true});

  @override
  Future<bool> requestPermission() async => permission;

  @override
  Future<Stream<Uint8List>> start() async {
    started = true;
    return audio.stream;
  }

  @override
  Future<void> stop() async {
    stopped = true;
  }

  @override
  Future<void> cancel() async {
    cancelled = true;
  }

  @override
  Future<void> dispose() async {
    await audio.close();
  }
}

VoiceDraftSnapshot _draft(String text) => VoiceDraftSnapshot(
  ownerKey: 'thread',
  text: text,
  selection: (start: text.length, end: text.length),
);

void main() {
  test('speech cleanup context does not split surrogate pairs', () {
    final before = '${'x' * 175}😀${'a' * 1023}sel${'z' * 1200}';
    final context = limitedSpeechDraftContext(before, 1200, 1203);
    expect(context.text.startsWith('aaaaaaaaaa'), isTrue);

    final ending = '${'a' * 1023}😀tail';
    final clipped = limitedSpeechDraftContext(ending, 0, ending.length);
    expect(clipped.selectionEnd, 1023);
    expect(clipped.text.endsWith('😀'), isFalse);
  });

  test('Pcm16Chunker preserves partial samples across chunks', () {
    final chunker = Pcm16Chunker(maxChunkBytes: 8);
    expect(chunker.add(Uint8List.fromList([1, 2, 3])), isEmpty);
    final chunks = chunker.add(Uint8List.fromList([4, 5, 6, 7, 8, 9, 10]));

    expect(chunks, hasLength(1));
    expect(chunks.single, [1, 2, 3, 4, 5, 6, 7, 8]);
    expect(chunker.flush(), [9, 10]);
  });

  test('speech cleanup context is limited around the selection', () {
    final text = '${'x' * 176}${'a' * 1024}sel${'z' * 1200}';
    final context = limitedSpeechDraftContext(text, 1200, 1203);

    expect(context.text.length, 1024 + 3 + 1024);
    expect(context.selectionStart, 1024);
    expect(context.selectionEnd, 1027);
    expect(context.text.substring(1024, 1027), 'sel');
    expect(context.text, isNot(contains('x')));
  });

  test('pcm16Level measures loudness without clipping', () {
    final silence = Uint8List(8);
    final loud = Uint8List(8);
    ByteData.sublistView(loud).setInt16(0, 32767, Endian.little);
    ByteData.sublistView(loud).setInt16(2, 32767, Endian.little);
    ByteData.sublistView(loud).setInt16(4, 32767, Endian.little);
    ByteData.sublistView(loud).setInt16(6, 32767, Endian.little);

    expect(pcm16Level(silence), 0);
    expect(pcm16Level(loud), 1);
  });

  test('VoiceSocketTranscriber uses the voice wire protocol', () async {
    late _FakeWebSocketChannel channel;
    final connectFuture = VoiceSocketTranscriber.connect(
      uri: Uri.parse('ws://example.test/ws/voice'),
      token: 'token',
      language: 'en',
      removeFillers: true,
      vocabulary: const ['Devinorium'],
      draftText: 'draft',
      draftSelectionStart: 1,
      draftSelectionEnd: 3,
      connector: (uri, {token}) {
        expect(uri.path, '/ws/voice');
        expect(token, 'token');
        channel = _FakeWebSocketChannel();
        return channel;
      },
    );
    await pumpEventQueue();

    final start = jsonDecode(channel.sent.single as String);
    expect(start['type'], 'start');
    expect(start['audioEncoding'], 'pcm16');
    expect(start['partialText'], isTrue);
    expect(start['options'], {
      'language': 'en',
      'remove_fillers': true,
      'vocabulary': ['Devinorium'],
    });
    expect(start['draft']['selection'], {'start': 1, 'end': 3});

    channel.incoming.add(jsonEncode({'type': 'ready'}));
    final transcriber = await connectFuture;
    expect(transcriber.language, 'en');
    final updates = transcriber.updates.first;
    channel.incoming.add(
      jsonEncode({
        'type': 'update',
        'revision': 2,
        'text': {'committed': 'hello', 'tentative': ' there'},
      }),
    );
    final update = await updates;
    expect(update.revision, 2);
    expect(update.text, 'hello there');

    final finished = transcriber.finish();
    await pumpEventQueue();
    expect(jsonDecode(channel.sent.last as String)['type'], 'finish');
    channel.incoming.add(
      jsonEncode({'type': 'finished', 'text': 'hello there'}),
    );
    expect(await finished, 'hello there');
  });

  test('socket readiness and finish wait have timeouts', () async {
    late _FakeWebSocketChannel channel;
    final connectFuture = VoiceSocketTranscriber.connect(
      uri: Uri.parse('ws://example.test/ws/voice'),
      readyTimeout: const Duration(milliseconds: 1),
      connector: (uri, {token}) {
        channel = _FakeWebSocketChannel();
        return channel;
      },
    );
    await expectLater(connectFuture, throwsA(isA<SpeechSocketException>()));

    channel = _FakeWebSocketChannel();
    final transcriberFuture = VoiceSocketTranscriber.connect(
      uri: Uri.parse('ws://example.test/ws/voice'),
      finishTimeout: const Duration(milliseconds: 1),
      connector: (uri, {token}) => channel,
    );
    await pumpEventQueue();
    channel.incoming.add(jsonEncode({'type': 'ready'}));
    final transcriber = await transcriberFuture;

    await expectLater(
      transcriber.finish(),
      throwsA(isA<SpeechSocketException>()),
    );
  });

  test('socket errors surface before readiness', () async {
    late _FakeWebSocketChannel channel;
    final connectFuture = VoiceSocketTranscriber.connect(
      uri: Uri.parse('ws://example.test/ws/voice'),
      connector: (uri, {token}) {
        channel = _FakeWebSocketChannel();
        return channel;
      },
    );
    await pumpEventQueue();
    channel.incoming.add(
      jsonEncode({'type': 'error', 'message': 'missing model'}),
    );

    await expectLater(connectFuture, throwsA(isA<SpeechSocketException>()));
  });

  test('controller streams audio and commits the final transcript', () async {
    late _FakeWebSocketChannel channel;
    final recorder = _FakeRecorder();
    var draftText = '你好';
    var selection = (start: 0, end: 0);
    final controller = VoiceInputController(
      draftReader: () => _draft(draftText),
      draftCommit: (text, nextSelection) {
        draftText = text;
        selection = nextSelection;
      },
      createTranscriber: (draft) {
        return VoiceSocketTranscriber.connect(
          uri: Uri.parse('ws://example.test/ws/voice'),
          language: 'zh',
          draftText: draft.text,
          draftSelectionStart: draft.selection.start,
          draftSelectionEnd: draft.selection.end,
          connector: (uri, {token}) {
            channel = _FakeWebSocketChannel();
            return channel;
          },
        );
      },
      audioRecorder: recorder,
    );
    addTearDown(controller.dispose);

    final starting = controller.start();
    await pumpEventQueue();
    await pumpEventQueue();
    expect(recorder.started, isFalse);
    channel.incoming.add(jsonEncode({'type': 'ready'}));
    await starting;
    await pumpEventQueue();
    expect(controller.state.phase, VoiceInputPhase.recording);

    recorder.audio.add(Uint8List.fromList(List.filled(32001, 1)));
    await pumpEventQueue();
    expect(channel.sent.whereType<Uint8List>(), isNotEmpty);

    final stopping = controller.stop();
    for (var i = 0; i < 5; i++) {
      await pumpEventQueue();
    }
    expect(recorder.stopped, isTrue);
    expect(
      channel.sent
          .whereType<String>()
          .map(jsonDecode)
          .any((frame) => frame is Map && frame['type'] == 'finish'),
      isTrue,
    );
    channel.incoming.add(jsonEncode({'type': 'finished', 'text': '世界'}));
    await stopping;
    await pumpEventQueue();

    expect(draftText, '你好世界');
    expect(selection.start, draftText.length);
    expect(controller.state.phase, VoiceInputPhase.idle);
  });

  test(
    'controller cancellation stops recording without committing text',
    () async {
      late _FakeWebSocketChannel channel;
      final recorder = _FakeRecorder();
      var draftText = 'draft';
      final controller = VoiceInputController(
        draftReader: () => _draft(draftText),
        draftCommit: (text, _) => draftText = text,
        createTranscriber: (draft) {
          return VoiceSocketTranscriber.connect(
            uri: Uri.parse('ws://example.test/ws/voice'),
            connector: (uri, {token}) {
              channel = _FakeWebSocketChannel();
              return channel;
            },
          );
        },
        audioRecorder: recorder,
      );
      addTearDown(controller.dispose);

      final starting = controller.start();
      await pumpEventQueue();
      await pumpEventQueue();
      channel.incoming.add(jsonEncode({'type': 'ready'}));
      await starting;
      expect(controller.state.phase, VoiceInputPhase.recording);

      await controller.cancel();

      expect(recorder.cancelled, isTrue);
      expect(draftText, 'draft');
      expect(controller.state.phase, VoiceInputPhase.idle);
    },
  );

  test('cancelling while transcribing discards the late transcript', () async {
    late _FakeWebSocketChannel channel;
    final recorder = _FakeRecorder();
    var draftText = 'draft';
    final controller = VoiceInputController(
      draftReader: () => _draft(draftText),
      draftCommit: (text, _) => draftText = text,
      createTranscriber: (_) => VoiceSocketTranscriber.connect(
        uri: Uri.parse('ws://example.test/ws/voice'),
        connector: (uri, {token}) {
          channel = _FakeWebSocketChannel();
          return channel;
        },
      ),
      audioRecorder: recorder,
    );
    addTearDown(controller.dispose);

    final starting = controller.start();
    await pumpEventQueue();
    await pumpEventQueue();
    channel.incoming.add(jsonEncode({'type': 'ready'}));
    await starting;

    final stopping = controller.stop();
    for (var i = 0; i < 4; i++) {
      await pumpEventQueue();
    }
    expect(controller.state.phase, VoiceInputPhase.transcribing);

    await controller.cancel();
    channel.incoming.add(
      jsonEncode({'type': 'finished', 'text': 'late transcript'}),
    );
    await stopping;
    await pumpEventQueue();

    expect(draftText, 'draft');
    expect(controller.state.phase, VoiceInputPhase.idle);
  });

  test('cancelling during preparation aborts the late start', () async {
    late _FakeWebSocketChannel channel;
    final recorder = _FakeRecorder();
    final transcriberReady = Completer<VoiceSocketTranscriber>();
    final controller = VoiceInputController(
      draftReader: () => _draft('draft'),
      draftCommit: (_, _) {},
      createTranscriber: (_) => transcriberReady.future,
      audioRecorder: recorder,
    );
    addTearDown(controller.dispose);

    final starting = controller.start();
    await pumpEventQueue();
    await pumpEventQueue();
    expect(controller.state.phase, VoiceInputPhase.preparing);

    await controller.cancel();
    final connecting = VoiceSocketTranscriber.connect(
      uri: Uri.parse('ws://example.test/ws/voice'),
      connector: (uri, {token}) {
        channel = _FakeWebSocketChannel();
        return channel;
      },
    );
    transcriberReady.complete(connecting);
    await pumpEventQueue();
    channel.incoming.add(jsonEncode({'type': 'ready'}));
    await starting;
    await pumpEventQueue();

    expect(recorder.started, isFalse);
    expect(controller.state.phase, VoiceInputPhase.idle);
  });

  test('finish carries the current draft for cleanup context', () async {
    late _FakeWebSocketChannel channel;
    final recorder = _FakeRecorder();
    var draftText = 'before';
    final controller = VoiceInputController(
      draftReader: () => _draft(draftText),
      draftCommit: (text, _) => draftText = text,
      createTranscriber: (draft) {
        expect(draft.text, 'before');
        return VoiceSocketTranscriber.connect(
          uri: Uri.parse('ws://example.test/ws/voice'),
          connector: (uri, {token}) {
            channel = _FakeWebSocketChannel();
            return channel;
          },
        );
      },
      audioRecorder: recorder,
    );
    addTearDown(controller.dispose);

    final starting = controller.start();
    await pumpEventQueue();
    await pumpEventQueue();
    channel.incoming.add(jsonEncode({'type': 'ready'}));
    await starting;
    expect(controller.state.phase, VoiceInputPhase.recording);
    draftText = 'before typed';

    final stopping = controller.stop();
    for (var i = 0; i < 5; i++) {
      await pumpEventQueue();
    }
    final finish = channel.sent
        .whereType<String>()
        .map(jsonDecode)
        .whereType<Map<String, dynamic>>()
        .firstWhere((frame) => frame['type'] == 'finish');
    expect(finish['draft']['text'], 'before typed');
    expect(finish['draft']['selection'], {'start': 12, 'end': 12});

    channel.incoming.add(jsonEncode({'type': 'finished', 'text': 'dictated'}));
    await stopping;
    expect(draftText, 'before typed dictated');
  });

  test('postprocessing events advance the controller phase', () async {
    late _FakeWebSocketChannel channel;
    final recorder = _FakeRecorder();
    final controller = VoiceInputController(
      draftReader: () => _draft('draft'),
      draftCommit: (_, _) {},
      createTranscriber: (_) => VoiceSocketTranscriber.connect(
        uri: Uri.parse('ws://example.test/ws/voice'),
        connector: (uri, {token}) {
          channel = _FakeWebSocketChannel();
          return channel;
        },
      ),
      audioRecorder: recorder,
    );
    addTearDown(controller.dispose);

    final starting = controller.start();
    await pumpEventQueue();
    await pumpEventQueue();
    channel.incoming.add(jsonEncode({'type': 'ready'}));
    await starting;

    final stopping = controller.stop();
    for (var i = 0; i < 5; i++) {
      await pumpEventQueue();
    }
    channel.incoming.add(jsonEncode({'type': 'postprocessing'}));
    await pumpEventQueue();
    expect(controller.state.phase, VoiceInputPhase.postProcessing);

    channel.incoming.add(jsonEncode({'type': 'finished', 'text': 'cleaned'}));
    await stopping;
    expect(controller.state.phase, VoiceInputPhase.idle);
  });

  test('socket failures during recording stop the microphone', () async {
    late _FakeWebSocketChannel channel;
    final recorder = _FakeRecorder();
    final controller = VoiceInputController(
      draftReader: () => _draft('draft'),
      draftCommit: (_, _) {},
      createTranscriber: (_) => VoiceSocketTranscriber.connect(
        uri: Uri.parse('ws://example.test/ws/voice'),
        connector: (uri, {token}) {
          channel = _FakeWebSocketChannel();
          return channel;
        },
      ),
      audioRecorder: recorder,
    );
    addTearDown(controller.dispose);

    final starting = controller.start();
    await pumpEventQueue();
    await pumpEventQueue();
    channel.incoming.add(jsonEncode({'type': 'ready'}));
    await starting;
    expect(controller.state.phase, VoiceInputPhase.recording);

    channel.incoming.add(
      jsonEncode({'type': 'error', 'message': 'model crashed'}),
    );
    for (var i = 0; i < 5; i++) {
      await pumpEventQueue();
    }

    expect(controller.state.phase, VoiceInputPhase.error);
    expect(controller.state.error, 'model crashed');
    expect(controller.state.errorCode, 'transcription-failed');
    expect(recorder.cancelled, isTrue);
  });

  testWidgets('controller reports microphone permission errors', (
    tester,
  ) async {
    final recorder = _FakeRecorder(permission: false);
    final controller = VoiceInputController(
      draftReader: () => _draft(''),
      draftCommit: (_, _) {},
      createTranscriber: (_) => throw StateError('must not connect'),
      audioRecorder: recorder,
    );
    addTearDown(controller.dispose);

    await controller.start();

    expect(controller.state.phase, VoiceInputPhase.error);
    expect(controller.state.errorCode, 'microphone-blocked');
    expect(controller.state.errorAction, 'retry');
    expect(recorder.started, isFalse);
  });
}
