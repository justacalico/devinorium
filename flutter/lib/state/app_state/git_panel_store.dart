part of 'package:devinorium_frontend/state/app_state.dart';

class _GitPanelSnapshot {
  final GitChanges? changes;
  final GitRepoInfo? repoInfo;
  final GitRemoteInfo? remote;
  final bool remoteLoaded;
  final List<MergeRequestLink> mergeRequests;
  final List<GitIssueSummary> issues;

  const _GitPanelSnapshot({
    this.changes,
    this.repoInfo,
    this.remote,
    this.remoteLoaded = false,
    this.mergeRequests = const [],
    this.issues = const [],
  });
}

mixin GitPanelStore on AppStateBase {
  @override
  final Map<String, _GitPanelSnapshot> _gitPanelSnapshots = {};
  @override
  bool _gitPanelOpen = false;
  @override
  bool _reviewPanelOpen = false;
  @override
  GitChanges? _gitPanelChanges;
  @override
  GitRepoInfo? _gitPanelRepoInfo;
  @override
  bool _gitPanelLoading = false;
  @override
  bool _gitActionBusy = false;
  @override
  bool _gitPanelUnsupported = false;
  @override
  String _gitPanelError = '';
  @override
  String? _gitPanelScopeKey;
  @override
  String? _gitPanelThreadId;
  @override
  int? _gitPanelProjectId;
  @override
  int _gitPanelSeq = 0;

  // Inline diff preview state. Keys are `'s:<path>'` / `'u:<path>'` so a
  // file's staged and unstaged previews are tracked independently.
  @override
  final Map<String, FileDiff?> _gitDiffs = {};
  @override
  final Set<String> _gitDiffsLoading = {};
  @override
  final Set<String> _gitDiffsExpanded = {};
  @override
  int _gitDiffsSeq = 0;

  // Commit history section state.
  @override
  List<GitCommit> _gitHistory = [];
  @override
  int _gitHistoryOffset = 0;
  @override
  bool _gitHistoryOpen = false;
  @override
  bool _gitHistoryLoading = false;
  @override
  bool _gitHistoryHasMore = false;
  @override
  bool _gitHistoryLoaded = false;
  @override
  int _gitHistorySeq = 0;
  @override
  String _gitHistoryError = '';

  // Remote (git host) sections state. Loaded once per scope and on explicit
  // reloads only — these calls shell out to `glab` and hit the network, so
  // the 5-second refresh tick must not fire them.
  @override
  GitRemoteInfo? _gitPanelRemote;
  @override
  bool _gitRemoteLoaded = false;
  @override
  bool _gitRemoteLoading = false;
  @override
  String _gitRemoteError = '';
  @override
  int _gitRemoteSeq = 0;
  @override
  List<MergeRequestLink> _gitMergeRequests = [];
  @override
  bool _gitMrsLoading = false;
  @override
  String _gitMrsError = '';
  @override
  List<GitIssueSummary> _gitIssues = [];
  @override
  bool _gitIssuesLoading = false;
  @override
  String _gitIssuesError = '';

  @override
  bool get gitPanelOpen => _gitPanelOpen;
  @override
  bool get reviewPanelOpen => _reviewPanelOpen;
  @override
  GitChanges? get gitPanelChanges => _gitPanelChanges;
  @override
  GitRepoInfo? get gitPanelRepoInfo => _gitPanelRepoInfo;
  @override
  bool get gitPanelLoading => _gitPanelLoading;
  @override
  bool get gitActionBusy => _gitActionBusy;
  @override
  bool get gitPanelUnsupported => _gitPanelUnsupported;
  @override
  String get gitPanelError => _gitPanelError;

  /// The scope the loaded change list was fetched under. Compare with
  /// [activeFilesScopeKey] to know when the panel shows a stale scope.
  @override
  String? get gitPanelScopeKey => _gitPanelScopeKey;

  /// Bumped whenever any diff-preview or history field changes; the panel's
  /// selector listens on it because the underlying maps mutate in place.
  @override
  int get gitDiffsSeq => _gitDiffsSeq;

  @override
  FileDiff? gitDiffFor(String key) => _gitDiffs[key];
  @override
  bool gitDiffExpanded(String key) => _gitDiffsExpanded.contains(key);
  @override
  bool gitDiffLoading(String key) => _gitDiffsLoading.contains(key);

  @override
  List<GitCommit> get gitHistory => _gitHistory;
  @override
  bool get gitHistoryOpen => _gitHistoryOpen;
  @override
  bool get gitHistoryLoading => _gitHistoryLoading;
  @override
  bool get gitHistoryHasMore => _gitHistoryHasMore;
  @override
  String get gitHistoryError => _gitHistoryError;

  @override
  GitRemoteInfo? get gitPanelRemote => _gitPanelRemote;
  @override
  bool get gitRemoteLoading => _gitRemoteLoading;
  @override
  String get gitRemoteError => _gitRemoteError;
  @override
  List<MergeRequestLink> get gitMergeRequests => _gitMergeRequests;
  @override
  bool get gitMrsLoading => _gitMrsLoading;
  @override
  String get gitMrsError => _gitMrsError;
  @override
  List<GitIssueSummary> get gitIssues => _gitIssues;
  @override
  bool get gitIssuesLoading => _gitIssuesLoading;
  @override
  String get gitIssuesError => _gitIssuesError;

  static String gitDiffKey(bool staged, String path) =>
      '${staged ? 's' : 'u'}:$path';

  /// The thread_id to attach to git panel calls. Captured when the data was
  /// loaded so mutations stay pinned to the scope the panel displays even if
  /// the active thread changes before the next refresh.
  @override
  String? get gitApiThreadId => _gitPanelThreadId;

  /// The project the panel data was loaded under; mutations and file opens
  /// must use it rather than the active project, which can move on.
  @override
  int? get gitPanelProjectId => _gitPanelProjectId;

  @override
  Future<void> openGitPanel() async {
    _gitPanelOpen = true;
    _filesPanelOpen = false;
    _reviewPanelOpen = false;
    _gitPanelError = '';
    // History opens with the panel; the forced reload refetches it.
    _gitHistoryOpen = true;
    notifyListeners();
    await _loadGitPanel(force: true);
  }

  @override
  void closeGitPanel() {
    _gitPanelOpen = false;
    notifyListeners();
  }

  @override
  Future<void> openReviewPanel() async {
    _reviewPanelOpen = true;
    _filesPanelOpen = false;
    _gitPanelOpen = false;
    _gitPanelError = '';
    notifyListeners();
    await _loadGitPanel(force: true);
  }

  @override
  void closeReviewPanel() {
    _reviewPanelOpen = false;
    notifyListeners();
  }

  @override
  Future<void> reloadGitChanges() => _loadGitPanel(force: true);

  /// Periodic refresh from the git timer. Runs while the panel is open and
  /// re-reads the scope in case the active thread moved into a worktree.
  @override
  Future<void> refreshGitPanel() {
    // An old backend has no git endpoints; polling them every tick just
    // flickers the placeholder. Manual refresh still retries.
    if (_gitPanelUnsupported) return Future.value();
    return _loadGitPanel();
  }

  Future<void> _loadGitPanel({bool force = false}) async {
    final projectId = _activeProjectId;
    final scopeKey = activeFilesScopeKey;
    if (projectId == null || scopeKey == null) {
      // Bump seq so a still-in-flight load for an older scope cannot write
      // its results into this cleared state.
      _gitPanelSeq++;
      _gitPanelScopeKey = null;
      _gitPanelThreadId = null;
      _gitPanelProjectId = null;
      _gitPanelChanges = null;
      _gitPanelRepoInfo = null;
      _gitPanelError = '';
      _gitPanelUnsupported = false;
      _gitPanelLoading = false;
      _clearGitDiffs();
      _clearGitHistory();
      _clearGitRemote();
      notifyListeners();
      return;
    }
    // When the scope moved (project switch, thread entered a worktree),
    // restore any cached snapshot while the fresh load runs.
    final scopeChanged = _gitPanelScopeKey != scopeKey;
    var revalidateCachedRemote = false;
    _gitPanelScopeKey = scopeKey;
    _gitPanelProjectId = projectId;
    _gitPanelThreadId = scopeKey.startsWith('worktree:')
        ? _activeThreadId
        : null;
    if (scopeChanged) {
      _gitPanelError = '';
      _clearGitDiffs();
      _clearGitHistory();
      _clearGitRemote();
      final cached = _gitPanelSnapshots[scopeKey];
      _gitPanelChanges = cached?.changes;
      _gitPanelRepoInfo = cached?.repoInfo;
      if (cached != null) {
        _gitPanelRemote = cached.remote;
        _gitRemoteLoaded = cached.remoteLoaded;
        revalidateCachedRemote = cached.remoteLoaded;
        _gitMergeRequests = List.of(cached.mergeRequests);
        _gitIssues = List.of(cached.issues);
      }
    }
    if (force || scopeChanged || _gitPanelChanges == null) {
      _gitPanelLoading = true;
    }
    // An explicit reload (panel open, refresh button, post-mutation)
    // drops the loaded history page; the refill below fetches it again
    // when the section is open. Loaded rows stay visible until the new
    // page lands. The periodic refresh passes force: false and keeps
    // the current page.
    if (force) {
      _gitHistoryLoaded = false;
      _gitHistoryError = '';
      _gitHistorySeq++;
      _gitHistoryLoading = false;
    }
    // Same refill contract as history: the loaded lists stay visible
    // until the new fetch lands. The git panel never asks for them.
    if (force && _reviewPanelOpen) {
      _gitRemoteLoaded = false;
      _gitRemoteError = '';
      _gitMrsError = '';
      _gitIssuesError = '';
      _gitRemoteSeq++;
      _gitRemoteLoading = false;
      _gitMrsLoading = false;
      _gitIssuesLoading = false;
    }
    _gitPanelUnsupported = false;
    notifyListeners();

    final seq = ++_gitPanelSeq;
    final threadId = gitApiThreadId;
    try {
      // Assign the change list before repo info resolves so a failing
      // second request doesn't discard already-fetched data.
      final changes = await api.gitChanges(
        projectId,
        force: force,
        threadId: threadId,
      );
      if (seq != _gitPanelSeq) return;
      _gitPanelChanges = changes;
      final info = await api.gitRepoStatus(
        projectId,
        force: force,
        threadId: threadId,
      );
      if (seq != _gitPanelSeq) return;
      _gitPanelRepoInfo = info;
      _gitPanelError = '';
      _gitPanelUnsupported = false;
      _refreshExpandedDiffs();
    } on ApiException catch (e) {
      if (seq != _gitPanelSeq) return;
      if (e.statusCode == 404 && e.message == 'not a git repository') {
        // The backend confirmed the scope is not a repository.
        _gitPanelChanges = null;
        _gitPanelRepoInfo = null;
        _gitPanelError = '';
      } else if (e.statusCode == 404 && e.data == null) {
        // A non-JSON 404 means the route itself is missing: this backend
        // predates the git endpoints and the panel cannot work against it.
        _gitPanelChanges = null;
        _gitPanelRepoInfo = null;
        _gitPanelError = '';
        _gitPanelUnsupported = true;
      } else {
        _gitPanelError = '$e';
      }
    } catch (e) {
      if (seq != _gitPanelSeq) return;
      _gitPanelError = '$e';
    }
    // Fill an open history section once the panel has data — also when
    // the repo-info fetch failed but the change list still rendered.
    // A persistent error does not retry on every refresh tick —
    // reopening the section or a mutation does.
    if (_gitPanelOpen &&
        _gitPanelChanges != null &&
        _gitHistoryOpen &&
        !_gitHistoryLoaded &&
        !_gitHistoryLoading &&
        _gitHistoryError.isEmpty) {
      unawaited(_loadGitHistory());
    }
    // Merge requests and issues load when the review panel enters a
    // scope and on an explicit reload. The git panel and the periodic
    // tick leave them alone.
    if (_reviewPanelOpen &&
        _gitPanelChanges != null &&
        (!_gitRemoteLoaded || revalidateCachedRemote) &&
        !_gitRemoteLoading) {
      unawaited(_loadGitRemote());
    }
    if (_gitPanelChanges != null) {
      _cacheGitPanelSnapshot();
    } else if (_gitPanelError.isEmpty) {
      _gitPanelSnapshots.remove(scopeKey);
    }
    _gitPanelLoading = false;
    notifyListeners();
  }

  void _cacheGitPanelSnapshot() {
    final scopeKey = _gitPanelScopeKey;
    final changes = _gitPanelChanges;
    if (scopeKey == null || changes == null) return;
    _gitPanelSnapshots[scopeKey] = _GitPanelSnapshot(
      changes: changes,
      repoInfo: _gitPanelRepoInfo,
      remote: _gitPanelRemote,
      remoteLoaded:
          _gitRemoteLoaded &&
          _gitPanelRemote != null &&
          _gitRemoteError.isEmpty &&
          _gitMrsError.isEmpty &&
          _gitIssuesError.isEmpty,
      mergeRequests: List.of(_gitMergeRequests),
      issues: List.of(_gitIssues),
    );
  }

  /// Refresh the panel plus the project-level repo info the thread toolbar
  /// reads its ahead/behind badge from. The forced reload drops the
  /// loaded history page too: a commit/discard/pull changes what the
  /// section shows, so a closed section must not keep serving the
  /// pre-mutation list on reopen.
  Future<void> _afterGitMutation() async {
    await _loadGitPanel(force: true);
    final projectId = _gitPanelProjectId ?? _activeProjectId;
    if (projectId != null) {
      unawaited(loadGitRepoInfo(projectId, force: true));
    }
  }

  /// Drop the loaded history so the next open refetches. Bumping the seq
  /// orphans any in-flight page; `_gitHistoryLoading` is cleared here
  /// because that request will not clear it in its finally.
  @override
  void invalidateGitHistory() {
    _gitHistoryLoaded = false;
    _gitHistorySeq++;
    _gitHistoryLoading = false;
    // A closed panel skips the fetch; openGitPanel refetches on entry.
    if (_gitPanelOpen && _gitHistoryOpen) unawaited(_loadGitHistory());
  }

  @override
  void invalidateGitRemote() {
    _gitRemoteLoaded = false;
    _gitRemoteSeq++;
    _gitRemoteLoading = false;
    _gitMrsLoading = false;
    _gitIssuesLoading = false;
    if (_reviewPanelOpen) unawaited(_loadGitRemote());
  }

  // ---- Inline diff previews ----

  /// Expand a change row's inline diff, fetching it on first open; collapse
  /// it when already expanded.
  @override
  Future<void> toggleGitDiff(GitChangeEntry entry, {required bool staged}) {
    final key = gitDiffKey(staged, entry.path);
    if (!_gitDiffsExpanded.add(key)) {
      _gitDiffsExpanded.remove(key);
      _gitDiffsSeq++;
      notifyListeners();
      return Future.value();
    }
    _gitDiffsSeq++;
    notifyListeners();
    return _loadGitDiff(entry, staged, key);
  }

  Future<void> _loadGitDiff(
    GitChangeEntry entry,
    bool staged,
    String key,
  ) async {
    final projectId = _gitPanelProjectId;
    if (projectId == null) {
      _gitDiffsExpanded.remove(key);
      _gitDiffsSeq++;
      notifyListeners();
      return;
    }
    if (!_gitDiffsLoading.add(key)) return;
    final scopeKey = _gitPanelScopeKey;
    _gitDiffsSeq++;
    notifyListeners();
    try {
      final diff = await api.gitDiff(
        projectId,
        entry.path,
        staged: staged,
        origPath: entry.origPath,
        threadId: gitApiThreadId,
      );
      // A collapse or scope move while loading makes the result stale.
      if (!_gitDiffsExpanded.contains(key) || _gitPanelScopeKey != scopeKey) {
        return;
      }
      _gitDiffs[key] = diff;
    } catch (_) {
      // A preview that fails to load shows the placeholder, not an error.
      // The scope check matches the success path: a failure belonging to
      // an old scope must not blank a freshly expanded row's map entry.
      if (_gitDiffsExpanded.contains(key) && _gitPanelScopeKey == scopeKey) {
        _gitDiffs[key] = null;
      }
    } finally {
      _gitDiffsLoading.remove(key);
      _gitDiffsSeq++;
      notifyListeners();
    }
  }

  void _clearGitDiffs() {
    if (_gitDiffs.isEmpty &&
        _gitDiffsExpanded.isEmpty &&
        _gitDiffsLoading.isEmpty) {
      return;
    }
    _gitDiffs.clear();
    _gitDiffsExpanded.clear();
    _gitDiffsLoading.clear();
    _gitDiffsSeq++;
  }

  /// After each change-list refresh, drop previews whose file left the list
  /// (committed, discarded) and re-fetch the ones still expanded so the
  /// preview tracks the file like an open diff editor would.
  void _refreshExpandedDiffs() {
    final changes = _gitPanelChanges;
    if (changes == null) return;
    final valid = <String>{
      for (final e in changes.staged) gitDiffKey(true, e.path),
      for (final e in changes.unstaged) gitDiffKey(false, e.path),
    };
    final stale = _gitDiffsExpanded.where((k) => !valid.contains(k)).toList();
    if (stale.isNotEmpty) {
      for (final k in stale) {
        _gitDiffsExpanded.remove(k);
        _gitDiffs.remove(k);
        _gitDiffsLoading.remove(k);
      }
      _gitDiffsSeq++;
      notifyListeners();
    }
    for (final e in changes.staged) {
      final k = gitDiffKey(true, e.path);
      if (_gitDiffsExpanded.contains(k)) unawaited(_loadGitDiff(e, true, k));
    }
    for (final e in changes.unstaged) {
      final k = gitDiffKey(false, e.path);
      if (_gitDiffsExpanded.contains(k)) unawaited(_loadGitDiff(e, false, k));
    }
  }

  // ---- Discard ----

  /// Discard the changes for each repo-relative path (for a rename, the
  /// caller passes both the new path and the orig path). [staged] must
  /// match the section the rows came from: staged entries reset to HEAD,
  /// unstaged ones restore the worktree from the index. Irreversible.
  @override
  Future<bool> gitDiscardPaths(List<String> paths, {required bool staged}) =>
      _runGitAction(
        (pid, tid) =>
            api.gitDiscard(pid, paths: paths, staged: staged, threadId: tid),
      );

  // ---- History ----

  /// Open or close the history section; the first open loads the first
  /// page. Reopening also retries after a failed load.
  @override
  Future<void> toggleGitHistory() async {
    _gitHistoryOpen = !_gitHistoryOpen;
    _gitHistoryError = '';
    notifyListeners();
    if (_gitHistoryOpen && !_gitHistoryLoaded && !_gitHistoryLoading) {
      await _loadGitHistory();
    }
  }

  /// Reload the first page of history. `_gitHistorySeq` invalidates any
  /// page load still in flight — including a `loadMore` that a mutation
  /// refresh would otherwise let append onto the new list.
  Future<void> _loadGitHistory() async {
    final projectId = _gitPanelProjectId;
    if (projectId == null || _gitHistoryLoading) return;
    final scopeKey = _gitPanelScopeKey;
    final seq = ++_gitHistorySeq;
    _gitHistoryLoading = true;
    _gitHistoryError = '';
    notifyListeners();
    try {
      final page = await api.gitLog(projectId, threadId: gitApiThreadId);
      if (seq != _gitHistorySeq || _gitPanelScopeKey != scopeKey) return;
      _gitHistory = page.commits;
      _gitHistoryOffset = page.commits.length;
      _gitHistoryHasMore = page.hasMore;
      _gitHistoryLoaded = true;
    } on ApiException catch (e) {
      if (seq != _gitHistorySeq || _gitPanelScopeKey != scopeKey) return;
      // A non-JSON 404 means this backend predates the log endpoint; the
      // section stays empty and counts as loaded so the refresh tick does
      // not keep polling a route that will never appear.
      if (e.statusCode == 404 && e.data == null) {
        _gitHistory = [];
        _gitHistoryHasMore = false;
        _gitHistoryLoaded = true;
      } else {
        _gitHistoryError = '$e';
      }
    } catch (e) {
      if (seq != _gitHistorySeq || _gitPanelScopeKey != scopeKey) return;
      _gitHistoryError = '$e';
    } finally {
      if (seq == _gitHistorySeq) _gitHistoryLoading = false;
      notifyListeners();
    }
  }

  /// Fetch the next page of commits, appending after the current list.
  /// The offset counts fetched commits, not kept ones — a page of all
  /// duplicates still advances it. Entries already shown are dropped by
  /// sha — a commit landing between page loads shifts the offset window
  /// and would otherwise repeat the boundary commit.
  @override
  Future<void> loadMoreGitHistory() async {
    final projectId = _gitPanelProjectId;
    if (projectId == null || _gitHistoryLoading || !_gitHistoryHasMore) {
      return;
    }
    final scopeKey = _gitPanelScopeKey;
    final seq = ++_gitHistorySeq;
    _gitHistoryLoading = true;
    _gitHistoryError = '';
    notifyListeners();
    try {
      final page = await api.gitLog(
        projectId,
        offset: _gitHistoryOffset,
        threadId: gitApiThreadId,
      );
      if (seq != _gitHistorySeq || _gitPanelScopeKey != scopeKey) return;
      final seen = {for (final c in _gitHistory) c.sha};
      _gitHistory = [
        ..._gitHistory,
        ...page.commits.where((c) => !seen.contains(c.sha)),
      ];
      _gitHistoryOffset += page.commits.length;
      _gitHistoryHasMore = page.hasMore;
    } catch (e) {
      if (seq != _gitHistorySeq || _gitPanelScopeKey != scopeKey) return;
      _gitHistoryError = '$e';
    } finally {
      if (seq == _gitHistorySeq) _gitHistoryLoading = false;
      notifyListeners();
    }
  }

  void _clearGitHistory() {
    _gitHistory = [];
    _gitHistoryOffset = 0;
    _gitHistoryLoading = false;
    _gitHistoryHasMore = false;
    _gitHistoryLoaded = false;
    _gitHistoryError = '';
    // Invalidate any in-flight page so it cannot write into the new scope.
    _gitHistorySeq++;
  }

  Future<bool> _runGitAction(Future<void> Function(int, String?) call) async {
    // Pin to the project the displayed data was loaded from; the active
    // project can change between the load and the tap.
    final projectId = _gitPanelProjectId ?? _activeProjectId;
    if (projectId == null || _gitActionBusy) return false;
    _gitActionBusy = true;
    _gitPanelError = '';
    notifyListeners();
    final gen = _serverSeq;
    try {
      await call(projectId, gitApiThreadId);
      if (gen != _serverSeq) return false;
      await _afterGitMutation();
      return true;
    } catch (e) {
      if (gen == _serverSeq) _gitPanelError = '$e';
      return false;
    } finally {
      if (gen == _serverSeq) {
        _gitActionBusy = false;
        notifyListeners();
      }
    }
  }

  @override
  Future<bool> gitStagePaths(List<String> paths) => _runGitAction(
    (pid, tid) => api.gitStage(pid, paths: paths, threadId: tid),
  );

  @override
  Future<bool> gitUnstagePaths(List<String> paths) => _runGitAction(
    (pid, tid) => api.gitUnstage(pid, paths: paths, threadId: tid),
  );

  @override
  Future<bool> gitStageAll() =>
      _runGitAction((pid, tid) => api.gitStage(pid, all: true, threadId: tid));

  @override
  Future<bool> gitUnstageAll() => _runGitAction(
    (pid, tid) => api.gitUnstage(pid, all: true, threadId: tid),
  );

  /// Commit staged changes, or stage everything first when the index is
  /// empty (the same flow "commit all" buttons use).
  @override
  Future<bool> gitCommitChanges(String message) async {
    final msg = message.trim();
    if (msg.isEmpty) return false;
    final all = _gitPanelChanges?.staged.isEmpty ?? false;
    return _runGitAction(
      (pid, tid) =>
          api.gitCommit(pid, msg, all: all, threadId: tid).then((_) {}),
    );
  }

  @override
  Future<bool> gitPanelPull() =>
      _runGitAction((pid, tid) => api.gitPull(pid, threadId: tid));

  @override
  Future<bool> gitPanelPush() =>
      _runGitAction((pid, tid) => api.gitPush(pid, threadId: tid));

  // ---- Remote sections (git host: GitLab) ----

  /// Resolve the scope's remote and, when it is GitHub or GitLab, fill the
  /// merge request and issue lists. A null or unsupported remote hides
  /// the lists. A failed probe keeps a remote that already loaded and
  /// records the error; the next explicit reload retries.
  Future<void> _loadGitRemote() async {
    final projectId = _gitPanelProjectId;
    if (projectId == null || _gitRemoteLoading) return;
    final scopeKey = _gitPanelScopeKey;
    final seq = ++_gitRemoteSeq;
    _gitRemoteLoading = true;
    _gitRemoteError = '';
    _gitMrsError = '';
    _gitIssuesError = '';
    notifyListeners();
    try {
      final remote = await api.gitRemote(projectId, threadId: gitApiThreadId);
      if (seq != _gitRemoteSeq || _gitPanelScopeKey != scopeKey) return;
      _gitPanelRemote = remote;
      _gitRemoteLoaded = true;
      if (remote == null ||
          (remote.provider != 'gitlab' && remote.provider != 'github')) {
        _gitMergeRequests = [];
        _gitIssues = [];
        return;
      }
      await Future.wait([
        _loadGitMergeRequests(seq, scopeKey),
        _loadGitIssues(seq, scopeKey),
      ]);
    } catch (e) {
      if (seq != _gitRemoteSeq || _gitPanelScopeKey != scopeKey) return;
      _gitRemoteError = '$e';
      if (_gitPanelRemote == null) {
        _gitMergeRequests = [];
        _gitIssues = [];
      }
      _gitRemoteLoaded = true;
    } finally {
      if (seq == _gitRemoteSeq) _gitRemoteLoading = false;
      _cacheGitPanelSnapshot();
      notifyListeners();
    }
  }

  Future<void> _loadGitMergeRequests(int seq, String? scopeKey) async {
    final projectId = _gitPanelProjectId;
    if (projectId == null) return;
    _gitMrsLoading = true;
    notifyListeners();
    try {
      final mrs = await api.gitMergeRequests(
        projectId,
        threadId: gitApiThreadId,
      );
      if (seq != _gitRemoteSeq || _gitPanelScopeKey != scopeKey) return;
      _gitMergeRequests = mrs;
      _gitMrsError = '';
    } catch (e) {
      if (seq != _gitRemoteSeq || _gitPanelScopeKey != scopeKey) return;
      _gitMrsError = '$e';
    } finally {
      if (seq == _gitRemoteSeq) _gitMrsLoading = false;
      notifyListeners();
    }
  }

  Future<void> _loadGitIssues(int seq, String? scopeKey) async {
    final projectId = _gitPanelProjectId;
    if (projectId == null) return;
    _gitIssuesLoading = true;
    notifyListeners();
    try {
      final issues = await api.gitIssues(projectId, threadId: gitApiThreadId);
      if (seq != _gitRemoteSeq || _gitPanelScopeKey != scopeKey) return;
      _gitIssues = issues;
      _gitIssuesError = '';
    } catch (e) {
      if (seq != _gitRemoteSeq || _gitPanelScopeKey != scopeKey) return;
      _gitIssuesError = '$e';
    } finally {
      if (seq == _gitRemoteSeq) _gitIssuesLoading = false;
      notifyListeners();
    }
  }

  void _clearGitRemote() {
    _gitPanelRemote = null;
    _gitMergeRequests = [];
    _gitIssues = [];
    _gitMrsError = '';
    _gitIssuesError = '';
    _gitRemoteError = '';
    _gitRemoteLoaded = false;
    _gitRemoteLoading = false;
    _gitMrsLoading = false;
    _gitIssuesLoading = false;
    // Invalidate any in-flight remote load so it cannot write into the
    // new scope.
    _gitRemoteSeq++;
  }
}
