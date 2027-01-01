part of 'package:devinorium_frontend/state/app_state.dart';

int _compareThreadsForSidebar(Thread a, Thread b) {
  if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
  final byUpdated = b.updatedAt.compareTo(a.updatedAt);
  if (byUpdated != 0) return byUpdated;
  return b.id.compareTo(a.id);
}

mixin ThreadListStore on AppStateBase {
  @override
  List<Thread> _threads = [];
  @override
  final Set<String> _runningThreadIds = {};
  static const int _threadChunkSize = 50;
  @override
  int _userThreadsOffset = 0;
  @override
  bool _userThreadsHasMore = true;
  @override
  bool _loadingMoreUserThreads = false;
  @override
  final Map<int, int> _projectThreadOffsets = {};
  @override
  final Map<int, bool> _projectThreadsHasMore = {};
  @override
  final Map<int, bool> _loadingMoreProjectThreads = {};
  @override
  List<ThreadGroup> _groups = [];
  // Bumped by openThread and createNewThread so the last navigation wins:
  // a slower earlier open cannot overwrite the store the user picked last.
  int _threadNavSeq = 0;
  @override
  String? _activeThreadId;
  @override
  bool _threadOpening = false;
  @override
  final Map<String, ThreadStore> _threadStores = {};
  @override
  final Set<String> _visibleThreadIds = {};
  final Map<String, Future<ThreadStore?>> _threadStoreLoads = {};
  @override
  ThreadStore? _activeStore;
  String? _heldReviewThreadId;
  String? get heldReviewThreadId => _heldReviewThreadId;
  @override
  List<Thread> get threads => _threads;
  @override
  Set<String> get runningThreadIds => _runningThreadIds;
  @override
  List<ThreadGroup> get groups => _groups;
  @override
  String? get activeThreadId => _activeThreadId;
  @override
  ThreadDetail? get activeThreadDetail => _activeStore?.displayDetail;
  @override
  bool get activeThreadLoading =>
      _threadOpening || _activeStore?.status == ThreadStoreStatus.loading;
  @override
  bool get hasActiveThreadStore => _activeStore != null;
  @override
  bool get creatingThread => _creatingThread;
  bool _creatingThread = false;
  @override
  ThreadStore? get activeThreadStore => _activeStore;
  @override
  ThreadStore? threadStoreFor(String id) => _threadStores[id];
  @override
  bool get sending => _activeStore?.sending ?? false;
  @override
  bool get sendPending => _activeStore?.sendPending ?? false;
  @override
  String? get lastRunStatus => _activeStore?.lastRunStatus;
  @override
  List<MessagePart> get streamingParts =>
      _activeStore?.streamingParts ?? const [];
  @override
  int get streamingDigest => _activeStore?.streamingDigest ?? 0;
  @override
  bool get streamingThinkingActive =>
      _activeStore?.streamingThinkingActive ?? false;
  @override
  PermissionRequest? get pendingPermissionRequest =>
      _activeStore?.pendingPermissionRequest;
  @override
  AskRequest? get pendingAskRequest => _activeStore?.pendingAskRequest;
  @override
  String? get startedAt => _activeStore?.startedAt;
  @override
  RateLimitWait? get rateLimit => _activeStore?.rateLimit;
  @override
  bool get hasMoreThreads => _userThreadsHasMore;
  @override
  bool get isLoadingMoreThreads => _loadingMoreUserThreads;
  @override
  bool hasMoreProjectThreads(int projectId) =>
      _projectThreadsHasMore[projectId] ?? false;
  @override
  bool isLoadingMoreProjectThreads(int projectId) =>
      _loadingMoreProjectThreads[projectId] ?? false;
  @override
  String? _threadTitle(String id) {
    for (final t in _threads) {
      if (t.id == id) return t.title;
    }
    return null;
  }

  @override
  bool _userThreadsResetPending = false;
  @override
  final Set<int> _projectThreadsResetPending = {};

  @override
  Future<void> _loadUserThreadsChunk({bool reset = false}) async {
    if (_authRequired) return;
    if (reset) {
      if (_loadingMoreUserThreads) {
        // Zeroing the offset now would corrupt the in-flight page; run the
        // reset once it settles.
        _userThreadsResetPending = true;
        return;
      }
      _userThreadsOffset = 0;
      _userThreadsHasMore = true;
    }
    if (!_userThreadsHasMore || _loadingMoreUserThreads) return;
    _loadingMoreUserThreads = true;
    final gen = _serverSeq;
    try {
      final chunk = await api.listThreads(
        limit: _threadChunkSize,
        offset: _userThreadsOffset,
      );
      if (gen != _serverSeq) return;
      _mergeThreads(chunk);
      _userThreadsOffset += chunk.length;
      _userThreadsHasMore = chunk.length == _threadChunkSize;
      _clearKeyedError('threads');
    } catch (e) {
      if (gen != _serverSeq) return;
      _checkAuthFailure(e);
      _setKeyedError('threads', '$e');
      debugLogFailure('threadList.loadUserThreadsChunk', e);
      notifyListeners();
    } finally {
      if (gen == _serverSeq) {
        _loadingMoreUserThreads = false;
        if (_userThreadsResetPending) {
          _userThreadsResetPending = false;
          unawaited(_loadUserThreadsChunk(reset: true));
        }
      }
    }
  }

  @override
  Future<void> _loadProjectThreadsChunk(
    int projectId, {
    bool reset = false,
    Future<void>? mergeAfter,
  }) async {
    if (_authRequired) return;
    if (reset) {
      if (_loadingMoreProjectThreads[projectId] ?? false) {
        _projectThreadsResetPending.add(projectId);
        return;
      }
      _projectThreadOffsets[projectId] = 0;
      _projectThreadsHasMore[projectId] = true;
    }
    final offset = _projectThreadOffsets[projectId] ?? 0;
    final hasMore = _projectThreadsHasMore[projectId] ?? true;
    if (!hasMore || (_loadingMoreProjectThreads[projectId] ?? false)) return;
    _loadingMoreProjectThreads[projectId] = true;
    final gen = _serverSeq;
    try {
      final chunk = await api.listThreadsForProject(
        projectId,
        limit: _threadChunkSize,
        offset: offset,
      );
      if (mergeAfter != null) await mergeAfter;
      if (gen != _serverSeq) return;
      _mergeThreads(chunk);
      _projectThreadOffsets[projectId] = offset + chunk.length;
      _projectThreadsHasMore[projectId] = chunk.length == _threadChunkSize;
      _clearKeyedError('threads');
    } catch (e) {
      if (gen != _serverSeq) return;
      _checkAuthFailure(e);
      _setKeyedError('threads', '$e');
      debugLogFailure('threadList.loadProjectThreadsChunk', e);
      notifyListeners();
    } finally {
      if (gen == _serverSeq) {
        _loadingMoreProjectThreads[projectId] = false;
        if (_projectThreadsResetPending.remove(projectId)) {
          unawaited(_loadProjectThreadsChunk(projectId, reset: true));
        }
      }
    }
  }

  @override
  bool _isThreadUnread(String threadId) {
    for (final t in _threads) {
      if (t.id == threadId) return t.unread;
    }
    // Not loaded: treat as unseen so a finished run still gets its badge.
    return true;
  }

  @override
  void _setThreadUnread(String threadId, bool unread) {
    final index = _threads.indexWhere((t) => t.id == threadId);
    if (index < 0 || _threads[index].unread == unread) return;
    _threads = [..._threads];
    _threads[index] = _threads[index].copyWith(unread: unread);
  }

  @override
  Future<void> _markThreadViewed(String threadId) async {
    _setThreadUnread(threadId, false);
    try {
      await api.markThreadViewed(threadId);
    } catch (e) {
      debugLogFailure('threadList.markViewed', e, threadId: threadId);
    }
  }

  @override
  void _mergeThreads(List<Thread> incoming) {
    if (incoming.isEmpty) return;
    final indexById = <String, int>{
      for (var i = 0; i < _threads.length; i++) _threads[i].id: i,
    };
    final merged = [..._threads];
    var changed = false;
    for (final thread in incoming) {
      final index = indexById[thread.id];
      if (index == null) {
        indexById[thread.id] = merged.length;
        merged.add(thread);
        changed = true;
      } else if (merged[index] != thread) {
        merged[index] = thread;
        changed = true;
      }
    }
    if (changed) _threads = merged;
  }

  Future<void> _loadThreadGroups(int gen) async {
    try {
      final groups = await api.listThreadGroups();
      if (gen != _serverSeq) return;
      _groups = groups;
    } catch (e) {
      debugLogFailure('threadList.listThreadGroups', e);
    }
  }

  @override
  Future<void> refreshThreadsAndGroups() async {
    if (_authRequired) return;
    final gen = _serverSeq;
    await Future.wait([
      _loadUserThreadsChunk(reset: true),
      _loadThreadGroups(gen),
    ]);
    notifyListeners();
    unawaited(refreshRunningThreads());
  }

  @override
  Future<void> loadMoreThreads() async {
    await _loadUserThreadsChunk();
    notifyListeners();
  }

  @override
  Future<void> loadMoreProjectThreads(int projectId) async {
    await _loadProjectThreadsChunk(projectId);
    notifyListeners();
  }

  @override
  Future<void> refreshRunningThreads() async {
    if (_authRequired) return;
    // While the lifecycle stream is connected it owns _runningThreadIds; a
    // poll response fetched before a run's completion event would otherwise
    // re-add the finished run and flip the tile back to working.
    if (_runEventsConnected) return;
    if (_threads.isEmpty) {
      _runningThreadIds.clear();
      notifyListeners();
      return;
    }

    final gen = _serverSeq;
    try {
      final running = await api.getThreadRuns();
      if (gen != _serverSeq) return;
      final loaded = <String>{for (final t in _threads) t.id};
      _runningThreadIds
        ..clear()
        ..addAll(running.where((id) => loaded.contains(id)));
    } catch (e) {
      // A failed poll must not erase state the lifecycle stream already
      // delivered; keep the last known ids instead.
      if (gen != _serverSeq) return;
      _checkAuthFailure(e);
      debugLogFailure('threadList.refreshRunningThreads', e);
    }
    notifyListeners();
  }

  @override
  void setVisibleThreadIds(Set<String> ids) {
    if (ids.length == _visibleThreadIds.length &&
        ids.every(_visibleThreadIds.contains)) {
      return;
    }
    _visibleThreadIds
      ..clear()
      ..addAll(ids);
  }

  @override
  void clearActiveThread() {
    _setActiveStore(null);
  }

  @override
  Future<ThreadStore?> ensureThreadStoreLoaded(String id) {
    if (_authRequired) return Future.value();
    final existing = _threadStores[id];
    if (existing != null &&
        existing.status != ThreadStoreStatus.deleted &&
        existing.detail.valueOrNull != null &&
        !existing.isSuspended) {
      return Future.value(existing);
    }
    final running = _threadStoreLoads[id];
    if (running != null) return running;
    if (existing == null) {
      _threadStores[id] = _createStore(id, status: ThreadStoreStatus.loading);
    }
    final future = _loadThreadStore(id);
    _threadStoreLoads[id] = future;
    return future.whenComplete(() {
      if (identical(_threadStoreLoads[id], future)) {
        _threadStoreLoads.remove(id);
      }
    });
  }

  Future<ThreadStore?> _loadThreadStore(String id) async {
    final gen = _serverSeq;
    try {
      final results = await Future.wait([
        api.getThread(id, includeMessages: false),
        api.getThreadProject(id),
      ]);
      if (gen != _serverSeq) return null;
      final detail = results[0] as ThreadDetail;
      var projectId = detail.thread.projectId;
      final info = results[1] as Map<String, dynamic>;
      final apiProjectId = (info['project_id'] as num?)?.toInt();
      if (apiProjectId != null && apiProjectId != 0) {
        projectId = apiProjectId;
      }
      var store = _threadStores[id];
      final reusable =
          store != null &&
          store.status != ThreadStoreStatus.deleted &&
          (store.detail.valueOrNull != null || store.projectId == projectId);
      if (reusable) {
        store.adoptDetail(detail);
      } else {
        final previous = store;
        previous?.dispose();
        store = _createStore(
          id,
          detail: detail,
          projectId: projectId,
          composerText: previous?.composerText ?? '',
          attachments: previous?.attachments,
          pathRefs: previous?.pathRefs,
          threadReferences: previous?.threadReferences,
          gitReferences: previous?.gitReferences,
          machineReferences: previous?.machineReferences,
          composerMode: previous?.composerMode ?? _composerMode,
          selectedModel: previous?.selectedModel.isNotEmpty == true
              ? previous!.selectedModel
              : detail.thread.model,
          selectedReasoning: previous?.selectedReasoning.isNotEmpty == true
              ? previous!.selectedReasoning
              : detail.thread.reasoningEffort,
          selectedPermission:
              previous != null && previous.selectedPermission != 'normal'
              ? previous.selectedPermission
              : detail.thread.permissionMode,
          selectedIsolation:
              previous != null && previous.selectedIsolation != 'host'
              ? previous.selectedIsolation
              : detail.thread.isolation,
          selectedProvider: previous?.selectedProvider.isNotEmpty == true
              ? previous!.selectedProvider
              : detail.thread.providerId,
        );
        _threadStores[id] = store;
      }
      _mergeThreads([detail.thread]);
      await store.resume();
      if (gen != _serverSeq) return null;
      final current = store.detail.valueOrNull;
      if (current != null &&
          current.totalMessages > 0 &&
          current.messages.isEmpty) {
        await store.ensureInitialMessagesLoaded();
      }
      notifyListeners();
      return store;
    } catch (e) {
      if (gen == _serverSeq) {
        debugLogFailure('threadList.ensureThreadStoreLoaded', e, threadId: id);
        final store = _threadStores[id];
        if (e is ApiException && e.statusCode == 404) {
          store?.markDeleted();
        } else {
          store?.markLoadFailed('$e');
        }
        notifyListeners();
      }
      return null;
    }
  }

  @override
  Future<void> openRenameThreadDialog(String id, String title) async {
    _renameProjectId = null;
    _renameThreadId = id;
    _renameInitialName = title;
    _dialog = DialogKind.renameThread;
    _userMenuOpen = false;
    notifyListeners();
  }

  @override
  Future<void> renameThread(String id, String title) async {
    _globalError = '';
    notifyListeners();
    final gen = _serverSeq;
    try {
      await api.renameThread(id, title);
      if (gen != _serverSeq) return;
      final index = _threads.indexWhere((t) => t.id == id);
      if (index >= 0) {
        _threads = [
          ..._threads.sublist(0, index),
          _threads[index].copyWith(title: title),
          ..._threads.sublist(index + 1),
        ];
      }
      if (_activeThreadId == id) {
        await _activeStore?.reloadDetail();
      }
      _dialog = DialogKind.none;
      _renameThreadId = null;
      _globalError = '';
      notifyListeners();
    } catch (e) {
      if (gen != _serverSeq) return;
      debugLogFailure('threadList.renameThread', e, threadId: id);
      _globalError = '$e';
      notifyListeners();
    }
  }

  @override
  Future<void> pinThread(String id, bool pinned) async {
    _globalError = '';
    notifyListeners();
    final gen = _serverSeq;
    try {
      final updated = await api.pinThread(id, pinned);
      if (gen != _serverSeq) return;
      final index = _threads.indexWhere((t) => t.id == id);
      if (index >= 0) {
        _threads = [..._threads];
        _threads[index] = updated;
        _threads.sort(_compareThreadsForSidebar);
      }
      if (_activeThreadId == id) {
        await _activeStore?.reloadDetail();
      }
      _globalError = '';
      notifyListeners();
    } catch (e) {
      if (gen != _serverSeq) return;
      debugLogFailure('threadList.pinThread', e, threadId: id);
      _globalError = '$e';
      notifyListeners();
    }
  }

  @override
  Future<String?> shareThread(String id) async {
    _globalError = '';
    notifyListeners();
    final gen = _serverSeq;
    try {
      final updated = await api.shareThread(id);
      if (gen != _serverSeq) return null;
      final index = _threads.indexWhere((t) => t.id == id);
      if (index >= 0) {
        _threads = [..._threads];
        _threads[index] = updated;
      }
      _globalError = '';
      notifyListeners();
      final shareId = updated.shareId;
      return shareId == null ? null : await api.shareUrl(shareId);
    } catch (e) {
      if (gen != _serverSeq) return null;
      debugLogFailure('threadList.shareThread', e, threadId: id);
      _globalError = '$e';
      notifyListeners();
      return null;
    }
  }

  @override
  Future<void> unshareThread(String id) async {
    _globalError = '';
    notifyListeners();
    final gen = _serverSeq;
    try {
      final updated = await api.unshareThread(id);
      if (gen != _serverSeq) return;
      final index = _threads.indexWhere((t) => t.id == id);
      if (index >= 0) {
        _threads = [..._threads];
        _threads[index] = updated;
      }
      _globalError = '';
      notifyListeners();
    } catch (e) {
      if (gen != _serverSeq) return;
      debugLogFailure('threadList.unshareThread', e, threadId: id);
      _globalError = '$e';
      notifyListeners();
    }
  }

  @override
  Future<void> createNewThread({int? projectId}) async {
    final targetId = projectId ?? _activeProjectId;
    if (targetId == null) {
      _globalError = appL10n.selectProjectFirst;
      notifyListeners();
      return;
    }
    if (targetId != _activeProjectId) {
      _setActiveStore(null);
      _activeProjectId = targetId;
      _page = MainPage.threads;
      notifyListeners();
    } else {
      _setActiveStore(null);
    }
    _page = MainPage.threads;
    _composerText = '';
    _composerTextThreadId = null;
    _attachments = [];
    _pathRefs = [];
    _threadReferences = [];
    _gitReferences = [];
    _machineReferences = [];
    _creatingThread = true;
    notifyListeners();
    final nav = ++_threadNavSeq;
    final gen = _serverSeq;
    try {
      final provider = selectedProvider;
      // Switch the catalog before creating so the stored model is one the
      // provider actually offers.
      await ensureModelsFor(provider);
      if (nav != _threadNavSeq || gen != _serverSeq) return;
      final model = _selectedModel;
      final reasoning = _selectedReasoning;
      final t = await api.createThread(
        projectId: targetId,
        title: appL10n.newThread,
        provider: provider,
        model: model.isEmpty ? null : model,
        permissionMode: _selectedPermission,
        reasoningEffort: reasoning.isEmpty ? null : reasoning,
      );
      if (nav != _threadNavSeq || gen != _serverSeq) return;
      final store = _createStore(
        t.id,
        projectId: targetId,
        composerMode: _composerMode,
        selectedModel: model,
        selectedReasoning: reasoning,
        selectedPermission: _selectedPermission,
        selectedIsolation: t.isolation,
        selectedProvider: t.providerId,
      );
      _threadStores[t.id] = store;
      _setActiveStore(store);
      await store.load();
      if (nav != _threadNavSeq || gen != _serverSeq) return;
      await refreshThreadsAndGroups();
    } catch (e) {
      if (gen != _serverSeq) return;
      debugLogFailure('threadList.createNewThread', e);
      _globalError = '$e';
      notifyListeners();
    } finally {
      _creatingThread = false;
      notifyListeners();
    }
  }

  bool _needsReviewBeforeOpen(String id) {
    Thread? thread;
    for (final candidate in _threads) {
      if (candidate.id == id) {
        thread = candidate;
        break;
      }
    }
    if (thread == null || !thread.unread) return false;
    final tag = backgroundThreadTag(
      running: _runningThreadIds.contains(id),
      unread: thread.unread,
      runStatus: threadRunStatus(id),
      attention: threadRunAttention(id),
      lastMessageRole: thread.lastMessageRole,
    );
    return isReviewStatusTag(tag);
  }

  @override
  Future<void> openThread(String id) async {
    if (_authRequired) return;
    final keepInReview = _needsReviewBeforeOpen(id);
    if (keepInReview) {
      _heldReviewThreadId = id;
    }
    final stopwatch = kDebugMode ? (Stopwatch()..start()) : null;
    final previous = _threadStores[id];
    final reusable =
        previous != null && previous.status != ThreadStoreStatus.deleted;
    if (reusable) {
      _setActiveStore(previous);
    } else {
      final pending = _createStore(id, status: ThreadStoreStatus.loading);
      _threadStores[id] = pending;
      _setActiveStore(pending);
    }
    _threadOpening = true;
    notifyListeners();
    final nav = ++_threadNavSeq;
    final gen = _serverSeq;
    try {
      // The detail fetch watermarks the thread as seen server-side; the
      // local flag catches up for list entries the merge leaves stale.
      final results = await Future.wait([
        api.getThread(id, includeMessages: false),
        api.getThreadProject(id),
      ]);
      if (nav != _threadNavSeq || gen != _serverSeq) return;
      final detail = results[0] as ThreadDetail;
      _mergeThreads([detail.thread]);
      _setThreadUnread(id, false);
      notifyListeners();

      // Discover the thread's project and switch the active project.
      var projectId = detail.thread.projectId;
      try {
        final info = results[1] as Map<String, dynamic>;
        final apiProjectId = (info['project_id'] as num).toInt();
        if (apiProjectId != 0) {
          projectId = apiProjectId;
        }
      } catch (e) {
        debugLogFailure('threadList.openThread.project', e, threadId: id);
      }
      _activeProjectId = projectId;

      // Load the threads list for the active project.
      _globalError = '';
      await Future.wait([
        projectId != 0
            ? _loadProjectThreadsChunk(projectId, reset: true)
            : _loadUserThreadsChunk(reset: true),
        _loadThreadGroups(gen),
      ]);
      unawaited(refreshRunningThreads());
      if (nav != _threadNavSeq || gen != _serverSeq) return;

      final loadedPrevious = _threadStores[id];
      final canReuse =
          loadedPrevious != null &&
          loadedPrevious.status != ThreadStoreStatus.deleted &&
          (loadedPrevious.detail.valueOrNull != null ||
              loadedPrevious.projectId == projectId);
      final ThreadStore store;
      if (canReuse) {
        loadedPrevious.adoptDetail(detail);
        store = loadedPrevious;
      } else {
        loadedPrevious?.dispose();
        store = _createStore(
          id,
          detail: detail,
          projectId: projectId,
          composerText: loadedPrevious?.composerText ?? '',
          attachments: loadedPrevious?.attachments,
          pathRefs: loadedPrevious?.pathRefs,
          threadReferences: loadedPrevious?.threadReferences,
          gitReferences: loadedPrevious?.gitReferences,
          machineReferences: loadedPrevious?.machineReferences,
          composerMode: loadedPrevious?.composerMode ?? _composerMode,
          selectedModel: loadedPrevious?.selectedModel.isNotEmpty == true
              ? loadedPrevious!.selectedModel
              : detail.thread.model,
          selectedReasoning:
              loadedPrevious?.selectedReasoning.isNotEmpty == true
              ? loadedPrevious!.selectedReasoning
              : detail.thread.reasoningEffort,
          selectedPermission:
              loadedPrevious != null &&
                  loadedPrevious.selectedPermission != 'normal'
              ? loadedPrevious.selectedPermission
              : detail.thread.permissionMode,
          selectedIsolation:
              loadedPrevious != null && loadedPrevious.selectedIsolation != 'host'
              ? loadedPrevious.selectedIsolation
              : detail.thread.isolation,
          selectedProvider: loadedPrevious?.selectedProvider.isNotEmpty == true
              ? loadedPrevious!.selectedProvider
              : detail.thread.providerId,
        );
        _threadStores[id] = store;
      }
      _setActiveStore(store);
      unawaited(ensureModelsFor(detail.thread.providerId));

      // If the backend is already running this thread, reconnect to it.
      await store.resume();
      if (nav != _threadNavSeq || gen != _serverSeq) return;

      final currentDetail = store.detail.valueOrNull;
      if (currentDetail != null &&
          currentDetail.totalMessages > 0 &&
          currentDetail.messages.isEmpty) {
        await store.ensureInitialMessagesLoaded();
        if (nav != _threadNavSeq || gen != _serverSeq) return;
      }

      if (stopwatch != null && store.globalError.isEmpty) {
        stopwatch.stop();
        debugPrint('Thread $id opened in ${stopwatch.elapsedMilliseconds}ms');
      }
      unawaited(refreshLinkedMergeRequest());
    } catch (e) {
      stopwatch?.stop();
      debugLogFailure('threadList.openThread', e, threadId: id);
      if (nav == _threadNavSeq && gen == _serverSeq && !_checkAuthFailure(e)) {
        _threadStores[id]?.markLoadFailed('$e');
        _globalError = '$e';
        notifyListeners();
      }
    } finally {
      // A superseded open must not clear the flag while its replacement
      // is still in flight.
      if (nav == _threadNavSeq) {
        _threadOpening = false;
      }
    }
  }

  @override
  Future<void> saveThreadSettings({ThreadStore? threadStore}) async {
    final store = threadStore ?? _activeStore;
    if (store == null) return;
    final gen = _serverSeq;
    try {
      await store.saveSettings();
      if (gen != _serverSeq) return;
      await refreshThreadsAndGroups();
    } catch (e) {
      if (gen != _serverSeq) return;
      debugLogFailure('threadList.saveThreadSettings', e);
      _globalError = '$e';
      notifyListeners();
    }
  }

  @override
  Future<bool> deleteThread(String id) async {
    final gen = _serverSeq;
    try {
      await api.deleteThread(id);
      if (gen != _serverSeq) return true;
      _saveDraft(id, '');
      _dropRunEventState(id);
      _threads = _threads.where((t) => t.id != id).toList();
      _threadStores[id]?.markDeleted();
      if (_activeStore?.threadId == id) {
        _setActiveStore(null);
      }
      await refreshThreadsAndGroups();
      return true;
    } catch (e) {
      if (gen != _serverSeq) return true;
      debugLogFailure('threadList.deleteThread', e, threadId: id);
      _globalError = '$e';
      notifyListeners();
      return false;
    }
  }

  @override
  Future<bool> deleteThreadWorktree(String id, {bool force = false}) async {
    final gen = _serverSeq;
    try {
      final updated = await api.deleteThreadWorktree(id, force: force);
      if (gen != _serverSeq) return true;
      final index = _threads.indexWhere((t) => t.id == id);
      if (index >= 0) {
        _threads = [..._threads];
        _threads[index] = updated;
      }
      if (_activeThreadId == id) {
        await _activeStore?.reloadDetail();
      }
      _globalError = '';
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      if (gen != _serverSeq) return true;
      debugLogFailure('threadList.deleteThreadWorktree', e, threadId: id);
      final warning = e.data?['warning'];
      if (e.statusCode == 409 && warning is String) {
        final index = _threads.indexWhere((t) => t.id == id);
        if (index >= 0) {
          _threads = [..._threads];
          _threads[index] = _threads[index].copyWith(
            worktreeCleanupWarning: warning,
          );
        }
      }
      _globalError = '$e';
      notifyListeners();
      return false;
    } catch (e) {
      if (gen != _serverSeq) return true;
      debugLogFailure('threadList.deleteThreadWorktree', e, threadId: id);
      _globalError = '$e';
      notifyListeners();
      return false;
    }
  }

  @override
  Future<void> deleteThreadGroup(int id) async {
    final gen = _serverSeq;
    try {
      await api.deleteThreadGroup(id);
      if (gen != _serverSeq) return;
      await refreshThreadsAndGroups();
    } catch (e) {
      if (gen != _serverSeq) return;
      debugLogFailure('threadList.deleteThreadGroup', e);
      _globalError = '$e';
      notifyListeners();
    }
  }

  @override
  Future<void> loadMoreMessages() async {
    final store = _activeStore;
    if (store == null) return;
    final gen = _serverSeq;
    try {
      await store.loadMoreMessages();
    } catch (e) {
      if (gen != _serverSeq) return;
      debugLogFailure('threadList.loadMoreMessages', e);
      _globalError = '$e';
      notifyListeners();
    }
  }

  @override
  Future<void> resumeThread(String id) async {
    ThreadStore? store = _threadStores[id];
    if (store == null) {
      store = _createStore(id);
      _threadStores[id] = store;
    }
    _setActiveStore(store);
    final gen = _serverSeq;
    try {
      await store.resume();
      unawaited(ensureModelsFor(store.selectedProvider));
    } catch (e) {
      if (gen != _serverSeq) return;
      debugLogFailure('threadList.resumeThread', e, threadId: id);
      _globalError = '$e';
      notifyListeners();
    }
  }

  @override
  Future<void> sendMessage({ThreadStore? threadStore}) async {
    final store = threadStore ?? _activeStore;
    if (store == null) return;
    if (store.composerText.trim().isEmpty &&
        store.attachments.isEmpty &&
        store.pathRefs.isEmpty &&
        store.threadReferences.isEmpty &&
        store.gitReferences.isEmpty &&
        store.machineReferences.isEmpty) {
      return;
    }
    await store.sendMessage();
  }

  @override
  Future<void> resendMessage(
    Message message, {
    String? editedPrompt,
    ThreadStore? threadStore,
  }) async {
    final store = threadStore ?? _activeStore;
    if (store == null) return;
    await store.resendMessage(message, editedPrompt: editedPrompt);
  }

  @override
  Future<void> stopThread({ThreadStore? threadStore}) async {
    final store = threadStore ?? _activeStore;
    if (store == null) return;
    if (store.sendPending) {
      await store.abortPendingSend(stopRun: true);
    }
    if (!store.sending) return;
    await store.stop();
  }

  @override
  Future<void> respondToPermissionRequest(String? optionId) async {
    final store = _activeStore;
    if (store == null) return;
    try {
      await store.respondToPermissionRequest(optionId);
    } catch (e) {
      debugLogFailure('threadList.respondToPermissionRequest', e);
      _globalError = '$e';
      notifyListeners();
    }
  }

  @override
  Future<void> respondToAskRequest(Map<String, dynamic>? answers) async {
    final store = _activeStore;
    if (store == null) return;
    try {
      await store.respondToAskRequest(answers);
    } catch (e) {
      debugLogFailure('threadList.respondToAskRequest', e);
      _globalError = '$e';
      notifyListeners();
    }
  }
}
