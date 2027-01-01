import 'dart:async';

import 'package:devinorium_frontend/api/api_client.dart';
import 'package:devinorium_frontend/api/api_service.dart';
import 'package:devinorium_frontend/models/composer_mode.dart';
import 'package:devinorium_frontend/models/models.dart';
import 'package:devinorium_frontend/state/app_state.dart';
import 'package:devinorium_frontend/views/elapsed_time_indicator.dart';
import 'package:devinorium_frontend/views/thread_page.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_linkify/flutter_linkify.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ThrowingClient extends BaseApiClient {
  @override
  Future<bool> get isConfigured => Future.value(false);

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

  @override
  Future<void> setServerUrl(String serverUrl) => Future.value();

  @override
  Future<void> setToken(String token) => Future.value();

  @override
  Future<void> setUsername(String username) => Future.value();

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
}

class _FakeApiService extends ApiService {
  _FakeApiService() : super(client: _ThrowingClient());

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
  Future<ThreadDetail> getThread(
    String id, {
    bool includeMessages = false,
    int? turnLimit,
  }) => Future.value(
    ThreadDetail(
      thread: Thread(
        id: id,
        title: 'Test',
        projectId: 1,
        model: 'm1',
        permissionMode: 'normal',
        createdAt: '',
        updatedAt: '',
      ),
      messages: [],
    ),
  );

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
  }) => Stream.fromFuture(Future.value(SseEvent('done', '')));

  @override
  Future<void> stopThread(String id) => Future.value();
}

class _CatalogApi extends _FakeApiService {
  _CatalogApi(this.catalogs);

  final Map<String, List<ModelInfo>> catalogs;
  final requestedProviders = <String?>[];
  final favoriteModelSaves = <List<String>>[];

  @override
  Future<List<ModelInfo>> listModels({String? provider, String? nodeId}) {
    requestedProviders.add(provider);
    return Future.value(catalogs[provider] ?? const []);
  }

  @override
  Future<User> updateMe({
    String? providerId,
    String? providerCommand,
    Map<String, String>? providerCommands,
    String? defaultThreadEnvMode,
    List<String>? favoriteModels,
    bool? isolatedWorkspacesEnabled,
    String? defaultThreadIsolation,
  }) {
    if (favoriteModels != null) favoriteModelSaves.add(List.of(favoriteModels));
    return Future.value(
      User(
        id: 1,
        username: 'owner',
        role: 'user',
        totpEnabled: false,
        isOwner: true,
        providerId: providerId ?? 'devin-cli',
        providerCommand: providerCommand ?? 'devin',
        defaultThreadEnvMode: defaultThreadEnvMode ?? 'worktree',
        providerCommands: providerCommands ?? const {},
        favoriteModels: favoriteModels ?? const [],
      ),
    );
  }
}

/// _FakeApiService whose getThread blocks until [gate] completes, holding
/// openThread in its in-flight window.
class _BlockingApi extends _FakeApiService {
  final gate = Completer<void>();

  @override
  Future<ThreadDetail> getThread(
    String id, {
    bool includeMessages = false,
    int? turnLimit,
  }) => gate.future.then(
    (_) => super.getThread(
      id,
      includeMessages: includeMessages,
      turnLimit: turnLimit,
    ),
  );

  @override
  Future<Map<String, dynamic>> getThreadProject(String id) =>
      Future.value({'project_id': 1});

  @override
  Future<List<Thread>> listThreads({int? limit, int? offset}) =>
      Future.value(const []);

  @override
  Future<List<ThreadGroup>> listThreadGroups({int? limit, int? offset}) =>
      Future.value(const []);

  @override
  Future<List<String>> getThreadRuns() => Future.value(const []);

  @override
  Future<Map<String, dynamic>> getThreadRun(String id) =>
      Future.value(const {'status': 'idle'});

  @override
  Future<List<ModelInfo>> listModels({String? provider, String? nodeId}) =>
      Future.value(const []);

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

class _RunningThreadApi extends _BlockingApi {
  final _eventControllers = <String, StreamController<SseEvent>>{};
  final switchGate = Completer<void>();
  var blockSwitch = false;

  @override
  Future<ThreadDetail> getThread(
    String id, {
    bool includeMessages = false,
    int? turnLimit,
  }) {
    if (!blockSwitch) {
      return super.getThread(
        id,
        includeMessages: includeMessages,
        turnLimit: turnLimit,
      );
    }
    return switchGate.future.then(
      (_) => super.getThread(
        id,
        includeMessages: includeMessages,
        turnLimit: turnLimit,
      ),
    );
  }

  @override
  Future<Map<String, dynamic>> getThreadRun(String id) =>
      Future.value(const {'status': 'running', 'parts': []});

  @override
  Stream<SseEvent> watchThreadEvents(String id) {
    return _eventControllers
        .putIfAbsent(id, () => StreamController<SseEvent>.broadcast())
        .stream;
  }

