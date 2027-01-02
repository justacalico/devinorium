part of '../sidebar.dart';

class _ThreadTile extends StatefulWidget {
  final Thread thread;
  final bool isActive;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _ThreadTile({
    super.key,
    required this.thread,
    required this.isActive,
    required this.onTap,
    required this.onDelete,
  });

  @override
  State<_ThreadTile> createState() => _ThreadTileState();
}

class _ThreadTileState extends State<_ThreadTile>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<Offset> _slide;
  bool _deleting = false;
  bool _pendingDelete = false;
  bool _hovered = false;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _slide = Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(-1.0, 0.0),
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
    _controller.addStatusListener(_onStatus);
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted) {
      _pendingDelete = false;
      widget.onDelete();
    }
  }

  @override
  void dispose() {
    if (_pendingDelete) widget.onDelete();
    _controller.dispose();
    super.dispose();
  }

  void _delete() {
    if (_deleting || !mounted) return;
    setState(() => _deleting = true);
    _pendingDelete = true;
    _controller.forward();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l = l10n(context);
    final time = _timeAgo(widget.thread.updatedAt, l);
    final dockStore = context.read<ThreadDockStore?>();

    final tile =
        Selector<
          AppState,
          ({Color? dotColor, String? dotLabel, bool isRunning})
        >(
          selector: (_, state) {
            final s = _threadStatus(context, state, widget.thread);
            return (
              dotColor: s?.color,
              dotLabel: s?.label,
              isRunning: state.runningThreadIds.contains(widget.thread.id),
            );
          },
          builder: (context, model, _) {
            final status = model.dotColor != null && model.dotLabel != null
                ? (color: model.dotColor!, label: model.dotLabel!)
                : null;
            final showActions = _hovered || _focused || widget.isActive;
            final borderColor = widget.isActive
                ? scheme.primary
                : scheme.outlineVariant.withValues(alpha: 0.55);

            return SlideTransition(
              position: _slide,
              transformHitTests: false,
              child: MouseRegion(
                onEnter: (_) => setState(() => _hovered = true),
                onExit: (_) => setState(() => _hovered = false),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 4),
                  decoration: BoxDecoration(
                    color: widget.isActive
                        ? scheme.primaryContainer.withValues(alpha: 0.14)
                        : scheme.surfaceContainer.withValues(alpha: 0.48),
                    border: Border.all(
                      color: borderColor,
                      width: widget.isActive ? 1.2 : 1,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Material(
                    color: Colors.transparent,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      children: [
                        if (widget.isActive || widget.thread.pinned)
                          Positioned(
                            key: Key('thread_accent_rail_${widget.thread.id}'),
                            left: 0,
                            top: 0,
                            bottom: 0,
                            width: 3,
                            child: ColoredBox(color: scheme.primary),
                          ),
                        Focus(
                          canRequestFocus: false,
                          onFocusChange: (focused) {
                            if (mounted) setState(() => _focused = focused);
                          },
                          child: ListTile(
                            onTap: _deleting
                                ? null
                                : () {
                                    context.read<AppState>().closeSidebar();
                                    widget.onTap();
                                  },
                            dense: true,
                            visualDensity: VisualDensity.compact,
                            minTileHeight: 0,
                            minVerticalPadding: 0,
                            contentPadding: const EdgeInsets.fromLTRB(
                              9,
                              3,
                              7,
                              2,
                            ),
                            horizontalTitleGap: 0,
                            minLeadingWidth: 0,
                            title: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(top: 5),
                                  child: _StatusDot(status: status),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: _ThreadTitle(
                                              thread: widget.thread,
                                              status: status,
                                              isActive: widget.isActive,
                                            ),
                                          ),
                                          if (model.isRunning)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                left: 6,
                                              ),
                                              child: SizedBox(
                                                width: 12,
                                                height: 12,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color: scheme.primary,
                                                    ),
                                              ),
                                            ),
                                          if (time.isNotEmpty)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                left: 8,
                                              ),
                                              child: Text(
                                                time,
                                                maxLines: 1,
                                                style: theme
                                                    .textTheme
                                                    .labelSmall
                                                    ?.copyWith(
                                                      color: scheme
                                                          .onSurfaceVariant,
                                                      height: 1.15,
                                                    ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: _ThreadBranchLabel(
                                              thread: widget.thread,
                                            ),
                                          ),
                                          _ThreadWorktreeBadge(
                                            thread: widget.thread,
                                          ),
                                          _ThreadMrBadge(
                                            thread: widget.thread,
                                            isActive: widget.isActive,
                                          ),
                                          ExcludeFocus(
                                            excluding: !showActions,
                                            child: IgnorePointer(
                                              ignoring: !showActions,
                                              child: AnimatedOpacity(
                                                opacity: showActions ? 1 : 0,
                                                duration: const Duration(
                                                  milliseconds: 120,
                                                ),
                                                child: _ThreadOptionsMenu(
                                                  thread: widget.thread,
                                                  isDeleting: _deleting,
                                                  onDelete: _delete,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );

    // Horizontal drags carry the thread to the composer as a reference; the
    // enclosing list keeps vertical scroll.
    return WindowDragStarter<ThreadDrag>(
      payload: WindowDragPayload.thread(
        id: widget.thread.id,
        title: widget.thread.title,
        source: ThreadDragSource.sidebar,
      ),
      data: ThreadDrag(thread: widget.thread, source: ThreadDragSource.sidebar),
      affinity: Axis.horizontal,
      // On narrow screens the sidebar is a slide-over covering the composer;
      // sliding it closed exposes the drop target while the drag continues.
      onDragStarted: () {
        dockStore?.setDraggedThread(widget.thread.id);
        context.read<AppState>().closeSidebar();
      },
      onDragEnd: () => dockStore?.setDraggedThread(null),
      feedback: Opacity(
        opacity: 0.85,
        child: Material(
          color: Colors.transparent,
          child: Chip(
            avatar: const Icon(Icons.chat_bubble_outline, size: 16),
            label: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 240),
              child: Text(
                widget.thread.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            visualDensity: VisualDensity.compact,
            backgroundColor: theme.colorScheme.surfaceContainerHigh,
            side: BorderSide(color: theme.colorScheme.primary),
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.45, child: tile),
      child: tile,
    );
  }
}

class _StatusDot extends StatelessWidget {
  final ({Color color, String label})? status;

  const _StatusDot({this.status});

  @override
  Widget build(BuildContext context) {
    final color =
        status?.color ??
        Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.35);
    final dot = Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
    if (status == null) return dot;
    return Tooltip(message: status!.label, child: dot);
  }
}

class _ThreadWorktreeBadge extends StatelessWidget {
  final Thread thread;

  const _ThreadWorktreeBadge({required this.thread});

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final theme = Theme.of(context);
    if (thread.worktreeState == 'deleted') {
      return Padding(
        padding: const EdgeInsets.only(right: 4),
        child: Tooltip(
          message: l.worktreeRemoved,
          child: Container(
            key: Key('thread_worktree_removed_${thread.id}'),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: theme.colorScheme.secondaryContainer.withValues(
                alpha: 0.55,
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              l.worktreeRemoved,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSecondaryContainer,
              ),
            ),
          ),
        ),
      );
    }
    final warning = thread.worktreeCleanupWarning;
    if (warning == null) return const SizedBox.shrink();
    final message = warning == 'dirty'
        ? l.worktreeDirtyWarning
        : l.worktreeUnpushedWarning;
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Tooltip(
        message: message,
        child: Icon(
          key: Key('thread_worktree_warning_${thread.id}'),
          Icons.warning_amber_rounded,
          size: 15,
          color: theme.colorScheme.error,
        ),
      ),
    );
  }
}

class _ThreadMrBadge extends StatelessWidget {
  final Thread thread;
  final bool isActive;

  const _ThreadMrBadge({required this.thread, required this.isActive});

  @override
  Widget build(BuildContext context) {
    if (thread.linkedMr == null && !isActive) {
      return const SizedBox.shrink();
    }

    return Selector<AppState, MergeRequestLink?>(
      selector: (_, state) => isActive && state.activeThreadId == thread.id
          ? state.linkedMergeRequest
          : null,
      builder: (context, live, _) {
        final ref = thread.linkedMr;
        if (ref == null && live == null) {
          return const SizedBox.shrink();
        }
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _MrChipBody(ref: ref, live: live),
            const SizedBox(width: 4),
          ],
        );
      },
    );
  }
}

class _MrChipBody extends StatelessWidget {
  final LinkedMergeRequestRef? ref;
  final MergeRequestLink? live;

  const _MrChipBody({this.ref, this.live});

  @override
  Widget build(BuildContext context) {
    final iid = live?.iid ?? ref?.iid ?? 0;
    final url = live?.webUrl ?? ref?.webUrl ?? '';
    if (iid == 0 || url.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final label = '!$iid';
    final isDraft = live?.draft ?? false;
    final state = live?.state ?? '';

    final ({Color fg, Color bg}) style = switch (state) {
      _ when isDraft => (
        fg: colorScheme.error,
        bg: colorScheme.errorContainer.withValues(alpha: 0.3),
      ),
      'merged' => (
        fg: colorScheme.tertiary,
        bg: colorScheme.tertiaryContainer.withValues(alpha: 0.3),
      ),
      'closed' => (
        fg: colorScheme.error,
        bg: colorScheme.errorContainer.withValues(alpha: 0.3),
      ),
      'opened' || 'open' => (
        fg: colorScheme.primary,
        bg: colorScheme.primaryContainer.withValues(alpha: 0.3),
      ),
      _ => (
        fg: colorScheme.secondary,
        bg: colorScheme.secondaryContainer.withValues(alpha: 0.5),
      ),
    };

    final title = live?.title;
    final source = live?.sourceBranch;
    final target = live?.targetBranch;
    final parts = [label];
    if (title != null && title.isNotEmpty) parts.add(title);
    if (source != null &&
        source.isNotEmpty &&
        target != null &&
        target.isNotEmpty) {
      parts.add('$source → $target');
    }
    parts.add(url);
    final tooltip = parts.join(' · ');

    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => context.read<AppState>().openLink(url),
        onLongPress: () async {
          await Clipboard.setData(ClipboardData(text: url));
          if (context.mounted) {
            showAppMessage(
              context,
              l10n(context).copiedToClipboard,
              kind: MessageKind.success,
              duration: const Duration(seconds: 1),
            );
          }
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          decoration: BoxDecoration(
            color: style.bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: style.fg.withValues(alpha: 0.4)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.merge,
                size: 11,
                color: style.fg,
                semanticLabel: '${l10n(context).mergeRequest} $iid',
              ),
              const SizedBox(width: 2),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: style.fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ThreadTitle extends StatelessWidget {
  final Thread thread;
  final ({Color color, String label})? status;
  final bool isActive;

  const _ThreadTitle({
    required this.thread,
    this.status,
    required this.isActive,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final providers = context.select<AppState, List<ProviderInfo>>(
      (state) => state.providers,
    );
    final threadProvider = providerInfoFor(providers, thread.providerId);

    return Row(
      mainAxisSize: MainAxisSize.max,
      children: [
        ProviderIcon(
          providerId: thread.providerId,
          driver: threadProvider?.driver,
          icon: threadProvider?.icon,
          accentColor: threadProvider?.accentColor,
          size: 14,
          semanticLabel: providerDisplayName(providers, thread.providerId),
        ),
        const SizedBox(width: 5),
        if (thread.orchestration != null) ...[
          Tooltip(
            message: l10n(context).delegatedThread,
            child: Icon(
              Icons.account_tree_outlined,
              size: 14,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 4),
        ],
        if (status != null) ...[
          Text(
            status!.label,
            maxLines: 1,
            style: theme.textTheme.labelSmall?.copyWith(
              color: status!.color,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 5),
        ],
        Expanded(
          child: Text(
            thread.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: (isActive || thread.pinned)
                  ? FontWeight.w600
                  : FontWeight.w500,
              height: 1.15,
            ),
          ),
        ),
      ],
    );
  }
}

class _ThreadBranchLabel extends StatelessWidget {
  final Thread thread;

  const _ThreadBranchLabel({required this.thread});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    final worktreeName = thread.worktreeName;
    final branch = thread.branch;
    final name =
        worktreeName ??
        (branch?.isNotEmpty == true ? branch! : null) ??
        l10n(context).threadBranchUnassigned;
    final tooltip = worktreeName != null
        ? _worktreeTooltip(thread, worktreeName)
        : branch?.isNotEmpty == true
        ? branch!
        : name;

    return Tooltip(
      message: tooltip,
      child: Row(
        mainAxisSize: MainAxisSize.max,
        children: [
          Icon(Icons.fork_right, size: 12, color: color),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: color,
                fontWeight: FontWeight.w500,
                height: 1.15,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _deleteWorktree(BuildContext context, Thread thread) async {
  final state = context.read<AppState>();
  final l = l10n(context);
  final unsafe = thread.worktreeCleanupWarning != null;
  final confirmed = await _confirm(
    context,
    unsafe ? l.deleteWorktreeUnsafeConfirm : l.deleteWorktreeConfirm,
  );
  if (!confirmed || !context.mounted) return;
  var deleted = await state.deleteThreadWorktree(thread.id, force: unsafe);
  if (!context.mounted) return;
  if (!deleted && !unsafe) {
    final current = state.threads.where((t) => t.id == thread.id).firstOrNull;
    if (current?.worktreeCleanupWarning != null) {
      final retry = await _confirm(context, l.deleteWorktreeUnsafeConfirm);
      if (!context.mounted) return;
      if (retry) {
        deleted = await state.deleteThreadWorktree(thread.id, force: true);
      }
    }
  }
  if (!context.mounted) return;
  if (!deleted && state.globalError.isNotEmpty) {
    showAppMessage(context, state.globalError, kind: MessageKind.error);
  }
}

Future<void> _shareAndCopy(BuildContext context, Thread thread) async {
  final state = context.read<AppState>();
  final existing = thread.shareId;
  // An existing share copies its live URL only; re-publishing newer
  // messages requires an explicit Stop sharing + Share round trip.
  final url = existing != null
      ? await state.api.shareUrl(existing)
      : await state.shareThread(thread.id);
  if (!context.mounted) return;
  if (url == null) {
    if (state.globalError.isNotEmpty) {
      showAppMessage(context, state.globalError, kind: MessageKind.error);
    }
    return;
  }
  await Clipboard.setData(ClipboardData(text: url));
  if (!context.mounted) return;
  showAppMessage(
    context,
    l10n(context).shareLinkCopied,
    kind: MessageKind.success,
    duration: const Duration(seconds: 1),
  );
}

String _worktreeTooltip(Thread thread, String worktreeName) {
  if (thread.worktreePath?.isNotEmpty == true) return thread.worktreePath!;
  if (thread.branch?.isNotEmpty == true) return thread.branch!;
  return worktreeName;
}

class _ThreadOptionsMenu extends StatelessWidget {
  final Thread thread;
  final bool isDeleting;
  final VoidCallback onDelete;

  const _ThreadOptionsMenu({
    required this.thread,
    required this.isDeleting,
    required this.onDelete,
  });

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
            thread.pinned ? Icons.push_pin_outlined : Icons.push_pin,
            size: 18,
            color: theme.colorScheme.primary,
          ),
          onPressed: isDeleting
              ? null
              : () => state.pinThread(thread.id, !thread.pinned),
          child: Text(thread.pinned ? l.unpin : l.pin),
        ),
        MenuItemButton(
          leadingIcon: Icon(
            Icons.edit_outlined,
            size: 18,
            color: theme.colorScheme.onSurface,
          ),
          onPressed: isDeleting
              ? null
              : () => state.openRenameThreadDialog(thread.id, thread.title),
          child: Text(l.rename),
        ),
        if (thread.linkedMr != null)
          MenuItemButton(
            leadingIcon: Icon(
              Icons.link_off,
              size: 18,
              color: theme.colorScheme.onSurface,
            ),
            onPressed: isDeleting
                ? null
                : () => state.unlinkThreadLinkedMr(thread.id),
            child: Text(l.unlinkMergeRequest),
          )
        else
          MenuItemButton(
            leadingIcon: Icon(
              Icons.merge,
              size: 18,
              color: theme.colorScheme.primary,
            ),
            onPressed: isDeleting
                ? null
                : () async {
                    final url = await showDialog<String?>(
                      context: context,
                      builder: (_) => const LinkMergeRequestDialog(),
                    );
                    if (url != null && url.isNotEmpty) {
                      await state.setThreadLinkedMr(thread.id, url);
                      if (!context.mounted) return;
                      if (state.globalError.isNotEmpty) {
                        showAppMessage(
                          context,
                          state.globalError,
                          kind: MessageKind.error,
                        );
                      }
                    }
                  },
            child: Text(l.linkMergeRequest),
          ),
        if (thread.envMode == 'worktree' &&
            thread.worktreeState == 'active' &&
            thread.worktreePath?.isNotEmpty == true)
          MenuItemButton(
            leadingIcon: Icon(
              Icons.folder_delete_outlined,
              size: 18,
              color: theme.colorScheme.error,
            ),
            onPressed: isDeleting
                ? null
                : () => _deleteWorktree(context, thread),
            child: Text(l.deleteWorktree),
          ),
        if (thread.shareId != null)
          MenuItemButton(
            leadingIcon: Icon(
              Icons.link,
              size: 18,
              color: theme.colorScheme.primary,
            ),
            onPressed: isDeleting ? null : () => _shareAndCopy(context, thread),
            child: Text(l.copyShareLink),
          )
        else
          MenuItemButton(
            leadingIcon: Icon(
              Icons.share_outlined,
              size: 18,
              color: theme.colorScheme.primary,
            ),
            onPressed: isDeleting ? null : () => _shareAndCopy(context, thread),
            child: Text(l.share),
          ),
        if (thread.shareId != null)
          MenuItemButton(
            leadingIcon: Icon(
              Icons.link_off,
              size: 18,
              color: theme.colorScheme.onSurface,
            ),
            onPressed: isDeleting
                ? null
                : () async {
                    await state.unshareThread(thread.id);
                    if (!context.mounted) return;
                    if (state.globalError.isNotEmpty) {
                      showAppMessage(
                        context,
                        state.globalError,
                        kind: MessageKind.error,
                      );
                    } else {
                      showAppMessage(
                        context,
                        l.shareStopped,
                        kind: MessageKind.success,
                        duration: const Duration(seconds: 1),
                      );
                    }
                  },
            child: Text(l.stopSharing),
          ),
        MenuItemButton(
          leadingIcon: Icon(
            Icons.delete_outline,
            size: 18,
            color: theme.colorScheme.error,
          ),
          onPressed: isDeleting
              ? null
              : () async {
                  if (HardwareKeyboard.instance.isShiftPressed ||
                      await _confirm(context, l.deleteThreadConfirm)) {
                    if (!context.mounted) return;
                    onDelete();
                  }
                },
          child: Text(l.deleteThread),
        ),
      ],
      builder: (context, controller, child) {
        return SizedBox(
          width: 24,
          height: 20,
          child: IconButton(
            key: Key('thread_options_${thread.id}'),
            tooltip: l.options,
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: Icon(
              Icons.more_vert,
              size: 18,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            onPressed: isDeleting
                ? null
                : () {
                    if (controller.isOpen) {
                      controller.close();
                    } else {
                      controller.open();
                    }
                  },
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 24, height: 20),
          ),
        );
      },
    );
  }
}
