import 'dart:convert';

import 'package:devinorium_frontend/api/api_client.dart';
import 'package:devinorium_frontend/api/api_service.dart';
import 'package:devinorium_frontend/layout/dock_layout.dart';
import 'package:devinorium_frontend/layout/layout_store.dart';
import 'package:devinorium_frontend/models/models.dart';
import 'package:devinorium_frontend/servers/multi_server_state.dart';
import 'package:devinorium_frontend/servers/server_profile.dart';
import 'package:devinorium_frontend/state/app_state.dart';
import 'package:devinorium_frontend/terminal/terminal_panel.dart';
import 'package:devinorium_frontend/views/app_view.dart';
import 'package:devinorium_frontend/views/auth_panel.dart';
import 'package:devinorium_frontend/views/files_panel.dart';
import 'package:devinorium_frontend/views/git_panel.dart';
import 'package:devinorium_frontend/views/review_panel.dart';
import 'package:devinorium_frontend/views/sidebar.dart';
import 'package:devinorium_frontend/layout/thread_dock_workspace.dart';
import 'package:devinorium_frontend/views/window_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _json(int status, Object body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

ApiClient _clientFor(List<http.Response> responses) {
  var index = 0;
  return ApiClient.withClient(
    MockClient((req) async {
      if (index >= responses.length) {
        return _json(404, {'error': 'unexpected request to ${req.url.path}'});
      }
      return responses[index++];
    }),
  );
}

Widget _buildWithState(
  AppState state, {
  Size size = const Size(1200, 800),
  TargetPlatform platform = TargetPlatform.iOS,
}) {
  return MaterialApp(
    theme: ThemeData(platform: platform, useMaterial3: true),
    home: ChangeNotifierProvider<AppState>.value(
      value: state,
      child: MediaQuery(
        data: MediaQueryData(size: size),
        child: const AppShell(),
      ),
    ),
  );
}

AppState _baseState({ApiClient? api}) => AppState.test(
  api: api != null ? ApiService(client: api) : null,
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
  threads: [
    Thread(
      id: 'a',
      title: 'My thread',
      projectId: 1,
      model: '',
      permissionMode: 'normal',
      createdAt: '',
      updatedAt: '',
    ),
  ],
  activeProjectId: 1,
  activeThreadId: 'a',
);

