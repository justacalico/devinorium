import 'dart:convert';

import 'package:devinorium_frontend/api/api_client.dart';
import 'package:devinorium_frontend/api/api_service.dart';
import 'package:devinorium_frontend/models/models.dart';
import 'package:devinorium_frontend/state/app_state.dart';
import 'package:devinorium_frontend/views/sidebar.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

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
  _FakeApiService() : super(client: _ThrowingClient());

  final threadDetails = <String, Thread>{};

  @override
  Future<bool> checkHealth() => Future.value(true);

  @override
  Future<List<String>> getThreadRuns() => Future.value([]);

  @override
  Future<Map<String, dynamic>> getThreadRun(String id) =>
      Future.value({'status': 'idle'});

  @override
  Future<ThreadDetail> getThread(
    String id, {
    bool includeMessages = false,
    int? turnLimit,
  }) {
    final thread = threadDetails[id]!.copyWith(unread: false);
    threadDetails[id] = thread;
    return Future.value(ThreadDetail(thread: thread));
  }

  @override
  Future<Map<String, dynamic>> getThreadProject(String id) =>
      Future.value({'project_id': threadDetails[id]!.projectId});

  @override
  Future<List<Thread>> listThreadsForProject(
    int id, {
    int? limit,
    int? offset,
  }) => Future.value([
    for (final thread in threadDetails.values)
      if (thread.projectId == id) thread,
  ]);

  @override
  Future<List<ThreadGroup>> listThreadGroups({int? limit, int? offset}) =>
      Future.value([]);
}

User _user() => User(
  id: 1,
  username: 'owner',
  role: 'user',
  totpEnabled: false,
  isOwner: true,
  providerId: 'devin-cli',
  providerCommand: 'devin',
);

Project _project(int id) =>
    Project(id: id, name: 'p$id', path: '/x$id', createdAt: '', updatedAt: '');

Thread _thread(
  String id,
  int projectId, {
  String? lastMessageRole,
  bool unread = true,
  String? branch,
  String envMode = 'local',
}) => Thread(
  id: id,
  title: 'Thread $id',
  projectId: projectId,
  model: '',
  permissionMode: 'normal',
  createdAt: '',
  updatedAt: '',
  lastMessageRole: lastMessageRole,
  unread: unread,
  branch: branch,
  envMode: envMode,
);

AppState _state() => AppState.test(
  api: _FakeApiService(),
  user: _user(),
  projects: [_project(1), _project(2)],
  threads: [
    _thread('run', 1),
    _thread('done', 1, lastMessageRole: 'assistant'),
    _thread('fail', 1),
    _thread('other', 2, lastMessageRole: 'assistant'),
  ],
  activeProjectId: 1,
);

SseEvent _runStatus(String tid, String status) => SseEvent(
  'run_status',
  jsonEncode({
    'thread_id': tid,
    'run_id': 'r-$tid',
    'status': status,
    'updated_at': 'now',
  }),
);

Widget _buildWithState(AppState state) =>
    ChangeNotifierProvider<AppState>.value(
      value: state,
      child: const MaterialApp(
        home: Scaffold(
          drawer: Drawer(child: Sidebar()),
          body: SizedBox.shrink(),
        ),
      ),
    );

Future<void> _openDrawer(WidgetTester tester) async {
  final scaffold = tester.state<ScaffoldState>(find.byType(Scaffold));
  scaffold.openDrawer();
  await tester.pumpAndSettle();
}

