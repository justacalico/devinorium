part of '../sidebar.dart';

/// Main list of projects, or the open project's threads.
class _ProjectThreadList extends StatefulWidget {
  final String searchQuery;
  final _ThreadStatusFilter statusFilter;
  final ValueChanged<_ThreadStatusFilter> onStatusFilterChanged;
  final int? openProjectId;
  final ValueChanged<int> onOpenProject;
  final VoidCallback onBack;

  const _ProjectThreadList({
    this.searchQuery = '',
    this.statusFilter = _ThreadStatusFilter.all,
    required this.onStatusFilterChanged,
    this.openProjectId,
    required this.onOpenProject,
    required this.onBack,
  });

  @override
  State<_ProjectThreadList> createState() => _ProjectThreadListState();
}

class _ProjectThreadListState extends State<_ProjectThreadList> {
  Timer? _pollTimer;
  final ScrollController _projectScroll = ScrollController();
  final ScrollController _threadScroll = ScrollController();
  static const _loadMoreThreshold = 200.0;

  /// Last opened project, kept so the thread pane can slide out after close.
  Project? _slideProject;
  List<Thread> _slideThreads = const [];
  String? _slideActiveId;
  bool _slideEmptyIsFilter = false;

  @override
  void initState() {
    super.initState();
    _projectScroll.addListener(_onProjectScroll);
    _threadScroll.addListener(_onThreadScroll);
    _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) context.read<AppState>().refreshRunningThreads();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AppState>().refreshRunningThreads();
    });
    _scheduleProjectThreadLoad(widget.openProjectId);
  }

  @override
  void didUpdateWidget(_ProjectThreadList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openProjectId != oldWidget.openProjectId) {
      if (widget.openProjectId != null && _threadScroll.hasClients) {
        _threadScroll.jumpTo(0);
      }
      _scheduleProjectThreadLoad(widget.openProjectId);
    }
  }

  void _scheduleProjectThreadLoad(int? projectId) {
    if (projectId == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.openProjectId != projectId) return;
      context.read<AppState>().loadMoreProjectThreads(projectId);
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _projectScroll.removeListener(_onProjectScroll);
    _threadScroll.removeListener(_onThreadScroll);
    _projectScroll.dispose();
    _threadScroll.dispose();
    super.dispose();
  }

  void _onProjectScroll() {
    if (!_projectScroll.hasClients) return;
    final state = context.read<AppState>();
    final pos = _projectScroll.position;
    if (state.hasMoreProjects &&
        !state.isLoadingMoreProjects &&
        pos.pixels >= pos.maxScrollExtent - _loadMoreThreshold) {
      state.loadMoreProjects();
    }
  }

  void _onThreadScroll() {
    if (!_threadScroll.hasClients) return;
    final projectId = widget.openProjectId;
    if (projectId == null) return;
    final state = context.read<AppState>();
    final pos = _threadScroll.position;
    if (state.hasMoreProjectThreads(projectId) &&
        !state.isLoadingMoreProjectThreads(projectId) &&
        pos.pixels >= pos.maxScrollExtent - _loadMoreThreshold) {
      state.loadMoreProjectThreads(projectId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = widget.searchQuery.trim().toLowerCase();
    final state = context.read<AppState>();

    return Selector<
      AppState,
      ({
        List<Project> projects,
        List<Thread> threads,
        String? activeThreadId,
        bool hasMoreProjects,
        bool isLoadingMoreProjects,
        int? selectedGroupId,
        List<ProjectGroup> groups,
        String statusDigest,
      })
    >(
      selector: (_, s) => (
        projects: s.projects,
        threads: s.threads,
        activeThreadId: s.activeThreadId,
        hasMoreProjects: s.hasMoreProjects,
        isLoadingMoreProjects: s.isLoadingMoreProjects,
        selectedGroupId: s.selectedProjectGroupId,
        groups: s.projectGroups,
        // The thread list keeps the same identity across run-status
        // events; the digest forces a rebuild when a tile's status flips
        // so an active filter drops or picks up the thread.
        statusDigest: widget.statusFilter == _ThreadStatusFilter.all
            ? ''
            : s.threads
                  .map((t) => '${t.id}:${_threadTag(s, t) ?? ''}')
                  .join('|'),
      ),
      builder: (context, model, _) {
        final selectedGroupId = model.selectedGroupId;
        final groupId =
            selectedGroupId == kUncategorizedProjectGroupId ||
                model.groups.any((g) => g.id == selectedGroupId)
            ? selectedGroupId
            : null;
        final projects = groupId == null
            ? model.projects
            : groupId == kUncategorizedProjectGroupId
            ? model.projects.where((p) => p.groupId == null).toList()
            : model.projects.where((p) => p.groupId == groupId).toList();
        final threads = model.threads;
        final activeThreadId = model.activeThreadId;

        final threadsByProject = <int, List<Thread>>{};
        for (final t in threads) {
          if (t.projectId != 0) {
            threadsByProject.putIfAbsent(t.projectId, () => []).add(t);
          }
        }
        for (final list in threadsByProject.values) {
          list.sort((a, b) {
            if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
            return b.updatedAt.compareTo(a.updatedAt);
          });
        }

        final statusFiltering = widget.statusFilter != _ThreadStatusFilter.all;
        if (statusFiltering) {
          for (final list in threadsByProject.values) {
            list.retainWhere(
              (t) => _matchesStatusFilter(
                _threadTag(state, t),
                widget.statusFilter,
              ),
            );
          }
          threadsByProject.removeWhere((_, list) => list.isEmpty);
        }

        final openId = widget.openProjectId;
        Project? openProject;
        if (openId != null) {
          for (final project in model.projects) {
            if (project.id == openId) {
              openProject = project;
              break;
            }
          }
        }
        if (openProject != null) {
          _slideProject = openProject;
          _slideThreads = _threadsForProject(
            threadsByProject[openProject.id] ?? const [],
            query,
          );
          _slideActiveId = activeThreadId;
          _slideEmptyIsFilter = query.isNotEmpty || statusFiltering;
        }

        return _SidebarDrillSlide(
          inProject: openProject != null,
          projects: _projectsPane(
            context: context,
            state: state,
            projects: projects,
            allProjects: model.projects,
            groupId: groupId,
            threadsByProject: threadsByProject,
            query: query,
            statusFiltering: statusFiltering,
            hasMoreProjects: model.hasMoreProjects,
            isLoadingMoreProjects: model.isLoadingMoreProjects,
          ),
          threads: _slideProject == null
              ? const SizedBox.expand()
              : _threadsPane(
                  project: _slideProject!,
                  threads: _slideThreads,
                  activeThreadId: _slideActiveId,
                  emptyIsFilter: _slideEmptyIsFilter,
                ),
        );
      },
    );
  }

  Widget _projectsPane({
    required BuildContext context,
    required AppState state,
    required List<Project> projects,
    required List<Project> allProjects,
    required int? groupId,
    required Map<int, List<Thread>> threadsByProject,
    required String query,
    required bool statusFiltering,
    required bool hasMoreProjects,
    required bool isLoadingMoreProjects,
  }) {
    final Widget body;
    if (projects.isEmpty) {
      if (groupId != null && allProjects.isNotEmpty) {
        body = _EmptyGroup(
          message: groupId == kUncategorizedProjectGroupId
              ? l10n(context).uncategorizedEmpty
              : l10n(context).groupEmpty,
        );
      } else {
        body = const _NoProjects();
      }
    } else {
      var visibleProjects = _filterProjects(projects, threadsByProject, query);
      if (statusFiltering) {
        visibleProjects = visibleProjects
            .where((p) => threadsByProject.containsKey(p.id))
            .toList();
      }
      if (visibleProjects.isEmpty) {
        body = const _NoSearchResults();
      } else {
        body = Column(
          children: [
            Expanded(
              child: ReorderableListView.builder(
                scrollController: _projectScroll,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                buildDefaultDragHandles: false,
                onReorderItem: _onReorder,
                itemCount: visibleProjects.length,
                itemBuilder: (context, index) {
                  final p = visibleProjects[index];
                  return _ProjectTile(
                    key: ValueKey(p.id),
                    index: index,
                    project: p,
                    onOpen: () => widget.onOpenProject(p.id),
                    onNewThread: () {
                      state.closeSidebar();
                      state.createNewThread(projectId: p.id);
                    },
                    reorderEnabled:
                        query.isEmpty && groupId == null && !statusFiltering,
                  );
                },
              ),
            ),
            if (query.isEmpty && (hasMoreProjects || isLoadingMoreProjects))
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                child: isLoadingMoreProjects
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : TextButton(
                        onPressed: () => state.loadMoreProjects(),
                        child: Text(l10n(context).loadMore),
                      ),
              ),
          ],
        );
      }
    }

    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerLowest,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _projectsToolbar(),
          _ProjectsHeader(),
          Expanded(child: body),
        ],
      ),
    );
  }

  Widget _threadsPane({
    required Project project,
    required List<Thread> threads,
    required String? activeThreadId,
    required bool emptyIsFilter,
  }) {
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerLowest,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _threadsToolbar(),
          _ThreadsHeader(projectId: project.id, projectName: project.name),
          Expanded(
            child: _OpenProjectThreads(
              project: project,
              threads: threads,
              activeThreadId: activeThreadId,
              scrollController: _threadScroll,
              emptyIsFilter: emptyIsFilter,
              onThreadTap: (id) => context.read<AppState>().openThread(id),
            ),
          ),
        ],
      ),
    );
  }

  Widget _projectsToolbar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Selector<AppState, bool>(
        selector: (_, s) => s.projectGroupsUnsupported,
        builder: (context, unsupported, _) {
          return Row(
            children: [
              if (!unsupported) ...[
                const Expanded(child: _GroupFilter()),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: _StatusFilter(
                  value: widget.statusFilter,
                  onChanged: widget.onStatusFilterChanged,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _threadsToolbar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Row(
        children: [
          _ProjectBackButton(onPressed: widget.onBack),
          const SizedBox(width: 8),
          Expanded(
            child: _StatusFilter(
              value: widget.statusFilter,
              onChanged: widget.onStatusFilterChanged,
            ),
          ),
        ],
      ),
    );
  }

  List<Thread> _threadsForProject(List<Thread> threads, String query) {
    if (query.isEmpty) return threads;
    return threads.where((t) => t.title.toLowerCase().contains(query)).toList();
  }

  List<Project> _filterProjects(
    List<Project> projects,
    Map<int, List<Thread>> threadsByProject,
    String query,
  ) {
    if (query.isEmpty) return projects;

    return projects.where((p) {
      if (p.name.toLowerCase().contains(query) ||
          p.path.toLowerCase().contains(query) ||
          (p.isRepo && p.gitBranch.toLowerCase().contains(query))) {
        return true;
      }
      final projectThreads = threadsByProject[p.id] ?? [];
      return projectThreads.any((t) => t.title.toLowerCase().contains(query));
    }).toList();
  }

  void _onReorder(int oldIndex, int newIndex) {
    final state = context.read<AppState>();
    final query = widget.searchQuery.trim().toLowerCase();
    if (query.isNotEmpty ||
        state.selectedProjectGroupId != null ||
        widget.statusFilter != _ThreadStatusFilter.all) {
      return;
    }

    final ids = state.projects.map((p) => p.id).toList();
    final moved = ids.removeAt(oldIndex);
    ids.insert(newIndex, moved);
    state.reorderProjects(ids);
  }
}

class _OpenProjectThreads extends StatelessWidget {
  final Project project;
  final List<Thread> threads;
  final String? activeThreadId;
  final ScrollController scrollController;
  final bool emptyIsFilter;
  final ValueChanged<String> onThreadTap;

  const _OpenProjectThreads({
    required this.project,
    required this.threads,
    required this.activeThreadId,
    required this.scrollController,
    required this.emptyIsFilter,
    required this.onThreadTap,
  });

  @override
  Widget build(BuildContext context) {
    return Selector<AppState, ({bool hasMore, bool isLoading})>(
      selector: (_, s) => (
        hasMore: s.hasMoreProjectThreads(project.id),
        isLoading: s.isLoadingMoreProjectThreads(project.id),
      ),
      builder: (context, status, _) {
        if (threads.isEmpty) {
          return Column(
            children: [
              Expanded(
                child: emptyIsFilter
                    ? const _NoSearchResults()
                    : const Center(child: _NoThreads()),
              ),
              if (status.hasMore)
                TextButton(
                  onPressed: status.isLoading
                      ? null
                      : () => context.read<AppState>().loadMoreProjectThreads(
                          project.id,
                        ),
                  child: status.isLoading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(l10n(context).loadMore),
                ),
            ],
          );
        }
        return ListView(
          controller: scrollController,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          children: [
            _ProjectThreadTree(
              project: project,
              threads: threads,
              activeThreadId: activeThreadId,
              onThreadTap: onThreadTap,
            ),
          ],
        );
      },
    );
  }
}

class _EmptyGroup extends StatelessWidget {
  final String message;

  const _EmptyGroup({required this.message});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _NoSearchResults extends StatelessWidget {
  const _NoSearchResults();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          l.noSearchResults,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
