import 'package:flutter/painting.dart';

enum DockWorkspace { agents, editor }

enum DockPanel { threads, chat, terminal, browser, editor, agent }

enum DockEdge { left, right, top, bottom, center }

List<DockPanel> panelsFor(DockWorkspace workspace) => [
  for (final panel in DockPanel.values)
    if (panelAllowed(workspace, panel)) panel,
];

bool panelAllowed(DockWorkspace workspace, DockPanel panel) {
  return switch (workspace) {
    DockWorkspace.agents =>
      panel != DockPanel.editor && panel != DockPanel.agent,
    DockWorkspace.editor => panel != DockPanel.chat,
  };
}

PanelSlot defaultSlot(DockWorkspace workspace, DockPanel panel) {
  final editor = workspace == DockWorkspace.editor;
  final anchor = switch (panel) {
    DockPanel.threads => editor ? DockPanel.editor : DockPanel.chat,
    DockPanel.chat || DockPanel.editor => DockPanel.threads,
    _ => editor ? DockPanel.editor : DockPanel.chat,
  };
  final edge = switch (panel) {
    DockPanel.terminal => DockEdge.bottom,
    DockPanel.browser => DockEdge.right,
    DockPanel.threads => DockEdge.left,
    _ => DockEdge.right,
  };
  final share = switch (panel) {
    DockPanel.terminal => 0.34,
    DockPanel.browser => 0.42,
    DockPanel.threads => 0.28,
    _ => 0.32,
  };
  return PanelSlot(anchor: anchor, edge: edge, share: share);
}

class PanelRect {
  const PanelRect(this.x, this.y, this.w, this.h);

  final double x;
  final double y;
  final double w;
  final double h;

  PanelRect shift(Offset delta) => PanelRect(x + delta.dx, y + delta.dy, w, h);

  PanelRect clamped() {
    final width = w < 280 ? 280.0 : (w > 1600 ? 1600.0 : w);
    final height = h < 180 ? 180.0 : (h > 1200 ? 1200.0 : h);
    return PanelRect(x, y, width, height);
  }

  PanelRect placedWithin(Size bounds) {
    final maxW = bounds.width > 0 ? bounds.width : w;
    final maxH = bounds.height > 0 ? bounds.height : h;
    final minW = maxW < 280 ? maxW : 280.0;
    final minH = maxH < 180 ? maxH : 180.0;
    final width = w < minW ? minW : (w > maxW ? maxW : w);
    final height = h < minH ? minH : (h > maxH ? maxH : h);
    final maxX = maxW - width;
    final maxY = maxH - height;
    final nextX = x < 0 ? 0.0 : (x > maxX ? maxX : x);
    final nextY = y < 0 ? 0.0 : (y > maxY ? maxY : y);
    return PanelRect(nextX, nextY, width, height);
  }

  Map<String, Object> toJson() => {'x': x, 'y': y, 'w': w, 'h': h};

  static PanelRect? fromJson(Object? json) {
    if (json is! Map) return null;
    final x = _asDouble(json['x']);
    final y = _asDouble(json['y']);
    final w = _asDouble(json['w']);
    final h = _asDouble(json['h']);
    if (x == null || y == null || w == null || h == null) return null;
    return PanelRect(x, y, w, h).clamped();
  }
}

class PanelSlot {
  const PanelSlot({
    required this.anchor,
    required this.edge,
    required this.share,
    this.floating,
  });

  final DockPanel anchor;
  final DockEdge edge;
  final double share;
  final PanelRect? floating;

  PanelSlot parked() => PanelSlot(anchor: anchor, edge: edge, share: share);

  Map<String, Object> toJson() => {
    'anchor': anchor.name,
    'edge': edge.name,
    'share': share,
    if (floating != null) 'floating': floating!.toJson(),
  };

  static PanelSlot? fromJson(Object? json) {
    if (json is! Map) return null;
    final anchor = _panel(json['anchor']);
    final edge = _edge(json['edge']);
    final share = _asDouble(json['share']);
    if (anchor == null || edge == null || share == null) return null;
    return PanelSlot(
      anchor: anchor,
      edge: edge,
      share: _clampShare(share),
      floating: PanelRect.fromJson(json['floating']),
    );
  }
}

sealed class DockNode {
  const DockNode();

  bool contains(DockPanel panel);

  Map<String, Object?> toJson();

