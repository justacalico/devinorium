import 'dart:async';
import 'dart:typed_data';

import 'package:devinorium_frontend/api/api_client.dart';
import 'package:devinorium_frontend/api/api_service.dart';
import 'package:devinorium_frontend/models/composer_mode.dart';
import 'package:devinorium_frontend/models/models.dart';
import 'package:devinorium_frontend/state/async_value.dart';
import 'package:devinorium_frontend/state/streaming_state.dart';
import 'package:devinorium_frontend/state/thread_store.dart';
import 'package:devinorium_frontend/utils/debug_log.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter_test/flutter_test.dart';

class _ThrowingClient implements BaseApiClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _TestApiService extends ApiService {
  _TestApiService() : super(client: _ThrowingClient());

  var updateThreadSettingsCalls = 0;
  var getThreadCalls = 0;
  var getThreadMessagesCalls = 0;
  var throwOnUpdateThreadSettings = false;
  var throwOnGetThread = false;
  String? lastProvider;
  String threadProviderId = 'devin-cli';

  @override
  Future<void> updateThreadSettings(
    String id, {
    String? provider,
    String? model,
    String? permissionMode,
    String? reasoningEffort,
    String? permissions,
    String? envMode,
    String? isolation,
  }) {
    updateThreadSettingsCalls++;
    lastProvider = provider;
    if (throwOnUpdateThreadSettings) {
      return Future.error(Exception('updateThreadSettings failed'));
    }
    return Future.value();
  }

  @override
  Future<ThreadDetail> getThread(
    String id, {
    bool includeMessages = false,
    int? turnLimit,
  }) {
    getThreadCalls++;
    if (throwOnGetThread) {
      return Future.error(Exception('getThread failed'));
    }
    return Future.value(
      ThreadDetail(
        thread: Thread(
          id: id,
          title: 'Test',
          projectId: 1,
          providerId: threadProviderId,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: const [],
        totalMessages: 0,
      ),
    );
  }

  @override
  Future<MessagePage> getThreadMessages(
    String id, {
    int? beforeId,
    int? afterId,
    int? turnLimit,
    String? beforeCursor,
    int limit = 50,
  }) async {
    getThreadMessagesCalls++;
    return const MessagePage(messages: [], total: 0);
  }

  @override
  Future<Map<String, dynamic>> getThreadRun(String id) =>
      Future.value({'status': 'idle', 'parts': []});

  @override
  Stream<SseEvent> sendMessageStream({
    required String threadId,
    required String prompt,
    String? mode,
    String? clientMessageId,
    List<({String filename, String mime, Uint8List bytes})> attachments =
        const [],
    List<PathRef> contextPaths = const [],
    List<String> referencedThreadIds = const [],
    List<GitReference> gitReferences = const [],
    List<int> machineIds = const [],
  }) => Stream.fromIterable([
    SseEvent(
      'user_message',
      '{"id": 2, "role": "user", "content": "hello"}',
      id: '1',
    ),
    SseEvent('part', '{"type": "text", "content": "Hi"}', id: '2'),
    SseEvent(
      'done',
      '{"id": 3, "role": "assistant", "content": "Final"}',
      id: '3',
    ),
  ]);
}

class _RecordingApiService extends _TestApiService {
  String? lastPrompt;
  String? lastMode;
  String? lastClientMessageId;
  var lastAttachmentCount = 0;
  List<String> lastReferencedThreadIds = const [];

  @override
  Stream<SseEvent> sendMessageStream({
    required String threadId,
    required String prompt,
    String? mode,
    String? clientMessageId,
    List<({String filename, String mime, Uint8List bytes})> attachments =
        const [],
    List<PathRef> contextPaths = const [],
    List<String> referencedThreadIds = const [],
    List<GitReference> gitReferences = const [],
    List<int> machineIds = const [],
  }) {
    lastPrompt = prompt;
    lastMode = mode;
    lastClientMessageId = clientMessageId;
    lastAttachmentCount = attachments.length;
    lastReferencedThreadIds = referencedThreadIds;
    return const Stream.empty();
  }
}

class _ControlledApiService extends _TestApiService {
  final _controller = StreamController<SseEvent>();

  StreamController<SseEvent> get controller => _controller;

  @override
  Stream<SseEvent> sendMessageStream({
    required String threadId,
    required String prompt,
    String? mode,
    String? clientMessageId,
    List<({String filename, String mime, Uint8List bytes})> attachments =
        const [],
    List<PathRef> contextPaths = const [],
    List<String> referencedThreadIds = const [],
    List<GitReference> gitReferences = const [],
    List<int> machineIds = const [],
  }) => _controller.stream;
}

class _ResendApiService extends _ControlledApiService {
  final resendController = StreamController<SseEvent>();
  var resendCalls = 0;
  int? lastResendMessageId;
  String? lastEditedPrompt;

  @override
  Stream<SseEvent> resendMessageStream({
    required String threadId,
    required int messageId,
    String? editedPrompt,
    String? mode,
    String? clientMessageId,
  }) {
    resendCalls++;
    lastResendMessageId = messageId;
    lastEditedPrompt = editedPrompt;
    return resendController.stream;
  }
}

/// API double for stream-drop recovery tests: the send and watch streams are
/// driven by hand, the run snapshot is configurable, and the persisted tail
/// can be seeded to emulate a message that did or did not land.
class _RecoverableApiService extends _TestApiService {
  final sendController = StreamController<SseEvent>();
  final eventsController = StreamController<SseEvent>();
  var getThreadRunCalls = 0;
  var watchCalls = 0;
  Map<String, dynamic> runResponse = {'status': 'idle', 'parts': []};
  Object? runError;
  List<Message> tailMessages = [];

  @override
  Stream<SseEvent> sendMessageStream({
    required String threadId,
    required String prompt,
    String? mode,
    String? clientMessageId,
    List<({String filename, String mime, Uint8List bytes})> attachments =
        const [],
    List<PathRef> contextPaths = const [],
    List<String> referencedThreadIds = const [],
    List<GitReference> gitReferences = const [],
    List<int> machineIds = const [],
  }) => sendController.stream;

  @override
  Stream<SseEvent> watchThreadEvents(String id) {
    watchCalls++;
    return eventsController.stream;
  }

  @override
  Future<Map<String, dynamic>> getThreadRun(String id) {
    getThreadRunCalls++;
    final err = runError;
    return err != null ? Future.error(err) : Future.value(runResponse);
  }

  @override
  Future<MessagePage> getThreadMessages(
    String id, {
    int? beforeId,
    int? afterId,
    int? turnLimit,
    String? beforeCursor,
    int limit = 50,
  }) {
    getThreadMessagesCalls++;
    final msgs = tailMessages
        .where((m) => afterId == null || (m.id ?? 0) > afterId)
        .toList();
    return Future.value(MessagePage(messages: msgs, total: msgs.length));
  }
}

void main() {
  setUp(() {
    debugLogSink = (message) => debugPrint(message);
    debugLogEnabled = true;
  });
  tearDown(() {
    debugLogSink = null;
    debugLogEnabled = false;
  });

  providerSelectionTests();
  test('saveSettings reloads detail when none is loaded', () async {
    final api = _TestApiService();
    final store = ThreadStore(
      api: api,
      threadId: 't1',
      projectId: 1,
      composerText: 'hello',
    );

    await store.saveSettings();

    expect(api.updateThreadSettingsCalls, 1);
    expect(api.getThreadCalls, 1);
    expect(store.detail.valueOrNull, isNotNull);
  });

  test(
    'saveSettings does not reload detail when it is already loaded',
    () async {
      final api = _TestApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Test',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: const [],
            totalMessages: 0,
          ),
        ),
        composerText: 'hello',
      );

      await store.saveSettings();

