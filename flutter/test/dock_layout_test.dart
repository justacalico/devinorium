import 'dart:convert';

import 'package:devinorium_frontend/layout/dock_layout.dart';
import 'package:devinorium_frontend/layout/layout_store.dart';
import 'package:devinorium_frontend/layout/panel_actions.dart';
import 'package:devinorium_frontend/state/app_state.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('DockLayout', () {
    test('default agents layout is threads beside chat', () {
      final layout = DockLayout.agents();
      expect(layout.contains(DockPanel.threads), isTrue);
      expect(layout.contains(DockPanel.chat), isTrue);
      expect(layout.contains(DockPanel.terminal), isFalse);
      final root = layout.root as DockSplit;
      expect(root.axis, Axis.horizontal);
      expect(root.ratio, 0.28);
    });

    test('round-trips through json', () {
      final moved = DockLayout.agents()
          .ensure(
            DockPanel.terminal,
            defaultSlot(DockWorkspace.agents, DockPanel.terminal),
          )
          .floatAt(DockPanel.browser, const PanelRect(40, 50, 420, 300));
      final decoded = DockLayout.fromJson(
        jsonDecode(jsonEncode(moved.toJson())),
        DockWorkspace.agents,
      );
      expect(jsonEncode(decoded!.toJson()), jsonEncode(moved.toJson()));
    });

    test('opening a panel docks it on the remembered edge', () {
      final slot = defaultSlot(DockWorkspace.agents, DockPanel.browser);
      expect(slot.edge, DockEdge.right);
      final layout = DockLayout.agents().ensure(DockPanel.browser, slot);
      final root = layout.root as DockSplit;
      final main = root.second as DockSplit;
      expect(main.axis, Axis.horizontal);
      expect((main.second as DockLeaf).tabs, [DockPanel.browser]);
      expect(layout.contains(DockPanel.chat), isTrue);
    });

    test('closing a panel restores that spot the next time it opens', () {
      final slot = defaultSlot(DockWorkspace.agents, DockPanel.browser);
      final opened = DockLayout.agents().ensure(DockPanel.browser, slot);
      final moved = opened.move(
        DockPanel.browser,
        DockPanel.threads,
        DockEdge.bottom,
      );
      final closed = moved.close(DockPanel.browser);
      expect(closed.contains(DockPanel.browser), isFalse);
      final again = closed.ensure(DockPanel.browser, slot);
      final root = again.root as DockSplit;
      final side = root.first as DockSplit;
      expect(side.axis, Axis.vertical);
      expect((side.second as DockLeaf).tabs, [DockPanel.browser]);
    });

    test('legacy sidebar tool panels are dropped from saved layouts', () {
      final decoded = DockLayout.fromJson({
        'root': {
          'split': 'h',
          'ratio': 0.28,
          'first': {
            'tabs': ['files', 'threads', 'terminal'],
            'active': 1,
          },
          'second': {
            'split': 'v',
            'ratio': 0.66,
            'first': {
              'tabs': ['chat'],
              'active': 0,
            },
            'second': {
              'tabs': ['files'],
              'active': 0,
            },
          },
        },
        'floating': [
          {
            'tabs': ['git'],
            'active': 0,
            'x': 20.0,
            'y': 20.0,
            'w': 420.0,
            'h': 300.0,
          },
        ],
        'slots': {
          'review': {'anchor': 'chat', 'edge': 'right', 'share': 0.32},
        },
      }, DockWorkspace.agents);

      final root = decoded!.root as DockSplit;
      final side = root.first as DockLeaf;
      expect(side.tabs, [DockPanel.threads, DockPanel.terminal]);
      expect(side.active, 0);
      expect((root.second as DockLeaf).tabs, [DockPanel.chat]);
      expect(decoded.floating, isEmpty);
      expect(decoded.slots, isEmpty);
    });

    test('dropping on an edge splits, dropping on the center tabs', () {
      final layout = DockLayout.agents().move(
        DockPanel.chat,
        DockPanel.threads,
        DockEdge.center,
      );
      final leaf = layout.root as DockLeaf;
      expect(leaf.tabs, [DockPanel.threads, DockPanel.chat]);
      expect(leaf.active, 1);
    });

    test('closing the last tab in a split collapses it', () {
      final layout = DockLayout.agents()
          .ensure(
            DockPanel.terminal,
            defaultSlot(DockWorkspace.agents, DockPanel.terminal),
          )
          .close(DockPanel.terminal);
      final root = layout.root as DockSplit;
      expect(root.second, isA<DockLeaf>());
      expect((root.second as DockLeaf).tabs, [DockPanel.chat]);
    });

    test('an edge drop on a float splits that window', () {
      final floating = DockLayout.agents().floatAt(
        DockPanel.chat,
        const PanelRect(40, 40, 480, 320),
      );
      final split = floating.move(
        DockPanel.threads,
        DockPanel.chat,
        DockEdge.left,
      );
      expect(split.root.contains(DockPanel.threads), isFalse);
      final node = split.floating.single.node as DockSplit;
      expect(node.axis, Axis.horizontal);
      expect((node.first as DockLeaf).tabs, [DockPanel.threads]);
      expect((node.second as DockLeaf).tabs, [DockPanel.chat]);
      final decoded = DockLayout.fromJson(
        jsonDecode(jsonEncode(split.toJson())),
        DockWorkspace.agents,
      );
      expect(decoded!.floating.single.node, isA<DockSplit>());
    });

    test('a float dragged past the edge comes back', () {
      const bounds = Size(500, 400);
      final parked = const PanelRect(900, -40, 400, 300).placedWithin(bounds);
      expect(parked.x, 100);
      expect(parked.y, 0);
      expect(parked.w, 400);
      final nudged = parked.shift(const Offset(-30, 12)).placedWithin(bounds);
      expect(nudged.x, 70);
      expect(nudged.y, 12);
    });

    test(
      'docking a panel out of a fully floated workspace lands in the root',
      () {
        final floated = DockLayout.agents()
            .floatAt(DockPanel.chat, const PanelRect(12, 16, 480, 320))
            .move(DockPanel.threads, DockPanel.chat, DockEdge.left);
        expect((floated.root as DockLeaf).tabs, isEmpty);
        final chatBack = floated.dockBack(
          DockPanel.chat,
          defaultSlot(DockWorkspace.agents, DockPanel.chat),
        );
        expect(chatBack.root.contains(DockPanel.chat), isTrue);
        expect(chatBack.floating.single.node.contains(DockPanel.chat), isFalse);
        expect(
          chatBack.floating.single.node.contains(DockPanel.threads),
          isTrue,
        );
        final both = chatBack.dockBack(
          DockPanel.threads,
          defaultSlot(DockWorkspace.agents, DockPanel.threads),
        );
        expect(both.floating, isEmpty);
        expect(both.root.contains(DockPanel.threads), isTrue);
        expect(both.root.contains(DockPanel.chat), isTrue);
        final closed = chatBack.close(DockPanel.chat);
        final reopened = closed.ensure(
          DockPanel.chat,
          defaultSlot(DockWorkspace.agents, DockPanel.chat),
        );
        expect(reopened.root.contains(DockPanel.chat), isTrue);
        expect(reopened.floating.single.node.contains(DockPanel.chat), isFalse);
      },
    );

    test('a floating panel can move and dock back beside its neighbor', () {
      final layout = DockLayout.agents().floatAt(
        DockPanel.chat,
        const PanelRect(12, 16, 480, 320),
      );
      expect(layout.root.contains(DockPanel.chat), isFalse);
      expect(layout.floating, hasLength(1));
      final moved = layout.moveFloating(0, const PanelRect(80, 90, 500, 340));
      expect(moved.floating.single.rect.x, 80);
      final docked = moved.dockBack(
        DockPanel.chat,
        defaultSlot(DockWorkspace.agents, DockPanel.chat),
      );
      expect(docked.floating, isEmpty);
      final root = docked.root as DockSplit;
      expect(root.axis, Axis.horizontal);
      expect((root.first as DockLeaf).tabs, [DockPanel.threads]);
      expect((root.second as DockLeaf).tabs, [DockPanel.chat]);
    });

    test('closing every panel stays empty and round-trips', () {
      final empty = DockLayout.agents()
          .close(DockPanel.chat)
          .close(DockPanel.threads);
      expect((empty.root as DockLeaf).tabs, isEmpty);
      final decoded = DockLayout.fromJson(
        jsonDecode(jsonEncode(empty.toJson())),
        DockWorkspace.agents,
      );
      expect((decoded!.root as DockLeaf).tabs, isEmpty);
    });

    test('resize clamps the split', () {
      final layout = DockLayout.agents().resizeAt(const [], 0.01);
      expect((layout.root as DockSplit).ratio, 0.18);
      final nested = DockLayout.editor().resizeAt(const [1], 0.5);
      final main = (nested.root as DockSplit).second as DockSplit;
      expect(main.ratio, 0.5);
    });

    test('editor json drops the chat panel', () {
      final decoded = DockLayout.fromJson({
        'root': {
          'tabs': ['chat', 'editor'],
          'active': 0,
        },
      }, DockWorkspace.editor);
      expect(decoded!.contains(DockPanel.chat), isFalse);
      expect(decoded.contains(DockPanel.editor), isTrue);
    });

    test('broken json falls back to null', () {
      expect(DockLayout.fromJson('nope', DockWorkspace.agents), isNull);
      expect(DockLayout.fromJson({'root': 1}, DockWorkspace.agents), isNull);
    });
  });

  group('LayoutStore', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('save, load, and delete stay on this device', () async {
      final prefs = await SharedPreferences.getInstance();
      final store = LayoutStore(prefs: prefs);
      await store.load();
      store.update(
        DockWorkspace.agents,
        DockLayout.agents().ensure(
          DockPanel.terminal,
          defaultSlot(DockWorkspace.agents, DockPanel.terminal),
        ),
      );
      store.saveAs(DockWorkspace.agents, '  Coding  ');
      await store.flush();

      final restored = LayoutStore(prefs: prefs);
      await restored.load();
      expect(
        restored.layoutFor(DockWorkspace.agents).contains(DockPanel.terminal),
        isTrue,
      );
      expect(restored.savedFor(DockWorkspace.agents).single.name, 'Coding');

      restored.loadSaved(restored.savedFor(DockWorkspace.agents).single.id);
      expect(
        restored.layoutFor(DockWorkspace.agents).contains(DockPanel.terminal),
        isTrue,
      );

      restored.reset(DockWorkspace.agents);
      expect(
        restored.layoutFor(DockWorkspace.agents).contains(DockPanel.terminal),
        isFalse,
      );
      restored.loadSaved(restored.savedFor(DockWorkspace.agents).single.id);
      expect(
        restored.layoutFor(DockWorkspace.agents).contains(DockPanel.terminal),
        isTrue,
      );

      final id = restored.savedFor(DockWorkspace.agents).single.id;
      restored.deleteSaved(id);
      expect(restored.savedFor(DockWorkspace.agents), isEmpty);
      await restored.flush();

      final raw = prefs.getString(LayoutStore.storageKey)!;
      expect(raw.contains('terminal'), isTrue);
      expect(raw.contains('Coding'), isFalse);
      store.dispose();
      restored.dispose();
    });

    test('version one browser layouts migrate to the right edge', () async {
      final bottom = DockLayout.agents()
          .ensure(
            DockPanel.browser,
            defaultSlot(DockWorkspace.agents, DockPanel.browser),
          )
          .move(DockPanel.browser, DockPanel.chat, DockEdge.bottom);
      final closed = bottom.close(DockPanel.browser);
      SharedPreferences.setMockInitialValues({
        LayoutStore.storageKey: jsonEncode({
          'v': 1,
          'agents': bottom.toJson(),
          'editor': closed.toJson(),
          'saved': [
            {
              'id': 'saved-browser',
              'name': 'Browsing',
              'workspace': 'agents',
              'layout': bottom.toJson(),
            },
          ],
        }),
      });
      final store = LayoutStore(prefs: await SharedPreferences.getInstance());
      await store.load();

      final agents = store.layoutFor(DockWorkspace.agents);
      expect(agents.contains(DockPanel.browser), isTrue);
      expect(agents.slots[DockPanel.browser]?.edge, DockEdge.right);
      final root = agents.root as DockSplit;
      final main = root.second as DockSplit;
      expect(main.axis, Axis.horizontal);
      expect((main.second as DockLeaf).tabs, [DockPanel.browser]);

      final editor = store.layoutFor(DockWorkspace.editor);
      expect(editor.contains(DockPanel.browser), isFalse);
      expect(editor.slots[DockPanel.browser], isNull);

      final saved = store.savedFor(DockWorkspace.agents).single.layout;
      expect(saved.slots[DockPanel.browser]?.edge, DockEdge.right);
      store.dispose();
    });

    test('corrupt prefs keep the default layout', () async {
      SharedPreferences.setMockInitialValues({LayoutStore.storageKey: '{'});
      final store = LayoutStore(prefs: await SharedPreferences.getInstance());
      await store.load();
      expect(store.loaded, isTrue);
      expect(
        store.layoutFor(DockWorkspace.agents).contains(DockPanel.chat),
        isTrue,
      );
      store.dispose();
    });

    test('loading a saved layout opens the panels it contains', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = LayoutStore(prefs: prefs);
      await store.load();
      final state = AppState.test();
      addTearDown(state.dispose);
      store.update(
        DockWorkspace.agents,
        DockLayout.agents().ensure(
          DockPanel.terminal,
          defaultSlot(DockWorkspace.agents, DockPanel.terminal),
        ),
      );
      store.saveAs(DockWorkspace.agents, 'Term');
      store.reset(DockWorkspace.agents);
      state.terminalStore.setOpen(false);
      applySavedLayout(
        state: state,
        store: store,
        id: store.savedFor(DockWorkspace.agents).single.id,
      );
      expect(state.terminalStore.open, isTrue);
      expect(
        store.layoutFor(DockWorkspace.agents).contains(DockPanel.terminal),
        isTrue,
      );
      store.dispose();
    });

    test('a blank name is not saved', () async {
      final store = LayoutStore(prefs: await SharedPreferences.getInstance());
      await store.load();
      store.saveAs(DockWorkspace.agents, '   ');
      expect(store.savedFor(DockWorkspace.agents), isEmpty);
      store.dispose();
    });
  });
}
