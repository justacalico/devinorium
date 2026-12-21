import 'package:flutter/painting.dart';

enum ThreadDockEdge { left, right, top, bottom, center }

sealed class ThreadDockNode {
  const ThreadDockNode();

  bool containsThread(String threadId);

  Map<String, Object?> toJson();

  static ThreadDockNode? fromJson(Object? json) {
    if (json is! Map) return null;
    if (json['threads'] is List) return ThreadDockLeaf.fromJson(json);
    if (json['split'] != null) return ThreadDockSplit.fromJson(json);
    return null;
  }
}

class ThreadDockLeaf extends ThreadDockNode {
  const ThreadDockLeaf({
    required this.id,
    required this.threadIds,
    this.active = 0,
  });

  final String id;
  final List<String> threadIds;
  final int active;

  String? get currentThreadId {
    if (threadIds.isEmpty) return null;
    final index = active < 0
        ? 0
        : active >= threadIds.length
        ? threadIds.length - 1
        : active;
    return threadIds[index];
  }

  ThreadDockLeaf copy({List<String>? threadIds, int? active}) {
    return ThreadDockLeaf(
      id: id,
      threadIds: threadIds ?? this.threadIds,
      active: active ?? this.active,
    ).clamped();
  }

  ThreadDockLeaf clamped() {
    if (threadIds.isEmpty || active < 0 || active >= threadIds.length) {
      final next = threadIds.isEmpty ? 0 : threadIds.length - 1;
      if (active == next) return this;
      return ThreadDockLeaf(id: id, threadIds: threadIds, active: next);
    }
    return this;
  }

  @override
  bool containsThread(String threadId) => threadIds.contains(threadId);

  @override
  Map<String, Object?> toJson() => {
    'leaf': id,
    'threads': threadIds,
    'active': active,
  };

  static ThreadDockLeaf? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['leaf'];
    final rawThreads = json['threads'];
    if (id is! String || id.isEmpty || rawThreads is! List) return null;
    final threads = <String>[];
    for (final value in rawThreads) {
      if (value is String && value.isNotEmpty && !threads.contains(value)) {
        threads.add(value);
      }
    }
    if (threads.isEmpty) return null;
    final active = json['active'] is num ? (json['active'] as num).toInt() : 0;
    return ThreadDockLeaf(id: id, threadIds: threads, active: active).clamped();
  }
}

class ThreadDockSplit extends ThreadDockNode {
  const ThreadDockSplit({
    required this.axis,
    required this.ratio,
    required this.first,
    required this.second,
  });

  final Axis axis;
  final double ratio;
  final ThreadDockNode first;
  final ThreadDockNode second;

  ThreadDockSplit copy({
    double? ratio,
    ThreadDockNode? first,
    ThreadDockNode? second,
  }) {
    return ThreadDockSplit(
      axis: axis,
      ratio: ratio ?? this.ratio,
      first: first ?? this.first,
      second: second ?? this.second,
    );
  }

  @override
  bool containsThread(String threadId) =>
      first.containsThread(threadId) || second.containsThread(threadId);

  @override
  Map<String, Object?> toJson() => {
    'split': axis == Axis.horizontal ? 'h' : 'v',
    'ratio': ratio,
    'first': first.toJson(),
    'second': second.toJson(),
  };

  static ThreadDockNode? fromJson(Object? json) {
    if (json is! Map) return null;
    final first = ThreadDockNode.fromJson(json['first']);
    final second = ThreadDockNode.fromJson(json['second']);
    final ratio = json['ratio'];
    if (first == null || second == null || ratio is! num) return null;
    return ThreadDockSplit(
      axis: json['split'] == 'v' ? Axis.vertical : Axis.horizontal,
      ratio: _clampRatio(ratio.toDouble()),
      first: first,
      second: second,
    );
  }
}

class ThreadDockLayout {
  const ThreadDockLayout({
    required this.root,
    required this.focusedLeafId,
    required this.nextLeafNumber,
  });

  final ThreadDockNode? root;
  final String? focusedLeafId;
  final int nextLeafNumber;

  factory ThreadDockLayout.empty() => const ThreadDockLayout(
    root: null,
    focusedLeafId: null,
    nextLeafNumber: 1,
  );

  bool containsThread(String threadId) =>
      root?.containsThread(threadId) ?? false;

  bool get isEmpty => root == null;

  List<String> get threadIds {
    final ids = <String>[];
    void visit(ThreadDockNode? node) {
      if (node is ThreadDockLeaf) {
        ids.addAll(node.threadIds);
      } else if (node is ThreadDockSplit) {
        visit(node.first);
        visit(node.second);
      }
    }

    visit(root);
    return ids;
  }

  ThreadDockLeaf? leafForThread(String threadId) =>
      _leafForThread(root, threadId);

  ThreadDockLeaf? leafById(String leafId) => _leafById(root, leafId);

  ThreadDockLeaf? get focusedLeaf =>
      leafById(focusedLeafId ?? '') ?? _firstLeaf(root);

