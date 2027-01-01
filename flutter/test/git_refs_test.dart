import 'dart:typed_data';

import 'package:devinorium_frontend/api/api_client.dart';
import 'package:devinorium_frontend/api/api_service.dart';
import 'package:devinorium_frontend/models/models.dart';
import 'package:devinorium_frontend/state/app_state.dart';
import 'package:devinorium_frontend/views/sidebar.dart';
import 'package:devinorium_frontend/views/thread_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _ThrowingClient implements BaseApiClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _GitRefsApi extends ApiService {
  _GitRefsApi() : super(client: _ThrowingClient());

  String? sentPrompt;
  List<GitReference> sentGitReferences = const [];

  final remote = const GitRemoteInfo(
    provider: 'gitlab',
    hostname: 'gitlab.example.com',
    projectPath: 'group/project',
    webUrl: 'https://gitlab.example.com/group/project',
  );

  final mergeRequest = const MergeRequestLink(
    provider: 'gitlab',
    iid: 12,
    title: 'Add feature',
    state: 'opened',
    sourceBranch: 'feature/12',
    targetBranch: 'main',
    webUrl: 'https://gitlab.example.com/group/project/-/merge_requests/12',
  );

  final issue = const GitIssueSummary(
    iid: 5,
    title: 'Something broke',
    state: 'opened',
    webUrl: 'https://gitlab.example.com/group/project/-/issues/5',
    labels: ['bug'],
  );

  @override
  Future<void> updateThreadSettings(
    String id, {
    String? provider,
    String? model,
    String? permissionMode,
    String? reasoningEffort,
    String? permissions,
    String? envMode,
    String? isolation,
  }) => Future.value();

  @override
  Future<Map<String, dynamic>> getThreadRun(String id) =>
      Future.value({'status': 'idle', 'parts': []});

  @override
  Future<GitChanges> gitChanges(
    int projectId, {
    bool force = false,
    String? threadId,
  }) => Future.value(GitChanges(branch: 'main'));

  @override
  Future<GitRepoInfo> gitRepoStatus(
    int projectId, {
    bool force = false,
    String? threadId,
  }) => Future.value(
    GitRepoInfo(isRepo: true, branch: 'main', worktreePath: '/x'),
  );

  @override
  Future<GitRemoteInfo?> gitRemote(int projectId, {String? threadId}) =>
      Future.value(remote);

  @override
  Future<List<MergeRequestLink>> gitMergeRequests(
    int projectId, {
    String? threadId,
  }) => Future.value([mergeRequest]);

  @override
  Future<List<GitIssueSummary>> gitIssues(int projectId, {String? threadId}) =>
      Future.value([issue]);

  @override
  Stream<SseEvent> sendMessageStream({
    required String threadId,
    required String prompt,
    String? mode,
    String? clientMessageId,
    List<({String filename, String mime, Uint8List bytes})> attachments =
        const [],
    List<PathRef> contextPaths = const [],
    List<String> referencedThreadIds = const [],
    List<GitReference> gitReferences = const [],
    List<int> machineIds = const [],
  }) {
    sentPrompt = prompt;
    sentGitReferences = gitReferences;
    return Stream.fromIterable([
      SseEvent(
        'user_message',
        '{"id": 2, "role": "user", "content": "hello"}',
        id: '1',
      ),
      SseEvent(
        'done',
        '{"id": 3, "role": "assistant", "content": "ok"}',
        id: '2',
      ),
    ]);
  }
}

Thread _thread() => Thread(
  id: 't1',
  title: 'Current',
  projectId: 1,
  model: 'm1',
  permissionMode: 'normal',
  createdAt: '',
  updatedAt: '',
);

GitReference _reference({String kind = 'issue', int iid = 5}) => GitReference(
  kind: kind,
  provider: 'gitlab',
  hostname: 'gitlab.example.com',
  projectPath: 'group/project',
  iid: iid,
  title: kind == 'issue' ? 'Something broke' : 'Add feature',
  webUrl: kind == 'issue'
      ? 'https://gitlab.example.com/group/project/-/issues/$iid'
      : 'https://gitlab.example.com/group/project/-/merge_requests/$iid',
  state: 'opened',
  sourceBranch: kind == 'issue' ? '' : 'feature/$iid',
  targetBranch: kind == 'issue' ? '' : 'main',
  labels: kind == 'issue' ? const ['bug'] : const [],
);

