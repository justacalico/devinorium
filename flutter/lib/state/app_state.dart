import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/material.dart' show AppLifecycleState, Locale;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_client.dart';
import '../api/api_service.dart';
import '../api/client_factory.dart';
import '../api/native_api_client.dart';
import '../api/preloader_client.dart';
import '../servers/multi_server_state.dart';
import '../servers/server_profile.dart';
import '../services/editor_launcher.dart';
import '../services/local_server.dart';
import '../services/multi_window.dart';
import '../issue/github_issue_provider.dart';
import '../issue/gitlab_issue_provider.dart';
import '../generated/l10n/app_localizations.dart';
import '../l10n/global_l10n.dart';
import '../merge_request/github_merge_request_provider.dart';
import '../merge_request/gitlab_merge_request_provider.dart';
import '../merge_request/merge_request_models.dart';
import '../models/composer_mode.dart';
import '../utils/link_opener.dart' as link_opener;
import '../utils/debug_log.dart';
import '../utils/permission_modes.dart';
import '../utils/thread_status.dart';
import '../models/models.dart';
import '../services/notification_service.dart';
import '../services/version_checker.dart';
import '../browser/browser_store.dart';
import '../terminal/terminal_store.dart';
import 'async_value.dart';
import 'streaming_state.dart';
import 'thread_store.dart';

part 'app_state/app_state_base.dart';
part 'app_state/navigation_store.dart';
part 'app_state/core_store.dart';
part 'app_state/auth_store.dart';
part 'app_state/project_store.dart';
part 'app_state/project_group_store.dart';
part 'app_state/thread_list_store.dart';
part 'app_state/composer_store.dart';
part 'app_state/context_store.dart';
part 'app_state/attachment_store.dart';
part 'app_state/path_refs_store.dart';
part 'app_state/thread_refs_store.dart';
part 'app_state/git_refs_store.dart';
part 'app_state/machine_refs_store.dart';
part 'app_state/model_store.dart';
part 'app_state/plan_overlay_store.dart';
part 'app_state/files_panel_store.dart';
part 'app_state/git_panel_store.dart';
part 'app_state/health_check_store.dart';
part 'app_state/run_events_store.dart';
part 'app_state/notifications_store.dart';
part 'app_state/lifecycle_store.dart';
part 'app_state/git_store.dart';
part 'app_state/git_refresh_store.dart';
part 'app_state/dialog_store.dart';
part 'app_state/settings_store.dart';
part 'app_state/tailscale_store.dart';
part 'app_state/machines_store.dart';
part 'app_state/machine_sharing_store.dart';
part 'app_state/mcp_store.dart';
part 'app_state/plugins_store.dart';
part 'app_state/node_store.dart';
part 'app_state/version_store.dart';
part 'app_state/editor_store.dart';

enum AppView { loading, app }

enum AppMode { agents, editor }

enum MainPage { threads, settings }

enum ConnectionStatus { connected, disconnected, checking }

enum DialogKind {
  none,
  totpSetup,
  addProject,
  newProject,
  createProject,
  cloneRepo,
  permissionRequest,
  renameProject,
  renameThread,
  renameProjectGroup,
  newProjectGroup,
  manageProjectGroups,
  mergeRequest,
  issue,
  setup,
}

