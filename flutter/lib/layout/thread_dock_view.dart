import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../models/thread_drag.dart';
import '../models/window_drag.dart';
import '../widgets/window_drag_region.dart';
import '../widgets/window_drag_starter.dart';
import '../state/app_state.dart';
import '../utils/thread_status.dart';
import '../views/thread_page.dart';
import 'thread_dock_layout.dart';

class ThreadDockView extends StatelessWidget {
  const ThreadDockView({
    super.key,
    required this.layout,
    required this.draggingSource,
    required this.onChanged,
    required this.onActivate,
    required this.onClose,
    required this.onDrop,
    required this.onDragChanged,
    this.threadPageKey,
  });

  final ThreadDockLayout layout;
  final ThreadDragSource? draggingSource;
  final ValueChanged<ThreadDockLayout> onChanged;
  final ValueChanged<String> onActivate;
  final ValueChanged<String> onClose;
  final void Function(Thread thread, String leafId, ThreadDockEdge edge) onDrop;
  final ValueChanged<String?> onDragChanged;
  final Key Function(String threadId)? threadPageKey;

  @override
  Widget build(BuildContext context) {
    final root = layout.root;
    if (root == null) return const SizedBox.shrink();
    return _ThreadDockNodeView(
      node: root,
      path: const [],
      layout: layout,
      soloWorkspace: root is ThreadDockLeaf,
      draggingSource: draggingSource,
      onChanged: onChanged,
      onActivate: onActivate,
      onClose: onClose,
      onDrop: onDrop,
      onDragChanged: onDragChanged,
      threadPageKey: threadPageKey,
    );
  }
}

class _ThreadDockNodeView extends StatelessWidget {
  const _ThreadDockNodeView({
    required this.node,
    required this.path,
    required this.layout,
    required this.soloWorkspace,
    required this.draggingSource,
    required this.onChanged,
    required this.onActivate,
    required this.onClose,
    required this.onDrop,
    required this.onDragChanged,
    this.threadPageKey,
  });

  final ThreadDockNode node;
  final List<int> path;
  final ThreadDockLayout layout;
  final bool soloWorkspace;
  final ThreadDragSource? draggingSource;
  final ValueChanged<ThreadDockLayout> onChanged;
  final ValueChanged<String> onActivate;
  final ValueChanged<String> onClose;
  final void Function(Thread thread, String leafId, ThreadDockEdge edge) onDrop;
  final ValueChanged<String?> onDragChanged;
  final Key Function(String threadId)? threadPageKey;

  @override
  Widget build(BuildContext context) {
    return switch (node) {
      final ThreadDockLeaf leaf => _ThreadDockLeafView(
        leaf: leaf,
        focused: layout.focusedLeafId == leaf.id,
        showTabStrip: !soloWorkspace || leaf.threadIds.length > 1,
        draggingSource: draggingSource,
        onActivate: onActivate,
        onClose: onClose,
        onDrop: onDrop,
        onDragChanged: onDragChanged,
        threadPageKey: threadPageKey,
      ),
      final ThreadDockSplit split => _ThreadDockSplitView(
        split: split,
        path: path,
        layout: layout,
        soloWorkspace: soloWorkspace,
        draggingSource: draggingSource,
        onChanged: onChanged,
        onActivate: onActivate,
        onClose: onClose,
        onDrop: onDrop,
        onDragChanged: onDragChanged,
        threadPageKey: threadPageKey,
      ),
    };
  }
}

class _ThreadDockSplitView extends StatelessWidget {
  const _ThreadDockSplitView({
    required this.split,
    required this.path,
    required this.layout,
    required this.soloWorkspace,
    required this.draggingSource,
    required this.onChanged,
    required this.onActivate,
    required this.onClose,
    required this.onDrop,
    required this.onDragChanged,
    this.threadPageKey,
  });

  final ThreadDockSplit split;
  final List<int> path;
  final ThreadDockLayout layout;
  final bool soloWorkspace;
  final ThreadDragSource? draggingSource;
  final ValueChanged<ThreadDockLayout> onChanged;
  final ValueChanged<String> onActivate;
  final ValueChanged<String> onClose;
  final void Function(Thread thread, String leafId, ThreadDockEdge edge) onDrop;
  final ValueChanged<String?> onDragChanged;
  final Key Function(String threadId)? threadPageKey;