AppState _testState({_GitRefsApi? api}) => AppState.test(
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
  activeThreadId: 't1',
  activeThreadDetail: ThreadDetail(thread: _thread(), messages: const []),
);

Widget _threadApp(AppState state) => MaterialApp(
  home: ChangeNotifierProvider<AppState>.value(
    value: state,
    child: const Scaffold(body: ThreadPage()),
  ),
);

Future<void> _pumpGitLoad(WidgetTester tester, AppState state) async {
  await tester.pump();
  for (
    var i = 0;
    i < 30 &&
        (state.gitPanelLoading ||
            state.gitRemoteLoading ||
            state.gitMrsLoading ||
            state.gitIssuesLoading);
    i++
  ) {
    await tester.pump();
  }
  await tester.pump();
}

void main() {
  test('git references use host markers and dedupe keys', () {
    final api = _GitRefsApi();
    final mr = GitReference.fromMergeRequest(api.mergeRequest, api.remote);
    final issue = GitReference.fromIssue(api.issue, api.remote);

    expect(mr.marker, '!');
    expect(mr.displayLabel, '!12 Add feature');
    expect(mr.key, contains('merge_request'));
    expect(issue.marker, '#');
    expect(issue.displayLabel, '#5 Something broke');
    expect(issue.key, isNot(mr.key));

    final githubMr = GitReference.fromMergeRequest(
      const MergeRequestLink(
        provider: 'github',
        iid: 3,
        title: 'Fix bug',
        state: 'open',
        sourceBranch: 'fix',
        targetBranch: 'main',
        webUrl: 'https://github.com/owner/repo/pull/3',
      ),
      const GitRemoteInfo(
        provider: 'github',
        hostname: 'github.com',
        projectPath: 'owner/repo',
        webUrl: 'https://github.com/owner/repo',
      ),
    );
    expect(githubMr.marker, '#');
    expect(githubMr.displayLabel, '#3 Fix bug');

    final json = issue.toJson();
    expect(json['kind'], 'issue');
    expect(json['project_path'], 'group/project');
    expect(json['labels'], ['bug']);
  });

  test('git references are capped at the composer limit', () {
    final state = _testState();
    addTearDown(state.dispose);

    for (var i = 1; i <= 9; i++) {
      state.addGitReference(_reference(iid: i));
    }

    expect(state.gitReferences, hasLength(8));
    expect(state.gitReferences.last.iid, 8);
  });

  test('attachment json parses git reference metadata', () {
    final attachment = Attachment.fromJson({
      'filename': 'Something broke',
      'size': 0,
      'mime': 'application/x-devinorium-git-ref',
      'kind': 'git',
      'git_kind': 'issue',
      'provider': 'gitlab',
      'iid': 5,
      'web_url': 'https://gitlab.example.com/group/project/-/issues/5',
    });

    expect(attachment.isGitRef, isTrue);
    expect(attachment.gitRefKind, 'issue');
    expect(attachment.gitRefProvider, 'gitlab');
    expect(attachment.gitRefIid, 5);
    expect(
      attachment.gitRefUrl,
      'https://gitlab.example.com/group/project/-/issues/5',
    );
  });

  testWidgets('git references render as chips and dedupe', (tester) async {
    final state = _testState();
    addTearDown(state.dispose);

    await tester.pumpWidget(_threadApp(state));
    await tester.pumpAndSettle();

    state.addGitReference(_reference());
    state.addGitReference(_reference(kind: 'merge_request', iid: 12));
    state.addGitReference(_reference());
    await tester.pump();

    expect(state.gitReferences, hasLength(2));
    expect(find.text('#5 Something broke'), findsOneWidget);
    expect(find.text('!12 Add feature'), findsOneWidget);
    expect(find.byIcon(Icons.adjust), findsOneWidget);
    expect(find.byIcon(Icons.merge_type), findsOneWidget);
  });

  testWidgets('removing a git reference drops the chip', (tester) async {
    final state = _testState();
    addTearDown(state.dispose);
    state.addGitReference(_reference());
    state.addGitReference(_reference(kind: 'merge_request', iid: 12));

    await tester.pumpWidget(_threadApp(state));
    await tester.pumpAndSettle();

    state.removeGitReference(0);
    await tester.pump();

    expect(state.gitReferences.single.kind, 'merge_request');
    expect(find.text('#5 Something broke'), findsNothing);
    expect(find.text('!12 Add feature'), findsOneWidget);
  });

  testWidgets('send forwards git references and clears them', (tester) async {
    final api = _GitRefsApi();
    final state = _testState(api: api);
    addTearDown(state.dispose);
    state.addGitReference(_reference());
    state.addGitReference(_reference(kind: 'merge_request', iid: 12));
    state.setComposerText('check these');

    await tester.pumpWidget(_threadApp(state));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithIcon(IconButton, Icons.send));
    await tester.pumpAndSettle();

    expect(api.sentPrompt, 'check these');
    expect(api.sentGitReferences.map((r) => r.iid), [5, 12]);
    expect(api.sentGitReferences.first.projectPath, 'group/project');
    expect(state.gitReferences, isEmpty);
  });

  testWidgets('send works with only a git reference', (tester) async {
    final api = _GitRefsApi();
    final state = _testState(api: api);
    addTearDown(state.dispose);
    state.addGitReference(_reference());

    await tester.pumpWidget(_threadApp(state));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithIcon(IconButton, Icons.send));
    await tester.pumpAndSettle();

    expect(api.sentGitReferences.single.iid, 5);
    expect(api.sentPrompt, '');
  });

  testWidgets('sent message renders git refs as marked chips', (tester) async {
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
      activeProjectId: 1,
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: _thread(),
        messages: [
          Message(
            id: 1,
            role: 'user',
            content: 'see this issue',
            attachments: [
              Attachment(
                filename: 'Something broke',
                size: 0,
                mime: 'application/x-devinorium-git-ref',
                isGitRef: true,
                gitRefKind: 'issue',
                gitRefProvider: 'gitlab',
                gitRefIid: 5,
                gitRefUrl:
                    'https://gitlab.example.com/group/project/-/issues/5',
              ),
            ],
          ),
        ],
        totalMessages: 1,
      ),
    );
    addTearDown(state.dispose);

    await tester.pumpWidget(_threadApp(state));
    await tester.pumpAndSettle();

    expect(find.text('#5 Something broke'), findsOneWidget);
    expect(find.byIcon(Icons.adjust), findsOneWidget);
  });

  testWidgets('dragging a review row into the composer adds a reference', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final api = _GitRefsApi();
    final state = _testState(api: api);
    addTearDown(state.dispose);
    await state.openReviewPanel();

    await tester.pumpWidget(
      MaterialApp(
        home: ChangeNotifierProvider<AppState>.value(
          value: state,
          child: const Scaffold(
            body: Row(
              children: [
                SizedBox(width: 320, child: Sidebar()),
                Expanded(child: ThreadPage()),
              ],
            ),
          ),
        ),
      ),
    );
    await _pumpGitLoad(tester, state);

    final row = find.text('Add feature');
    final target = find.byKey(const Key('composer_input'));
    expect(row, findsOneWidget);
    expect(target, findsOneWidget);

    final gesture = await tester.startGesture(tester.getCenter(row));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(target));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(state.gitReferences.single.kind, 'merge_request');
    expect(state.gitReferences.single.iid, 12);
    expect(state.gitReferences.single.hostname, 'gitlab.example.com');
    expect(find.text('!12 Add feature'), findsOneWidget);
  });

  testWidgets('dragging an issue row into the composer adds a reference', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final api = _GitRefsApi();
    final state = _testState(api: api);
    addTearDown(state.dispose);
    await state.openReviewPanel();

    await tester.pumpWidget(
      MaterialApp(
        home: ChangeNotifierProvider<AppState>.value(
          value: state,
          child: const Scaffold(
            body: Row(
              children: [
                SizedBox(width: 320, child: Sidebar()),
                Expanded(child: ThreadPage()),
              ],
            ),
          ),
        ),
      ),
    );
    await _pumpGitLoad(tester, state);
    await tester.tap(find.text('ISSUES (1)'));
    await tester.pumpAndSettle();

    final row = find.text('Something broke');
    final target = find.byKey(const Key('composer_input'));
    expect(row, findsOneWidget);
    expect(target, findsOneWidget);

    final gesture = await tester.startGesture(tester.getCenter(row));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(target));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(state.gitReferences.single.kind, 'issue');
    expect(state.gitReferences.single.iid, 5);
    expect(state.gitReferences.single.labels, ['bug']);
    expect(find.text('#5 Something broke'), findsOneWidget);
  });
}
