import 'package:devinorium_frontend/layout/dock_layout.dart';
import 'package:devinorium_frontend/layout/dock_view.dart';
import 'package:devinorium_frontend/layout/layout_menu.dart';
import 'package:devinorium_frontend/layout/layout_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('gutter drag, float, drop, and saved layouts', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = LayoutStore(prefs: await SharedPreferences.getInstance());
    addTearDown(store.dispose);
    await store.load();

    await tester.pumpWidget(_DockHarness(store: store));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('panel-threads')), findsOneWidget);
    expect(find.byKey(const ValueKey('panel-chat')), findsOneWidget);

    final before =
        (store.layoutFor(DockWorkspace.agents).root as DockSplit).ratio;
    await tester.drag(
      find.byKey(const ValueKey('dock-gutter-')),
      const Offset(80, 0),
    );
    await tester.pumpAndSettle();
    final after =
        (store.layoutFor(DockWorkspace.agents).root as DockSplit).ratio;
    expect(after, greaterThan(before));

    await tester.tap(find.byKey(const ValueKey('dock-float-chat')));
    await tester.pumpAndSettle();
    expect(store.layoutFor(DockWorkspace.agents).floating, hasLength(1));
    expect(find.byKey(const ValueKey('dock-dock-chat')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('dock-dock-chat')));
    await tester.pumpAndSettle();
    expect(store.layoutFor(DockWorkspace.agents).floating, isEmpty);
    final restored = store.layoutFor(DockWorkspace.agents).root as DockSplit;
    expect((restored.second as DockLeaf).tabs, [DockPanel.chat]);

    final tab = find.byKey(const ValueKey('dock-tab-chat'));
    final gesture = await tester.startGesture(tester.getCenter(tab));
    await gesture.moveBy(const Offset(24, 0));
    await tester.pump();
    await gesture.moveTo(
      tester.getCenter(find.byKey(const ValueKey('panel-threads'))),
    );
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    final tabbed = store.layoutFor(DockWorkspace.agents).root;
    expect(tabbed, isA<DockLeaf>());
    expect(
      (tabbed as DockLeaf).tabs,
      containsAll([DockPanel.threads, DockPanel.chat]),
    );

    await tester.tap(find.byKey(const ValueKey('dock-layout-menu')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Coding');
    await tester.tap(find.text('Save layout'));
    await tester.pumpAndSettle();
    expect(find.text('Coding'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('dock-close-chat')));
    await tester.pumpAndSettle();
    expect(
      store.layoutFor(DockWorkspace.agents).contains(DockPanel.chat),
      isFalse,
    );

    await tester.tap(find.byKey(const ValueKey('dock-layout-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Load'));
    await tester.pumpAndSettle();
    expect(
      store.layoutFor(DockWorkspace.agents).contains(DockPanel.chat),
      isTrue,
    );

    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    expect(store.savedFor(DockWorkspace.agents), isEmpty);

    await tester.tap(find.text('Reset layout'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('panel-threads')), findsOneWidget);
    expect(find.byKey(const ValueKey('panel-chat')), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('hiding every panel can be opened again from the menu', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = LayoutStore(prefs: await SharedPreferences.getInstance());
    addTearDown(store.dispose);
    await store.load();
    store.update(
      DockWorkspace.agents,
      DockLayout.agents().close(DockPanel.chat).close(DockPanel.threads),
    );

    await tester.pumpWidget(_DockHarness(store: store));
    await tester.pumpAndSettle();
    expect(find.text('Every panel is hidden.'), findsOneWidget);

    await tester.tap(find.text('Panel layout'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset layout'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('panel-threads')), findsOneWidget);
  });
}

class _DockHarness extends StatelessWidget {
  const _DockHarness({required this.store});

  final LayoutStore store;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<LayoutStore>.value(
      value: store,
      child: MaterialApp(
        home: Scaffold(
          body: Consumer<LayoutStore>(
            builder: (context, store, _) {
              final workspace = DockWorkspace.agents;
              return DockView(
                layout: store.layoutFor(workspace),
                workspace: workspace,
                onChanged: (layout) => store.update(workspace, layout),
                onClose: (panel) => store.update(
                  workspace,
                  store.layoutFor(workspace).close(panel),
                ),
                onLayoutMenu: () => showPanelLayoutDialog(
                  context: context,
                  store: store,
                  workspace: workspace,
                  onReset: () => store.reset(workspace),
                  setOpen: (panel, open) {
                    final layout = store.layoutFor(workspace);
                    store.update(
                      workspace,
                      open
                          ? layout.ensure(panel, defaultSlot(workspace, panel))
                          : layout.close(panel),
                    );
                  },
                ),
                buildPanel: (panel) => ColoredBox(
                  key: ValueKey('panel-${panel.name}'),
                  color: const Color(0x00000000),
                  child: Text(panel.name),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