Future<void> _selectFilter(WidgetTester tester, String key) async {
  final dropdown = find.byKey(const Key('status_filter'));
  await tester.ensureVisible(dropdown);
  await tester.pumpAndSettle();
  await tester.tap(dropdown);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key('status_filter_$key')));
  await tester.pumpAndSettle();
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

  testWidgets('Status filter defaults to all statuses', (tester) async {
    final state = _state();
    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    expect(find.byKey(const Key('status_filter')), findsOneWidget);
    expect(find.byKey(const Key('status_filter_running')), findsNothing);
    expect(find.text('All'), findsOneWidget);

    await tester.tap(find.byKey(const Key('status_filter')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('status_filter_all')), findsOneWidget);
    expect(find.byKey(const Key('status_filter_running')), findsOneWidget);
    expect(find.byKey(const Key('status_filter_done')), findsOneWidget);
    expect(find.byKey(const Key('status_filter_failed')), findsOneWidget);

    await tester.tap(find.byKey(const Key('status_filter_all')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('p1'));
    await tester.pumpAndSettle();

    expect(find.text('Thread run'), findsOneWidget);
    expect(find.text('Thread done'), findsOneWidget);
    expect(find.text('Thread fail'), findsOneWidget);
  });

  testWidgets('Threads are grouped into smart sections', (tester) async {
    final state = AppState.test(
      api: _FakeApiService(),
      user: _user(),
      projects: [_project(1)],
      threads: [
        _thread('active', 1),
        _thread('run', 1),
        _thread('done', 1, lastMessageRole: 'assistant'),
        _thread('old', 1, unread: false),
      ],
      activeProjectId: 1,
      activeThreadId: 'active',
    );
    state.handleRunEventForTest(_runStatus('run', 'running'));

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    final review = find.byKey(const Key('thread_section_needsReview'));
    final recent = find.byKey(const Key('thread_section_recent'));
    expect(find.byKey(const Key('thread_section_now')), findsNothing);
    expect(review, findsOneWidget);
    expect(recent, findsOneWidget);
    expect(
      find.descendant(of: review, matching: find.text('1')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: recent, matching: find.text('3')),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(review).dy,
      lessThan(tester.getTopLeft(recent).dy),
    );
  });

  testWidgets('Opening a review thread keeps its section until leaving', (
    tester,
  ) async {
    final api = _FakeApiService();
    final done = _thread('done', 1, lastMessageRole: 'assistant');
    final other = _thread('other', 1, unread: false);
    api.threadDetails.addAll({'done': done, 'other': other});
    final state = AppState.test(
      api: api,
      user: _user(),
      projects: [_project(1)],
      threads: [done, other],
      activeProjectId: 1,
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);
    await tester.tap(find.text('p1'));
    await tester.pumpAndSettle();

    final reviewSection = find.byKey(const Key('thread_section_needsReview'));
    expect(reviewSection, findsOneWidget);

    await tester.tap(find.text('Thread done'));
    await tester.pumpAndSettle();

    expect(reviewSection, findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Thread done')).dy,
      lessThan(
        tester.getTopLeft(find.byKey(const Key('thread_section_recent'))).dy,
      ),
    );

    await tester.tap(find.text('Thread other'));
    await tester.pumpAndSettle();

    expect(reviewSection, findsNothing);
    expect(find.text('Thread done'), findsOneWidget);
  });

  testWidgets('Running threads stay in the recent section', (tester) async {
    final state = AppState.test(
      api: _FakeApiService(),
      user: _user(),
      projects: [_project(1)],
      threads: [_thread('run', 1, unread: false)],
      activeProjectId: 1,
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);
    await tester.tap(find.text('p1'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('thread_section_now')), findsNothing);
    expect(find.byKey(const Key('thread_section_recent')), findsOneWidget);

    state.handleRunEventForTest(_runStatus('run', 'running'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('thread_section_now')), findsNothing);
    expect(find.byKey(const Key('thread_section_recent')), findsOneWidget);
    expect(find.text('Thread run'), findsOneWidget);
  });

  testWidgets('Thread actions stay quiet until hover or selection', (
    tester,
  ) async {
    final state = AppState.test(
      api: _FakeApiService(),
      user: _user(),
      projects: [_project(1)],
      threads: [_thread('active', 1), _thread('quiet', 1)],
      activeProjectId: 1,
      activeThreadId: 'active',
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);

    AnimatedOpacity opacityFor(String title) {
      final tile = find.ancestor(
        of: find.text('Thread $title'),
        matching: find.byType(ListTile),
      );
      return tester.widget<AnimatedOpacity>(
        find.descendant(of: tile, matching: find.byType(AnimatedOpacity)),
      );
    }

    expect(opacityFor('active').opacity, 1);
    expect(opacityFor('quiet').opacity, 0);

    final quietTile = find.ancestor(
      of: find.text('Thread quiet'),
      matching: find.byType(ListTile),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(quietTile));
    await tester.pump();

    expect(opacityFor('quiet').opacity, 1);

    await mouse.moveTo(Offset.zero);
    await tester.pump();

    expect(opacityFor('quiet').opacity, 0);
  });

  testWidgets('Thread rows keep branch metadata on the second line', (
    tester,
  ) async {
    final state = AppState.test(
      api: _FakeApiService(),
      user: _user(),
      projects: [_project(1)],
      threads: [
        _thread(
          'branch',
          1,
          unread: false,
          branch: 'feature/smart-sections',
          envMode: 'worktree',
        ),
      ],
      activeProjectId: 1,
    );

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);
    await tester.tap(find.text('p1'));
    await tester.pumpAndSettle();

    expect(find.text('feature/smart-sections'), findsOneWidget);
  });

  testWidgets('Working filter keeps only live runs', (tester) async {
    final state = _state();
    state.handleRunEventForTest(_runStatus('run', 'running'));
    state.handleRunEventForTest(_runStatus('fail', 'failed'));

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);
    await _selectFilter(tester, 'running');

    expect(find.text('p1'), findsOneWidget);
    expect(find.text('p2'), findsNothing);
    expect(find.text('Thread run'), findsNothing);

    await tester.tap(find.text('p1'));
    await tester.pumpAndSettle();

    expect(find.text('Thread run'), findsOneWidget);
    expect(find.text('Thread done'), findsNothing);
    expect(find.text('Thread fail'), findsNothing);
  });

  testWidgets('Done filter keeps completed threads across projects', (
    tester,
  ) async {
    final state = _state();
    state.handleRunEventForTest(_runStatus('run', 'running'));
    state.handleRunEventForTest(_runStatus('fail', 'failed'));

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);
    await _selectFilter(tester, 'done');

    expect(find.text('p1'), findsOneWidget);
    expect(find.text('p2'), findsOneWidget);
    expect(find.text('Thread done'), findsNothing);
    expect(find.text('Thread other'), findsNothing);

    await tester.tap(find.text('p1'));
    await tester.pumpAndSettle();

    expect(find.text('Thread done'), findsOneWidget);
    expect(find.text('Thread other'), findsNothing);
    expect(find.text('Thread run'), findsNothing);
    expect(find.text('Thread fail'), findsNothing);

    await tester.tap(find.byKey(const Key('sidebar_back')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('p2'));
    await tester.pumpAndSettle();

    expect(find.text('Thread other'), findsOneWidget);
    expect(find.text('Thread done'), findsNothing);
  });

  testWidgets('Failed filter keeps only failed threads', (tester) async {
    final state = _state();
    state.handleRunEventForTest(_runStatus('run', 'running'));
    state.handleRunEventForTest(_runStatus('fail', 'failed'));

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);
    await _selectFilter(tester, 'failed');

    expect(find.text('p2'), findsNothing);
    expect(find.text('Thread fail'), findsNothing);

    await tester.tap(find.text('p1'));
    await tester.pumpAndSettle();

    expect(find.text('Thread fail'), findsOneWidget);
    expect(find.text('Thread run'), findsNothing);
    expect(find.text('Thread done'), findsNothing);
    expect(find.text('Thread other'), findsNothing);
  });

  testWidgets('Filtered list follows run status changes', (tester) async {
    final state = _state();
    state.handleRunEventForTest(_runStatus('run', 'running'));

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);
    await _selectFilter(tester, 'running');
    await tester.tap(find.text('p1'));
    await tester.pumpAndSettle();

    expect(find.text('Thread run'), findsOneWidget);

    // The run finishing drops the thread out of the live filter.
    state.handleRunEventForTest(_runStatus('run', 'completed'));
    await tester.pumpAndSettle();

    expect(find.text('Thread run'), findsNothing);
    expect(find.text('No threads found.'), findsOneWidget);
  });

  testWidgets('Returning to all statuses shows every thread again', (
    tester,
  ) async {
    final state = _state();
    state.handleRunEventForTest(_runStatus('run', 'running'));

    await tester.pumpWidget(_buildWithState(state));
    await _openDrawer(tester);
    await _selectFilter(tester, 'running');
    expect(find.text('Thread done'), findsNothing);

    await _selectFilter(tester, 'all');
    await tester.tap(find.text('p1'));
    await tester.pumpAndSettle();

    expect(find.text('Thread run'), findsOneWidget);
    expect(find.text('Thread done'), findsOneWidget);
    expect(find.text('Thread fail'), findsOneWidget);
  });
}
