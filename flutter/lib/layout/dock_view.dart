import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import 'dock_layout.dart';
import 'panel_meta.dart';

class DockView extends StatefulWidget {
  const DockView({
    super.key,
    required this.layout,
    required this.workspace,
    required this.onChanged,
    required this.onClose,
    required this.buildPanel,
    this.onLayoutMenu,
    this.panelKeys = const {},
  });

  final DockLayout layout;
  final DockWorkspace workspace;
  final ValueChanged<DockLayout> onChanged;
  final ValueChanged<DockPanel> onClose;
  final Widget Function(DockPanel panel) buildPanel;
  final VoidCallback? onLayoutMenu;
  final Map<DockPanel, GlobalKey> panelKeys;

  @override
  State<DockView> createState() => _DockViewState();
}

class _DockViewState extends State<DockView> {
  final _stackKey = GlobalKey();
  DockPanel? _dragging;

  void _setDragging(DockPanel? panel) {
    if (_dragging == panel) return;
    setState(() => _dragging = panel);
  }

  void _floatDropped(DockPanel panel, Offset global) {
    final box = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final local = box.globalToLocal(global);
    if (local.dx >= 0 &&
        local.dy >= 0 &&
        local.dx <= box.size.width &&
        local.dy <= box.size.height) {
      return;
    }
    widget.onChanged(
      widget.layout.floatAt(
        panel,
        PanelRect(local.dx, local.dy, 460, 340).placedWithin(box.size),
      ),
    );
  }

  void _floatFromButton(DockPanel panel) {
    final index = widget.layout.floating.length;
    widget.onChanged(
      widget.layout.floatAt(
        panel,
        PanelRect(36.0 + 24 * index, 48.0 + 20 * index, 460, 340),
      ),
    );
  }

  void _dock(DockPanel panel) {
    widget.onChanged(
      widget.layout.dockBack(panel, defaultSlot(widget.workspace, panel)),
    );
  }

  void _accept(DockPanel panel, DockPanel anchor, DockEdge edge) {
    widget.onChanged(widget.layout.move(panel, anchor, edge));
  }

  @override
  Widget build(BuildContext context) {
    final layout = widget.layout;
    final empty =
        layout.root is DockLeaf &&
        (layout.root as DockLeaf).tabs.isEmpty &&
        layout.floating.isEmpty;
    return LayoutBuilder(
      builder: (context, constraints) {
        return Stack(
          key: _stackKey,
          children: [
            Positioned.fill(
              child: empty
                  ? _EmptyDock(onReset: widget.onLayoutMenu)
                  : _NodeView(
                      node: layout.root,
                      path: const [],
                      layout: layout,
                      dragging: _dragging,
                      showMenu: widget.onLayoutMenu != null,
                      onLayoutMenu: widget.onLayoutMenu,
                      onChanged: widget.onChanged,
                      onClose: widget.onClose,
                      onDrag: _setDragging,
                      onFloatDrop: _floatDropped,
                      onFloat: _floatFromButton,
                      onDock: _dock,
                      onAccept: _accept,
                      buildPanel: widget.buildPanel,
                      panelKeys: widget.panelKeys,
                      floating: false,
                    ),
            ),
            for (var i = 0; i < layout.floating.length; i++)
              _FloatFrame(
                index: i,
                window: layout.floating[i],
                bounds: constraints.biggest,
                dragging: _dragging,
                onChanged: widget.onChanged,
                onClose: widget.onClose,
                onDrag: _setDragging,
                onFloatDrop: _floatDropped,
                onDock: _dock,
                onAccept: _accept,
                onLayoutMenu: widget.onLayoutMenu,
                buildPanel: widget.buildPanel,
                panelKeys: widget.panelKeys,
                layout: layout,
              ),
          ],
        );
      },
    );
  }
}

class _EmptyDock extends StatelessWidget {
  const _EmptyDock({this.onReset});

  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(l.emptyPanels),
          if (onReset != null) ...[
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onReset, child: Text(l.panelLayout)),
          ],
        ],
      ),
    );
  }
}

class _NodeView extends StatelessWidget {
  const _NodeView({
    required this.node,
    required this.path,
    required this.layout,
    required this.dragging,
    required this.showMenu,
    required this.onLayoutMenu,
    required this.onChanged,
    required this.onClose,
    required this.onDrag,
    required this.onFloatDrop,
    required this.onFloat,
    required this.onDock,
    required this.onAccept,
    required this.buildPanel,
    required this.panelKeys,
    required this.floating,
    this.floatIndex,
    this.onPanMove,
  });

