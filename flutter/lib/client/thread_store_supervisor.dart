import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:mime/mime.dart';

import '../api/api_service.dart';
import '../models/composer_mode.dart';
import '../models/models.dart';
import '../state/thread_store.dart';
import '../utils/debug_log.dart';
import 'serialization.dart';

typedef ClientCoreNotification =
    void Function(String method, Map<String, dynamic> params);

class ThreadStoreSupervisor {
  ThreadStoreSupervisor({required this.api, required this.notify});

  final ApiService api;
  final ClientCoreNotification notify;
  final _stores = <String, ThreadStore>{};
  final _detachedStores = <String, ThreadStore>{};
  final _revisions = <String, int>{};
  final _messageSignatures = <String, int>{};
  final _streamSignatures = <String, int>{};
  final _permissionIds = <String, String?>{};
  final _askIds = <String, String?>{};
  final _errors = <String, String?>{};
  final _streamWasActive = <String, bool>{};

  ThreadStore? operator [](String threadId) => _stores[threadId];

  Iterable<String> get openThreadIds => _stores.keys;

  Future<ThreadStore> open(String threadId) async {
    final existing = _stores[threadId];
    if (existing != null) {
      await existing.resume();
      await existing.ensureInitialMessagesLoaded();
      _markThreadViewed(threadId);
      publish(existing, force: true);
      return existing;
    }

    final detached = _detachedStores.remove(threadId);
    if (detached != null && detached.sendPending) {
      _stores[threadId] = detached;
      _attachStore(detached);
      await detached.ensureInitialMessagesLoaded();
      _markThreadViewed(threadId);
      publish(detached, force: true);
      return detached;
    }
    detached?.dispose();

    final initial = await api.getThread(threadId, includeMessages: false);
    final store = ThreadStore(
      api: api,
      threadId: threadId,
      projectId: initial.thread.projectId,
    );
    _attachStore(store);
    _stores[threadId] = store;
    await store.resume();
    await store.ensureInitialMessagesLoaded();
    _markThreadViewed(threadId);
    publish(store, force: true);
    return store;
  }

  void _attachStore(ThreadStore store) {
    store.onStateChanged = () => publish(store);
    store.onThreadUpdated = (_) => publish(store);
  }

  Future<Map<String, dynamic>> openSnapshot(String threadId) async {
    final store = await open(threadId);
    return snapshotFor(store);
  }

  Future<void> close(String threadId) async {
    final store = _stores.remove(threadId);
    if (store == null) return;
    if (store.sendPending) {
      _retirePendingSend(store);
    } else {
      store.dispose();
    }
    _messageSignatures.remove(threadId);
    _streamSignatures.remove(threadId);
    _permissionIds.remove(threadId);
    _askIds.remove(threadId);
    _errors.remove(threadId);
    _streamWasActive.remove(threadId);
  }

  ThreadStore requireStore(String threadId) {
    final store = _stores[threadId];
    if (store == null) {
      throw StateError('thread is not open');
    }
    return store;
  }

  void _retirePendingSend(ThreadStore store) {
    final threadId = store.threadId;
    store.onThreadUpdated = null;
    store.onStateChanged = () {
      if (store.sendPending) return;
      if (identical(_detachedStores[threadId], store)) {
        _detachedStores.remove(threadId);
      }
      store.dispose();
    };
    _detachedStores[threadId] = store;
    if (!store.sendPending) store.onStateChanged?.call();
  }

  Future<void> syncRunningThread(String threadId) async {
    final store = _stores[threadId];
    if (store == null || store.streaming.isActive) return;
    try {
      await store.resume();
    } catch (e) {
      debugLogFailure('clientCore.syncRunning', e, threadId: threadId);
    }
  }

  Future<Map<String, dynamic>> send({
    required String threadId,
    required String prompt,
    String? mode,
    List<String> files = const [],
    String? provider,
    String? model,
    String? permissionMode,
    String? reasoningEffort,
  }) async {
    final store = requireStore(threadId);
    if (provider != null) store.selectedProvider = provider;
    if (model != null) store.selectedModel = model;
    if (permissionMode != null) store.selectedPermission = permissionMode;
    if (reasoningEffort != null) store.selectedReasoning = reasoningEffort;
    store.composerMode = ComposerModeX.fromString(mode);
    store.attachments = await _readFiles(files);
    store.setComposerText(prompt);
    await store.sendMessage();
    return snapshotFor(store);
  }

