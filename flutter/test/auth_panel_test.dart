import 'dart:convert';

import 'package:devinorium_frontend/api/api_client.dart';
import 'package:devinorium_frontend/api/api_service.dart';
import 'package:devinorium_frontend/generated/l10n/app_localizations.dart';
import 'package:devinorium_frontend/generated/l10n/app_localizations_en.dart';
import 'package:devinorium_frontend/models/models.dart';
import 'package:devinorium_frontend/state/app_state.dart';
import 'package:devinorium_frontend/views/auth_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response _json(int status, Object body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

class _AuthMock {
  final loginBodies = <Map<String, dynamic>>[];
  final requests = <String>[];
  bool totpAccount;

  _AuthMock({this.totpAccount = false});

  http.BaseClient get client => MockClient((req) async {
    requests.add(req.url.path);
    if (req.url.path == '/api/auth/login') {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      loginBodies.add(body);
      final username = body['username'] as String? ?? '';
      final responseUsername = username.isEmpty ? 'local' : username;
      if (totpAccount && body['totp'] == null) {
        return _json(200, {
          'ok': false,
          'totp_required': true,
          'username': responseUsername,
        });
      }
      return _json(200, {
        'ok': true,
        'totp_required': false,
        'username': responseUsername,
        'token': 'abc',
      });
    }
    if (req.url.path == '/api/setup/recover-owner') {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      return _json(200, {
        'ok': true,
        'totp_required': false,
        'username': body['username'],
        'token': 'abc',
      });
    }
    if (req.url.path == '/api/auth/me') {
      return _json(200, {
        'id': 1,
        'username': 'owner',
        'role': 'user',
        'is_owner': true,
        'totp_enabled': totpAccount,
        'provider_id': 'devin-cli',
        'provider_command': 'devin',
      });
    }
    if (req.url.path == '/api/setup') {
      return _json(200, {
        'setup_required': false,
        'setup_completed': true,
        'needs_owner_account': false,
      });
    }
    if (req.url.path == '/api/server/version') {
      return _json(200, {'version': '0.1.0'});
    }
    if (req.url.path.endsWith('/events')) {
      return _json(401, {'error': 'unexpected stream'});
    }
    return _json(200, const []);
  });
}

Future<void> _pumpAuth(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 1));
  }
}

