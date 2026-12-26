import 'dart:convert';

import 'package:devinorium_frontend/api/api_client.dart';
import 'package:devinorium_frontend/api/api_service.dart';
import 'package:devinorium_frontend/models/models.dart';
import 'package:devinorium_frontend/servers/multi_server_state.dart';
import 'package:devinorium_frontend/servers/server_profile.dart';
import 'package:devinorium_frontend/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(int status, Object body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

ServerProfile _profile(String id, {bool local = false}) => ServerProfile(
  id: id,
  label: id,
  baseUrl: 'http://$id',
  token: 'token',
  username: 'owner',
  createdAt: DateTime.now().toUtc(),
  isPrimary: !local,
  isLocal: local,
);

void main() {
  test('machine sharing status parses lifecycle fields', () {
    final status = MachineSharingStatus.fromJson({
      'enabled': true,
      'running': true,
      'paired': false,
      'node_id': 'node',
      'url': 'http://192.168.1.2:41000',
      'pairing_code': '123456',
      'fallback_pairing_code': 'AAAA-BBBB',
      'health': 'ready',
      'detail': 'pair this computer',
      'events': ['started', 'ready'],
    });

    expect(status.running, isTrue);
    expect(status.pairingCode, '123456');
    expect(status.health, 'ready');
    expect(status.events, ['started', 'ready']);
  });

  test(
    'enabling machine sharing pairs this computer with the active hub',
    () async {
      var sharingEnabled = false;
      final localClient = MockClient((req) async {
        if (req.url.path == '/api/machine-sharing' && req.method == 'POST') {
          sharingEnabled = true;
        }
        if (req.url.path == '/api/machine-sharing') {
          return _json(200, {
            'enabled': sharingEnabled,
            'running': sharingEnabled,
            'paired': false,
            'node_id': 'local-node',
            'url': 'http://192.168.1.20:41000',
            'pairing_code': sharingEnabled ? '123456' : '',
            'fallback_pairing_code': '',
            'health': sharingEnabled ? 'ready' : 'off',
            'detail': 'ready',
            'events': const [],
          });
        }
        if (req.url.path == '/api/machine-sharing/startup') {
          return _json(200, {'enabled': false, 'supported': true});
        }
        return _json(404, {'error': 'not found'});
      });
      String? pairBody;
      var pairCalls = 0;
      var hubPaired = false;
      final hubClient = MockClient((req) async {
        if (req.url.path == '/api/federation/nodes/pair') {
          pairCalls += 1;
          hubPaired = true;
          pairBody = req.body;
          return _json(201, {
            'id': 'local-node',
            'name': 'this computer',
            'base_url': 'http://192.168.1.20:41000',
            'version': '1.0.0',
            'online': true,
            'compatible': true,
            'last_seen_at': '',
          });
        }
        if (req.url.path == '/api/federation/nodes') {
          return _json(200, {
            'self': {'name': 'hub', 'version': '1.0.0'},
            'nodes': [
              if (hubPaired)
                {
                  'id': 'local-node',
                  'name': 'this computer',
                  'base_url': 'http://192.168.1.20:41000',
                  'version': '1.0.0',
                  'online': true,
                  'compatible': true,
                  'last_seen_at': '',
                },
            ],
          });
        }
        return _json(404, {'error': 'not found'});
      });
      final servers = MultiServerState();
      servers.addTestConnection(
        _profile(MultiServerState.localProfileId, local: true),
        ApiService(client: ApiClient.withClient(localClient)),
      );
      servers.addTestConnection(
        _profile('hub'),
        ApiService(client: ApiClient.withClient(hubClient)),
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

      final error = await state.setMachineSharingEnabled(true);

      expect(error, isNull);
      final pair = jsonDecode(pairBody!) as Map<String, dynamic>;
      expect(pair['url'], 'http://192.168.1.20:41000');
      expect(pair['code'], '123456');
      expect(pair['hub_url'], 'http://hub');
      expect(state.machineSharing?.running, isTrue);

      final secondError = await state.setMachineSharingEnabled(true);
      expect(secondError, isNull);
      expect(pairCalls, 1);
    },
  );

  test(
    'machine sharing falls back to the active server without self pairing',
    () async {
      var sharingEnabled = false;
      var pairCalls = 0;
      final serverClient = MockClient((req) async {
        if (req.url.path == '/api/machine-sharing' && req.method == 'POST') {
          sharingEnabled = true;
        }
        if (req.url.path == '/api/machine-sharing') {
          return _json(200, {
            'enabled': sharingEnabled,
            'running': sharingEnabled,
            'paired': false,
            'node_id': 'server-node',
            'url': 'http://192.168.1.30:41000',
            'pairing_code': sharingEnabled ? '123456' : '',
            'fallback_pairing_code': '',
            'health': sharingEnabled ? 'ready' : 'off',
            'detail': 'ready',
            'events': const [],
          });
        }
        if (req.url.path == '/api/federation/nodes/pair') {
          pairCalls += 1;
          return _json(500, {'error': 'must not self pair'});
        }
        return _json(404, {'error': 'not found'});
      });
      final servers = MultiServerState();
      servers.addTestConnection(
        _profile('server'),
        ApiService(client: ApiClient.withClient(serverClient)),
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

      final error = await state.setMachineSharingEnabled(true);

      expect(error, isNull);
      expect(state.machineSharing?.running, isTrue);
      expect(pairCalls, 0);
    },
  );

  test('startup lifecycle state parses', () {
    final status = MachineSharingStartupStatus.fromJson({
      'enabled': true,
      'supported': true,
    });
    expect(status.enabled, isTrue);
    expect(status.supported, isTrue);
  });
}
