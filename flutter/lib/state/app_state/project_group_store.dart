part of 'package:devinorium_frontend/state/app_state.dart';

/// Sentinel [AppStateBase.selectedProjectGroupId] value that filters the
/// sidebar to projects with no group. `null` still means "All" — group ids
/// are autoincremented from 1, so -1 can never collide.
const int kUncategorizedProjectGroupId = -1;

/// Project groups: named buckets that filter the sidebar project list.
/// `null` selection means "All" — every project is shown — while the
/// [kUncategorizedProjectGroupId] sentinel shows only ungrouped projects.
mixin ProjectGroupStore on AppStateBase {
  @override
  List<ProjectGroup> _projectGroups = [];
  @override
  int? _selectedProjectGroupId = kUncategorizedProjectGroupId;
  @override
  int? _groupAssignProjectId;
  @override
  int? _renameProjectGroupId;
  @override
  bool _projectGroupsUnsupported = false;
  @override
  bool _newGroupFromManage = false;
  @override
  Future<void>? _allProjectsLoad;

  @override
  List<ProjectGroup> get projectGroups => _projectGroups;
  @override
  int? get selectedProjectGroupId => _selectedProjectGroupId;
  @override
  int? get groupAssignProjectId => _groupAssignProjectId;
  @override
  int? get renameProjectGroupId => _renameProjectGroupId;
  @override
  bool get projectGroupsUnsupported => _projectGroupsUnsupported;

  @override
  Future<void> loadProjectGroups({Future<void>? mergeAfter}) async {
    if (_authRequired) return;
    final gen = _serverSeq;
    try {
      final groups = await api.listProjectGroups();
      if (gen != _serverSeq) return;
      _projectGroups = groups;
      if (_selectedProjectGroupId != null &&
          _selectedProjectGroupId != kUncategorizedProjectGroupId &&
          !_projectGroups.any((g) => g.id == _selectedProjectGroupId)) {
        _selectedProjectGroupId = null;
      }
      _projectGroupsUnsupported = false;
    } on ApiException catch (e) {
      if (gen != _serverSeq) return;
      // A non-JSON 404 means the route itself is missing: this backend
      // predates project groups, so hide the UI instead of erroring.
      if (e.statusCode == 404 && e.data == null) {
        _projectGroupsUnsupported = true;
        _projectGroups = [];
        _selectedProjectGroupId = kUncategorizedProjectGroupId;
      } else {
        debugLogFailure('projectGroups.load', e);
      }
    } catch (e) {
      if (gen != _serverSeq) return;
      debugLogFailure('projectGroups.load', e);
    }
    // Any active filter — a group or the uncategorized default — applies
    // client-side, so it needs every project page, not just the first. A
    // backend without groups shows the full list anyway, so skip it there.
    if (_selectedProjectGroupId != null && !_projectGroupsUnsupported) {
      if (mergeAfter == null) {
        unawaited(_ensureAllProjectsLoaded());
      } else {
        unawaited(mergeAfter.then((_) => _ensureAllProjectsLoaded()));
      }
    }
    notifyListeners();
  }

  /// Filtering is client-side, so selecting a group pulls in any project
  /// pages that are not loaded yet. Concurrent callers share the in-flight
  /// page-through so awaiting this means the list really is complete.
  @override
  Future<void> _ensureAllProjectsLoaded() {
    return _allProjectsLoad ??= _loadAllProjectPages().whenComplete(
      () => _allProjectsLoad = null,
    );
  }

  Future<void> _loadAllProjectPages() async {
    // A server switch mid-page-through must not keep pulling the old
    // server's list into the reset state.
    final seq = _serverSeq;
    var stalls = 0;
    try {
      while (_projectsHasMore && _serverSeq == seq) {
        final before = _projectsOffset;
        await loadMoreProjects();
        if (_projectsOffset == before) {
          // A scroll-triggered page may still be in flight, which makes
          // loadMoreProjects a no-op; give it a moment, then retry.
          if (!_loadingMoreProjects || ++stalls > 20) break;
          await Future<void>.delayed(const Duration(milliseconds: 50));
        } else {
          stalls = 0;
        }
      }
    } catch (_) {
      // Keep whatever pages loaded; the filter just covers those.
    }
  }

  @override
  void selectProjectGroup(int? id) {
    if (_selectedProjectGroupId == id) return;
    _selectedProjectGroupId = id;
    notifyListeners();
    if (id != null) {
      unawaited(_ensureAllProjectsLoaded());
    }
  }

  @override
  void openNewProjectGroupDialog({int? projectId, bool fromManage = false}) {
    _groupAssignProjectId = projectId;
    _newGroupFromManage = fromManage;
    _dialog = DialogKind.newProjectGroup;
    _globalError = '';
    _userMenuOpen = false;
    notifyListeners();
  }

  @override
  void openManageProjectGroupsDialog() {
    _dialog = DialogKind.manageProjectGroups;
    _globalError = '';
    _userMenuOpen = false;
    notifyListeners();
    // The dialog shows per-group project counts, which need every page.
    unawaited(_ensureAllProjectsLoaded());
  }

  @override
  void openRenameProjectGroupDialog(int id, String name) {
    _renameProjectGroupId = id;
    _renameProjectId = null;
    _renameThreadId = null;
    _renameInitialName = name;
    _dialog = DialogKind.renameProjectGroup;
    _globalError = '';
    _userMenuOpen = false;
    notifyListeners();
  }

  @override
  Future<void> createProjectGroup(String name) async {
    _globalError = '';
    notifyListeners();
    final gen = _serverSeq;
    try {
      final assignId = _groupAssignProjectId;
      final group = await api.createProjectGroup(
        name: name,
        projectIds: assignId == null ? null : [assignId],
      );
      if (gen != _serverSeq) return;
      _projectGroups = [..._projectGroups, group];
      if (assignId != null) {
        _replaceProjectGroupId(assignId, group.id);
      }
      _groupAssignProjectId = null;
      _dialog = _newGroupFromManage
          ? DialogKind.manageProjectGroups
          : DialogKind.none;
      _newGroupFromManage = false;
      notifyListeners();
    } catch (e) {
      if (gen != _serverSeq) return;
      _globalError = '$e';
      notifyListeners();
    }
  }

  @override
  Future<void> renameProjectGroup(int id, String name) async {
    _globalError = '';
    notifyListeners();
    final gen = _serverSeq;
    try {
      final trimmed = name.trim();
      await api.renameProjectGroup(id, trimmed);
      if (gen != _serverSeq) return;
      final index = _projectGroups.indexWhere((g) => g.id == id);
      if (index >= 0) {
        _projectGroups = [..._projectGroups];
        _projectGroups[index] = _projectGroups[index].copyWith(name: trimmed);
      }
      _renameProjectGroupId = null;
      _dialog = DialogKind.manageProjectGroups;
      _globalError = '';
      notifyListeners();
    } catch (e) {
      if (gen != _serverSeq) return;
      _globalError = '$e';
      notifyListeners();
    }
  }

  @override
  Future<void> deleteProjectGroup(int id) async {
    _globalError = '';
    notifyListeners();
    final gen = _serverSeq;
    try {
      await api.deleteProjectGroup(id);
      if (gen != _serverSeq) return;
      _projectGroups = _projectGroups.where((g) => g.id != id).toList();
      if (_selectedProjectGroupId == id) {
        _selectedProjectGroupId = null;
      }
      for (var i = 0; i < _projects.length; i++) {
        if (_projects[i].groupId == id) {
          _projects[i] = _projects[i].copyWith(groupId: null);
        }
      }
      _projects = [..._projects];
      _globalError = '';
      notifyListeners();
    } catch (e) {
      if (gen != _serverSeq) return;
      _globalError = '$e';
      notifyListeners();
    }
  }

  @override
  Future<void> setProjectGroup(int projectId, int? groupId) async {
    _globalError = '';
    notifyListeners();
    final gen = _serverSeq;
    try {
      final updated = await api.setProjectGroup(projectId, groupId);
      if (gen != _serverSeq) return;
      final index = _projects.indexWhere((p) => p.id == projectId);
      if (index >= 0) {
        _projects = [..._projects];
        _projects[index] = updated;
      }
      notifyListeners();
    } catch (e) {
      if (gen != _serverSeq) return;
      _globalError = '$e';
      notifyListeners();
    }
  }

  void _replaceProjectGroupId(int projectId, int? groupId) {
    final index = _projects.indexWhere((p) => p.id == projectId);
    if (index >= 0) {
      _projects = [..._projects];
      _projects[index] = _projects[index].copyWith(groupId: groupId);
    }
  }
}
