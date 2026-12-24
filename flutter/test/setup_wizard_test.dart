import 'dart:convert';

import 'package:devinorium_frontend/api/api_client.dart';
import 'package:devinorium_frontend/api/api_service.dart';
import 'package:devinorium_frontend/models/models.dart';
import 'package:devinorium_frontend/state/app_state.dart';
import 'package:devinorium_frontend/views/dialogs.dart';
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

Map<String, dynamic> _serverConfigBody() => {
  'host': '127.0.0.1',
  'port': 7878,
  'default_model': 'glm-5-2',
  'trust_proxy': false,
  'max_body_bytes': 16777216,
  'secure_cookie': false,
  'allowed_origin': null,
  'push_contact': 'mailto:test@example.com',
  'browser_binary_path': null,
  'data_dir': '/data',
  'setup_completed': false,
};

ApiService _setupApi({
  bool restartRequired = false,
  List<Map<String, dynamic>>? completedBodies,
}) {
  var setupRequests = 0;
  return ApiService(
    client: ApiClient.withClient(
      MockClient((req) async {
        final path = req.url.path;
        if (req.method == 'POST' && path == '/api/setup/owner') {
          return _json(200, {
            'ok': true,
            'username': 'owner',
            'token': 'session-token',
          });
        }
        if (req.method == 'GET' && path == '/api/setup') {
          setupRequests++;
          return _json(200, {
            'setup_required': setupRequests < 2,
            'setup_completed': setupRequests >= 2,
            'needs_owner_account': false,
            'legacy_env_detected': true,
            'legacy_database_copied': true,
            'legacy_database_path': '/old/devinorium.db',
          });
        }
        if (req.method == 'GET' && path == '/api/server/config') {
          return _json(200, _serverConfigBody());
        }
        if (req.method == 'POST' && path == '/api/setup/complete') {
          completedBodies?.add(jsonDecode(req.body));
          return _json(200, {'ok': true, 'restart_required': restartRequired});
        }
        return _json(404, {'error': 'unexpected ${req.method} $path'});
      }),
    ),
  );
}

User _owner() => User(
  id: 1,
  username: 'owner',
  role: 'user',
  totpEnabled: false,
  isOwner: true,
  providerId: 'devin-cli',
  providerCommand: 'devin',
);

Widget _wizard(AppState state) {
  return MaterialApp(
    home: ChangeNotifierProvider<AppState>.value(
      value: state,
      child: const DialogLayer(),
    ),
  );
}

Future<void> _pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _pumpWizard(WidgetTester tester, AppState state) async {
  tester.view.physicalSize = const Size(900, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_wizard(state));
  await _pumpFrames(tester);
}

