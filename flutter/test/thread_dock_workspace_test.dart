import 'dart:async';
import 'dart:convert';

import 'package:devinorium_frontend/api/api_client.dart';
import 'package:devinorium_frontend/api/api_service.dart';
import 'package:devinorium_frontend/layout/thread_dock_layout.dart';
import 'package:devinorium_frontend/layout/thread_dock_store.dart';
import 'package:devinorium_frontend/layout/thread_dock_workspace.dart';
import 'package:devinorium_frontend/models/models.dart';
import 'package:devinorium_frontend/state/app_state.dart';
import 'package:devinorium_frontend/state/thread_store.dart';
import 'package:devinorium_frontend/views/sidebar.dart';
import 'package:devinorium_frontend/views/thread_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _json(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json'},
);

Thread _thread(String id) => Thread(
  id: id,
  title: 'Thread $id',
  projectId: 1,
  model: '',
  permissionMode: 'normal',
  createdAt: '',
  updatedAt: '',
);

Map<String, Object?> _threadJson(String id) => {
  'id': id,
  'title': 'Thread $id',
  'project_id': 1,
  'model': '',
  'permission_mode': 'normal',
  'created_at': '',
  'updated_at': '',
};

ApiClient _apiClient({Future<void>? createThreadGate}) {
  return ApiClient.withClient(
    MockClient((request) async {
      final path = request.url.path;
      final segments = request.url.pathSegments;
      if (path == '/api/threads') {
        if (request.method == 'POST') {
          await createThreadGate;
          return _json(_threadJson('c'));
        }
        return _json([_threadJson('a'), _threadJson('b')]);
      }
      if (path == '/api/thread-groups' || path == '/api/threads/runs') {
        return _json([]);
      }
      if (segments.length >= 2 &&
          segments[0] == 'api' &&
          segments[1] == 'threads') {
        final id = segments[2];
        if (segments.length == 3) {
          if (id == 'missing') {
            return http.Response('missing', 404);
          }
          return _json({
            'thread': _threadJson(id),
            'messages': [],
            'total_messages': 0,
          });
        }
        if (segments.length == 4 && segments[3] == 'project') {
          return _json({'project_id': 1});
        }
        if (segments.length == 4 && segments[3] == 'messages') {
          return _json({'messages': [], 'total': 0, 'has_more': false});
        }
        if (segments.length == 4 && segments[3] == 'run') {
          return _json({'status': 'idle'});
        }
        if (segments.length == 4 && segments[3] == 'context') {
          return _json({'has_session': false, 'usage': {}});
        }
      }
      return _json({});
    }),
  );
}

ThreadDockLayout _splitLayout() {
  final opened = ThreadDockLayout.empty().open('a');
  final leaf = opened.root as ThreadDockLeaf;
  return opened.addTab('b', leaf.id).move('a', leaf.id, ThreadDockEdge.right);
}

ThreadDockLayout _groupedLayout({String active = 'a'}) {
  final opened = ThreadDockLayout.empty().open('a');
  final leaf = opened.root as ThreadDockLeaf;
  return opened.addTab('b', leaf.id).activate(active);
}

