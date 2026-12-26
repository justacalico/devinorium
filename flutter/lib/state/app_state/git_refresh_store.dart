part of 'package:devinorium_frontend/state/app_state.dart';

mixin GitRefreshStore on AppStateBase {
  @override
  Timer? _gitRefreshTimer;
  @override
  bool _refreshingGit = false;
  @override
  void startGitRefresh() {
    _gitRefreshTimer?.cancel();
    _gitRefreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      _refreshGitState();
    });
  }

  @override
  void stopGitRefresh() {
    _gitRefreshTimer?.cancel();
    _gitRefreshTimer = null;
  }

  @override
  Future<void> _refreshGitState() async {
    if (_authRequired || _refreshingGit) return;
    _refreshingGit = true;
    try {
      final projectId = _activeProjectId;
      if (projectId != null) {
        await _refreshGitForProject(projectId);
      }
      if (_gitPanelOpen) {
        await refreshGitPanel();
      }
    } finally {
      _refreshingGit = false;
    }
  }

  @override
  Future<void> _refreshGitForProject(int projectId) async {
    final gen = _serverSeq;
    final threadId = activeThreadId;
    try {
      final info = await api.gitRepoStatus(
        projectId,
        force: true,
        threadId: threadId,
      );
      if (gen != _serverSeq) return;
      _gitRepoInfo[_gitCacheKey(projectId, threadId)] = info;
      _syncProjectBranch(projectId, info);
      _clearKeyedError('gitRefresh');
    } catch (e) {
      if (gen != _serverSeq) return;
      _checkAuthFailure(e);
      // Only a real "not a repo" answer clears the state; a transient
      // failure keeps the last known info so the branch toolbar stays put.
      if (e is ApiException && e.statusCode == 404) {
        _gitRepoInfo.remove(_gitCacheKey(projectId, threadId));
      } else {
        debugLogFailure('gitRefresh.repoStatus', e);
      }
    }
    notifyListeners();
  }
}