  String? replacementFor(String threadId) {
    final leaf = leafForThread(threadId);
    if (leaf == null) return null;
    if (leaf.threadIds.length > 1) {
      final index = leaf.threadIds.indexOf(threadId);
      if (index > 0) return leaf.threadIds[index - 1];
      return leaf.threadIds[1];
    }
    for (final id in threadIds) {
      if (id != threadId) return id;
    }
    return null;
  }

  ThreadDockLayout copy({
    ThreadDockNode? root,
    bool clearRoot = false,
    String? focusedLeafId,
    bool clearFocusedLeaf = false,
    int? nextLeafNumber,
  }) {
    return ThreadDockLayout(
      root: clearRoot ? null : root ?? this.root,
      focusedLeafId: clearFocusedLeaf
          ? null
          : focusedLeafId ?? this.focusedLeafId,
      nextLeafNumber: nextLeafNumber ?? this.nextLeafNumber,
    );
  }

  ThreadDockLayout open(String threadId) {
    if (threadId.isEmpty) return this;
    if (containsThread(threadId)) return activate(threadId);
    final leaf = focusedLeaf;
    if (leaf == null) {
      final id = _newLeafId(nextLeafNumber);
      return copy(
        root: ThreadDockLeaf(id: id, threadIds: [threadId]),
        focusedLeafId: id,
        nextLeafNumber: nextLeafNumber + 1,
      );
    }
    final current = leaf.currentThreadId;
    final threads = [...leaf.threadIds];
    if (current == null) {
      threads.add(threadId);
    } else {
      threads[leaf.active.clamp(0, threads.length - 1)] = threadId;
    }
    return copy(
      root: _replaceLeaf(root, leaf.id, leaf.copy(threadIds: threads)),
      focusedLeafId: leaf.id,
    );
  }

  ThreadDockLayout addTab(String threadId, String leafId) {
    if (threadId.isEmpty) return this;
    if (containsThread(threadId)) {
      final existing = leafForThread(threadId);
      if (existing?.id == leafId) return activate(threadId);
    }
    final target = leafById(leafId);
    if (target == null) return this;
    final removed = _remove(threadId);
    final targetAfterRemoval = removed.leafById(leafId);
    if (targetAfterRemoval == null) return this;
    final threads = [...targetAfterRemoval.threadIds, threadId];
    return removed.copy(
      root: _replaceLeaf(
        removed.root,
        leafId,
        targetAfterRemoval.copy(threadIds: threads, active: threads.length - 1),
      ),
      focusedLeafId: leafId,
    );
  }

  ThreadDockLayout move(
    String threadId,
    String targetLeafId,
    ThreadDockEdge edge,
  ) {
    if (edge == ThreadDockEdge.center) return addTab(threadId, targetLeafId);
    if (threadId.isEmpty) return this;
    final target = leafById(targetLeafId);
    if (target == null) return this;
    final source = leafForThread(threadId);
    if (source?.id == targetLeafId && target.threadIds.length == 1) {
      return activate(threadId);
    }
    final removed = _remove(threadId);
    final targetAfterRemoval = removed.leafById(targetLeafId);
    if (targetAfterRemoval == null) return this;
    final newId = _newLeafId(removed.nextLeafNumber);
    final newLeaf = ThreadDockLeaf(id: newId, threadIds: [threadId]);
    final horizontal =
        edge == ThreadDockEdge.left || edge == ThreadDockEdge.right;
    final newFirst = edge == ThreadDockEdge.left || edge == ThreadDockEdge.top;
    final split = ThreadDockSplit(
      axis: horizontal ? Axis.horizontal : Axis.vertical,
      ratio: 0.5,
      first: newFirst ? newLeaf : targetAfterRemoval,
      second: newFirst ? targetAfterRemoval : newLeaf,
    );
    return removed.copy(
      root: _replaceNode(removed.root, targetAfterRemoval, split),
      focusedLeafId: newId,
      nextLeafNumber: removed.nextLeafNumber + 1,
    );
  }

  ThreadDockLayout activate(String threadId) {
    final leaf = leafForThread(threadId);
    if (leaf == null) return this;
    final index = leaf.threadIds.indexOf(threadId);
    if (leaf.active == index && focusedLeafId == leaf.id) return this;
    return copy(
      root: _replaceLeaf(root, leaf.id, leaf.copy(active: index)),
      focusedLeafId: leaf.id,
    );
  }

  ThreadDockLayout focusLeaf(String leafId) {
    if (leafById(leafId) == null || focusedLeafId == leafId) return this;
    return copy(focusedLeafId: leafId);
  }

  ThreadDockLayout close(String threadId) => _remove(threadId);

  ThreadDockLayout resizeAt(List<int> path, double ratio) {
    final next = _resize(root, path, 0, _clampRatio(ratio));
    if (identical(next, root)) return this;
    return copy(root: next);
  }

  Map<String, Object?> toJson() => {
    'v': 1,
    'root': root?.toJson(),
    'focusedLeaf': focusedLeafId,
    'nextLeaf': nextLeafNumber,
  };

