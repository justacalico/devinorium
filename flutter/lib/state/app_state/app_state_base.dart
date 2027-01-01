part of 'package:devinorium_frontend/state/app_state.dart';

// ignore_for_file: unused_element
// ignore_for_file: unused_element_parameter

abstract class AppStateBase extends ChangeNotifier {
  /// Set by dispose(); late async callbacks (health checks, local-server
  /// recovery) check it before touching listeners.
  bool _disposed = false;

  bool get _isDisposed => _disposed;

  /// Marks the state object dead; called at the top of dispose().
  void markDisposed() => _disposed = true;

  /// Every async store method notifies after awaits; once disposed none of
  /// them may reach listeners again.
  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  MultiServerState get multiServerState;
  LocalServerController get localServerManager;
  ApiService get api;
  AppView get _view;
  set _view(AppView value);
  AppMode get _appMode;
  set _appMode(AppMode value);
  MainPage get _page;
  set _page(MainPage value);
  User? get _user;
  set _user(User? value);
  bool get _authRequired;
  set _authRequired(bool value);
  List<Project> get _projects;
  set _projects(List<Project> value);
  List<Thread> get _threads;
  set _threads(List<Thread> value);
  Set<String> get _runningThreadIds;
  Map<String, String> get _threadRunStatuses;
  Map<String, String> get _threadRunAttention;
  bool get _runEventsConnected;
  int get _projectsOffset;
  set _projectsOffset(int value);
  bool get _projectsHasMore;
  set _projectsHasMore(bool value);
  bool get _loadingMoreProjects;
  set _loadingMoreProjects(bool value);
  Future<void>? get _allProjectsLoad;
  set _allProjectsLoad(Future<void>? value);
  int get _userThreadsOffset;
  set _userThreadsOffset(int value);
  bool get _userThreadsHasMore;
  set _userThreadsHasMore(bool value);
  bool get _loadingMoreUserThreads;
  set _loadingMoreUserThreads(bool value);
  Map<int, int> get _projectThreadOffsets;
  Map<int, bool> get _projectThreadsHasMore;
  Map<int, bool> get _loadingMoreProjectThreads;
  FileTreeNode get _filesTreeRoot;
  set _filesTreeRoot(FileTreeNode value);
  String? get _filesScopeKey;
  set _filesScopeKey(String? value);
  String? get _filesScopeThreadId;
  set _filesScopeThreadId(String? value);
  int? get _filesScopeProjectId;
  set _filesScopeProjectId(int? value);
  int get _projectsListSeq;
  set _projectsListSeq(int value);
  bool get _userThreadsResetPending;
  set _userThreadsResetPending(bool value);
  Set<int> get _projectThreadsResetPending;
  List<ThreadGroup> get _groups;
  set _groups(List<ThreadGroup> value);
  List<ProjectGroup> get _projectGroups;
  set _projectGroups(List<ProjectGroup> value);
  int? get _selectedProjectGroupId;
  set _selectedProjectGroupId(int? value);
  int? get _groupAssignProjectId;
  set _groupAssignProjectId(int? value);
  int? get _renameProjectGroupId;
  set _renameProjectGroupId(int? value);
  bool get _projectGroupsUnsupported;
  set _projectGroupsUnsupported(bool value);
  bool get _newGroupFromManage;
  set _newGroupFromManage(bool value);
  Thread? _threadById(String id);
  List<ModelInfo> get _models;
  set _models(List<ModelInfo> value);
  Set<String> get _favoriteModelKeys;
  set _favoriteModelsWrite(Future<void> value);
  Map<String, List<ModelInfo>> get _modelsByProvider;
  Map<String, DateTime> get _modelsFetchedAt;
  Map<String, Future<List<ModelInfo>>> get _modelsInflight;
  Map<String, List<ProviderInfo>> get _providersByMachine;
  List<ProviderInfo> get _providers;
  set _providers(List<ProviderInfo> value);
  List<ProviderDriverInfo> get _providerDrivers;
  set _providerDrivers(List<ProviderDriverInfo> value);
  Map<String, ProviderVersion> get _providerVersions;
  int? get _activeProjectId;
  set _activeProjectId(int? value);
  String? get _activeThreadId;
  set _activeThreadId(String? value);
  List<User> get _users;
  set _users(List<User> value);
  bool get _userMenuOpen;
  set _userMenuOpen(bool value);
  bool get _sidebarOpen;
  set _sidebarOpen(bool value);
  bool get _filesPanelOpen;
  set _filesPanelOpen(bool value);
  bool get _gitPanelOpen;
  set _gitPanelOpen(bool value);
  bool get _reviewPanelOpen;
  set _reviewPanelOpen(bool value);
  GitChanges? get _gitPanelChanges;
  set _gitPanelChanges(GitChanges? value);
  GitRepoInfo? get _gitPanelRepoInfo;
  set _gitPanelRepoInfo(GitRepoInfo? value);
  bool get _gitPanelLoading;
  set _gitPanelLoading(bool value);
  bool get _gitActionBusy;
  set _gitActionBusy(bool value);
  bool get _gitPanelUnsupported;
  set _gitPanelUnsupported(bool value);
  String get _gitPanelError;
  set _gitPanelError(String value);
  String? get _gitPanelScopeKey;
  set _gitPanelScopeKey(String? value);
  String? get _gitPanelThreadId;
  set _gitPanelThreadId(String? value);
  int? get _gitPanelProjectId;
  set _gitPanelProjectId(int? value);
  int get _gitPanelSeq;
  set _gitPanelSeq(int value);
  Map<String, _GitPanelSnapshot> get _gitPanelSnapshots;
  // Bumped by `_resetServerState`; async loads capture it at entry and
  // compare after each await so a stale response cannot write old-server
  // data into the reset state.
  int get _serverSeq;
  set _serverSeq(int value);
  Map<String, FileDiff?> get _gitDiffs;
  Set<String> get _gitDiffsLoading;
  Set<String> get _gitDiffsExpanded;
  int get _gitDiffsSeq;
  set _gitDiffsSeq(int value);
  List<GitCommit> get _gitHistory;
  set _gitHistory(List<GitCommit> value);
  int get _gitHistoryOffset;
  set _gitHistoryOffset(int value);
  bool get _gitHistoryOpen;
  set _gitHistoryOpen(bool value);
  bool get _gitHistoryLoading;
  set _gitHistoryLoading(bool value);
  bool get _gitHistoryHasMore;
  set _gitHistoryHasMore(bool value);
  bool get _gitHistoryLoaded;
  set _gitHistoryLoaded(bool value);
  int get _gitHistorySeq;
  set _gitHistorySeq(int value);
  String get _gitHistoryError;
  set _gitHistoryError(String value);
  GitRemoteInfo? get _gitPanelRemote;
  set _gitPanelRemote(GitRemoteInfo? value);
  bool get _gitRemoteLoaded;
  set _gitRemoteLoaded(bool value);
  bool get _gitRemoteLoading;
  set _gitRemoteLoading(bool value);
  String get _gitRemoteError;
  set _gitRemoteError(String value);
  int get _gitRemoteSeq;
  set _gitRemoteSeq(int value);
  List<MergeRequestLink> get _gitMergeRequests;
  set _gitMergeRequests(List<MergeRequestLink> value);
  bool get _gitMrsLoading;
  set _gitMrsLoading(bool value);
  String get _gitMrsError;
  set _gitMrsError(String value);
  List<GitIssueSummary> get _gitIssues;
  set _gitIssues(List<GitIssueSummary> value);
  bool get _gitIssuesLoading;
  set _gitIssuesLoading(bool value);
  String get _gitIssuesError;
  set _gitIssuesError(String value);
  String get _filesError;
  set _filesError(String value);
  DialogKind get _dialog;
  set _dialog(DialogKind value);
  String? get _mergeRequestUrl;
  set _mergeRequestUrl(String? value);
  Map<String, MergeRequestDetail> get _mergeRequestDetailCache;
  String? get _issueUrl;
  set _issueUrl(String? value);
  String get _totpSecret;
  set _totpSecret(String value);
  bool get _threadOpening;
  set _threadOpening(bool value);
  String get _composerText;
  set _composerText(String value);
  String? get _composerTextThreadId;
  set _composerTextThreadId(String? value);
  List<({String filename, String mime, Uint8List bytes})> get _attachments;
  set _attachments(
    List<({String filename, String mime, Uint8List bytes})> value,
  );
  List<PathRef> get _pathRefs;
  set _pathRefs(List<PathRef> value);
  List<ThreadReference> get _threadReferences;
  set _threadReferences(List<ThreadReference> value);
  List<GitReference> get _gitReferences;
  set _gitReferences(List<GitReference> value);
  List<MachineReference> get _machineReferences;
  set _machineReferences(List<MachineReference> value);
  List<Machine> get _machines;
  set _machines(List<Machine> value);
  int get _machinesSeq;
  set _machinesSeq(int value);
  List<McpServerConfig> get _mcpServers;
  set _mcpServers(List<McpServerConfig> value);
  int get _mcpSeq;
  set _mcpSeq(int value);
  List<Skill> get _skills;
  set _skills(List<Skill> value);
  String? get _skillsThreadId;
  set _skillsThreadId(String? value);
  int get _skillsSeq;
  set _skillsSeq(int value);
  List<PluginInfo> get _plugins;
  set _plugins(List<PluginInfo> value);
  int get _pluginsSeq;
  set _pluginsSeq(int value);
  bool? get _computerUseEnabled;
  set _computerUseEnabled(bool? value);
  bool get _computerUseBusy;
  set _computerUseBusy(bool value);
  MachineSharingStatus? get _machineSharing;
  set _machineSharing(MachineSharingStatus? value);
  MachineSharingStartupStatus get _machineSharingStartup;
  set _machineSharingStartup(MachineSharingStartupStatus value);
  bool get _machineSharingBusy;
  set _machineSharingBusy(bool value);
  List<FederationNode> get _federationNodes;
  set _federationNodes(List<FederationNode> value);
  String get _federationSelfName;
  set _federationSelfName(String value);
  bool get _federationSupported;
  set _federationSupported(bool value);
  int get _federationSeq;
  set _federationSeq(int value);
  String get _selectedModel;
  set _selectedModel(String value);
  String get _selectedReasoning;
  set _selectedReasoning(String value);
  String get _selectedPermission;
  set _selectedPermission(String value);
  String get _selectedProvider;
  set _selectedProvider(String value);
  String get _modelsProvider;
  set _modelsProvider(String value);
  String get _modelsNode;
  set _modelsNode(String value);
  int get _modelsRequestSeq;
  set _modelsRequestSeq(int value);
  ComposerMode get _composerMode;
  set _composerMode(ComposerMode value);
  Map<String, ThreadStore> get _threadStores;
  Set<String> get _visibleThreadIds;
  ThreadStore? get _activeStore;
  set _activeStore(ThreadStore? value);
  String get _globalError;
  set _globalError(String value);
  Map<String, String> get _globalErrors;
  // Errors a periodic or background task owns; its clear must not erase
  // failures other subsystems reported.
  void _setKeyedError(String key, String message);
  void _clearKeyedError(String key);
  String get _lastThreadError;
  set _lastThreadError(String value);
  Locale get _locale;
  set _locale(Locale value);
  String get _language;
  set _language(String value);
  int get _settingsTopicIndex;
  set _settingsTopicIndex(int value);
  NotificationService get _notifications;
  set _notifications(NotificationService value);
  MultiWindowStore get _multiWindow;
  set _multiWindow(MultiWindowStore value);
  bool get _multiWindowEnabled;
  set _multiWindowEnabled(bool value);
  bool get _pushEnabled;
  set _pushEnabled(bool value);
  Set<String> get _notifiedRunKeys;
  Map<String, Set<String>> get _runAttentionNotified;
  void _maybeNotifyRunEvent(Map<String, dynamic> j);
  Map<String, GitRepoInfo> get _gitRepoInfo;
  Map<String, List<GitBranch>> get _gitBranches;
  Map<String, List<GitWorktree>> get _gitWorktrees;
  MergeRequestLink? get _linkedMergeRequest;
  set _linkedMergeRequest(MergeRequestLink? value);
  bool get _loadingLinkedMergeRequest;
  set _loadingLinkedMergeRequest(bool value);
  int? get _linkedMrProjectId;
  set _linkedMrProjectId(int? value);
  String? get _linkedMrBranch;
  set _linkedMrBranch(String? value);
  int? get _linkedMrIid;
  set _linkedMrIid(int? value);
  int? get _renameProjectId;
  set _renameProjectId(int? value);
  String? get _renameThreadId;
  set _renameThreadId(String? value);
  String get _renameInitialName;
  set _renameInitialName(String value);
  List<GitConnection> get _gitConnections;
  set _gitConnections(List<GitConnection> value);
  void _bumpGitConnections();
  bool get _loadingGitConnections;
  set _loadingGitConnections(bool value);
  String? get _cloneRoot;
  set _cloneRoot(String? value);
  String? get _worktreeRoot;
  set _worktreeRoot(String? value);
  String? get _projectRoot;
  set _projectRoot(String? value);
  TailscaleInfo? get _tailscaleInfo;
  set _tailscaleInfo(TailscaleInfo? value);
  bool get _tailscaleBusy;
  set _tailscaleBusy(bool value);
  int get _tailscaleSeq;
  set _tailscaleSeq(int value);
  bool get _loadingCloneRoot;
  set _loadingCloneRoot(bool value);
  bool get _loadingWorktreeRoot;
  set _loadingWorktreeRoot(bool value);
  bool get _loadingProjectRoot;
  set _loadingProjectRoot(bool value);
  bool get _cloningRepo;
  set _cloningRepo(bool value);
  String? get _cloneRepoResult;
  set _cloneRepoResult(String? value);
  int get _cloneRepoSeq;
  set _cloneRepoSeq(int value);
  ConnectionStatus get _connectionStatus;
  set _connectionStatus(ConnectionStatus value);
  String? get _serverVersion;
  set _serverVersion(String? value);
  Timer? get _healthTimer;
  set _healthTimer(Timer? value);
  Timer? get _reconnectTimer;
  set _reconnectTimer(Timer? value);
  Timer? get _resumeDebounceTimer;
  set _resumeDebounceTimer(Timer? value);
  Future<void>? get _resumeThreadFuture;
  set _resumeThreadFuture(Future<void>? value);
  Future<void>? get _ongoingCheck;
  set _ongoingCheck(Future<void>? value);
  String? get _ongoingCheckTarget;
  set _ongoingCheckTarget(String? value);
  Future<void>? get _deferredUserLoad;
  set _deferredUserLoad(Future<void>? value);
  bool get _wantsResume;
  set _wantsResume(bool value);
  bool get _isResuming;
  set _isResuming(bool value);
  Timer? get _gitRefreshTimer;
  set _gitRefreshTimer(Timer? value);
  bool get _refreshingGit;
  set _refreshingGit(bool value);
  AppView get view;
  AppMode get appMode;
  MainPage get page;
  User? get user;
  List<Project> get projects;
  List<Thread> get threads;
  Set<String> get runningThreadIds;
  String? threadRunStatus(String threadId);
  String? threadRunAttention(String threadId);
  List<ThreadGroup> get groups;
  List<ProjectGroup> get projectGroups;
  int? get selectedProjectGroupId;
  int? get groupAssignProjectId;
  int? get renameProjectGroupId;
  bool get projectGroupsUnsupported;
  List<ModelInfo> get models;
  List<ProviderInfo> get providers;
  List<ProviderDriverInfo> get providerDrivers;
  ProviderVersion? providerVersionFor(String providerId);
  int? get activeProjectId;
  String? get activeThreadId;
  ThreadDetail? get activeThreadDetail;
  bool get activeThreadLoading;
  bool get hasActiveThreadStore;
  List<User> get users;
  bool get isOwner;
  bool get userMenuOpen;
  bool get sidebarOpen;
  bool get filesPanelOpen;
  bool get gitPanelOpen;
  bool get reviewPanelOpen;
  GitChanges? get gitPanelChanges;
  GitRepoInfo? get gitPanelRepoInfo;
  bool get gitPanelLoading;
  bool get gitActionBusy;
  bool get gitPanelUnsupported;
  String get gitPanelError;
  String? get gitPanelScopeKey;
  String? get gitApiThreadId;
  int? get gitPanelProjectId;
  int get gitDiffsSeq;
  FileDiff? gitDiffFor(String key);
  bool gitDiffExpanded(String key);
  bool gitDiffLoading(String key);
  List<GitCommit> get gitHistory;
  void invalidateGitHistory();
  void invalidateGitRemote();
  bool get gitHistoryOpen;
  bool get gitHistoryLoading;
  bool get gitHistoryHasMore;
  String get gitHistoryError;
  GitRemoteInfo? get gitPanelRemote;
  bool get gitRemoteLoading;
  String get gitRemoteError;
  List<MergeRequestLink> get gitMergeRequests;
  bool get gitMrsLoading;
  String get gitMrsError;
  List<GitIssueSummary> get gitIssues;
  bool get gitIssuesLoading;
  String get gitIssuesError;
  bool get planOverlayVisible;
  bool get planOverlayExpanded;
  bool get planOverlayDismissed;
  bool planOverlayVisibleFor(String threadId);
  bool planOverlayExpandedFor(String threadId);
  bool planOverlayDismissedFor(String threadId);
  Plan? get activePlan;
  List<DirEntry> get filesEntries;
  FileTreeNode get filesTreeRoot;
  String? get filesScopeKey;
  String? get activeFilesScopeKey;
  String? get filesApiThreadId;
  int? get filesApiProjectId;
  String filesScopedPath(String path);
  List<FileTreeRow> get filesTreeRows;
  String get filesError;
  bool get authRequired;
  DialogKind get dialog;
  String? get mergeRequestUrl;
  MergeRequestDetail? mergeRequestDetailFor(String url);
  void cacheMergeRequestDetail(MergeRequestDetail detail);
  String? get issueUrl;
  MergeRequestLink? get linkedMergeRequest;
  bool get loadingLinkedMergeRequest;
  String get totpSecret;
  String get composerText;
  bool get sending;
  bool get sendPending;
  ThreadContextUsage? get threadContextUsage;
  String? get lastRunStatus;
  List<({String filename, String mime, Uint8List bytes})> get attachments;
  List<PathRef> get pathRefs;
  List<ThreadReference> get threadReferences;
  List<GitReference> get gitReferences;
  List<MachineReference> get machineReferences;
  List<Machine> get machines;
  List<McpServerConfig> get mcpServers;
  List<Skill> get skills;
  List<PluginInfo> get plugins;
  bool? get computerUseEnabled;
  bool get computerUseBusy;
  Future<void> refreshComputerUse();
  Future<String?> setComputerUseEnabled(bool enabled);
  MachineSharingStatus? get machineSharing;
  MachineSharingStartupStatus get machineSharingStartup;
  bool get machineSharingAvailable;
  bool get machineSharingBusy;
  Future<void> refreshMachineSharing();
  Future<String?> setMachineSharingEnabled(bool enabled);
  Future<String?> issueMachinePairingCode();
  Future<String?> repairMachineSharing();
  Future<String?> setMachineSharingStartup(bool enabled);
  List<FederationNode> get federationNodes;
  String get federationSelfName;
  bool get federationSupported;
  ApiService get hubApi;
  Future<void> refreshFederationNodes();
  Future<List<DiscoveredMachine>> discoverFederationMachines();
  Future<String?> pairFederationNode({
    required String url,
    required String code,
    String? name,
  });
  Future<String?> removeFederationNode(String nodeId);
  Future<String?> renameFederationNode(String nodeId, String name);
  Future<List<FederationNodeLogEntry>> federationNodeLog(String nodeId);
  Future<String> sshMachineFingerprint({required String host, int port = 22});

