import 'dart:convert';

import 'package:devinorium_frontend/api/api_client.dart';
import 'package:devinorium_frontend/api/api_service.dart';
import 'package:devinorium_frontend/models/models.dart';
import 'package:devinorium_frontend/servers/multi_server_state.dart';
import 'package:devinorium_frontend/servers/server_profile.dart';
import 'package:devinorium_frontend/state/app_state.dart';
import 'package:devinorium_frontend/views/project_icon.dart';
import 'package:devinorium_frontend/views/settings/topics.dart';
import 'package:devinorium_frontend/views/sidebar.dart';
import 'package:devinorium_frontend/widgets/provider_icons.dart';
import 'package:devinorium_frontend/widgets/thread_tag.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:flutter_test/flutter_test.dart';

class _ThrowingClient extends BaseApiClient {
  @override
  Future<bool> get isConfigured => Future.value(false);
  @override
  Future<void> clearCredentials() => Future.value();
  @override
  Future<void> init() => Future.value();
  @override
  bool get isNative => true;
  @override
  Future<String?> get serverUrl => Future.value(null);

  @override
  Future<String?> get token => Future.value(null);
  @override
  Future<void> setServerUrl(String serverUrl) => Future.value();
  @override
  Future<void> setToken(String token) => Future.value();
  @override
  Future<void> setUsername(String username) => Future.value();
  @override
  Future<Map<String, dynamic>> get(String path) => throw UnimplementedError();
  @override
  Future<List<Map<String, dynamic>>> getList(String path) =>
      throw UnimplementedError();
  @override
  Stream<SseEvent> getStream({required String path}) =>
      throw UnimplementedError();

  @override
  Stream<SseEvent> postStream({
    required String path,
    Map<String, String> fields = const {},
    List<({String filename, String mime, Uint8List bytes})> attachments =
        const [],
  }) => throw UnimplementedError();
  @override
  Future<Map<String, dynamic>> post(String path, [Object? body]) =>
      throw UnimplementedError();
  @override
  Future<Map<String, dynamic>> put(String path, [Object? body]) =>
      throw UnimplementedError();
  @override
  Future<Map<String, dynamic>> patch(String path, [Object? body]) =>
      throw UnimplementedError();
  @override
  Future<Map<String, dynamic>> delete(String path) =>
      throw UnimplementedError();
  @override
  Future<Map<String, dynamic>> deleteWithBody(String path, Object body) =>
      throw UnimplementedError();
  @override
  Future<Map<String, dynamic>> uploadMultipart(
    String path,
    Map<String, String> fields,
    List<({String filename, String mime, Uint8List bytes})> files,
  ) => throw UnimplementedError();
  @override
  Stream<SseEvent> sendStream({
    required String path,
    required String prompt,
    String? mode,
    String? clientMessageId,
    List<({String filename, String mime, Uint8List bytes})> attachments =
        const [],
    List<PathRef> contextPaths = const [],
    List<String> referencedThreadIds = const [],
    List<GitReference> gitReferences = const [],
    List<int> machineIds = const [],
  }) => throw UnimplementedError();
}

class _FakeApiService extends ApiService {
  final deletedThreadIds = <String>[];
  final deletedProjectIds = <int>[];
  final pinnedProjectIds = <int>[];
  final unpinnedProjectIds = <int>[];
  final pinnedThreadIds = <String>[];
  final unpinnedThreadIds = <String>[];
  final pinProjectReturns = <int, Project>{};
  final pinThreadReturns = <String, Thread>{};
  final reorderedProjectIds = <List<int>>[];
  List<Thread> listThreadsResult = const [];
  List<Thread> projectThreadsResult = const [];
  bool healthOk = true;
  final projectIcons = <int, ({String mime, Uint8List bytes})>{};

  _FakeApiService() : super(client: _ThrowingClient());

  @override
  Future<({String mime, Uint8List bytes})?> projectIcon(int projectId) =>
      Future.value(projectIcons[projectId]);

  @override
  Future<void> deleteThread(String id) {
    deletedThreadIds.add(id);
    return Future.value();
  }

  @override
  Future<void> deleteProject(int id) {
    deletedProjectIds.add(id);
    return Future.value();
  }

  @override
  Future<void> reorderProjects(List<int> projectIds) {
    reorderedProjectIds.add(projectIds);
    return Future.value();
  }

  @override
  Future<Project> pinProject(int id, bool pinned) {
    if (pinned) {
      pinnedProjectIds.add(id);
    } else {
      unpinnedProjectIds.add(id);
    }
    return Future.value(
      pinProjectReturns[id] ??
          Project(
            id: id,
            name: 'project $id',
            path: '/x',
            pinned: pinned,
            createdAt: '',
            updatedAt: '',
          ),
    );
  }

  @override
  Future<Thread> pinThread(String id, bool pinned) {
    if (pinned) {
      pinnedThreadIds.add(id);
    } else {
      unpinnedThreadIds.add(id);
    }
    return Future.value(
      pinThreadReturns[id] ??
          Thread(
            id: id,
            title: 'thread $id',
            projectId: 0,
            model: '',
            permissionMode: 'normal',
            pinned: pinned,
            createdAt: '',
            updatedAt: '',
          ),
    );
  }

  @override
  Future<bool> checkHealth() => Future.value(healthOk);

  @override
  Future<List<Thread>> listThreads({int? limit, int? offset}) =>
      Future.value([...listThreadsResult]);

  @override
  Future<List<Thread>> listThreadsForProject(
    int id, {
    int? limit,
    int? offset,
  }) => Future.value([...projectThreadsResult]);

  @override
  Future<List<ThreadGroup>> listThreadGroups({int? limit, int? offset}) =>
      Future.value([]);

  @override
  Future<List<DirEntry>> listFiles({
    String? path,
    int? projectId,
    String? threadId,
    String? nodeId,
    int? limit,
    int? offset,
  }) => Future.value([]);

  @override
  Future<GitRepoInfo> gitRepoStatus(
    int projectId, {
    bool force = false,
    String? threadId,
  }) => Future.value(GitRepoInfo());

  @override
  Future<Map<String, dynamic>> getThreadRun(String id) =>
      Future.value({'status': 'idle'});

  @override
  Future<List<String>> getThreadRuns() => Future.value([]);
}

Widget _buildWithState(AppState state, {TargetPlatform? platform}) =>
    ChangeNotifierProvider<AppState>.value(
      value: state,
      child: MaterialApp(
        theme: platform == null ? null : ThemeData(platform: platform),
        home: const ThreadPinShortcut(
          child: Scaffold(
            drawer: Drawer(child: Sidebar()),
            body: SizedBox.shrink(),
          ),
        ),
      ),
    );

Widget _buildDockedWithState(
  AppState state, {
  required double width,
  TargetPlatform? platform,
}) => ChangeNotifierProvider<AppState>.value(
  value: state,
  child: MaterialApp(
    theme: platform == null ? null : ThemeData(platform: platform),
    home: Scaffold(
      body: SizedBox(width: width, child: const Sidebar()),
    ),
  ),
);

Future<void> _openDrawer(WidgetTester tester) async {
  final scaffold = tester.state<ScaffoldState>(find.byType(Scaffold));
  scaffold.openDrawer();
  await tester.pumpAndSettle();
}

Finder _statusInThread(String threadTitle, String status) {
  final tile = find.ancestor(
    of: find.text(threadTitle),
    matching: find.byType(ListTile),
  );
  return find.descendant(of: tile, matching: find.text(status));
}

Future<TestGesture> _hoverWidget(WidgetTester tester, Finder target) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  await mouse.moveTo(tester.getCenter(target));
  await tester.pump();
  return mouse;
}

T _nearestAncestor<T extends Widget>(WidgetTester tester, Finder child) {
  T? result;
  tester.element(child).visitAncestorElements((element) {
    if (element.widget is T) {
      result = element.widget as T;
      return false;
    }
    return true;
  });
  return result!;
}

Future<void> _sendPinShortcut(
  WidgetTester tester, {
  LogicalKeyboardKey modifier = LogicalKeyboardKey.metaLeft,
}) async {
  await tester.sendKeyDownEvent(modifier);
  await tester.pump();
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
  await tester.sendKeyDownEvent(LogicalKeyboardKey.keyP);
  await tester.pump();
  await tester.sendKeyUpEvent(LogicalKeyboardKey.keyP);
  await tester.pump();
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
  await tester.sendKeyUpEvent(modifier);
  await tester.pumpAndSettle();
}

Thread _pinShortcutThread(
  String id, {
  String title = 'My thread',
  bool pinned = false,
  String updatedAt = '',
}) => Thread(
  id: id,
  title: title,
  projectId: 1,
  model: '',
  permissionMode: 'normal',
  pinned: pinned,
  createdAt: '',
  updatedAt: updatedAt,
);

AppState _pinShortcutState(
  _FakeApiService api, {
  required List<Thread> threads,
  String? activeThreadId,
}) => AppState.test(
  api: api,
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
  threads: threads,
  activeProjectId: 1,
  activeThreadId: activeThreadId,
);

// The states carried by the tile's own ink well: hovered, focused, pressed.
Set<WidgetState> _tileInkStates(WidgetTester tester, Finder tile) {
  // The tile's own InkWell is visited first in depth-first order, before
  // the ink responses of buttons nested inside the tile.
  final ink = find.descendant(
    of: tile,
    matching: find.byWidgetPredicate(
      (w) => w.runtimeType.toString() == '_InkResponseStateWidget',
    ),
  );
  final dynamic inkState = tester.state(ink.first);
  // ignore: avoid_dynamic_calls
  return Set<WidgetState>.from(inkState.statesController.value as Iterable);
}

