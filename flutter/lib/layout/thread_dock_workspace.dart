import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../models/thread_drag.dart';
import '../models/window_drag.dart';
import '../services/window_drag_hub.dart';
import '../state/app_state.dart';
import '../state/thread_store.dart';
import '../views/thread_page.dart';
import 'thread_dock_layout.dart';
import 'thread_dock_store.dart';
import 'thread_dock_view.dart';

class ThreadDockWorkspace extends StatefulWidget {
  const ThreadDockWorkspace({super.key});

  @override
  State<ThreadDockWorkspace> createState() => _ThreadDockWorkspaceState();
}

class _ThreadDockWorkspaceState extends State<ThreadDockWorkspace> {
  AppState? _appState;
  ThreadDockStore? _dockStore;
  String? _draggingThreadId;
  final _emptyThreadPageKey = GlobalKey();
  final _threadPageKeys = <String, GlobalKey>{};
  var _syncQueued = false;
  var _visibleThreadIds = <String>{};

  @override
  void initState() {
    super.initState();
    WindowDragHub.instance.addListener(_onRemoteDrag);
  }

  void _onRemoteDrag() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final appState = context.read<AppState>();
    final dockStore = context.read<ThreadDockStore?>();
    if (!identical(appState, _appState)) {
      _appState?.removeListener(_queueSync);
      _appState = appState;
      appState.addListener(_queueSync);
    }
    if (!identical(dockStore, _dockStore)) {
      _dockStore?.removeListener(_queueSync);
      _dockStore = dockStore;
      dockStore?.addListener(_queueSync);
    }
    _queueSync();
  }

  @override
  void dispose() {
    WindowDragHub.instance.removeListener(_onRemoteDrag);
    _appState?.removeListener(_queueSync);
    _dockStore?.removeListener(_queueSync);
    super.dispose();
  }

  void _queueSync() {
    if (!mounted || _syncQueued) return;
    _syncQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncQueued = false;
      if (mounted) _sync();
    });
  }

  void _sync() {
    final appState = _appState;
    final dockStore = _dockStore;
    if (appState == null || dockStore == null) return;
    if (appState.authRequired) return;
    final serverId = appState.multiServerState.activeServerId;
    if (dockStore.namespace != serverId) {
      unawaited(dockStore.setNamespace(serverId));
      return;
    }
    if (!dockStore.loaded) return;

    var layout = dockStore.layout;
    for (final threadId in layout.threadIds) {
      if (appState.threadStoreFor(threadId)?.status ==
          ThreadStoreStatus.deleted) {
        layout = layout.close(threadId);
      }
    }
    if (!identical(layout, dockStore.layout)) {
      dockStore.update(layout);
    }

    final visible = layout.threadIds.toSet();
    final removed = _visibleThreadIds.difference(visible);
    appState.setVisibleThreadIds(visible);
    for (final threadId in removed) {
      if (threadId == appState.activeThreadId) continue;
      final store = appState.threadStoreFor(threadId);
      if (store == null) continue;
      unawaited(store.abortPendingSend());
      store.cancelStream();
      store.clearStreamingState();
      store.markSuspended();
    }
    _visibleThreadIds = visible;

    final activeThreadId = appState.activeThreadId;
    if (activeThreadId != null) {
      final leaf = layout.leafForThread(activeThreadId);
      if (leaf == null) {
        dockStore.open(activeThreadId);
      } else if (leaf.currentThreadId != activeThreadId ||
          layout.focusedLeafId != leaf.id) {
        dockStore.activate(activeThreadId);
      }
      return;
    }

    final restore = layout.focusedLeaf?.currentThreadId;
    if (restore != null && !appState.creatingThread) {
      unawaited(appState.openThread(restore));
    }
  }

  void _activateThread(String threadId) {
    final appState = _appState;
    final dockStore = _dockStore;
    if (appState == null || dockStore == null) return;
    dockStore.activate(threadId);
    if (appState.activeThreadId != threadId) {
      unawaited(appState.openThread(threadId));
    }
  }

  void _closeThread(String threadId) {
    final appState = _appState;
    final dockStore = _dockStore;
    if (appState == null || dockStore == null) return;
    final replacement = dockStore.layout.replacementFor(threadId);
    dockStore.close(threadId);
    if (appState.activeThreadId != threadId) return;
    if (replacement == null) {
      appState.clearActiveThread();
    } else {
      unawaited(appState.openThread(replacement));
    }
  }

  void _dropThread(Thread thread, String leafId, ThreadDockEdge edge) {
    final appState = _appState;
    final dockStore = _dockStore;
    if (appState == null || dockStore == null) return;
    dockStore.move(thread.id, leafId, edge);
    dockStore.setDraggedThread(null);
    _dragChanged(null);
    unawaited(appState.openThread(thread.id));
  }

  Key _threadPageKey(String threadId) => _threadPageKeys.putIfAbsent(
    threadId,
    () => GlobalKey(debugLabel: 'thread-page-$threadId'),
  );

  void _dragChanged(String? threadId) {
    if (!mounted || _draggingThreadId == threadId) return;
    setState(() => _draggingThreadId = threadId);
  }

  @override
  Widget build(BuildContext context) {
    final dockStore = context.watch<ThreadDockStore?>();
    if (dockStore == null) return const ThreadPage();
    final appState = context.read<AppState>();
    final Widget content;
    if (!dockStore.loaded ||
        dockStore.namespace != appState.multiServerState.activeServerId ||
        dockStore.layout.isEmpty) {
      final activeThreadId = appState.activeThreadId;
      content = ThreadPage(
        key: activeThreadId == null
            ? _emptyThreadPageKey
            : _threadPageKey(activeThreadId),
      );
    } else {
      final remote = WindowDragHub.instance.payload;
      final remoteSource =
          remote != null && remote.kind == WindowDragKind.thread
          ? remote.source
          : null;
      content = ThreadDockView(
        layout: dockStore.layout,
        draggingSource: _draggingThreadId != null
            ? ThreadDragSource.pane
            : dockStore.draggedThreadId != null
            ? ThreadDragSource.sidebar
            : remoteSource,
        onChanged: dockStore.update,
        onActivate: _activateThread,
        onClose: _closeThread,
        onDrop: _dropThread,
        onDragChanged: _dragChanged,
        threadPageKey: _threadPageKey,
      );
    }
    return content;
  }
}