void main() {
  testWidgets('authentication replaces the workspace instead of mounting it', (
    tester,
  ) async {
    final paths = <String>[];
    final client = ApiClient.withClient(
      MockClient((req) async {
        paths.add(req.url.path);
        return _json(200, const []);
      }),
    );
    final state = AppState.test(
      api: ApiService(client: client),
      authRequired: true,
      activeThreadId: 'restored-thread',
    );
    addTearDown(state.dispose);

    await tester.pumpWidget(
      _buildWithState(state, size: const Size(1200, 800)),
    );
    await tester.pumpAndSettle();

    expect(find.byType(AuthPanel), findsOneWidget);
    expect(find.byType(ThreadDockWorkspace), findsNothing);
    expect(find.byType(Sidebar), findsNothing);
    expect(find.byType(TerminalPanel), findsNothing);
    expect(paths.where((path) => path.startsWith('/api/threads')), isEmpty);
    expect(paths.where((path) => path.startsWith('/api/projects')), isEmpty);
  });

  setUpAll(() {
    PackageInfo.setMockInitialValues(
      appName: 'Devinorium',
      packageName: 'devinorium_frontend',
      version: '0.21.0',
      buildNumber: '25',
      buildSignature: '',
    );
  });

  group('AppShell files view on narrow screens', () {
    testWidgets('openFilesPanel opens the sidebar drawer on narrow screens', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(600, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final state = _baseState(api: _clientFor([_json(200, [])]));
      addTearDown(state.dispose);
      await tester.pumpWidget(
        _buildWithState(state, size: const Size(600, 800)),
      );
      await tester.pumpAndSettle();

      // No files panel visible initially.
      expect(find.byType(Drawer), findsNothing);

      // Open the files view — the sidebar drawer shows it.
      await state.openFilesPanel();
      await tester.pumpAndSettle();

      expect(find.byType(FilesPanel), findsOneWidget);
    });

    testWidgets('closing the drawer switches the sidebar back to threads', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(600, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final state = _baseState(api: _clientFor([_json(200, [])]));
      addTearDown(state.dispose);
      await tester.pumpWidget(
        _buildWithState(state, size: const Size(600, 800)),
      );
      await tester.pumpAndSettle();

      await state.openFilesPanel();
      await tester.pumpAndSettle();

      expect(state.filesPanelOpen, isTrue);

      // Close the drawer by tapping outside (scrim).
      await tester.tapAt(const Offset(500, 400));
      await tester.pumpAndSettle();

      expect(state.filesPanelOpen, isFalse);
    });

    testWidgets('files view stays inside the sidebar on wide screens', (
      tester,
    ) async {
      final state = _baseState(api: _clientFor([_json(200, [])]));
      addTearDown(state.dispose);
      await tester.pumpWidget(
        _buildWithState(state, size: const Size(1200, 800)),
      );
      await tester.pumpAndSettle();

      await state.openFilesPanel();
      await tester.pumpAndSettle();

      expect(find.byType(FilesPanel), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(Sidebar),
          matching: find.byType(FilesPanel),
        ),
        findsOneWidget,
      );
      expect(find.text('My thread'), findsNothing);
      expect(find.byType(Drawer), findsNothing);
    });

    testWidgets('the review tab replaces the git panel', (tester) async {
      final state = _baseState(
        api: _clientFor([
          _json(404, {'error': 'not a git repository'}),
        ]),
      );
      addTearDown(state.dispose);
      await tester.pumpWidget(
        _buildWithState(state, size: const Size(1200, 800)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Review'));
      await tester.pumpAndSettle();

      expect(state.reviewPanelOpen, isTrue);
      expect(state.gitPanelOpen, isFalse);
      expect(find.byType(ReviewPanel), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(Sidebar),
          matching: find.byType(ReviewPanel),
        ),
        findsOneWidget,
      );
      expect(find.byType(GitPanel), findsNothing);

      await tester.tap(find.byTooltip('Git'));
      await tester.pumpAndSettle();

      expect(state.gitPanelOpen, isTrue);
      expect(state.reviewPanelOpen, isFalse);
      expect(find.byType(GitPanel), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(Sidebar),
          matching: find.byType(GitPanel),
        ),
        findsOneWidget,
      );
      expect(find.byType(ReviewPanel), findsNothing);

      await tester.tap(find.byTooltip('Review'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Chat'));
      await tester.pumpAndSettle();

      expect(state.reviewPanelOpen, isFalse);
      expect(find.byType(ReviewPanel), findsNothing);
      expect(
        find.descendant(
          of: find.byType(Sidebar),
          matching: find.text('My thread'),
        ),
        findsOneWidget,
      );
    });
  });

  group('AppShell sidebar overlay on narrow screens', () {
    testWidgets('menu state opens and closes the slide-over sidebar', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(600, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final state = _baseState(api: _clientFor([_json(200, [])]));
      addTearDown(state.dispose);
      await tester.pumpWidget(
        _buildWithState(state, size: const Size(600, 800)),
      );
      await tester.pumpAndSettle();

      expect(state.sidebarOpen, isFalse);
      expect(find.byType(Drawer), findsNothing);

      state.openSidebar();
      await tester.pumpAndSettle();
      expect(state.sidebarOpen, isTrue);

      // Tapping the scrim closes the overlay.
      await tester.tapAt(const Offset(500, 400));
      await tester.pumpAndSettle();
      expect(state.sidebarOpen, isFalse);
    });

    testWidgets('closed slide-over stays beyond its elevation shadow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(600, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final state = _baseState(api: _clientFor([_json(200, [])]));
      addTearDown(state.dispose);
      await tester.pumpWidget(
        _buildWithState(state, size: const Size(600, 800)),
      );
      await tester.pumpAndSettle();

      final panel = tester.widget<AnimatedPositioned>(
        find.byKey(const ValueKey('sidebar-panel')),
      );
      expect(panel.left, -324);
    });

    testWidgets(
      'thread dragged out of the sidebar overlay reaches the composer',
      (tester) async {
        tester.view.physicalSize = const Size(600, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final state = AppState.test(
          api: ApiService(client: _clientFor([_json(200, [])])),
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
          threads: [
            Thread(
              id: 'a',
              title: 'Active thread',
              projectId: 1,
              model: '',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            Thread(
              id: 'b',
              title: 'Other thread',
              projectId: 1,
              model: '',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
          ],
          activeProjectId: 1,
          activeThreadId: 'a',
        );
        addTearDown(state.dispose);
        await tester.pumpWidget(
          _buildWithState(state, size: const Size(600, 800)),
        );
        await tester.pumpAndSettle();

        state.openSidebar();
        await tester.pumpAndSettle();

        final tile = find.text('Other thread');
        expect(tile, findsOneWidget);
        final tileCenter = tester.getCenter(tile);

        // A horizontal pull starts the drag; the overlay slides away while the
        // drag is still in progress so the composer becomes a valid target.
        final gesture = await tester.startGesture(tileCenter);
        await gesture.moveBy(const Offset(60, 0));
        await tester.pumpAndSettle();

        expect(state.sidebarOpen, isFalse);

        final composer = find.byKey(const Key('composer_input'));
        expect(composer, findsOneWidget);
        await gesture.moveTo(tester.getCenter(composer));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();

        expect(state.threadReferences.any((ref) => ref.id == 'b'), isTrue);
      },
    );

    testWidgets('opening the sidebar drops focus so the keyboard hides', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(600, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final state = _baseState(api: _clientFor([_json(200, [])]));
      addTearDown(state.dispose);
      await tester.pumpWidget(
        _buildWithState(state, size: const Size(600, 800)),
      );
      await tester.pumpAndSettle();

      // Focus the composer as if the soft keyboard were up.
      await tester.tap(find.byKey(const Key('composer_input')));
      await tester.pumpAndSettle();
      expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<EditableText>(),
        isNotNull,
      );

      state.openSidebar();
      await tester.pumpAndSettle();

      // Primary focus moves off the text field, closing the input
      // connection and with it the keyboard.
      expect(state.sidebarOpen, isTrue);
      expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<EditableText>(),
        isNull,
      );
    });
  });

  group('AppShell resize preserves state', () {
    testWidgets('composer text survives narrow <-> wide layout switch', (
      tester,
    ) async {
      final state = _baseState();
      await tester.pumpWidget(
        _buildWithState(state, size: const Size(1200, 800)),
      );
      await tester.pumpAndSettle();

      // Type into the composer.
      await tester.enterText(
        find.byKey(const Key('composer_input')),
        'hello world',
      );
      await tester.pumpAndSettle();
      expect(find.text('hello world'), findsOneWidget);

      // Shrink to phone width — the layout swaps from Row to drawer mode.
      await tester.pumpWidget(
        _buildWithState(state, size: const Size(400, 800)),
      );
      await tester.pumpAndSettle();

      // The composer text must still be there.
      expect(find.text('hello world'), findsOneWidget);

      // Grow back to wide and confirm it is still intact.
      await tester.pumpWidget(
        _buildWithState(state, size: const Size(1200, 800)),
      );
      await tester.pumpAndSettle();

      expect(find.text('hello world'), findsOneWidget);
    });
  });

  group('AppShell global terminal panel', () {
    testWidgets('stays mounted across main page switches', (tester) async {
      final state = _baseState(api: _clientFor([_json(200, [])]));
      addTearDown(state.dispose);
      await tester.pumpWidget(_buildWithState(state));
      await tester.pumpAndSettle();

      expect(find.byType(TerminalPanel), findsNothing);

      state.terminalStore.setOpen(true);
      await tester.pumpAndSettle();
      expect(find.text('Terminal'), findsWidgets);

      // Switching to settings keeps the same panel alive.
      state.setPage(MainPage.settings);
      await tester.pumpAndSettle();
      expect(find.byType(TerminalPanel), findsOneWidget);
      expect(find.text('Terminal'), findsWidgets);
      expect(state.terminalStore.open, isTrue);

      state.setPage(MainPage.threads);
      await tester.pumpAndSettle();
      expect(find.byType(TerminalPanel), findsOneWidget);
      expect(find.text('Terminal'), findsWidgets);
    });

    testWidgets('hides the cloud terminal button on the bundled server', (
      tester,
    ) async {
      final servers = MultiServerState();
      servers.addTestConnection(
        ServerProfile(
          id: 'local',
          label: 'This device',
          baseUrl: 'http://localhost',
          token: 'token',
          username: 'owner',
          createdAt: DateTime.now().toUtc(),
          isPrimary: true,
          isLocal: true,
        ),
        ApiService(),
      );
      final state = AppState.test(
        multiServerState: servers,
        user: User(
          id: 1,
          username: 'owner',
          role: 'user',
          totpEnabled: false,
          isOwner: true,
          providerId: 'devin-cli',
          providerCommand: 'devin',
        ),
      );
      addTearDown(state.dispose);
      await tester.pumpWidget(_buildWithState(state));
      await tester.pumpAndSettle();

      state.terminalStore.setOpen(true);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('addRemoteTerminal')), findsNothing);
      expect(find.byKey(const ValueKey('addTerminalTab')), findsOneWidget);
    });

    testWidgets('shows the cloud terminal button on remote servers', (
      tester,
    ) async {
      final state = _baseState(api: _clientFor([_json(200, [])]));
      addTearDown(state.dispose);
      await tester.pumpWidget(_buildWithState(state));
      await tester.pumpAndSettle();

      state.terminalStore.setOpen(true);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('addRemoteTerminal')), findsOneWidget);
    });
  });

  group('AppShell title placement', () {
    testWidgets('app title and controls are in the sidebar', (tester) async {
      final state = _baseState();
      await tester.pumpWidget(
        _buildWithState(
          state,
          size: const Size(1200, 800),
          platform: TargetPlatform.linux,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(Sidebar),
          matching: find.text('Devinorium'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(Sidebar),
          matching: find.text('0.21.0'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(Sidebar),
          matching: find.byType(WindowControls),
        ),
        findsOneWidget,
      );
    });
  });

  group('AppShell dock follows the mode you are in', () {
    testWidgets('editor mode keeps files inside the sidebar', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      SharedPreferences.setMockInitialValues({});
      final store = LayoutStore(prefs: await SharedPreferences.getInstance());
      await store.load();
      addTearDown(store.dispose);
      final state = _baseState(
        api: ApiClient.withClient(MockClient((_) async => _json(200, []))),
      );
      addTearDown(state.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: MultiProvider(
            providers: [
              ChangeNotifierProvider<AppState>.value(value: state),
              ChangeNotifierProvider<LayoutStore>.value(value: store),
            ],
            child: const MediaQuery(
              data: MediaQueryData(size: Size(1200, 900)),
              child: AppShell(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final agentsLayout = jsonEncode(
        store.layoutFor(DockWorkspace.agents).toJson(),
      );
      final editorLayout = jsonEncode(
        store.layoutFor(DockWorkspace.editor).toJson(),
      );

      state.setAppMode(AppMode.editor);
      await tester.pumpAndSettle();

      expect(state.filesPanelOpen, isTrue);
      expect(
        jsonEncode(store.layoutFor(DockWorkspace.agents).toJson()),
        agentsLayout,
      );
      expect(
        jsonEncode(store.layoutFor(DockWorkspace.editor).toJson()),
        editorLayout,
      );
      expect(
        find.descendant(
          of: find.byType(Sidebar),
          matching: find.byType(FilesPanel),
        ),
        findsOneWidget,
      );
      final projectContext = find.byKey(const Key('sidebar_project_context'));
      expect(projectContext, findsOneWidget);
      expect(
        find.descendant(of: projectContext, matching: find.text('p')),
        findsOneWidget,
      );
    });
  });
}
