import 'dart:async';
import 'dart:typed_data';

import 'package:devinorium_frontend/api/api_client.dart';
import 'package:devinorium_frontend/api/api_service.dart';
import 'package:devinorium_frontend/client/thread_store_supervisor.dart';
import 'package:devinorium_frontend/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

class _ThrowingClient implements BaseApiClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _SupervisorApiService extends ApiService {
  _SupervisorApiService() : super(client: _ThrowingClient());

  final eventsController = StreamController<SseEvent>();
  final sendEventsController = StreamController<SseEvent>();
  var watchCalls = 0;
  var runStatus = 'idle';
  var messageRequests = 0;
  String? lastBeforeCursor;
  var viewedCalls = 0;
  var stopCalls = 0;
  var tailMessages = <Message>[];
  String? lastClientMessageId;

  @override
  Future<ThreadDetail> getThread(
    String id, {
    bool includeMessages = false,
    int? turnLimit,
  }) {
    return Future.value(
      ThreadDetail(
        thread: Thread(
          id: id,
          title: 'Test',
          projectId: 1,
          providerId: 'devin-cli',
          model: 'devin',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: const [],
        totalMessages: 2,
      ),
    );
  }

  @override
  Future<Map<String, dynamic>> getThreadRun(String id) {
    return Future.value({'status': runStatus, 'parts': []});
  }

  @override
  Stream<SseEvent> watchThreadEvents(String id) {
    watchCalls++;
    return eventsController.stream;
  }

  @override
  Future<void> markThreadViewed(String id) async {
    viewedCalls++;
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
    messageRequests++;
    lastBeforeCursor = beforeCursor;
    if (beforeCursor == 'cursor-2') {
      return Future.value(
        MessagePage(
          messages: [Message(id: 1, role: 'assistant', content: 'older')],
          total: 2,
          hasMore: false,
        ),
      );
    }
    return Future.value(
      MessagePage(
        messages: tailMessages.isNotEmpty
            ? tailMessages
            : [Message(id: 2, role: 'assistant', content: 'newer')],
        total: 2,
        beforeCursor: 'cursor-2',
        hasMore: true,
      ),
    );
  }

  @override
  Future<void> stopThread(String id) async {
    stopCalls++;
  }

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
    lastClientMessageId = clientMessageId;
    return sendEventsController.stream;
  }
}

void main() {
  test(
    'opening a running thread subscribes to its live event stream',
    () async {
      final api = _SupervisorApiService()..runStatus = 'running';
      final supervisor = ThreadStoreSupervisor(api: api, notify: (_, _) {});
      await supervisor.open('t1');
      expect(api.watchCalls, 1);
      await supervisor.dispose();
    },
  );

  test('run activity sync subscribes an open idle thread', () async {
    final api = _SupervisorApiService();
    final supervisor = ThreadStoreSupervisor(api: api, notify: (_, _) {});
    await supervisor.open('t1');
    expect(api.watchCalls, 0);

    api.runStatus = 'running';
    await supervisor.syncRunningThread('t1');

    expect(api.watchCalls, 1);
    await supervisor.dispose();
  });

  test('opening and finishing a visible run marks the thread viewed', () async {
    final api = _SupervisorApiService()..runStatus = 'running';
    final supervisor = ThreadStoreSupervisor(api: api, notify: (_, _) {});
    final store = await supervisor.open('t1');
    expect(api.viewedCalls, 1);

    api.eventsController.add(
      SseEvent('state', '{"status":"completed","parts":[]}'),
    );
    await Future<void>.delayed(Duration.zero);
    expect(store.streaming.isActive, isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(api.viewedCalls, greaterThanOrEqualTo(2));
    await supervisor.dispose();
  });

  test(
    'stopping an unacknowledged send aborts the upload and persisted run',
    () async {
      final api = _SupervisorApiService();
      final supervisor = ThreadStoreSupervisor(api: api, notify: (_, _) {});
      final store = await supervisor.open('t1');
      await supervisor.send(threadId: 't1', prompt: 'hello');
      api.tailMessages = [
        Message(
          id: 3,
          role: 'user',
          content: 'hello',
          clientMessageId: api.lastClientMessageId,
        ),
      ];

      await supervisor.stop('t1');

      expect(store.sendPending, isFalse);
      expect(api.sendEventsController.hasListener, isFalse);
      expect(api.stopCalls, 1);
      await supervisor.dispose();
      await api.sendEventsController.close();
    },
  );

  test(
    'closing during an unacknowledged send keeps the upload alive',
    () async {
      final api = _SupervisorApiService();
      final supervisor = ThreadStoreSupervisor(api: api, notify: (_, _) {});
      final store = await supervisor.open('t1');
      await supervisor.send(threadId: 't1', prompt: 'hello');
      expect(store.sendPending, isTrue);

      await supervisor.close('t1');
      expect(store.onStateChanged, isNotNull);
      expect(api.sendEventsController.hasListener, isTrue);

      final reopened = await supervisor.open('t1');
      expect(identical(reopened, store), isTrue);
      await supervisor.close('t1');

      api.sendEventsController.add(
        SseEvent('user_message', '{"id":1,"role":"user","content":"hello"}'),
      );
      for (var i = 0; i < 20; i++) {
        if (store.onStateChanged == null &&
            !api.sendEventsController.hasListener) {
          break;
        }
        await Future<void>.delayed(Duration.zero);
      }
      expect(store.onStateChanged, isNull);
      expect(api.sendEventsController.hasListener, isFalse);
      await supervisor.dispose();
      await api.sendEventsController.close();
    },
  );

  test(
    'loadMoreMessages prepends the older page and updates paging state',
    () async {
      final api = _SupervisorApiService();
      final supervisor = ThreadStoreSupervisor(api: api, notify: (_, _) {});
      final store = await supervisor.open('t1');
      expect(store.displayDetail?.messages, hasLength(1));

      final snapshot = await supervisor.loadMoreMessages('t1');
      expect(api.lastBeforeCursor, 'cursor-2');
      expect(snapshot['has_more'], isFalse);
      expect((snapshot['messages'] as List).map((m) => m['content']), [
        'older',
        'newer',
      ]);
      await supervisor.dispose();
    },
  );
}