Future<({AppState state, ThreadDockStore dockStore})> _pumpWorkspace(
  WidgetTester tester,
  ThreadDockLayout layout, {
  String activeThreadId = 'a',
  bool includeSidebar = false,
  ApiClient? apiClient,
}) async {
  tester.view.physicalSize = const Size(1000, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({
    '${ThreadDockStore.storageKey}_test': jsonEncode(layout.toJson()),
  });

  final state = AppState.test(
    api: ApiService(client: apiClient ?? _apiClient()),
    user: User(
      id: 1,
      username: 'owner',
      role: 'user',
      totpEnabled: false,
      isOwner: true,
      providerId: 'devin-cli',
      providerCommand: 'devin',
    ),
    projects: [
      Project(id: 1, name: 'p', path: '/x', createdAt: '', updatedAt: ''),
    ],
    threads: [_thread('a'), _thread('b')],
    activeProjectId: 1,
    activeThreadId: activeThreadId,
    activeThreadDetail: ThreadDetail(thread: _thread(activeThreadId)),
  );
  addTearDown(state.dispose);

  late final ThreadDockStore dockStore;
  await tester.runAsync(() async {
    await state.ensureThreadStoreLoaded(activeThreadId == 'a' ? 'b' : 'a');
    dockStore = ThreadDockStore(prefs: await SharedPreferences.getInstance());
    await dockStore.setNamespace('test');
  });
  addTearDown(dockStore.dispose);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AppState>.value(value: state),
        ChangeNotifierProvider<ThreadDockStore>.value(value: dockStore),
      ],
      child: MaterialApp(
        home: includeSidebar
            ? const Scaffold(
                body: Row(
                  children: [
                    SizedBox(width: 280, child: Sidebar()),
                    Expanded(child: ThreadDockWorkspace()),
                  ],
                ),
              )
            : const ThreadDockWorkspace(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (state: state, dockStore: dockStore);
}

Future<void> _dragTab(
  WidgetTester tester,
  String threadId,
  Offset target,
) async {
  final tab = find.byKey(ValueKey('thread-dock-tab-$threadId'));
  expect(tab, findsOneWidget);
  final rect = tester.getRect(tab);
  final gesture = await tester.startGesture(
    rect.centerLeft + const Offset(8, 0),
  );
  await gesture.moveBy(const Offset(24, 0));
  await tester.pump();
  await gesture.moveTo(target);
  await tester.pump();
  await gesture.up();
  await tester.pumpAndSettle();
}

Future<void> _dragSidebarThread(
  WidgetTester tester,
  String title,
  Offset target,
) async {
  final tile = find.text(title);
  expect(tile, findsOneWidget);
  final gesture = await tester.startGesture(tester.getCenter(tile));
  await gesture.moveBy(const Offset(60, 0));
  await tester.pump();
  await gesture.moveTo(target);
  await tester.pump();
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('restores split panes with independent composers', (
    tester,
  ) async {
    final fixture = await _pumpWorkspace(tester, _splitLayout());

    expect(find.byType(ThreadPage), findsNWidgets(2));
    final inputs = find.byKey(const Key('composer_input'));
    expect(inputs, findsNWidgets(2));

    await tester.enterText(inputs.first, 'first pane');
    await tester.pump();
    await tester.enterText(inputs.at(1), 'second pane');
    await tester.pump();

    final drafts = [
      fixture.state.threadStoreFor('a')!.composerText,
      fixture.state.threadStoreFor('b')!.composerText,
    ]..sort();
    expect(drafts, ['first pane', 'second pane']);
  });

  testWidgets(
    'activating a tab switches the active thread without dropping tabs',
    (tester) async {
      final fixture = await _pumpWorkspace(tester, _groupedLayout());

      await tester.tap(find.byKey(const ValueKey('thread-dock-tab-b')));
      await tester.pumpAndSettle();

      expect(fixture.state.activeThreadId, 'b');
      final leaf = fixture.dockStore.layout.root as ThreadDockLeaf;
      expect(leaf.threadIds, ['a', 'b']);
      expect(leaf.currentThreadId, 'b');
    },
  );

  testWidgets('closing the active tab opens its replacement', (tester) async {
    final fixture = await _pumpWorkspace(
      tester,
      _groupedLayout(active: 'b'),
      activeThreadId: 'b',
    );

    await tester.tap(find.byKey(const ValueKey('thread-dock-close-b')));
    await tester.pumpAndSettle();

    expect(fixture.state.activeThreadId, 'a');
    final leaf = fixture.dockStore.layout.root as ThreadDockLeaf;
    expect(leaf.threadIds, ['a']);
    expect(find.byKey(const Key('composer_input')), findsOneWidget);
  });

  testWidgets('dragging a tab to the pane center groups it as a tab', (
    tester,
  ) async {
    final fixture = await _pumpWorkspace(tester, _splitLayout());
    final targetLeaf = fixture.dockStore.layout.leafForThread('b')!;
    final pane = tester.getRect(
      find.byKey(ValueKey('thread-dock-pane-${targetLeaf.id}')),
    );

    await _dragTab(tester, 'a', pane.center);

    final leaf = fixture.dockStore.layout.leafById(targetLeaf.id)!;
    expect(leaf.threadIds, ['b', 'a']);
    expect(fixture.dockStore.layout.root, isA<ThreadDockLeaf>());
    expect(fixture.state.activeThreadId, 'a');
  });

  testWidgets('dragging a sidebar thread to an edge splits the workspace', (
    tester,
  ) async {
    final fixture = await _pumpWorkspace(
      tester,
      ThreadDockLayout.empty().open('a'),
      includeSidebar: true,
    );
    final leaf = fixture.dockStore.layout.leafForThread('a')!;
    final pane = tester.getRect(
      find.byKey(ValueKey('thread-dock-pane-${leaf.id}')),
    );
    await _dragSidebarThread(
      tester,
      'Thread b',
      pane.centerRight - const Offset(12, 0),
    );

    final root = fixture.dockStore.layout.root;
    expect(root, isA<ThreadDockSplit>());
    expect((root as ThreadDockSplit).axis, Axis.horizontal);
    expect(fixture.dockStore.layout.containsThread('b'), isTrue);
    expect(fixture.state.activeThreadId, 'b');
    expect(find.byKey(const Key('composer_input')), findsNWidgets(2));
  });

  testWidgets('dragging a tab to the bottom edge splits the pane vertically', (
    tester,
  ) async {
    final fixture = await _pumpWorkspace(tester, _splitLayout());
    final targetLeaf = fixture.dockStore.layout.leafForThread('b')!;
    final pane = tester.getRect(
      find.byKey(ValueKey('thread-dock-pane-${targetLeaf.id}')),
    );

    await _dragTab(tester, 'a', pane.bottomCenter - const Offset(0, 12));

    final root = fixture.dockStore.layout.root;
    expect(root, isA<ThreadDockSplit>());
    expect((root as ThreadDockSplit).axis, Axis.vertical);
    expect(fixture.dockStore.layout.containsThread('a'), isTrue);
    expect(fixture.dockStore.layout.containsThread('b'), isTrue);
    expect(find.byKey(const Key('composer_input')), findsNWidgets(2));
  });

  testWidgets('dragging a sidebar thread to the pane center groups it', (
    tester,
  ) async {
    final fixture = await _pumpWorkspace(
      tester,
      ThreadDockLayout.empty().open('a'),
      includeSidebar: true,
    );
    final leaf = fixture.dockStore.layout.leafForThread('a')!;
    final pane = tester.getRect(
      find.byKey(ValueKey('thread-dock-pane-${leaf.id}')),
    );

    expect(find.byKey(const ValueKey('thread-dock-tab-a')), findsNothing);

    await _dragSidebarThread(tester, 'Thread b', pane.center);

    final root = fixture.dockStore.layout.root;
    expect(root, isA<ThreadDockLeaf>());
    expect((root as ThreadDockLeaf).threadIds, ['a', 'b']);
    expect(fixture.state.activeThreadId, 'b');
    expect(find.byKey(const ValueKey('thread-dock-tab-a')), findsOneWidget);
    expect(find.byKey(const ValueKey('thread-dock-tab-b')), findsOneWidget);
  });

  testWidgets('dropping a sidebar thread on the composer adds a reference', (
    tester,
  ) async {
    final fixture = await _pumpWorkspace(
      tester,
      ThreadDockLayout.empty().open('a'),
      includeSidebar: true,
    );
    final input = find.byKey(const Key('composer_input'));
    expect(input, findsOneWidget);

    await _dragSidebarThread(tester, 'Thread b', tester.getCenter(input));

    expect(fixture.dockStore.layout.containsThread('b'), isFalse);
    final refs = fixture.state.threadStoreFor('a')!.threadReferences;
    expect(refs.map((ref) => ref.id), ['b']);
  });

  testWidgets('creating a thread does not reopen the replaced tab', (
    tester,
  ) async {
    final gate = Completer<void>();
    final fixture = await _pumpWorkspace(
      tester,
      ThreadDockLayout.empty().open('a'),
      apiClient: _apiClient(createThreadGate: gate.future),
    );

    late final Future<void> creating;
    await tester.runAsync(() async {
      creating = fixture.state.createNewThread();
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pump();

    expect(fixture.state.creatingThread, isTrue);
    expect(fixture.state.activeThreadId, isNull);

    gate.complete();
    await tester.runAsync(() => creating);
    await tester.pumpAndSettle();

    expect(fixture.state.activeThreadId, 'c');
    expect(fixture.dockStore.layout.containsThread('c'), isTrue);
    expect(fixture.dockStore.layout.containsThread('a'), isFalse);
  });

  testWidgets('deleting a docked thread removes its pane', (tester) async {
    final fixture = await _pumpWorkspace(tester, _splitLayout());

    await fixture.state.deleteThread('b');
    await tester.pumpAndSettle();

    expect(fixture.dockStore.layout.containsThread('b'), isFalse);
    expect(fixture.dockStore.layout.containsThread('a'), isTrue);
    expect(find.byKey(const Key('composer_input')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 250));
  });

  testWidgets('a restored thread that no longer exists is pruned', (
    tester,
  ) async {
    final opened = ThreadDockLayout.empty().open('a');
    final leaf = opened.root as ThreadDockLeaf;
    final fixture = await _pumpWorkspace(
      tester,
      opened.addTab('missing', leaf.id),
    );

    final root = fixture.dockStore.layout.root;
    expect(root, isA<ThreadDockLeaf>());
    expect((root as ThreadDockLeaf).threadIds, ['a']);
    expect(
      fixture.state.threadStoreFor('missing')?.status,
      ThreadStoreStatus.deleted,
    );
    await tester.pump(const Duration(milliseconds: 250));
  });
}