void main() {
  test('setup models use the production port and parse legacy metadata', () {
    const fallback = ServerConfig();
    expect(fallback.port, 7878);
    expect(fallback.defaultModel, 'glm-5-2');

    final status = SetupStatus.fromJson({
      'setup_required': true,
      'setup_completed': false,
      'needs_owner_account': false,
      'legacy_env_detected': true,
      'legacy_database_copied': true,
      'legacy_database_path': '/old/devinorium.db',
    });
    expect(status.setupRequired, isTrue);
    expect(status.legacyEnvDetected, isTrue);
    expect(status.legacyDatabaseCopied, isTrue);
    expect(status.legacyDatabasePath, '/old/devinorium.db');
  });

  setUpAll(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('owner account creation continues to server configuration', (
    tester,
  ) async {
    final state = AppState.test(
      api: _setupApi(),
      dialog: DialogKind.setup,
      setupStatus: SetupStatus(
        setupRequired: true,
        setupCompleted: false,
        needsOwnerAccount: true,
      ),
    );

    await _pumpWizard(tester, state);

    expect(find.text('Create the owner account'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('setup_username')), 'owner');
    await tester.enterText(
      find.byKey(const Key('setup_password')),
      'correct horse battery',
    );
    await tester.enterText(
      find.byKey(const Key('setup_confirm_password')),
      'correct horse battery',
    );
    await tester.tap(find.byKey(const Key('setup_create_account')));
    await _pumpFrames(tester);

    expect(find.text('Server settings'), findsOneWidget);
    expect(find.byKey(const Key('setup_finish')), findsOneWidget);
  });

  testWidgets('short owner passwords are rejected before any request', (
    tester,
  ) async {
    var requests = 0;
    final api = ApiService(
      client: ApiClient.withClient(
        MockClient((req) async {
          requests++;
          return _json(500, {'error': 'unexpected'});
        }),
      ),
    );
    final state = AppState.test(
      api: api,
      dialog: DialogKind.setup,
      setupStatus: SetupStatus(
        setupRequired: true,
        setupCompleted: false,
        needsOwnerAccount: true,
      ),
    );

    await _pumpWizard(tester, state);
    await tester.enterText(find.byKey(const Key('setup_username')), 'owner');
    await tester.enterText(find.byKey(const Key('setup_password')), 'short');
    await tester.enterText(
      find.byKey(const Key('setup_confirm_password')),
      'short',
    );
    await tester.tap(find.byKey(const Key('setup_create_account')));
    await tester.pump();

    expect(find.text('At least 12 characters'), findsWidgets);
    expect(requests, 0);
  });

  testWidgets('existing owner migration shows imported data and finishes', (
    tester,
  ) async {
    final completedBodies = <Map<String, dynamic>>[];
    final state = AppState.test(
      api: _setupApi(completedBodies: completedBodies),
      user: _owner(),
      dialog: DialogKind.setup,
      setupStatus: SetupStatus(
        setupRequired: true,
        setupCompleted: false,
        needsOwnerAccount: false,
        legacyEnvDetected: true,
        legacyDatabaseCopied: true,
        legacyDatabasePath: '/old/devinorium.db',
      ),
    );

    await _pumpWizard(tester, state);

    expect(
      find.text('Legacy server settings were found and imported.'),
      findsOneWidget,
    );
    expect(find.textContaining('/old/devinorium.db'), findsOneWidget);
    await tester.tap(find.byKey(const Key('setup_finish')));
    await _pumpFrames(tester);

    expect(completedBodies, hasLength(1));
    final config = completedBodies.single['config'] as Map<String, dynamic>;
    expect(config['host'], '127.0.0.1');
    expect(config['port'], 7878);
    expect(state.dialog, DialogKind.none);
  });

  testWidgets('server configuration load failures can be retried', (
    tester,
  ) async {
    var configRequests = 0;
    final api = ApiService(
      client: ApiClient.withClient(
        MockClient((req) async {
          if (req.method == 'GET' && req.url.path == '/api/server/config') {
            configRequests++;
            if (configRequests == 1) {
              return _json(500, {'error': 'offline'});
            }
            return _json(200, _serverConfigBody());
          }
          return _json(404, {
            'error': 'unexpected ${req.method} ${req.url.path}',
          });
        }),
      ),
    );
    final state = AppState.test(
      api: api,
      user: _owner(),
      dialog: DialogKind.setup,
      setupStatus: SetupStatus(
        setupRequired: true,
        setupCompleted: false,
        needsOwnerAccount: false,
      ),
    );

    await _pumpWizard(tester, state);

    expect(find.byKey(const Key('setup_retry_config')), findsOneWidget);
    expect(configRequests, 1);
    await tester.tap(find.byKey(const Key('setup_retry_config')));
    await _pumpFrames(tester);

    expect(configRequests, 2);
    expect(find.text('127.0.0.1'), findsOneWidget);
  });

  testWidgets('restart response asks the user to restart', (tester) async {
    final state = AppState.test(
      api: _setupApi(restartRequired: true),
      user: _owner(),
      dialog: DialogKind.setup,
      setupStatus: SetupStatus(
        setupRequired: true,
        setupCompleted: false,
        needsOwnerAccount: false,
      ),
    );

    await _pumpWizard(tester, state);
    await tester.tap(find.byKey(const Key('setup_finish')));
    await _pumpFrames(tester);

    expect(
      find.text(
        'Setup is complete. Restart the server for the new network settings to take effect.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('setup_done')));
    await _pumpFrames(tester);
    expect(state.dialog, DialogKind.none);
  });

  testWidgets('invalid ports are rejected before finishing', (tester) async {
    final completedBodies = <Map<String, dynamic>>[];
    final state = AppState.test(
      api: _setupApi(completedBodies: completedBodies),
      user: _owner(),
      dialog: DialogKind.setup,
      setupStatus: SetupStatus(
        setupRequired: true,
        setupCompleted: false,
        needsOwnerAccount: false,
      ),
    );

    await _pumpWizard(tester, state);
    await tester.enterText(find.byKey(const Key('setup_port')), '70000');
    await tester.tap(find.byKey(const Key('setup_finish')));
    await tester.pump();

    expect(find.text('Enter a port from 1 to 65535.'), findsOneWidget);
    expect(completedBodies, isEmpty);
  });
}