  final DockNode node;
  final List<int> path;
  final DockLayout layout;
  final DockPanel? dragging;
  final bool showMenu;
  final VoidCallback? onLayoutMenu;
  final ValueChanged<DockLayout> onChanged;
  final ValueChanged<DockPanel> onClose;
  final ValueChanged<DockPanel?> onDrag;
  final void Function(DockPanel panel, Offset global) onFloatDrop;
  final ValueChanged<DockPanel> onFloat;
  final ValueChanged<DockPanel> onDock;
  final void Function(DockPanel panel, DockPanel anchor, DockEdge edge)
  onAccept;
  final Widget Function(DockPanel panel) buildPanel;
  final Map<DockPanel, GlobalKey> panelKeys;
  final bool floating;
  final int? floatIndex;
  final GestureDragUpdateCallback? onPanMove;

  @override
  Widget build(BuildContext context) {
    return switch (node) {
      final DockLeaf leaf => _LeafView(
        leaf: leaf,
        layout: layout,
        dragging: dragging,
        showMenu: showMenu,
        onLayoutMenu: onLayoutMenu,
        onChanged: onChanged,
        onClose: onClose,
        onDrag: onDrag,
        onFloatDrop: onFloatDrop,
        onFloat: onFloat,
        onDock: onDock,
        onAccept: onAccept,
        buildPanel: buildPanel,
        panelKeys: panelKeys,
        floating: floating,
        onPanMove: onPanMove,
      ),
      final DockSplit split => _SplitView(
        split: split,
        path: path,
        layout: layout,
        dragging: dragging,
        showMenu: showMenu,
        onLayoutMenu: onLayoutMenu,
        onChanged: onChanged,
        onClose: onClose,
        onDrag: onDrag,
        onFloatDrop: onFloatDrop,
        onFloat: onFloat,
        onDock: onDock,
        onAccept: onAccept,
        buildPanel: buildPanel,
        panelKeys: panelKeys,
        floating: floating,
        floatIndex: floatIndex,
        onPanMove: onPanMove,
      ),
    };
  }
}

class _SplitView extends StatelessWidget {
  const _SplitView({
    required this.split,
    required this.path,
    required this.layout,
    required this.dragging,
    required this.showMenu,
    required this.onLayoutMenu,
    required this.onChanged,
    required this.onClose,
    required this.onDrag,
    required this.onFloatDrop,
    required this.onFloat,
    required this.onDock,
    required this.onAccept,
    required this.buildPanel,
    required this.panelKeys,
    required this.floating,
    required this.floatIndex,
    this.onPanMove,
  });

  final DockSplit split;
  final List<int> path;
  final DockLayout layout;
  final DockPanel? dragging;
  final bool showMenu;
  final VoidCallback? onLayoutMenu;
  final ValueChanged<DockLayout> onChanged;
  final ValueChanged<DockPanel> onClose;
  final ValueChanged<DockPanel?> onDrag;
  final void Function(DockPanel panel, Offset global) onFloatDrop;
  final ValueChanged<DockPanel> onFloat;
  final ValueChanged<DockPanel> onDock;
  final void Function(DockPanel panel, DockPanel anchor, DockEdge edge)
  onAccept;
  final Widget Function(DockPanel panel) buildPanel;
  final Map<DockPanel, GlobalKey> panelKeys;
  final bool floating;
  final int? floatIndex;
  final GestureDragUpdateCallback? onPanMove;

  @override
  Widget build(BuildContext context) {
    final horizontal = split.axis == Axis.horizontal;
    return LayoutBuilder(
      builder: (context, constraints) {
        final total =
            (horizontal ? constraints.maxWidth : constraints.maxHeight) - 8;
        final firstExtent = math.max(0.0, total) * split.ratio;
        Widget childFor(DockNode node, int branch) {
          return _NodeView(
            node: node,
            path: [...path, branch],
            layout: layout,
            dragging: dragging,
            showMenu: showMenu && branch == 0,
            onLayoutMenu: onLayoutMenu,
            onChanged: onChanged,
            onClose: onClose,
            onDrag: onDrag,
            onFloatDrop: onFloatDrop,
            onFloat: onFloat,
            onDock: onDock,
            onAccept: onAccept,
            buildPanel: buildPanel,
            panelKeys: panelKeys,
            floating: floating,
            floatIndex: floatIndex,
            onPanMove: branch == 0 ? onPanMove : null,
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
            _Gutter(
              axis: split.axis,
              path: path,
              floatIndex: floatIndex,
              onRatio: (ratio) => onChanged(
                floatIndex == null
                    ? layout.resizeAt(path, ratio)
                    : layout.resizeInFloating(floatIndex!, path, ratio),
              ),
            ),
            Expanded(child: childFor(split.second, 1)),
          ],
        );
      },
    );
  }
}

