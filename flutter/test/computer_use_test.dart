import 'dart:convert';

import 'package:devinorium_frontend/api/api_client.dart';
import 'package:devinorium_frontend/api/api_service.dart';
import 'package:devinorium_frontend/models/models.dart';
import 'package:devinorium_frontend/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(int status, Object body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

void main() {
  test(
    'computer use setting refreshes and toggles through app state',
    () async {
      var enabled = true;
      final client = MockClient((req) async {
        if (req.url.path == '/api/settings/computer-use') {
          if (req.method == 'PUT') {
            enabled =
                (jsonDecode(req.body) as Map<String, dynamic>)['enabled'] ==
                true;
          }
          return _json(200, {'enabled': enabled});
        }
        return _json(404, {'error': 'not found'});
      });
      final state = AppState.test(
        api: ApiService(client: ApiClient.withClient(client)),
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

      await state.refreshComputerUse();
      expect(state.computerUseEnabled, isTrue);

      final error = await state.setComputerUseEnabled(false);

      expect(error, isNull);
      expect(state.computerUseEnabled, isFalse);
    },
  );

  test('computer use is cleared when the server does not support it', () async {
    var supported = true;
    final client = MockClient((req) async {
      if (!supported) return _json(404, {'error': 'not found'});
      return _json(200, {'enabled': true});
    });
    final state = AppState.test(
      api: ApiService(client: ApiClient.withClient(client)),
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

    await state.refreshComputerUse();
    expect(state.computerUseEnabled, isTrue);

    supported = false;
    await state.refreshComputerUse();

    expect(state.computerUseEnabled, isNull);
  });
}
