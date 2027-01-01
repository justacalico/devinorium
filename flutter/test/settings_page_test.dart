import 'dart:async';
import 'dart:io';

import 'package:devinorium_frontend/api/api_client.dart';
import 'package:devinorium_frontend/api/api_service.dart';
import 'package:devinorium_frontend/models/models.dart';
import 'package:devinorium_frontend/servers/multi_server_state.dart';
import 'package:devinorium_frontend/servers/server_profile.dart';
import 'package:devinorium_frontend/services/notification_service.dart';
import 'package:devinorium_frontend/services/version_checker.dart';
import 'package:devinorium_frontend/utils/link_opener_io.dart';
import 'package:devinorium_frontend/state/app_state.dart';
import 'package:devinorium_frontend/theme/theme.dart';
import 'package:devinorium_frontend/views/settings_page.dart';
import 'package:devinorium_frontend/widgets/git_provider_icons.dart';
import 'package:devinorium_frontend/widgets/git_provider_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:devinorium_frontend/generated/l10n/app_localizations.dart';

class _FakeApiService extends ApiService {
  int updateMeCalls = 0;
  int testProviderCalls = 0;
  int providerVersionCalls = 0;
  final List<String?> providerVersionArgs = [];
  int createUserCalls = 0;
  int resetPasswordCalls = 0;
  String? resetPasswordValue;
  int? resetPasswordUserId;
  int getCloneRootCalls = 0;
  int setCloneRootCalls = 0;
  int getWorktreeRootCalls = 0;
  int setWorktreeRootCalls = 0;
  int getProjectRootCalls = 0;
  int setProjectRootCalls = 0;
  String? savedProviderCommand;
  String? savedDefaultThreadEnvMode;
  String? testedCommand;
  int createProviderInstanceCalls = 0;
  int updateProviderInstanceCalls = 0;
  int deleteProviderInstanceCalls = 0;
  int testProviderInstanceCalls = 0;
  int probeProviderInstanceCalls = 0;
  String? updatedProviderInstanceId;
  String? deletedProviderInstanceId;
  String? savedInstanceCommand;
  bool? savedInstanceEnabled;
  String? createdDriver;
  String? createdDisplayName;
  String? createdCommandPath;
  List<String>? createdCommandArgs;
  List<Map<String, dynamic>>? createdEnvironment;
  List<Map<String, dynamic>>? createdCustomModels;
  String? createdIcon;
  String? createdAccentColor;
  bool? createdEnabled;
  String? savedCloneRoot;
  String? cloneRootToReturn;
  String? savedWorktreeRoot;
  String? worktreeRootToReturn;
  String? savedProjectRoot;
  String? projectRootToReturn;
  ProviderVersion? providerVersionToReturn;
  Map<String, ProviderVersion> providerVersionsToReturn = const {};
  ProviderInstanceProbe providerProbeToReturn = const ProviderInstanceProbe(
    healthy: true,
  );
  Completer<ProviderVersion>? providerVersionGate;
  bool throwOnTest = false;
  Exception? cloneRootError;
  Exception? worktreeRootError;
  Exception? projectRootError;
  List<DirEntry> listFilesToReturn = const [];
  int getWorktreeCleanupSettingsCalls = 0;
  int computerUseCalls = 0;
  int setComputerUseCalls = 0;
  bool computerUseValue = true;
  WorktreeCleanupSettings? savedWorktreeCleanupSettings;
  WorktreeCleanupSettings worktreeCleanupSettingsToReturn =
      const WorktreeCleanupSettings();

  final List<User> _users;
  final List<GitConnection> _gitConnections;

  _FakeApiService({List<User>? users, List<GitConnection>? gitConnections})
    : _users =
          users ??
          [
            User(
              id: 1,
              username: 'owner',
              role: 'user',
              totpEnabled: false,
              isOwner: true,
              providerId: 'devin-cli',
              providerCommand: 'devin',
            ),
          ],
      _gitConnections =
          gitConnections ??
          const [
            GitConnection(id: 'gitlab', name: 'GitLab', enabled: true),
            GitConnection(id: 'github', name: 'GitHub'),
          ],
      super(
        client: ApiClient.withClient(
          MockClient((_) async => http.Response('{}', 200)),
        ),
      );

  @override
  Future<User> updateMe({
    String? providerId,
    String? providerCommand,
    Map<String, String>? providerCommands,
    String? defaultThreadEnvMode,
    List<String>? favoriteModels,
    bool? isolatedWorkspacesEnabled,
    String? defaultThreadIsolation,
  }) async {
    updateMeCalls++;
    savedProviderCommand = providerCommand;
    savedDefaultThreadEnvMode = defaultThreadEnvMode;
    return User(
      id: 1,
      username: 'owner',
      role: 'user',
      totpEnabled: false,
      isOwner: true,
      providerId: providerId ?? 'devin-cli',
      providerCommand: providerCommand ?? '',
      defaultThreadEnvMode: defaultThreadEnvMode ?? 'worktree',
      providerCommands: providerCommands ?? const {},
      favoriteModels: favoriteModels ?? const [],
    );
  }

  @override
  Future<void> testProvider({
    required String providerId,
    required String command,
  }) async {
    testProviderCalls++;
    testedCommand = command;
    if (throwOnTest) throw Exception('not reachable');
  }

  @override
  Future<ProviderInfo> createProviderInstance({
    required String driver,
    required String displayName,
    required String commandPath,
    List<String> commandArgs = const [],
    List<Map<String, dynamic>> environment = const [],
    List<Map<String, dynamic>> customModels = const [],
    bool enabled = true,
    String? icon,
    String? accentColor,
  }) async {
    createProviderInstanceCalls++;
    createdIcon = icon;
    createdAccentColor = accentColor;
    createdEnabled = enabled;
    createdDriver = driver;
    createdDisplayName = displayName;
    createdCommandPath = commandPath;
    createdCommandArgs = List.of(commandArgs);
    createdEnvironment = environment.map((entry) => Map.of(entry)).toList();
    createdCustomModels = customModels.map((entry) => Map.of(entry)).toList();
    return ProviderInfo(
      id: 'new-agent',
      name: displayName,
      driver: driver,
      commandPath: commandPath,
      commandArgs: commandArgs,
      enabled: enabled,
    );
  }

  @override
  Future<void> deleteProviderInstance(String id) async {
    deleteProviderInstanceCalls++;
    deletedProviderInstanceId = id;
  }

  @override
  Future<ProviderInstanceProbe> probeProviderInstance(String id) async {
    probeProviderInstanceCalls++;
    updatedProviderInstanceId = id;
    return providerProbeToReturn;
  }

  @override
  Future<ProviderInfo> updateProviderInstance(
    String id, {
    String? displayName,
    bool? enabled,
    String? commandPath,
    List<String>? commandArgs,
    List<Map<String, dynamic>>? environment,
    List<Map<String, dynamic>>? customModels,
    String? icon,
    String? accentColor,
  }) async {
    updateProviderInstanceCalls++;
    updatedProviderInstanceId = id;
    savedInstanceCommand = commandPath;
    savedInstanceEnabled = enabled;
    return ProviderInfo(
      id: id,
      name: displayName ?? id,
      commandPath: commandPath,
      enabled: enabled ?? true,
    );
  }

  @override
  Future<void> testProviderInstance(String id) async {
    testProviderInstanceCalls++;
    updatedProviderInstanceId = id;
    if (throwOnTest) throw Exception('not reachable');
  }

  @override
  Future<ProviderVersion> providerVersion({String? provider}) async {
    providerVersionCalls++;
    providerVersionArgs.add(provider);
    final gate = providerVersionGate;
    if (gate != null) return gate.future;
    return providerVersionsToReturn[provider] ??
        providerVersionToReturn ??
        const ProviderVersion();
  }

  @override
  Future<List<User>> listUsers() async => List.unmodifiable(_users);

  Exception? createUserError;