  static ThreadDockLayout fromJson(Object? json) {
    if (json is! Map) return ThreadDockLayout.empty();
    final root = ThreadDockNode.fromJson(json['root']);
    final focused = json['focusedLeaf'];
    final next = json['nextLeaf'];
    if (root == null) return ThreadDockLayout.empty();
    final ids = <String>{};
    final leafIds = <String>{};
    var valid = true;
    void visit(ThreadDockNode node) {
      if (node is ThreadDockLeaf) {
        if (!leafIds.add(node.id)) valid = false;
        for (final id in node.threadIds) {
          if (!ids.add(id)) valid = false;
        }
      } else if (node is ThreadDockSplit) {
        visit(node.first);
        visit(node.second);
      }
    }

    visit(root);
    if (!valid) return ThreadDockLayout.empty();
    final layout = ThreadDockLayout(
      root: root,
      focusedLeafId: focused is String && leafIds.contains(focused)
          ? focused
          : null,
      nextLeafNumber: next is num && next.toInt() > 0 ? next.toInt() : 1,
    );
    return layout.focusedLeafId == null
        ? layout.copy(focusedLeafId: _firstLeaf(layout.root)?.id)
        : layout;
  }

  ThreadDockLayout _remove(String threadId) {
    if (!containsThread(threadId)) return this;
    final nextRoot = _strip(root, threadId);
    var nextFocus = focusedLeafId;
    if (nextFocus != null && _leafById(nextRoot, nextFocus) == null) {
      nextFocus = _firstLeaf(nextRoot)?.id;
    }
    return ThreadDockLayout(
      root: nextRoot,
      focusedLeafId: nextRoot == null ? null : nextFocus,
      nextLeafNumber: nextLeafNumber,
    );
  }

  static String _newLeafId(int number) => 'leaf-$number';
}

ThreadDockLeaf? _leafForThread(ThreadDockNode? node, String threadId) {
  if (node is ThreadDockLeaf) {
    return node.threadIds.contains(threadId) ? node : null;
  }
  if (node is ThreadDockSplit) {
    return _leafForThread(node.first, threadId) ??
        _leafForThread(node.second, threadId);
  }
  return null;
}

ThreadDockLeaf? _leafById(ThreadDockNode? node, String leafId) {
  if (node is ThreadDockLeaf) {
    return node.id == leafId ? node : null;
  }
  if (node is ThreadDockSplit) {
    return _leafById(node.first, leafId) ?? _leafById(node.second, leafId);
  }
  return null;
}

ThreadDockLeaf? _firstLeaf(ThreadDockNode? node) {
  if (node is ThreadDockLeaf) return node;
  if (node is ThreadDockSplit) {
    return _firstLeaf(node.first) ?? _firstLeaf(node.second);
  }
  return null;
}

ThreadDockNode? _strip(ThreadDockNode? node, String threadId) {
  if (node is ThreadDockLeaf) {
    final removedIndex = node.threadIds.indexOf(threadId);
    final threads = [...node.threadIds]..remove(threadId);
    if (threads.isEmpty) return null;
    var active = node.active;
    if (removedIndex >= 0 && removedIndex < active) active--;
    if (active >= threads.length) active = threads.length - 1;
    return node.copy(threadIds: threads, active: active);
  }
  if (node is ThreadDockSplit) {
    final first = _strip(node.first, threadId);
    final second = _strip(node.second, threadId);
    if (first == null) {
      return second;
    }
    if (second == null) {
      return first;
    }
    if (identical(first, node.first) && identical(second, node.second)) {
      return node;
    }
    return node.copy(first: first, second: second);
  }
  return null;
}

ThreadDockNode? _replaceLeaf(
  ThreadDockNode? node,
  String leafId,
  ThreadDockLeaf replacement,
) {
  if (node is ThreadDockLeaf) {
    return node.id == leafId ? replacement : node;
  }
  if (node is ThreadDockSplit) {
    final first = _replaceLeaf(node.first, leafId, replacement);
    final second = _replaceLeaf(node.second, leafId, replacement);
    if (identical(first, node.first) && identical(second, node.second)) {
      return node;
    }
    return node.copy(first: first, second: second);
  }
  return node;
}

ThreadDockNode? _replaceNode(
  ThreadDockNode? node,
  ThreadDockNode old,
  ThreadDockNode replacement,
) {
  if (identical(node, old)) {
    return replacement;
  }
  if (node is ThreadDockSplit) {
    final first = _replaceNode(node.first, old, replacement);
    final second = _replaceNode(node.second, old, replacement);
    if (identical(first, node.first) && identical(second, node.second)) {
      return node;
    }
    return node.copy(first: first, second: second);
  }
  return node;
}

ThreadDockNode? _resize(
  ThreadDockNode? node,
  List<int> path,
  int depth,
  double ratio,
) {
  if (node is! ThreadDockSplit) return node;
  if (depth == path.length) return node.copy(ratio: ratio);
  final branch = path[depth];
  if (branch == 0) {
    return node.copy(first: _resize(node.first, path, depth + 1, ratio));
  }
  if (branch == 1) {
    return node.copy(second: _resize(node.second, path, depth + 1, ratio));
  }
  return node;
}

double _clampRatio(double value) {
  if (value < 0.18) return 0.18;
  if (value > 0.82) return 0.82;
  return value;
}