Future<AppState> _pumpPanel(
  WidgetTester tester,
  _AuthMock mock, {
  SetupStatus? setupStatus,
}) async {
  SharedPreferences.setMockInitialValues({});
  final state = AppState.test(
    api: ApiService(client: ApiClient.withClient(mock.client)),
    authRequired: true,
    setupStatus: setupStatus,
  );
  addTearDown(() {
    state.stopHealthChecks();
    state.stopGitRefresh();
    state.dispose();
  });

  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: ChangeNotifierProvider<AppState>.value(
        value: state,
        child: const Scaffold(body: AuthPanel()),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return state;
}

void main() {
  testWidgets('AuthPanel signs in without showing a TOTP field', (
    tester,
  ) async {
    final mock = _AuthMock();
    final state = await _pumpPanel(tester, mock);
    final l = AppLocalizationsEn();

    expect(find.text(l.signInToYourAccount), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(2));
    expect(find.widgetWithText(TextFormField, l.totpCode), findsNothing);
    expect(
      find.descendant(
        of: find.byType(AuthPanel),
        matching: find.byType(ModalBarrier),
      ),
      findsNothing,
    );

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'owner');
    await tester.enterText(fields.at(1), 'pw');
    await tester.tap(find.widgetWithText(FilledButton, l.signIn));
    await tester.pump();
    await _pumpAuth(tester);

    expect(mock.loginBodies.single['totp'], isNull);
    expect(state.user?.username, 'owner');
    expect(state.authRequired, isFalse);
    state.stopHealthChecks();
    state.stopGitRefresh();
  });

  testWidgets('AuthPanel moves to a TOTP-only second stage', (tester) async {
    final mock = _AuthMock(totpAccount: true);
    final state = await _pumpPanel(tester, mock);
    final l = AppLocalizationsEn();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'owner');
    await tester.enterText(fields.at(1), 'pw');
    await tester.tap(find.widgetWithText(FilledButton, l.signIn));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text(l.twoFactorAuthentication), findsOneWidget);
    expect(find.text(l.totpPrompt), findsOneWidget);
    expect(find.byType(TextFormField), findsOneWidget);
    expect(find.widgetWithText(TextFormField, l.password), findsNothing);
    expect(find.text(l.backToSignIn), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), '123456');
    await tester.tap(find.widgetWithText(FilledButton, l.signIn));
    await tester.pump();
    await _pumpAuth(tester);

    expect(mock.loginBodies, hasLength(2));
    expect(mock.loginBodies.last['username'], 'owner');
    expect(mock.loginBodies.last['password'], 'pw');
    expect(mock.loginBodies.last['totp'], '123456');
    state.stopHealthChecks();
    state.stopGitRefresh();
  });

  testWidgets('AuthPanel hides the username field in local mode', (
    tester,
  ) async {
    final mock = _AuthMock(totpAccount: true);
    final state = await _pumpPanel(
      tester,
      mock,
      setupStatus: const SetupStatus(
        setupRequired: false,
        setupCompleted: true,
        usernameRequired: false,
      ),
    );
    final l = AppLocalizationsEn();

    expect(find.widgetWithText(TextFormField, l.username), findsNothing);
    expect(find.byType(TextFormField), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), 'pw');
    await tester.tap(find.widgetWithText(FilledButton, l.signIn));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text(l.twoFactorAuthentication), findsOneWidget);
    expect(find.widgetWithText(TextFormField, l.username), findsNothing);
    expect(mock.loginBodies.single['username'], '');
    expect(mock.loginBodies.single['totp'], isNull);

    await tester.enterText(find.byType(TextFormField), '123456');
    await tester.tap(find.widgetWithText(FilledButton, l.signIn));
    await tester.pump();
    await _pumpAuth(tester);

    expect(mock.loginBodies, hasLength(2));
    expect(mock.loginBodies.last['username'], '');
    expect(mock.loginBodies.last['password'], 'pw');
    expect(mock.loginBodies.last['totp'], '123456');
    state.stopHealthChecks();
    state.stopGitRefresh();
  });

  testWidgets('AuthPanel can return from the TOTP stage', (tester) async {
    final mock = _AuthMock(totpAccount: true);
    await _pumpPanel(tester, mock);
    final l = AppLocalizationsEn();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'owner');
    await tester.enterText(fields.at(1), 'pw');
    await tester.tap(find.widgetWithText(FilledButton, l.signIn));
    await tester.pumpAndSettle();

    await tester.tap(find.text(l.backToSignIn));
    await tester.pumpAndSettle();

    expect(find.text(l.twoFactorAuthentication), findsNothing);
    expect(find.byType(TextFormField), findsNWidgets(2));
    expect(find.widgetWithText(TextFormField, l.totpCode), findsNothing);
  });

  testWidgets('AuthPanel recovers owner access with recovery code', (
    tester,
  ) async {
    final mock = _AuthMock();
    final state = await _pumpPanel(
      tester,
      mock,
      setupStatus: const SetupStatus(
        setupRequired: true,
        setupCompleted: false,
        ownerRecoveryAvailable: true,
      ),
    );
    final l = AppLocalizationsEn();

    await tester.tap(find.text(l.recoverOwnerAccess));
    await tester.pumpAndSettle();

    expect(find.text(l.ownerRecoveryCode), findsOneWidget);
    expect(find.widgetWithText(TextFormField, l.totpCode), findsNothing);

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'owner');
    await tester.enterText(fields.at(1), 'newpassword12');
    await tester.enterText(fields.at(2), 'f' * 64);
    await tester.tap(
      find.widgetWithText(FilledButton, l.resetPasswordAndSignIn),
    );
    await tester.pump();
    await _pumpAuth(tester);

    expect(mock.requests, contains('/api/setup/recover-owner'));
    expect(state.user?.username, 'owner');
    expect(state.authRequired, isFalse);
    state.stopHealthChecks();
    state.stopGitRefresh();
  });
}