  Future<String?> pairSshFederationNode({
    required String host,
    required int port,
    required String username,
    required String fingerprint,
    String password,
    String privateKey,
  });

  Future<String?> repairFederationNode(String nodeId);
  Future<({String? version, String? error})> updateFederationNode(
    String nodeId,
  );
  String get selectedModel;
  String get selectedReasoning;
  String get selectedPermission;
  String get selectedIsolation;
  String get defaultPermission;
  String get selectedProvider;
  ComposerMode get composerMode;
  ComposerMode get defaultComposerMode;
  List<MessagePart> get streamingParts;
  int get streamingDigest;
  bool get streamingThinkingActive;
  PermissionRequest? get pendingPermissionRequest;
  AskRequest? get pendingAskRequest;
  String? get startedAt;
  RateLimitWait? get rateLimit;
  String get globalError;
  ConnectionStatus get connectionStatus;
  String? get serverVersion;
  AppUpdate? get appUpdate;
  Locale get locale;
  String get language;
  int get settingsTopicIndex;
  bool get notificationsEnabled;
  bool get multiWindowEnabled;
  bool get multiWindowSupported;
  bool get pushEnabled;
  bool get pushSupported;
  String get pushStatus;
  bool get hasMoreProjects;
  bool get isLoadingMoreProjects;
  bool get hasMoreThreads;
  bool get isLoadingMoreThreads;
  ThreadStore? get activeThreadStore;
  bool get creatingThread;
  bool get hasMoreFiles;
  bool get isLoadingMoreFiles;
  String? get cloneRoot;
  String? get worktreeRoot;
  String? get projectRoot;
  bool get loadingCloneRoot;
  bool get loadingWorktreeRoot;
  bool get loadingProjectRoot;
  TailscaleInfo? get tailscaleInfo;
  bool get tailscaleBusy;
  bool get cloningRepo;
  String? get cloneRepoResult;
  bool hasMoreProjectThreads(int projectId);
  bool isLoadingMoreProjectThreads(int projectId);
  int? get renameProjectId;
  String? get renameThreadId;
  String get renameInitialName;
  void _setActiveStore(ThreadStore? store);
  void _clearLinkedMergeRequest();
  void _onThreadStoreChanged(ThreadStore store);
  void _syncFromActiveStore();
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
  });
  String? _threadTitle(String id);
  GitRepoInfo? gitRepoInfo(int projectId, {String? threadId});
  List<GitBranch> gitBranches(int projectId, {String? threadId});
  List<GitWorktree> gitWorktrees(int projectId, {String? threadId});
  List<GitConnection> get gitConnections;
  bool get loadingGitConnections;
  void setView(AppView v);
  void setAppMode(AppMode m);
  void setPage(MainPage p);
  void setSettingsTopicIndex(int index);
  void toggleUserMenu();
  void setUserMenuOpen(bool v);
  void openSidebar();
  void closeSidebar();
  void setComposerText(String t, {ThreadStore? threadStore});
  void addAttachments(
    List<({String filename, String mime, Uint8List bytes})> files, {
    ThreadStore? threadStore,
  });
  void removeAttachment(int index, {ThreadStore? threadStore});
  void clearAttachments({ThreadStore? threadStore});
  void addPathRef(String path, {required bool isDir, ThreadStore? threadStore});
  void removePathRef(int index, {ThreadStore? threadStore});
  void addThreadReference(ThreadReference ref, {ThreadStore? threadStore});
  void removeThreadReference(int index, {ThreadStore? threadStore});
  void clearThreadReferences({ThreadStore? threadStore});
  void addGitReference(GitReference ref, {ThreadStore? threadStore});
  void removeGitReference(int index, {ThreadStore? threadStore});
  void clearGitReferences({ThreadStore? threadStore});
  void addMachineReference(MachineReference ref, {ThreadStore? threadStore});
  void removeMachineReference(int index, {ThreadStore? threadStore});
  void clearMachineReferences({ThreadStore? threadStore});
  void setSelectedModel(String m, {ThreadStore? threadStore});
  void setSelectedReasoning(String effort, {ThreadStore? threadStore});
  void setSelectedPermission(String p, {ThreadStore? threadStore});
  void setSelectedIsolation(String isolation, {ThreadStore? threadStore});
  void setDefaultPermission(String p);
  Future<void> setSelectedProvider(String id, {ThreadStore? threadStore});
  Future<void> ensureModelsFor(String providerId, {ThreadStore? threadStore});
  List<ModelInfo> modelsForProvider(String providerId);
  Future<void> preloadModelCatalogs();
  bool get hasFavoriteModels;
  bool isFavoriteModel(String providerId, String modelId);
  void toggleFavoriteModel(String providerId, String modelId);
  void setComposerMode(
    ComposerMode m, {
    bool persist,
    ThreadStore? threadStore,
  });
  void _saveDraft(String threadId, String text);
  Future<void> _loadComposerDrafts();
  Future<void> _saveComposerMode(ComposerMode m);
  Future<void> _loadComposerMode();
  Future<void> _loadComposerSelections();
  Future<void> _saveSelectedProvider(String id);
  Future<void> _saveSelectedModel(String m);
  Future<void> _saveSelectedReasoning(String effort);
  Future<void> _saveSelectedPermission(String p);
  void setGlobalError(String e);
  void clearGlobalError();
  Future<void> setLanguage(String language);
  Future<void> _loadLanguage();
  Future<void> setNotificationsEnabled(bool enabled);
  Future<void> setMultiWindowEnabled(bool enabled);
  Future<void> setPushEnabled(bool enabled);
  Future<String> notificationPermissionState();
  Future<int> sendTestPushNotification();
  Future<void> _loadNotificationPrefs();
  Future<void> _loadMultiWindowPref();
  Future<void> _syncPushSubscription();
  Future<void> _teardownPushSubscription();
  void noteLifecycleState(AppLifecycleState state);
  Future<void> openFilesPanel();
  void closeFilesPanel();
  Future<void> openGitPanel();
  void closeGitPanel();
  Future<void> openReviewPanel();
  void closeReviewPanel();
  Future<void> reloadGitChanges();
  Future<void> refreshGitPanel();
  Future<bool> gitStagePaths(List<String> paths);
  Future<bool> gitUnstagePaths(List<String> paths);
  Future<bool> gitStageAll();
  Future<bool> gitUnstageAll();
  Future<bool> gitCommitChanges(String message);
  Future<bool> gitPanelPull();
  Future<bool> gitPanelPush();
  Future<void> toggleGitDiff(GitChangeEntry entry, {required bool staged});
  Future<bool> gitDiscardPaths(List<String> paths, {required bool staged});
  Future<void> toggleGitHistory();
  Future<void> loadMoreGitHistory();
  Future<void> _loadPlanOverlayState();
  Future<void> _savePlanOverlayState();
  void openPlanOverlay({String? threadId});
  void dismissPlanOverlay({String? threadId});
  void togglePlanOverlay({String? threadId});
  void expandPlanOverlay({String? threadId});
  void collapsePlanOverlay({String? threadId});
  void togglePlanOverlayExpanded({String? threadId});
  Future<void> toggleFilesFolder(FileTreeNode node);
  Future<void> reloadFiles();
  Future<void> loadMoreFiles({FileTreeNode? node});
  @visibleForTesting
  void setFilesEntries(List<DirEntry> entries);
  Future<void> mkdir(String name);
  Future<void> deleteFile(String path);
  Future<void> _loadModelsAndProviders();
  Future<void> _ensureProvidersForMachine(String? nodeId, {bool force = false});
  void _rememberProviders(String machine, List<ProviderInfo> providers);
  void _clearCachedProviders();
  Future<void> refreshProviderVersion({String? providerId});
  Future<void> bootstrap();
  Future<void> _ensureLocalServer();
  void startHealthChecks();
  void stopHealthChecks();
  void startGitRefresh();
  void stopGitRefresh();
  Future<void> _refreshGitState();
  Future<void> _refreshGitForProject(int projectId);
  Future<void> checkConnection();
  void handleAppResumed();
  void handleLocalesChanged(List<Locale>? locales);
  void _onConnectionRestored();
  void _ensureRunEvents();
  void _restartRunEvents();
  void _stopRunEvents();
  void _dropRunEventState(String threadId);
  Future<void> loadProjects();
  Future<void> loadMoreProjects();
  Future<void> loadProjectGroups({Future<void>? mergeAfter});
  void selectProjectGroup(int? id);
  void openNewProjectGroupDialog({int? projectId, bool fromManage = false});
  void openManageProjectGroupsDialog();
  void openRenameProjectGroupDialog(int id, String name);
  Future<void> createProjectGroup(String name);
  Future<void> renameProjectGroup(int id, String name);
  Future<void> deleteProjectGroup(int id);
  Future<void> setProjectGroup(int projectId, int? groupId);
  Future<void> _ensureAllProjectsLoaded();
  bool get _switchingServer;
  set _switchingServer(bool value);
  Future<void> _resetServerState();
  // Routes a mid-session expired credential to login; true when [e] was an
  // auth failure. Mid-session only a 401 counts — a 403 can be a real
  // owner-only denial and must not sign the user out.
  bool _checkAuthFailure(Object e);
  Future<void> _routeToLogin();
  Future<void> _loadUserAndData({Future<User>? userLoad});
  Future<void> _loadDeferredUserData();
  String? get _activeProjectNodeId;
  Future<void> _loadUserThreadsChunk({bool reset = false});
  Future<void> _loadProjectThreadsChunk(
    int projectId, {
    bool reset = false,
    Future<void>? mergeAfter,
  });
  void _mergeThreads(List<Thread> incoming);

  /// Whether the loaded sidebar copy of a thread is flagged unread.
  /// Threads that are not loaded count as unseen.
  bool _isThreadUnread(String threadId);

  /// Update the loaded sidebar copy of a thread's unseen-result flag. No-op
  /// when the thread is not in the list.
  void _setThreadUnread(String threadId, bool unread);

  /// Watermark a thread as seen locally and on the server. Never throws; a
  /// failed call only means the done badge may resurface on the next fetch.
  Future<void> _markThreadViewed(String threadId);
  Future<void> refreshThreadsAndGroups();
  Future<void> loadMoreThreads();
  Future<void> loadMoreProjectThreads(int projectId);
  Future<void> refreshRunningThreads();
  Future<void> loadUsers();
  Future<void> loadSettingsData();
  Future<bool> createUser({required String username, required String password});
  Future<void> setUserDisabled(int id, bool disabled);
  Future<String?> changePassword(String current, String newPassword);
  Future<String?> resetUserPassword(int id, String password);
  Future<void> logout({bool force = false});
  Future<void> selectProject(int id);
  Future<void> selectAllProjects();
  Future<bool> createProject({
    required String name,
    required String path,
    String? nodeId,
  });
  Future<bool> createNewProject(String name, {String? nodeId});
  void openAddProjectDialog();
  void openCloneRepoDialog();
  Future<String?> cloneRepo(String url, {String? nodeId});
  Future<void> openClonedProjectByPath(String path);
  Future<void> deleteProject(int id);
  Future<void> reorderProjects(List<int> ids);
  Future<void> openNewProjectDialog();
  void openCreateProjectDialog();
  Future<void> openRenameProjectDialog(int id, String name);
  Future<void> openRenameThreadDialog(String id, String title);
  Future<void> renameProject(int id, String name);
  Future<void> pinProject(int id, bool pinned);
  Future<void> renameThread(String id, String title);
  Future<void> pinThread(String id, bool pinned);

  /// Publish or refresh the thread's public share; returns the share URL,
  /// or null when the request failed (`globalError` carries the reason).
  Future<String?> shareThread(String id);
  Future<void> unshareThread(String id);
  Future<void> createNewThread({int? projectId});
  Future<void> openThread(String id);
  ThreadStore? threadStoreFor(String id);
  Future<ThreadStore?> ensureThreadStoreLoaded(String id);
  void clearActiveThread();
  void setVisibleThreadIds(Set<String> ids);
  Future<void> saveProvider({
    String? providerId,
    String? providerCommand,
    Map<String, String>? providerCommands,
  });
  Future<void> saveProviderCommand(String providerId, String command);
  Future<List<ProviderDriverInfo>> loadProviderDrivers();
  Future<ProviderInfo?> createProviderInstance({
    required String driver,
    required String displayName,
    required String commandPath,
    List<String> commandArgs,
    List<Map<String, dynamic>> environment,
    List<Map<String, dynamic>> customModels,
    bool enabled,
    String? icon,
    String? accentColor,
  });
  Future<bool> updateProviderInstance(
    String id, {
    String? displayName,
    bool? enabled,
    String? commandPath,
    List<String>? commandArgs,
    List<Map<String, dynamic>>? environment,
    List<Map<String, dynamic>>? customModels,
    String? icon,
    String? accentColor,
  });
  Future<bool> deleteProviderInstance(String id);
  Future<void> testProviderInstance(String id);
  Future<ProviderInstanceProbe?> probeProviderInstance(String id);
  bool get isolatedWorkspacesEnabled;
  String get defaultThreadIsolation;
  Future<void> setIsolatedWorkspacesEnabled(bool enabled);
  Future<void> setDefaultThreadIsolation(String isolation);
  Future<void> setDefaultThreadEnvMode(String mode);
  Future<void> testProvider({
    required String providerId,
    required String command,
  });
  Future<void> saveThreadSettings({ThreadStore? threadStore});
  Future<bool> deleteThread(String id);
  Future<bool> deleteThreadWorktree(String id, {bool force = false});
  Future<void> deleteThreadGroup(int id);
  Future<void> loadMoreMessages();
  Future<void> resumeThread(String id);
  Future<void> sendMessage({ThreadStore? threadStore});
  Future<void> resendMessage(
    Message message, {
    String? editedPrompt,
    ThreadStore? threadStore,
  });
  Future<void> stopThread({ThreadStore? threadStore});
  Future<void> resetThreadContext({ThreadStore? threadStore});
  Future<void> openTotpSetup(String proof);
  Future<void> verifyTotp(String code);
  Future<void> disableTotp(String proof);
  Future<void> respondToPermissionRequest(String? optionId);
  Future<void> respondToAskRequest(Map<String, dynamic>? answers);
  Future<void> loadGitRepoInfo(
    int projectId, {
    bool force = false,
    String? threadId,
  });
  void _syncProjectBranch(int projectId, GitRepoInfo info);
  Future<void> loadGitBranches(
    int projectId, {
    String? query,
    bool force = false,
    String? threadId,
  });
  Future<void> loadGitWorktrees(
    int projectId, {
    bool force = false,
    String? threadId,
  });
  Future<void> loadGitBranchData(int projectId, {String? threadId});
  Future<void> _loadGitBranchesAndWorktrees(int projectId, {String? threadId});
  Future<bool> gitCreateBranch(
    int projectId,
    String name, {
    String? base,
    bool switchBranch = false,
    String? threadId,
  });
  Future<bool> gitCheckout(
    int projectId,
    String refName, {
    bool track = false,
    String? threadId,
  });
  Future<bool> gitPull(int projectId, {String? threadId});
  Future<bool> gitPullBranch(int projectId, String name);
  Future<bool> gitPush(int projectId, {String? threadId});
  Future<GitWorktree?> gitCreateWorktree(
    int projectId,
    String name,
    String base, {
    bool newBranch = false,
    String? threadId,
  });
  Future<void> gitDeleteWorktree(
    int projectId,
    String worktreePath, {
    String? threadId,
  });
  Future<List<Thread>?> threadsUsingWorktree(
    int projectId,
    String worktreePath,
  );
  Future<void> deleteWorktree(int projectId, String worktreePath);
  Future<void> setThreadGit(
    String threadId, {
    String? branch,
    String? worktreePath,
  });
  Future<void> setThreadEnvMode(String threadId, String envMode);
  Future<void> setThreadLinkedMr(String threadId, String? url);
  Future<void> unlinkThreadLinkedMr(String threadId);
  String? get _linkedMrEffectiveBranch;
  Future<void> refreshLinkedMergeRequest();
  Future<void> loadLinkedMergeRequest(int projectId, String branch);
  Future<void> loadLinkedMergeRequestByIid(
    int projectId,
    LinkedMergeRequestRef ref,
  );
  Future<void> loadCloneRoot();
  Future<void> setCloneRoot(String? path);
  Future<void> loadWorktreeRoot();
  Future<void> setWorktreeRoot(String? path);
  Future<void> loadProjectRoot();
  Future<void> setProjectRoot(String? path);
  Future<void> loadGitConnections();
  Future<void> connectGitLab({String? hostname});
  Future<void> disconnectGitLab({String? hostname});
  Future<void> connectGitHub({String? hostname});
  Future<void> disconnectGitHub({String? hostname});
  Future<void> loadTailscaleStatus();
  Future<void> loadMachines();
  Future<void> loadMcpServers();
  Future<String?> saveMcpServers(List<McpServerConfig> servers);
  Future<String?> installMcpb(
    String filename,
    Uint8List bytes,
    Map<String, dynamic> config,
  );
  Future<void> loadSkills();
  Future<void> loadPlugins();
  Future<String?> installPlugin(String source);
  Future<String?> setPluginEnabled(String name, bool enabled);
  Future<String?> updatePlugin(String name);
  Future<String?> deletePlugin(String name);
  Future<String?> createMachine({
    required String name,
    required String kind,
    required String host,
    required int port,
    String? sshUser,
    String? password,
    String? sshKey,
  });
  Future<String?> updateMachine(
    int id, {
    String? name,
    String? kind,
    String? host,
    int? port,
    String? sshUser,
    String? password,
    String? sshKey,
    bool clearPassword,
    bool clearSshKey,
    bool resetFingerprint,
  });
  Future<String?> deleteMachine(int id);
  Future<MachineTestResult> testMachine(int id);
  Future<String?> setTailscaleServe(bool enabled, {int? port});
  Future<String?> addServer({
    required String serverUrl,
    required String username,
    required String password,
    String? totp,
  });
  Future<String?> webLogin({
    required String username,
    required String password,
    String? totp,
    String? recoveryCode,
  });
  Future<void> switchServer(String serverId);
  Future<void> removeServer(String serverId);
  void closeDialog();
  Future<void> openLink(String url);
  Future<PackageInfo> packageInfo() => PackageInfo.fromPlatform();
  Future<AppUpdate?> checkForAppUpdate();

  // Editor
  List<EditorTab> get editorTabs;
  String? get activeEditorPath;
  EditorTab? get activeEditorTab;
  bool get agentPanelOpen;
  bool get agentPanelUserSet;
  TerminalStore get terminalStore;
  BrowserPanelStore get browserPanelStore;
  double get editorAgentPanelWidth;
  bool get hasDirtyEditorTabs;
  void setEditorAgentPanelWidth(double v);
  Future<void> openEditorFile(String path);
  Future<void> openEditorFileNewTab(String path);
  Future<void> openAgentEditedFile(String path);
  void closeEditorTab(String path);
  void closeAllEditorTabs();
  void setActiveEditorPath(String? path);
  void setEditorTabText(String path, String text);
  Future<void> saveEditorTab(String path);
  Future<void> reloadEditorTab(String path);
  void setAgentPanelOpen(bool v);
}