      expect(api.updateThreadSettingsCalls, 1);
      expect(api.getThreadCalls, 0);
    },
  );

  test('saveSettings does not reload detail while it is loading', () async {
    final api = _TestApiService();
    final store = ThreadStore(
      api: api,
      threadId: 't1',
      projectId: 1,
      detail: const AsyncValue.loading(),
      composerText: 'hello',
    );

    await store.saveSettings();

    expect(api.updateThreadSettingsCalls, 1);
    expect(api.getThreadCalls, 0);
  });

  test('saveSettings does not reload detail after it failed', () async {
    final api = _TestApiService();
    final store = ThreadStore(
      api: api,
      threadId: 't1',
      projectId: 1,
      detail: const AsyncValue.error('network error'),
      composerText: 'hello',
    );

    await store.saveSettings();

    expect(api.updateThreadSettingsCalls, 1);
    expect(api.getThreadCalls, 0);
  });

  test('saveSettings reports error when updateThreadSettings fails', () async {
    final api = _TestApiService();
    api.throwOnUpdateThreadSettings = true;
    final store = ThreadStore(
      api: api,
      threadId: 't1',
      projectId: 1,
      composerText: 'hello',
    );

    await store.saveSettings();

    expect(api.updateThreadSettingsCalls, 1);
    expect(api.getThreadCalls, 0);
    expect(store.globalError, isNotEmpty);
  });

  test('saveSettings reports error when reloadDetail fails', () async {
    final api = _TestApiService();
    api.throwOnGetThread = true;
    final store = ThreadStore(
      api: api,
      threadId: 't1',
      projectId: 1,
      composerText: 'hello',
    );

    await store.saveSettings();

    expect(api.updateThreadSettingsCalls, 1);
    expect(api.getThreadCalls, 1);
    expect(store.globalError, isNotEmpty);
  });

  group('ask prefix handling', () {
    test('sendMessage strips /ask prefix in ask mode', () async {
      final api = _RecordingApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        composerText: '/ask  hello world',
        composerMode: ComposerMode.ask,
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Test',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: const [],
          ),
        ),
      );

      store.onStateChanged = () {};
      await store.sendMessage();

      expect(api.lastPrompt, 'hello world');
      expect(api.lastMode, 'ask');
    });

    test('sendMessage keeps /ask prefix in non-ask mode', () async {
      final api = _RecordingApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        composerText: '/ask hello',
        composerMode: ComposerMode.code,
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Test',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: const [],
          ),
        ),
      );

      store.onStateChanged = () {};
      await store.sendMessage();

      expect(api.lastPrompt, '/ask hello');
      expect(api.lastMode, 'code');
    });

    test('sendMessage keeps /ask prefix in plan mode', () async {
      final api = _RecordingApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        composerText: '/ask hello',
        composerMode: ComposerMode.plan,
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Test',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: const [],
          ),
        ),
      );

      store.onStateChanged = () {};
      await store.sendMessage();

      expect(api.lastPrompt, '/ask hello');
      expect(api.lastMode, 'plan');
    });

    test('sendMessage does not strip glued /ask prefix', () async {
      final api = _RecordingApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        composerText: '/askhello',
        composerMode: ComposerMode.ask,
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Test',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: const [],
          ),
        ),
      );

      store.onStateChanged = () {};
      await store.sendMessage();

      expect(api.lastPrompt, '/askhello');
      expect(api.lastMode, 'ask');
    });

    test('sendMessage returns early when stripped prompt is empty', () async {
      final api = _RecordingApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        composerText: '/ask',
        composerMode: ComposerMode.ask,
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Test',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: const [],
          ),
        ),
      );

      store.onStateChanged = () {};
      await store.sendMessage();

      expect(api.lastPrompt, isNull);
      expect(store.composerText, '/ask');
    });

    test('sendMessage accepts an attachment without prompt text', () async {
      final api = _RecordingApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        attachments: [
          (
            filename: 'photo.png',
            mime: 'image/png',
            bytes: Uint8List.fromList(const [137, 80, 78, 71]),
          ),
        ],
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Test',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: const [],
          ),
        ),
      );

      store.onStateChanged = () {};
      await store.sendMessage();

      expect(api.lastPrompt, '');
      expect(api.lastAttachmentCount, 1);
      expect(store.attachments, isEmpty);
      expect(store.displayDetail?.messages.first.attachments, hasLength(1));
    });

    test('sendMessage clears composer and shows optimistic message', () async {
      final api = _RecordingApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        composerText: '/ask  hello world',
        composerMode: ComposerMode.ask,
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Test',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: const [],
          ),
        ),
      );

      store.onStateChanged = () {};
      await store.sendMessage();

      expect(api.lastPrompt, 'hello world');
      expect(store.composerText, '');
      final messages = store.displayDetail?.messages ?? [];
      expect(messages, hasLength(1));
      expect(messages.first.role, 'user');
      expect(messages.first.content, 'hello world');
      expect(messages.first.clientMessageId, api.lastClientMessageId);
    });

    test('sendMessage forwards thread reference ids', () async {
      final api = _RecordingApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        composerText: 'look at that thread',
        threadReferences: const [
          ThreadReference(id: 'other', title: 'Other thread'),
        ],
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Test',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: const [],
          ),
        ),
      );

      store.onStateChanged = () {};
      await store.sendMessage();

      expect(api.lastPrompt, 'look at that thread');
      expect(api.lastReferencedThreadIds, ['other']);
      expect(store.threadReferences, isEmpty);
      // The optimistic message carries the reference chip.
      final chip = store.displayDetail?.messages.first.attachments?.single;
      expect(chip?.isThreadRef, isTrue);
      expect(chip?.filename, 'Other thread');
    });

    test(
      'sendMessage removes optimistic message when server echoes it',
      () async {
        final api = _ControlledApiService();
        final store = ThreadStore(
          api: api,
          threadId: 't1',
          projectId: 1,
          composerText: 'hello',
          detail: AsyncValue.ready(
            ThreadDetail(
              thread: Thread(
                id: 't1',
                title: 'Test',
                projectId: 1,
                model: 'm1',
                permissionMode: 'normal',
                createdAt: '',
                updatedAt: '',
              ),
              messages: const [],
            ),
          ),
        );

        store.onStateChanged = () {};
        await store.sendMessage();

        final clientId = api.controller.hasListener
            ? store.displayDetail?.messages.last.clientMessageId
            : null;
        api.controller.add(
          SseEvent(
            'user_message',
            '{"id": 2, "role": "user", "content": "hello", '
                '"client_message_id": "$clientId"}',
          ),
        );
        await Future.delayed(const Duration(milliseconds: 10));

        final messages = store.displayDetail?.messages ?? [];
        expect(messages, hasLength(1));
        expect(messages.first.id, 2);
        expect(messages.first.clientMessageId, clientId);
      },
    );

    test(
      'sendMessage carries optimistic attachment bytes onto the echoed message',
      () async {
        final api = _ControlledApiService();
        final png = Uint8List.fromList(const [137, 80, 78, 71]);
        final store = ThreadStore(
          api: api,
          threadId: 't1',
          projectId: 1,
          composerText: 'look',
          attachments: [(filename: 'shot.png', mime: 'image/png', bytes: png)],
          detail: AsyncValue.ready(
            ThreadDetail(
              thread: Thread(
                id: 't1',
                title: 'Test',
                projectId: 1,
                model: 'm1',
                permissionMode: 'normal',
                createdAt: '',
                updatedAt: '',
              ),
              messages: const [],
            ),
          ),
        );

        store.onStateChanged = () {};
        await store.sendMessage();

        // Optimistic message shows the in-memory bytes immediately.
        var att = store.displayDetail!.messages.last.attachments!.single;
        expect(att.bytes, png);
        final clientId = store.displayDetail?.messages.last.clientMessageId;

        // The server echo has metadata only; bytes must be merged in.
        api.controller.add(
          SseEvent(
            'user_message',
            '{"id": 2, "role": "user", "content": "look", '
                '"client_message_id": "$clientId", '
                '"attachments": [{"filename": "shot.png", "size": 4, '
                '"mime": "image/png", "index": 0}]}',
          ),
        );
        await Future.delayed(const Duration(milliseconds: 10));

        final messages = store.displayDetail?.messages ?? [];
        expect(messages, hasLength(1));
        att = messages.first.attachments!.single;
        expect(att.index, 0);
        expect(att.bytes, png);
      },
    );

    test(
      'sendMessage restores composer when send fails before acknowledgement',
      () async {
        final api = _ControlledApiService();
        final store = ThreadStore(
          api: api,
          threadId: 't1',
          projectId: 1,
          composerText: '/ask  hello',
          composerMode: ComposerMode.ask,
          attachments: [
            (
              filename: 'note.txt',
              mime: 'text/plain',
              bytes: Uint8List.fromList([1, 2, 3]),
            ),
          ],
          detail: AsyncValue.ready(
            ThreadDetail(
              thread: Thread(
                id: 't1',
                title: 'Test',
                projectId: 1,
                model: 'm1',
                permissionMode: 'normal',
                createdAt: '',
                updatedAt: '',
              ),
              messages: const [],
            ),
          ),
        );

        store.onStateChanged = () {};
        await store.sendMessage();
        expect(store.composerText, '');
        expect(store.attachments, isEmpty);

        await api.controller.close();
        // The store first probes the run status and resyncs the tail to
        // confirm the send never landed before restoring the composer.
        await Future.delayed(const Duration(milliseconds: 800));

        expect(store.composerText, '/ask  hello');
        expect(store.attachments, hasLength(1));
        expect(store.displayDetail?.messages ?? [], isEmpty);
      },
    );

    test('sendMessage restores thread references when send fails', () async {
      final api = _ControlledApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        composerText: 'hello',
        threadReferences: const [
          ThreadReference(id: 'other', title: 'Other thread'),
        ],
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Test',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: const [],
          ),
        ),
      );

      store.onStateChanged = () {};
      await store.sendMessage();
      expect(store.threadReferences, isEmpty);

      await api.controller.close();
      await Future.delayed(const Duration(milliseconds: 800));

      expect(store.composerText, 'hello');
      expect(store.threadReferences.single.id, 'other');
      expect(store.displayDetail?.messages ?? [], isEmpty);
    });

    test('sendMessage restores composer on 409 conflict', () async {
      final api = _ControlledApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        composerText: 'hello',
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Test',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: const [],
          ),
        ),
      );

      store.onStateChanged = () {};
      await store.sendMessage();
      expect(store.composerText, '');
      expect(store.displayDetail?.messages, hasLength(1));

      api.controller.addError(ApiException('thread is already running', 409));
      await Future.delayed(const Duration(milliseconds: 10));

      expect(store.composerText, 'hello');
      expect(store.displayDetail?.messages ?? [], isEmpty);
    });

    test(
      'sendMessage replaces existing message when server echoes same id',
      () async {
        final api = _ControlledApiService();
        final store = ThreadStore(
          api: api,
          threadId: 't1',
          projectId: 1,
          composerText: 'optimistic',
          detail: AsyncValue.ready(
            ThreadDetail(
              thread: Thread(
                id: 't1',
                title: 'Test',
                projectId: 1,
                model: 'm1',
                permissionMode: 'normal',
                createdAt: '',
                updatedAt: '',
              ),
              messages: [
                Message(
                  id: 2,
                  role: 'user',
                  content: 'from refresh',
                  clientMessageId: 'cm-existing',
                ),
              ],
            ),
          ),
        );

        store.onStateChanged = () {};
        await store.sendMessage();
        final clientId = store.displayDetail?.messages.last.clientMessageId;

        api.controller.add(
          SseEvent(
            'user_message',
            '{"id": 2, "role": "user", "content": "hello", '
                '"client_message_id": "$clientId"}',
          ),
        );
        await Future.delayed(const Duration(milliseconds: 10));

        final messages = store.displayDetail?.messages ?? [];
        expect(messages, hasLength(1));
        expect(messages.first.id, 2);
        expect(messages.first.content, 'hello');
        expect(messages.first.clientMessageId, clientId);
      },
    );

    test(
      'throttles rapid part events to avoid rebuilding every frame',
      () async {
        final api = _ControlledApiService();
        final store = ThreadStore(
          api: api,
          threadId: 't1',
          projectId: 1,
          composerText: 'hello',
          detail: AsyncValue.ready(
            ThreadDetail(
              thread: Thread(
                id: 't1',
                title: 'Test',
                projectId: 1,
                model: 'm1',
                permissionMode: 'normal',
                createdAt: '',
                updatedAt: '',
              ),
              messages: const [],
            ),
          ),
        );

        var emitCount = 0;
        store.onStateChanged = () => emitCount++;
        await store.sendMessage();

        // sendMessage emits three times before the stream starts: the
        // composer clear, the optimistic message, and the streaming flip.
        expect(emitCount, 3);

        for (var i = 0; i < 10; i++) {
          api.controller.add(
            SseEvent('part', '{"type":"text","content":"$i"}', id: '${i + 1}'),
          );
        }

        // Let the first event emit immediately and the throttle timer fire once
        // to flush the remaining nine events.
        await Future.delayed(const Duration(milliseconds: 60));

        expect(emitCount, lessThanOrEqualTo(5));
        expect(store.streamingParts, hasLength(1));
        expect(store.streamingParts.first.content, '0123456789');
        expect(store.streamingDigest, isNot(0));
      },
    );

    test(
      'permission request flushes throttled part events immediately',
      () async {
        final api = _ControlledApiService();
        final store = ThreadStore(
          api: api,
          threadId: 't1',
          projectId: 1,
          composerText: 'hello',
          detail: AsyncValue.ready(
            ThreadDetail(
              thread: Thread(
                id: 't1',
                title: 'Test',
                projectId: 1,
                model: 'm1',
                permissionMode: 'normal',
                createdAt: '',
                updatedAt: '',
              ),
              messages: const [],
            ),
          ),
        );

        var emitCount = 0;
        store.onStateChanged = () => emitCount++;
        await store.sendMessage();
        expect(api.controller.hasListener, isTrue);
        emitCount = 0;

        for (var i = 0; i < 5; i++) {
          api.controller.add(
            SseEvent('part', '{"type":"text","content":"$i"}', id: '${i + 1}'),
          );
        }

        // Give the stream controller a chance to deliver the first batch.
        await Future.delayed(const Duration(milliseconds: 1));

        // Before the 50 ms throttle window has elapsed, a permission request
        // must flush the pending part updates and the prompt itself.
        api.controller.add(
          SseEvent(
            'permission_request',
            '{"request_id":"p1","scope":"read","title":"Read file",'
                '"options":[]}',
            id: '10',
          ),
        );

        await Future.delayed(const Duration(milliseconds: 1));

        expect(emitCount, greaterThan(0));
        expect(store.pendingPermissionRequest, isNotNull);
        expect(store.pendingPermissionRequest!.requestId, 'p1');
      },
    );
  });

  group('thread_update event', () {
    test('updates detail thread and invokes onThreadUpdated', () async {
      final api = _ControlledApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        composerText: 'hello',
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Old',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '2024-01-01T00:00:00.000Z',
            ),
            messages: [],
          ),
        ),
      );

      Thread? updatedThread;
      store.onStateChanged = () {};
      store.onThreadUpdated = (thread) {
        updatedThread = thread;
      };

      await store.sendMessage();
      api.controller.add(
        SseEvent(
          'thread_update',
          '{"title":"New title","updated_at":"2024-01-02T00:00:00.000Z"}',
        ),
      );
      await Future.delayed(const Duration(milliseconds: 10));

      expect(store.detail.valueOrNull?.thread.title, 'New title');
      expect(
        store.detail.valueOrNull?.thread.updatedAt,
        '2024-01-02T00:00:00.000Z',
      );
      expect(updatedThread, isNotNull);
      expect(updatedThread!.title, 'New title');
      expect(updatedThread!.updatedAt, '2024-01-02T00:00:00.000Z');
    });

    test('syncs git fields and invokes onThreadUpdated', () async {
      final api = _ControlledApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        composerText: 'hello',
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Old',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '2024-01-01T00:00:00.000Z',
              branch: null,
              worktreePath: null,
              envMode: 'local',
            ),
            messages: [],
          ),
        ),
      );

      Thread? captured;
      store.onStateChanged = () {};
      store.onThreadUpdated = (thread) => captured = thread;

      await store.sendMessage();
      api.controller.add(
        SseEvent(
          'thread_update',
          '{"worktree_path":"/repo/.devinorium-worktrees/wt-1",'
              '"branch":"devinorium/wt-1","env_mode":"worktree"}',
        ),
      );
      await Future.delayed(const Duration(milliseconds: 10));

      expect(store.detail.valueOrNull?.thread.title, 'Old');
      expect(store.detail.valueOrNull?.thread.branch, 'devinorium/wt-1');
      expect(
        store.detail.valueOrNull?.thread.worktreePath,
        '/repo/.devinorium-worktrees/wt-1',
      );
      expect(store.detail.valueOrNull?.thread.envMode, 'worktree');
      expect(captured, isNotNull);
      expect(captured!.branch, 'devinorium/wt-1');
      expect(captured!.worktreePath, '/repo/.devinorium-worktrees/wt-1');
      expect(captured!.envMode, 'worktree');
    });

    test('updates thread title and git fields in one event', () async {
      final api = _ControlledApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        composerText: 'hello',
        selectedModel: 'm1',
        selectedProvider: 'p1',
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Old',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '2024-01-01T00:00:00.000Z',
              branch: null,
              worktreePath: null,
              envMode: 'local',
            ),
            messages: [],
          ),
        ),
      );

      Thread? captured;
      store.onStateChanged = () {};
      store.onThreadUpdated = (thread) => captured = thread;

      await store.sendMessage();
      api.controller.add(
        SseEvent(
          'thread_update',
          '{"title":"New",'
              '"updated_at":"2024-01-02T00:00:00.000Z",'
              '"worktree_path":"/repo/.devinorium-worktrees/wt-1",'
              '"branch":"devinorium/wt-1",'
              '"env_mode":"worktree"}',
        ),
      );
      await Future.delayed(const Duration(milliseconds: 10));

      expect(store.detail.valueOrNull?.thread.title, 'New');
      expect(
        store.detail.valueOrNull?.thread.updatedAt,
        '2024-01-02T00:00:00.000Z',
      );
      expect(store.detail.valueOrNull?.thread.branch, 'devinorium/wt-1');
      expect(
        store.detail.valueOrNull?.thread.worktreePath,
        '/repo/.devinorium-worktrees/wt-1',
      );
      expect(store.detail.valueOrNull?.thread.envMode, 'worktree');
      expect(captured, isNotNull);
      expect(captured!.title, 'New');
      expect(captured!.branch, 'devinorium/wt-1');
      expect(captured!.worktreePath, '/repo/.devinorium-worktrees/wt-1');
      expect(captured!.envMode, 'worktree');
    });

    test('does not invoke callback when metadata is unchanged', () async {
      final api = _ControlledApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        composerText: 'hello',
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Same',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '2024-01-01T00:00:00.000Z',
            ),
            messages: [],
          ),
        ),
      );

      Thread? captured;
      store.onStateChanged = () {};
      store.onThreadUpdated = (thread) => captured = thread;

      await store.sendMessage();
      api.controller.add(
        SseEvent(
          'thread_update',
          '{"title":"Same","updated_at":"2024-01-01T00:00:00.000Z"}',
        ),
      );
      await Future.delayed(const Duration(milliseconds: 10));

      expect(captured, isNull);
    });

    test('does not invoke callback for duplicate git thread_update', () async {
      final api = _ControlledApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        composerText: 'hello',
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Old',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '2024-01-01T00:00:00.000Z',
              branch: 'devinorium/wt-1',
              worktreePath: '/repo/.devinorium-worktrees/wt-1',
              envMode: 'worktree',
            ),
            messages: [],
          ),
        ),
      );

      Thread? captured;
      store.onStateChanged = () {};
      store.onThreadUpdated = (thread) => captured = thread;

      await store.sendMessage();
      api.controller.add(
        SseEvent(
          'thread_update',
          '{"worktree_path":"/repo/.devinorium-worktrees/wt-1",'
              '"branch":"devinorium/wt-1","env_mode":"worktree"}',
        ),
      );
      await Future.delayed(const Duration(milliseconds: 10));

      expect(captured, isNull);
      expect(
        store.detail.valueOrNull?.thread.worktreePath,
        '/repo/.devinorium-worktrees/wt-1',
      );
    });

    test('syncs linked_mr and invokes onThreadUpdated', () async {
      final api = _ControlledApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        composerText: 'hello',
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Old',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '2024-01-01T00:00:00.000Z',
            ),
            messages: [],
          ),
        ),
      );

      Thread? captured;
      store.onStateChanged = () {};
      store.onThreadUpdated = (thread) => captured = thread;

      await store.sendMessage();
      api.controller.add(
        SseEvent(
          'thread_update',
          '{"linked_mr":{"hostname":"gitlab.example.com",'
              '"project_path":"group/project","iid":42,'
              '"web_url":"https://gitlab.example.com/group/project/-/merge_requests/42"},'
              '"updated_at":"2024-01-02T00:00:00.000Z"}',
        ),
      );
      await Future.delayed(const Duration(milliseconds: 10));

      expect(store.detail.valueOrNull?.thread.linkedMr, isNotNull);
      expect(store.detail.valueOrNull?.thread.linkedMr!.iid, 42);
      expect(captured, isNotNull);
      expect(captured!.linkedMr, isNotNull);
      expect(captured!.linkedMr!.iid, 42);
    });

    test('nulls onThreadUpdated and onRunFinished on dispose', () {
      final api = _ControlledApiService();
      final store = ThreadStore(api: api, threadId: 't1', projectId: 1);

      store.onThreadUpdated = (_) {};
      store.onRunFinished = (_) {};
      store.dispose();

      expect(store.onThreadUpdated, isNull);
      expect(store.onRunFinished, isNull);
    });
  });

  group('reloadDetail', () {
    test('preserves loaded messages and paging cursors', () async {
      final api = _ReloadApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Old title',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: [
              Message(id: 1, role: 'user', content: 'hello'),
              Message(id: 2, role: 'assistant', content: 'hi'),
            ],
            totalMessages: 2,
            beforeCursor: 'c1',
            hasMore: true,
            turnLimit: 50,
            rawCount: 2,
          ),
        ),
      );
      store.onStateChanged = () {};

      await store.reloadDetail();

      final d = store.detail.valueOrNull!;
      expect(d.messages, hasLength(2));
      expect(d.messages.first.id, 1);
      expect(d.beforeCursor, 'c1');
      expect(d.hasMore, isTrue);
      expect(d.turnLimit, 50);
      expect(d.rawCount, 2);
      expect(d.thread.title, 'New title');
      expect(api.getThreadMessagesCalls, 0);
    });

    test('keeps composer selections when metadata refreshes', () async {
      final api = _ReloadApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Old title',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: const [],
            totalMessages: 0,
          ),
        ),
        selectedModel: 'local-model',
        selectedReasoning: 'high',
        selectedPermission: 'bypass',
        selectedProvider: 'local-provider',
      );
      store.onStateChanged = () {};

      await store.reloadDetail();

      expect(store.selectedModel, 'local-model');
      expect(store.selectedReasoning, 'high');
      expect(store.selectedPermission, 'bypass');
      expect(store.selectedProvider, 'local-provider');
    });

    test('fills empty composer selections from refreshed metadata', () {
      final store = ThreadStore(
        api: _ReloadApiService(),
        threadId: 't1',
        projectId: 1,
      );
      store.onStateChanged = () {};

      store.adoptDetail(
        ThreadDetail(
          thread: Thread(
            id: 't1',
            title: 'New title',
            projectId: 1,
            providerId: 'local-provider',
            model: 'm2',
            reasoningEffort: 'medium',
            permissionMode: 'bypass',
            createdAt: '',
            updatedAt: '',
          ),
          messages: const [],
          totalMessages: 0,
        ),
      );

      expect(store.selectedModel, 'm2');
      expect(store.selectedReasoning, 'medium');
      expect(store.selectedPermission, 'bypass');
      expect(store.selectedProvider, 'local-provider');
    });

    test('updates thread metadata without dropping messages', () async {
      final api = _ReloadApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Old',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '2024-01-01T00:00:00.000Z',
            ),
            messages: [Message(id: 1, role: 'user', content: 'hi')],
            totalMessages: 1,
          ),
        ),
      );
      store.onStateChanged = () {};

      await store.reloadDetail();

      final d = store.detail.valueOrNull!;
      expect(d.thread.title, 'New title');
      expect(d.thread.updatedAt, '2024-02-01T00:00:00.000Z');
      expect(d.messages, hasLength(1));
      expect(d.totalMessages, 2);
    });

    test('loads initial messages when detail has no messages', () async {
      final api = _ReloadApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Old',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: const [],
            totalMessages: 2,
          ),
        ),
      );
      final completer = Completer<void>();
      store.onStateChanged = () {
        if (store.detail.valueOrNull?.messages.length == 2) {
          completer.complete();
        }
      };

      await store.reloadDetail();
      await completer.future.timeout(const Duration(seconds: 1));

      expect(store.detail.valueOrNull!.messages, hasLength(2));
      expect(api.getThreadMessagesCalls, 1);
    });

    test('loads initial messages when detail is empty', () async {
      final api = _ReloadApiService();
      final store = ThreadStore(api: api, threadId: 't1', projectId: 1);
      final completer = Completer<void>();
      store.onStateChanged = () {
        if (store.detail.valueOrNull?.messages.length == 2) {
          completer.complete();
        }
      };

      await store.reloadDetail();
      await completer.future.timeout(const Duration(seconds: 1));

      expect(store.detail.valueOrNull!.messages, hasLength(2));
      expect(api.getThreadMessagesCalls, 1);
    });
  });

  group('turn-windowed pagination', () {
    test('load fetches initial page and stores cursors', () async {
      final api = _CursorApiService();
      final store = ThreadStore(api: api, threadId: 't1', projectId: 1);
      final completer = Completer<void>();
      store.onStateChanged = () {
        if (store.detail.valueOrNull?.messages.length == 2) {
          completer.complete();
        }
      };

      await store.load();
      await completer.future.timeout(const Duration(seconds: 1));

      final d = store.detail.valueOrNull!;
      expect(d.messages, hasLength(2));
      expect(d.totalMessages, 3);
      expect(d.beforeCursor, 'c1');
      expect(d.hasMore, isTrue);
      expect(d.turnLimit, 50);
      expect(d.rawCount, 2);
    });

    test(
      'loadMoreMessages uses beforeCursor and prepends older turns',
      () async {
        final api = _CursorApiService();
        final store = ThreadStore(
          api: api,
          threadId: 't1',
          projectId: 1,
          detail: AsyncValue.ready(
            ThreadDetail(
              thread: Thread(
                id: 't1',
                title: 'Test',
                projectId: 1,
                model: 'm1',
                permissionMode: 'normal',
                createdAt: '',
                updatedAt: '',
              ),
              messages: [
                Message(id: 2, role: 'user', content: 'hello'),
                Message(id: 3, role: 'assistant', content: 'hi'),
              ],
              totalMessages: 3,
              beforeCursor: 'c1',
              hasMore: true,
              turnLimit: 50,
              rawCount: 2,
            ),
          ),
        );

        await store.loadMoreMessages();

        final d = store.detail.valueOrNull!;
        expect(d.messages, hasLength(3));
        expect(d.messages.first.id, 1);
        expect(d.messages.first.content, 'older');
        expect(d.beforeCursor, isNull);
        expect(d.hasMore, isFalse);
        expect(d.rawCount, 1);
      },
    );
  });

  group('debug failure logging', () {
    test('debugLogFailure emits the expected format in debug mode', () {
      if (!kDebugMode) return;

      final original = debugPrint;
      final logs = <String>[];
      debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
      addTearDown(() => debugPrint = original);

      debugLogFailure('unit.test', 'boom', threadId: 't9');

      expect(logs, hasLength(1));
      expect(
        logs.single,
        matches(RegExp(r'^\[devinorium\] unit\.test failed thread=t9: boom$')),
      );
    });

    test('debugLogFailure omits thread segment when threadId is null', () {
      if (!kDebugMode) return;

      final original = debugPrint;
      final logs = <String>[];
      debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
      addTearDown(() => debugPrint = original);

      debugLogFailure('unit.test', 'boom');

      expect(logs, hasLength(1));
      expect(
        logs.single,
        matches(RegExp(r'^\[devinorium\] unit\.test failed: boom$')),
      );
    });

    test('saveSettings logs failure via debugPrint in debug mode', () async {
      if (!kDebugMode) return;

      final original = debugPrint;
      final logs = <String>[];
      debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
      addTearDown(() => debugPrint = original);

      final api = _TestApiService();
      api.throwOnUpdateThreadSettings = true;
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        composerText: 'hello',
      );

      await store.saveSettings();

      expect(store.globalError, isNotEmpty);
      expect(
        logs,
        anyElement(matches(RegExp(r'thread\.saveSettings failed.*t1'))),
      );
    });

    test('load logs failure via debugPrint in debug mode', () async {
      if (!kDebugMode) return;

      final original = debugPrint;
      final logs = <String>[];
      debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
      addTearDown(() => debugPrint = original);

      final api = _TestApiService();
      api.throwOnGetThread = true;
      final store = ThreadStore(api: api, threadId: 't1', projectId: 1);

      await store.load();

      expect(store.status, ThreadStoreStatus.error);
      expect(logs, anyElement(matches(RegExp(r'thread\.load failed.*t1'))));
    });

    test('stop logs failure via debugPrint in debug mode', () async {
      if (!kDebugMode) return;

      final original = debugPrint;
      final logs = <String>[];
      debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
      addTearDown(() => debugPrint = original);

      final api = _StopFailingApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Test',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: const [],
          ),
        ),
      );
      store.onStateChanged = () {};

      await store.stop();

      expect(store.globalError, isNotEmpty);
      expect(logs, anyElement(matches(RegExp(r'thread\.stop failed.*t1'))));
    });
  });

  group('ensureInitialMessagesLoaded', () {
    test('loads the first page and reuses the in-flight request', () async {
      final api = _ReloadApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Test',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: const [],
            totalMessages: 2,
          ),
        ),
      );

      final first = store.ensureInitialMessagesLoaded();
      final second = store.ensureInitialMessagesLoaded();
      await Future.wait([first, second]);

      expect(store.detail.valueOrNull?.messages, hasLength(2));
      expect(api.getThreadMessagesCalls, 1);
    });

    test('returns the same future for concurrent calls', () async {
      final api = _ReloadApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Test',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: const [],
            totalMessages: 2,
          ),
        ),
      );

      final first = store.ensureInitialMessagesLoaded();
      final second = store.ensureInitialMessagesLoaded();

      expect(identical(first, second), isTrue);
      await first;
    });

    test('does nothing when detail is null', () async {
      final api = _TestApiService();
      final store = ThreadStore(api: api, threadId: 't1', projectId: 1);

      await store.ensureInitialMessagesLoaded();

      expect(api.getThreadMessagesCalls, 0);
    });

    test('does nothing when totalMessages is 0', () async {
      final api = _TestApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Test',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: const [],
            totalMessages: 0,
          ),
        ),
      );

      await store.ensureInitialMessagesLoaded();

      expect(api.getThreadMessagesCalls, 0);
    });

    test('does nothing when messages are already loaded', () async {
      final api = _ReloadApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Test',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: [
              Message(id: 1, role: 'user', content: 'hi', model: 'm1'),
            ],
            totalMessages: 2,
          ),
        ),
      );

      await store.ensureInitialMessagesLoaded();

      expect(api.getThreadMessagesCalls, 0);
    });

    test('records error and does not duplicate on retry', () async {
      final api = _FailingMessagesApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Test',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: const [],
            totalMessages: 2,
          ),
        ),
      );

      await store.ensureInitialMessagesLoaded();
      await store.ensureInitialMessagesLoaded();

      expect(store.globalError, contains('getThreadMessages failed'));
      expect(api.getThreadMessagesCalls, 2);
    });

    test('handles an empty first page and avoids a refetch loop', () async {
      final api = _EmptyPageApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        detail: AsyncValue.ready(
          ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Test',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: const [],
            totalMessages: 1,
          ),
        ),
      );

      await store.ensureInitialMessagesLoaded();
      await store.ensureInitialMessagesLoaded();

      expect(store.detail.valueOrNull?.totalMessages, 0);
      expect(store.detail.valueOrNull?.hasMore, false);
      expect(store.globalError, isEmpty);
      expect(api.getThreadMessagesCalls, 1);
    });
  });

  group('agent edited files', () {
    ThreadStore storeFor(ApiService api) => ThreadStore(
      api: api,
      threadId: 't1',
      projectId: 1,
      composerText: 'go',
      detail: AsyncValue.ready(
        ThreadDetail(
          thread: Thread(
            id: 't1',
            title: 'Test',
            projectId: 1,
            model: 'm1',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
          messages: const [],
        ),
      ),
    );

    test('fires once per file for edit tool calls', () async {
      final api = _ControlledApiService();
      final store = storeFor(api);
      final opened = <String>[];
      store.onStateChanged = () {};
      store.onAgentEditedFiles = opened.addAll;
      await store.sendMessage();

      api.controller.add(
        SseEvent(
          'part',
          '{"type":"tool_call","id":"tc1","title":"Edit",'
              '"kind":"edit","status":"in_progress",'
              '"changed_files":["src/a.rs","src/b.rs"]}',
          id: '1',
        ),
      );
      await Future.delayed(const Duration(milliseconds: 10));

      expect(opened, ['src/a.rs', 'src/b.rs']);
    });

    test('ignores tool calls that only read files', () async {
      final api = _ControlledApiService();
      final store = storeFor(api);
      final opened = <String>[];
      store.onStateChanged = () {};
      store.onAgentEditedFiles = opened.addAll;
      await store.sendMessage();

      api.controller.add(
        SseEvent(
          'part',
          '{"type":"tool_call","id":"tc1","title":"Read",'
              '"kind":"read","status":"completed",'
              '"changed_files":["src/a.rs"]}',
          id: '1',
        ),
      );
      await Future.delayed(const Duration(milliseconds: 10));

      expect(opened, isEmpty);
    });

    test('dedupes part_update but refires for a new tool call', () async {
      final api = _ControlledApiService();
      final store = storeFor(api);
      final opened = <String>[];
      store.onStateChanged = () {};
      store.onAgentEditedFiles = opened.addAll;
      await store.sendMessage();

      const part =
          '{"type":"tool_call","id":"tc1","title":"Edit",'
          '"kind":"edit","status":"in_progress",'
          '"changed_files":["src/a.rs"]}';
      api.controller.add(SseEvent('part', part, id: '1'));
      api.controller.add(SseEvent('part_update', part, id: '2'));
      api.controller.add(
        SseEvent(
          'part',
          '{"type":"tool_call","id":"tc2","title":"Edit",'
              '"kind":"edit","status":"in_progress",'
              '"changed_files":["src/a.rs"]}',
          id: '3',
        ),
      );
      await Future.delayed(const Duration(milliseconds: 10));

      expect(opened, ['src/a.rs', 'src/a.rs']);
    });

    test('fires for diffs even when the kind is not edit', () async {
      final api = _ControlledApiService();
      final store = storeFor(api);
      final opened = <String>[];
      store.onStateChanged = () {};
      store.onAgentEditedFiles = opened.addAll;
      await store.sendMessage();

      api.controller.add(
        SseEvent(
          'part',
          '{"type":"tool_call","id":"tc1","title":"Patch",'
              '"kind":"other","status":"completed",'
              '"diffs":[{"path":"src/a.rs","new_text":"x"}]}',
          id: '1',
        ),
      );
      await Future.delayed(const Duration(milliseconds: 10));

      expect(opened, ['src/a.rs']);
    });

    test('refires when a tool call rewrites the same file', () async {
      final api = _ControlledApiService();
      final store = storeFor(api);
      final opened = <String>[];
      store.onStateChanged = () {};
      store.onAgentEditedFiles = opened.addAll;
      await store.sendMessage();

      api.controller.add(
        SseEvent(
          'part',
          '{"type":"tool_call","id":"tc1","title":"Edit",'
              '"kind":"edit","status":"in_progress",'
              '"diffs":[{"path":"src/a.rs","new_text":"v1"}]}',
          id: '1',
        ),
      );
      api.controller.add(
        SseEvent(
          'part_update',
          '{"type":"tool_call","id":"tc1","title":"Edit",'
              '"kind":"edit","status":"in_progress",'
              '"diffs":[{"path":"src/a.rs","new_text":"v2"}]}',
          id: '2',
        ),
      );
      await Future.delayed(const Duration(milliseconds: 10));

      expect(opened, ['src/a.rs', 'src/a.rs']);
    });

    test('scans the persisted done message for edits', () async {
      final api = _ControlledApiService();
      final store = storeFor(api);
      final opened = <String>[];
      store.onStateChanged = () {};
      store.onAgentEditedFiles = opened.addAll;
      await store.sendMessage();

      api.controller.add(
        SseEvent(
          'done',
          '{"id":3,"role":"assistant","content":"",'
              '"parts":[{"type":"tool_call","id":"tc1","title":"Edit",'
              '"kind":"edit","status":"completed",'
              '"changed_files":["src/a.rs"]}]}',
          id: '1',
        ),
      );
      await Future.delayed(const Duration(milliseconds: 10));

      expect(opened, ['src/a.rs']);
    });

    test('resume seeds files the run already edited', () async {
      final api = _RunningApiService({
        'status': 'running',
        'parts': [
          {
            'type': 'tool_call',
            'id': 'tc1',
            'title': 'Edit',
            'kind': 'edit',
            'status': 'completed',
            'changed_files': ['src/a.rs'],
          },
        ],
      });
      final store = storeFor(api);
      final opened = <String>[];
      store.onStateChanged = () {};
      store.onAgentEditedFiles = opened.addAll;
      await store.resume();

      api.events.add(
        SseEvent(
          'part_update',
          '{"type":"tool_call","id":"tc1","title":"Edit",'
              '"kind":"edit","status":"completed",'
              '"changed_files":["src/a.rs"]}',
          id: '1',
        ),
      );
      api.events.add(
        SseEvent(
          'part',
          '{"type":"tool_call","id":"tc2","title":"Edit",'
              '"kind":"edit","status":"in_progress",'
              '"changed_files":["src/b.rs"]}',
          id: '2',
        ),
      );
      await Future.delayed(const Duration(milliseconds: 10));

      expect(opened, ['src/b.rs']);
    });
  });

  group('resendMessage', () {
    ThreadDetail detailWith(List<Message> messages) => ThreadDetail(
      thread: Thread(
        id: 't1',
        title: 'Test',
        projectId: 1,
        model: 'm1',
        permissionMode: 'normal',
        createdAt: '',
        updatedAt: '',
      ),
      messages: messages,
      totalMessages: messages.length,
    );

    test('regenerate drops the tail once the run commits', () async {
      final api = _ResendApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        detail: AsyncValue.ready(
          detailWith([
            Message(id: 1, role: 'user', content: 'one'),
            Message(id: 2, role: 'assistant', content: 'r1'),
            Message(id: 3, role: 'user', content: 'two'),
            Message(id: 4, role: 'assistant', content: 'r2'),
          ]),
        ),
      );
      store.onStateChanged = () {};

      await store.resendMessage(
        Message(id: 2, role: 'assistant', content: 'r1'),
      );

      expect(api.resendCalls, 1);
      expect(api.lastResendMessageId, 2);
      expect(api.lastEditedPrompt, isNull);
      // Nothing is dropped until the server commits the run.
      expect(store.displayDetail?.messages, hasLength(4));

      api.resendController.add(
        SseEvent('user_message', '{"id": 1, "role": "user", "content": "one"}'),
      );
      await Future.delayed(const Duration(milliseconds: 10));
      expect(store.displayDetail?.messages.map((m) => m.id), [1]);

      api.resendController.add(
        SseEvent('done', '{"id": 5, "role": "assistant", "content": "new"}'),
      );
      await Future.delayed(const Duration(milliseconds: 10));
      expect(store.displayDetail?.messages.map((m) => m.id), [1, 5]);
    });

    test('edit resends the new prompt and drops the old turn', () async {
      final api = _ResendApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        detail: AsyncValue.ready(
          detailWith([
            Message(id: 1, role: 'user', content: 'one'),
            Message(id: 2, role: 'assistant', content: 'r1'),
            Message(id: 3, role: 'user', content: 'two'),
            Message(id: 4, role: 'assistant', content: 'r2'),
          ]),
        ),
      );
      store.onStateChanged = () {};

      await store.resendMessage(
        Message(id: 3, role: 'user', content: 'two'),
        editedPrompt: 'two edited',
      );

      expect(api.resendCalls, 1);
      expect(api.lastResendMessageId, 3);
      expect(api.lastEditedPrompt, 'two edited');
      // The edited prompt shows up optimistically right away.
      final clientId = store.displayDetail?.messages.last.clientMessageId;
      expect(clientId, isNotNull);

      api.resendController.add(
        SseEvent(
          'user_message',
          '{"id": 6, "role": "user", "content": "two edited", '
              '"client_message_id": "$clientId"}',
        ),
      );
      await Future.delayed(const Duration(milliseconds: 10));
      expect(store.displayDetail?.messages.map((m) => m.id), [1, 2, 6]);
      expect(store.displayDetail?.messages.last.content, 'two edited');

      api.resendController.add(
        SseEvent('done', '{"id": 7, "role": "assistant", "content": "new"}'),
      );
      await Future.delayed(const Duration(milliseconds: 10));
      expect(store.displayDetail?.messages.map((m) => m.id), [1, 2, 6, 7]);
    });

    test('ignores resend while a send is in flight', () async {
      final api = _ResendApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        composerText: 'busy',
        detail: AsyncValue.ready(
          detailWith([
            Message(id: 1, role: 'user', content: 'one'),
            Message(id: 2, role: 'assistant', content: 'r1'),
          ]),
        ),
      );
      store.onStateChanged = () {};

      await store.sendMessage();
      await store.resendMessage(
        Message(id: 2, role: 'assistant', content: 'r1'),
      );

      expect(api.resendCalls, 0);
    });

    test('409 keeps the tail and restores the edited composer', () async {
      final api = _ResendApiService();
      final store = ThreadStore(
        api: api,
        threadId: 't1',
        projectId: 1,
        detail: AsyncValue.ready(
          detailWith([
            Message(id: 1, role: 'user', content: 'one'),
            Message(id: 2, role: 'assistant', content: 'r1'),
            Message(id: 3, role: 'user', content: 'two'),
            Message(id: 4, role: 'assistant', content: 'r2'),
          ]),
        ),
      );
      store.onStateChanged = () {};

      await store.resendMessage(
        Message(id: 3, role: 'user', content: 'two'),
        editedPrompt: 'two edited',
      );
      api.resendController.addError(ApiException('thread is running', 409));
      await Future.delayed(const Duration(milliseconds: 10));

      expect(store.displayDetail?.messages.map((m) => m.id), [1, 2, 3, 4]);
      expect(store.composerText, 'two edited');
    });
  });

  group('stream recovery', () {
    ThreadStore storeFor(ApiService api) => ThreadStore(
      api: api,
      threadId: 't1',
      projectId: 1,
      composerText: 'hello',
      detail: AsyncValue.ready(
        ThreadDetail(
          thread: Thread(
            id: 't1',
            title: 'Test',
            projectId: 1,
            model: 'm1',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
          messages: const [],
        ),
      ),
    );

    Future<void> ackSend(_RecoverableApiService api, ThreadStore store) async {
      final clientId = store.displayDetail?.messages.last.clientMessageId;
      api.sendController.add(
        SseEvent(
          'user_message',
          '{"id":2,"role":"user","content":"hello",'
              '"client_message_id":"$clientId"}',
          id: '1',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    test(
      'transport error while running resubscribes instead of failing',
      () async {
        final api = _RecoverableApiService();
        api.runResponse = {'status': 'running', 'parts': [], 'last_seq': 2};
        final store = storeFor(api);
        store.onStateChanged = () {};
        final finished = <bool>[];
        store.onRunFinished = finished.add;
        await store.sendMessage();
        await ackSend(api, store);
        expect(store.streaming.phase, StreamPhase.running);

        // A proxy idle timeout kills the socket: the fetcher reports an
        // error and then closes, like a real drop.
        api.sendController.addError(ApiException('connection reset', 0));
        await api.sendController.close();
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(store.streaming.phase, StreamPhase.running);
        // The error/close pair shares a single recovery probe.
        expect(api.getThreadRunCalls, 1);
        expect(api.watchCalls, 1);
        expect(finished, isEmpty);

        api.eventsController.add(
          SseEvent(
            'done',
            '{"id":3,"role":"assistant","content":"Final"}',
            id: '3',
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 10));

        expect(store.streaming.phase, StreamPhase.completed);
        expect(finished, [false]);
      },
    );

    test('stream end while running resubscribes', () async {
      final api = _RecoverableApiService();
      api.runResponse = {'status': 'running', 'parts': []};
      final store = storeFor(api);
      store.onStateChanged = () {};
      await store.sendMessage();
      await ackSend(api, store);

      await api.sendController.close();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(store.streaming.phase, StreamPhase.running);
      expect(api.watchCalls, 1);
    });

    test('dispose stops the stop-tail message poll', () async {
      final api = _RecoverableApiService();
      api.runResponse = {'status': 'running', 'parts': []};
      final store = storeFor(api);
      store.onStateChanged = () {};
      await store.sendMessage();
      await ackSend(api, store);

      api.runResponse = {'status': 'stopped', 'parts': []};
      await api.sendController.close();
      await Future<void>.delayed(const Duration(milliseconds: 250));
      final calls = api.getThreadMessagesCalls;
      expect(calls, greaterThan(0));

      store.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 450));
      expect(api.getThreadMessagesCalls, calls);
    });

    test(
      'stream end mid-send applies the real outcome when the send landed',
      () async {
        final api = _RecoverableApiService();
        api.runResponse = {'status': 'completed', 'parts': []};
        final store = storeFor(api);
        store.onStateChanged = () {};
        final finished = <bool>[];
        store.onRunFinished = finished.add;
        await store.sendMessage();
        final clientId = store.displayDetail?.messages.last.clientMessageId;
        api.tailMessages = [
          Message(
            id: 2,
            role: 'user',
            content: 'hello',
            clientMessageId: clientId,
          ),
          Message(id: 3, role: 'assistant', content: 'done'),
        ];

        // The socket dies before the user_message echo arrives, but the
        // server persisted the message and the run finished.
        await api.sendController.close();
        // The resync fetches twice, ~400ms apart.
        await Future<void>.delayed(const Duration(milliseconds: 800));

        expect(store.streaming.phase, StreamPhase.completed);
        expect(store.composerText, '');
        expect(store.displayDetail?.messages.map((m) => m.id), [2, 3]);
        expect(finished, [false]);
      },
    );

    test(
      'stream end mid-send with no persisted message fails and restores',
      () async {
        final api = _RecoverableApiService();
        final store = storeFor(api);
        store.onStateChanged = () {};
        final finished = <bool>[];
        store.onRunFinished = finished.add;
        await store.sendMessage();

        await api.sendController.close();
        await Future<void>.delayed(const Duration(milliseconds: 800));

        expect(store.streaming.phase, StreamPhase.failed);
        expect(store.composerText, 'hello');
        expect(finished, [true]);
      },
    );

    test('terminal state snapshot followed by close still finalizes', () async {
      final api = _RecoverableApiService();
      api.runResponse = {'status': 'running', 'parts': []};
      final store = storeFor(api);
      store.onStateChanged = () {};
      final finished = <bool>[];
      store.onRunFinished = finished.add;
      await store.sendMessage();
      await ackSend(api, store);

      // The socket drops; the probe reports the run still alive so the
      // store resubscribes.
      await api.sendController.close();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(api.watchCalls, 1);

      // The run finishes in the gap: the new stream opens with a terminal
      // snapshot and immediately closes.
      api.runResponse = {'status': 'completed', 'parts': []};
      api.tailMessages = [
        Message(id: 2, role: 'user', content: 'hello'),
        Message(id: 3, role: 'assistant', content: 'late reply'),
      ];
      api.eventsController.add(
        SseEvent('state', '{"status":"completed","parts":[]}'),
      );
      await api.eventsController.close();
      await Future<void>.delayed(const Duration(milliseconds: 100));

      expect(store.streaming.phase, StreamPhase.completed);
      // Finalization must still pull the persisted reply and report the
      // finished run — a bare stream close must not swallow them.
      expect(store.displayDetail?.messages.map((m) => m.id), [2, 3]);
      expect(finished, [false]);
    });

    test('stream drop adopts the real failed status from the server', () async {
      final api = _RecoverableApiService();
      api.runResponse = {
        'status': 'failed',
        'parts': [],
        'error': 'provider exploded',
      };
      final store = storeFor(api);
      store.onStateChanged = () {};
      final finished = <bool>[];
      store.onRunFinished = finished.add;
      await store.sendMessage();
      await ackSend(api, store);

      api.sendController.addError(ApiException('connection reset', 0));
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(store.streaming.phase, StreamPhase.failed);
      expect(store.streaming.error, 'provider exploded');
      expect(finished, [true]);
      // The composer must not be restored: the user message landed and is
      // part of the failed turn.
      expect(store.composerText, '');
    });

    test(
      'client errors still fail immediately without probing run status',
      () async {
        final api = _RecoverableApiService();
        final store = storeFor(api);
        store.onStateChanged = () {};
        await store.sendMessage();

        api.sendController.addError(ApiException('prompt is required', 400));
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(store.streaming.phase, StreamPhase.failed);
        expect(api.getThreadRunCalls, 0);
        expect(store.composerText, 'hello');
      },
    );

    test('unreachable server falls back to failed after retries', () async {
      final api = _RecoverableApiService();
      api.runError = Exception('offline');
      final store = storeFor(api);
      store.onStateChanged = () {};
      await store.sendMessage();
      await ackSend(api, store);

      api.sendController.addError(ApiException('connection reset', 0));
      // Probes retry at ~500ms, 1s and 2s before giving up.
      await Future<void>.delayed(const Duration(milliseconds: 4500));

      expect(store.streaming.phase, StreamPhase.failed);
      expect(api.getThreadRunCalls, 4);
    }, timeout: const Timeout(Duration(seconds: 15)));
  });
}

class _CursorApiService extends ApiService {
  _CursorApiService() : super(client: _ThrowingClient());

  var getThreadMessagesCalls = 0;

  @override
  Future<ThreadDetail> getThread(
    String id, {
    bool includeMessages = false,
    int? turnLimit,
  }) => Future.value(
    ThreadDetail(
      thread: Thread(
        id: id,
        title: 'Test',
        projectId: 1,
        model: 'm1',
        permissionMode: 'normal',
        createdAt: '',
        updatedAt: '',
      ),
      messages: const [],
      totalMessages: 3,
    ),
  );

  @override
  Future<Map<String, dynamic>> getThreadRun(String id) =>
      Future.value({'status': 'idle', 'parts': []});

  @override
  Future<void> updateThreadSettings(
    String id, {
    String? provider,
    String? model,
    String? permissionMode,
    String? reasoningEffort,
    String? permissions,
    String? envMode,
    String? isolation,
  }) => Future.value();

  @override
  Future<MessagePage> getThreadMessages(
    String id, {
    int? beforeId,
    int? afterId,
    int? turnLimit,
    String? beforeCursor,
    int limit = 50,
  }) async {
    getThreadMessagesCalls++;
    if (beforeCursor == 'c1') {
      return MessagePage(
        messages: [Message(id: 1, role: 'user', content: 'older')],
        total: 3,
        turnLimit: 50,
        rawCount: 1,
        hasMore: false,
      );
    }
    return MessagePage(
      messages: [
        Message(id: 2, role: 'user', content: 'hello'),
        Message(id: 3, role: 'assistant', content: 'hi'),
      ],
      total: 3,
      turnLimit: 50,
      rawCount: 2,
      beforeCursor: 'c1',
      hasMore: true,
    );
  }
}

class _StopFailingApiService extends _TestApiService {
  @override
  Future<void> stopThread(String id) =>
      Future.error(Exception('stopThread failed'));
}

class _FailingMessagesApiService extends ApiService {
  _FailingMessagesApiService() : super(client: _ThrowingClient());

  var getThreadMessagesCalls = 0;

  @override
  Future<MessagePage> getThreadMessages(
    String id, {
    int? beforeId,
    int? afterId,
    int? turnLimit,
    String? beforeCursor,
    int limit = 50,
  }) {
    getThreadMessagesCalls++;
    return Future.error(Exception('getThreadMessages failed'));
  }
}

class _EmptyPageApiService extends ApiService {
  _EmptyPageApiService() : super(client: _ThrowingClient());

  var getThreadMessagesCalls = 0;

  @override
  Future<MessagePage> getThreadMessages(
    String id, {
    int? beforeId,
    int? afterId,
    int? turnLimit,
    String? beforeCursor,
    int limit = 50,
  }) {
    getThreadMessagesCalls++;
    return Future.value(
      const MessagePage(messages: [], total: 0, hasMore: false),
    );
  }
}

class _RunningApiService extends _TestApiService {
  _RunningApiService(this.run);

  final StreamController<SseEvent> events = StreamController<SseEvent>();
  final Map<String, dynamic> run;

  @override
  Future<Map<String, dynamic>> getThreadRun(String id) => Future.value(run);

  @override
  Stream<SseEvent> watchThreadEvents(String id) => events.stream;
}

class _ReloadApiService extends ApiService {
  _ReloadApiService() : super(client: _ThrowingClient());

  var getThreadMessagesCalls = 0;

  @override
  Future<ThreadDetail> getThread(
    String id, {
    bool includeMessages = false,
    int? turnLimit,
  }) => Future.value(
    ThreadDetail(
      thread: Thread(
        id: id,
        title: 'New title',
        projectId: 1,
        model: 'm1',
        permissionMode: 'normal',
        createdAt: '',
        updatedAt: '2024-02-01T00:00:00.000Z',
      ),
      messages: const [],
      totalMessages: 2,
    ),
  );

  @override
  Future<Map<String, dynamic>> getThreadRun(String id) =>
      Future.value({'status': 'idle', 'parts': []});

  @override
  Future<void> updateThreadSettings(
    String id, {
    String? provider,
    String? model,
    String? permissionMode,
    String? reasoningEffort,
    String? permissions,
    String? envMode,
    String? isolation,
  }) => Future.value();

  @override
  Future<MessagePage> getThreadMessages(
    String id, {
    int? beforeId,
    int? afterId,
    int? turnLimit,
    String? beforeCursor,
    int limit = 50,
  }) async {
    getThreadMessagesCalls++;
    return MessagePage(
      messages: [
        Message(id: 1, role: 'user', content: 'hello'),
        Message(id: 2, role: 'assistant', content: 'hi'),
      ],
      total: 2,
      turnLimit: 50,
      rawCount: 2,
      beforeCursor: 'c1',
      hasMore: false,
    );
  }
}

void providerSelectionTests() {
  test('saveSettings sends the selected provider', () async {
    final api = _TestApiService();
    final store = ThreadStore(
      api: api,
      threadId: 't1',
      projectId: 1,
      selectedProvider: 'opencode',
      composerText: 'hello',
    );

    await store.saveSettings();

    expect(api.updateThreadSettingsCalls, 1);
    expect(api.lastProvider, 'opencode');
  });

  test('saveSettings omits provider when unset', () async {
    final api = _TestApiService();
    final store = ThreadStore(
      api: api,
      threadId: 't1',
      projectId: 1,
      composerText: 'hello',
    );

    await store.saveSettings();

    expect(api.lastProvider, isNull);
  });

  test('load seeds the provider from the thread', () async {
    final api = _TestApiService()..threadProviderId = 'opencode';
    final store = ThreadStore(api: api, threadId: 't1', projectId: 1);

    await store.load();

    expect(store.selectedProvider, 'opencode');
  });
}
