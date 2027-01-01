import 'dart:typed_data';

import 'package:devinorium_frontend/api/api_client.dart';
import 'package:devinorium_frontend/api/api_service.dart';
import 'package:devinorium_frontend/generated/l10n/app_localizations.dart';
import 'package:devinorium_frontend/models/models.dart';
import 'package:devinorium_frontend/state/app_state.dart';
import 'package:devinorium_frontend/theme/theme.dart';
import 'package:devinorium_frontend/views/settings/topics.dart';
import 'package:devinorium_frontend/views/settings_page.dart';
import 'package:devinorium_frontend/views/thread_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

User _user(Map<String, dynamic> extra) => User.fromJson({
  'id': 1,
  'username': 'owner',
  'role': 'user',
  'is_owner': true,
  'provider_id': 'devin-cli',
  'provider_command': 'devin',
  ...extra,
});

Widget _settings(AppState state) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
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

Widget _thread(AppState state) => MaterialApp(
  home: ChangeNotifierProvider<AppState>.value(
    value: state,
    child: const ThreadPage(),
  ),
);

ThreadDetail _detail({String isolation = 'host'}) => ThreadDetail(
  thread: Thread(
    id: 't1',
    title: 'Test',
    projectId: 1,
    model: 'm1',
    permissionMode: 'normal',
    isolation: isolation,
    createdAt: '',
    updatedAt: '',
  ),
  messages: const [],
);

class _QuietApi extends ApiService {
  _QuietApi()
    : super(
        client: ApiClient.withClient(
          MockClient((_) async => http.Response('{}', 200)),
        ),
      );

  @override
  Future<ThreadWorkspace?> getThreadWorkspace(String id) async => null;

  @override
  Future<Uint8List?> getThreadWorkspaceDisplay(String id) async => null;
}

void main() {
  test('user json without the key hides isolated workspace support', () {
    final user = _user(const {});
    expect(user.supportsIsolatedWorkspaces, isFalse);
    expect(user.isolatedWorkspacesEnabled, isFalse);
  });

  test('user json with the key exposes isolated workspace support', () {
    final user = _user(const {'isolated_workspaces_enabled': false});
    expect(user.supportsIsolatedWorkspaces, isTrue);
    expect(user.isolatedWorkspacesEnabled, isFalse);
  });

  testWidgets('settings hides the switch when the server omits the key', (
    tester,
  ) async {
    final user = _user(const {});
    final state = AppState.test(user: user);

    await tester.pumpWidget(_settings(state));
    await tester.pumpAndSettle();
    state.setSettingsTopicIndex(
      settingsTopicOrder(true).indexOf(SettingsTopic.personalization),
    );
    await tester.pumpAndSettle();

    expect(user.supportsIsolatedWorkspaces, isFalse);
    expect(find.byKey(const Key('isolated_workspaces_enabled')), findsNothing);
    expect(find.byKey(const Key('default_thread_isolation')), findsNothing);
  });

  testWidgets('settings shows the switch when the server sends the key', (
    tester,
  ) async {
    final user = _user(const {
      'isolated_workspaces_enabled': true,
      'default_thread_isolation': 'isolated',
    });
    final state = AppState.test(user: user);

    await tester.pumpWidget(_settings(state));
    await tester.pumpAndSettle();
    state.setSettingsTopicIndex(
      settingsTopicOrder(true).indexOf(SettingsTopic.personalization),
    );
    await tester.pumpAndSettle();

    expect(user.supportsIsolatedWorkspaces, isTrue);
    expect(find.byKey(const Key('isolated_workspaces_enabled')), findsOneWidget);
    expect(
      tester
          .widget<SwitchListTile>(
            find.byKey(const Key('isolated_workspaces_enabled')),
          )
          .value,
      isTrue,
    );
    expect(find.text('Isolated workspaces'), findsOneWidget);
    expect(find.byKey(const Key('default_thread_isolation')), findsOneWidget);
  });

  testWidgets('composer chip stays hidden for a host thread', (tester) async {
    final state = AppState.test(
      user: _user(const {}),
      activeThreadId: 't1',
      activeThreadDetail: _detail(),
    );

    await tester.pumpWidget(_thread(state));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('thread_isolation')), findsNothing);
    expect(find.byKey(const Key('isolated_workspace_display')), findsNothing);
  });

  testWidgets('composer chip shows when the thread is isolated', (
    tester,
  ) async {
    final state = AppState.test(
      api: _QuietApi(),
      user: _user(const {}),
      activeThreadId: 't1',
      activeThreadDetail: _detail(isolation: 'isolated'),
    );

    await tester.pumpWidget(_thread(state));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('thread_isolation')), findsOneWidget);
    expect(find.text('Isolated'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 800));
  });
}