  @override
  Widget build(BuildContext context) {
    final horizontal = split.axis == Axis.horizontal;
    return LayoutBuilder(
      builder: (context, constraints) {
        final total =
            (horizontal ? constraints.maxWidth : constraints.maxHeight) - 8;
        final firstExtent = math.max(0.0, total) * split.ratio;
        Widget childFor(ThreadDockNode node, int branch) {
          return _ThreadDockNodeView(
            node: node,
            path: [...path, branch],
            layout: layout,
            soloWorkspace: soloWorkspace,
            draggingSource: draggingSource,
            onChanged: onChanged,
            onActivate: onActivate,
            onClose: onClose,
            onDrop: onDrop,
            onDragChanged: onDragChanged,
            threadPageKey: threadPageKey,
          );
        }

        return Flex(
          direction: split.axis,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: horizontal ? firstExtent : null,
              height: horizontal ? null : firstExtent,
              child: childFor(split.first, 0),
            ),
            _ThreadDockGutter(
              axis: split.axis,
              onRatio: (ratio) => onChanged(layout.resizeAt(path, ratio)),
            ),
            Expanded(child: childFor(split.second, 1)),
          ],
        );
      },
    );
  }
}

class _ThreadDockGutter extends StatelessWidget {
  const _ThreadDockGutter({required this.axis, required this.onRatio});

  final Axis axis;
  final ValueChanged<double> onRatio;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final horizontal = axis == Axis.horizontal;
    return MouseRegion(
      cursor: horizontal
          ? SystemMouseCursors.resizeColumn
          : SystemMouseCursors.resizeRow,
      child: GestureDetector(
        key: const ValueKey('thread-dock-gutter'),
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: horizontal
            ? (details) => _resize(context, details.globalPosition)
            : null,
        onVerticalDragUpdate: horizontal
            ? null
            : (details) => _resize(context, details.globalPosition),
        child: ColoredBox(
          color: theme.colorScheme.outlineVariant.withAlpha(70),
          child: SizedBox(
            width: horizontal ? 8 : null,
            height: horizontal ? null : 8,
          ),
        ),
      ),
    );
  }

  void _resize(BuildContext context, Offset global) {
    final box = context.findRenderObject() as RenderBox?;
    final parent = box?.parent;
    if (parent is! RenderBox || !parent.hasSize) return;
    final local = parent.globalToLocal(global);
    final horizontal = axis == Axis.horizontal;
    final total = (horizontal ? parent.size.width : parent.size.height) - 8;
    if (total <= 0) return;
    final offset = horizontal ? local.dx : local.dy;
    onRatio(offset / total);
  }
}

class _ThreadDockLeafView extends StatelessWidget {
  const _ThreadDockLeafView({
    required this.leaf,
    required this.focused,
    required this.showTabStrip,
    required this.draggingSource,
    required this.onActivate,
    required this.onClose,
    required this.onDrop,
    required this.onDragChanged,
    this.threadPageKey,
  });

