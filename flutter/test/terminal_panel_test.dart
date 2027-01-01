import 'package:devinorium_frontend/api/api_service.dart';
import 'package:devinorium_frontend/terminal/terminal_panel.dart';
import 'package:devinorium_frontend/terminal/terminal_session.dart';
import 'package:devinorium_frontend/terminal/terminal_store.dart';
import 'package:devinorium_frontend/widgets/message_view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

TerminalStore _openStore({TerminalSessionFactory? sessionFactory}) =>
    TerminalStore(api: () => ApiService(), sessionFactory: sessionFactory)
      ..setOpen(true);

Widget _panel(TerminalStore store) => MaterialApp(
  home: Scaffold(body: TerminalPanel(store: store)),
);

void main() {
  testWidgets('shows empty state and header controls', (tester) async {
    final store = _openStore();
    addTearDown(store.dispose);

    await tester.pumpWidget(_panel(store));
    await tester.pumpAndSettle();

    expect(find.text('No terminal sessions'), findsOneWidget);
    expect(find.text('Terminal'), findsOneWidget);
    expect(find.byKey(const ValueKey('addTerminalTab')), findsOneWidget);
    expect(find.byKey(const ValueKey('addRemoteTerminal')), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
  });

  testWidgets('shows the new tab button on the header row', (tester) async {
    final store = _openStore();
    addTearDown(store.dispose);

    await tester.pumpWidget(_panel(store));
    await tester.pumpAndSettle();

    final addTab = find.byKey(const ValueKey('addTerminalTab'));
    final addRemote = find.byKey(const ValueKey('addRemoteTerminal'));
    final hide = find.byIcon(Icons.keyboard_arrow_down);
    expect(addTab, findsOneWidget);
    // Same vertical center as the other header controls means same row, and
    // it sits between the add-remote button and the hide chevron.
    expect(tester.getCenter(addTab).dy, tester.getCenter(addRemote).dy);
    expect(
      tester.getCenter(addTab).dx,
      greaterThan(tester.getCenter(addRemote).dx),
    );
    expect(tester.getCenter(addTab).dx, lessThan(tester.getCenter(hide).dx));
  });

  testWidgets('hides the cloud terminal button when remote is not allowed', (
    tester,
  ) async {
    final store = _openStore();
    addTearDown(store.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TerminalPanel(store: store, allowRemote: false)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('addRemoteTerminal')), findsNothing);
    expect(find.byKey(const ValueKey('addTerminalTab')), findsOneWidget);
    expect(find.text('Terminal'), findsOneWidget);
  });

  testWidgets('renders nothing when the store is closed', (tester) async {
    final store = TerminalStore(api: () => ApiService());
    addTearDown(store.dispose);

    await tester.pumpWidget(_panel(store));
    await tester.pumpAndSettle();

    expect(find.text('No terminal sessions'), findsNothing);
    expect(find.text('Terminal'), findsNothing);
  });

  testWidgets('tapping hide icon closes the store', (tester) async {
    final store = _openStore();
    addTearDown(store.dispose);

    await tester.pumpWidget(_panel(store));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.keyboard_arrow_down));
    await tester.pumpAndSettle();

    expect(store.open, isFalse);
    expect(find.text('Terminal'), findsNothing);
  });

  testWidgets('dragging the resize handle updates the store height', (
    tester,
  ) async {
    final store = _openStore();
    addTearDown(store.dispose);

    await tester.pumpWidget(_panel(store));
    await tester.pumpAndSettle();

    final dragHandle = find.byKey(const ValueKey('terminalDragHandle'));
    expect(dragHandle, findsOneWidget);

    await tester.drag(dragHandle, const Offset(0, -50));
    await tester.pumpAndSettle();

    expect(store.height, greaterThan(TerminalStore.defaultHeight));
  });

  testWidgets('sessions survive the panel being unmounted and remounted', (
    tester,
  ) async {
    var callCount = 0;
    Future<TerminalSession> sessionFactory({
      required ApiService api,
      required String? threadId,
      required bool local,
      String? workingDir,
    }) async {
      callCount++;
      return TerminalSession(id: 's-$callCount', isLocal: local);
    }

    final store = _openStore(sessionFactory: sessionFactory);
    addTearDown(store.dispose);

    // Simulate the agents view hosting the panel.
    await tester.pumpWidget(_panel(store));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('addRemoteTerminal')));
    await tester.pumpAndSettle();
    expect(find.text('s-1'), findsOneWidget);

    // Simulate switching to the editor view: a fresh panel instance in a new
    // tree, backed by the same global store.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(title: const Text('Editor')),
          body: TerminalPanel(store: store),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('s-1'), findsOneWidget);
    expect(store.tabs.single.sessions.single.id, 's-1');
  });

  testWidgets('sessions are global and survive active thread changes', (
    tester,
  ) async {
    var currentThread = 't1';
    var callCount = 0;
    Future<TerminalSession> sessionFactory({
      required ApiService api,
      required String? threadId,
      required bool local,
      String? workingDir,
    }) async {
      callCount++;
      return TerminalSession(id: 's-$callCount-$threadId', isLocal: local);
    }

    final store = TerminalStore(
      api: () => ApiService(),
      activeThreadId: () => currentThread,
      sessionFactory: sessionFactory,
    )..setOpen(true);
    addTearDown(store.dispose);

    await tester.pumpWidget(_panel(store));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('addRemoteTerminal')));
    await tester.pumpAndSettle();
    expect(find.text('s-1-t1'), findsOneWidget);

    // Switching threads must not hide or replace existing sessions.
    currentThread = 't2';
    store.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('s-1-t1'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('addRemoteTerminal')));
    await tester.pumpAndSettle();
    expect(find.text('s-1-t1'), findsOneWidget);
    expect(find.text('s-2-t2'), findsOneWidget);
  });

  testWidgets('switches and closes tabs like a browser', (tester) async {
    var callCount = 0;
    Future<TerminalSession> sessionFactory({
      required ApiService api,
      required String? threadId,
      required bool local,
      String? workingDir,
    }) async {
      callCount++;
      return TerminalSession(id: 's-$callCount', isLocal: local);
    }

    final store = _openStore(sessionFactory: sessionFactory);
    addTearDown(store.dispose);

    await tester.pumpWidget(_panel(store));
    await tester.pumpAndSettle();
    expect(find.text('No terminal sessions'), findsOneWidget);

    // Add an empty tab, then a terminal inside it.
    await tester.tap(find.byKey(const ValueKey('addTerminalTab')));
    await tester.pumpAndSettle();
    expect(find.text('Tab 1'), findsOneWidget);
    expect(find.text('No terminal sessions'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('addRemoteTerminal')));
    await tester.pumpAndSettle();
    expect(find.text('s-1'), findsOneWidget);

    // Add a second tab and a terminal there.
    await tester.tap(find.byKey(const ValueKey('addTerminalTab')));
    await tester.pumpAndSettle();
    expect(find.text('Tab 2'), findsOneWidget);
    expect(find.text('s-1'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('addRemoteTerminal')));
    await tester.pumpAndSettle();
    expect(find.text('s-2'), findsOneWidget);

    // Switch back to the first tab.
    await tester.tap(find.text('Tab 1'));
    await tester.pumpAndSettle();
    expect(find.text('s-1'), findsOneWidget);
    expect(find.text('s-2'), findsNothing);

    // Switch to the second tab again.
    await tester.tap(find.text('Tab 2'));
    await tester.pumpAndSettle();
    expect(find.text('s-2'), findsOneWidget);

    // Close the second tab; the first one should be active.
    expect(find.byTooltip('Close tab'), findsNWidgets(2));
    await tester.tap(find.byTooltip('Close tab').last);
    await tester.pumpAndSettle();
    expect(find.text('Tab 2'), findsNothing);
    expect(find.text('s-2'), findsNothing);
    expect(find.text('s-1'), findsOneWidget);

    // Add another terminal to the first tab.
    await tester.tap(find.byKey(const ValueKey('addRemoteTerminal')));
    await tester.pumpAndSettle();
    expect(find.text('s-1'), findsOneWidget);
    expect(find.text('s-3'), findsOneWidget);

    // Close the second terminal in the active tab.
    expect(find.byTooltip('Close terminal'), findsNWidgets(2));
    await tester.tap(find.byTooltip('Close terminal').last);
    await tester.pumpAndSettle();
    expect(find.text('s-3'), findsNothing);
    expect(find.text('s-1'), findsOneWidget);
  });

  testWidgets('shift+click on the cloud terminal button opens a new tab', (
    tester,
  ) async {
    var callCount = 0;
    Future<TerminalSession> sessionFactory({
      required ApiService api,
      required String? threadId,
      required bool local,
      String? workingDir,
    }) async {
      callCount++;
      return TerminalSession(id: 's-$callCount', isLocal: local);
    }

    final store = _openStore(sessionFactory: sessionFactory);
    addTearDown(store.dispose);

    await tester.pumpWidget(_panel(store));
    await tester.pumpAndSettle();

    // A plain click adds a session to the active tab.
    await tester.tap(find.byKey(const ValueKey('addRemoteTerminal')));
    await tester.pumpAndSettle();
    expect(store.tabs, hasLength(1));
    expect(find.text('s-1'), findsOneWidget);

    // Shift+click creates a fresh tab for the new session.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    addTearDown(() => tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft));
    await tester.tap(find.byKey(const ValueKey('addRemoteTerminal')));
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

    expect(store.tabs, hasLength(2));
    expect(store.activeTabIndex, 1);
    expect(store.tabs[1].sessions.single.id, 's-2');
    expect(find.text('Tab 2'), findsOneWidget);
    expect(find.text('s-2'), findsOneWidget);
    expect(find.text('s-1'), findsNothing);

    // Back to a plain click: the session joins the active tab.
    await tester.tap(find.byKey(const ValueKey('addRemoteTerminal')));
    await tester.pumpAndSettle();
    expect(store.tabs, hasLength(2));
    expect(store.tabs[1].sessions, hasLength(2));
    expect(find.text('s-2'), findsOneWidget);
    expect(find.text('s-3'), findsOneWidget);
  });

  testWidgets('right-click on a tab opens the rename dialog', (tester) async {
    final store = _openStore()..addTab();
    addTearDown(store.dispose);

    await tester.pumpWidget(_panel(store));
    await tester.pumpAndSettle();
    expect(find.text('Tab 1'), findsOneWidget);

    await tester.tap(find.text('Tab 1'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('Rename tab'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'builds');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(store.tabs.single.name, 'builds');
    expect(find.text('builds'), findsOneWidget);
    expect(find.text('Tab 1'), findsNothing);
  });

  testWidgets('long-press on a tab opens the rename dialog', (tester) async {
    final store = _openStore()..addTab();
    addTearDown(store.dispose);

    await tester.pumpWidget(_panel(store));
    await tester.pumpAndSettle();

    await tester.longPress(find.text('Tab 1'));
    await tester.pumpAndSettle();
    expect(find.text('Rename tab'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'scratch');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(store.tabs.single.name, 'scratch');
    expect(find.text('scratch'), findsOneWidget);
  });

  testWidgets('rename dialog cancel and empty name keep the default label', (
    tester,
  ) async {
    final store = _openStore()..addTab();
    addTearDown(store.dispose);

    await tester.pumpWidget(_panel(store));
    await tester.pumpAndSettle();

    // Cancel leaves the tab untouched.
    await tester.longPress(find.text('Tab 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.tabs.single.name, isNull);
    expect(find.text('Tab 1'), findsOneWidget);

    // Saving an empty name restores the default label.
    store.renameTab(store.tabs.single, 'builds');
    await tester.pumpAndSettle();
    await tester.tap(find.text('builds'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '   ');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.tabs.single.name, isNull);
    expect(find.text('Tab 1'), findsOneWidget);
  });

  testWidgets('confirms before closing non-blank terminal or tab', (
    tester,
  ) async {
    var callCount = 0;
    Future<TerminalSession> sessionFactory({
      required ApiService api,
      required String? threadId,
      required bool local,
      String? workingDir,
    }) async {
      callCount++;
      final session = TerminalSession(id: 's-$callCount', isLocal: local);
      session.terminal.write('hello');
      return session;
    }

    final store = _openStore(sessionFactory: sessionFactory);
    addTearDown(store.dispose);

    await tester.pumpWidget(_panel(store));
    await tester.pumpAndSettle();

    // Add a tab with a non-blank terminal.
    await tester.tap(find.byKey(const ValueKey('addRemoteTerminal')));
    await tester.pumpAndSettle();
    expect(find.text('s-1'), findsOneWidget);
    expect(find.text('Close terminal?'), findsNothing);

    // Closing the terminal shows a confirmation dialog.
    await tester.tap(find.byTooltip('Close terminal'));
    await tester.pumpAndSettle();
    expect(find.text('Close terminal?'), findsOneWidget);

    // Cancel keeps the terminal.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Close terminal?'), findsNothing);
    expect(find.text('s-1'), findsOneWidget);

    // Confirm closes the terminal.
    await tester.tap(find.byTooltip('Close terminal'));
    await tester.pumpAndSettle();
    expect(find.text('Close terminal?'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Close terminal?'), findsNothing);
    expect(find.text('s-1'), findsNothing);
    expect(find.text('No terminal sessions'), findsOneWidget);

    // Add another non-blank terminal to the same tab.
    await tester.tap(find.byKey(const ValueKey('addRemoteTerminal')));
    await tester.pumpAndSettle();
    expect(find.text('s-2'), findsOneWidget);

    // Closing the tab with a non-blank terminal shows a confirmation dialog.
    await tester.tap(find.byTooltip('Close tab'));
    await tester.pumpAndSettle();
    expect(find.text('Close tab?'), findsOneWidget);

    // Cancel keeps the tab.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Close tab?'), findsNothing);
    expect(find.text('s-2'), findsOneWidget);

    // Confirm closes the tab.
    await tester.tap(find.byTooltip('Close tab'));
    await tester.pumpAndSettle();
    expect(find.text('Close tab?'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Close tab?'), findsNothing);
    expect(find.text('s-2'), findsNothing);
    expect(find.text('No terminal sessions'), findsOneWidget);
  });

  testWidgets('shift+click closes non-blank terminal or tab without confirm', (
    tester,
  ) async {
    var callCount = 0;
    Future<TerminalSession> sessionFactory({
      required ApiService api,
      required String? threadId,
      required bool local,
      String? workingDir,
    }) async {
      callCount++;
      final session = TerminalSession(id: 's-$callCount', isLocal: local);
      session.terminal.write('hello');
      return session;
    }

    final store = _openStore(sessionFactory: sessionFactory);
    addTearDown(store.dispose);

    await tester.pumpWidget(_panel(store));
    await tester.pumpAndSettle();

    // Add a tab with a non-blank terminal.
    await tester.tap(find.byKey(const ValueKey('addRemoteTerminal')));
    await tester.pumpAndSettle();
    expect(find.text('s-1'), findsOneWidget);

    // Shift+click closes the terminal immediately, no dialog.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    addTearDown(() => tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft));
    await tester.tap(find.byTooltip('Close terminal'));
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(find.text('Close terminal?'), findsNothing);
    expect(find.text('s-1'), findsNothing);
    expect(find.text('No terminal sessions'), findsOneWidget);

    // Add a second tab with a non-blank terminal. Shift must be up here:
    // shift+click on the add button means "open in a new tab".
    await tester.tap(find.byKey(const ValueKey('addTerminalTab')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('addRemoteTerminal')));
    await tester.pumpAndSettle();
    expect(find.text('s-2'), findsOneWidget);

    // Shift+click on the tab's close button skips the dialog too.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(find.byTooltip('Close tab').last);
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(find.text('Close tab?'), findsNothing);
    expect(find.text('Tab 2'), findsNothing);
    expect(find.text('s-2'), findsNothing);

    // Without shift the confirmation dialog still appears.
    await tester.tap(find.byKey(const ValueKey('addRemoteTerminal')));
    await tester.pumpAndSettle();
    expect(find.text('s-3'), findsOneWidget);
    await tester.tap(find.byTooltip('Close terminal'));
    await tester.pumpAndSettle();
    expect(find.text('Close terminal?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('session start failure shows an error message', (tester) async {
    Future<TerminalSession> sessionFactory({
      required ApiService api,
      required String? threadId,
      required bool local,
      String? workingDir,
    }) async {
      throw StateError('boom');
    }

    final store = _openStore(sessionFactory: sessionFactory);
    addTearDown(store.dispose);

    await tester.pumpWidget(_panel(store));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('addRemoteTerminal')));
    await tester.pumpAndSettle();

    expect(find.byType(MessageView), findsOneWidget);
    expect(find.textContaining('boom'), findsOneWidget);
    expect(store.busy, isFalse);
  });
}