class _Gutter extends StatelessWidget {
  const _Gutter({
    required this.axis,
    required this.path,
    required this.onRatio,
    this.floatIndex,
  });

  final Axis axis;
  final List<int> path;
  final int? floatIndex;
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
        key: ValueKey(
          floatIndex == null
              ? 'dock-gutter-${path.join('-')}'
              : 'dock-gutter-float-$floatIndex-${path.join('-')}',
        ),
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

class _LeafView extends StatelessWidget {
  const _LeafView({
    required this.leaf,
    required this.layout,
    required this.dragging,
    required this.showMenu,
    required this.onLayoutMenu,
    required this.onChanged,
    required this.onClose,
    required this.onDrag,
    required this.onFloatDrop,
    required this.onFloat,
    required this.onDock,
    required this.onAccept,
    required this.buildPanel,
    required this.panelKeys,
    required this.floating,
    this.onPanMove,
  });

  final DockLeaf leaf;
  final DockLayout layout;
  final DockPanel? dragging;
  final bool showMenu;
  final VoidCallback? onLayoutMenu;
  final ValueChanged<DockLayout> onChanged;
  final ValueChanged<DockPanel> onClose;
  final ValueChanged<DockPanel?> onDrag;
  final void Function(DockPanel panel, Offset global) onFloatDrop;
  final ValueChanged<DockPanel> onFloat;
  final ValueChanged<DockPanel> onDock;
  final void Function(DockPanel panel, DockPanel anchor, DockEdge edge)
  onAccept;
  final Widget Function(DockPanel panel) buildPanel;
  final Map<DockPanel, GlobalKey> panelKeys;
  final bool floating;
  final GestureDragUpdateCallback? onPanMove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final current = leaf.current;
    return ColoredBox(
      color: theme.colorScheme.surface,
      child: Column(
        children: [
          _TabStrip(
            leaf: leaf,
            showMenu: showMenu,
            floating: floating,
            onLayoutMenu: onLayoutMenu,
            onClose: onClose,
            onDrag: onDrag,
            onFloatDrop: onFloatDrop,
            onFloat: onFloat,
            onDock: onDock,
            onPanMove: onPanMove,
            onActivate: (panel) => onChanged(layout.activate(panel)),
          ),
          Expanded(
            child: Stack(
              children: [
                if (current != null)
                  Positioned.fill(
                    child: IndexedStack(
                      index: leaf.tabs.indexOf(current),
                      sizing: StackFit.expand,
                      children: [
                        for (final panel in leaf.tabs)
                          KeyedSubtree(
                            key: panelKeys[panel],
                            child: buildPanel(panel),
                          ),
                      ],
                    ),
                  ),
                if (dragging != null && current != null)
                  Positioned.fill(
                    child: _DropLayer(
                      anchor: current,
                      onAccept: (panel, edge) => onAccept(panel, current, edge),
                    ),
                  )
                else if (dragging != null)
                  Positioned.fill(
                    child: DragTarget<DockPanel>(
                      onWillAcceptWithDetails: (_) => true,
                      onAcceptWithDetails: (details) => onDock(details.data),
                      builder: (context, candidate, _) {
                        final hot = candidate.isNotEmpty;
                        return ColoredBox(
                          key: const ValueKey('dock-drop-root'),
                          color: theme.colorScheme.primary.withAlpha(
                            hot ? 90 : 28,
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TabStrip extends StatelessWidget {
  const _TabStrip({
    required this.leaf,
    required this.showMenu,
    required this.floating,
    required this.onLayoutMenu,
    required this.onClose,
    required this.onDrag,
    required this.onFloatDrop,
    required this.onFloat,
    required this.onDock,
    required this.onActivate,
    this.onPanMove,
  });

  final DockLeaf leaf;
  final bool showMenu;
  final bool floating;
  final VoidCallback? onLayoutMenu;
  final ValueChanged<DockPanel> onClose;
  final ValueChanged<DockPanel?> onDrag;
  final void Function(DockPanel panel, Offset global) onFloatDrop;
  final ValueChanged<DockPanel> onFloat;
  final ValueChanged<DockPanel> onDock;
  final ValueChanged<DockPanel> onActivate;
  final GestureDragUpdateCallback? onPanMove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);
    final current = leaf.current;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: SizedBox(
        height: 36,
        child: Row(
          children: [
            if (onPanMove != null)
              GestureDetector(
                onPanUpdate: onPanMove,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6),
                  child: Icon(Icons.drag_indicator, size: 18),
                ),
              ),
            Expanded(
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final panel in leaf.tabs)
                    _PanelTab(
                      panel: panel,
                      active: panel == current,
                      onTap: () => onActivate(panel),
                      onDrag: onDrag,
                      onFloatDrop: onFloatDrop,
                    ),
                ],
              ),
            ),
            if (current != null && floating)
              IconButton(
                key: ValueKey('dock-dock-${current.name}'),
                tooltip: l.dockPanel,
                style: _tabButtonStyle,
                icon: const Icon(Icons.vertical_align_bottom, size: 18),
                onPressed: () => onDock(current),
              )
            else if (current != null)
              IconButton(
                key: ValueKey('dock-float-${current.name}'),
                tooltip: l.floatPanel,
                style: _tabButtonStyle,
                icon: const Icon(Icons.open_in_new, size: 18),
                onPressed: () => onFloat(current),
              ),
            if (current != null)
              IconButton(
                key: ValueKey('dock-close-${current.name}'),
                tooltip: l.close,
                style: _tabButtonStyle,
                icon: const Icon(Icons.close, size: 18),
                onPressed: () => onClose(current),
              ),
            if (showMenu && onLayoutMenu != null)
              IconButton(
                key: const ValueKey('dock-layout-menu'),
                tooltip: l.panelLayout,
                style: _tabButtonStyle,
                icon: const Icon(Icons.dashboard_customize_outlined, size: 18),
                onPressed: onLayoutMenu,
              ),
          ],
        ),
      ),
    );
  }
}

class _PanelTab extends StatelessWidget {
  const _PanelTab({
    required this.panel,
    required this.active,
    required this.onTap,
    required this.onDrag,
    required this.onFloatDrop,
  });

  final DockPanel panel;
  final bool active;
  final VoidCallback onTap;
  final ValueChanged<DockPanel?> onDrag;
  final void Function(DockPanel panel, Offset global) onFloatDrop;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);
    final label = panelLabel(l, panel);
    final color = active
        ? theme.colorScheme.onSurface
        : theme.colorScheme.onSurfaceVariant;
    return Draggable<DockPanel>(
      data: panel,
      dragAnchorStrategy: childDragAnchorStrategy,
      onDragStarted: () => onDrag(panel),
      onDragEnd: (details) {
        onDrag(null);
        if (!details.wasAccepted) onFloatDrop(panel, details.offset);
      },
      onDraggableCanceled: (_, _) => onDrag(null),
      feedback: Material(
        elevation: 4,
        color: theme.colorScheme.surfaceContainerHigh,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(label),
        ),
      ),
      childWhenDragging: Opacity(
        opacity: 0.35,
        child: _TabBody(
          panel: panel,
          label: label,
          color: color,
          active: active,
        ),
      ),
      child: _TabBody(
        panel: panel,
        label: label,
        color: color,
        active: active,
        onTap: onTap,
      ),
    );
  }
}

class _TabBody extends StatelessWidget {
  const _TabBody({
    required this.panel,
    required this.label,
    required this.color,
    required this.active,
    this.onTap,
  });