class AppState extends AppStateBase
    with
        NavigationStore,
        CoreStore,
        AuthStore,
        ProjectStore,
        ProjectGroupStore,
        ThreadListStore,
        ComposerStore,
        ContextStore,
        AttachmentStore,
        PathRefsStore,
        ThreadRefsStore,
        GitRefsStore,
        MachineRefsStore,
        ModelStore,
        PlanOverlayStore,
        FilesPanelStore,
        GitPanelStore,
        HealthCheckStore,
        RunEventsStore,
        NotificationsStore,
        LifecycleStore,
        GitStore,
        GitRefreshStore,
        DialogStore,
        SettingsStore,
        TailscaleStore,
        MachinesStore,
        MachineSharingStore,
        McpStore,
        PluginsStore,
        NodeStore,
        VersionStore,
        EditorStore {
  @override
  final MultiServerState multiServerState;
  @override
  final LocalServerController localServerManager;

  final EditorLauncher editorLauncher;

  /// Open state for the browser panel.
  @override
  late final BrowserPanelStore browserPanelStore = BrowserPanelStore();

  /// Global terminal workspace shared by the agents and editor views.
  @override
  late final TerminalStore terminalStore = TerminalStore(
    api: () => api,
    activeThreadId: () => activeThreadId,
    activeWorkingDir: () => _activeTerminalWorkingDir,
  );

  ApiService? _defaultApi;

  /// The service every store calls: always the active hub. Node-bound
  /// projects keep their node id in the model and the backend routes the
  /// work to the satellite.
  @override
  ApiService get api =>
      multiServerState.activeApi ?? (_defaultApi ??= ApiService());

  /// The list of configured servers, for the UI switcher and settings.
  List<ServerProfile> get serverProfiles => multiServerState.profiles;

  /// The id of the currently active server, or `null`.
  String? get activeServerId => multiServerState.activeServerId;

  AppState({
    MultiServerState? multiServerState,
    ApiService? api,
    VersionChecker? versionChecker,
    LocalServerController? localServerManager,
    EditorLauncher? editorLauncher,
  }) : multiServerState = multiServerState ?? MultiServerState(),
       localServerManager = localServerManager ?? LocalServerManager(),
       editorLauncher = editorLauncher ?? sharedEditorLauncher {
    _versionChecker = versionChecker;
    this.multiServerState.addListener(notifyListeners);
    this.localServerManager.onExit = _onLocalServerExit;
    if (api != null) {
      this.multiServerState.addTestConnection(
        ServerProfile(
          id: 'default',
          label: 'default',
          baseUrl: 'http://localhost',
          token: 'token',
          username: 'user',
          createdAt: DateTime.now().toUtc(),
          isPrimary: true,
        ),
        api,
      );
    }
  }

  AppState.test({
    MultiServerState? multiServerState,
    ApiService? api,
    VersionChecker? versionChecker,
    User? user,
    List<User> users = const [],
    List<Project> projects = const [],
    List<Thread> threads = const [],
    List<ThreadGroup> groups = const [],
    List<ProjectGroup> projectGroups = const [],
    int? selectedProjectGroupId = kUncategorizedProjectGroupId,
    List<ModelInfo> models = const [],
    List<ProviderInfo> providers = const [],
    List<ProviderDriverInfo> providerDrivers = const [],
    Map<String, ProviderVersion> providerVersions = const {},
    List<GitConnection> gitConnections = const [],
    bool loadingGitConnections = false,
    TailscaleInfo? tailscaleInfo,
    String? cloneRoot,
    String? worktreeRoot,
    String? projectRoot,
    bool cloningRepo = false,
    String? cloneRepoResult,
    Map<int, GitRepoInfo> gitRepoInfo = const {},
    MergeRequestLink? linkedMergeRequest,
    int? activeProjectId,
    String? activeThreadId,
    ThreadDetail? activeThreadDetail,
    DialogKind? dialog,
    SetupStatus? setupStatus,
    String? mergeRequestUrl,
    String? issueUrl,
    PermissionRequest? pendingPermissionRequest,
    AskRequest? pendingAskRequest,
    String? globalError,
    Locale? locale,
    int? settingsTopicIndex,
    bool sending = false,
    String? lastRunStatus,
    List<MessagePart> streamingParts = const [],
    bool streamingThinkingActive = false,
    ComposerMode composerMode = ComposerMode.code,
    String? composerText,
    List<({String filename, String mime, Uint8List bytes})> attachments =
        const [],
    List<PathRef> pathRefs = const [],
    List<ThreadReference> threadReferences = const [],
    List<GitReference> gitReferences = const [],
    List<MachineReference> machineReferences = const [],
    List<Machine> machines = const [],
    List<FederationNode> federationNodes = const [],
    String federationSelfName = '',
    bool federationSupported = false,
    List<McpServerConfig> mcpServers = const [],
    List<Skill> skills = const [],
    String? selectedModel,
    String? selectedReasoning,
    String? selectedPermission,
    String? selectedProvider,
    String? startedAt,
    RateLimitWait? rateLimit,
    bool threadLoading = false,
    ThreadContextUsage? threadContextUsage,
    bool authRequired = false,
    ConnectionStatus connectionStatus = ConnectionStatus.connected,
    String? serverVersion,
    LocalServerController? localServerManager,
    NotificationService? notifications,
    MultiWindowStore? multiWindow,
    EditorLauncher? editorLauncher,
  }) : multiServerState = multiServerState ?? MultiServerState(),
       localServerManager = localServerManager ?? LocalServerManager.disabled(),
       editorLauncher = editorLauncher ?? sharedEditorLauncher {
    this.multiServerState.addListener(notifyListeners);
    this.localServerManager.onExit = _onLocalServerExit;
    _versionChecker = versionChecker ?? _NoNetworkVersionChecker();
    if (notifications != null) _notifications = notifications;
    _multiWindow = multiWindow ?? MultiWindowPreference.disabled();
    if (api != null) {
      this.multiServerState.addTestConnection(
        ServerProfile(
          id: 'test',
          label: 'test',
          baseUrl: 'http://test',
          token: 'token',
          username: user?.username ?? 'test',
          createdAt: DateTime.now().toUtc(),
          isPrimary: true,
        ),
        api,
      );
    }

    _setupStatus = setupStatus;
    _authRequired = authRequired;
    _locale = locale ?? const Locale('en');
    _language = locale?.toLanguageTag() ?? 'system';
    _settingsTopicIndex = settingsTopicIndex ?? 0;
    _gitConnections = List<GitConnection>.from(gitConnections);
    _loadingGitConnections = loadingGitConnections;
    _tailscaleInfo = tailscaleInfo;
    _machines = List.of(machines);
    _federationNodes = List.of(federationNodes);
    _federationSelfName = federationSelfName;
    _federationSupported = federationSupported;
    _mcpServers = List.of(mcpServers);
    _skills = List.of(skills);
    _cloneRoot = cloneRoot;
    _worktreeRoot = worktreeRoot;
    _projectRoot = projectRoot;
    _cloningRepo = cloningRepo;
    _cloneRepoResult = cloneRepoResult;
    for (final entry in gitRepoInfo.entries) {
      _gitRepoInfo['${entry.key}'] = entry.value;
    }
    _linkedMergeRequest = linkedMergeRequest;
    _user = user;
    _favoriteModelKeys.addAll(user?.favoriteModels ?? const []);
    _users = users;
    _projects = projects;
    _projectsOffset = projects.length;
    _projectsHasMore = false;
    _threads = threads;
    _userThreadsOffset = threads.length;
    _userThreadsHasMore = false;
    if (activeProjectId != null) {
      final projectThreadCount = threads
          .where((t) => t.projectId == activeProjectId)
          .length;
      _projectThreadOffsets[activeProjectId] = projectThreadCount;
      _projectThreadsHasMore[activeProjectId] =
          projectThreadCount == 0 ||
          projectThreadCount >= ThreadListStore._threadChunkSize;
    }
    _groups = groups;
    _projectGroups = projectGroups;
    _selectedProjectGroupId = selectedProjectGroupId;
    _models = models;
    _providers = providers;
    _providerDrivers = providerDrivers;
    _providerVersions.addAll(providerVersions);
    _activeProjectId = activeProjectId;
    _dialog = dialog ?? DialogKind.none;
    _mergeRequestUrl = mergeRequestUrl;
    _issueUrl = issueUrl;
    _globalError = globalError ?? '';
    _composerMode = composerMode;
    _connectionStatus = connectionStatus;
    _serverVersion = serverVersion;

    final threadId = activeThreadId ?? activeThreadDetail?.thread.id;
    if (threadId != null) {
      final detail = activeThreadDetail;
      final projectId = activeProjectId ?? detail?.thread.projectId ?? 0;
      final streaming = StreamingSnapshot(
        phase: sending || streamingParts.isNotEmpty || streamingThinkingActive
            ? StreamPhase.running
            : StreamPhase.idle,
        parts: streamingParts,
        thinkingActive: streamingThinkingActive,
        pendingPermission: pendingPermissionRequest,
        pendingAsk: pendingAskRequest,
        startedAt: startedAt,
        rateLimit: rateLimit,
      );
      final store = ThreadStore(
        api: this.api,
        threadId: threadId,
        projectId: projectId,
        detail: detail != null ? AsyncValue.ready(detail) : null,
        status: threadLoading ? ThreadStoreStatus.loading : null,
        streaming: streaming,
        composerText: composerText ?? '',
        attachments: attachments,
        pathRefs: pathRefs,
        threadReferences: threadReferences,
        gitReferences: gitReferences,
        machineReferences: machineReferences,
        composerMode: composerMode,
        selectedModel: selectedModel ?? '',
        selectedReasoning:
            selectedReasoning ?? detail?.thread.reasoningEffort ?? '',
        selectedPermission: selectedPermission ?? 'normal',
        selectedProvider: selectedProvider ?? detail?.thread.providerId ?? '',
        lastRunStatus: lastRunStatus,
        contextUsage: threadContextUsage,
      );
      store.onAuthFailure = () => unawaited(_routeToLogin());
      _threadStores[threadId] = store;
      _setActiveStore(store);
    } else {
      _activeThreadId = activeThreadId;
      _composerText = composerText ?? '';
      _attachments = List.of(attachments);
      _pathRefs = List.of(pathRefs);
      _threadReferences = List.of(threadReferences);
      _gitReferences = List.of(gitReferences);
      _machineReferences = List.of(machineReferences);
      _selectedModel = selectedModel ?? '';
      _selectedReasoning = selectedReasoning ?? '';
      _selectedPermission = selectedPermission ?? 'normal';
      _selectedProvider = selectedProvider ?? user?.providerId ?? '';
    }
    _skillsThreadId = _activeThreadId;
  }

  /// Orderly shutdown for the desktop quit path: disposes stores, flushes
  /// composer drafts, and stops the bundled server so the child cannot
  /// outlive the app. Best-effort: a stuck or failing store must not keep
  /// the window open, so every step is bounded or swallowed. Concurrent
  /// callers share one pass so dispose() can never run twice.
  Future<void> shutdown({
    Duration serverStopTimeout = const Duration(seconds: 3),
  }) {
    return _shutdownInFlight ??= _shutdown(serverStopTimeout);
  }

  Future<void>? _shutdownInFlight;

  Future<void> _shutdown(Duration serverStopTimeout) async {
    try {
      dispose();
    } catch (_) {}
    try {
      await _persistComposerDrafts();
    } catch (_) {}
    try {
      await localServerManager.stop().timeout(serverStopTimeout);
    } catch (_) {}
  }

  @override
  void dispose() {
    _versionChecker?.close();
    markDisposed();
    _flushComposerDrafts();
    stopHealthChecks();
    _stopRunEvents();
    _resumeDebounceTimer?.cancel();
    _wantsResume = false;
    _isResuming = false;
    _resumeThreadFuture = null;
    _gitRefreshTimer?.cancel();
    for (final store in _threadStores.values) {
      store.dispose();
    }
    _threadStores.clear();
    _activeStore = null;
    terminalStore.dispose();
    browserPanelStore.dispose();
    multiServerState.removeListener(notifyListeners);
    localServerManager.dispose();
    super.dispose();
  }

  @override
  void _setActiveStore(ThreadStore? store) {
    if (_activeStore == store) return;
    if (_heldReviewThreadId != store?.threadId) {
      _heldReviewThreadId = null;
    }
    final old = _activeStore;
    final oldVisible = old != null && _visibleThreadIds.contains(old.threadId);
    if (!oldVisible) {
      unawaited(old?.abortPendingSend());
      old?.cancelStream();
      old?.clearStreamingState();
    }
    _activeStore = store;
    _activeThreadId = store?.threadId;
    // In editor mode the files view follows the active thread: opening one
    // swaps the sidebar to it, losing the thread swaps back to the list.
    if (_appMode == AppMode.editor) {
      _filesPanelOpen = store != null;
      _gitPanelOpen = false;
      _reviewPanelOpen = false;
    }
    if (store != null) _configureStore(store);
    if (store != null) {
      // Text typed while the thread was still loading went to the global
      // scratch field; hand it to the activated store so it is not lost.
      // Scratch recorded for a different thread already persisted under its
      // own key, so only an unscoped or same-thread scratch transfers here.
      if (_composerText.isNotEmpty &&
          (_composerTextThreadId == null ||
              _composerTextThreadId == store.threadId)) {
        store.composerText = _composerText;
      }
      _composerText = '';
      _composerTextThreadId = null;
      // Reconcile the persisted draft with the store's text so a draft typed
      // during the load window is not overwritten by an older snapshot.
      if (store.composerText.isNotEmpty ||
          _composerDrafts.containsKey(_draftKey(store.threadId))) {
        _saveDraft(store.threadId, store.composerText);
      }
    }
    _syncFromActiveStore();
    _clearLinkedMergeRequest();
    notifyListeners();
  }

  @override
  void _onThreadStoreChanged(ThreadStore changed) {
    _syncPlanOverlayAutoOpen(changed);
    if (identical(changed, _activeStore)) {
      _syncFromActiveStore();
    }
    notifyListeners();
  }

  @override
  void _syncFromActiveStore() {
    final store = _activeStore;
    if (store == null) return;
    final previousThreadError = _lastThreadError;
    var error = '';
    if (store.globalError.isNotEmpty) {
      error = store.globalError;
    } else if (store.streaming.error != null &&
        store.streaming.error!.isNotEmpty) {
      error = store.streaming.error!;
    }
    if (error.isNotEmpty) {
      _globalError = error;
      _lastThreadError = error;
    } else {
      _lastThreadError = '';
      if (_globalError == previousThreadError) {
        _globalError = '';
      }
    }
    if (store.pendingPermissionRequest != null) {
      _dialog = DialogKind.permissionRequest;
    } else if (_dialog == DialogKind.permissionRequest) {
      _dialog = DialogKind.none;
    }

    _syncPlanOverlayAutoOpen(store);
  }

  void _configureStore(ThreadStore store) {
    final id = store.threadId;
    store.onStateChanged = () => _onThreadStoreChanged(store);
    // Resolve the draft key now so a late restore fired while a server
    // switch is in flight cannot land under the new server's namespace.
    final draftKey = _draftKey(id);
    store.onComposerTextChanged = (text) => _saveDraftKey(draftKey, text);
    store.onRunFinished = (failed) {
      final title = _threadTitle(id) ?? appL10n.threadTitleFallback;
      // The lifecycle stream already covers completion notifications for
      // every thread; this callback is the fallback for servers too old to
      // have it. Suppressed when the user is looking at this very thread.
      if (!_runEventsConnected &&
          !(id == _activeThreadId && _appInForeground)) {
        _notifications.notifyRunEvent(
          threadId: id,
          title: title,
          kind: failed ? 'failed' : 'completed',
        );
      }
      final projectId = store.projectId;
      if (projectId > 0) {
        // Refresh branches and worktrees too, not just the repo status: a
        // run may have auto-created a worktree/branch that the toolbar
        // needs to display.
        unawaited(loadGitBranchData(projectId));
      }
      unawaited(loadProjects());
    };
    store.onThreadUpdated = (updated) {
      final index = _threads.indexWhere((t) => t.id == updated.id);
      final previous = index >= 0 ? _threads[index] : null;
      final next = [..._threads];
      if (index >= 0) {
        next[index] = updated;
      }
      next.sort(_compareThreadsForSidebar);
      _threads = next;
      if (updated.id == _activeThreadId &&
          previous?.linkedMr != updated.linkedMr) {
        unawaited(refreshLinkedMergeRequest());
      }
    };
    store.onThreadsListRefresh = () => unawaited(refreshThreadsAndGroups());
    store.onAgentEditedFiles = (paths) {
      // In editor mode each file the agent edits gets surfaced: open a tab
      // when none exists for the path, focus the tab when it does.
      if (_appMode != AppMode.editor) return;
      for (final raw in paths) {
        try {
          unawaited(openAgentEditedFile(_agentEditedEditorPath(store, raw)));
        } catch (_) {}
      }
    };
  }

  @override
  ThreadStore _createStore(
    String id, {
    int? projectId,
    ThreadDetail? detail,
    ThreadStoreStatus? status,
    StreamingSnapshot? streaming,
    String? composerText,
    List<({String filename, String mime, Uint8List bytes})>? attachments,
    List<PathRef>? pathRefs,
    List<ThreadReference>? threadReferences,
    List<GitReference>? gitReferences,
    List<MachineReference>? machineReferences,
    ComposerMode? composerMode,
    String? selectedModel,
    String? selectedReasoning,
    String? selectedPermission,
    String? selectedProvider,
    String? selectedIsolation,
  }) {
    final store = ThreadStore(
      api: api,
      threadId: id,
      projectId: projectId ?? _activeProjectId ?? 0,
      detail: detail != null ? AsyncValue.ready(detail) : null,
      status: status,
      streaming: streaming,
      // An empty or missing in-memory draft falls back to the persisted one
      // so text left unsent before a restart comes back on first open.
      composerText: composerText == null || composerText.isEmpty
          ? _draftFor(id)
          : composerText,
      attachments: attachments,
      pathRefs: pathRefs,
      threadReferences: threadReferences,
      gitReferences: gitReferences,
      machineReferences: machineReferences,
      composerMode: composerMode,
      selectedModel: selectedModel,
      selectedReasoning: selectedReasoning,
      selectedPermission: selectedPermission,
      selectedProvider: selectedProvider,
      selectedIsolation: selectedIsolation,
    );
    store.onAuthFailure = () => unawaited(_routeToLogin());
    _configureStore(store);
    return store;
  }
}