  static DockNode? fromJson(Object? json) {
    if (json is! Map) return null;
    if (json['tabs'] is List) return DockLeaf.fromJson(json);
    if (json['split'] != null) return DockSplit.fromJson(json);
    return null;
  }
}

class DockLeaf extends DockNode {
  const DockLeaf({required this.tabs, this.active = 0});

  final List<DockPanel> tabs;
  final int active;

  DockPanel? get current {
    if (tabs.isEmpty) return null;
    final index = active < 0
        ? 0
        : (active >= tabs.length ? tabs.length - 1 : active);
    return tabs[index];
  }

  @override
  bool contains(DockPanel panel) => tabs.contains(panel);

  DockLeaf withActive(int index) {
    if (tabs.isEmpty) return this;
    final next = index < 0
        ? 0
        : (index >= tabs.length ? tabs.length - 1 : index);
    if (next == active) return this;
    return DockLeaf(tabs: tabs, active: next);
  }

  @override
  Map<String, Object?> toJson() => {
    'tabs': [for (final tab in tabs) tab.name],
    'active': active,
  };

  static DockLeaf? fromJson(Object? json) {
    if (json is! Map || json['tabs'] is! List) return null;
    final rawTabs = json['tabs'] as List;
    if (rawTabs.isEmpty) return const DockLeaf(tabs: []);
    final tabs = <DockPanel>[];
    final active = _asInt(json['active']) ?? 0;
    var adjustedActive = active;
    for (var index = 0; index < rawTabs.length; index++) {
      final panel = _panel(rawTabs[index]);
      final dropped = panel == null || tabs.contains(panel);
      if (dropped) {
        if (index < active) adjustedActive--;
        continue;
      }
      tabs.add(panel);
    }
    if (tabs.isEmpty) return null;
    return DockLeaf(
      tabs: tabs,
      active: adjustedActive,
    ).withActive(adjustedActive);
  }
}

class DockSplit extends DockNode {
  const DockSplit({
    required this.axis,
    required this.ratio,
    required this.first,
    required this.second,
  });

  final Axis axis;
  final double ratio;
  final DockNode first;
  final DockNode second;

  DockSplit copy({double? ratio, DockNode? first, DockNode? second}) {
    return DockSplit(
      axis: axis,
      ratio: ratio ?? this.ratio,
      first: first ?? this.first,
      second: second ?? this.second,
    );
  }

  @override
  bool contains(DockPanel panel) =>
      first.contains(panel) || second.contains(panel);

  @override
  Map<String, Object?> toJson() => {
    'split': axis == Axis.horizontal ? 'h' : 'v',
    'ratio': ratio,
    'first': first.toJson(),
    'second': second.toJson(),
  };

  static DockNode? fromJson(Object? json) {
    if (json is! Map) return null;
    final first = DockNode.fromJson(json['first']);
    final second = DockNode.fromJson(json['second']);
    if (first == null) return second;
    if (second == null) return first;
    final ratio = _asDouble(json['ratio']);
    if (ratio == null) return null;
    final axis = json['split'] == 'v' ? Axis.vertical : Axis.horizontal;
    return DockSplit(
      axis: axis,
      ratio: _clampRatio(ratio),
      first: first,
      second: second,
    );
  }
}

class FloatingWindow {
  const FloatingWindow({required this.node, required this.rect});

  final DockNode node;
  final PanelRect rect;

  FloatingWindow copy({DockNode? node, PanelRect? rect}) =>
      FloatingWindow(node: node ?? this.node, rect: rect ?? this.rect);

  Map<String, Object?> toJson() => {...node.toJson(), ...rect.toJson()};

  static FloatingWindow? fromJson(Object? json) {
    if (json is! Map) return null;
    final rect = PanelRect.fromJson(json);
    if (rect == null) return null;
    final DockNode? node = json['tabs'] is List
        ? DockLeaf.fromJson(json)
        : DockNode.fromJson(json);
    if (node == null) return null;
    if (node is DockLeaf && node.tabs.isEmpty) return null;
    return FloatingWindow(node: node, rect: rect);
  }
}

class DockLayout {
  const DockLayout({
    required this.root,
    this.floating = const [],
    this.slots = const {},
  });

  final DockNode root;
  final List<FloatingWindow> floating;
  final Map<DockPanel, PanelSlot> slots;

  static DockLayout agents() {
    return DockLayout(
      root: DockSplit(
        axis: Axis.horizontal,
        ratio: 0.28,
        first: const DockLeaf(tabs: [DockPanel.threads]),
        second: const DockLeaf(tabs: [DockPanel.chat]),
      ),
    );
  }