  final DockPanel panel;
  final String label;
  final Color color;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      key: ValueKey('dock-tab-${panel.name}'),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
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
            Icon(panelIcon(panel), size: 16, color: color),
            const SizedBox(width: 6),
            Text(
              label,
              style: theme.textTheme.labelLarge?.copyWith(color: color),
            ),
          ],
        ),
      ),
    );
  }
}

class _DropLayer extends StatelessWidget {
  const _DropLayer({required this.anchor, required this.onAccept});

  final DockPanel anchor;
  final void Function(DockPanel panel, DockEdge edge) onAccept;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        _zone(DockEdge.center, Alignment.center, 1, 1),
        _zone(DockEdge.left, Alignment.centerLeft, 0.28, 1),
        _zone(DockEdge.right, Alignment.centerRight, 0.28, 1),
        _zone(DockEdge.top, Alignment.topCenter, 1, 0.28),
        _zone(DockEdge.bottom, Alignment.bottomCenter, 1, 0.28),
      ],
    );
  }

  Widget _zone(
    DockEdge edge,
    Alignment alignment,
    double? widthFactor,
    double? heightFactor,
  ) {
    return Positioned.fill(
      child: FractionallySizedBox(
        widthFactor: widthFactor,
        heightFactor: heightFactor,
        alignment: alignment,
        child: DragTarget<DockPanel>(
          onWillAcceptWithDetails: (details) => details.data != anchor,
          onAcceptWithDetails: (details) => onAccept(details.data, edge),
          builder: (context, candidate, _) {
            final hot = candidate.isNotEmpty;
            final theme = Theme.of(context);
            return ColoredBox(
              key: ValueKey('dock-drop-${anchor.name}-${edge.name}'),
              color: theme.colorScheme.primary.withAlpha(hot ? 90 : 28),
            );
          },
        ),
      ),
    );
  }
}

