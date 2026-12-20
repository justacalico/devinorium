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
          message: project.path,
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
        subtitle: project.isRepo && project.gitBranch.isNotEmpty
            ? Text(
                project.gitBranch,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              )
            : Text(
                project.path,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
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
            Icon(
              Icons.chevron_right,
              size: 18,
              color: theme.colorScheme.onSurfaceVariant,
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

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ...threads.map(
          (t) => _ThreadTile(
            key: ValueKey(t.id),
            thread: t,
            isActive: activeThreadId == t.id,
            onTap: () => onThreadTap(t.id),
            onDelete: () => state.deleteThread(t.id),
          ),
        ),
        if (status.hasMore)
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
      ],
    );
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