  static DockLayout editor() {
    return DockLayout(
      root: DockSplit(
        axis: Axis.horizontal,
        ratio: 0.24,
        first: const DockLeaf(tabs: [DockPanel.threads]),
        second: DockSplit(
          axis: Axis.horizontal,
          ratio: 0.66,
          first: const DockLeaf(tabs: [DockPanel.editor]),
          second: const DockLeaf(tabs: [DockPanel.agent]),
        ),
      ),
    );
  }

  static DockLayout fallback(DockWorkspace workspace) =>
      workspace == DockWorkspace.editor ? editor() : agents();

  bool contains(DockPanel panel) {
    if (root.contains(panel)) return true;
    for (final window in floating) {
      if (window.node.contains(panel)) return true;
    }
    return false;
  }

  DockLayout copy({
    DockNode? root,
    List<FloatingWindow>? floating,
    Map<DockPanel, PanelSlot>? slots,
  }) {
    return DockLayout(
      root: root ?? this.root,
      floating: floating ?? this.floating,
      slots: slots ?? this.slots,
    );
  }

  DockLayout close(DockPanel panel) {
    if (!contains(panel)) return this;
    final captured = _capture(panel);
    final nextSlots = Map<DockPanel, PanelSlot>.of(slots);
    if (captured != null) nextSlots[panel] = captured;
    return _remove(panel).copy(slots: nextSlots);
  }

  DockLayout activate(DockPanel panel) {
    final nextRoot = _activate(root, panel);
    var floatingChanged = false;
    final nextFloating = <FloatingWindow>[];
    for (final window in floating) {
      final node = _activate(window.node, panel);
      if (!identical(node, window.node)) {
        floatingChanged = true;
        nextFloating.add(window.copy(node: node));
      } else {
        nextFloating.add(window);
      }
    }
    if (identical(nextRoot, root) && !floatingChanged) return this;
    return copy(
      root: nextRoot,
      floating: floatingChanged ? nextFloating : floating,
    );
  }

  DockLayout ensure(DockPanel panel, PanelSlot fallback) {
    if (contains(panel)) return activate(panel);
    var slot = slots[panel] ?? fallback;
    if (slot.floating == null &&
        slot.anchor == panel &&
        root is DockLeaf &&
        (root as DockLeaf).tabs.isEmpty) {
      return copy(
        root: DockLeaf(tabs: [panel]),
        slots: {...slots, panel: slot},
      );
    }
    if (slot.floating == null && !contains(slot.anchor)) {
      slot = contains(fallback.anchor) ? fallback : _orphanSlot(fallback);
    }
    if (slot.anchor == panel) slot = _orphanSlot(fallback);
    if (slot.floating != null) {
      return _addFloating(
        panel,
        slot.floating!,
      ).copy(slots: {...slots, panel: slot});
    }
    if (_floatingHas(floating, slot.anchor)) {
      return copy(
        floating: _placeInFloating(
          floating,
          slot.anchor,
          panel,
          slot.edge,
          slot.share,
        ),
        slots: {...slots, panel: slot},
      );
    }
    if (!contains(slot.anchor)) {
      final leaf = root is DockLeaf && (root as DockLeaf).tabs.isEmpty
          ? DockLeaf(tabs: [panel])
          : DockLeaf(tabs: [..._rootTabs(root), panel]);
      return copy(root: leaf, slots: {...slots, panel: slot});
    }
    return copy(
      root: _insert(root, slot.anchor, panel, slot.edge, slot.share),
      slots: {...slots, panel: slot},
    );
  }

  DockLayout move(DockPanel panel, DockPanel anchor, DockEdge edge) {
    if (panel == anchor || !contains(anchor)) return this;
    final removed = _remove(panel);
    if (!removed.contains(anchor)) return this;
    final share = edge == DockEdge.bottom || edge == DockEdge.top ? 0.34 : 0.32;
    final slot = PanelSlot(anchor: anchor, edge: edge, share: share);
    if (_floatingHas(removed.floating, anchor)) {
      return removed.copy(
        floating: _placeInFloating(
          removed.floating,
          anchor,
          panel,
          edge,
          share,
        ),
        slots: {...removed.slots, panel: slot},
      );
    }
    return removed.copy(
      root: _insert(removed.root, anchor, panel, edge, share),
      slots: {...removed.slots, panel: slot},
    );
  }