  @override
  Future<void> createUser({
    required String username,
    required String password,
  }) async {
    createUserCalls++;
    if (createUserError != null) throw createUserError!;
    _users.add(
      User(
        id: _users.length + 1,
        username: username,
        role: 'user',
        totpEnabled: false,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
    );
  }

  @override
  Future<void> resetUserPassword(int id, String password) async {
    resetPasswordCalls++;
    resetPasswordUserId = id;
    resetPasswordValue = password;
  }

  @override
  Future<List<GitConnection>> listGitConnections() async =>
      List.unmodifiable(_gitConnections);

  @override
  Future<GitConnection> connectGitLab({String? hostname}) async =>
      const GitConnection(
        id: 'gitlab',
        name: 'GitLab',
        enabled: true,
        authed: true,
        account: 'owner',
      );

  @override
  Future<void> disconnectGitLab({String? hostname}) async {}

  @override
  Future<String?> getCloneRoot() async {
    getCloneRootCalls++;
    if (cloneRootError != null) throw cloneRootError!;
    return cloneRootToReturn;
  }

  @override
  Future<String?> setCloneRoot(String? path) async {
    setCloneRootCalls++;
    savedCloneRoot = path;
    if (cloneRootError != null) throw cloneRootError!;
    return path;
  }

  @override
  Future<String?> getWorktreeRoot() async {
    getWorktreeRootCalls++;
    if (worktreeRootError != null) throw worktreeRootError!;
    return worktreeRootToReturn;
  }

  @override
  Future<String?> setWorktreeRoot(String? path) async {
    setWorktreeRootCalls++;
    savedWorktreeRoot = path;
    if (worktreeRootError != null) throw worktreeRootError!;
    return path;
  }

  @override
  Future<String?> getProjectRoot() async {
    getProjectRootCalls++;
    if (projectRootError != null) throw projectRootError!;
    return projectRootToReturn;
  }

  @override
  Future<String?> setProjectRoot(String? path) async {
    setProjectRootCalls++;
    savedProjectRoot = path;
    if (projectRootError != null) throw projectRootError!;
    return path;
  }

  @override
  Future<WorktreeCleanupSettings> getWorktreeCleanupSettings() async {
    getWorktreeCleanupSettingsCalls++;
    return worktreeCleanupSettingsToReturn;
  }

  @override
  Future<WorktreeCleanupSettings> setWorktreeCleanupSettings(
    WorktreeCleanupSettings settings,
  ) async {
    savedWorktreeCleanupSettings = settings;
    worktreeCleanupSettingsToReturn = settings;
    return settings;
  }

  @override
  Future<bool> computerUse() async {
    computerUseCalls++;
    return computerUseValue;
  }

  @override
  Future<bool> setComputerUse(bool enabled) async {
    setComputerUseCalls++;
    computerUseValue = enabled;
    return enabled;
  }

  @override
  Future<List<DirEntry>> listFiles({
    String? path,
    int? projectId,
    String? threadId,
    String? nodeId,
    int? limit,
    int? offset,
  }) async {
    return List.unmodifiable(listFilesToReturn);
  }
}

class _FakeAppState extends AppState {
  final Future<PackageInfo>? packageInfoFuture;

  _FakeAppState.test({
    super.user,
    super.settingsTopicIndex,
    this.packageInfoFuture,
    super.versionChecker,
  }) : super.test(api: _FakeApiService());

  @override
  Future<PackageInfo> packageInfo() => packageInfoFuture ?? super.packageInfo();
}

class _FakeNotifications extends NotificationService {
  _FakeNotifications({
    this.enabled = true,
    this.permission = 'granted',
    this.permissionAfterEnable,
  });

  bool enabled;
  String permission;
  final String? permissionAfterEnable;
  int enableCalls = 0;

  @override
  bool get notificationsEnabled => enabled;

  @override
  Future<String> permissionState() async => permission;

  @override
  Future<void> setNotificationsEnabled(
    bool enabled, {
    bool allowPrompt = true,
  }) async {
    enableCalls++;
    this.enabled = enabled;
    final after = permissionAfterEnable;
    if (after != null) permission = after;
  }
}

class _FakeVersionChecker extends VersionChecker {
  final AppUpdate _update;
  int calls = 0;
  Object? error;
  Completer<AppUpdate>? gate;

  _FakeVersionChecker(this._update) : super(client: null);

