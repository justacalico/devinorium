import 'dart:convert';

import 'package:devinorium_frontend/layout/thread_dock_layout.dart';
import 'package:devinorium_frontend/layout/thread_dock_store.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

ThreadDockLayout twoPaneLayout() {
  final opened = ThreadDockLayout.empty().open('a');
  final leaf = opened.root as ThreadDockLeaf;
  return opened.addTab('b', leaf.id).move('a', leaf.id, ThreadDockEdge.right);
}

void main() {
  group('ThreadDockLayout', () {
    test('opening a thread creates the first pane', () {
      final layout = ThreadDockLayout.empty().open('a');
      final leaf = layout.root as ThreadDockLeaf;
      expect(leaf.threadIds, ['a']);
      expect(layout.focusedLeafId, leaf.id);

      final split = twoPaneLayout();
      expect(split.containsThread('a'), isTrue);
      expect(split.containsThread('b'), isTrue);
      expect(split.focusedLeaf?.currentThreadId, 'a');
    });

    test('clicking another thread replaces the focused tab', () {
      final layout = ThreadDockLayout.empty().open('a').open('b');
      final leaf = layout.root as ThreadDockLeaf;
      expect(leaf.threadIds, ['b']);
      expect(layout.containsThread('a'), isFalse);
    });

    test('center drops group threads as tabs', () {
      final split = twoPaneLayout();
      final aLeaf = split.leafForThread('a')!;
      final bLeaf = split.leafForThread('b')!;
      final grouped = split.move('a', bLeaf.id, ThreadDockEdge.center);

      expect(grouped.containsThread('a'), isTrue);
      expect(grouped.leafById(bLeaf.id)!.threadIds, ['b', 'a']);
      expect(grouped.leafById(bLeaf.id)!.active, 1);
      expect(grouped.leafById(aLeaf.id), isNull);
    });

    test('edge drops split horizontally or vertically', () {
      final right = twoPaneLayout();
      final horizontal = right.root as ThreadDockSplit;
      expect(horizontal.axis, Axis.horizontal);
      expect((horizontal.second as ThreadDockLeaf).threadIds, ['a']);
      expect((horizontal.first as ThreadDockLeaf).threadIds, ['b']);

      final bLeaf = right.leafForThread('b')!;
      final bottom = right.move('a', bLeaf.id, ThreadDockEdge.bottom);
      final outer = bottom.root as ThreadDockSplit;
      expect(outer.axis, Axis.vertical);
    });

    test('moving a thread out of a split collapses the empty pane', () {
      final opened = ThreadDockLayout.empty().open('a');
      final leaf = opened.root as ThreadDockLeaf;
      final withTabs = opened.addTab('b', leaf.id);
      final split = withTabs.move('a', leaf.id, ThreadDockEdge.right);
      final aLeaf = split.leafForThread('a')!;
      final bLeaf = split.leafForThread('b')!;
      final moved = split.move('a', bLeaf.id, ThreadDockEdge.center);

      expect(moved.containsThread('a'), isTrue);
      expect(moved.leafById(aLeaf.id), isNull);
      expect(moved.root, isA<ThreadDockLeaf>());
    });

    test('closing an earlier tab keeps the current tab selected', () {
      final opened = ThreadDockLayout.empty().open('a');
      final leaf = opened.root as ThreadDockLeaf;
      final grouped = opened
          .addTab('b', leaf.id)
          .addTab('c', leaf.id)
          .activate('c');
      final closed = grouped.close('a');
      final nextLeaf = closed.root as ThreadDockLeaf;

      expect(nextLeaf.threadIds, ['b', 'c']);
      expect(nextLeaf.currentThreadId, 'c');
    });

    test('closing the last tab empties the workspace', () {
      final layout = ThreadDockLayout.empty().open('a').close('a');
      expect(layout.root, isNull);
      expect(layout.focusedLeafId, isNull);
      expect(layout.isEmpty, isTrue);
    });

    test('resize clamps ratios and nested paths reach the inner split', () {
      final resized = twoPaneLayout().resizeAt(const [], 0.01);
      expect((resized.root as ThreadDockSplit).ratio, 0.18);

      const inner = ThreadDockSplit(
        axis: Axis.vertical,
        ratio: 0.5,
        first: ThreadDockLeaf(id: 'inner-a', threadIds: ['a']),
        second: ThreadDockLeaf(id: 'inner-b', threadIds: ['b']),
      );
      const root = ThreadDockSplit(
        axis: Axis.horizontal,
        ratio: 0.4,
        first: inner,
        second: ThreadDockLeaf(id: 'outer', threadIds: ['c']),
      );
      const layout = ThreadDockLayout(
        root: root,
        focusedLeafId: 'inner-a',
        nextLeafNumber: 4,
      );
      final nested = layout.resizeAt(const [0], 0.7);
      final outer = nested.root as ThreadDockSplit;
      expect(outer.ratio, 0.4);
      expect((outer.first as ThreadDockSplit).ratio, 0.7);
    });

    test('json round-trips and rejects duplicate threads', () {
      final layout = twoPaneLayout();
      final decoded = ThreadDockLayout.fromJson(
        jsonDecode(jsonEncode(layout.toJson())),
      );
      expect(jsonEncode(decoded.toJson()), jsonEncode(layout.toJson()));

      final duplicate = ThreadDockLayout.fromJson({
        'root': {
          'split': 'h',
          'ratio': 0.5,
          'first': {
            'leaf': 'one',
            'threads': ['a'],
            'active': 0,
          },
          'second': {
            'leaf': 'two',
            'threads': ['a'],
            'active': 0,
          },
        },
      });
      expect(duplicate.isEmpty, isTrue);
    });

    test('replacementFor prefers a neighboring tab in the same group', () {
      final opened = ThreadDockLayout.empty().open('a');
      final leaf = opened.root as ThreadDockLeaf;
      final grouped = opened.addTab('b', leaf.id);
      expect(grouped.replacementFor('b'), 'a');
      expect(grouped.replacementFor('missing'), isNull);
    });
  });

  group('ThreadDockStore', () {
    test('persists and restores the dock tree', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = ThreadDockStore(prefs: prefs);
      await store.load();
      store.open('a');
      final leaf = store.layout.root as ThreadDockLeaf;
      store.update(store.layout.addTab('b', leaf.id));
      store.move('a', leaf.id, ThreadDockEdge.right);
      await store.flush();

      final restored = ThreadDockStore(prefs: prefs);
      await restored.load();
      expect(restored.layout.containsThread('a'), isTrue);
      expect(restored.layout.root, isA<ThreadDockSplit>());
      store.dispose();
      restored.dispose();
    });

    test('keeps layouts separate per server namespace', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = ThreadDockStore(prefs: prefs);
      await store.setNamespace('one');
      store.open('a');
      await store.flush();
      await store.setNamespace('two');
      store.open('b');
      await store.flush();
      await store.setNamespace('one');

      expect(store.layout.containsThread('a'), isTrue);
      expect(store.layout.containsThread('b'), isFalse);
      store.dispose();
    });

    test('corrupt preferences fall back to an empty workspace', () async {
      SharedPreferences.setMockInitialValues({ThreadDockStore.storageKey: '{'});
      final store = ThreadDockStore(
        prefs: await SharedPreferences.getInstance(),
      );
      await store.load();
      expect(store.loaded, isTrue);
      expect(store.layout.isEmpty, isTrue);
      store.dispose();
    });
  });
}