  final ThreadDockLeaf leaf;
  final bool focused;
  final bool showTabStrip;
  final ThreadDragSource? draggingSource;
  final ValueChanged<String> onActivate;
  final ValueChanged<String> onClose;
  final void Function(Thread thread, String leafId, ThreadDockEdge edge) onDrop;
  final ValueChanged<String?> onDragChanged;
  final Key Function(String threadId)? threadPageKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final current = leaf.currentThreadId;
    return Material(
      key: ValueKey('thread-dock-pane-${leaf.id}'),
      color: theme.colorScheme.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showTabStrip)
            _ThreadDockTabStrip(
              leaf: leaf,
              focused: focused,
              onActivate: onActivate,
              onClose: onClose,
              onDrop: onDrop,
              onDragChanged: onDragChanged,
            ),
          Expanded(
            child: _ThreadDropZone(
              leafId: leaf.id,
              showHints: draggingSource != null,
              onDrop: onDrop,
              child: IndexedStack(
                index: current == null ? 0 : leaf.threadIds.indexOf(current),
                sizing: StackFit.expand,
                children: [
                  for (final threadId in leaf.threadIds)
                    Listener(
                      key: ValueKey('thread-dock-page-$threadId'),
                      behavior: HitTestBehavior.translucent,
                      onPointerDown: (_) => onActivate(threadId),
                      child: ThreadPage(
                        key: threadPageKey?.call(threadId),
                        threadId: threadId,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ThreadDockTabStrip extends StatelessWidget {
  const _ThreadDockTabStrip({
    required this.leaf,
    required this.focused,
    required this.onActivate,
    required this.onClose,
    required this.onDrop,
    required this.onDragChanged,
  });

  final ThreadDockLeaf leaf;
  final bool focused;
  final ValueChanged<String> onActivate;
  final ValueChanged<String> onClose;
  final void Function(Thread thread, String leafId, ThreadDockEdge edge) onDrop;
  final ValueChanged<String?> onDragChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return WindowDragRegion(
      accepts: (payload) => payload.kind == WindowDragKind.thread,
      onAccept: (payload, _) {
        onDrop(
          threadForWindowDrag(payload, context.read<AppState>().threads),
          leaf.id,
          ThreadDockEdge.center,
        );
      },
      child: DragTarget<Object>(
        onWillAcceptWithDetails: (details) =>
            threadFromDragData(details.data) != null,
        onAcceptWithDetails: (details) {
          final thread = threadFromDragData(details.data);
          if (thread != null) {
            onDrop(thread, leaf.id, ThreadDockEdge.center);
          }
        },
        builder: (context, candidateData, rejectedData) {
          final hot =
              candidateData.isNotEmpty || WindowDragRegion.hotOf(context);
          return Container(
            height: 36,
            decoration: BoxDecoration(
              color: hot
                  ? theme.colorScheme.primaryContainer.withAlpha(110)
                  : theme.colorScheme.surfaceContainerLow,
              border: Border(
                bottom: BorderSide(color: theme.colorScheme.outlineVariant),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final threadId in leaf.threadIds)
                        _ThreadDockTab(
                          key: ValueKey('thread-dock-tab-$threadId'),
                          threadId: threadId,
                          active: leaf.currentThreadId == threadId,
                          focused: focused,
                          onTap: () => onActivate(threadId),
                          onClose: () => onClose(threadId),
                          onDragChanged: onDragChanged,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ThreadDockTab extends StatelessWidget {
  const _ThreadDockTab({
    super.key,
    required this.threadId,
    required this.active,
    required this.focused,
    required this.onTap,
    required this.onClose,
    required this.onDragChanged,
  });

  final String threadId;
  final bool active;
  final bool focused;
  final VoidCallback onTap;
  final VoidCallback onClose;
  final ValueChanged<String?> onDragChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = context.watch<AppState>();
    final store = state.threadStoreFor(threadId);
    final detail = store?.displayDetail;
    Thread? listed;
    for (final thread in state.threads) {
      if (thread.id == threadId) {
        listed = thread;
        break;
      }
    }
    final detailed = detail?.thread;
    final title =
        detailed?.title ??
        listed?.title ??
        (threadId.length <= 10 ? threadId : '${threadId.substring(0, 8)}…');
    final thread =
        detailed ??
        listed ??
        Thread(
          id: threadId,
          title: title,
          projectId: store?.projectId ?? 0,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        );
    final tag = activeThreadTag(
      sending: store?.sending ?? false,
      messages: detail?.messages ?? const [],
      pendingPermissionRequest: store?.pendingPermissionRequest,
      pendingAskRequest: store?.pendingAskRequest,
      runStatus: store?.lastRunStatus,
      rateLimited: store?.rateLimit != null,
    );
    final statusColor = tag == null
        ? null
        : threadStatusStyle(theme, tag).color;
    final foreground = active
        ? theme.colorScheme.onSurface
        : theme.colorScheme.onSurfaceVariant;

    final body = InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 220),
        padding: const EdgeInsets.only(left: 10, right: 2),
        decoration: BoxDecoration(
          color: active && focused
              ? theme.colorScheme.surface
              : Colors.transparent,
          border: Border(
            bottom: BorderSide(
              width: 2,
              color: active ? theme.colorScheme.primary : Colors.transparent,
            ),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (statusColor != null) ...[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: statusColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
            ],
            Flexible(
              child: Tooltip(
                message: title,
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: foreground,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
            ),
            InkWell(
              key: ValueKey('thread-dock-close-$threadId'),
              onTap: onClose,
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.all(5),
                child: Icon(
                  Icons.close,
                  size: 14,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return WindowDragStarter<ThreadDrag>(
      payload: WindowDragPayload.thread(
        id: thread.id,
        title: thread.title,
        source: ThreadDragSource.pane,
      ),
      data: ThreadDrag(thread: thread, source: ThreadDragSource.pane),
      anchorChild: true,
      onDragStarted: () => onDragChanged(threadId),
      onDragEnd: () => onDragChanged(null),
      feedback: Material(
        elevation: 4,
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(title),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.35, child: body),
      child: body,
    );
  }
}

class _ThreadDropZone extends StatefulWidget {
  const _ThreadDropZone({
    required this.leafId,
    required this.showHints,
    required this.onDrop,
    required this.child,
  });

  final String leafId;
  final bool showHints;
  final void Function(Thread thread, String leafId, ThreadDockEdge edge) onDrop;
  final Widget child;

  @override
  State<_ThreadDropZone> createState() => _ThreadDropZoneState();
}

class _ThreadDropZoneState extends State<_ThreadDropZone> {
  ThreadDockEdge? _hoverEdge;

  ThreadDockEdge _edgeFor(Offset global) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return ThreadDockEdge.center;
    final local = box.globalToLocal(global);
    final x = local.dx / box.size.width;
    final y = local.dy / box.size.height;
    if (y < 0.28) return ThreadDockEdge.top;
    if (y > 0.72) return ThreadDockEdge.bottom;
    if (x < 0.28) return ThreadDockEdge.left;
    if (x > 0.72) return ThreadDockEdge.right;
    return ThreadDockEdge.center;
  }

  @override
  Widget build(BuildContext context) {
    return WindowDragRegion(
      accepts: (payload) => payload.kind == WindowDragKind.thread,
      onHover: (global) {
        final edge = _edgeFor(global);
        if (edge != _hoverEdge) setState(() => _hoverEdge = edge);
      },
      onLeave: () {
        if (_hoverEdge != null) setState(() => _hoverEdge = null);
      },
      onAccept: (payload, global) {
        final thread = threadForWindowDrag(
          payload,
          context.read<AppState>().threads,
        );
        widget.onDrop(thread, widget.leafId, _edgeFor(global));
      },
      child: DragTarget<Object>(
        onWillAcceptWithDetails: (details) {
          if (threadFromDragData(details.data) == null) return false;
          _hoverEdge = _edgeFor(details.offset);
          return true;
        },
        onMove: (details) {
          final edge = _edgeFor(details.offset);
          if (edge != _hoverEdge) setState(() => _hoverEdge = edge);
        },
        onLeave: (_) => setState(() => _hoverEdge = null),
        onAcceptWithDetails: (details) {
          final thread = threadFromDragData(details.data);
          if (thread != null) {
            widget.onDrop(thread, widget.leafId, _edgeFor(details.offset));
          }
        },
        builder: (context, candidateData, rejectedData) {
          final hot =
              candidateData.isNotEmpty || WindowDragRegion.hotOf(context);
          return Stack(
            fit: StackFit.expand,
            children: [
              widget.child,
              if (widget.showHints)
                Positioned.fill(
                  child: IgnorePointer(
                    child: _ThreadDropHints(hotEdge: hot ? _hoverEdge : null),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _ThreadDropHints extends StatelessWidget {
  const _ThreadDropHints({required this.hotEdge});

  final ThreadDockEdge? hotEdge;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        _zone(context, ThreadDockEdge.center, Alignment.center, 1, 1),
        _zone(context, ThreadDockEdge.left, Alignment.centerLeft, 0.28, 1),
        _zone(context, ThreadDockEdge.right, Alignment.centerRight, 0.28, 1),
        _zone(context, ThreadDockEdge.top, Alignment.topCenter, 1, 0.28),
        _zone(context, ThreadDockEdge.bottom, Alignment.bottomCenter, 1, 0.28),
      ],
    );
  }

  Widget _zone(
    BuildContext context,
    ThreadDockEdge edge,
    Alignment alignment,
    double widthFactor,
    double heightFactor,
  ) {
    final theme = Theme.of(context);
    final hot = hotEdge == edge;
    return Positioned.fill(
      child: FractionallySizedBox(
        widthFactor: widthFactor,
        heightFactor: heightFactor,
        alignment: alignment,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: theme.colorScheme.primary.withAlpha(hot ? 70 : 12),
            border: Border.all(
              color: theme.colorScheme.primary.withAlpha(hot ? 180 : 35),
            ),
          ),
          child: hot && edge == ThreadDockEdge.center
              ? const Center(child: Icon(Icons.tab_outlined))
              : null,
        ),
      ),
    );
  }
}