  @override
  Future<AppUpdate> check(String currentVersion) async {
    calls++;
    final error = this.error;
    if (error != null) throw error;
    final gate = this.gate;
    if (gate != null && !gate.isCompleted) {
      final update = await gate.future;
      return update.copyWith(currentVersion: currentVersion);
    }
    return _update.copyWith(currentVersion: currentVersion);
  }
}

Widget _buildWithState(AppState state) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: state.locale,
  home: MultiProvider(
    providers: [
      ChangeNotifierProvider<AppState>.value(value: state),
      ChangeNotifierProvider<ThemeProvider>(
        create: (_) => ThemeProvider()..loadInitial(),
      ),
    ],
    child: const SettingsPage(),
  ),
);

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

  testWidgets('SettingsPage shows username and TOTP status', (tester) async {
    final state = AppState.test(
      api: _FakeApiService(),
      user: User(
        id: 1,
        username: 'owner',
        role: 'user',
        totpEnabled: true,
        isOwner: true,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    expect(find.text('owner'), findsOneWidget);
    expect(find.text('Enabled'), findsOneWidget);
    expect(find.text('Disable 2FA'), findsOneWidget);

    state.setSettingsTopicIndex(1);
    await tester.pumpAndSettle();

    expect(find.text('Providers'), findsOneWidget);
    expect(
      find.text('Manage the coding agents available on this server.'),
      findsOneWidget,
    );
  });

  testWidgets('New thread workspace setting is not shown', (tester) async {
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
    await tester.pumpAndSettle();

    state.setSettingsTopicIndex(2);
    await tester.pumpAndSettle();

    expect(find.text('New thread workspace'), findsNothing);
    expect(find.byKey(const Key('default_thread_env_mode')), findsNothing);
  });

  testWidgets('Provider page omits legacy picker and inline command fields', (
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
      providers: [
        ProviderInfo(id: 'devin-cli', name: 'Devin CLI', commandPath: 'devin'),
      ],
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    state.setSettingsTopicIndex(1);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('settings_provider_dropdown')), findsNothing);
    expect(find.widgetWithText(TextField, 'Command'), findsNothing);
    expect(find.byKey(const Key('add_provider_instance')), findsOneWidget);
    expect(find.text('Devin CLI'), findsOneWidget);
    expect(find.text('devin'), findsOneWidget);
  });

  testWidgets('Provider page shows an empty state', (tester) async {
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
    await tester.pumpAndSettle();

    state.setSettingsTopicIndex(1);
    await tester.pumpAndSettle();

    expect(find.text('No providers configured'), findsOneWidget);
    expect(
      find.text('Add a provider instance to use another coding agent.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('add_provider_instance')), findsOneWidget);
  });

  testWidgets('Provider tiles show unavailable and disabled states', (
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
      providers: [
        ProviderInfo(
          id: 'missing',
          name: 'Missing CLI',
          commandPath: 'missing',
          installed: false,
          status: 'error',
          message: 'CLI not found',
        ),
        ProviderInfo(
          id: 'paused',
          name: 'Paused CLI',
          commandPath: 'paused',
          enabled: false,
        ),
      ],
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();
    state.setSettingsTopicIndex(1);
    await tester.pumpAndSettle();

    expect(find.text('missing · CLI not found'), findsOneWidget);
    expect(find.text('paused · Disabled'), findsOneWidget);
  });

  testWidgets('Builtin providers do not show a delete action', (tester) async {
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
      providers: [
        ProviderInfo(
          id: 'devin-cli',
          name: 'Devin CLI',
          commandPath: 'devin',
          builtin: true,
        ),
        ProviderInfo(id: 'my-agent', name: 'My Agent', commandPath: 'agent'),
      ],
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();
    state.setSettingsTopicIndex(1);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('provider_instance_delete_devin-cli')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('provider_instance_delete_my-agent')),
      findsOneWidget,
    );
  });

  testWidgets('Provider actions wrap on narrow screens', (tester) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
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
      providers: [
        ProviderInfo(id: 'my-agent', name: 'My Agent', commandPath: 'agent'),
      ],
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();
    state.setSettingsTopicIndex(1);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('add_provider_instance')), findsOneWidget);
    expect(
      find.byKey(const Key('provider_instance_test_my-agent')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('provider_instance_edit_my-agent')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('provider_instance_delete_my-agent')),
      findsOneWidget,
    );
  });

  testWidgets('Provider test button shows snackbar on success', (tester) async {
    final fake = _FakeApiService();
    final state = AppState.test(
      api: fake,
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
        ProviderInfo(id: 'devin-cli', name: 'Devin CLI', commandPath: 'devin'),
      ],
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    state.setSettingsTopicIndex(1);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('provider_instance_test_devin-cli')));
    await tester.pumpAndSettle();

    expect(find.text('Provider is reachable'), findsOneWidget);
  });

  testWidgets('Provider test button shows error snackbar on failure', (
    tester,
  ) async {
    final fake = _FakeApiService()..throwOnTest = true;
    final state = AppState.test(
      api: fake,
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
        ProviderInfo(id: 'devin-cli', name: 'Devin CLI', commandPath: 'devin'),
      ],
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    state.setSettingsTopicIndex(1);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('provider_instance_test_devin-cli')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Provider test failed'), findsOneWidget);
  });

  testWidgets('Provider tile shows installed version', (tester) async {
    final api = _FakeApiService()
      ..providerVersionToReturn = const ProviderVersion(
        providerId: 'devin-cli',
        providerName: 'Devin CLI',
        installedVersion: '3000.6.14',
        latestVersion: '3000.6.14',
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
      providers: [
        ProviderInfo(id: 'devin-cli', name: 'Devin CLI', commandPath: 'devin'),
      ],
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    state.setSettingsTopicIndex(1);
    await tester.pumpAndSettle();

    expect(find.textContaining('3000.6.14'), findsOneWidget);
    expect(find.textContaining('Up to date'), findsOneWidget);
  });

  testWidgets('Provider tile flags an available update', (tester) async {
    final api = _FakeApiService()
      ..providerVersionToReturn = const ProviderVersion(
        providerId: 'devin-cli',
        providerName: 'Devin CLI',
        installedVersion: '3000.6.13',
        latestVersion: '3000.6.14',
        updateAvailable: true,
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
      providers: [
        ProviderInfo(id: 'devin-cli', name: 'Devin CLI', commandPath: 'devin'),
      ],
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    state.setSettingsTopicIndex(1);
    await tester.pumpAndSettle();

    expect(find.textContaining('3000.6.13'), findsOneWidget);
    expect(find.textContaining('Update available: 3000.6.14'), findsOneWidget);
    expect(find.textContaining('Up to date'), findsNothing);
  });

  testWidgets('Provider tiles show versions for each provider', (tester) async {
    final api = _FakeApiService()
      ..providerVersionsToReturn = const {
        'devin-cli': ProviderVersion(
          providerId: 'devin-cli',
          providerName: 'Devin CLI',
          installedVersion: '3000.6.14',
          latestVersion: '3000.6.14',
        ),
        'opencode': ProviderVersion(
          providerId: 'opencode',
          providerName: 'OpenCode',
          installedVersion: '1.18.27',
          latestVersion: '1.19.0',
          updateAvailable: true,
        ),
      };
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
      providers: [
        ProviderInfo(id: 'devin-cli', name: 'Devin CLI', commandPath: 'devin'),
        ProviderInfo(id: 'opencode', name: 'OpenCode', commandPath: 'opencode'),
      ],
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    state.setSettingsTopicIndex(1);
    await tester.pumpAndSettle();

    expect(
      api.providerVersionArgs,
      containsAll(<String>['devin-cli', 'opencode']),
    );
    expect(find.textContaining('3000.6.14'), findsOneWidget);
    expect(find.textContaining('Up to date'), findsOneWidget);
    expect(find.textContaining('1.18.27'), findsOneWidget);
    expect(find.textContaining('Update available: 1.19.0'), findsOneWidget);
  });

  testWidgets('Provider version details repaint when the fetch resolves', (
    tester,
  ) async {
    final gate = Completer<ProviderVersion>();
    final api = _FakeApiService()..providerVersionGate = gate;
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
      providers: [
        ProviderInfo(id: 'devin-cli', name: 'Devin CLI', commandPath: 'devin'),
      ],
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    state.setSettingsTopicIndex(1);
    await tester.pumpAndSettle();

    expect(find.text('devin'), findsOneWidget);
    expect(find.textContaining('Up to date'), findsNothing);

    gate.complete(
      const ProviderVersion(
        providerId: 'devin-cli',
        providerName: 'Devin CLI',
        installedVersion: '3000.6.14',
        latestVersion: '3000.6.14',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('3000.6.14'), findsOneWidget);
    expect(find.textContaining('Up to date'), findsOneWidget);
  });

  testWidgets('Provider tile omits version status when version is unknown', (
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
      providers: [
        ProviderInfo(id: 'devin-cli', name: 'Devin CLI', commandPath: 'devin'),
      ],
      providerVersions: const {'devin-cli': ProviderVersion()},
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    state.setSettingsTopicIndex(1);
    await tester.pumpAndSettle();

    expect(find.text('devin'), findsOneWidget);
    expect(find.textContaining('Up to date'), findsNothing);
    expect(find.textContaining('Update available'), findsNothing);
  });

  testWidgets('Opening settings refreshes the provider version', (
    tester,
  ) async {
    final fake = _FakeApiService()
      ..providerVersionToReturn = const ProviderVersion(
        providerId: 'devin-cli',
        installedVersion: '3000.6.13',
        latestVersion: '3000.6.14',
        updateAvailable: true,
      );
    final state = AppState.test(
      api: fake,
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
        ProviderInfo(id: 'devin-cli', name: 'Devin CLI', commandPath: 'devin'),
      ],
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    expect(fake.providerVersionCalls, 1);
    expect(fake.providerVersionArgs, ['devin-cli']);
    expect(
      state.providerVersionFor('devin-cli')?.installedVersion,
      '3000.6.13',
    );
    expect(state.providerVersionFor('devin-cli')?.updateAvailable, isTrue);
  });

  testWidgets('Saving the provider command re-checks the version', (
    tester,
  ) async {
    final fake = _FakeApiService();
    final state = AppState.test(
      api: fake,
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
        ProviderInfo(id: 'devin-cli', name: 'Devin CLI', commandPath: 'devin'),
      ],
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();
    expect(fake.providerVersionCalls, 1);

    state.setSettingsTopicIndex(1);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('provider_instance_edit_devin-cli')));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    await tester.enterText(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(TextFormField, 'Command'),
      ),
      'devin-cli',
    );
    await tester.ensureVisible(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(FilledButton, 'Save'),
      ),
    );
    await tester.tap(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(FilledButton, 'Save'),
      ),
    );
    await tester.pumpAndSettle();

    expect(fake.savedInstanceCommand, 'devin-cli');
    expect(fake.providerVersionCalls, 2);
  });

  testWidgets('Saving another provider\'s command re-checks that provider', (
    tester,
  ) async {
    final fake = _FakeApiService();
    final state = AppState.test(
      api: fake,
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
        ProviderInfo(id: 'devin-cli', name: 'Devin CLI', commandPath: 'devin'),
        ProviderInfo(id: 'opencode', name: 'OpenCode', commandPath: 'opencode'),
      ],
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();
    fake.providerVersionArgs.clear();

    state.setSettingsTopicIndex(1);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('provider_instance_edit_opencode')));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    await tester.enterText(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(TextFormField, 'Command'),
      ),
      'opencode-dev',
    );
    await tester.ensureVisible(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(FilledButton, 'Save'),
      ),
    );
    await tester.tap(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(FilledButton, 'Save'),
      ),
    );
    await tester.pumpAndSettle();

    expect(fake.savedInstanceCommand, 'opencode-dev');
    expect(fake.providerVersionArgs, contains('opencode'));
  });

  testWidgets('Add provider instance preserves literal args and env', (
    tester,
  ) async {
    final fake = _FakeApiService();
    final state = AppState.test(
      api: fake,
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
        ProviderInfo(id: 'devin-cli', name: 'Devin CLI', commandPath: 'devin'),
      ],
      providerDrivers: const [
        ProviderDriverInfo(id: 'acp', name: 'Custom ACP', customAcp: true),
      ],
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();
    state.setSettingsTopicIndex(1);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('add_provider_instance')));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    expect(dialog, findsOneWidget);

    await tester.enterText(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(TextFormField, 'Name'),
      ),
      'My Local Agent',
    );
    await tester.enterText(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(TextFormField, 'Command'),
      ),
      'hermes-agent',
    );
    Future<void> addArgument(int index, String value) async {
      final addButton = find.descendant(
        of: dialog,
        matching: find.byKey(const Key('add_provider_instance_argument')),
      );
      await tester.ensureVisible(addButton);
      await tester.tap(addButton);
      await tester.pumpAndSettle();
      final field = find.descendant(
        of: dialog,
        matching: find.byKey(Key('provider_instance_arg_$index')),
      );
      await tester.ensureVisible(field);
      await tester.enterText(field, value);
    }

    await addArgument(0, '--system prompt');
    await addArgument(1, 'value with spaces  ');
    await addArgument(2, '--acp');
    await tester.ensureVisible(find.byKey(const Key('provider_instance_icon')));
    await tester.tap(find.byKey(const Key('provider_instance_icon')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Robot').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const Key('provider_instance_color')),
    );
    await tester.tap(find.byKey(const Key('provider_instance_color')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Purple').last);
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(TextButton, 'Add variable'),
      ),
    );
    await tester.tap(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(TextButton, 'Add variable'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(TextField, 'Variable'),
      ),
      'AGENT_TOKEN',
    );
    await tester.enterText(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(TextField, 'Value'),
      ),
      'secret value',
    );
    final sensitiveCheckbox = find.descendant(
      of: dialog,
      matching: find.byType(Checkbox),
    );
    await tester.ensureVisible(sensitiveCheckbox.last);
    await tester.tap(sensitiveCheckbox.last);
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(TextButton, 'Add model'),
      ),
    );
    await tester.tap(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(TextButton, 'Add model'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(TextField, 'Model ID'),
      ),
      'local model',
    );
    await tester.enterText(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(TextField, 'Label').last,
      ),
      'Local Model',
    );
    Future<void> enterModelField(String label, String value) async {
      final field = find
          .descendant(
            of: dialog,
            matching: find.widgetWithText(TextField, label),
          )
          .last;
      await tester.ensureVisible(field);
      await tester.enterText(field, value);
    }

    await enterModelField('Cost tier', 'free');
    await enterModelField('Family', 'local');
    await enterModelField('Pricing', 'local pricing');
    await enterModelField('Context', '64000');
    await enterModelField('Output', '8192');
    await enterModelField('Default reasoning effort', 'medium');
    await enterModelField('Supported reasoning efforts', 'low, medium, high');
    final newBadge = find.descendant(
      of: dialog,
      matching: find.widgetWithText(CheckboxListTile, 'New'),
    );
    await tester.ensureVisible(newBadge);
    await tester.tap(newBadge);
    await tester.pumpAndSettle();
    final betaBadge = find.descendant(
      of: dialog,
      matching: find.widgetWithText(CheckboxListTile, 'Beta'),
    );
    await tester.ensureVisible(betaBadge);
    await tester.tap(betaBadge);
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(FilledButton, 'Save'),
      ),
    );
    await tester.tap(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(FilledButton, 'Save'),
      ),
    );
    await tester.pumpAndSettle();

    expect(fake.createProviderInstanceCalls, 1);
    expect(fake.createdDriver, 'acp');
    expect(fake.createdDisplayName, 'My Local Agent');
    expect(fake.createdCommandPath, 'hermes-agent');
    expect(fake.createdCommandArgs, [
      '--system prompt',
      'value with spaces  ',
      '--acp',
    ]);
    expect(fake.createdEnvironment, [
      {'name': 'AGENT_TOKEN', 'sensitive': true, 'value': 'secret value'},
    ]);
    expect(fake.createdCustomModels, [
      {
        'id': 'local model',
        'label': 'Local Model',
        'cost_tier': 'free',
        'family': 'local',
        'cost_summary': 'local pricing',
        'max_context_tokens': 64000,
        'max_output_tokens': 8192,
        'is_new': true,
        'is_beta': true,
        'default_reasoning_effort': 'medium',
        'supported_reasoning_efforts': ['low', 'medium', 'high'],
      },
    ]);
    expect(fake.createdIcon, 'robot');
    expect(fake.createdAccentColor, '#8e24aa');
    expect(fake.createdEnabled, isTrue);
  });

  testWidgets('Provider driver schema controls instance editor fields', (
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
      providers: [
        ProviderInfo(id: 'devin-cli', name: 'Devin CLI', commandPath: 'devin'),
      ],
      providerDrivers: const [
        ProviderDriverInfo(
          id: 'acp',
          name: 'Custom ACP',
          configSchema: [
            ProviderDriverField(
              key: 'commandPath',
              label: 'Executable',
              required: true,
            ),
          ],
        ),
      ],
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();
    state.setSettingsTopicIndex(1);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add_provider_instance')));
    await tester.pumpAndSettle();

    final dialog = find.byType(AlertDialog);
    expect(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(TextFormField, 'Command'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(TextFormField, 'Arguments'),
      ),
      findsNothing,
    );
    expect(find.text('Custom models'), findsNothing);

    await tester.ensureVisible(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(FilledButton, 'Save'),
      ),
    );
    await tester.tap(
      find.descendant(
        of: dialog,
        matching: find.widgetWithText(FilledButton, 'Save'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Required'), findsWidgets);
  });

  testWidgets('Provider instance controls toggle edit and delete', (
    tester,
  ) async {
    final fake = _FakeApiService();
    final state = AppState.test(
      api: fake,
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
        ProviderInfo(
          id: 'my-agent',
          name: 'My Agent',
          driver: 'acp',
          commandPath: 'agent',
        ),
      ],
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();
    state.setSettingsTopicIndex(1);
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const Key('provider_instance_enabled_my-agent')),
    );
    await tester.pumpAndSettle();
    expect(fake.savedInstanceEnabled, isFalse);

    await tester.tap(find.byKey(const Key('provider_instance_edit_my-agent')));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const Key('provider_instance_delete_my-agent')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Delete'),
      ),
    );
    await tester.pumpAndSettle();
    expect(fake.deletedProviderInstanceId, 'my-agent');
  });

  testWidgets('Provider instance management is hidden for non-owners', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final state = AppState.test(
      api: _FakeApiService(),
      user: User(
        id: 2,
        username: 'alice',
        role: 'user',
        totpEnabled: false,
        isOwner: false,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
      providers: [
        ProviderInfo(
          id: 'my-agent',
          name: 'My Agent',
          driver: 'acp',
          commandPath: 'agent',
        ),
      ],
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();
    state.setSettingsTopicIndex(1);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('add_provider_instance')), findsNothing);
    expect(
      find.byKey(const Key('provider_instance_edit_my-agent')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('provider_instance_delete_my-agent')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('provider_instance_test_my-agent')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('provider_instance_enabled_my-agent')),
      findsNothing,
    );
  });

  testWidgets(
    'Settings refresh keeps the configured provider version when the list is empty',
    (tester) async {
      final api = _FakeApiService()
        ..providerVersionToReturn = const ProviderVersion(
          providerId: 'devin-cli',
          providerName: 'Devin CLI',
          installedVersion: '3000.6.14',
          latestVersion: '3000.6.14',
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
      );

      await tester.pumpWidget(_buildWithState(state));
      await tester.pumpAndSettle();

      state.setSettingsTopicIndex(1);
      await tester.pumpAndSettle();

      expect(api.providerVersionArgs, [null]);
      expect(
        state.providerVersionFor('devin-cli')?.installedVersion,
        '3000.6.14',
      );
      expect(find.text('No providers configured'), findsOneWidget);
    },
  );

  testWidgets('Manage section appears for owners', (tester) async {
    final fake = _FakeApiService();
    final state = AppState.test(
      api: fake,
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

    state.setSettingsTopicIndex(5);
    await tester.pumpAndSettle();

    expect(find.text('Manage'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Create user'), findsOneWidget);
    expect(find.text('owner'), findsWidgets);
  });

  testWidgets('Manage section is hidden for non-owners', (tester) async {
    final fake = _FakeApiService();
    final state = AppState.test(
      api: fake,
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

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    expect(find.text('Manage'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Create user'), findsNothing);
  });

  testWidgets('Creating a user adds it to the accounts list', (tester) async {
    final fake = _FakeApiService();
    final state = AppState.test(
      api: fake,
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

    state.setSettingsTopicIndex(5);
    await tester.pumpAndSettle();

    final openButton = find.widgetWithText(FilledButton, 'Create user');
    await tester.tap(openButton);
    await tester.pumpAndSettle();

    final usernameField = find.widgetWithText(TextField, 'Username');
    final passwordField = find.widgetWithText(TextField, 'Password');
    expect(usernameField, findsOneWidget);
    expect(passwordField, findsOneWidget);

    await tester.enterText(usernameField, 'alice');
    await tester.enterText(passwordField, 'password1234');

    final createButton = find.widgetWithText(FilledButton, 'Create');
    await tester.tap(createButton);
    await tester.pumpAndSettle();

    expect(fake.createUserCalls, 1);
    expect(find.text('alice'), findsOneWidget);
  });

  testWidgets('Failed user creation keeps the dialog open with the error', (
    tester,
  ) async {
    final fake = _FakeApiService()
      ..createUserError = Exception('username already exists');
    final state = AppState.test(
      api: fake,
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

    state.setSettingsTopicIndex(5);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Create user'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'Username'), 'alice');
    await tester.enterText(
      find.widgetWithText(TextField, 'Password'),
      'password1234',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await tester.pumpAndSettle();

    // The dialog must stay open so the user can retry; the error renders
    // inline instead of only flashing by in globalError.
    expect(find.widgetWithText(TextField, 'Username'), findsOneWidget);
    expect(find.textContaining('username already exists'), findsOneWidget);
  });

  testWidgets('Owner resets a user password from the accounts list', (
    tester,
  ) async {
    final users = [
      User(
        id: 1,
        username: 'owner',
        role: 'user',
        totpEnabled: false,
        isOwner: true,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
      User(
        id: 2,
        username: 'alice',
        role: 'user',
        totpEnabled: false,
        isOwner: false,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
    ];
    final fake = _FakeApiService(users: users);
    final state = AppState.test(api: fake, user: users[0], users: users);

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    state.setSettingsTopicIndex(5);
    await tester.pumpAndSettle();

    // Owner rows offer no reset button.
    final resetButtons = find.byIcon(Icons.password_outlined);
    expect(resetButtons, findsOneWidget);

    await tester.tap(resetButtons);
    await tester.pumpAndSettle();

    expect(find.text('Reset password'), findsOneWidget);
    final passwordField = find.widgetWithText(TextField, 'New password');
    await tester.enterText(passwordField, 'fresh-password-1');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(fake.resetPasswordCalls, 1);
    expect(fake.resetPasswordUserId, 2);
    expect(fake.resetPasswordValue, 'fresh-password-1');
  });

  testWidgets('Account section offers a change password dialog', (
    tester,
  ) async {
    final servers = MultiServerState();
    servers.addTestConnection(
      ServerProfile(
        id: 'remote',
        label: 'Remote',
        baseUrl: 'http://remote',
        token: 'token',
        username: 'alice',
        createdAt: DateTime.now().toUtc(),
        isPrimary: true,
      ),
      _FakeApiService(),
    );
    final state = AppState.test(
      multiServerState: servers,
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

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    state.setSettingsTopicIndex(0);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(OutlinedButton, 'Change password'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextField, 'Current password'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'New password'), findsOneWidget);
    expect(
      find.widgetWithText(TextField, 'Confirm new password'),
      findsOneWidget,
    );
  });

  testWidgets('Change password row is hidden on the local profile', (
    tester,
  ) async {
    final servers = MultiServerState();
    servers.addTestConnection(
      ServerProfile(
        id: 'local',
        label: 'This device',
        baseUrl: 'http://localhost',
        token: 'token',
        username: 'local',
        createdAt: DateTime.now().toUtc(),
        isPrimary: true,
        isLocal: true,
      ),
      _FakeApiService(),
    );
    final state = AppState.test(
      multiServerState: servers,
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
    await tester.pumpAndSettle();

    state.setSettingsTopicIndex(0);
    await tester.pumpAndSettle();

    expect(find.text('Change password'), findsNothing);
  });

  testWidgets('Settings topic index clamps out of bounds', (tester) async {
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
      settingsTopicIndex: 10,
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    // Without a server the page falls back to the Servers section.
    expect(find.text('Servers'), findsOneWidget);
  });

  testWidgets('Settings redirects to Servers when no server is configured', (
    tester,
  ) async {
    final state = AppState.test(settingsTopicIndex: 0);

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    // Account (index 0) is unavailable without a server, so the page falls
    // back to the Servers section.
    expect(find.text('No servers configured.'), findsOneWidget);

    // Personalization and About stay reachable without a server.
    state.setSettingsTopicIndex(2);
    await tester.pumpAndSettle();
    expect(find.text('Theme'), findsOneWidget);

    state.setSettingsTopicIndex(4);
    await tester.pumpAndSettle();
    expect(find.text('About'), findsWidgets);
  });

  testWidgets('Servers section toggles computer use', (tester) async {
    final api = _FakeApiService();
    final state = AppState.test(
      api: api,
      settingsTopicIndex: 7,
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

    final toggle = find.byKey(const Key('computer_use_toggle'));
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    expect(find.text('Computer use'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);

    await tester.tap(toggle);
    await tester.pumpAndSettle();

    expect(api.setComputerUseCalls, 1);
    expect(api.computerUseValue, isFalse);
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
  });

  testWidgets('Personalization tab has theme selector', (tester) async {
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

    state.setSettingsTopicIndex(2);
    await tester.pumpAndSettle();

    expect(find.text('Theme'), findsOneWidget);
    // The dropdown shows the active choice (System by default) and exposes
    // the rest of the built-in themes when opened. The language selector
    // shows a second "System", so scope to the theme row's copy.
    expect(find.text('System'), findsNWidgets(2));

    await tester.tap(find.text('System').first);
    await tester.pumpAndSettle();

    expect(find.text('Light'), findsOneWidget);
    expect(find.text('Dark'), findsOneWidget);
    expect(find.text('OLED'), findsOneWidget);
  });

  testWidgets('Theme dropdown updates the active theme', (tester) async {
    SharedPreferences.setMockInitialValues({});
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

    state.setSettingsTopicIndex(2);
    await tester.pumpAndSettle();

    // Two "System" labels are on screen (theme and language); the theme
    // selector's copy comes first.
    await tester.tap(find.text('System').first);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Light').last);
    await tester.pumpAndSettle();

    final provider = Provider.of<ThemeProvider>(
      tester.element(find.byType(SettingsPage)),
      listen: false,
    );
    expect(provider.choice, isA<BuiltInThemeChoice>());
    expect((provider.choice as BuiltInThemeChoice).id, BuiltInThemes.lightId);
    // The closed dropdown now reflects the newly selected theme.
    expect(find.text('Light'), findsOneWidget);
  });

  testWidgets('Personalization tab has language selector', (tester) async {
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

    state.setSettingsTopicIndex(2);
    await tester.pumpAndSettle();

    expect(find.text('Language'), findsOneWidget);
    // Language defaults to following the system locale.
    expect(state.language, 'system');
    expect(find.text('System'), findsWidgets);

    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is DropdownButton<String> && w.value == state.language,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('English').last);
    await tester.pumpAndSettle();
    expect(state.language, 'en');
    expect(state.locale, const Locale('en'));
  });

  testWidgets('Language selector can switch to Simplified Chinese', (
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

    state.setSettingsTopicIndex(2);
    await tester.pumpAndSettle();

    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is DropdownButton<String> && w.value == state.language,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simplified Chinese'));
    await tester.pumpAndSettle();
    expect(state.language, 'zh');
    expect(state.locale, const Locale('zh'));
  });

  testWidgets('Language selector can switch back to System', (tester) async {
    final state = AppState.test(
      locale: const Locale('zh'),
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

    state.setSettingsTopicIndex(2);
    await tester.pumpAndSettle();

    expect(state.language, 'zh');

    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is DropdownButton<String> && w.value == state.language,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('系统').last);
    await tester.pumpAndSettle();
    expect(state.language, 'system');
  });

  testWidgets('Personalization tab renders in Simplified Chinese', (
    tester,
  ) async {
    final state = AppState.test(
      locale: const Locale('zh'),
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

    state.setSettingsTopicIndex(2);
    await tester.pumpAndSettle();

    expect(find.text('语言'), findsOneWidget);
    expect(find.text('简体中文'), findsOneWidget);
    expect(find.text('默认权限级别'), findsOneWidget);
    expect(find.text('应用于新会话'), findsOneWidget);
  });

  testWidgets('Notification hint offers Allow when permission is default', (
    tester,
  ) async {
    final fake = _FakeNotifications(
      permission: 'default',
      permissionAfterEnable: 'granted',
    );
    final state = AppState.test(
      notifications: fake,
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

    state.setSettingsTopicIndex(2);
    await tester.pumpAndSettle();

    expect(
      find.text('Notifications are on but need your permission to appear.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Allow'));
    await tester.pumpAndSettle();
    expect(fake.enableCalls, 1);
    // Permission granted during the request — the hint must go away.
    expect(
      find.text('Notifications are on but need your permission to appear.'),
      findsNothing,
    );
  });

  testWidgets('Notification hint hides Allow when notifications are off', (
    tester,
  ) async {
    final fake = _FakeNotifications(enabled: false, permission: 'default');
    final state = AppState.test(
      notifications: fake,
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

    state.setSettingsTopicIndex(2);
    await tester.pumpAndSettle();

    expect(
      find.text('Notifications are on but need your permission to appear.'),
      findsNothing,
    );
  });

  testWidgets('Notification hint warns when permission is denied', (
    tester,
  ) async {
    final fake = _FakeNotifications(permission: 'denied');
    final state = AppState.test(
      notifications: fake,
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

    state.setSettingsTopicIndex(2);
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Notifications are blocked. Allow them in your browser or system '
        'settings to enable them.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Personalization tab sets the default permission level', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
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
    addTearDown(state.dispose);

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    state.setSettingsTopicIndex(2);
    await tester.pumpAndSettle();

    expect(find.text('Default permission level'), findsOneWidget);
    expect(find.text('Ask every time'), findsOneWidget);

    await tester.tap(find.text('Ask every time'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Smart confirm').last);
    await tester.pumpAndSettle();

    expect(state.defaultPermission, 'smart');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('devinorium_selected_permission'), 'smart');
  });

  testWidgets('Default permission dropdown does not touch the active thread', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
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
      selectedPermission: 'bypass',
    );
    addTearDown(state.dispose);

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    state.setSettingsTopicIndex(2);
    await tester.pumpAndSettle();

    // The dropdown shows the default, not the active thread's mode.
    expect(find.text('Ask every time'), findsOneWidget);
    expect(find.text('Auto-run'), findsNothing);

    await tester.tap(find.text('Ask every time'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm edits').last);
    await tester.pumpAndSettle();

    expect(state.defaultPermission, 'accept-edits');
    expect(state.selectedPermission, 'bypass');
  });

  testWidgets('Git section lists GitLab and GitHub', (tester) async {
    final fake = _FakeApiService();
    final state = AppState.test(
      api: fake,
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

    state.setSettingsTopicIndex(3);
    await tester.pumpAndSettle();

    expect(find.text('Git'), findsOneWidget);
    expect(find.text('GitLab'), findsOneWidget);
    expect(find.text('GitHub'), findsOneWidget);
    expect(find.text('GitHub CLI (gh) is not installed'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
  });

  testWidgets('Git section shows provider icons', (tester) async {
    final fake = _FakeApiService();
    final state = AppState.test(
      api: fake,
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

    state.setSettingsTopicIndex(3);
    await tester.pumpAndSettle();

    expect(find.byType(GitLabIcon), findsOneWidget);
    expect(find.byType(GitHubIcon), findsOneWidget);
    expect(find.byType(SvgPicture), findsNWidgets(2));
  });

  testWidgets('Git section uses a tile per provider', (tester) async {
    final fake = _FakeApiService();
    final state = AppState.test(
      api: fake,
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

    state.setSettingsTopicIndex(3);
    await tester.pumpAndSettle();

    expect(find.byType(GitProviderTile), findsNWidgets(2));
  });

  testWidgets('Git section shows Disconnect when GitLab is connected', (
    tester,
  ) async {
    final fake = _FakeApiService(
      gitConnections: const [
        GitConnection(
          id: 'gitlab',
          name: 'GitLab',
          enabled: true,
          authed: true,
          account: 'owner',
        ),
        GitConnection(id: 'github', name: 'GitHub'),
      ],
    );
    final state = AppState.test(
      api: fake,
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

    state.setSettingsTopicIndex(3);
    await tester.pumpAndSettle();

    expect(find.text('Disconnect'), findsOneWidget);
    expect(find.text('Connect'), findsNothing);
    expect(find.text('Connected as owner'), findsOneWidget);
  });

  testWidgets(
    'Git section shows not installed hint when GitLab is unavailable',
    (tester) async {
      final fake = _FakeApiService(
        gitConnections: const [
          GitConnection(id: 'gitlab', name: 'GitLab'),
          GitConnection(id: 'github', name: 'GitHub'),
        ],
      );
      final state = AppState.test(
        api: fake,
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

      state.setSettingsTopicIndex(3);
      await tester.pumpAndSettle();

      expect(find.text('GitLab CLI (glab) is not installed'), findsOneWidget);
      expect(find.text('Connect'), findsNothing);
    },
  );

  testWidgets('Git section falls back to a generic row for unknown providers', (
    tester,
  ) async {
    final fake = _FakeApiService(
      gitConnections: const [GitConnection(id: 'bitbucket', name: 'Bitbucket')],
    );
    final state = AppState.test(
      api: fake,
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

    state.setSettingsTopicIndex(3);
    await tester.pumpAndSettle();

    expect(find.text('Bitbucket'), findsOneWidget);
    expect(find.text('Not connected'), findsOneWidget);
    expect(find.byType(GitProviderTile), findsOneWidget);
  });

  testWidgets('Directories section loads current value for owners', (
    tester,
  ) async {
    final fake = _FakeApiService()..cloneRootToReturn = '/srv/clones';
    final state = AppState.test(
      api: fake,
      user: User(
        id: 1,
        username: 'owner',
        role: 'user',
        totpEnabled: false,
        isOwner: true,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
      cloneRoot: '/srv/clones',
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    state.setSettingsTopicIndex(4);
    await tester.pumpAndSettle();

    expect(find.text('Clone root'), findsOneWidget);
    expect(
      find.text('Directory where cloned repositories are placed.'),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsNWidgets(7));
    expect(state.cloneRoot, '/srv/clones');
    expect(find.widgetWithText(FilledButton, 'Save'), findsNWidgets(3));
    expect(find.text('Worktree cleanup'), findsOneWidget);
    expect(fake.getCloneRootCalls, greaterThan(0));
  });

  testWidgets('Worktree cleanup settings load and save for owners', (
    tester,
  ) async {
    final fake = _FakeApiService();
    final state = AppState.test(
      api: fake,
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

    state.setSettingsTopicIndex(4);
    await tester.pumpAndSettle();

    expect(find.text('Worktree cleanup'), findsOneWidget);
    expect(fake.getWorktreeCleanupSettingsCalls, greaterThan(0));

    await tester.enterText(
      find.widgetWithText(TextField, 'Days after merge'),
      '2',
    );
    await tester.enterText(find.widgetWithText(TextField, 'Idle days'), '12');
    final save = find.byKey(const Key('worktree_cleanup_save'));
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(fake.savedWorktreeCleanupSettings?.mergeGraceDays, 2);
    expect(fake.savedWorktreeCleanupSettings?.idleDays, 12);
    expect(fake.savedWorktreeCleanupSettings?.diskThresholdPercent, 90);
  });

  testWidgets('Worktree cleanup settings stay hidden for non-owners', (
    tester,
  ) async {
    final fake = _FakeApiService();
    final state = AppState.test(
      api: fake,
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

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    state.setSettingsTopicIndex(3);
    await tester.pumpAndSettle();

    expect(find.text('Clone root'), findsOneWidget);
    expect(find.text('Worktree cleanup'), findsNothing);
    expect(fake.getWorktreeCleanupSettingsCalls, 0);
  });

  testWidgets('Clone root section is read-only for non-owners', (tester) async {
    final fake = _FakeApiService()..cloneRootToReturn = '/srv/clones';
    final state = AppState.test(
      api: fake,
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

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    // Non-owner topic list: account, providers, personalization,
    // directories, about, servers, usage.
    state.setSettingsTopicIndex(3);
    await tester.pumpAndSettle();

    expect(find.text('Clone root'), findsOneWidget);
    expect(find.text('/srv/clones'), findsOneWidget);
    expect(
      find.text('Only the owner can change the clone root.'),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Save'), findsNothing);
  });

  testWidgets('Clone root save propagates to the API and updates state', (
    tester,
  ) async {
    final fake = _FakeApiService();
    final state = AppState.test(
      api: fake,
      user: User(
        id: 1,
        username: 'owner',
        role: 'user',
        totpEnabled: false,
        isOwner: true,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
      cloneRoot: '/old',
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    state.setSettingsTopicIndex(4);
    await tester.pumpAndSettle();

    final field = find.byType(TextField).first;
    expect(field, findsOneWidget);

    await tester.enterText(field, '/new/clones');
    await tester.tap(find.widgetWithText(FilledButton, 'Save').first);
    await tester.pumpAndSettle();

    expect(fake.setCloneRootCalls, 1);
    expect(fake.savedCloneRoot, '/new/clones');
    expect(state.cloneRoot, '/new/clones');
  });

  testWidgets('Clone root save shows an error on failure', (tester) async {
    final fake = _FakeApiService()
      ..cloneRootError = Exception('path must be absolute');
    final state = AppState.test(
      api: fake,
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

    state.setSettingsTopicIndex(4);
    await tester.pumpAndSettle();

    final field = find.byType(TextField).first;
    await tester.enterText(field, 'relative');
    await tester.tap(find.widgetWithText(FilledButton, 'Save').first);
    await tester.pumpAndSettle();

    expect(state.globalError, contains('path must be absolute'));
    expect(find.textContaining('path must be absolute'), findsOneWidget);
  });

  testWidgets('Clone root field resets when the active server changes', (
    tester,
  ) async {
    final fake = _FakeApiService()..cloneRootToReturn = '/srv/clones';
    final state = AppState.test(
      api: fake,
      user: User(
        id: 1,
        username: 'owner',
        role: 'user',
        totpEnabled: false,
        isOwner: true,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
      cloneRoot: '/srv/clones',
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    state.setSettingsTopicIndex(4);
    await tester.pumpAndSettle();

    final field = find.byType(TextField).first;
    expect(tester.widget<TextField>(field).controller!.text, '/srv/clones');

    // The new server reports no clone root; the old value must not leak
    // into the field (or get saved to the new server by accident).
    state.multiServerState.addTestConnection(
      ServerProfile(
        id: 'other',
        label: 'other',
        baseUrl: 'http://other',
        token: 'token',
        username: 'owner',
        createdAt: DateTime.now().toUtc(),
      ),
      _FakeApiService(),
    );
    await state.loadCloneRoot();
    await tester.pumpAndSettle();

    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
  });

  testWidgets('Directories section shows a save error only once', (
    tester,
  ) async {
    final fake = _FakeApiService()
      ..cloneRootError = Exception('path must be absolute');
    final state = AppState.test(
      api: fake,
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

    state.setSettingsTopicIndex(4);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'relative');
    await tester.tap(find.widgetWithText(FilledButton, 'Save').first);
    await tester.pumpAndSettle();

    // Rebuilding the sibling card must not duplicate the shared error.
    await tester.enterText(find.byType(TextField).last, '/srv/worktrees');
    await tester.pumpAndSettle();

    expect(find.textContaining('path must be absolute'), findsOneWidget);
  });

  testWidgets('Clone root browse opens folder picker', (tester) async {
    final fake = _FakeApiService();
    final state = AppState.test(
      api: fake,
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

    state.setSettingsTopicIndex(4);
    await tester.pumpAndSettle();

    final browse = find.byTooltip('Browse...').first;
    expect(browse, findsOneWidget);
    await tester.tap(browse);
    await tester.pumpAndSettle();

    expect(find.text('Select current folder'), findsOneWidget);
  });

  testWidgets('Worktree root section loads current value for owners', (
    tester,
  ) async {
    final fake = _FakeApiService()..worktreeRootToReturn = '/srv/worktrees';
    final state = AppState.test(
      api: fake,
      user: User(
        id: 1,
        username: 'owner',
        role: 'user',
        totpEnabled: false,
        isOwner: true,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
      worktreeRoot: '/srv/worktrees',
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    // Owner topic list: account, providers, personalization, git,
    // directories, manage, about, servers, usage, audit.
    state.setSettingsTopicIndex(4);
    await tester.pumpAndSettle();

    expect(find.text('Worktree root'), findsOneWidget);
    expect(
      find.text(
        'Parent directory where worktrees are created. Defaults to the home '
        'directory.',
      ),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsNWidgets(7));
    expect(find.widgetWithText(FilledButton, 'Save'), findsNWidgets(3));
    expect(find.byTooltip('Browse...'), findsNWidgets(3));
    expect(state.worktreeRoot, '/srv/worktrees');
    expect(fake.getWorktreeRootCalls, greaterThan(0));
  });

  testWidgets('Worktree root section is read-only for non-owners', (
    tester,
  ) async {
    final fake = _FakeApiService()..worktreeRootToReturn = '/srv/worktrees';
    final state = AppState.test(
      api: fake,
      user: User(
        id: 2,
        username: 'member',
        role: 'user',
        totpEnabled: false,
        isOwner: false,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
      worktreeRoot: '/srv/worktrees',
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    // Non-owner topic list: account, providers, personalization,
    // directories, about, servers, usage.
    state.setSettingsTopicIndex(3);
    await tester.pumpAndSettle();

    expect(find.text('/srv/worktrees'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Save'), findsNothing);
    expect(
      find.text('Only the owner can change the worktree root.'),
      findsOneWidget,
    );
  });

  testWidgets('Worktree root save propagates to the API and updates state', (
    tester,
  ) async {
    final fake = _FakeApiService();
    final state = AppState.test(
      api: fake,
      user: User(
        id: 1,
        username: 'owner',
        role: 'user',
        totpEnabled: false,
        isOwner: true,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
      worktreeRoot: '/old/worktrees',
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    state.setSettingsTopicIndex(4);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(1), '/srv/new-worktrees');
    await tester.tap(find.widgetWithText(FilledButton, 'Save').at(1));
    await tester.pumpAndSettle();

    expect(fake.setWorktreeRootCalls, 1);
    expect(fake.savedWorktreeRoot, '/srv/new-worktrees');
    expect(state.worktreeRoot, '/srv/new-worktrees');
    expect(state.globalError, isEmpty);
  });

  testWidgets('Worktree root browse opens folder picker with custom title', (
    tester,
  ) async {
    final fake = _FakeApiService();
    final state = AppState.test(
      api: fake,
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

    state.setSettingsTopicIndex(4);
    await tester.pumpAndSettle();

    final browse = find.byTooltip('Browse...').at(1);
    expect(browse, findsOneWidget);
    await tester.tap(browse);
    await tester.pumpAndSettle();

    // The dialog is titled after the worktree root setting, not clone root.
    expect(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('Worktree root'),
      ),
      findsOneWidget,
    );
    expect(find.text('Select current folder'), findsOneWidget);
  });

  testWidgets('Project root save propagates to the API and updates state', (
    tester,
  ) async {
    final fake = _FakeApiService();
    final state = AppState.test(
      api: fake,
      user: User(
        id: 1,
        username: 'owner',
        role: 'user',
        totpEnabled: false,
        isOwner: true,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
      projectRoot: '/old/projects',
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    state.setSettingsTopicIndex(4);
    await tester.pumpAndSettle();

    expect(find.text('Project root'), findsOneWidget);
    expect(
      find.text(
        'Parent directory where new project folders are created. Defaults to '
        'the home directory.',
      ),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField).at(2), '/srv/new-projects');
    final save = find.widgetWithText(FilledButton, 'Save').at(2);
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(fake.setProjectRootCalls, 1);
    expect(fake.savedProjectRoot, '/srv/new-projects');
    expect(state.projectRoot, '/srv/new-projects');
    expect(state.globalError, isEmpty);
  });

  testWidgets('Project root browse opens folder picker with custom title', (
    tester,
  ) async {
    final fake = _FakeApiService();
    final state = AppState.test(
      api: fake,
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

    state.setSettingsTopicIndex(4);
    await tester.pumpAndSettle();

    final browse = find.byTooltip('Browse...').at(2);
    expect(browse, findsOneWidget);
    await tester.ensureVisible(browse);
    await tester.pumpAndSettle();
    await tester.tap(browse);
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.text('Project root'),
      ),
      findsOneWidget,
    );
    expect(find.text('Select current folder'), findsOneWidget);
  });

  testWidgets('Project root section is read-only for non-owners', (
    tester,
  ) async {
    final fake = _FakeApiService()..projectRootToReturn = '/srv/projects';
    final state = AppState.test(
      api: fake,
      user: User(
        id: 2,
        username: 'member',
        role: 'user',
        totpEnabled: false,
        isOwner: false,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
      projectRoot: '/srv/projects',
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    // Non-owner topic list: account, providers, personalization,
    // directories, about, servers, usage.
    state.setSettingsTopicIndex(3);
    await tester.pumpAndSettle();

    expect(find.text('/srv/projects'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(
      find.text('Only the owner can change the project root.'),
      findsOneWidget,
    );
  });

  testWidgets('app bar title is left aligned and ellipsized', (tester) async {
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

    final appBar = tester.widget<AppBar>(find.byType(AppBar));
    expect(appBar.centerTitle, isFalse);

    final titleText = tester.widget<Text>(
      find.descendant(of: find.byType(AppBar), matching: find.text('Settings')),
    );
    expect(titleText.maxLines, 1);
    expect(titleText.overflow, TextOverflow.ellipsis);
  });

  testWidgets('About section shows app name, version, license and links', (
    tester,
  ) async {
    final state = AppState.test(
      api: _FakeApiService(),
      settingsTopicIndex: 6,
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

    expect(find.text('About'), findsOneWidget);
    expect(find.text('Bring your agents anywhere'), findsOneWidget);
    expect(find.text('App name'), findsOneWidget);
    expect(find.text('Devinorium'), findsOneWidget);
    expect(find.text('Version'), findsOneWidget);
    expect(find.text('0.21.0'), findsOneWidget);
    expect(find.text('License'), findsOneWidget);
    expect(find.text('AGPL-3.0-only'), findsOneWidget);
    expect(find.text('Source code'), findsOneWidget);
    expect(find.text('Support'), findsOneWidget);
    expect(find.text('Privacy policy'), findsOneWidget);
    expect(
      find.text('https://gitlab.com/HttpAnimations/devinorium'),
      findsOneWidget,
    );
    expect(
      find.text('https://gitlab.com/HttpAnimations/devinorium/-/work_items'),
      findsOneWidget,
    );
    expect(
      find.text(
        'https://gitlab.com/HttpAnimations/devinorium/-/blob/main/privacy_policy.md',
      ),
      findsOneWidget,
    );
  });

  testWidgets('About section is available for non-owners', (tester) async {
    final state = AppState.test(
      api: _FakeApiService(),
      settingsTopicIndex: 4,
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

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    expect(find.text('About'), findsOneWidget);
    expect(find.text('AGPL-3.0-only'), findsOneWidget);
  });

  testWidgets('About section shows loading while package info loads', (
    tester,
  ) async {
    final state = _FakeAppState.test(
      settingsTopicIndex: 6,
      user: User(
        id: 1,
        username: 'owner',
        role: 'user',
        totpEnabled: false,
        isOwner: true,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
      packageInfoFuture: Future.delayed(
        const Duration(seconds: 1),
        () => PackageInfo(
          appName: 'Devinorium',
          packageName: 'devinorium_frontend',
          version: '0.21.0',
          buildNumber: '25',
          buildSignature: '',
        ),
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pump();

    expect(find.text('Loading…'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));

    expect(find.text('0.21.0'), findsOneWidget);
  });

  testWidgets('About section falls back when version is empty', (tester) async {
    final state = _FakeAppState.test(
      settingsTopicIndex: 6,
      user: User(
        id: 1,
        username: 'owner',
        role: 'user',
        totpEnabled: false,
        isOwner: true,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
      packageInfoFuture: Future.value(
        PackageInfo(
          appName: 'Devinorium',
          packageName: 'devinorium_frontend',
          version: '',
          buildNumber: '25',
          buildSignature: '',
        ),
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    expect(find.text('—'), findsOneWidget);
  });

  testWidgets('About section shows error when package info fails', (
    tester,
  ) async {
    final state = _FakeAppState.test(
      settingsTopicIndex: 6,
      user: User(
        id: 1,
        username: 'owner',
        role: 'user',
        totpEnabled: false,
        isOwner: true,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
      packageInfoFuture: Future<PackageInfo>.delayed(
        const Duration(seconds: 1),
        () => throw Exception('package info failed'),
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pump();

    expect(find.text('Loading…'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Error'), findsOneWidget);
  });

  testWidgets('About section opens source code and support links', (
    tester,
  ) async {
    final launched = <String>[];
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'canLaunch':
              return true;
            case 'launch':
              final args = call.arguments as Map<dynamic, dynamic>;
              launched.add(args['url'] as String);
              return true;
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      launched.clear();
    });

    final state = _FakeAppState.test(
      settingsTopicIndex: 6,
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

    await tester.tap(find.text('Source code'));
    await tester.pumpAndSettle();

    expect(launched, contains('https://gitlab.com/HttpAnimations/devinorium'));

    await tester.tap(find.text('Support'));
    await tester.pumpAndSettle();

    expect(
      launched,
      contains('https://gitlab.com/HttpAnimations/devinorium/-/work_items'),
    );
  });

  testWidgets('About section opens the privacy policy link', (tester) async {
    final launched = <String>[];
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'canLaunch':
              return true;
            case 'launch':
              final args = call.arguments as Map<dynamic, dynamic>;
              launched.add(args['url'] as String);
              return true;
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      launched.clear();
    });

    final state = _FakeAppState.test(
      settingsTopicIndex: 6,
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

    await tester.ensureVisible(find.text('Privacy policy'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Privacy policy'));
    await tester.pumpAndSettle();

    expect(
      launched,
      contains(
        'https://gitlab.com/HttpAnimations/devinorium/-/blob/main/privacy_policy.md',
      ),
    );
  });

  testWidgets('About section shows the current version', (tester) async {
    final state = _FakeAppState.test(
      settingsTopicIndex: 6,
      user: User(
        id: 1,
        username: 'owner',
        role: 'user',
        totpEnabled: false,
        isOwner: true,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
      packageInfoFuture: Future.value(
        PackageInfo(
          appName: 'Devinorium',
          packageName: 'devinorium_frontend',
          version: '0.40.2',
          buildNumber: '51',
          buildSignature: '',
        ),
      ),
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    expect(find.text('0.40.2'), findsOneWidget);
  });

  testWidgets(
    'About section shows an update chip when a newer release exists',
    (tester) async {
      final checker = _FakeVersionChecker(
        AppUpdate(
          latestVersion: '0.40.3',
          updateAvailable: true,
          releaseUrl: '${VersionChecker.releasesUrl}/v0.40.3',
        ),
      );
      final state = _FakeAppState.test(
        settingsTopicIndex: 6,
        user: User(
          id: 1,
          username: 'owner',
          role: 'user',
          totpEnabled: false,
          isOwner: true,
          providerId: 'devin-cli',
          providerCommand: 'devin',
        ),
        packageInfoFuture: Future.value(
          PackageInfo(
            appName: 'Devinorium',
            packageName: 'devinorium_frontend',
            version: '0.40.2',
            buildNumber: '51',
            buildSignature: '',
          ),
        ),
        versionChecker: checker,
      );

      await tester.pumpWidget(_buildWithState(state));
      await tester.pumpAndSettle();

      expect(find.text('Update available: 0.40.3'), findsNothing);
      expect(checker.calls, 0);

      await tester.tap(find.text('Check for updates'));
      await tester.pumpAndSettle();

      expect(checker.calls, 1);
      expect(find.text('Update available: 0.40.3'), findsOneWidget);
    },
  );

  testWidgets('About section reports up to date when no update is found', (
    tester,
  ) async {
    final checker = _FakeVersionChecker(
      AppUpdate(releaseUrl: VersionChecker.releasesUrl),
    );
    final state = _FakeAppState.test(
      settingsTopicIndex: 6,
      user: User(
        id: 1,
        username: 'owner',
        role: 'user',
        totpEnabled: false,
        isOwner: true,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
      versionChecker: checker,
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Check for updates'));
    await tester.pumpAndSettle();

    expect(checker.calls, 1);
    expect(find.text('You are on the latest version'), findsOneWidget);
    expect(find.textContaining('Update available'), findsNothing);
  });

  testWidgets('About section shows an error when the update check fails', (
    tester,
  ) async {
    final checker = _FakeVersionChecker(
      AppUpdate(releaseUrl: VersionChecker.releasesUrl),
    )..error = Exception('offline');
    final state = _FakeAppState.test(
      settingsTopicIndex: 6,
      user: User(
        id: 1,
        username: 'owner',
        role: 'user',
        totpEnabled: false,
        isOwner: true,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
      versionChecker: checker,
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Check for updates'));
    await tester.pumpAndSettle();

    expect(checker.calls, 1);
    expect(find.text('Could not check for updates'), findsOneWidget);
    expect(find.text('You are on the latest version'), findsNothing);
  });

  testWidgets('Check for updates button is disabled while a check runs', (
    tester,
  ) async {
    final checker = _FakeVersionChecker(
      AppUpdate(
        latestVersion: '0.40.3',
        updateAvailable: true,
        releaseUrl: '${VersionChecker.releasesUrl}/v0.40.3',
      ),
    )..gate = Completer<AppUpdate>();
    final state = _FakeAppState.test(
      settingsTopicIndex: 6,
      user: User(
        id: 1,
        username: 'owner',
        role: 'user',
        totpEnabled: false,
        isOwner: true,
        providerId: 'devin-cli',
        providerCommand: 'devin',
      ),
      versionChecker: checker,
    );

    await tester.pumpWidget(_buildWithState(state));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Check for updates'));
    await tester.pump();

    expect(checker.calls, 1);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.tap(find.text('Check for updates'));
    await tester.pump();
    expect(checker.calls, 1);

    checker.gate!.complete(
      AppUpdate(
        latestVersion: '0.40.3',
        updateAvailable: true,
        releaseUrl: '${VersionChecker.releasesUrl}/v0.40.3',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Update available: 0.40.3'), findsOneWidget);
  });

  testWidgets(
    'About section opens the release page when the version row is tapped and an update is available',
    (tester) async {
      final launched = <String>[];
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            switch (call.method) {
              case 'canLaunch':
                return true;
              case 'launch':
                final args = call.arguments as Map<dynamic, dynamic>;
                launched.add(args['url'] as String);
                return true;
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
        launched.clear();
      });

      final state = _FakeAppState.test(
        settingsTopicIndex: 6,
        user: User(
          id: 1,
          username: 'owner',
          role: 'user',
          totpEnabled: false,
          isOwner: true,
          providerId: 'devin-cli',
          providerCommand: 'devin',
        ),
        packageInfoFuture: Future.value(
          PackageInfo(
            appName: 'Devinorium',
            packageName: 'devinorium_frontend',
            version: '0.40.2',
            buildNumber: '51',
            buildSignature: '',
          ),
        ),
        versionChecker: _FakeVersionChecker(
          AppUpdate(
            latestVersion: '0.40.3',
            updateAvailable: true,
            releaseUrl: '${VersionChecker.releasesUrl}/v0.40.3',
          ),
        ),
      );

      await tester.pumpWidget(_buildWithState(state));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Check for updates'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('0.40.2'));
      await tester.pumpAndSettle();

      expect(launched, contains('${VersionChecker.releasesUrl}/v0.40.3'));
    },
  );

  testWidgets('About section opens the releases link', (tester) async {
    final launched = <String>[];
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'canLaunch':
              return true;
            case 'launch':
              final args = call.arguments as Map<dynamic, dynamic>;
              launched.add(args['url'] as String);
              return true;
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      launched.clear();
    });

    final state = _FakeAppState.test(
      settingsTopicIndex: 6,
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

    await tester.ensureVisible(find.text('Releases'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Releases'));
    await tester.pumpAndSettle();

    expect(launched, contains(VersionChecker.releasesUrl));
  });

  testWidgets('About section shows a snackbar when a link fails to open', (
    tester,
  ) async {
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'canLaunch':
              return true;
            case 'launch':
              return false;
          }
          return null;
        });
    xdgOpenRunnerOverride = (exe, args) async => ProcessResult(1, 1, '', '');
    addTearDown(() {
      xdgOpenRunnerOverride = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final state = _FakeAppState.test(
      settingsTopicIndex: 6,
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

    await tester.tap(find.text('Source code'));
    await tester.pumpAndSettle();

    expect(
      find.text('Could not open https://gitlab.com/HttpAnimations/devinorium'),
      findsOneWidget,
    );
  });
}