  DockLayout floatAt(DockPanel panel, PanelRect rect) {
    if (!contains(panel)) return this;
    final placed = rect.clamped();
    final captured = _capture(panel);
    final removed = _remove(panel);
    var anchor = captured?.anchor ?? DockPanel.threads;
    if (anchor == panel || !removed.contains(anchor)) {
      anchor = _firstPanel(removed.root) ?? anchor;
    }
    final slot = PanelSlot(
      anchor: anchor,
      edge: captured?.edge ?? DockEdge.right,
      share: captured?.share ?? 0.32,
      floating: placed,
    );
    return removed
        ._addFloating(panel, placed)
        .copy(slots: {...removed.slots, panel: slot});
  }

  DockLayout dockBack(DockPanel panel, PanelSlot fallback) {
    if (!contains(panel)) return this;
    final remembered = slots[panel];
    final parked = remembered?.parked() ?? fallback;
    final removed = _remove(panel);
    final anchor = parked.anchor;
    if (anchor != panel && removed.root.contains(anchor)) {
      return removed.copy(
        root: _insert(removed.root, anchor, panel, parked.edge, parked.share),
        slots: {...removed.slots, panel: parked},
      );
    }
    final rootAnchor = _firstPanel(removed.root);
    if (rootAnchor == null) {
      final slot = PanelSlot(anchor: panel, edge: DockEdge.center, share: 0.5);
      return removed.copy(
        root: DockLeaf(tabs: [panel]),
        slots: {...removed.slots, panel: slot},
      );
    }
    final slot = PanelSlot(
      anchor: rootAnchor,
      edge: DockEdge.center,
      share: 0.5,
    );
    return removed.copy(
      root: _insert(removed.root, rootAnchor, panel, DockEdge.center, 0.5),
      slots: {...removed.slots, panel: slot},
    );
  }

  DockLayout moveFloating(int index, PanelRect rect) {
    if (index < 0 || index >= floating.length) return this;
    final window = floating[index];
    final next = [...floating];
    next[index] = window.copy(rect: rect);
    final panel = _firstPanel(window.node);
    final nextSlots = Map<DockPanel, PanelSlot>.of(slots);
    if (panel != null) {
      final previous = slots[panel];
      nextSlots[panel] = PanelSlot(
        anchor: previous?.anchor ?? DockPanel.chat,
        edge: previous?.edge ?? DockEdge.right,
        share: previous?.share ?? 0.32,
        floating: rect,
      );
    }
    return copy(floating: next, slots: nextSlots);
  }

  DockLayout resizeInFloating(int index, List<int> path, double ratio) {
    if (index < 0 || index >= floating.length) return this;
    final window = floating[index];
    final node = _resize(window.node, path, 0, _clampRatio(ratio));
    if (identical(node, window.node)) return this;
    final next = [...floating];
    next[index] = window.copy(node: node);
    return copy(floating: next);
  }

  DockLayout resizeAt(List<int> path, double ratio) {
    final next = _resize(root, path, 0, _clampRatio(ratio));
    if (identical(next, root)) return this;
    return copy(root: next);
  }

  DockLayout sanitize(DockWorkspace workspace) {
    var layout = this;
    for (final panel in DockPanel.values) {
      if (!panelAllowed(workspace, panel) && layout.contains(panel)) {
        layout = layout.close(panel);
      }
    }
    return identical(layout, this) ? this : layout;
  }

  Map<String, Object?> toJson() => {
    'root': root.toJson(),
    'floating': [for (final window in floating) window.toJson()],
    'slots': {
      for (final entry in slots.entries) entry.key.name: entry.value.toJson(),
    },
  };

  static DockLayout? fromJson(Object? json, DockWorkspace workspace) {
    if (json is! Map) return null;
    final root = DockNode.fromJson(json['root']);
    if (root == null) return null;
    final floating = <FloatingWindow>[];
    if (json['floating'] is List) {
      for (final item in json['floating'] as List) {
        final window = FloatingWindow.fromJson(item);
        if (window != null) floating.add(window);
      }
    }
    final slots = <DockPanel, PanelSlot>{};
    final rawSlots = json['slots'];
    if (rawSlots is Map) {
      for (final entry in rawSlots.entries) {
        final panel = _panel(entry.key);
        final slot = PanelSlot.fromJson(entry.value);
        if (panel != null && slot != null) slots[panel] = slot;
      }
    }
    return DockLayout(
      root: root,
      floating: floating,
      slots: slots,
    ).sanitize(workspace);
  }