  void emitText(String id, String text) {
    _eventControllers[id]!.add(
      SseEvent('part', '{"type":"text","content":"$text"}', id: '1'),
    );
  }
}

Widget _buildWithState(AppState state) => MaterialApp(
  home: ChangeNotifierProvider<AppState>.value(
    value: state,
    child: const ThreadPage(),
  ),
);

AppState _modelPickerState({
  required ApiService api,
  required List<ProviderInfo> providers,
  required List<ModelInfo> models,
  required String selectedProvider,
  required String selectedModel,
  bool providerLocked = false,
  bool isOwner = true,
  bool supportsFavoriteModels = true,
}) {
  SharedPreferences.setMockInitialValues({});
  final state = AppState.test(
    api: api,
    user: User(
      id: 1,
      username: 'owner',
      role: 'user',
      totpEnabled: false,
      isOwner: isOwner,
      providerId: selectedProvider,
      providerCommand: 'devin',
      supportsFavoriteModels: supportsFavoriteModels,
    ),
    providers: providers,
    models: models,
    selectedProvider: selectedProvider,
    selectedModel: selectedModel,
    activeThreadId: 't1',
    activeThreadDetail: ThreadDetail(
      thread: Thread(
        id: 't1',
        title: 'Test thread',
        projectId: 1,
        providerId: selectedProvider,
        model: selectedModel,
        permissionMode: 'normal',
        devinSessionId: providerLocked ? 'session-1' : null,
        createdAt: '',
        updatedAt: '',
      ),
      messages: const [],
    ),
  );
  state.setSelectedPermission('normal');
  return state;
}

void main() {
  testWidgets(
    'Model picker and permission dropdown are disabled without a thread',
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
        models: [
          ModelInfo(
            id: 'm1',
            label: 'Model 1',
            costTier: 'free',
            family: 'test',
          ),
        ],
      );
      state.setSelectedModel('m1');
      state.setSelectedPermission('normal');

      await tester.pumpWidget(_buildWithState(state));
      await tester.pumpAndSettle();

      final modelSelector = find.byKey(const Key('model_selector'));
      final dropdown = find.byType(DropdownButton<String>);

      expect(modelSelector, findsOneWidget);
      expect(dropdown, findsOneWidget);

      final button = tester.widget<DropdownButton<String>>(dropdown);
      expect(button.onChanged, isNull);

      await tester.tap(modelSelector);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('model_selector_popover')), findsNothing);
    },
  );

  testWidgets(
    'Model picker and permission dropdown are disabled while sending',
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
        models: [
          ModelInfo(
            id: 'm1',
            label: 'Model 1',
            costTier: 'free',
            family: 'test',
          ),
        ],
        activeThreadId: 't1',
        activeThreadDetail: ThreadDetail(
          thread: Thread(
            id: 't1',
            title: 'Test thread',
            projectId: 1,
            model: 'm1',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
          messages: const [],
        ),
        sending: true,
      );
      state.setSelectedModel('m1');
      state.setSelectedPermission('normal');

      await tester.pumpWidget(_buildWithState(state));
      await tester.pump();

      final modelSelector = find.byKey(const Key('model_selector'));
      final dropdown = find.byType(DropdownButton<String>);

      expect(modelSelector, findsOneWidget);
      expect(dropdown, findsOneWidget);

      final button = tester.widget<DropdownButton<String>>(dropdown);
      expect(button.onChanged, isNull);

      await tester.tap(modelSelector);
      await tester.pump();
      expect(find.byKey(const Key('model_selector_popover')), findsNothing);
    },
  );

  testWidgets(
    'Model picker and permission dropdown are enabled with an active thread',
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
        models: [
          ModelInfo(
            id: 'm1',
            label: 'Model 1',
            costTier: 'free',
            family: 'test',
          ),
        ],
        activeThreadId: 't1',
        activeThreadDetail: ThreadDetail(
          thread: Thread(
            id: 't1',
            title: 'Test thread',
            projectId: 1,
            model: 'm1',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
          messages: const [],
        ),
      );
      state.setSelectedModel('m1');
      state.setSelectedPermission('normal');

      await tester.pumpWidget(_buildWithState(state));
      await tester.pumpAndSettle();

      final modelSelector = find.byKey(const Key('model_selector'));
      final dropdown = find.byType(DropdownButton<String>);

      expect(modelSelector, findsOneWidget);
      expect(dropdown, findsOneWidget);

      final button = tester.widget<DropdownButton<String>>(dropdown);
      expect(button.onChanged, isNotNull);

      await tester.tap(modelSelector);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('model_selector_popover')), findsOneWidget);
    },
  );

  testWidgets('Model picker uses compact rows and focuses search', (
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
      providers: [ProviderInfo(id: 'devin-cli', name: 'Devin CLI')],
      models: [
        ModelInfo(
          id: 'm1',
          label: 'Free Model',
          costTier: 'free',
          family: 'test',
          costSummary: 'Free',
        ),
        ModelInfo(
          id: 'm2',
          label: 'Paid Model',
          costTier: 'high',
          family: 'test',
          costSummary: '\$5 / MTok In · \$25 / MTok Out',
          isNew: true,
        ),
      ],
      selectedProvider: 'devin-cli',
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: const [],
      ),
    );
    state.setSelectedModel('m1');
    state.setSelectedPermission('normal');

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('model_selector')));
    await tester.pumpAndSettle();
    final popover = find.byKey(const Key('model_selector_popover'));
    expect(popover, findsOneWidget);
    expect(tester.getSize(popover), const Size(360, 129));

    expect(
      find.descendant(of: popover, matching: find.text('Free Model')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: popover, matching: find.text('Paid Model')),
      findsOneWidget,
    );
    expect(find.text('New'), findsOneWidget);
    expect(find.byIcon(Icons.card_giftcard), findsNothing);
    expect(find.textContaining('MTok'), findsNothing);

    final searchField = find.descendant(
      of: popover,
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(searchField).focusNode.hasFocus, isTrue);
  });

  testWidgets(
    'Model picker greys out a provider whose CLI is missing on the host',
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
        providers: [
          ProviderInfo(id: 'devin-cli', name: 'Devin CLI'),
          ProviderInfo(
            id: 'opencode',
            name: 'OpenCode',
            installed: false,
            status: 'error',
            message: '`opencode` was not found on PATH',
          ),
        ],
        models: [
          ModelInfo(
            id: 'm1',
            label: 'Model 1',
            costTier: 'free',
            family: 'test',
          ),
        ],
        selectedProvider: 'devin-cli',
        activeThreadId: 't1',
        activeThreadDetail: ThreadDetail(
          thread: Thread(
            id: 't1',
            title: 'Test thread',
            projectId: 1,
            model: 'm1',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
          messages: const [],
        ),
      );
      state.setSelectedModel('m1');
      state.setSelectedPermission('normal');

      await tester.pumpWidget(_buildWithState(state));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('model_selector')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('model_selector_popover')), findsOneWidget);

      // The missing provider stays listed but is dimmed and explains why.
      expect(
        find.descendant(
          of: find.byKey(const Key('model_selector_popover')),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Tooltip &&
                (w.message ?? '').contains('was not found on PATH'),
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('model_selector_popover')),
          matching: find.byWidgetPredicate(
            (w) => w is Opacity && w.opacity == 0.5,
          ),
        ),
        findsWidgets,
      );

      // Tapping the greyed-out provider does not select it.
      final openCodeTab = find.byKey(const Key('model_provider_tab_opencode'));
      await tester.ensureVisible(openCodeTab);
      await tester.pumpAndSettle();
      await tester.tap(openCodeTab);
      await tester.pumpAndSettle();
      expect(state.selectedProvider, 'devin-cli');
      expect(find.byKey(const Key('model_selector_popover')), findsOneWidget);
    },
  );

  testWidgets('Provider tabs browse without committing the thread provider', (
    tester,
  ) async {
    final state = AppState.test(
      user: User(
        id: 1,
        username: 'owner',
        role: 'user',
        totpEnabled: false,
        isOwner: true,
        providerId: 'devin-work',
        providerCommand: 'devin',
      ),
      providers: [
        ProviderInfo(
          id: 'devin-work',
          name: 'Devin Work',
          driver: 'devin',
          displayName: 'Devin Work',
        ),
        ProviderInfo(
          id: 'devin-personal',
          name: 'Devin Personal',
          driver: 'devin',
          displayName: 'Devin Personal',
        ),
      ],
      models: [
        ModelInfo(id: 'm1', label: 'Model 1', costTier: 'free', family: 'test'),
      ],
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          providerId: 'devin-work',
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: const [],
      ),
    );
    state.setSelectedModel('m1');
    state.setSelectedPermission('normal');

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('model_selector')));
    await tester.pumpAndSettle();

    expect(find.text('Devin Work'), findsNothing);
    expect(find.text('Devin Personal'), findsNothing);
    expect(find.text('DW'), findsWidgets);
    expect(find.text('DP'), findsOneWidget);

    final personalTab = find.byKey(
      const Key('model_provider_tab_devin-personal'),
    );
    await tester.ensureVisible(personalTab);
    await tester.pumpAndSettle();
    await tester.tap(personalTab);
    await tester.pumpAndSettle();
    expect(state.selectedProvider, 'devin-work');
  });

  testWidgets('Same-driver badges disambiguate shared initials', (
    tester,
  ) async {
    final api = _CatalogApi({
      'job-owen': [
        ModelInfo(id: 'm1', label: 'Work Model', costTier: 'free', family: 'f'),
      ],
      'job-angel': [
        ModelInfo(
          id: 'm2',
          label: 'Other Model',
          costTier: 'free',
          family: 'f',
        ),
      ],
    });
    final state = _modelPickerState(
      api: api,
      providers: [
        ProviderInfo(
          id: 'job-owen',
          name: 'Job Harness Owen',
          driver: 'devin',
          displayName: 'Job Harness Owen',
        ),
        ProviderInfo(
          id: 'job-angel',
          name: 'Job Harness Angel',
          driver: 'devin',
          displayName: 'Job Harness Angel',
        ),
      ],
      models: api.catalogs['job-owen']!,
      selectedProvider: 'job-owen',
      selectedModel: 'm1',
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('model_selector')));
    await tester.pumpAndSettle();

    final owenTab = find.byKey(const Key('model_provider_tab_job-owen'));
    final angelTab = find.byKey(const Key('model_provider_tab_job-angel'));
    expect(
      find.descendant(of: owenTab, matching: find.text('OW')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: angelTab, matching: find.text('AN')),
      findsOneWidget,
    );
  });

  testWidgets('Provider initials keep inner apostrophes and camel humps', (
    tester,
  ) async {
    final api = _CatalogApi({
      'theos': [
        ModelInfo(id: 'm1', label: 'Work Model', costTier: 'free', family: 'f'),
      ],
      'prox': [
        ModelInfo(id: 'm2', label: 'Prox Model', costTier: 'free', family: 'f'),
      ],
    });
    final state = _modelPickerState(
      api: api,
      providers: [
        ProviderInfo(
          id: 'theos',
          name: 'Theo’s Codex',
          driver: 'devin',
          displayName: 'Theo’s Codex',
        ),
        ProviderInfo(
          id: 'prox',
          name: 'ClaudeProx',
          driver: 'devin',
          displayName: 'ClaudeProx',
        ),
      ],
      models: api.catalogs['theos']!,
      selectedProvider: 'theos',
      selectedModel: 'm1',
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('model_selector')));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const Key('model_provider_tab_theos')),
        matching: find.text('TC'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('model_provider_tab_prox')),
        matching: find.text('CP'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Selecting a model commits its provider', (tester) async {
    final api = _CatalogApi({
      'devin-work': [
        ModelInfo(id: 'm1', label: 'Work Model', costTier: 'free', family: 'f'),
      ],
      'devin-personal': [
        ModelInfo(
          id: 'm2',
          label: 'Personal Model',
          costTier: 'free',
          family: 'f',
        ),
      ],
    });
    final state = _modelPickerState(
      api: api,
      providers: [
        ProviderInfo(id: 'devin-work', name: 'Devin Work', driver: 'devin'),
        ProviderInfo(
          id: 'devin-personal',
          name: 'Devin Personal',
          driver: 'devin',
        ),
      ],
      models: api.catalogs['devin-work']!,
      selectedProvider: 'devin-work',
      selectedModel: 'm1',
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('model_selector')));
    await tester.pumpAndSettle();

    final personalTab = find.byKey(
      const Key('model_provider_tab_devin-personal'),
    );
    await tester.ensureVisible(personalTab);
    await tester.pumpAndSettle();
    await tester.tap(personalTab);
    await tester.pumpAndSettle();
    expect(state.selectedProvider, 'devin-work');
    expect(find.text('Personal Model'), findsOneWidget);

    await tester.tap(find.text('Personal Model'));
    await tester.pumpAndSettle();
    expect(state.selectedProvider, 'devin-personal');
    expect(state.selectedModel, 'm2');
    expect(find.byKey(const Key('model_selector_popover')), findsNothing);
  });

  testWidgets('Model search spans every provider catalog', (tester) async {
    final api = _CatalogApi({
      'devin-cli': [
        ModelInfo(id: 'm1', label: 'SWE', costTier: 'free', family: 'f'),
        ModelInfo(id: 'm3', label: 'Local', costTier: 'free', family: 'f'),
      ],
      'codex': [
        ModelInfo(id: 'm2', label: 'GPT Terra', costTier: 'free', family: 'f'),
      ],
    });
    final state = _modelPickerState(
      api: api,
      providers: [
        ProviderInfo(id: 'devin-cli', name: 'Devin CLI'),
        ProviderInfo(id: 'codex', name: 'Codex'),
      ],
      models: api.catalogs['devin-cli']!,
      selectedProvider: 'devin-cli',
      selectedModel: 'm1',
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('model_selector')));
    await tester.pumpAndSettle();

    final popover = find.byKey(const Key('model_selector_popover'));
    expect(tester.getSize(popover), const Size(360, 129));
    await tester.enterText(
      find.descendant(of: popover, matching: find.byType(EditableText)),
      'terra',
    );
    await tester.pumpAndSettle();

    expect(find.text('GPT Terra'), findsOneWidget);
    expect(find.byKey(const Key('model_provider_tab_codex')), findsNothing);
    expect(tester.getSize(popover), const Size(360, 129));

    await tester.tap(find.byKey(const ValueKey('codex:m2')));
    await tester.pumpAndSettle();
    expect(state.selectedProvider, 'codex');
    expect(state.selectedModel, 'm2');
  });

  testWidgets('Model search ranks fuzzy and favorite matches', (tester) async {
    final api = _CatalogApi({
      'devin-cli': [
        ModelInfo(
          id: 'alpha1',
          label: 'Alpha One',
          costTier: 'free',
          family: 'f',
        ),
        ModelInfo(id: 'swe', label: 'SWE', costTier: 'free', family: 'f'),
      ],
      'codex': [
        ModelInfo(
          id: 'alpha2',
          label: 'Alpha Two',
          costTier: 'free',
          family: 'f',
        ),
        ModelInfo(id: 'gpt', label: 'GPT Terra', costTier: 'free', family: 'f'),
      ],
    });
    final state = _modelPickerState(
      api: api,
      providers: [
        ProviderInfo(id: 'devin-cli', name: 'Devin CLI'),
        ProviderInfo(id: 'codex', name: 'Codex'),
      ],
      models: api.catalogs['devin-cli']!,
      selectedProvider: 'devin-cli',
      selectedModel: 'alpha1',
    );
    state.toggleFavoriteModel('codex', 'alpha2');

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('model_selector')));
    await tester.pumpAndSettle();

    final search = find.descendant(
      of: find.byKey(const Key('model_selector_popover')),
      matching: find.byType(EditableText),
    );
    await tester.enterText(search, 'gtr');
    await tester.pumpAndSettle();
    expect(find.text('GPT Terra'), findsOneWidget);
    expect(find.text('SWE'), findsNothing);

    await tester.enterText(search, 'alpha');
    await tester.pumpAndSettle();
    final first = tester.getTopLeft(find.byKey(const ValueKey('codex:alpha2')));
    final second = tester.getTopLeft(
      find.byKey(const ValueKey('devin-cli:alpha1')),
    );
    expect(first.dy, lessThan(second.dy));
  });

  testWidgets('Favorites open by default when a favorite is pickable', (
    tester,
  ) async {
    final api = _CatalogApi({
      'devin-cli': [
        ModelInfo(id: 'm1', label: 'First', costTier: 'free', family: 'f'),
        ModelInfo(id: 'm2', label: 'Second', costTier: 'free', family: 'f'),
      ],
    });
    final state = _modelPickerState(
      api: api,
      providers: [ProviderInfo(id: 'devin-cli', name: 'Devin CLI')],
      models: api.catalogs['devin-cli']!,
      selectedProvider: 'devin-cli',
      selectedModel: 'm1',
    );
    state.toggleFavoriteModel('devin-cli', 'm2');

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('model_selector')));
    await tester.pumpAndSettle();

    final popover = find.byKey(const Key('model_selector_popover'));
    expect(
      find.descendant(of: popover, matching: find.text('Second')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: popover, matching: find.text('First')),
      findsNothing,
    );
  });

  testWidgets('Model search folds latin accents', (tester) async {
    final api = _CatalogApi({
      'devin-cli': [
        ModelInfo(id: 'm1', label: 'Sølveský', costTier: 'free', family: 'f'),
      ],
    });
    final state = _modelPickerState(
      api: api,
      providers: [ProviderInfo(id: 'devin-cli', name: 'Devin CLI')],
      models: api.catalogs['devin-cli']!,
      selectedProvider: 'devin-cli',
      selectedModel: 'm1',
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('model_selector')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('model_selector_popover')),
        matching: find.byType(EditableText),
      ),
      'solvesky',
    );
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const Key('model_selector_popover')),
        matching: find.text('Sølveský'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('A locked provider opens its own tab instead of favorites', (
    tester,
  ) async {
    final api = _CatalogApi({
      'devin-work': [
        ModelInfo(id: 'm1', label: 'Work Model', costTier: 'free', family: 'f'),
      ],
      'devin-personal': [
        ModelInfo(
          id: 'm2',
          label: 'Personal Model',
          costTier: 'free',
          family: 'f',
        ),
      ],
    });
    final state = _modelPickerState(
      api: api,
      providers: [
        ProviderInfo(id: 'devin-work', name: 'Devin Work', driver: 'devin'),
        ProviderInfo(
          id: 'devin-personal',
          name: 'Devin Personal',
          driver: 'devin',
        ),
      ],
      models: api.catalogs['devin-work']!,
      selectedProvider: 'devin-work',
      selectedModel: 'm1',
      providerLocked: true,
    );
    state.toggleFavoriteModel('devin-personal', 'm2');

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('model_selector')));
    await tester.pumpAndSettle();

    final popover = find.byKey(const Key('model_selector_popover'));
    expect(
      find.descendant(of: popover, matching: find.text('Work Model')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: popover, matching: find.text('Personal Model')),
      findsNothing,
    );
  });

  testWidgets('Model favorites toggle without closing or selecting', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final api = _CatalogApi({
      'devin-cli': [
        ModelInfo(id: 'm1', label: 'SWE', costTier: 'free', family: 'f'),
      ],
    });
    final state = _modelPickerState(
      api: api,
      providers: [ProviderInfo(id: 'devin-cli', name: 'Devin CLI')],
      models: api.catalogs['devin-cli']!,
      selectedProvider: 'devin-cli',
      selectedModel: 'm1',
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('model_selector')));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Add to favorites').first);
    await tester.pumpAndSettle();

    expect(state.isFavoriteModel('devin-cli', 'm1'), isTrue);
    expect(state.selectedModel, 'm1');
    expect(find.byKey(const Key('model_selector_popover')), findsOneWidget);

    expect(api.favoriteModelSaves, [
      ['devin-cli:m1'],
    ]);

    await tester.tap(find.byKey(const Key('model_provider_tab_favorites')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('model_selector_popover')),
        matching: find.text('SWE'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Remove from favorites').first);
    await tester.pumpAndSettle();
    expect(state.isFavoriteModel('devin-cli', 'm1'), isFalse);
    expect(api.favoriteModelSaves, [
      ['devin-cli:m1'],
      <String>[],
    ]);
    expect(find.text('No favorites yet'), findsOneWidget);
  });

  testWidgets('Model favorites use local storage on older servers', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final api = _CatalogApi({
      'devin-cli': [
        ModelInfo(id: 'm1', label: 'SWE', costTier: 'free', family: 'f'),
      ],
    });
    final state = _modelPickerState(
      api: api,
      providers: [ProviderInfo(id: 'devin-cli', name: 'Devin CLI')],
      models: api.catalogs['devin-cli']!,
      selectedProvider: 'devin-cli',
      selectedModel: 'm1',
      supportsFavoriteModels: false,
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('model_selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add to favorites').first);
    await tester.pumpAndSettle();

    expect(api.favoriteModelSaves, isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('devinorium_favorite_models'), ['devin-cli:m1']);
  });

  testWidgets('Arrow keys and Enter choose a model', (tester) async {
    final api = _CatalogApi({
      'devin-cli': [
        ModelInfo(id: 'm1', label: 'First', costTier: 'free', family: 'f'),
        ModelInfo(id: 'm2', label: 'Second', costTier: 'free', family: 'f'),
      ],
    });
    final state = _modelPickerState(
      api: api,
      providers: [ProviderInfo(id: 'devin-cli', name: 'Devin CLI')],
      models: api.catalogs['devin-cli']!,
      selectedProvider: 'devin-cli',
      selectedModel: 'm1',
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('model_selector')));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(state.selectedModel, 'm2');
    expect(find.byKey(const Key('model_selector_popover')), findsNothing);
  });

  testWidgets('Add provider action opens the provider editor', (tester) async {
    final api = _CatalogApi({
      'devin-cli': [
        ModelInfo(id: 'm1', label: 'SWE', costTier: 'free', family: 'f'),
      ],
    });
    final state = _modelPickerState(
      api: api,
      providers: [ProviderInfo(id: 'devin-cli', name: 'Devin CLI')],
      models: api.catalogs['devin-cli']!,
      selectedProvider: 'devin-cli',
      selectedModel: 'm1',
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('model_selector')));
    await tester.pumpAndSettle();

    final add = find.byKey(const Key('model_provider_add'));
    expect(add, findsOneWidget);
    await tester.tap(add);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('model_selector_popover')), findsNothing);
    expect(find.text('Add provider instance'), findsOneWidget);
  });

  testWidgets('Add provider action is owner-only', (tester) async {
    final api = _CatalogApi({
      'devin-cli': [
        ModelInfo(id: 'm1', label: 'SWE', costTier: 'free', family: 'f'),
      ],
    });
    final state = _modelPickerState(
      api: api,
      providers: [ProviderInfo(id: 'devin-cli', name: 'Devin CLI')],
      models: api.catalogs['devin-cli']!,
      selectedProvider: 'devin-cli',
      selectedModel: 'm1',
      isOwner: false,
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('model_selector')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('model_provider_add')), findsNothing);
  });

  testWidgets('Keyboard focus moves between search and the provider rail', (
    tester,
  ) async {
    final api = _CatalogApi({
      'devin-work': [
        ModelInfo(id: 'm1', label: 'Work Model', costTier: 'free', family: 'f'),
      ],
      'devin-personal': [
        ModelInfo(
          id: 'm2',
          label: 'Personal Model',
          costTier: 'free',
          family: 'f',
        ),
      ],
    });
    final state = _modelPickerState(
      api: api,
      providers: [
        ProviderInfo(id: 'devin-work', name: 'Devin Work', driver: 'devin'),
        ProviderInfo(
          id: 'devin-personal',
          name: 'Devin Personal',
          driver: 'devin',
        ),
      ],
      models: api.catalogs['devin-work']!,
      selectedProvider: 'devin-work',
      selectedModel: 'm1',
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('model_selector')));
    await tester.pumpAndSettle();

    final popover = find.byKey(const Key('model_selector_popover'));
    final search = find.descendant(
      of: popover,
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(search).focusNode.hasFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(tester.widget<EditableText>(search).focusNode.hasFocus, isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(state.selectedProvider, 'devin-work');
    expect(
      find.descendant(of: popover, matching: find.text('Personal Model')),
      findsOneWidget,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(tester.widget<EditableText>(search).focusNode.hasFocus, isTrue);
  });

  testWidgets('A deleted historical provider is shown read-only', (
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
      providers: [ProviderInfo(id: 'devin-cli', name: 'Devin CLI')],
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          providerId: 'deleted-agent',
          model: 'old-model',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: const [],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    final selector = find.byKey(const Key('model_selector'));
    expect(selector, findsOneWidget);
    expect(find.byIcon(Icons.expand_more), findsNothing);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Tooltip &&
            widget.message ==
                'This provider instance no longer exists. The thread is read-only.',
      ),
      findsOneWidget,
    );

    await tester.tap(selector);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('model_selector_popover')), findsNothing);
    final input = tester.widget<TextField>(
      find.byKey(const Key('composer_input')),
    );
    expect(input.enabled, isFalse);
  });

  testWidgets('renders thinking, text and tool call parts in order', (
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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [
          Message(
            role: 'assistant',
            content: '',
            parts: [
              MessagePart.thinking(content: 'hmm'),
              MessagePart.text(content: 'hello'),
              MessagePart.toolCall(
                toolCall: ToolCallData(
                  id: 'tc-1',
                  title: 'Run cmd',
                  kind: 'search',
                  status: 'completed',
                  command: 'echo hello',
                ),
              ),
              MessagePart.text(content: ' done'),
            ],
          ),
        ],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    expect(find.text('Thought'), findsOneWidget);
    expect(find.text('hmm', skipOffstage: false), findsOneWidget);
    expect(find.text('Run cmd'), findsOneWidget);

    final markdowns = find.byType(MarkdownBody);
    expect(markdowns, findsNWidgets(2));
    expect(tester.widget<MarkdownBody>(markdowns.at(0)).data, 'hello');
    expect(tester.widget<MarkdownBody>(markdowns.at(1)).data, ' done');
  });

  testWidgets('finished tool streaks collapse into a summary row', (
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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [
          Message(
            role: 'assistant',
            content: '',
            parts: [
              MessagePart.thinking(content: 'hmm'),
              MessagePart.toolCall(
                toolCall: ToolCallData(
                  id: 'tc-1',
                  title: 'Run cmd',
                  kind: 'search',
                  status: 'completed',
                  command: 'echo hello',
                ),
              ),
              MessagePart.toolCall(
                toolCall: ToolCallData(
                  id: 'tc-2',
                  title: 'Run another',
                  kind: 'search',
                  status: 'completed',
                  command: 'echo world',
                ),
              ),
            ],
          ),
        ],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    expect(find.text('Thought'), findsOneWidget);
    expect(find.text('hmm', skipOffstage: false), findsOneWidget);
    expect(find.text('Explored 2 searches'), findsOneWidget);
    expect(find.text('Run cmd'), findsNothing);

    await tester.tap(find.text('Explored 2 searches'));
    await tester.pumpAndSettle();

    expect(find.text('Run cmd'), findsOneWidget);
    expect(find.text('Run another'), findsOneWidget);
  });

  testWidgets('edit tool calls render outside the thinking block', (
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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [
          Message(
            role: 'assistant',
            content: '',
            parts: [
              MessagePart.thinking(content: 'let me edit the file'),
              MessagePart.toolCall(
                toolCall: ToolCallData(
                  id: 'tc-edit-1',
                  title: 'Edit main.rs',
                  kind: 'edit',
                  status: 'completed',
                  diffs: [
                    FileDiff(
                      path: '/tmp/src/main.rs',
                      oldText: 'fn main() {}',
                      newText: 'fn main() { println!("hi"); }',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    // The edit tool card is rendered (EditFileTool shows the filename).
    expect(find.textContaining('main.rs'), findsOneWidget);

    // The thinking block is collapsed (not working, no text) so it shows
    // the "Thought" label instead of "Hide thinking".
    expect(find.text('Thought'), findsOneWidget);
  });

  testWidgets('edit tool calls render outside thinking even when collapsed', (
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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [
          Message(
            role: 'assistant',
            content: 'Done editing',
            parts: [
              MessagePart.thinking(content: 'thinking about it'),
              MessagePart.toolCall(
                toolCall: ToolCallData(
                  id: 'tc-edit-1',
                  title: 'Edit lib.rs',
                  kind: 'edit',
                  status: 'completed',
                  diffs: [
                    FileDiff(
                      path: '/tmp/src/lib.rs',
                      oldText: 'old',
                      newText: 'new',
                    ),
                  ],
                ),
              ),
              MessagePart.text(content: 'Done editing'),
            ],
          ),
        ],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    // Edit tool card is visible without expanding thinking.
    expect(find.textContaining('lib.rs'), findsOneWidget);
    // Thinking is collapsed.
    expect(find.text('Thought'), findsOneWidget);
    // Reply text is visible.
    expect(find.text('Done editing'), findsOneWidget);
  });

  testWidgets(
    'edit tool call between two thinking blocks renders outside both',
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
        activeThreadId: 't1',
        activeThreadDetail: ThreadDetail(
          thread: Thread(
            id: 't1',
            title: 'Test thread',
            projectId: 1,
            model: 'm1',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
          messages: [
            Message(
              role: 'assistant',
              content: '',
              parts: [
                MessagePart.thinking(content: 'first think'),
                MessagePart.toolCall(
                  toolCall: ToolCallData(
                    id: 'tc-edit-1',
                    title: 'Edit a.rs',
                    kind: 'edit',
                    status: 'completed',
                    diffs: [
                      FileDiff(path: '/tmp/a.rs', oldText: 'a', newText: 'b'),
                    ],
                  ),
                ),
                MessagePart.thinking(content: 'second think'),
              ],
            ),
          ],
        ),
      );

      await tester.pumpWidget(_buildWithState(state));
      await tester.pumpAndSettle();

      // Edit tool card visible without expanding either thinking block.
      expect(find.textContaining('a.rs'), findsOneWidget);
      // Both thinking blocks are collapsed (no text, not working).
      expect(find.text('Thought'), findsNWidgets(2));
    },
  );

  testWidgets('execute tool calls render outside the thinking block', (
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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [
          Message(
            role: 'assistant',
            content: '',
            parts: [
              MessagePart.thinking(content: 'let me run a command'),
              MessagePart.toolCall(
                toolCall: ToolCallData(
                  id: 'tc-exec-1',
                  title: 'Run cmd',
                  kind: 'execute',
                  status: 'completed',
                  command: 'echo hello',
                ),
              ),
            ],
          ),
        ],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    // Execute tool card shows the command, visible without expanding thinking.
    expect(find.textContaining('echo hello'), findsOneWidget);
    // Thinking is collapsed.
    expect(find.text('Thought'), findsOneWidget);
  });

  testWidgets('execute tool calls render outside thinking even with text', (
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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [
          Message(
            role: 'assistant',
            content: 'Finished',
            parts: [
              MessagePart.thinking(content: 'thinking about it'),
              MessagePart.toolCall(
                toolCall: ToolCallData(
                  id: 'tc-exec-1',
                  title: 'Run cmd',
                  kind: 'execute',
                  status: 'completed',
                  command: 'echo hello',
                ),
              ),
              MessagePart.text(content: 'Finished'),
            ],
          ),
        ],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    // Execute tool card shows the command, visible without expanding thinking.
    expect(find.textContaining('echo hello'), findsOneWidget);
    // Thinking is collapsed.
    expect(find.text('Thought'), findsOneWidget);
    // Reply text is visible.
    expect(find.text('Finished'), findsOneWidget);
  });

  testWidgets(
    'execute tool call between two thinking blocks renders outside both',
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
        activeThreadId: 't1',
        activeThreadDetail: ThreadDetail(
          thread: Thread(
            id: 't1',
            title: 'Test thread',
            projectId: 1,
            model: 'm1',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
          messages: [
            Message(
              role: 'assistant',
              content: '',
              parts: [
                MessagePart.thinking(content: 'first think'),
                MessagePart.toolCall(
                  toolCall: ToolCallData(
                    id: 'tc-exec-1',
                    title: 'Run cmd',
                    kind: 'execute',
                    status: 'completed',
                    command: 'echo hello',
                  ),
                ),
                MessagePart.thinking(content: 'second think'),
              ],
            ),
          ],
        ),
      );

      await tester.pumpWidget(_buildWithState(state));
      await tester.pumpAndSettle();

      // Execute tool card shows the command, visible without expanding either thinking block.
      expect(find.textContaining('echo hello'), findsOneWidget);
      // Both thinking blocks are collapsed.
      expect(find.text('Thought'), findsNWidgets(2));
    },
  );

  testWidgets('interleaves thinking text and tool calls in order', (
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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [
          Message(
            role: 'assistant',
            content: '',
            parts: [
              MessagePart.thinking(content: 'let me search'),
              MessagePart.toolCall(
                toolCall: ToolCallData(
                  id: 'tc-1',
                  title: 'search',
                  kind: 'search',
                  status: 'completed',
                  command: 'echo search',
                ),
              ),
              MessagePart.thinking(content: 'ok let me read'),
              MessagePart.toolCall(
                toolCall: ToolCallData(
                  id: 'tc-2',
                  title: 'read file',
                  kind: 'search',
                  status: 'completed',
                  command: 'echo read',
                ),
              ),
            ],
          ),
        ],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    expect(find.text('Thought'), findsNWidgets(2));
    expect(find.text('let me search', skipOffstage: false), findsOneWidget);
    expect(find.text('ok let me read', skipOffstage: false), findsOneWidget);
    expect(find.text('search'), findsOneWidget);
    expect(find.text('read file'), findsOneWidget);
  });

  testWidgets('merges consecutive thinking parts before a tool call', (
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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [
          Message(
            role: 'assistant',
            content: '',
            parts: [
              MessagePart.thinking(content: 'hmm1'),
              MessagePart.thinking(content: 'hmm2'),
              MessagePart.toolCall(
                toolCall: ToolCallData(
                  id: 'tc-1',
                  title: 'search',
                  kind: 'search',
                  status: 'completed',
                  command: 'echo search',
                ),
              ),
            ],
          ),
        ],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    expect(find.text('Thought'), findsOneWidget);
    expect(find.text('hmm1hmm2', skipOffstage: false), findsOneWidget);
    expect(find.text('search'), findsOneWidget);
  });

  testWidgets('interleaves multiple thinking and text blocks in order', (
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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [
          Message(
            role: 'assistant',
            content: '',
            parts: [
              MessagePart.thinking(
                content: 'let me switch to branch this-thing',
              ),
              MessagePart.text(content: 'switched to branch this-thing'),
              MessagePart.thinking(content: 'ok done let me do the change now'),
            ],
          ),
        ],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    expect(find.text('Thought'), findsNWidgets(2));
    expect(find.text('switched to branch this-thing'), findsOneWidget);
    expect(
      find.text('let me switch to branch this-thing', skipOffstage: false),
      findsOneWidget,
    );
    expect(
      find.text('ok done let me do the change now', skipOffstage: false),
      findsOneWidget,
    );

    expect(find.byType(MarkdownBody), findsOneWidget);
    expect(find.byType(AnimatedCrossFade), findsNWidgets(2));

    final firstThinking = tester.getCenter(find.text('Thought').first);
    final textCenter = tester.getCenter(find.byType(MarkdownBody));
    final secondThinking = tester.getCenter(find.text('Thought').last);

    expect(firstThinking.dy, lessThan(textCenter.dy));
    expect(textCenter.dy, lessThan(secondThinking.dy));
  });

  testWidgets('tool calls render as their own rows when interleaved', (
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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [
          Message(
            role: 'assistant',
            content: '',
            parts: [
              MessagePart.thinking(content: 'first think'),
              MessagePart.toolCall(
                toolCall: ToolCallData(
                  id: 'tc-1',
                  title: 'Run a',
                  kind: 'search',
                  status: 'completed',
                  command: 'echo a',
                ),
              ),
              MessagePart.text(content: 'middle text'),
              MessagePart.thinking(content: 'second think'),
              MessagePart.toolCall(
                toolCall: ToolCallData(
                  id: 'tc-2',
                  title: 'Run b',
                  kind: 'search',
                  status: 'completed',
                  command: 'echo b',
                ),
              ),
            ],
          ),
        ],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    expect(find.byType(AnimatedCrossFade), findsNWidgets(2));
    expect(find.byType(MarkdownBody), findsOneWidget);

    final firstPill = tester.getCenter(find.text('Thought').first);
    final runA = tester.getCenter(find.text('Run a'));
    final textCenter = tester.getCenter(find.byType(MarkdownBody));
    final runB = tester.getCenter(find.text('Run b'));

    expect(firstPill.dy, lessThan(runA.dy));
    expect(runA.dy, lessThan(textCenter.dy));
    expect(textCenter.dy, lessThan(runB.dy));
  });

  testWidgets('each thinking block expands and collapses independently', (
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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [
          Message(
            role: 'assistant',
            content: '',
            parts: [
              MessagePart.thinking(content: 'first think'),
              MessagePart.text(content: 'middle'),
              MessagePart.thinking(content: 'second think'),
            ],
          ),
        ],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    final toggles = find.text('Thought');
    expect(toggles, findsNWidgets(2));
    final fades = find.byType(AnimatedCrossFade);
    expect(fades, findsNWidgets(2));

    await tester.tap(toggles.first);
    await tester.pumpAndSettle();

    expect(
      tester.widget<AnimatedCrossFade>(fades.at(0)).crossFadeState,
      CrossFadeState.showSecond,
    );
    expect(
      tester.widget<AnimatedCrossFade>(fades.at(1)).crossFadeState,
      CrossFadeState.showFirst,
    );

    await tester.tap(find.text('Thought').last);
    await tester.pumpAndSettle();

    expect(
      tester.widget<AnimatedCrossFade>(fades.at(0)).crossFadeState,
      CrossFadeState.showSecond,
    );
    expect(
      tester.widget<AnimatedCrossFade>(fades.at(1)).crossFadeState,
      CrossFadeState.showSecond,
    );

    await tester.tap(find.text('Thought').first);
    await tester.pumpAndSettle();

    expect(
      tester.widget<AnimatedCrossFade>(fades.at(0)).crossFadeState,
      CrossFadeState.showFirst,
    );
    expect(
      tester.widget<AnimatedCrossFade>(fades.at(1)).crossFadeState,
      CrossFadeState.showSecond,
    );
  });

  testWidgets('collapsed thought shows the latest heading', (tester) async {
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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [
          Message(
            role: 'assistant',
            content: '',
            parts: [
              MessagePart.thinking(
                content: '**Planning the edit**\nI will change the parser.',
              ),
            ],
          ),
        ],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    expect(find.text('Thought'), findsOneWidget);
    expect(find.text('Planning the edit'), findsOneWidget);
    final fade = find.byType(AnimatedCrossFade);
    expect(fade, findsOneWidget);
    expect(
      tester.widget<AnimatedCrossFade>(fade).crossFadeState,
      CrossFadeState.showFirst,
    );

    await tester.tap(find.text('Thought'));
    await tester.pumpAndSettle();

    expect(
      tester.widget<AnimatedCrossFade>(fade).crossFadeState,
      CrossFadeState.showSecond,
    );
    expect(find.text('Planning the edit'), findsNothing);
  });

  testWidgets('tool group names edited files and ran commands', (tester) async {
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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [
          Message(
            role: 'assistant',
            content: 'done',
            parts: [
              MessagePart.toolCall(
                toolCall: ToolCallData(
                  id: 'e1',
                  title: 'edit a',
                  kind: 'edit',
                  status: 'completed',
                  changedFiles: const ['/repo/a.rs'],
                  diffs: [
                    FileDiff(
                      path: '/repo/a.rs',
                      oldText: 'old',
                      newText: 'new',
                    ),
                  ],
                ),
              ),
              MessagePart.toolCall(
                toolCall: ToolCallData(
                  id: 'c1',
                  title: 'ls',
                  kind: 'execute',
                  status: 'completed',
                  command: 'ls',
                ),
              ),
              MessagePart.text(content: 'done'),
            ],
          ),
        ],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    expect(find.text('Edited a.rs · Ran 1 command'), findsOneWidget);
  });

  testWidgets('shows a placeholder between send and first part', (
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
      sending: true,
      streamingParts: const [],
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [Message(id: 1, role: 'user', content: 'q')],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pump();

    expect(find.text('Working'), findsOneWidget);
  });

  testWidgets('active thinking stays collapsed until tapped', (tester) async {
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
      sending: true,
      streamingThinkingActive: true,
      streamingParts: [MessagePart.thinking(content: 'hmm')],
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [Message(id: 1, role: 'user', content: 'q')],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    // The thinking dots animate on a loop, so pump fixed frames instead of
    // pumpAndSettle.
    await tester.pump();
    await tester.pump();

    final fade = find.byType(AnimatedCrossFade);
    expect(fade, findsOneWidget);
    expect(
      tester.widget<AnimatedCrossFade>(fade).crossFadeState,
      CrossFadeState.showFirst,
    );
    expect(find.text('Thinking'), findsOneWidget);
    expect(find.text('Thought'), findsNothing);
    expect(find.text('Working'), findsNothing);
    expect(find.byIcon(Icons.psychology_outlined), findsNothing);

    await tester.tap(find.text('Thinking'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(
      tester.widget<AnimatedCrossFade>(fade).crossFadeState,
      CrossFadeState.showSecond,
    );
  });

  testWidgets('tapping assistant markdown link opens the url', (tester) async {
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final launched = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'launch') {
            final args = call.arguments as Map<dynamic, dynamic>;
            launched.add(args['url'] as String);
            return true;
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [
          Message(
            role: 'assistant',
            content: '[example](https://example.com)',
            parts: [
              MessagePart.text(content: '[example](https://example.com)'),
            ],
          ),
        ],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    final text = find.descendant(
      of: find.byType(MarkdownBody),
      matching: find.byType(Text),
    );
    expect(text, findsOneWidget);
    final widget = tester.widget<Text>(text);
    final span = widget.textSpan! as TextSpan;
    TapGestureRecognizer? linkRecognizer;
    span.visitChildren((inline) {
      if (inline is TextSpan && inline.recognizer is TapGestureRecognizer) {
        final text = inline.text ?? '';
        if (text == 'example' && linkRecognizer == null) {
          linkRecognizer = inline.recognizer as TapGestureRecognizer;
        }
      }
      return true;
    });
    expect(linkRecognizer, isNotNull);
    linkRecognizer!.onTap!();

    expect(launched, ['https://example.com']);
  });

  testWidgets('tapping user linkified text opens the url', (tester) async {
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    final launched = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'launch') {
            final args = call.arguments as Map<dynamic, dynamic>;
            launched.add(args['url'] as String);
            return true;
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [
          Message(
            role: 'user',
            content: 'see https://example.com',
            parts: [MessagePart.text(content: 'see https://example.com')],
          ),
        ],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    final rich = find.descendant(
      of: find.byType(Linkify),
      matching: find.byType(RichText),
    );
    expect(rich, findsOneWidget);
    final widget = tester.widget<RichText>(rich);
    final span = widget.text as TextSpan;
    TapGestureRecognizer? linkRecognizer;
    span.visitChildren((inline) {
      if (inline is TextSpan && inline.recognizer is TapGestureRecognizer) {
        final text = inline.text ?? '';
        if (text == 'example.com' && linkRecognizer == null) {
          linkRecognizer = inline.recognizer as TapGestureRecognizer;
        }
      }
      return true;
    });
    expect(linkRecognizer, isNotNull);
    linkRecognizer!.onTap!();

    expect(launched, ['https://example.com']);
  });

  testWidgets('input is refocused after sending a message on desktop', (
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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    final textField = find.byType(TextField);
    expect(textField, findsOneWidget);

    await tester.tap(textField);
    await tester.pump();
    final focusNode = tester.widget<TextField>(textField).focusNode;
    expect(focusNode?.hasFocus, isTrue);

    state.setComposerText('hello');
    await tester.pump();
    FocusScope.of(tester.element(textField)).unfocus();
    await tester.pump();

    final send = find.widgetWithIcon(IconButton, Icons.send);
    expect(send, findsOneWidget);
    await tester.tap(send);
    await tester.pumpAndSettle();

    final focusNodeAfter = tester.widget<TextField>(textField).focusNode;
    expect(state.sending, isFalse);
    expect(focusNodeAfter?.hasFocus, isTrue);
  }, variant: TargetPlatformVariant.desktop());

  testWidgets('input is not refocused after sending a message on mobile', (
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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    final textField = find.byType(TextField);
    expect(textField, findsOneWidget);

    await tester.tap(textField);
    await tester.pump();
    final focusNode = tester.widget<TextField>(textField).focusNode;
    expect(focusNode?.hasFocus, isTrue);

    state.setComposerText('hello');
    await tester.pump();
    FocusScope.of(tester.element(textField)).unfocus();
    await tester.pump();

    final send = find.widgetWithIcon(IconButton, Icons.send);
    expect(send, findsOneWidget);
    await tester.tap(send);
    await tester.pumpAndSettle();

    final focusNodeAfter = tester.widget<TextField>(textField).focusNode;
    expect(state.sending, isFalse);
    expect(focusNodeAfter?.hasFocus, isFalse);
  }, variant: TargetPlatformVariant.mobile());

  testWidgets('enter sends message and clears composer', (tester) async {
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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    final textField = find.byType(TextField);
    await tester.tap(textField);
    await tester.pump();
    await tester.enterText(textField, 'hello');
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    // Message was sent and composer is cleared.
    final controller = tester.widget<TextField>(textField).controller;
    expect(controller?.text, '');
  });

  testWidgets('shift+enter does not send message', (tester) async {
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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    final textField = find.byType(TextField);
    await tester.tap(textField);
    await tester.pump();
    await tester.enterText(textField, 'hello');
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();

    // Message was not sent: composer text is preserved.
    final controller = tester.widget<TextField>(textField).controller;
    expect(controller?.text, 'hello');
  });

  testWidgets('messages use full width on wide screens', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;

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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [
          Message(role: 'assistant', content: 'A' * 2000, attachments: null),
          Message(role: 'user', content: 'B' * 2000, attachments: null),
        ],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    final item = find.byType(ListView);
    expect(item, findsOneWidget);

    final list = find.byType(ListView);
    expect(list, findsOneWidget);
    final size = tester.getSize(list);
    expect(size.width, closeTo(1920, 1));

    expect(tester.takeException(), isNull);
  });

  testWidgets('composer mode defaults to code and can be switched', (
    tester,
  ) async {
    final state = AppState.test(
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    expect(find.text('Code'), findsOneWidget);
    expect(find.text('Plan'), findsNothing);

    await tester.tap(find.text('Code'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Plan').last);
    await tester.pumpAndSettle();

    expect(state.composerMode, ComposerMode.plan);
    expect(find.text('Plan'), findsNWidgets(2));

    await tester.tap(find.text('Plan').first);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ask').last);
    await tester.pumpAndSettle();

    expect(state.composerMode, ComposerMode.ask);
    expect(find.text('Ask'), findsNWidgets(2));
  });

  testWidgets('plan and ask modes show a badge', (tester) async {
    final state = AppState.test(
      activeThreadId: 't1',
      composerMode: ComposerMode.ask,
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    expect(find.text('Ask'), findsNWidgets(2));
    expect(find.text('Code'), findsNothing);
  });

  testWidgets('shift+tab in composer cycles composer modes', (tester) async {
    final state = AppState.test(
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    final field = find.byType(TextField);
    expect(field, findsOneWidget);
    await tester.tap(field);
    await tester.pump();

    expect(state.composerMode, ComposerMode.code);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();

    expect(state.composerMode, ComposerMode.ask);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();

    expect(state.composerMode, ComposerMode.plan);
  });

  testWidgets('/ask prefix in composer toggles ask mode and back', (
    tester,
  ) async {
    final state = AppState.test(
      activeThreadId: 't1',
      composerMode: ComposerMode.plan,
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    expect(state.composerMode, ComposerMode.plan);

    await tester.enterText(
      find.byKey(const Key('composer_input')),
      '/ask hello',
    );
    await tester.pump();

    expect(state.composerMode, ComposerMode.ask);
    expect(state.composerText, '/ask hello');

    await tester.enterText(find.byKey(const Key('composer_input')), 'hello');
    await tester.pump();

    expect(state.composerMode, ComposerMode.plan);
    expect(state.composerText, 'hello');
  });

  testWidgets('/ask prefix requires a word boundary', (tester) async {
    final state = AppState.test(
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('composer_input')), '/asking');
    await tester.pump();

    expect(state.composerMode, ComposerMode.code);
    expect(state.composerText, '/asking');
  });

  testWidgets('/ask alone toggles ask mode', (tester) async {
    final state = AppState.test(
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('composer_input')), '/ask');
    await tester.pump();

    expect(state.composerMode, ComposerMode.ask);

    await tester.enterText(find.byKey(const Key('composer_input')), '/as');
    await tester.pump();

    expect(state.composerMode, ComposerMode.code);
  });

  testWidgets('arrow up on an empty composer recalls the last prompt', (
    tester,
  ) async {
    final state = AppState.test(
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [
          Message(id: 1, role: 'user', content: 'first'),
          Message(id: 2, role: 'assistant', content: 'ok'),
          Message(id: 3, role: 'user', content: 'last prompt'),
        ],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    final input = find.byKey(const Key('composer_input'));
    await tester.tap(input);
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();

    expect(state.composerText, 'last prompt');
    expect(tester.widget<TextField>(input).controller!.text, 'last prompt');

    // With text present ArrowUp keeps its normal caret behavior and does
    // not clobber the draft.
    await tester.enterText(input, 'different draft');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(state.composerText, 'different draft');

    // Clearing the field re-arms the recall.
    await tester.enterText(input, '');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(state.composerText, 'last prompt');
  });

  testWidgets('stop button is shown while sending', (tester) async {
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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [],
      ),
      sending: true,
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    final stop = find.widgetWithIcon(IconButton, Icons.stop);
    expect(stop, findsOneWidget);
  });

  testWidgets('stop button uses error color while sending', (tester) async {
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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [],
      ),
      sending: true,
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    final stop = find.widgetWithIcon(IconButton, Icons.stop);
    expect(stop, findsOneWidget);

    final button = tester.widget<IconButton>(stop);
    final theme = Theme.of(tester.element(stop));
    expect(button.style?.backgroundColor?.resolve({}), theme.colorScheme.error);
    expect(
      button.style?.foregroundColor?.resolve({}),
      theme.colorScheme.onError,
    );
  });

  testWidgets('send button keeps default style when not sending', (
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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    final send = find.widgetWithIcon(IconButton, Icons.send);
    expect(send, findsOneWidget);

    final button = tester.widget<IconButton>(send);
    expect(button.style, isNull);
  });

  testWidgets('elapsed time indicator shows when sending', (tester) async {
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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [],
      ),
      sending: true,
      startedAt: DateTime.now().toUtc().toIso8601String(),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pump();

    expect(find.byType(ElapsedTimeIndicator), findsOneWidget);
    expect(find.text('Working'), findsOneWidget);
    final indicator = tester.widget<ElapsedTimeIndicator>(
      find.byType(ElapsedTimeIndicator),
    );
    expect(indicator.active, isTrue);
    expect(indicator.startedAt, isNotNull);
    expect(indicator.thinking, isFalse);
  });

  testWidgets('elapsed time indicator follows active thinking state', (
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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [],
      ),
      sending: true,
      streamingThinkingActive: true,
      startedAt: DateTime.now().toUtc().toIso8601String(),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pump();

    final indicator = tester.widget<ElapsedTimeIndicator>(
      find.byType(ElapsedTimeIndicator),
    );
    expect(indicator.thinking, isTrue);
  });

  testWidgets('elapsed time indicator hidden when not sending', (tester) async {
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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [],
      ),
      sending: false,
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    expect(find.byType(ElapsedTimeIndicator), findsNothing);
  });

  testWidgets('shows loading spinner when thread is loading', (tester) async {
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
      activeThreadId: 't1',
      threadLoading: true,
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    // The "select or create" hint should NOT show while loading.
    expect(
      find.text('Select or create a thread to start chatting.'),
      findsNothing,
    );
  });

  testWidgets('shows hint text when no thread selected and not loading', (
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
    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('composer stays visible while thread is loading', (tester) async {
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
      activeThreadId: 't1',
      threadLoading: true,
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pump();

    // Loading spinner is shown above a rendered composer.
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    final input = find.byKey(const Key('composer_input'));
    expect(input, findsOneWidget);
    expect(tester.widget<TextField>(input).enabled, isTrue);

    // A store exists while it loads, so typing lands on it directly.
    await tester.enterText(input, 'typed while loading');
    await tester.pump();
    expect(state.composerText, 'typed while loading');
  });

  testWidgets('a scoped thread reads streaming state from its own store', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final api = _BlockingApi();
    api.gate.complete();
    final scopedThread = Thread(
      id: 'b',
      title: 'Scoped thread',
      projectId: 1,
      model: 'm1',
      permissionMode: 'normal',
      createdAt: '',
      updatedAt: '',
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
        Project(id: 1, name: 'p', path: '/x', createdAt: '', updatedAt: ''),
      ],
      activeProjectId: 1,
      activeThreadId: 'b',
      activeThreadDetail: ThreadDetail(thread: scopedThread),
      sending: true,
      streamingParts: [MessagePart.text(content: 'scoped stream')],
    );
    addTearDown(state.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: ChangeNotifierProvider<AppState>.value(
          value: state,
          child: const ThreadPage(threadId: 'b'),
        ),
      ),
    );
    state.setVisibleThreadIds({'b'});

    final open = state.openThread('a');
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await open;
    expect(state.activeThreadId, 'a');
    await tester.pump();

    expect(find.textContaining('scoped stream'), findsOneWidget);
  });

  testWidgets('switching active threads replaces equal-digest stream rows', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final api = _RunningThreadApi();
    api.gate.complete();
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
    addTearDown(state.dispose);

    Future<void> drain(Future<dynamic> future) async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await future;
    }

    await tester.pumpWidget(_buildWithState(state));
    await drain(state.openThread('a'));
    api.emitText('a', 'alpha stream');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.textContaining('alpha stream'), findsOneWidget);

    await drain(state.ensureThreadStoreLoaded('b'));
    api.emitText('b', 'beta stream');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.textContaining('beta stream'), findsNothing);
    expect(state.threadStoreFor('a')!.streamingDigest, 1);
    expect(state.threadStoreFor('b')!.streamingDigest, 1);

    api.blockSwitch = true;
    final openB = state.openThread('b');
    await tester.pump();
    expect(state.activeThreadId, 'b');
    expect(state.activeThreadDetail?.thread.id, 'b');
    expect(find.textContaining('beta stream'), findsOneWidget);
    expect(find.textContaining('alpha stream'), findsNothing);

    api.blockSwitch = false;
    api.switchGate.complete();
    await drain(openB);
  });

  testWidgets('a loading scoped thread does not mirror the active thread', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final api = _BlockingApi();
    final active = Thread(
      id: 'a',
      title: 'Active thread title',
      projectId: 1,
      model: 'm1',
      permissionMode: 'normal',
      createdAt: '',
      updatedAt: '',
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
        Project(id: 1, name: 'p', path: '/x', createdAt: '', updatedAt: ''),
      ],
      activeProjectId: 1,
      activeThreadId: 'a',
      activeThreadDetail: ThreadDetail(thread: active),
    );
    addTearDown(state.dispose);

    final loading = state.ensureThreadStoreLoaded('b');
    await tester.pumpWidget(
      MaterialApp(
        home: ChangeNotifierProvider<AppState>.value(
          value: state,
          child: const ThreadPage(threadId: 'b'),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Active thread title'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    api.gate.complete();
    await tester.pumpAndSettle();
    await loading;
  });

  testWidgets('composer renders while openThread is in flight', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final api = _BlockingApi();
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
    );
    addTearDown(state.dispose);

    await tester.pumpWidget(_buildWithState(state));
    await tester.pump();

    final openFuture = state.openThread('t1');
    await tester.pump();
    expect(state.activeThreadLoading, isTrue);

    // The composer renders through the open window; the input is enabled so
    // text can be drafted ahead of the store being attached.
    final input = find.byKey(const Key('composer_input'));
    expect(input, findsOneWidget);
    expect(tester.widget<TextField>(input).enabled, isTrue);

    // The store object exists as soon as the open starts, so actions are
    // enabled through the load window just like before the dock refactor.
    final send = find.widgetWithIcon(IconButton, Icons.send);
    expect(tester.widget<IconButton>(send).onPressed, isNotNull);
    final attach = find.widgetWithIcon(IconButton, Icons.attach_file);
    expect(tester.widget<IconButton>(attach).onPressed, isNotNull);

    await tester.enterText(input, 'queued while opening');
    await tester.pump();
    expect(state.composerText, 'queued while opening');

    api.gate.complete();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await openFuture;
    await tester.pump();

    // The drafted text was adopted by the activated store and actions are on.
    expect(state.activeThreadDetail, isNotNull);
    expect(state.composerText, 'queued while opening');
    expect(tester.widget<IconButton>(send).onPressed, isNotNull);
    expect(tester.widget<IconButton>(attach).onPressed, isNotNull);
  });

  testWidgets('assistant message does not show a model header', (tester) async {
    final state = AppState.test(
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'swe-1-7',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [
          Message(role: 'assistant', content: 'hello', model: 'swe-1-7'),
        ],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    expect(find.text('hello'), findsOneWidget);
    expect(find.text('swe-1-7'), findsNothing);
    expect(find.text('Assistant'), findsNothing);
  });

  testWidgets('assistant message without model has no Assistant header', (
    tester,
  ) async {
    final state = AppState.test(
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: 'Test thread',
          projectId: 1,
          model: 'swe-1-7',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: [Message(role: 'assistant', content: 'hello')],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    expect(find.text('hello'), findsOneWidget);
    expect(find.text('Assistant'), findsNothing);
  });

  testWidgets('linked MR chip renders in app bar when MR is present', (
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
      linkedMergeRequest: const MergeRequestLink(
        iid: 42,
        title: 'Refactor backend',
        state: 'opened',
        sourceBranch: 'feat/x',
        targetBranch: 'main',
        webUrl: 'https://gitlab.example.com/g/p/-/merge_requests/42',
        draft: false,
      ),
    );
    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    expect(find.byType(LinkedMergeRequestChip), findsOneWidget);
    expect(find.text('!42'), findsOneWidget);
  });

  testWidgets('tapping linked MR chip opens the merge request dialog', (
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
      linkedMergeRequest: const MergeRequestLink(
        iid: 42,
        title: 'Refactor backend',
        state: 'opened',
        sourceBranch: 'feat/x',
        targetBranch: 'main',
        webUrl: 'https://gitlab.com/group/project/-/merge_requests/42',
        draft: false,
      ),
    );
    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(LinkedMergeRequestChip));
    await tester.pumpAndSettle();

    expect(state.dialog, DialogKind.mergeRequest);
    expect(
      state.mergeRequestUrl,
      'https://gitlab.com/group/project/-/merge_requests/42',
    );
  });

  testWidgets('linked MR chip shows Draft prefix for draft MRs', (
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
      linkedMergeRequest: const MergeRequestLink(
        iid: 7,
        title: 'WIP',
        state: 'opened',
        sourceBranch: 'feat/y',
        targetBranch: 'main',
        webUrl: 'https://gitlab.example.com/g/p/-/merge_requests/7',
        draft: true,
      ),
    );
    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    expect(find.byType(LinkedMergeRequestChip), findsOneWidget);
    expect(find.text('Draft !7'), findsOneWidget);
  });

  testWidgets('no linked MR chip when no MR is linked', (tester) async {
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
    await tester.pumpAndSettle();

    expect(find.byType(LinkedMergeRequestChip), findsNothing);
  });

  testWidgets('app bar title is left aligned and ellipsized', (tester) async {
    const longTitle =
        'A very long thread title that should not overflow the title bar';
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
      activeThreadId: 't1',
      activeThreadDetail: ThreadDetail(
        thread: Thread(
          id: 't1',
          title: longTitle,
          projectId: 1,
          model: 'm1',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
        messages: const [],
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    final appBar = tester.widget<AppBar>(find.byType(AppBar));
    expect(appBar.centerTitle, isFalse);

    final titleText = tester.widget<Text>(
      find.descendant(of: find.byType(AppBar), matching: find.text(longTitle)),
    );
    expect(titleText.maxLines, 1);
    expect(titleText.overflow, TextOverflow.ellipsis);
  });
}