class _FloatFrame extends StatefulWidget {
  const _FloatFrame({
    required this.index,
    required this.window,
    required this.bounds,
    required this.dragging,
    required this.layout,
    required this.onChanged,
    required this.onClose,
    required this.onDrag,
    required this.onFloatDrop,
    required this.onDock,
    required this.onAccept,
    required this.onLayoutMenu,
    required this.buildPanel,
    required this.panelKeys,
  });

  final int index;
  final FloatingWindow window;
  final Size bounds;
  final DockPanel? dragging;
  final DockLayout layout;
  final ValueChanged<DockLayout> onChanged;
  final ValueChanged<DockPanel> onClose;
  final ValueChanged<DockPanel?> onDrag;
  final void Function(DockPanel panel, Offset global) onFloatDrop;
  final ValueChanged<DockPanel> onDock;
  final void Function(DockPanel panel, DockPanel anchor, DockEdge edge)
  onAccept;
  final VoidCallback? onLayoutMenu;
  final Widget Function(DockPanel panel) buildPanel;
  final Map<DockPanel, GlobalKey> panelKeys;

  @override
  State<_FloatFrame> createState() => _FloatFrameState();
}

class _FloatFrameState extends State<_FloatFrame> {
  PanelRect? _live;

  PanelRect get _shown =>
      (_live ?? widget.window.rect).placedWithin(widget.bounds);

  void _commit(PanelRect rect) {
    final placed = rect.placedWithin(widget.bounds);
    setState(() => _live = placed);
    widget.onChanged(widget.layout.moveFloating(widget.index, placed));
  }

  @override
  void didUpdateWidget(covariant _FloatFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_live != null && oldWidget.window.rect != widget.window.rect) {
      _live = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bounds = widget.bounds;
    final rect = _shown;
    final width = _fit(rect.w, 280, bounds.width);
    final height = _fit(rect.h, 180, bounds.height);
    final left = _fit(rect.x, 0, math.max(0, bounds.width - width));
    final top = _fit(rect.y, 0, math.max(0, bounds.height - height));
    return Positioned(
      left: left,
      top: top,
      width: width,
      height: height,
      child: Material(
        elevation: 8,
        color: theme.colorScheme.surface,
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Positioned.fill(
              child: _NodeView(
                node: widget.window.node,
                path: const [],
                layout: widget.layout,
                dragging: widget.dragging,
                showMenu: false,
                onLayoutMenu: widget.onLayoutMenu,
                onChanged: widget.onChanged,
                onClose: widget.onClose,
                onDrag: widget.onDrag,
                onFloatDrop: widget.onFloatDrop,
                onFloat: (_) {},
                onDock: widget.onDock,
                onAccept: widget.onAccept,
                buildPanel: widget.buildPanel,
                panelKeys: widget.panelKeys,
                floating: true,
                floatIndex: widget.index,
                onPanMove: (details) => _commit(_shown.shift(details.delta)),
              ),
            ),
            Positioned(
              right: 0,
              bottom: 0,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanUpdate: (details) {
                  final base = _shown;
                  _commit(
                    PanelRect(
                      base.x,
                      base.y,
                      base.w + details.delta.dx,
                      base.h + details.delta.dy,
                    ),
                  );
                },
                child: const SizedBox(
                  width: 18,
                  height: 18,
                  child: CustomPaint(painter: _CornerPainter()),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final _tabButtonStyle = IconButton.styleFrom(
  padding: EdgeInsets.zero,
  minimumSize: const Size(32, 32),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  visualDensity: VisualDensity.compact,
);

double _fit(double value, double min, double max) {
  if (max <= min) return max < 0 ? 0 : max;
  if (value < min) return min;
  if (value > max) return max;
  return value;
}

class _CornerPainter extends CustomPainter {
  const _CornerPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0x886B7280)
      ..strokeWidth = 1.4;
    canvas.drawLine(
      Offset(size.width - 4, size.height),
      Offset(size.width, size.height - 4),
      paint,
    );
    canvas.drawLine(
      Offset(size.width - 8, size.height),
      Offset(size.width, size.height - 8),
      paint,
    );
    canvas.drawLine(
      Offset(size.width - 12, size.height),
      Offset(size.width, size.height - 12),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