  PanelSlot? _capture(DockPanel panel) {
    for (final window in floating) {
      if (!window.node.contains(panel)) continue;
      final previous = slots[panel];
      return PanelSlot(
        anchor: previous?.anchor ?? DockPanel.chat,
        edge: previous?.edge ?? DockEdge.right,
        share: previous?.share ?? 0.32,
        floating: window.rect,
      );
    }
    return _captureNode(root, panel) ?? slots[panel];
  }

  PanelSlot? _captureNode(DockNode node, DockPanel panel) {
    if (node is DockLeaf) {
      if (!node.tabs.contains(panel) || node.tabs.length < 2) return null;
      final anchor = node.tabs.firstWhere((tab) => tab != panel);
      return PanelSlot(anchor: anchor, edge: DockEdge.center, share: 0.5);
    }
    final split = node as DockSplit;
    final firstLeaf = split.first;
    final secondLeaf = split.second;
    if (firstLeaf is DockLeaf &&
        firstLeaf.tabs.length == 1 &&
        firstLeaf.tabs.single == panel) {
      final anchor = _firstPanel(secondLeaf);
      if (anchor == null) return null;
      return PanelSlot(
        anchor: anchor,
        edge: split.axis == Axis.horizontal ? DockEdge.left : DockEdge.top,
        share: split.ratio,
      );
    }
    if (secondLeaf is DockLeaf &&
        secondLeaf.tabs.length == 1 &&
        secondLeaf.tabs.single == panel) {
      final anchor = _firstPanel(firstLeaf);
      if (anchor == null) return null;
      return PanelSlot(
        anchor: anchor,
        edge: split.axis == Axis.horizontal ? DockEdge.right : DockEdge.bottom,
        share: 1 - split.ratio,
      );
    }
    if (split.first.contains(panel)) return _captureNode(split.first, panel);
    if (split.second.contains(panel)) return _captureNode(split.second, panel);
    return null;
  }

  DockLayout _remove(DockPanel panel) {
    final nextRoot = _strip(root, panel) ?? const DockLeaf(tabs: []);
    final nextFloating = _stripFloating(floating, panel);
    if (identical(nextRoot, root) && identical(nextFloating, floating)) {
      return this;
    }
    return copy(root: nextRoot, floating: nextFloating);
  }

  DockLayout _addFloating(DockPanel panel, PanelRect rect) {
    return copy(
      floating: [
        ...floating,
        FloatingWindow(
          node: DockLeaf(tabs: [panel]),
          rect: rect.clamped(),
        ),
      ],
    );
  }

  PanelSlot _orphanSlot(PanelSlot fallback) {
    final anchor = _firstPanel(root);
    if (anchor == null) return fallback;
    return PanelSlot(anchor: anchor, edge: DockEdge.center, share: 0.5);
  }
}

DockNode? _strip(DockNode node, DockPanel panel) {
  switch (node) {
    case DockLeaf(:final tabs, :final active):
      if (!tabs.contains(panel)) return node;
      final next = [...tabs]..remove(panel);
      if (next.isEmpty) return null;
      final removedAt = tabs.indexOf(panel);
      var index = active;
      if (removedAt < active) index -= 1;
      if (index >= next.length) index = next.length - 1;
      if (index < 0) index = 0;
      return DockLeaf(tabs: next, active: index);
    case DockSplit():
      final first = _strip(node.first, panel);
      final second = _strip(node.second, panel);
      if (first == null && second == null) return null;
      if (first == null) return second;
      if (second == null) return first;
      if (identical(first, node.first) && identical(second, node.second)) {
        return node;
      }
      return node.copy(first: first, second: second);
  }
}

List<FloatingWindow> _stripFloating(
  List<FloatingWindow> windows,
  DockPanel panel,
) {
  var changed = false;
  final next = <FloatingWindow>[];
  for (final window in windows) {
    final node = _strip(window.node, panel);
    if (identical(node, window.node)) {
      next.add(window);
      continue;
    }
    changed = true;
    if (node != null) next.add(window.copy(node: node));
  }
  return changed ? next : windows;
}

