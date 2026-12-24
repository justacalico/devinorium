import 'package:devinorium_frontend/api/api_client.dart';
import 'package:devinorium_frontend/api/api_service.dart';
import 'package:devinorium_frontend/models/models.dart';
import 'package:devinorium_frontend/state/app_state.dart';
import 'package:devinorium_frontend/views/thread_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ThrowingClient implements BaseApiClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _PlanApi extends ApiService {
  _PlanApi() : super(client: _ThrowingClient());

  ThreadDetail _detail(String id) => ThreadDetail(
    thread: Thread(
      id: id,
      title: 'Thread $id',
      projectId: 1,
      model: 'm1',
      permissionMode: 'normal',
      createdAt: '',
      updatedAt: '',
    ),
    plan: Plan(
      explanation: 'Plan $id',
      steps: [PlanStep(step: 'Step $id')],
    ),
  );

  @override
  Future<ThreadDetail> getThread(
    String id, {
    bool includeMessages = false,
    int? turnLimit,
  }) => Future.value(_detail(id));

  @override
  Future<Map<String, dynamic>> getThreadProject(String id) =>
      Future.value({'project_id': 1});

  @override
  Future<Map<String, dynamic>> getThreadRun(String id) =>
      Future.value({'status': 'idle'});

  @override
  Future<MessagePage> getThreadMessages(
    String id, {
    int? beforeId,
    int? afterId,
    int? turnLimit,
    String? beforeCursor,
    int limit = 50,
  }) => Future.value(const MessagePage());
}

void main() {
  testWidgets('plan controls only affect their own thread', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final api = _PlanApi();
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
      activeThreadId: 'a',
      activeThreadDetail: api._detail('a'),
    );
    addTearDown(state.dispose);
    await tester.runAsync(() => state.ensureThreadStoreLoaded('b'));

    await tester.pumpWidget(
      MaterialApp(
        home: ChangeNotifierProvider<AppState>.value(
          value: state,
          child: const Scaffold(
            body: Row(
              children: [
                Expanded(
                  key: Key('pane-a'),
                  child: ThreadPage(threadId: 'a'),
                ),
                Expanded(
                  key: Key('pane-b'),
                  child: ThreadPage(threadId: 'b'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final paneA = find.byKey(const Key('pane-a'));
    final paneB = find.byKey(const Key('pane-b'));
    expect(
      find.descendant(of: paneA, matching: find.text('Plan a')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: paneB, matching: find.text('Plan b')),
      findsOneWidget,
    );

    final appBarA = find.descendant(of: paneA, matching: find.byType(AppBar));
    await tester.tap(
      find.descendant(of: appBarA, matching: find.byTooltip('Hide plan')),
    );
    await tester.pumpAndSettle();

    expect(
      find.descendant(of: paneA, matching: find.text('Plan a')),
      findsNothing,
    );
    expect(
      find.descendant(of: paneB, matching: find.text('Plan b')),
      findsOneWidget,
    );
    expect(state.planOverlayDismissedFor('a'), isTrue);
    expect(state.planOverlayDismissedFor('b'), isFalse);

    await tester.tap(
      find.descendant(of: appBarA, matching: find.byTooltip('Show plan')),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(of: paneB, matching: find.byIcon(Icons.expand_more)),
    );
    await tester.pumpAndSettle();

    expect(
      find.descendant(of: paneA, matching: find.text('Step a')),
      findsNothing,
    );
    expect(
      find.descendant(of: paneB, matching: find.text('Step b')),
      findsOneWidget,
    );
    expect(state.planOverlayExpandedFor('a'), isFalse);
    expect(state.planOverlayExpandedFor('b'), isTrue);
  });
}