void main() {
  setUpAll(() {
    PackageInfo.setMockInitialValues(
      appName: 'Devinorium',
      packageName: 'devinorium_frontend',
      version: '0.21.0',
      buildNumber: '25',
      buildSignature: '',
    );
  });

  testWidgets('Sidebar shows settings topics for owners', (tester) async {
    final state = AppState.test(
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
    state.setPage(MainPage.settings);

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.text('Account'), findsOneWidget);
    expect(find.text('Providers'), findsOneWidget);
    expect(find.text('Personalization'), findsOneWidget);
    expect(find.text('Git'), findsOneWidget);
    expect(find.text('Directories'), findsOneWidget);
    expect(find.text('Manage'), findsOneWidget);
    expect(find.text('Audit log'), findsOneWidget);
    expect(find.text('About'), findsOneWidget);
    expect(find.text('Servers'), findsOneWidget);
    expect(find.text('Web access'), findsNothing);
    expect(find.text('Owner'), findsNWidgets(2));
  });

  testWidgets('Sidebar hides Manage topic for non-owners', (tester) async {
    final state = AppState.test(
      user: User(
        id: 2,
        username: 'alice',
        role: 'user',
        totpEnabled: false,
        isOwner: false,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
    );
    state.setPage(MainPage.settings);

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.text('Account'), findsOneWidget);
    expect(find.text('Providers'), findsOneWidget);
    expect(find.text('Personalization'), findsOneWidget);
    expect(find.text('Directories'), findsOneWidget);
    expect(find.text('Manage'), findsNothing);
    expect(find.text('Audit log'), findsNothing);
  });

  testWidgets('Settings topic selection updates AppState', (tester) async {
    final state = AppState.test(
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
    state.setPage(MainPage.settings);

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    await tester.tap(find.text('Personalization'));
    await tester.pumpAndSettle();

    expect(state.settingsTopicIndex, 2);
  });

  testWidgets('Tapping Manage nav topic selects the accounts section', (
    tester,
  ) async {
    final state = AppState.test(
      api: _FakeApiService(),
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
    state.setPage(MainPage.settings);

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    await tester.tap(find.text('Manage'));
    await tester.pumpAndSettle();

    // Manage is the last owner topic; its index must map to the accounts
    // section, not the directories section that precedes it.
    expect(state.settingsTopicIndex, 5);
  });

  testWidgets('Tapping Directories nav topic selects the directories section', (
    tester,
  ) async {
    final state = AppState.test(
      api: _FakeApiService(),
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
    state.setPage(MainPage.settings);

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    await tester.tap(find.text('Directories'));
    await tester.pumpAndSettle();

    expect(state.settingsTopicIndex, 4);
  });

  testWidgets('About nav topic is shown for owners and non-owners', (
    tester,
  ) async {
    final owner = AppState.test(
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
    owner.setPage(MainPage.settings);
    await tester.pumpWidget(_buildWithState(owner));
    await _openDrawer(tester);

    expect(find.text('About'), findsOneWidget);

    final nonOwner = AppState.test(
      user: User(
        id: 2,
        username: 'alice',
        role: 'user',
        totpEnabled: false,
        isOwner: false,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
    );
    nonOwner.setPage(MainPage.settings);
    await tester.pumpWidget(_buildWithState(nonOwner));
    await _openDrawer(tester);

    expect(find.text('About'), findsOneWidget);
  });

  testWidgets('Tapping About nav topic selects the about section', (
    tester,
  ) async {
    final state = AppState.test(
      api: _FakeApiService(),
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
    state.setPage(MainPage.settings);

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();

    expect(state.settingsTopicIndex, 6);
  });

  testWidgets('Tapping Git nav topic selects the git section', (tester) async {
    final state = AppState.test(
      api: _FakeApiService(),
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
    state.setPage(MainPage.settings);

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    await tester.tap(find.text('Git'));
    await tester.pumpAndSettle();

    expect(state.settingsTopicIndex, 3);
  });

  testWidgets('Tapping Servers nav topic selects the servers section', (
    tester,
  ) async {
    final state = AppState.test(
      user: User(
        id: 2,
        username: 'alice',
        role: 'user',
        totpEnabled: false,
        isOwner: false,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
    );
    state.setPage(MainPage.settings);

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    await tester.tap(find.text('Servers'));
    await tester.pumpAndSettle();

    expect(
      state.settingsTopicIndex,
      settingsTopicOrder(false).indexOf(SettingsTopic.servers),
    );
  });

  testWidgets('Projects header has a single add project button', (
    tester,
  ) async {
    final state = AppState.test(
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

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.byTooltip('Add project'), findsOneWidget);
    expect(find.byTooltip('New project'), findsNothing);
    expect(find.byTooltip('Clone repository'), findsNothing);

    await tester.tap(find.byTooltip('Add project'));
    await tester.pumpAndSettle();

    expect(state.dialog, DialogKind.addProject);
  });

  testWidgets('Sidebar thread tiles do not show status tags', (tester) async {
    final state = AppState.test(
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

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.text('My thread'), findsOneWidget);
    expect(find.byType(ThreadTag), findsNothing);
  });

  testWidgets('Active thread opens its project', (tester) async {
    final state = AppState.test(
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

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.text('THREADS'), findsOneWidget);
    expect(find.text('PROJECTS'), findsNothing);
    expect(find.text('Agents'), findsOneWidget);
    expect(find.text('Editor'), findsOneWidget);
    expect(find.text('My thread'), findsOneWidget);
  });

  testWidgets('Project context stays visible in the files view', (
    tester,
  ) async {
    final api = _FakeApiService();
    final state = AppState.test(
      api: api,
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
        Project(
          id: 1,
          name: 'alpha-project',
          path: '/work/alpha',
          isRepo: true,
          gitBranch: 'main',
          createdAt: '',
          updatedAt: '',
        ),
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
    addTearDown(state.dispose);

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final contextCard = find.byKey(const Key('sidebar_project_context'));
    expect(contextCard, findsOneWidget);
    expect(
      find.descendant(of: contextCard, matching: find.text('alpha-project')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: contextCard, matching: find.text('main')),
      findsOneWidget,
    );

    await state.openFilesPanel();
    await tester.pumpAndSettle();

    expect(contextCard, findsOneWidget);
    expect(
      find.descendant(of: contextCard, matching: find.text('alpha-project')),
      findsOneWidget,
    );
  });

  testWidgets('Clearing the active thread keeps the project open', (
    tester,
  ) async {
    final api = _FakeApiService();
    final state = AppState.test(
      api: api,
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

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);
    expect(find.text('THREADS'), findsOneWidget);
    expect(find.text('Other thread'), findsOneWidget);

    final pending = state.createNewThread(projectId: 1);
    await tester.pump();
    expect(find.text('THREADS'), findsOneWidget);
    expect(find.text('PROJECTS'), findsNothing);
    expect(find.text('Other thread'), findsOneWidget);

    await pending;
    await tester.pumpAndSettle();
    expect(state.activeThreadId, isNull);
    expect(find.text('THREADS'), findsOneWidget);
    expect(find.text('PROJECTS'), findsNothing);
    expect(find.text('Other thread'), findsOneWidget);
  });

  testWidgets('A thread with no loaded project does not leave the open one', (
    tester,
  ) async {
    final state = AppState.test(
      api: _FakeApiService(),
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
        Thread(
          id: 'orphan',
          title: 'Orphan thread',
          projectId: 99,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
      ],
      activeProjectId: 1,
      activeThreadId: 'a',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);
    expect(find.text('My thread'), findsOneWidget);

    final pending = state.openThread('orphan');
    await tester.pump();
    expect(find.text('THREADS'), findsOneWidget);
    expect(find.text('PROJECTS'), findsNothing);
    expect(find.text('My thread'), findsOneWidget);
    expect(find.text('Orphan thread'), findsNothing);

    await pending;
    await tester.pumpAndSettle();
    expect(find.text('THREADS'), findsOneWidget);
    expect(find.text('My thread'), findsOneWidget);
  });

  testWidgets('Following the active thread loads that project page', (
    tester,
  ) async {
    final api = _FakeApiService();
    api.projectThreadsResult = [
      Thread(
        id: 'older',
        title: 'older task',
        projectId: 1,
        model: '',
        permissionMode: 'normal',
        createdAt: '',
        updatedAt: '2026-01-01T00:00:00Z',
      ),
    ];
    final state = AppState.test(
      api: api,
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
          updatedAt: '2026-08-01T00:00:00Z',
        ),
      ],
      activeThreadId: 'a',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.text('THREADS'), findsOneWidget);
    expect(find.text('My thread'), findsOneWidget);
    expect(find.text('older task'), findsOneWidget);
  });

  testWidgets('Search inside a project matches thread titles only', (
    tester,
  ) async {
    final state = AppState.test(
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
        Project(
          id: 1,
          name: 'alpha',
          path: '/home/alpha',
          createdAt: '',
          updatedAt: '',
        ),
      ],
      threads: [
        Thread(
          id: 'a',
          title: 'alpha notes',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        Thread(
          id: 'b',
          title: 'beta notes',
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

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    await tester.enterText(find.byKey(const Key('sidebar_search')), 'home');
    await tester.pumpAndSettle();

    expect(find.text('No threads found.'), findsOneWidget);
    expect(find.text('alpha notes'), findsNothing);
    expect(find.text('beta notes'), findsNothing);

    await tester.enterText(find.byKey(const Key('sidebar_search')), 'alpha');
    await tester.pumpAndSettle();

    expect(find.text('alpha notes'), findsOneWidget);
    expect(find.text('beta notes'), findsNothing);
  });

  testWidgets('Project app icon replaces the type icon', (tester) async {
    final api = _FakeApiService();
    api.projectIcons[1] = (
      mime: 'image/svg+xml',
      bytes: Uint8List.fromList(
        utf8.encode(
          '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16">'
          '<rect width="16" height="16"/></svg>',
        ),
      ),
    );
    final state = AppState.test(
      api: api,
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
        Project(
          id: 1,
          name: 'p',
          path: '/x',
          projectType: 'rust',
          createdAt: '',
          updatedAt: '',
        ),
      ],
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);
    await tester.pump();

    expect(find.byType(ProjectIconImage), findsOneWidget);
    expect(find.byIcon(Icons.build), findsNothing);
  });

  testWidgets('Project without an app icon keeps the type icon', (
    tester,
  ) async {
    final state = AppState.test(
      api: _FakeApiService(),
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
        Project(
          id: 1,
          name: 'p',
          path: '/x',
          projectType: 'rust',
          createdAt: '',
          updatedAt: '',
        ),
      ],
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);
    await tester.pump();

    expect(find.byType(ProjectIconImage), findsNothing);
    expect(find.byIcon(Icons.build), findsOneWidget);
  });

  testWidgets('Active thread is highlighted instead of project card', (
    tester,
  ) async {
    final state = AppState.test(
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

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final threadContainer = find
        .ancestor(of: find.text('My thread'), matching: find.byType(Container))
        .first;
    final threadDeco =
        tester.widget<Container>(threadContainer).decoration as BoxDecoration?;
    expect(threadDeco, isNotNull);
    expect(threadDeco!.border, isNotNull);

    final threadContext = tester.element(find.text('My thread'));
    expect(
      threadDeco.border!.top.color,
      Theme.of(threadContext).colorScheme.primary,
    );

    await tester.tap(find.byKey(const Key('sidebar_back')));
    await tester.pumpAndSettle();

    final projectContainer = find.ancestor(
      of: find.text('p'),
      matching: find.byType(AnimatedContainer),
    );
    final projectDeco =
        tester.widget<AnimatedContainer>(projectContainer).decoration
            as BoxDecoration?;
    expect(projectDeco, isNotNull);
    expect(projectDeco!.border, isNull);
    expect(projectDeco.color, isNull);
  });

  testWidgets('Project drag handle is only on the header', (tester) async {
    final state = AppState.test(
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

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final threadDragHandle = find.ancestor(
      of: find.text('My thread'),
      matching: find.byType(ReorderableDelayedDragStartListener),
    );
    expect(threadDragHandle, findsNothing);

    await tester.tap(find.byKey(const Key('sidebar_back')));
    await tester.pumpAndSettle();

    final projectHeader = find.ancestor(
      of: find.text('p'),
      matching: find.byType(ListTile),
    );
    final projectDragHandle = find.ancestor(
      of: projectHeader,
      matching: find.byType(ReorderableDelayedDragStartListener),
    );
    expect(projectDragHandle, findsOneWidget);
  });

  testWidgets('Dragging a project scrolls the list instead of reordering', (
    tester,
  ) async {
    final api = _FakeApiService();
    final state = AppState.test(
      api: api,
      user: User(
        id: 1,
        username: 'owner',
        role: 'user',
        totpEnabled: false,
        isOwner: true,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
      projects: List.generate(
        12,
        (i) => Project(
          id: i + 1,
          name: 'p${i + 1}',
          path: '/x/${i + 1}',
          createdAt: '',
          updatedAt: '',
        ),
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final scrollable = find.descendant(
      of: find.byType(ReorderableListView),
      matching: find.byType(Scrollable),
    );
    expect(scrollable, findsOneWidget);
    expect(tester.state<ScrollableState>(scrollable).position.pixels, 0);

    await tester.drag(find.text('p1'), const Offset(0, -300));
    await tester.pumpAndSettle();

    expect(
      tester.state<ScrollableState>(scrollable).position.pixels,
      greaterThan(0),
    );
    expect(api.reorderedProjectIds, isEmpty);
  });

  testWidgets('Long press drag reorders projects', (tester) async {
    final api = _FakeApiService();
    final state = AppState.test(
      api: api,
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
        Project(id: 1, name: 'p1', path: '/x/1', createdAt: '', updatedAt: ''),
        Project(id: 2, name: 'p2', path: '/x/2', createdAt: '', updatedAt: ''),
        Project(id: 3, name: 'p3', path: '/x/3', createdAt: '', updatedAt: ''),
      ],
      // Reordering is only enabled under the "All" filter.
      selectedProjectGroupId: null,
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('p2')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveTo(tester.getCenter(find.text('p1')));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(api.reorderedProjectIds, hasLength(1));
    expect(api.reorderedProjectIds.single, orderedEquals([2, 1, 3]));
  });

  testWidgets('Long press drag moves a project to the bottom', (tester) async {
    final api = _FakeApiService();
    final state = AppState.test(
      api: api,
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
        Project(id: 1, name: 'p1', path: '/x/1', createdAt: '', updatedAt: ''),
        Project(id: 2, name: 'p2', path: '/x/2', createdAt: '', updatedAt: ''),
        Project(id: 3, name: 'p3', path: '/x/3', createdAt: '', updatedAt: ''),
      ],
      selectedProjectGroupId: null,
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    // onReorderItem already reports newIndex adjusted for the removed
    // item, so dropping p1 below p3 must land it last, not mid-list.
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('p1')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    final tileBottom = tester.getBottomLeft(
      find.ancestor(
        of: find.text('p3'),
        matching: find.byType(ReorderableDelayedDragStartListener),
      ),
    );
    await gesture.moveTo(tester.getCenter(find.text('p3')));
    await tester.pump();
    await gesture.moveTo(tileBottom + const Offset(0, 4));
    await gesture.moveTo(tileBottom + const Offset(0, 40));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(api.reorderedProjectIds, hasLength(1));
    expect(api.reorderedProjectIds.single, orderedEquals([2, 3, 1]));
  });

  testWidgets('Project drag is disabled while searching', (tester) async {
    final state = AppState.test(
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
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);
    await tester.enterText(find.byKey(const Key('sidebar_search')), 'p');
    await tester.pumpAndSettle();

    final listener = tester.widget<ReorderableDelayedDragStartListener>(
      find.byType(ReorderableDelayedDragStartListener),
    );
    expect(listener.enabled, isFalse);
  });

  testWidgets('Projects start collapsed when no thread is active', (
    tester,
  ) async {
    final state = AppState.test(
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
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.text('PROJECTS'), findsOneWidget);
    expect(find.text('THREADS'), findsNothing);
    expect(find.text('Agents'), findsOneWidget);
    expect(find.text('My thread'), findsNothing);
    expect(find.byKey(const Key('sidebar_project_context')), findsNothing);

    await tester.tap(find.text('p'));
    await tester.pumpAndSettle();

    expect(find.text('THREADS'), findsOneWidget);
    expect(find.text('PROJECTS'), findsNothing);
    expect(find.text('Agents'), findsOneWidget);
    expect(find.text('Editor'), findsOneWidget);
    expect(find.text('My thread'), findsOneWidget);
    expect(find.byKey(const Key('sidebar_project_context')), findsOneWidget);
    expect(find.byKey(const Key('sidebar_back')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('sidebar_back')),
        matching: find.byIcon(Icons.arrow_back),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('sidebar_back')),
        matching: find.text('Back'),
      ),
      findsNothing,
    );
    expect(find.byIcon(Icons.chevron_right), findsNothing);
  });

  testWidgets('Project back button uses a compact labeled icon', (
    tester,
  ) async {
    final state = AppState.test(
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
        Project(
          id: 1,
          name: 'alpha-project',
          path: '/x',
          createdAt: '',
          updatedAt: '',
        ),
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

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final button = find.byKey(const Key('sidebar_back'));
    expect(
      find.descendant(of: button, matching: find.byIcon(Icons.arrow_back)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: button, matching: find.text('Back')),
      findsNothing,
    );
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: button,
              matching: find.byIcon(Icons.arrow_back),
            ),
          )
          .semanticLabel,
      'Back',
    );
    expect(
      find.descendant(of: button, matching: find.text('alpha-project')),
      findsNothing,
    );
  });

  testWidgets('Project tiles do not show a chevron', (tester) async {
    final state = AppState.test(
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
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.text('p'), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right), findsNothing);
  });

  testWidgets('Opening a project slides the thread list over the projects', (
    tester,
  ) async {
    final state = AppState.test(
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
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.text('PROJECTS'), findsOneWidget);
    expect(find.text('THREADS'), findsNothing);

    await tester.tap(find.text('p'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 140));

    expect(find.text('PROJECTS'), findsOneWidget);
    expect(find.text('THREADS'), findsOneWidget);

    await tester.pumpAndSettle();

    expect(find.text('PROJECTS'), findsNothing);
    expect(find.text('THREADS'), findsOneWidget);
    expect(find.text('My thread'), findsOneWidget);

    await tester.tap(find.byKey(const Key('sidebar_back')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 140));

    expect(find.text('PROJECTS'), findsOneWidget);
    expect(find.text('THREADS'), findsOneWidget);

    await tester.pumpAndSettle();

    expect(find.text('PROJECTS'), findsOneWidget);
    expect(find.text('THREADS'), findsNothing);
    expect(find.text('p'), findsOneWidget);
  });

  testWidgets('Sidebar labels projects with their machine', (tester) async {
    final state = AppState.test(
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
        Project(
          id: 1,
          name: 'remote-project',
          path: '/opt/remote-project',
          isRepo: true,
          gitBranch: 'main',
          nodeId: 'node-b',
          createdAt: '',
          updatedAt: '',
        ),
      ],
      federationNodes: [
        FederationNode(id: 'node-b', name: 'Office PC', online: true),
      ],
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.text('Office PC · main'), findsOneWidget);
    expect(find.byIcon(Icons.computer_outlined), findsOneWidget);
  });

  testWidgets('Sidebar shows project git branch', (tester) async {
    final state = AppState.test(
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
        Project(
          id: 1,
          name: 'p',
          path: '/x',
          isRepo: true,
          gitBranch: 'main',
          createdAt: '',
          updatedAt: '',
        ),
      ],
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.text('main'), findsOneWidget);
  });

  testWidgets('Sidebar renders long git branch without layout exception', (
    tester,
  ) async {
    final state = AppState.test(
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
        Project(
          id: 1,
          name: 'p',
          path: '/x',
          isRepo: true,
          gitBranch: 'feature/very-long-branch-name',
          createdAt: '',
          updatedAt: '',
        ),
      ],
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.byType(ListTile), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Shift+click delete skips confirmation and removes thread', (
    tester,
  ) async {
    final api = _FakeApiService();
    final state = AppState.test(
      api: api,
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

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();

    final threadTile = find
        .ancestor(of: find.text('My thread'), matching: find.byType(ListTile))
        .first;
    final more = find.descendant(
      of: threadTile,
      matching: find.byIcon(Icons.more_vert),
    );
    expect(more, findsOneWidget);
    await tester.tap(more);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Delete thread'));
    await tester.pumpAndSettle();

    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();

    expect(
      find.text('Delete this thread? This cannot be undone.'),
      findsNothing,
    );
    expect(find.text('My thread'), findsNothing);
    expect(api.deletedThreadIds, contains('a'));
    expect(state.threads, isEmpty);
  });

  testWidgets('Click delete without shift shows confirmation', (tester) async {
    final state = AppState.test(
      api: _FakeApiService(),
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

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final threadTile = find
        .ancestor(of: find.text('My thread'), matching: find.byType(ListTile))
        .first;
    final more = find.descendant(
      of: threadTile,
      matching: find.byIcon(Icons.more_vert),
    );
    expect(more, findsOneWidget);
    await tester.tap(more);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Delete thread'));
    await tester.pumpAndSettle();

    expect(
      find.text('Delete this thread? This cannot be undone.'),
      findsOneWidget,
    );
  });

  testWidgets('Confirm thread delete removes it', (tester) async {
    final api = _FakeApiService();
    final state = AppState.test(
      api: api,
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

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final threadTile = find
        .ancestor(of: find.text('My thread'), matching: find.byType(ListTile))
        .first;
    final more = find.descendant(
      of: threadTile,
      matching: find.byIcon(Icons.more_vert),
    );
    await tester.tap(more);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Delete thread'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(api.deletedThreadIds, contains('a'));
    expect(state.threads, isEmpty);
    expect(find.text('My thread'), findsNothing);
  });

  testWidgets('Cancel thread delete does not remove it', (tester) async {
    final api = _FakeApiService();
    final state = AppState.test(
      api: api,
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

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final threadTile = find
        .ancestor(of: find.text('My thread'), matching: find.byType(ListTile))
        .first;
    final more = find.descendant(
      of: threadTile,
      matching: find.byIcon(Icons.more_vert),
    );
    await tester.tap(more);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Delete thread'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();

    expect(
      find.text('Delete this thread? This cannot be undone.'),
      findsNothing,
    );
    expect(api.deletedThreadIds, isEmpty);
    expect(state.threads, hasLength(1));
    expect(find.text('My thread'), findsOneWidget);
  });

  testWidgets('User chip is a rounded pill', (tester) async {
    final state = AppState.test(
      api: _FakeApiService(),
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

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final chip = find
        .ancestor(of: find.text('owner'), matching: find.byType(Container))
        .first;
    final deco = tester.widget<Container>(chip).decoration as BoxDecoration?;
    expect(deco, isNotNull);
    expect(deco!.borderRadius, BorderRadius.circular(16));
  });

  testWidgets('Project threads scroll in a single list', (tester) async {
    final state = AppState.test(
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

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.byType(ListView), findsOneWidget);
    expect(find.text('My thread'), findsOneWidget);
    expect(
      find.ancestor(
        of: find.text('My thread'),
        matching: find.byType(ListView),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Tapping a project does not clear the active thread', (
    tester,
  ) async {
    final state = AppState.test(
      api: _FakeApiService(),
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
        Project(id: 1, name: 'p1', path: '/x', createdAt: '', updatedAt: ''),
        Project(id: 2, name: 'p2', path: '/y', createdAt: '', updatedAt: ''),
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

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(state.activeThreadId, 'a');

    await tester.tap(find.byKey(const Key('sidebar_back')));
    await tester.pumpAndSettle();
    expect(find.text('p2'), findsOneWidget);

    await tester.tap(find.text('p2'));
    await tester.pumpAndSettle();

    expect(state.activeThreadId, 'a');
    expect(state.activeProjectId, 1);
    expect(find.text('My thread'), findsNothing);
  });

  testWidgets('Project three-dot menu opens rename dialog', (tester) async {
    final state = AppState.test(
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
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final projectTile = find
        .ancestor(of: find.text('p'), matching: find.byType(ListTile))
        .first;
    final more = find.descendant(
      of: projectTile,
      matching: find.byIcon(Icons.more_vert),
    );
    expect(more, findsOneWidget);

    await tester.tap(more);
    await tester.pumpAndSettle();

    expect(find.text('Rename'), findsOneWidget);
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();

    expect(state.dialog, DialogKind.renameProject);
    expect(state.renameProjectId, 1);
    expect(state.renameInitialName, 'p');
  });

  testWidgets('Thread three-dot menu opens rename dialog', (tester) async {
    final state = AppState.test(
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

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final threadTile = find
        .ancestor(of: find.text('My thread'), matching: find.byType(ListTile))
        .first;
    final more = find.descendant(
      of: threadTile,
      matching: find.byIcon(Icons.more_vert),
    );
    expect(more, findsOneWidget);

    await tester.tap(more);
    await tester.pumpAndSettle();

    expect(find.text('Rename'), findsOneWidget);
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();

    expect(state.dialog, DialogKind.renameThread);
    expect(state.renameThreadId, 'a');
    expect(state.renameInitialName, 'My thread');
  });

  testWidgets('Project pin menu item is present and toggles pin', (
    tester,
  ) async {
    final api = _FakeApiService();
    final state = AppState.test(
      api: api,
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
    );
    api.pinProjectReturns[1] = Project(
      id: 1,
      name: 'p',
      path: '/x',
      pinned: true,
      createdAt: '',
      updatedAt: '',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final projectTile = find
        .ancestor(of: find.text('p'), matching: find.byType(ListTile))
        .first;
    final more = find.descendant(
      of: projectTile,
      matching: find.byIcon(Icons.more_vert),
    );
    await tester.tap(more);
    await tester.pumpAndSettle();

    expect(find.text('Pin'), findsOneWidget);
    final pinIcon = tester.widget<Icon>(find.byIcon(Icons.push_pin).first);
    final primary = Theme.of(tester.element(find.byType(Scaffold)))
        .colorScheme
        .primary;
    expect(pinIcon.color, primary);

    await tester.tap(find.text('Pin'));
    await tester.pumpAndSettle();

    expect(api.pinnedProjectIds, contains(1));
    expect(state.projects.first.pinned, isTrue);

    // Reopen the menu and confirm it now reads "Unpin".
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.text('Unpin'), findsOneWidget);
  });

  testWidgets('Project menu action does not leave the tile highlighted', (
    tester,
  ) async {
    final api = _FakeApiService();
    final state = AppState.test(
      api: api,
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
    );
    api.pinProjectReturns[1] = Project(
      id: 1,
      name: 'p',
      path: '/x',
      pinned: true,
      createdAt: '',
      updatedAt: '',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final projectTile = find
        .ancestor(of: find.text('p'), matching: find.byType(ListTile))
        .first;
    final more = find.descendant(
      of: projectTile,
      matching: find.byIcon(Icons.more_vert),
    );

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(more));
    await mouse.down(tester.getCenter(more));
    await mouse.up();
    await tester.pumpAndSettle();

    await mouse.moveTo(tester.getCenter(find.text('Pin')));
    await tester.pump();
    expect(_tileInkStates(tester, projectTile), contains(WidgetState.focused));

    await mouse.down(tester.getCenter(find.text('Pin')));
    await mouse.up();
    await tester.pumpAndSettle();

    // Picking an item focused the tile's focus node through the menu's
    // overlay; after close the tile must not keep a stale focused state.
    expect(
      _tileInkStates(tester, projectTile),
      isNot(contains(WidgetState.focused)),
    );

    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(_tileInkStates(tester, projectTile), isEmpty);
  });

  testWidgets('Thread menu action does not leave the tile highlighted', (
    tester,
  ) async {
    final api = _FakeApiService();
    final state = AppState.test(
      api: api,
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
    api.pinThreadReturns['a'] = Thread(
      id: 'a',
      title: 'My thread',
      projectId: 1,
      model: '',
      permissionMode: 'normal',
      pinned: true,
      createdAt: '',
      updatedAt: '',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final threadTile = find
        .ancestor(of: find.text('My thread'), matching: find.byType(ListTile))
        .first;
    final more = find.descendant(
      of: threadTile,
      matching: find.byIcon(Icons.more_vert),
    );

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(more));
    await mouse.down(tester.getCenter(more));
    await mouse.up();
    await tester.pumpAndSettle();

    await mouse.moveTo(tester.getCenter(find.text('Pin')));
    await tester.pump();
    expect(_tileInkStates(tester, threadTile), contains(WidgetState.focused));

    await mouse.down(tester.getCenter(find.text('Pin')));
    await mouse.up();
    await tester.pumpAndSettle();

    expect(
      _tileInkStates(tester, threadTile),
      isNot(contains(WidgetState.focused)),
    );

    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(_tileInkStates(tester, threadTile), isEmpty);
  });

  testWidgets('Project pin menu item sorts pinned projects to top', (
    tester,
  ) async {
    final api = _FakeApiService();
    final state = AppState.test(
      api: api,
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
        Project(
          id: 1,
          name: 'First',
          path: '/x',
          position: 0,
          createdAt: '',
          updatedAt: '',
        ),
        Project(
          id: 2,
          name: 'Second',
          path: '/y',
          position: 1,
          createdAt: '',
          updatedAt: '',
        ),
      ],
    );
    api.pinProjectReturns[2] = Project(
      id: 2,
      name: 'Second',
      path: '/y',
      position: 1,
      pinned: true,
      createdAt: '',
      updatedAt: '',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final secondProjectTile = find
        .ancestor(of: find.text('Second'), matching: find.byType(ListTile))
        .first;
    final more = find.descendant(
      of: secondProjectTile,
      matching: find.byIcon(Icons.more_vert),
    );
    await tester.tap(more);
    await tester.pumpAndSettle();

    expect(find.text('Pin'), findsOneWidget);
    final pinIcon = tester.widget<Icon>(find.byIcon(Icons.push_pin).first);
    final primary = Theme.of(tester.element(find.byType(Scaffold)))
        .colorScheme
        .primary;
    expect(pinIcon.color, primary);

    await tester.tap(find.text('Pin'));
    await tester.pumpAndSettle();

    expect(api.pinnedProjectIds, contains(2));
    // The pinned project should now be first in the list.
    final projectTiles = find.byType(ListTile);
    final firstTile = projectTiles.at(0);
    expect(
      find.descendant(of: firstTile, matching: find.text('Second')),
      findsOneWidget,
    );
    expect(state.projects.first.id, 2);
  });

  testWidgets('Thread pin menu item is present and toggles pin', (
    tester,
  ) async {
    final api = _FakeApiService();
    final state = AppState.test(
      api: api,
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
    api.pinThreadReturns['a'] = Thread(
      id: 'a',
      title: 'My thread',
      projectId: 1,
      model: '',
      permissionMode: 'normal',
      pinned: true,
      createdAt: '',
      updatedAt: '',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final threadTile = find
        .ancestor(of: find.text('My thread'), matching: find.byType(ListTile))
        .first;
    final more = find.descendant(
      of: threadTile,
      matching: find.byIcon(Icons.more_vert),
    );
    await tester.tap(more);
    await tester.pumpAndSettle();

    expect(find.text('Pin'), findsOneWidget);
    final pinIcon = tester.widget<Icon>(find.byIcon(Icons.push_pin).first);
    final primary = Theme.of(tester.element(find.byType(Scaffold)))
        .colorScheme
        .primary;
    expect(pinIcon.color, primary);

    await tester.tap(find.text('Pin'));
    await tester.pumpAndSettle();

    expect(api.pinnedThreadIds, contains('a'));
    expect(state.threads.first.pinned, isTrue);

    // Reopen the menu and confirm it now reads "Unpin".
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.text('Unpin'), findsOneWidget);
  });

  testWidgets('⌘+Shift+P pins the active thread with the sidebar closed', (
    tester,
  ) async {
    final api = _FakeApiService();
    final state = _pinShortcutState(
      api,
      threads: [
        _pinShortcutThread(
          'b',
          title: 'Newer thread',
          updatedAt: '2026-01-02T00:00:00Z',
        ),
        _pinShortcutThread('a', updatedAt: '2026-01-01T00:00:00Z'),
      ],
      activeThreadId: 'a',
    );
    api.pinThreadReturns['a'] = _pinShortcutThread(
      'a',
      pinned: true,
      updatedAt: '2026-01-01T00:00:00Z',
    );

    await tester.pumpWidget(
      _buildWithState(state, platform: TargetPlatform.macOS),
    );

    expect(state.threads.first.id, 'b');
    await _sendPinShortcut(tester);

    expect(api.pinnedThreadIds, contains('a'));
    expect(state.threads.first.id, 'a');
    expect(state.threads.first.pinned, isTrue);
  });

  testWidgets('⌘+Shift+P unpins the active pinned thread', (tester) async {
    final api = _FakeApiService();
    final state = _pinShortcutState(
      api,
      threads: [_pinShortcutThread('a', pinned: true)],
      activeThreadId: 'a',
    );
    api.pinThreadReturns['a'] = _pinShortcutThread('a');

    await tester.pumpWidget(
      _buildWithState(state, platform: TargetPlatform.macOS),
    );
    await _openDrawer(tester);
    await _sendPinShortcut(tester);

    expect(api.unpinnedThreadIds, contains('a'));
    expect(state.threads.single.pinned, isFalse);
  });

  testWidgets('⌘+Shift+P pins the focused thread when none is selected', (
    tester,
  ) async {
    final api = _FakeApiService();
    final state = _pinShortcutState(api, threads: [_pinShortcutThread('a')]);
    api.pinThreadReturns['a'] = _pinShortcutThread('a', pinned: true);
    api.projectThreadsResult = [...state.threads];

    await tester.pumpWidget(
      _buildWithState(state, platform: TargetPlatform.macOS),
    );
    await _openDrawer(tester);
    await tester.tap(find.text('p'));
    await tester.pumpAndSettle();

    Focus.of(tester.element(find.text('My thread'))).requestFocus();
    await tester.pump();
    await _sendPinShortcut(tester);

    expect(api.pinnedThreadIds, contains('a'));
  });

  testWidgets('⌘+Shift+P does nothing without a selected thread', (
    tester,
  ) async {
    final api = _FakeApiService();
    final state = _pinShortcutState(api, threads: [_pinShortcutThread('a')]);

    await tester.pumpWidget(
      _buildWithState(state, platform: TargetPlatform.macOS),
    );
    await _openDrawer(tester);
    await _sendPinShortcut(tester);

    expect(api.pinnedThreadIds, isEmpty);
    expect(api.unpinnedThreadIds, isEmpty);
  });

  testWidgets('Ctrl+Shift+P pins the active thread on Linux', (tester) async {
    final api = _FakeApiService();
    final state = _pinShortcutState(
      api,
      threads: [_pinShortcutThread('a')],
      activeThreadId: 'a',
    );
    api.pinThreadReturns['a'] = _pinShortcutThread('a', pinned: true);

    await tester.pumpWidget(
      _buildWithState(state, platform: TargetPlatform.linux),
    );
    await _openDrawer(tester);
    await _sendPinShortcut(tester, modifier: LogicalKeyboardKey.controlLeft);

    expect(api.pinnedThreadIds, contains('a'));
  });

  testWidgets('Project delete menu item shows confirmation', (tester) async {
    final api = _FakeApiService();
    final state = AppState.test(
      api: api,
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
        Project(
          id: 1,
          name: 'MyProject',
          path: '/x',
          createdAt: '',
          updatedAt: '',
        ),
      ],
      threads: [],
      activeProjectId: 1,
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    // Open the project's more-vert menu.
    final projectTile = find
        .ancestor(of: find.text('MyProject'), matching: find.byType(ListTile))
        .first;
    final more = find.descendant(
      of: projectTile,
      matching: find.byIcon(Icons.more_vert),
    );
    expect(more, findsOneWidget);
    await tester.tap(more);
    await tester.pumpAndSettle();

    // Tap "Delete project".
    expect(find.text('Delete project'), findsOneWidget);
    await tester.tap(find.text('Delete project'));
    await tester.pumpAndSettle();

    // Confirmation dialog should be visible.
    expect(find.textContaining('Remove "MyProject"'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
  });

  testWidgets('Confirm project delete removes it', (tester) async {
    final api = _FakeApiService();
    final state = AppState.test(
      api: api,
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
        Project(
          id: 1,
          name: 'MyProject',
          path: '/x',
          createdAt: '',
          updatedAt: '',
        ),
        Project(id: 2, name: 'Other', path: '/y', createdAt: '', updatedAt: ''),
      ],
      threads: [],
      activeProjectId: 1,
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    // Open the project's more-vert menu and tap delete.
    final projectTile = find
        .ancestor(of: find.text('MyProject'), matching: find.byType(ListTile))
        .first;
    await tester.tap(
      find.descendant(of: projectTile, matching: find.byIcon(Icons.more_vert)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Delete project'));
    await tester.pumpAndSettle();

    // Confirm.
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(api.deletedProjectIds, contains(1));
    expect(find.text('MyProject'), findsNothing);
    expect(state.projects, hasLength(1));
  });

  testWidgets('Shift+click project delete skips confirmation', (tester) async {
    final api = _FakeApiService();
    final state = AppState.test(
      api: api,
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
        Project(
          id: 1,
          name: 'MyProject',
          path: '/x',
          createdAt: '',
          updatedAt: '',
        ),
      ],
      threads: [],
      activeProjectId: 1,
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();

    // Open the project's more-vert menu and tap delete.
    final projectTile = find
        .ancestor(of: find.text('MyProject'), matching: find.byType(ListTile))
        .first;
    await tester.tap(
      find.descendant(of: projectTile, matching: find.byIcon(Icons.more_vert)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Delete project'));
    await tester.pumpAndSettle();

    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();

    // No confirmation dialog should have appeared.
    expect(find.textContaining('Remove "MyProject"'), findsNothing);
    expect(api.deletedProjectIds, contains(1));
    expect(state.projects, isEmpty);
  });

  testWidgets('Cancel project delete does not remove it', (tester) async {
    final api = _FakeApiService();
    final state = AppState.test(
      api: api,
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
        Project(
          id: 1,
          name: 'MyProject',
          path: '/x',
          createdAt: '',
          updatedAt: '',
        ),
      ],
      threads: [],
      activeProjectId: 1,
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final projectTile = find
        .ancestor(of: find.text('MyProject'), matching: find.byType(ListTile))
        .first;
    await tester.tap(
      find.descendant(of: projectTile, matching: find.byIcon(Icons.more_vert)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Delete project'));
    await tester.pumpAndSettle();

    // Tap Cancel.
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Remove "MyProject"'), findsNothing);
    expect(api.deletedProjectIds, isEmpty);
    expect(find.text('MyProject'), findsOneWidget);
    expect(state.projects, hasLength(1));
  });

  testWidgets('Delete project with active thread clears selection', (
    tester,
  ) async {
    final api = _FakeApiService();
    final state = AppState.test(
      api: api,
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
        Project(
          id: 1,
          name: 'MyProject',
          path: '/x',
          createdAt: '',
          updatedAt: '',
        ),
        Project(id: 2, name: 'Other', path: '/y', createdAt: '', updatedAt: ''),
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

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    await tester.tap(find.byKey(const Key('sidebar_back')));
    await tester.pumpAndSettle();

    final projectTile = find
        .ancestor(of: find.text('MyProject'), matching: find.byType(ListTile))
        .first;
    await tester.tap(
      find.descendant(of: projectTile, matching: find.byIcon(Icons.more_vert)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Delete project'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(api.deletedProjectIds, contains(1));
    expect(find.text('MyProject'), findsNothing);
    expect(find.text('My thread'), findsNothing);
    expect(state.projects, hasLength(1));
    expect(state.activeProjectId, 2);
  });

  testWidgets('Connection status icon shows connected', (tester) async {
    final api = _FakeApiService()..healthOk = true;
    final state = AppState.test(
      api: api,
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
      activeProjectId: 1,
    );
    await state.checkConnection();

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final chipRow = find.ancestor(
      of: find.text('owner'),
      matching: find.byType(Row),
    );
    expect(
      find.descendant(of: chipRow, matching: find.byIcon(Icons.cloud_done)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: chipRow, matching: find.byIcon(Icons.more_vert)),
      findsOneWidget,
    );
    expect(find.text('Connected'), findsNothing);
  });

  testWidgets('Connection status icon shows disconnected', (tester) async {
    final api = _FakeApiService()..healthOk = false;
    final state = AppState.test(
      api: api,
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
      activeProjectId: 1,
    );
    await state.checkConnection();

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final chipRow = find.ancestor(
      of: find.text('owner'),
      matching: find.byType(Row),
    );
    expect(
      find.descendant(of: chipRow, matching: find.byIcon(Icons.cloud_off)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: chipRow, matching: find.byIcon(Icons.more_vert)),
      findsOneWidget,
    );
    expect(find.text('Disconnected'), findsNothing);
  });

  testWidgets('Connection status icon shows checking', (tester) async {
    final api = _FakeApiService();
    final state = AppState.test(
      api: api,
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
      activeProjectId: 1,
      connectionStatus: ConnectionStatus.checking,
    );

    await tester.pumpWidget(_buildWithState(state));
    // Use pump instead of pumpAndSettle to avoid timing out on the
    // CircularProgressIndicator in the checking state.
    final scaffold = tester.state<ScaffoldState>(find.byType(Scaffold));
    scaffold.openDrawer();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final chipRow = find.ancestor(
      of: find.text('owner'),
      matching: find.byType(Row),
    );
    expect(
      find.descendant(
        of: chipRow,
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: chipRow, matching: find.byIcon(Icons.more_vert)),
      findsOneWidget,
    );
    expect(find.text('Checking connection\u2026'), findsNothing);
  });

  testWidgets('User chip is hidden when no server is configured', (
    tester,
  ) async {
    final state = AppState.test();

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.byType(CircleAvatar), findsNothing);
  });

  testWidgets('User chip is shown when a server is configured', (tester) async {
    final state = AppState.test(api: _FakeApiService());

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.byType(CircleAvatar), findsOneWidget);
  });

  testWidgets('User chip is hidden when the bundled local server is active', (
    tester,
  ) async {
    final multi = MultiServerState();
    multi.addTestConnection(
      ServerProfile(
        id: MultiServerState.localProfileId,
        label: 'local',
        baseUrl: 'http://127.0.0.1:41234',
        token: 't',
        username: 'local',
        createdAt: DateTime(2024, 1, 2).toUtc(),
        isPrimary: true,
        isLocal: true,
      ),
      _FakeApiService(),
    );
    final state = AppState.test(
      multiServerState: multi,
      user: User(
        id: 1,
        username: 'local',
        role: 'user',
        totpEnabled: false,
        isOwner: true,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.byType(CircleAvatar), findsNothing);
    expect(find.text('local'), findsNothing);
    expect(find.byIcon(Icons.more_vert), findsNothing);
  });

  testWidgets(
    'User chip is hidden when local is active among multiple servers',
    (tester) async {
      final multi = MultiServerState();
      final api = _FakeApiService();
      multi.addTestConnection(
        ServerProfile(
          id: 'remote',
          label: 'remote',
          baseUrl: 'http://remote:7878',
          token: 't2',
          username: 'owner',
          createdAt: DateTime(2024, 1, 1).toUtc(),
        ),
        api,
      );
      multi.addTestConnection(
        ServerProfile(
          id: MultiServerState.localProfileId,
          label: 'local',
          baseUrl: 'http://127.0.0.1:41234',
          token: 't',
          username: 'local',
          createdAt: DateTime(2024, 1, 2).toUtc(),
          isPrimary: true,
          isLocal: true,
        ),
        api,
      );
      final state = AppState.test(
        multiServerState: multi,
        user: User(
          id: 1,
          username: 'local',
          role: 'user',
          totpEnabled: false,
          isOwner: true,
          providerId: 'devin-cli',
          providerCommand: 'devin',
        ),
      );

      await tester.pumpWidget(_buildWithState(state));
      await _openDrawer(tester);

      expect(find.byType(CircleAvatar), findsNothing);
      expect(find.text('This device'), findsOneWidget);
    },
  );

  testWidgets('User chip is shown when a remote server is active', (
    tester,
  ) async {
    final multi = MultiServerState();
    final api = _FakeApiService();
    multi.addTestConnection(
      ServerProfile(
        id: MultiServerState.localProfileId,
        label: 'local',
        baseUrl: 'http://127.0.0.1:41234',
        token: 't',
        username: 'local',
        createdAt: DateTime(2024, 1, 2).toUtc(),
        isLocal: true,
      ),
      api,
    );
    multi.addTestConnection(
      ServerProfile(
        id: 'remote',
        label: 'remote',
        baseUrl: 'http://remote:7878',
        token: 't2',
        username: 'owner',
        createdAt: DateTime(2024, 1, 1).toUtc(),
        isPrimary: true,
      ),
      api,
    );
    final state = AppState.test(
      multiServerState: multi,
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

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.byType(CircleAvatar), findsOneWidget);
    expect(find.text('owner'), findsOneWidget);
  });

  testWidgets('Settings topics are disabled without a server', (tester) async {
    final state = AppState.test();
    state.setPage(MainPage.settings);

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    ListTile tile(String label) => tester.widget<ListTile>(
      find.ancestor(of: find.text(label), matching: find.byType(ListTile)),
    );

    expect(tile('Account').enabled, isFalse);
    expect(tile('Providers').enabled, isFalse);
    // Git is owner-only and absent without a signed-in owner.
    expect(find.text('Git'), findsNothing);
    expect(tile('Directories').enabled, isFalse);
    expect(tile('About').enabled, isTrue);
    expect(tile('Personalization').enabled, isTrue);
    expect(tile('Servers').enabled, isTrue);
    expect(tile('Servers').selected, isTrue);

    state.setSettingsTopicIndex(2);
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    expect(state.settingsTopicIndex, 2);
  });

  testWidgets('Pinned project shows a leading border', (tester) async {
    final state = AppState.test(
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
        Project(
          id: 1,
          name: 'Pinned project',
          path: '/x',
          pinned: true,
          createdAt: '',
          updatedAt: '',
        ),
      ],
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final container = tester.widget<AnimatedContainer>(
      find
          .ancestor(
            of: find.text('Pinned project'),
            matching: find.byType(AnimatedContainer),
          )
          .first,
    );
    final decoration = container.decoration as BoxDecoration;
    final border = decoration.border as Border?;
    expect(border, isNotNull);
    expect(border!.left, isNot(BorderSide.none));
    expect(border.left.width, 3);
  });

  testWidgets('Pinned thread shows a leading border', (tester) async {
    final state = AppState.test(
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
          title: 'Pinned thread',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          pinned: true,
          createdAt: '',
          updatedAt: '',
        ),
        Thread(
          id: 'b',
          title: 'Active thread',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
      ],
      activeProjectId: 1,
      activeThreadId: 'b',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final container = tester.widget<Container>(
      find
          .ancestor(
            of: find.text('Pinned thread'),
            matching: find.byType(Container),
          )
          .first,
    );
    final decoration = container.decoration as BoxDecoration;
    final border = decoration.border as Border?;
    expect(border, isNotNull);
    expect(find.byKey(const Key('thread_accent_rail_a')), findsOneWidget);
    final rail = tester.widget<Positioned>(
      find.byKey(const Key('thread_accent_rail_a')),
    );
    expect(rail.width, 3);
  });

  testWidgets('Inactive thread actions appear on hover', (tester) async {
    final state = AppState.test(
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
          title: 'Quiet thread',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
      ],
      activeProjectId: 1,
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);
    await tester.tap(find.text('p'));
    await tester.pumpAndSettle();

    final threadTile = find
        .ancestor(
          of: find.text('Quiet thread'),
          matching: find.byType(ListTile),
        )
        .first;
    final more = find.descendant(
      of: threadTile,
      matching: find.byIcon(Icons.more_vert),
    );

    expect(_nearestAncestor<IgnorePointer>(tester, more).ignoring, isTrue);
    expect(_nearestAncestor<AnimatedOpacity>(tester, more).opacity, 0);

    final mouse = await _hoverWidget(tester, threadTile);
    await tester.pumpAndSettle();

    try {
      expect(_nearestAncestor<IgnorePointer>(tester, more).ignoring, isFalse);
      expect(_nearestAncestor<AnimatedOpacity>(tester, more).opacity, 1);
    } finally {
      await mouse.removePointer();
    }
  });

  testWidgets('Deleting a thread slides the tile out before removing it', (
    tester,
  ) async {
    final api = _FakeApiService();
    final state = AppState.test(
      api: api,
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

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();

    final threadTile = find
        .ancestor(of: find.text('My thread'), matching: find.byType(ListTile))
        .first;
    final more = find.descendant(
      of: threadTile,
      matching: find.byIcon(Icons.more_vert),
    );
    expect(more, findsOneWidget);
    await tester.tap(more);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Delete thread'));

    await tester.pump(const Duration(milliseconds: 150));

    // The thread is still visible mid-slide and the backend call is delayed.
    expect(find.text('My thread'), findsOneWidget);
    expect(api.deletedThreadIds, isEmpty);

    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();

    expect(api.deletedThreadIds, contains('a'));
    expect(state.threads, isEmpty);
    expect(find.text('My thread'), findsNothing);
  });

  testWidgets('Sidebar search filters projects and threads', (tester) async {
    final state = AppState.test(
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
        Project(id: 1, name: 'alpha', path: '/x', createdAt: '', updatedAt: ''),
        Project(id: 2, name: 'beta', path: '/y', createdAt: '', updatedAt: ''),
      ],
      threads: [
        Thread(
          id: 'a',
          title: 'alpha task',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        Thread(
          id: 'b',
          title: 'beta task',
          projectId: 2,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
      ],
      activeProjectId: 1,
      activeThreadId: 'a',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final search = find.byKey(const Key('sidebar_search'));
    expect(search, findsOneWidget);
    expect(find.text('alpha task'), findsOneWidget);

    await tester.tap(find.byKey(const Key('sidebar_back')));
    await tester.pumpAndSettle();

    await tester.enterText(search, 'beta task');
    await tester.pumpAndSettle();

    expect(find.text('beta'), findsOneWidget);
    expect(find.text('alpha'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(ListTile),
        matching: find.text('beta task'),
      ),
      findsNothing,
    );

    await tester.tap(find.text('beta'));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(ListTile),
        matching: find.text('beta task'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(ListTile),
        matching: find.text('alpha task'),
      ),
      findsNothing,
    );

    await tester.tap(find.byKey(const Key('sidebar_back')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    expect(find.text('alpha'), findsOneWidget);
    expect(find.text('beta'), findsOneWidget);
    expect(find.text('alpha task'), findsNothing);
    expect(find.text('beta task'), findsNothing);
  });

  testWidgets('Search shows no results when nothing matches', (tester) async {
    final state = AppState.test(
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
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    await tester.enterText(find.byKey(const Key('sidebar_search')), 'xyz');
    await tester.pumpAndSettle();

    expect(find.text('p'), findsNothing);
    expect(find.text('My thread'), findsNothing);
    expect(find.text('No threads found.'), findsOneWidget);
  });

  testWidgets('Active thread shows working status while sending', (
    tester,
  ) async {
    final state = AppState.test(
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
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 'a',
          title: 'My thread',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
      ),
      sending: true,
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(_statusInThread('My thread', 'Working'), findsOneWidget);
  });

  testWidgets('Active thread shows awaiting input while a question is open', (
    tester,
  ) async {
    final state = AppState.test(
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
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 'a',
          title: 'My thread',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
      ),
      sending: true,
      pendingAskRequest: AskRequest(
        requestId: 'a1',
        message: 'Need a choice',
        questions: [AskQuestion(id: 'q1', prompt: 'Which?', fieldType: 'text')],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(_statusInThread('My thread', 'Awaiting Input'), findsOneWidget);
    expect(_statusInThread('My thread', 'Working'), findsNothing);
  });

  testWidgets('Active thread shows awaiting input from run attention', (
    tester,
  ) async {
    final state = AppState.test(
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
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 'a',
          title: 'My thread',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    state.handleRunEventForTest(
      SseEvent(
        'run_status',
        '{"thread_id":"a","run_id":"r1","status":"running","attention":"ask","updated_at":"x"}',
      ),
    );
    await tester.pump();

    expect(_statusInThread('My thread', 'Awaiting Input'), findsOneWidget);
    expect(_statusInThread('My thread', 'Working'), findsNothing);
  });

  testWidgets('Active thread shows done status after assistant reply', (
    tester,
  ) async {
    final state = AppState.test(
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
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 'a',
          title: 'My thread',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [
          Message(role: 'user', content: 'hello'),
          Message(role: 'assistant', content: 'done'),
        ],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(_statusInThread('My thread', 'Done'), findsOneWidget);
  });

  testWidgets('Inactive thread shows done from its last message role', (
    tester,
  ) async {
    final thread = Thread(
      id: 'a',
      title: 'My thread',
      projectId: 1,
      model: '',
      permissionMode: 'normal',
      createdAt: '',
      updatedAt: '',
      lastMessageRole: 'assistant',
    );
    final state = AppState.test(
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
      threads: [thread],
      activeProjectId: 1,
      // A different thread is open so 'a' is the background tile.
      activeThreadId: 'other',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 'other',
          title: 'Other',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(_statusInThread('My thread', 'Done'), findsOneWidget);
  });

  testWidgets('Inactive thread follows run events without being active', (
    tester,
  ) async {
    final state = AppState.test(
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
          id: 'bg',
          title: 'Background',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
      ],
      activeProjectId: 1,
      activeThreadId: 'fg',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 'fg',
          title: 'Foreground',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);
    expect(_statusInThread('Background', 'Working'), findsNothing);
    expect(_statusInThread('Background', 'Done'), findsNothing);

    // The global stream reports the background thread started running.
    state.handleRunEventForTest(
      SseEvent(
        'run_status',
        '{"thread_id":"bg","run_id":"r1","status":"running","updated_at":"x"}',
      ),
    );
    await tester.pump();
    expect(_statusInThread('Background', 'Working'), findsOneWidget);

    // Waiting on a permission decision swaps the tag.
    state.handleRunEventForTest(
      SseEvent(
        'run_status',
        '{"thread_id":"bg","run_id":"r1","status":"running","attention":"permission","updated_at":"x"}',
      ),
    );
    await tester.pump();
    expect(_statusInThread('Background', 'Approval'), findsOneWidget);

    // Completion lands immediately too, and outlives the run record.
    state.handleRunEventForTest(
      SseEvent(
        'run_status',
        '{"thread_id":"bg","run_id":"r1","status":"completed","updated_at":"x"}',
      ),
    );
    await tester.pump();
    expect(_statusInThread('Background', 'Approval'), findsNothing);
    expect(_statusInThread('Background', 'Done'), findsOneWidget);
  });

  testWidgets('Inactive thread shows failed from run events', (tester) async {
    final state = AppState.test(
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
          id: 'bg',
          title: 'Background',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
      ],
      activeProjectId: 1,
      activeThreadId: 'fg',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 'fg',
          title: 'Foreground',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    state.handleRunEventForTest(
      SseEvent(
        'run_status',
        '{"thread_id":"bg","run_id":"r1","status":"failed","error":"boom","updated_at":"x"}',
      ),
    );
    await tester.pump();
    expect(_statusInThread('Background', 'Failed'), findsOneWidget);
  });

  testWidgets(
    'Thread delete still completes if tile unmounts during animation',
    (tester) async {
      final api = _FakeApiService();
      final state = AppState.test(
        api: api,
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
            id: 'keep',
            title: 'keep thread',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
          Thread(
            id: 'trash',
            title: 'trash thread',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
        ],
        activeProjectId: 1,
        activeThreadId: 'keep',
      );

      api.listThreadsResult = [
        Thread(
          id: 'keep',
          title: 'keep thread',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
      ];

      await tester.pumpWidget(_buildWithState(state));
      await _openDrawer(tester);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();

      final trashTile = find.ancestor(
        of: find.text('trash thread'),
        matching: find.byType(ListTile),
      );
      final more = find.descendant(
        of: trashTile,
        matching: find.byIcon(Icons.more_vert),
      );
      expect(more, findsOneWidget);
      final mouse = await _hoverWidget(tester, trashTile);
      await tester.tap(more);
      await tester.pumpAndSettle();
      await mouse.removePointer();

      await tester.tap(find.text('Delete thread'));
      await tester.pump(const Duration(milliseconds: 50));

      // Filter the list while the delete animation is still running.
      // The 'trash' tile unmounts, but its delete callback must still fire.
      await tester.enterText(find.byKey(const Key('sidebar_search')), 'keep');
      await tester.pumpAndSettle();

      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();

      expect(api.deletedThreadIds, contains('trash'));
      expect(find.text('trash thread'), findsNothing);
      expect(find.text('keep thread'), findsOneWidget);
    },
  );

  testWidgets('Ctrl+H focuses the sidebar search', (tester) async {
    final state = AppState.test(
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
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final searchField = find.byKey(const Key('sidebar_search'));
    final editableFinder = find.descendant(
      of: searchField,
      matching: find.byType(EditableText),
    );

    expect(
      tester.state<EditableTextState>(editableFinder).widget.focusNode.hasFocus,
      isFalse,
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyH);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyH);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    expect(
      tester.state<EditableTextState>(editableFinder).widget.focusNode.hasFocus,
      isTrue,
    );
  });

  testWidgets('Ctrl+K no longer focuses the sidebar search', (tester) async {
    final state = AppState.test(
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
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final searchField = find.byKey(const Key('sidebar_search'));
    final editableFinder = find.descendant(
      of: searchField,
      matching: find.byType(EditableText),
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    expect(
      tester.state<EditableTextState>(editableFinder).widget.focusNode.hasFocus,
      isFalse,
    );
  });

  testWidgets('⌘K focuses the sidebar search on macOS', (tester) async {
    final state = AppState.test(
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
    );

    await tester.pumpWidget(
      _buildWithState(state, platform: TargetPlatform.macOS),
    );
    await _openDrawer(tester);

    final searchField = find.byKey(const Key('sidebar_search'));
    final editableFinder = find.descendant(
      of: searchField,
      matching: find.byType(EditableText),
    );

    expect(
      tester.state<EditableTextState>(editableFinder).widget.focusNode.hasFocus,
      isFalse,
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();

    expect(
      tester.state<EditableTextState>(editableFinder).widget.focusNode.hasFocus,
      isTrue,
    );
  });

  testWidgets('Ctrl+H does not focus the sidebar search on macOS', (
    tester,
  ) async {
    final state = AppState.test(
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
    );

    await tester.pumpWidget(
      _buildWithState(state, platform: TargetPlatform.macOS),
    );
    await _openDrawer(tester);

    final searchField = find.byKey(const Key('sidebar_search'));
    final editableFinder = find.descendant(
      of: searchField,
      matching: find.byType(EditableText),
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyH);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyH);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    expect(
      tester.state<EditableTextState>(editableFinder).widget.focusNode.hasFocus,
      isFalse,
    );
  });

  testWidgets('Ctrl+Shift+H does not focus the sidebar search', (tester) async {
    final state = AppState.test(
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
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final searchField = find.byKey(const Key('sidebar_search'));
    final editableFinder = find.descendant(
      of: searchField,
      matching: find.byType(EditableText),
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyH);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyH);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    expect(
      tester.state<EditableTextState>(editableFinder).widget.focusNode.hasFocus,
      isFalse,
    );
  });

  testWidgets('⌘+Shift+K does not focus the sidebar search on macOS', (
    tester,
  ) async {
    final state = AppState.test(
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
    );

    await tester.pumpWidget(
      _buildWithState(state, platform: TargetPlatform.macOS),
    );
    await _openDrawer(tester);

    final searchField = find.byKey(const Key('sidebar_search'));
    final editableFinder = find.descendant(
      of: searchField,
      matching: find.byType(EditableText),
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();

    expect(
      tester.state<EditableTextState>(editableFinder).widget.focusNode.hasFocus,
      isFalse,
    );
  });

  testWidgets('Projects header is compact and uppercase', (tester) async {
    final state = AppState.test(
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

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.byKey(const Key('sidebar_search')), findsOneWidget);
    expect(find.text('PROJECTS'), findsOneWidget);
    expect(find.byIcon(Icons.add), findsOneWidget);
  });

  testWidgets('Project view lists every loaded thread', (tester) async {
    final state = AppState.test(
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
          title: 't1',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '2026-08-29T10:00:00Z',
        ),
        Thread(
          id: 'b',
          title: 't2',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '2026-08-29T09:00:00Z',
        ),
        Thread(
          id: 'c',
          title: 't3',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '2026-08-29T08:00:00Z',
        ),
        Thread(
          id: 'd',
          title: 't4',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '2026-08-29T07:00:00Z',
        ),
        Thread(
          id: 'e',
          title: 't5',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '2026-08-29T06:00:00Z',
        ),
        Thread(
          id: 'f',
          title: 't6',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '2026-08-29T05:00:00Z',
        ),
      ],
      activeProjectId: 1,
      activeThreadId: 'b',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    for (final title in ['t1', 't2', 't3', 't4', 't5', 't6']) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('Show 1 more'), findsNothing);
  });

  testWidgets('Older threads stay visible in the project view', (tester) async {
    final state = AppState.test(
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
          title: 't1',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '2026-08-29T10:00:00Z',
        ),
        Thread(
          id: 'b',
          title: 't2',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '2026-08-29T09:00:00Z',
        ),
        Thread(
          id: 'c',
          title: 't3',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '2026-08-29T08:00:00Z',
        ),
        Thread(
          id: 'd',
          title: 't4',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '2026-08-29T07:00:00Z',
        ),
        Thread(
          id: 'e',
          title: 't5',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '2026-08-29T06:00:00Z',
        ),
        Thread(
          id: 'f',
          title: 't6',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '2026-08-29T05:00:00Z',
        ),
        Thread(
          id: 'g',
          title: 't7',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '2026-08-29T04:00:00Z',
        ),
      ],
      activeProjectId: 1,
      activeThreadId: 'g',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    for (final title in ['t1', 't2', 't3', 't4', 't5', 't6', 't7']) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('Show 2 more'), findsNothing);
  });

  testWidgets('Five or fewer threads show no Show more button', (tester) async {
    final state = AppState.test(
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
          title: 't1',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '2026-08-29T10:00:00Z',
        ),
        Thread(
          id: 'b',
          title: 't2',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '2026-08-29T09:00:00Z',
        ),
        Thread(
          id: 'c',
          title: 't3',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '2026-08-29T08:00:00Z',
        ),
      ],
      activeProjectId: 1,
      activeThreadId: 'a',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    for (final title in ['t1', 't2', 't3']) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('Show 1 more'), findsNothing);
    expect(find.text('Show more'), findsNothing);
  });

  testWidgets('Search in a project filters its threads', (tester) async {
    final state = AppState.test(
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
          title: 'task one',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '2026-08-29T10:00:00Z',
        ),
        Thread(
          id: 'b',
          title: 'task two',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '2026-08-29T09:00:00Z',
        ),
        Thread(
          id: 'c',
          title: 'task three',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '2026-08-29T08:00:00Z',
        ),
        Thread(
          id: 'd',
          title: 'task four',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '2026-08-29T07:00:00Z',
        ),
        Thread(
          id: 'e',
          title: 'task five',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '2026-08-29T06:00:00Z',
        ),
        Thread(
          id: 'f',
          title: 'task six',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '2026-08-29T05:00:00Z',
        ),
      ],
      activeProjectId: 1,
      activeThreadId: 'a',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.text('task six'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('sidebar_search')), 'six');
    await tester.pumpAndSettle();

    expect(find.text('task six'), findsOneWidget);
    expect(find.text('task one'), findsNothing);
    expect(find.text('Show 1 more'), findsNothing);
  });

  testWidgets('Sidebar shows the app title and version', (tester) async {
    final state = AppState.test(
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

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(
      find.descendant(
        of: find.byType(Sidebar),
        matching: find.text('Devinorium'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byType(Sidebar), matching: find.text('0.21.0')),
      findsOneWidget,
    );
  });

  testWidgets('Sidebar hides the app version when space runs out', (
    tester,
  ) async {
    final state = AppState.test(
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

    await tester.pumpWidget(
      _buildDockedWithState(state, width: 400, platform: TargetPlatform.linux),
    );
    await tester.pumpAndSettle();

    expect(find.text('0.21.0'), findsOneWidget);

    await tester.pumpWidget(
      _buildDockedWithState(state, width: 220, platform: TargetPlatform.linux),
    );
    await tester.pumpAndSettle();

    expect(find.text('Devinorium'), findsOneWidget);
    expect(find.text('0.21.0'), findsNothing);
  });

  group('Sidebar window controls', () {
    testWidgets('shows traffic lights on desktop', (tester) async {
      final state = AppState.test(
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

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.linux, useMaterial3: true),
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const Scaffold(
              drawer: Drawer(child: Sidebar()),
              body: SizedBox.shrink(),
            ),
          ),
        ),
      );
      await _openDrawer(tester);

      expect(find.byKey(const Key('window_close_button')), findsOneWidget);
      expect(find.byKey(const Key('window_minimize_button')), findsOneWidget);
      expect(find.byKey(const Key('window_maximize_button')), findsOneWidget);
    });

    testWidgets('hides traffic lights on mobile', (tester) async {
      final state = AppState.test(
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

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.iOS, useMaterial3: true),
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const Scaffold(
              drawer: Drawer(child: Sidebar()),
              body: SizedBox.shrink(),
            ),
          ),
        ),
      );
      await _openDrawer(tester);

      expect(find.byKey(const Key('window_close_button')), findsNothing);
      expect(find.byKey(const Key('window_minimize_button')), findsNothing);
      expect(find.byKey(const Key('window_maximize_button')), findsNothing);
    });

    testWidgets('settings header still shows traffic lights on desktop', (
      tester,
    ) async {
      final state = AppState.test(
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
      state.setPage(MainPage.settings);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.linux, useMaterial3: true),
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const Scaffold(
              drawer: Drawer(child: Sidebar()),
              body: SizedBox.shrink(),
            ),
          ),
        ),
      );
      await _openDrawer(tester);

      expect(find.byKey(const Key('window_close_button')), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
    });
  });

  testWidgets('Sidebar hides the app title on the settings page', (
    tester,
  ) async {
    final state = AppState.test(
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
    state.setPage(MainPage.settings);

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.text('Devinorium'), findsNothing);
  });

  testWidgets('Expanding another project does not re-expand the active one', (
    tester,
  ) async {
    final api = _FakeApiService();
    api.listThreadsResult = [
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
        projectId: 2,
        model: '',
        permissionMode: 'normal',
        createdAt: '',
        updatedAt: '',
      ),
    ];

    final state = AppState.test(
      api: api,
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
        Project(id: 1, name: 'p1', path: '/x', createdAt: '', updatedAt: ''),
        Project(id: 2, name: 'p2', path: '/y', createdAt: '', updatedAt: ''),
      ],
      threads: [...api.listThreadsResult],
      activeProjectId: 1,
      activeThreadId: 'a',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.text('Active thread'), findsOneWidget);
    expect(find.text('Other thread'), findsNothing);

    await tester.tap(find.byKey(const Key('sidebar_back')));
    await tester.pumpAndSettle();

    expect(find.text('Active thread'), findsNothing);

    // Expand the other project.
    await tester.tap(find.text('p2'));
    await tester.pumpAndSettle();

    expect(find.text('Other thread'), findsOneWidget);
    expect(find.text('Active thread'), findsNothing);
  });

  testWidgets('Collapsed active project stays collapsed after a refresh', (
    tester,
  ) async {
    final api = _FakeApiService();
    api.listThreadsResult = [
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
        projectId: 2,
        model: '',
        permissionMode: 'normal',
        createdAt: '',
        updatedAt: '',
      ),
    ];

    final state = AppState.test(
      api: api,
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
        Project(id: 1, name: 'p1', path: '/x', createdAt: '', updatedAt: ''),
        Project(id: 2, name: 'p2', path: '/y', createdAt: '', updatedAt: ''),
      ],
      threads: [...api.listThreadsResult],
      activeProjectId: 1,
      activeThreadId: 'a',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    await tester.tap(find.byKey(const Key('sidebar_back')));
    await tester.pumpAndSettle();

    expect(find.text('Active thread'), findsNothing);

    await state.refreshRunningThreads();
    await tester.pumpAndSettle();

    expect(find.text('Active thread'), findsNothing);
  });

  testWidgets(
    'Selecting a project with no active thread expands only that one',
    (tester) async {
      final api = _FakeApiService();
      api.listThreadsResult = [
        Thread(
          id: 'b',
          title: 'Other thread',
          projectId: 2,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
      ];

      final state = AppState.test(
        api: api,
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
          Project(id: 1, name: 'p1', path: '/x', createdAt: '', updatedAt: ''),
          Project(id: 2, name: 'p2', path: '/y', createdAt: '', updatedAt: ''),
        ],
        threads: [...api.listThreadsResult],
      );

      await tester.pumpWidget(_buildWithState(state));
      await _openDrawer(tester);

      expect(find.text('Other thread'), findsNothing);

      await tester.tap(find.text('p2'));
      await tester.pumpAndSettle();

      expect(find.text('Other thread'), findsOneWidget);
    },
  );

  testWidgets('Sidebar title no longer shows the server version chip', (
    tester,
  ) async {
    final state = AppState.test(
      user: User(
        id: 1,
        username: 'owner',
        role: 'user',
        totpEnabled: false,
        isOwner: true,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
      serverVersion: '0.31.0',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);
    await tester.pumpAndSettle();

    expect(find.text('0.31.0'), findsNothing);
  });

  testWidgets('Thread tile shows provider icon without provider name', (
    tester,
  ) async {
    final api = _FakeApiService();
    api.listThreadsResult = [
      Thread(
        id: 't1',
        title: 'codex thread',
        projectId: 1,
        providerId: 'codex',
        model: '',
        permissionMode: 'normal',
        createdAt: '',
        updatedAt: '',
      ),
    ];

    final state = AppState.test(
      api: api,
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
        Project(id: 1, name: 'p1', path: '/x', createdAt: '', updatedAt: ''),
      ],
      threads: [...api.listThreadsResult],
      activeProjectId: 1,
      activeThreadId: 't1',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.text('codex thread'), findsOneWidget);
    final tile = find.ancestor(
      of: find.text('codex thread'),
      matching: find.byType(ListTile),
    );
    expect(tile, findsOneWidget);

    final providerIcon = find.descendant(
      of: tile,
      matching: find.byType(ProviderIcon),
    );
    expect(providerIcon, findsOneWidget);
    final icon = tester.widget<ProviderIcon>(providerIcon);
    expect(icon.providerId, 'codex');
    expect(icon.semanticLabel, 'Codex CLI');
    expect(find.text('Codex CLI'), findsNothing);
  });

  testWidgets('Thread tile shows linked merge request chip', (tester) async {
    final api = _FakeApiService();
    api.listThreadsResult = [
      Thread(
        id: 't1',
        title: 'MR thread',
        projectId: 1,
        model: '',
        permissionMode: 'normal',
        createdAt: '',
        updatedAt: '',
        linkedMr: const LinkedMergeRequestRef(
          hostname: 'gitlab.example.com',
          projectPath: 'g/p',
          iid: 42,
          webUrl: 'https://gitlab.example.com/g/p/-/merge_requests/42',
        ),
      ),
    ];

    final state = AppState.test(
      api: api,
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
      threads: [...api.listThreadsResult],
      activeProjectId: 1,
      activeThreadId: 't1',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.text('MR thread'), findsOneWidget);
    expect(find.text('!42'), findsOneWidget);
    expect(find.byIcon(Icons.merge), findsOneWidget);
  });

  testWidgets('Thread tile hides merge request chip when not linked', (
    tester,
  ) async {
    final api = _FakeApiService();
    api.listThreadsResult = [
      Thread(
        id: 't1',
        title: 'plain thread',
        projectId: 1,
        model: '',
        permissionMode: 'normal',
        createdAt: '',
        updatedAt: '',
      ),
    ];

    final state = AppState.test(
      api: api,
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
      threads: [...api.listThreadsResult],
      activeProjectId: 1,
      activeThreadId: 't1',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.text('plain thread'), findsOneWidget);
    expect(find.text('!42'), findsNothing);
    expect(find.byIcon(Icons.merge), findsNothing);
  });

  testWidgets('Thread tile shows worktree name under title', (tester) async {
    final state = AppState.test(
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
          id: 't1',
          title: 'WT thread',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
          worktreePath: '/x/.project-worktrees/project-wt',
          envMode: 'worktree',
        ),
      ],
      activeProjectId: 1,
      activeThreadId: 't1',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.text('WT thread'), findsOneWidget);
    expect(find.text('project-wt'), findsOneWidget);
    expect(find.byIcon(Icons.fork_right), findsOneWidget);
  });

  testWidgets('Thread tile shows unassigned branch fallback', (tester) async {
    final state = AppState.test(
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
          id: 't1',
          title: 'Local thread',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
      ],
      activeProjectId: 1,
      activeThreadId: 't1',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.text('Local thread'), findsOneWidget);
    expect(find.text('Unassigned'), findsOneWidget);
    expect(find.byIcon(Icons.fork_right), findsOneWidget);
  });

  testWidgets('Thread tile shows branch fallback for worktree mode', (
    tester,
  ) async {
    final state = AppState.test(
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
          id: 't1',
          title: 'WT thread',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
          branch: 'feature/x',
          envMode: 'worktree',
        ),
      ],
      activeProjectId: 1,
      activeThreadId: 't1',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.text('WT thread'), findsOneWidget);
    expect(find.text('feature/x'), findsOneWidget);
    expect(find.byIcon(Icons.fork_right), findsOneWidget);
  });

  testWidgets('Thread tile uses full worktree path as tooltip', (tester) async {
    final state = AppState.test(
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
          id: 't1',
          title: 'WT thread',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
          worktreePath: '/x/.project-worktrees/project-wt',
          envMode: 'worktree',
        ),
      ],
      activeProjectId: 1,
      activeThreadId: 't1',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final tooltipFinder = find.ancestor(
      of: find.text('project-wt'),
      matching: find.byType(Tooltip),
    );
    final tooltip = tester.widget<Tooltip>(tooltipFinder);
    expect(tooltip.message, '/x/.project-worktrees/project-wt');
  });

  testWidgets(
    'Thread tile tooltip falls back to branch when no worktree path',
    (tester) async {
      final state = AppState.test(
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
            id: 't1',
            title: 'WT thread',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
            branch: 'feature/x',
            envMode: 'worktree',
          ),
        ],
        activeProjectId: 1,
        activeThreadId: 't1',
      );

      await tester.pumpWidget(_buildWithState(state));
      await _openDrawer(tester);

      final tooltipFinder = find.ancestor(
        of: find.text('feature/x'),
        matching: find.byType(Tooltip),
      );
      final tooltip = tester.widget<Tooltip>(tooltipFinder);
      expect(tooltip.message, 'feature/x');
    },
  );

  testWidgets('Provider icon sits to the left of the thread title', (
    tester,
  ) async {
    final api = _FakeApiService();
    api.listThreadsResult = [
      Thread(
        id: 't1',
        title: 'provider left thread',
        projectId: 1,
        providerId: 'opencode',
        model: '',
        permissionMode: 'normal',
        createdAt: '',
        updatedAt: '',
      ),
    ];

    final state = AppState.test(
      api: api,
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
        Project(id: 1, name: 'p1', path: '/x', createdAt: '', updatedAt: ''),
      ],
      threads: [...api.listThreadsResult],
      activeProjectId: 1,
      activeThreadId: 't1',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final title = find.text('provider left thread');
    final tile = find.ancestor(of: title, matching: find.byType(ListTile));
    final icon = find.descendant(of: tile, matching: find.byType(ProviderIcon));
    expect(title, findsOneWidget);
    expect(icon, findsOneWidget);

    final titleRect = tester.getRect(title);
    final iconRect = tester.getRect(icon);
    expect(iconRect.right, lessThan(titleRect.left));
  });

  testWidgets('Provider icon stays left of the title with a status tag', (
    tester,
  ) async {
    final api = _FakeApiService();
    final thread = Thread(
      id: 't1',
      title: 'provider left with status',
      projectId: 1,
      providerId: 'opencode',
      model: '',
      permissionMode: 'normal',
      createdAt: '',
      updatedAt: '',
    );
    api.listThreadsResult = [thread];

    final state = AppState.test(
      api: api,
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
        Project(id: 1, name: 'p1', path: '/x', createdAt: '', updatedAt: ''),
      ],
      threads: [...api.listThreadsResult],
      activeProjectId: 1,
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(thread: thread),
      sending: true,
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final title = find.text('provider left with status');
    final tile = find.ancestor(of: title, matching: find.byType(ListTile));
    final icon = find.descendant(of: tile, matching: find.byType(ProviderIcon));
    expect(title, findsOneWidget);
    expect(icon, findsOneWidget);

    final titleRect = tester.getRect(title);
    final iconRect = tester.getRect(icon);
    expect(iconRect.right, lessThan(titleRect.left));
  });

  testWidgets('Delegated threads show an orchestration indicator', (
    tester,
  ) async {
    final api = _FakeApiService();
    api.listThreadsResult = [
      Thread(
        id: 'child',
        title: 'delegated investigation',
        projectId: 1,
        model: '',
        permissionMode: 'normal',
        createdAt: '',
        updatedAt: '',
        orchestration: const ThreadOrchestration(
          parentThreadId: 'parent',
          relationshipType: 'delegation',
          status: 'running',
          resultDeliveryState: 'pending',
        ),
      ),
    ];

    final state = AppState.test(
      api: api,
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
        Project(id: 1, name: 'p1', path: '/x', createdAt: '', updatedAt: ''),
      ],
      threads: [...api.listThreadsResult],
      activeProjectId: 1,
      activeThreadId: 'child',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final title = find.text('delegated investigation');
    final tile = find.ancestor(of: title, matching: find.byType(ListTile));
    expect(
      find.descendant(
        of: tile,
        matching: find.byIcon(Icons.account_tree_outlined),
      ),
      findsOneWidget,
    );
  });
}