DockNode _activate(DockNode node, DockPanel panel) {
  switch (node) {
    case DockLeaf(:final tabs, :final active):
      final index = tabs.indexOf(panel);
      if (index < 0 || index == active) return node;
      return node.withActive(index);
    case DockSplit():
      if (node.first.contains(panel)) {
        final first = _activate(node.first, panel);
        if (identical(first, node.first)) return node;
        return node.copy(first: first);
      }
      if (node.second.contains(panel)) {
        final second = _activate(node.second, panel);
        if (identical(second, node.second)) return node;
        return node.copy(second: second);
      }
      return node;
  }
}

DockNode _insert(
  DockNode node,
  DockPanel anchor,
  DockPanel panel,
  DockEdge edge,
  double share,
) {
  switch (node) {
    case DockLeaf():
      if (!node.tabs.contains(anchor) || node.tabs.contains(panel)) return node;
      if (edge == DockEdge.center) {
        return DockLeaf(tabs: [...node.tabs, panel], active: node.tabs.length);
      }
      return _wrap(node, panel, edge, share);
    case DockSplit():
      if (node.first.contains(anchor)) {
        final first = _insert(node.first, anchor, panel, edge, share);
        if (identical(first, node.first)) return node;
        return node.copy(first: first);
      }
      if (node.second.contains(anchor)) {
        final second = _insert(node.second, anchor, panel, edge, share);
        if (identical(second, node.second)) return node;
        return node.copy(second: second);
      }
      return node;
  }
}

List<FloatingWindow> _placeInFloating(
  List<FloatingWindow> windows,
  DockPanel anchor,
  DockPanel panel,
  DockEdge edge,
  double share,
) {
  var changed = false;
  final next = <FloatingWindow>[];
  for (final window in windows) {
    if (!window.node.contains(anchor)) {
      next.add(window);
      continue;
    }
    final inserted = _insert(window.node, anchor, panel, edge, share);
    if (identical(inserted, window.node)) {
      next.add(window);
      continue;
    }
    changed = true;
    next.add(window.copy(node: inserted));
  }
  return changed ? next : windows;
}

DockSplit _wrap(DockNode anchor, DockPanel panel, DockEdge edge, double share) {
  final incoming = DockLeaf(tabs: [panel]);
  final horizontal = edge == DockEdge.left || edge == DockEdge.right;
  final incomingFirst = edge == DockEdge.left || edge == DockEdge.top;
  final ratio = _clampRatio(incomingFirst ? share : 1 - share);
  return DockSplit(
    axis: horizontal ? Axis.horizontal : Axis.vertical,
    ratio: ratio,
    first: incomingFirst ? incoming : anchor,
    second: incomingFirst ? anchor : incoming,
  );
}

DockNode _resize(DockNode node, List<int> path, int depth, double ratio) {
  if (node is! DockSplit) return node;
  if (depth == path.length) {
    if ((node.ratio - ratio).abs() < 0.0001) return node;
    return node.copy(ratio: ratio);
  }
  final takeFirst = path[depth] == 0;
  if (takeFirst) {
    final first = _resize(node.first, path, depth + 1, ratio);
    if (identical(first, node.first)) return node;
    return node.copy(first: first);
  }
  final second = _resize(node.second, path, depth + 1, ratio);
  if (identical(second, node.second)) return node;
  return node.copy(second: second);
}

bool _floatingHas(List<FloatingWindow> windows, DockPanel panel) {
  for (final window in windows) {
    if (window.node.contains(panel)) return true;
  }
  return false;
}

DockPanel? _firstPanel(DockNode node) {
  switch (node) {
    case DockLeaf():
      return node.tabs.isEmpty ? null : node.tabs.first;
    case DockSplit():
      return _firstPanel(node.first) ?? _firstPanel(node.second);
  }
}

List<DockPanel> _rootTabs(DockNode node) {
  if (node is DockLeaf) return node.tabs;
  return const [];
}

double _clampRatio(double value) {
  if (value < 0.18) return 0.18;
  if (value > 0.82) return 0.82;
  return value;
}

double _clampShare(double value) {
  if (value < 0.18) return 0.18;
  if (value > 0.82) return 0.82;
  return value;
}

double? _asDouble(Object? value) {
  if (value is num) return value.toDouble();
  return null;
}

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.round();
  return null;
}

DockPanel? _panel(Object? name) {
  if (name is! String) return null;
  for (final panel in DockPanel.values) {
    if (panel.name == name) return panel;
  }
  return null;
}

DockEdge? _edge(Object? name) {
  if (name is! String) return null;
  for (final edge in DockEdge.values) {
    if (edge.name == name) return edge;
  }
  return null;
}
