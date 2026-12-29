part of '../sidebar.dart';

class _ProjectTile extends StatelessWidget {
  final int index;
  final Project project;
  final VoidCallback onOpen;
  final VoidCallback? onNewThread;
  final bool reorderEnabled;

  const _ProjectTile({
    super.key,
    required this.index,
    required this.project,
    required this.onOpen,
    this.onNewThread,
    this.reorderEnabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = _projectColor(project.name);
    final machineName = project.nodeId == null
        ? null
        : context.select<AppState, String?>((s) {
            for (final machine in s.federationNodes) {
              if (machine.id == project.nodeId) return machine.name;
            }
            return null;
          });
    final machineLabel = project.nodeId == null
        ? null
        : (machineName ?? l10n(context).machineOffline);
    final locationLabel = project.isRepo && project.gitBranch.isNotEmpty
        ? project.gitBranch
        : project.path;
    final subtitleLabel = machineLabel == null
        ? locationLabel
        : '$machineLabel · $locationLabel';

    final tile = Material(
      color: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(8),
          ),
          alignment: Alignment.center,
          child: _ProjectIcon(project: project),
        ),
        title: Tooltip(
          message: machineLabel == null
              ? project.path
              : '$machineLabel · ${project.path}',
          // The default long-press trigger would win the gesture arena
          // over the delayed reorder drag. Hover still shows the tooltip.
          triggerMode: TooltipTriggerMode.manual,
          child: Text(
            project.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        subtitle: Row(
          children: [
            if (machineLabel != null) ...[
              Icon(
                Icons.computer_outlined,
                size: 12,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                subtitleLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (onNewThread != null)
              IconButton(
                tooltip: l10n(context).newThreadIn(project.name),
                icon: Icon(
                  Icons.add,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                onPressed: onNewThread,
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.all(4),
              ),
            _ProjectOptionsMenu(project: project),
          ],
        ),
        dense: true,
        visualDensity: VisualDensity.compact,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        horizontalTitleGap: 8,
        minLeadingWidth: 0,
        minVerticalPadding: 0,
        onTap: onOpen,
      ),
    );

    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOut,
      margin: const EdgeInsets.symmetric(vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: project.pinned
            ? Border(
                left: BorderSide(color: theme.colorScheme.primary, width: 3),
              )
            : null,
      ),
      child: ReorderableDelayedDragStartListener(
        index: index,
        enabled: reorderEnabled,
        child: tile,
      ),
    );
  }
}

enum _SmartThreadSection { needsReview, recent }

_SmartThreadSection _smartThreadSection(AppState state, Thread thread) {
  final tag = _threadTag(state, thread);
  if (thread.id == state.heldReviewThreadId ||
      (thread.unread && isReviewStatusTag(tag))) {
    return _SmartThreadSection.needsReview;
  }
  return _SmartThreadSection.recent;
}

String _smartThreadSectionLabel(
  AppLocalizations l,
  _SmartThreadSection section,
) {
  return switch (section) {
    _SmartThreadSection.needsReview => l.threadSectionNeedsReview,
    _SmartThreadSection.recent => l.threadSectionRecent,
  };
}

Color _smartThreadSectionColor(ThemeData theme, _SmartThreadSection section) {
  return switch (section) {
    _SmartThreadSection.needsReview => threadStatusStyle(
      theme,
      'needs approval',
    ).color,
    _SmartThreadSection.recent => theme.colorScheme.onSurfaceVariant,
  };
}

class _ThreadSectionHeader extends StatelessWidget {
  final _SmartThreadSection section;
  final int count;
  final bool first;

  const _ThreadSectionHeader({
    required this.section,
    required this.count,
    this.first = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = _smartThreadSectionColor(theme, section);

    return Padding(
      key: Key('thread_section_${section.name}'),
      padding: EdgeInsets.fromLTRB(4, first ? 2 : 10, 4, 5),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            _smartThreadSectionLabel(l10n(context), section).toUpperCase(),
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(width: 7),
          Text(
            '$count',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProjectThreadTree extends StatelessWidget {
  final Project project;
  final List<Thread> threads;
  final String? activeThreadId;
  final ValueChanged<String> onThreadTap;

  const _ProjectThreadTree({
    required this.project,
    required this.threads,
    this.activeThreadId,
    required this.onThreadTap,
  });

  @override
  Widget build(BuildContext context) {
    return Selector<AppState, ({bool hasMore, bool isLoading})>(
      selector: (_, state) => (
        hasMore: state.hasMoreProjectThreads(project.id),
        isLoading: state.isLoadingMoreProjectThreads(project.id),
      ),
      builder: (context, status, _) {
        if (threads.isEmpty && !status.hasMore) {
          return const SizedBox.shrink();
        }
        return _ThreadList(
          project: project,
          threads: threads,
          activeThreadId: activeThreadId,
          status: status,
          onThreadTap: onThreadTap,
        );
      },
    );
  }
}

class _ThreadList extends StatelessWidget {
  final Project project;
  final List<Thread> threads;
  final String? activeThreadId;
  final ({bool hasMore, bool isLoading}) status;
  final ValueChanged<String> onThreadTap;

  const _ThreadList({
    required this.project,
    required this.threads,
    this.activeThreadId,
    required this.status,
    required this.onThreadTap,
  });

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    final grouped = <_SmartThreadSection, List<Thread>>{
      for (final section in _SmartThreadSection.values) section: [],
    };
    for (final thread in threads) {
      grouped[_smartThreadSection(state, thread)]!.add(thread);
    }

    final children = <Widget>[];
    var firstSection = true;
    for (final section in _SmartThreadSection.values) {
      final sectionThreads = grouped[section]!;
      if (sectionThreads.isEmpty) continue;
      children.add(
        _ThreadSectionHeader(
          section: section,
          count: sectionThreads.length,
          first: firstSection,
        ),
      );
      firstSection = false;
      for (final thread in sectionThreads) {
        children.add(
          _ThreadTile(
            key: ValueKey(thread.id),
            thread: thread,
            isActive: activeThreadId == thread.id,
            onTap: () => onThreadTap(thread.id),
            onDelete: () => state.deleteThread(thread.id),
          ),
        );
      }
    }
    if (status.hasMore) {
      children.add(
        TextButton(
          onPressed: status.isLoading
              ? null
              : () => state.loadMoreProjectThreads(project.id),
          child: status.isLoading
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l10n(context).loadMore),
        ),
      );
    }

    return Column(mainAxisSize: MainAxisSize.min, children: children);
  }
}

class _ProjectOptionsMenu extends StatelessWidget {
  final Project project;

  const _ProjectOptionsMenu({required this.project});

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    final theme = Theme.of(context);
    final l = l10n(context);

    return MenuAnchor(
      onClose: () => _clearMenuFocus(context),
      menuChildren: [
        MenuItemButton(
          leadingIcon: Icon(
            project.pinned ? Icons.push_pin_outlined : Icons.push_pin,
            size: 18,
            color: theme.colorScheme.primary,
          ),
          child: Text(project.pinned ? l.unpin : l.pin),
          onPressed: () => state.pinProject(project.id, !project.pinned),
        ),
        Selector<AppState, ({List<ProjectGroup> groups, bool unsupported})>(
          selector: (_, s) => (
            groups: s.projectGroups,
            unsupported: s.projectGroupsUnsupported,
          ),
          builder: (context, model, _) {
            if (model.unsupported) {
              return const SizedBox.shrink();
            }
            final groups = model.groups;
            return SubmenuButton(
              leadingIcon: Icon(
                Icons.folder_outlined,
                size: 18,
                color: theme.colorScheme.onSurface,
              ),
              menuChildren: [
                MenuItemButton(
                  trailingIcon: project.groupId == null
                      ? const Icon(Icons.check, size: 18)
                      : null,
                  onPressed: project.groupId == null
                      ? null
                      : () => state.setProjectGroup(project.id, null),
                  child: Text(l.noGroup),
                ),
                for (final g in groups)
                  MenuItemButton(
                    trailingIcon: project.groupId == g.id
                        ? const Icon(Icons.check, size: 18)
                        : null,
                    onPressed: project.groupId == g.id
                        ? null
                        : () => state.setProjectGroup(project.id, g.id),
                    child: Text(
                      g.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                const Divider(height: 1),
                MenuItemButton(
                  leadingIcon: const Icon(Icons.add, size: 18),
                  onPressed: () =>
                      state.openNewProjectGroupDialog(projectId: project.id),
                  child: Text(l.newGroup),
                ),
              ],
              child: Text(l.projectGroupMenu),
            );
          },
        ),
        MenuItemButton(
          leadingIcon: Icon(
            Icons.edit_outlined,
            size: 18,
            color: theme.colorScheme.onSurface,
          ),
          child: Text(l.rename),
          onPressed: () =>
              state.openRenameProjectDialog(project.id, project.name),
        ),
        MenuItemButton(
          leadingIcon: Icon(
            Icons.delete_outline,
            size: 18,
            color: theme.colorScheme.error,
          ),
          child: Text(l.deleteProject),
          onPressed: () async {
            if (HardwareKeyboard.instance.isShiftPressed ||
                await _confirm(
                  context,
                  l10n(context).deleteProjectConfirm(project.name),
                )) {
              state.deleteProject(project.id);
            }
          },
        ),
      ],
      builder: (context, controller, child) {
        return IconButton(
          tooltip: l.options,
          icon: Icon(
            Icons.more_vert,
            size: 18,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          onPressed: () {
            if (controller.isOpen) {
              controller.close();
            } else {
              controller.open();
            }
          },
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.all(4),
        );
      },
    );
  }
}