  Future<List<({String filename, String mime, Uint8List bytes})>> _readFiles(
    List<String> paths,
  ) async {
    final files = <({String filename, String mime, Uint8List bytes})>[];
    for (final path in paths) {
      final file = File(path);
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file) {
        throw StateError('attachment is not a file: $path');
      }
      if (stat.size > 16 * 1024 * 1024) {
        throw StateError('attachment exceeds 16 MiB: $path');
      }
      final bytes = await file.readAsBytes();
      files.add((
        filename: path.split(Platform.pathSeparator).last,
        mime: lookupMimeType(path) ?? 'application/octet-stream',
        bytes: bytes,
      ));
    }
    return files;
  }

  Future<Map<String, dynamic>> updateSettings(
    String threadId, {
    String? provider,
    String? model,
    String? permissionMode,
    String? reasoningEffort,
    String? isolation,
  }) async {
    final store = requireStore(threadId);
    if (provider != null) store.selectedProvider = provider;
    if (model != null) store.selectedModel = model;
    if (permissionMode != null) store.selectedPermission = permissionMode;
    if (reasoningEffort != null) store.selectedReasoning = reasoningEffort;
    if (isolation != null && isolation.isNotEmpty) {
      store.selectedIsolation = isolation;
    }
    await store.saveSettings();
    publish(store, force: true);
    return snapshotFor(store);
  }

  Future<Map<String, dynamic>> loadMoreMessages(String threadId) async {
    final store = requireStore(threadId);
    await store.loadMoreMessages();
    publish(store, force: true);
    return snapshotFor(store);
  }

  Future<void> stop(String threadId) async {
    final store = requireStore(threadId);
    if (store.sendPending) {
      await store.abortPendingSend(stopRun: true);
    }
    if (!store.sending) return;
    await store.stop();
  }

  Future<void> respondPermission(String threadId, String? optionId) =>
      requireStore(threadId).respondToPermissionRequest(optionId);

  Future<void> respondAsk(String threadId, Map<String, dynamic>? answers) =>
      requireStore(threadId).respondToAskRequest(answers);

  Map<String, dynamic> snapshotFor(ThreadStore store) {
    final detail = store.displayDetail;
    return {
      'thread_id': store.threadId,
      'state': stateFor(store),
      'messages': [
        for (final message in detail?.messages ?? const <Message>[])
          messageToJson(message),
      ],
      'total_messages': detail?.totalMessages ?? 0,
      'before_cursor': detail?.beforeCursor,
      'has_more': detail?.hasMore ?? false,
      'streaming': streamingToJson(store.streaming),
    };
  }

  Map<String, dynamic> stateFor(ThreadStore store) {
    final detail = store.detail.valueOrNull;
    return {
      'thread_id': store.threadId,
      'revision': _revisions[store.threadId] ?? 0,
      'status': store.status.name,
      'thread': detail == null ? null : threadToJson(detail.thread),
      'provider': store.selectedProvider,
      'model': store.selectedModel,
      'permission_mode': store.selectedPermission,
      'reasoning_effort': store.selectedReasoning,
      'composer_mode': store.composerMode.name,
      'draft': store.composerText,
      'sending': store.sending,
      'send_pending': store.sendPending,
      'last_run_status': store.lastRunStatus,
      'started_at': store.startedAt,
      'global_error': store.globalError.isEmpty ? null : store.globalError,
      'context_usage': store.contextUsage == null
          ? null
          : contextUsageToJson(store.contextUsage!),
    };
  }

  void publish(ThreadStore store, {bool force = false}) {
    final id = store.threadId;
    final streamActive = store.streaming.isActive;
    if ((_streamWasActive[id] ?? false) && !streamActive) {
      _markThreadViewed(id);
    }
    _streamWasActive[id] = streamActive;
    final revision = (_revisions[id] ?? 0) + 1;
    _revisions[id] = revision;
    notify('thread/state', stateFor(store));

    final detail = store.displayDetail;
    final messages = detail?.messages ?? const <Message>[];
    var messageSignature = Object.hash(
      messages.length,
      detail?.totalMessages ?? 0,
      detail?.beforeCursor,
    );
    for (final message in messages) {
      messageSignature = Object.hash(messageSignature, message);
    }
    if (force || _messageSignatures[id] != messageSignature) {
      _messageSignatures[id] = messageSignature;
      notify('thread/messages', {
        'thread_id': id,
        'revision': revision,
        'messages': [for (final message in messages) messageToJson(message)],
        'total_messages': detail?.totalMessages ?? messages.length,
        'before_cursor': detail?.beforeCursor,
        'has_more': detail?.hasMore ?? false,
      });
    }

    final streaming = store.streaming;
    final streamSignature = Object.hash(
      streaming.phase,
      streaming.digest,
      streaming.thinkingActive,
      streaming.pendingPermission?.requestId,
      streaming.pendingAsk?.requestId,
      streaming.error,
      streaming.rateLimit,
      streaming.startedAt,
    );
    if (force || _streamSignatures[id] != streamSignature) {
      _streamSignatures[id] = streamSignature;
      notify('thread/streaming', {
        'thread_id': id,
        'revision': revision,
        'streaming': streamingToJson(streaming),
      });
    }

    final permissionId = streaming.pendingPermission?.requestId;
    if (force || _permissionIds[id] != permissionId) {
      _permissionIds[id] = permissionId;
      if (permissionId != null) {
        notify('thread/permission', {
          'thread_id': id,
          'permission': permissionToJson(streaming.pendingPermission!),
        });
      }
    }

    final askId = streaming.pendingAsk?.requestId;
    if (force || _askIds[id] != askId) {
      _askIds[id] = askId;
      if (askId != null) {
        notify('thread/ask', {
          'thread_id': id,
          'ask': askToJson(streaming.pendingAsk!),
        });
      }
    }

    final error =
        streaming.error ??
        (store.globalError.isEmpty ? null : store.globalError);
    if (force || _errors[id] != error) {
      _errors[id] = error;
      if (error != null) {
        notify('thread/error', {'thread_id': id, 'error': error});
      }
    }
  }

  void _markThreadViewed(String threadId) {
    unawaited(() async {
      try {
        await api.markThreadViewed(threadId);
      } catch (e) {
        debugLogFailure('clientCore.markViewed', e, threadId: threadId);
      }
    }());
  }

  Future<void> dispose() async {
    for (final store in _stores.values) {
      store.dispose();
    }
    for (final store in _detachedStores.values) {
      store.dispose();
    }
    _stores.clear();
    _detachedStores.clear();
    _messageSignatures.clear();
    _streamSignatures.clear();
    _permissionIds.clear();
    _askIds.clear();
    _errors.clear();
    _streamWasActive.clear();
  }
}
