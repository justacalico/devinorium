import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:devinorium_frontend/api/api_client.dart';
import 'package:devinorium_frontend/api/api_service.dart';
import 'package:devinorium_frontend/models/composer_mode.dart';
import 'package:devinorium_frontend/models/models.dart';
import 'package:devinorium_frontend/generated/l10n/app_localizations.dart';
import 'package:devinorium_frontend/servers/server_profile.dart';
import 'package:devinorium_frontend/services/local_server.dart';
import 'package:devinorium_frontend/state/app_state.dart';
import 'package:devinorium_frontend/utils/debug_log.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter/material.dart' show Locale;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';

http.Response _json(int status, Object body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

Future<void> _waitFor(bool Function() condition) async {
  for (var i = 0; i < 200; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  fail('timed out waiting for asynchronous state');
}

ApiClient _clientFor(List<http.Response> responses) {
  var index = 0;
  return ApiClient.withClient(
    MockClient((req) async {
      if (req.url.path == '/api/setup') {
        return _json(200, {
          'setup_required': false,
          'setup_completed': true,
          'needs_owner_account': false,
        });
      }
      if (index >= responses.length) {
        return _json(404, {'error': 'unexpected request to ${req.url.path}'});
      }
      return responses[index++];
    }),
  );
}

ApiClient _clientForBootstrap(
  List<http.Response> responses, {
  bool includeModels = true,
}) {
  return ApiClient.withClient(
    MockClient((req) async {
      if (req.url.path == '/healthz') return responses[0];
      if (req.url.path == '/api/setup') {
        return _json(200, {
          'setup_required': false,
          'setup_completed': true,
          'needs_owner_account': false,
        });
      }
      if (req.url.path == '/api/auth/me') return responses[1];
      if (req.url.path == '/api/provider-instances') return responses[2];
      if (req.url.path == '/api/models') {
        return includeModels
            ? responses[3]
            : _json(404, {'error': 'no models'});
      }
      if (req.url.path == '/api/projects') return responses[4];
      if (req.url.path == '/api/project-groups' ||
          req.url.path == '/api/threads' ||
          req.url.path == '/api/thread-groups' ||
          (req.url.path.startsWith('/api/projects/') &&
              req.url.path.endsWith('/threads'))) {
        return _json(200, []);
      }
      if (req.url.path == '/api/threads/runs') {
        return _json(200, {'running_ids': []});
      }
      return _json(404, {'error': 'unexpected request to ${req.url.path}'});
    }),
  );
}

/// [ApiService] whose streaming and run endpoints can be replaced by test fakes.
class _StreamableApiService extends ApiService {
  Stream<SseEvent> Function()? streamBuilder;
  Stream<SseEvent> Function()? eventsBuilder;
  Stream<SseEvent> Function()? runEventsBuilder;
  int watchRunEventsCalls = 0;
  Map<String, dynamic>? runResponse;
  Future<MessagePage>? messagesResponse;
  int getThreadMessagesCalls = 0;
  int listThreadsCalls = 0;
  Future<List<Thread>> Function()? listThreadsBuilder;
  String? stoppedThread;
  String? lastClientMessageId;
  final messagesRequests = <String>[];
  Future<MergeRequestLink?> Function(int, int)? findMergeRequestByIidBuilder;

  _StreamableApiService(ApiClient client) : super(client: client);

  @override
  Future<void> stopThread(String id) async {
    stoppedThread = id;
  }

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
    lastClientMessageId = clientMessageId;
    return streamBuilder?.call() ?? Stream.empty();
  }

  @override
  Future<Map<String, dynamic>> getThreadRun(String id) async {
    return runResponse ?? {'status': 'idle'};
  }

  @override
  Future<List<String>> getThreadRuns() async => [];
  @override
  Future<List<ProviderInfo>> listProviders({String? nodeId}) async => [];

  @override
  Future<List<Thread>> listThreads({int? limit, int? offset}) {
    listThreadsCalls++;
    return listThreadsBuilder?.call() ??
        super.listThreads(limit: limit, offset: offset);
  }

  @override
  Stream<SseEvent> watchThreadEvents(String id) {
    return eventsBuilder?.call() ?? Stream.empty();
  }

  @override
  Stream<SseEvent> watchRunEvents() {
    watchRunEventsCalls++;
    return runEventsBuilder?.call() ?? Stream.empty();
  }

  @override
  Future<MessagePage> getThreadMessages(
    String id, {
    int? beforeId,
    int? afterId,
    int? turnLimit,
    String? beforeCursor,
    int limit = 50,
  }) {
    getThreadMessagesCalls++;
    messagesRequests.add(id);
    return messagesResponse ??
        super.getThreadMessages(
          id,
          beforeId: beforeId,
          afterId: afterId,
          turnLimit: turnLimit,
          beforeCursor: beforeCursor,
          limit: limit,
        );
  }

  @override
  Future<MergeRequestLink?> findMergeRequestByIid(
    int projectId,
    int iid,
  ) async {
    return findMergeRequestByIidBuilder?.call(projectId, iid);
  }
}

class _FavoriteModelsApiService extends ApiService {
  final favoriteModelWrites = <List<String>>[];
  final _favoriteModelWriteGates = <Completer<void>>[];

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
    favoriteModelWrites.add(List.of(favoriteModels ?? const []));
    final gate = Completer<void>();
    _favoriteModelWriteGates.add(gate);
    return gate.future.then(
      (_) => User(
        id: 1,
        username: 'owner',
        role: 'user',
        totpEnabled: false,
        providerId: 'devin-cli',
        providerCommand: '',
        favoriteModels: favoriteModels ?? const [],
      ),
    );
  }

  void completeFavoriteModelWrite() {
    _favoriteModelWriteGates.removeAt(0).complete();
  }
}

void main() {
  group('Basic state mutations', () {
    test('attachments can be added and removed', () {
      final state = AppState.test();
      final file = (
        filename: 'a.txt',
        mime: 'text/plain',
        bytes: Uint8List.fromList([1]),
      );
      state.addAttachments([file]);
      expect(state.attachments, hasLength(1));
      state.removeAttachment(0);
      expect(state.attachments, isEmpty);
      state.addAttachments([file]);
      state.clearAttachments();
      expect(state.attachments, isEmpty);
    });

    test('composer text and selection state', () {
      final state = AppState.test();
      state.setComposerText('hello');
      expect(state.composerText, 'hello');
      state.setSelectedModel('glm-5-2');
      expect(state.selectedModel, 'glm-5-2');
      state.setSelectedPermission('accept-edits');
      expect(state.selectedPermission, 'accept-edits');
      expect(state.composerMode, ComposerMode.code);
      state.setComposerMode(ComposerMode.plan);
      expect(state.composerMode, ComposerMode.plan);
    });

    test('composer mode is persisted', () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState.test();
      state.setComposerMode(ComposerMode.ask);
      await Future.delayed(Duration.zero);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('devinorium_composer_mode'), 'ask');
    });

    test('composer mode is not persisted when persist is false', () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState.test();
      state.setComposerMode(ComposerMode.ask, persist: false);
      await Future.delayed(Duration.zero);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('devinorium_composer_mode'), isNull);
    });

    test('composer mode is loaded from shared preferences', () async {
      SharedPreferences.setMockInitialValues({
        'devinorium_composer_mode': 'plan',
      });
      final state = AppState.test();
      await state.bootstrap();
      expect(state.composerMode, ComposerMode.plan);
    });

    test('favorite model writes are serialized in toggle order', () async {
      final api = _FavoriteModelsApiService();
      final state = AppState.test(
        api: api,
        user: User(
          id: 1,
          username: 'owner',
          role: 'user',
          totpEnabled: false,
          providerId: 'devin-cli',
          providerCommand: '',
        ),
      );

      state.toggleFavoriteModel('devin-cli', 'm1');
      state.toggleFavoriteModel('devin-cli', 'm2');
      await pumpEventQueue();

      expect(api.favoriteModelWrites, [
        ['devin-cli:m1'],
      ]);

      api.completeFavoriteModelWrite();
      await pumpEventQueue();

      expect(api.favoriteModelWrites, [
        ['devin-cli:m1'],
        ['devin-cli:m1', 'devin-cli:m2'],
      ]);

      api.completeFavoriteModelWrite();
      await pumpEventQueue();
    });

    test('menu and dialog toggles', () {
      final state = AppState.test();
      expect(state.userMenuOpen, isFalse);
      state.toggleUserMenu();
      expect(state.userMenuOpen, isTrue);
      state.setUserMenuOpen(false);
      expect(state.userMenuOpen, isFalse);
    });

    test('global error can be set and cleared', () {
      final state = AppState.test();
      state.setGlobalError('boom');
      expect(state.globalError, 'boom');
      state.clearGlobalError();
      expect(state.globalError, isEmpty);
    });

    test('settings topic index can be changed', () {
      final state = AppState.test();
      expect(state.settingsTopicIndex, 0);
      state.setSettingsTopicIndex(2);
      expect(state.settingsTopicIndex, 2);
    });
  });

  group('Auth flow', () {
    test('bootstrap opens first-run setup when no owner exists', () async {
      SharedPreferences.setMockInitialValues({});
      var userRequests = 0;
      final client = ApiClient.withClient(
        MockClient((req) async {
          if (req.url.path == '/healthz') return _json(200, {'status': 'ok'});
          if (req.url.path == '/api/setup') {
            return _json(200, {
              'setup_required': true,
              'setup_completed': false,
              'needs_owner_account': true,
            });
          }
          if (req.url.path == '/api/auth/me') userRequests++;
          return _json(404, {
            'error': 'unexpected ${req.method} ${req.url.path}',
          });
        }),
      );
      final state = AppState(api: ApiService(client: client));

      await state.bootstrap();

      expect(state.dialog, DialogKind.setup);
      expect(state.view, AppView.app);
      expect(state.user, isNull);
      expect(userRequests, 1);
    });

    test('bootstrap probes health setup and user together', () async {
      SharedPreferences.setMockInitialValues({});
      final health = Completer<http.Response>();
      final requested = <String>[];
      final client = ApiClient.withClient(
        MockClient((req) async {
          requested.add(req.url.path);
          if (req.url.path == '/healthz') return health.future;
          if (req.url.path == '/api/setup') {
            return _json(200, {
              'setup_required': false,
              'setup_completed': true,
              'needs_owner_account': false,
            });
          }
          if (req.url.path == '/api/auth/me') {
            return _json(401, {'error': 'unauthorized'});
          }
          return _json(200, {});
        }),
      );
      final state = AppState(api: ApiService(client: client));

      final bootstrap = state.bootstrap();
      await _waitFor(
        () =>
            requested.contains('/healthz') &&
            requested.contains('/api/setup') &&
            requested.contains('/api/auth/me'),
      );

      expect(requested, contains('/healthz'));
      expect(requested, contains('/api/setup'));
      expect(requested, contains('/api/auth/me'));
      health.complete(_json(200, {'status': 'ok'}));
      await bootstrap;
      state.stopHealthChecks();
    });

    test('bootstrap does not wait for provider inventory', () async {
      SharedPreferences.setMockInitialValues({});
      final providers = Completer<http.Response>();
      final client = ApiClient.withClient(
        MockClient((req) async {
          if (req.url.path == '/healthz') return _json(200, {'status': 'ok'});
          if (req.url.path == '/api/setup') {
            return _json(200, {
              'setup_required': false,
              'setup_completed': true,
              'needs_owner_account': false,
            });
          }
          if (req.url.path == '/api/auth/me') {
            return _json(200, {
              'id': 1,
              'username': 'owner',
              'role': 'user',
              'is_owner': true,
              'totp_enabled': false,
              'provider_id': 'devin-cli',
              'provider_command': 'devin',
            });
          }
          if (req.url.path == '/api/provider-instances') {
            return providers.future;
          }
          if (req.url.path == '/api/projects' ||
              req.url.path == '/api/project-groups') {
            return _json(200, []);
          }
          return _json(200, {});
        }),
      );
      final state = AppState(api: ApiService(client: client));
      var finished = false;
      final bootstrap = state.bootstrap().then((_) => finished = true);

      await _waitFor(() => finished);

      expect(finished, isTrue);
      expect(state.user?.username, 'owner');
      providers.complete(_json(200, []));
      await bootstrap;
      await pumpEventQueue();
      state.stopHealthChecks();
    });

    test(
      'bootstrap keeps setup status when authentication is required',
      () async {
        SharedPreferences.setMockInitialValues({});
        final client = ApiClient.withClient(
          MockClient((req) async {
            if (req.url.path == '/healthz') return _json(200, {'status': 'ok'});
            if (req.url.path == '/api/setup') {
              return _json(200, {
                'setup_required': false,
                'setup_completed': true,
                'needs_owner_account': false,
                'username_required': false,
              });
            }
            if (req.url.path == '/api/auth/me') {
              return _json(401, {'error': 'unauthorized'});
            }
            return _json(404, {
              'error': 'unexpected ${req.method} ${req.url.path}',
            });
          }),
        );
        final state = AppState(api: ApiService(client: client));

        await state.bootstrap();

        expect(state.setupStatus?.usernameRequired, isFalse);
        state.stopHealthChecks();
      },
    );

    test('bootstrap sets user and loads projects', () async {
      final state = AppState(
        api: ApiService(
          client: _clientForBootstrap([
            _json(200, {}),
            _json(200, {
              'id': 1,
              'username': 'owner',
              'role': 'user',
              'is_owner': true,
              'totp_enabled': false,
              'provider_id': 'devin-cli',
              'provider_command': 'devin',
              'favorite_models': ['devin-cli:glm-5-2'],
            }),
            _json(200, [
              {'id': 'devin-cli', 'name': 'Devin CLI'},
            ]),
            _json(200, [
              {'id': 'glm-5-2', 'label': 'GLM'},
            ]),
            _json(200, [
              {
                'id': 1,
                'name': 'p',
                'path': '/x',
                'created_at': '',
                'updated_at': '',
              },
            ]),
            _json(200, [
              {
                'id': 'a',
                'title': 't',
                'project_id': 1,
                'model': '',
                'permission_mode': 'normal',
                'created_at': '',
                'updated_at': '',
              },
            ]),
            _json(200, []),
          ]),
        ),
      );

      await state.bootstrap();
      await pumpEventQueue();
      expect(state.view, AppView.app);
      expect(state.user?.username, 'owner');
      expect(state.models, hasLength(1));
      expect(state.providers, hasLength(1));
      expect(state.projects, hasLength(1));
      expect(state.activeProjectId, 1);
      expect(state.isFavoriteModel('devin-cli', 'glm-5-2'), isTrue);
    });

    test('bootstrap restores persisted composer selections', () async {
      SharedPreferences.setMockInitialValues({
        'devinorium_selected_provider': 'opencode',
        'devinorium_selected_model': 'oc-m2',
        'devinorium_selected_permission': 'bypass',
        'devinorium_favorite_models': ['opencode:oc-m2'],
      });
      final state = AppState(
        api: ApiService(
          client: _clientForBootstrap([
            _json(200, {}),
            _json(200, {
              'id': 1,
              'username': 'owner',
              'role': 'user',
              'is_owner': true,
              'totp_enabled': false,
              'provider_id': 'devin-cli',
              'provider_command': 'devin',
            }),
            _json(200, [
              {'id': 'devin-cli', 'name': 'Devin CLI'},
              {'id': 'opencode', 'name': 'OpenCode'},
            ]),
            _json(200, [
              {
                'id': 'oc-m2',
                'label': 'OpenCode 2',
                'cost_tier': 'free',
                'family': 'OpenCode',
              },
            ]),
            _json(200, [
              {
                'id': 1,
                'name': 'p',
                'path': '/x',
                'created_at': '',
                'updated_at': '',
              },
            ]),
            _json(200, []),
            _json(200, []),
          ]),
        ),
      );

      await state.bootstrap();
      await pumpEventQueue();
      expect(state.view, AppView.app);
      expect(state.selectedProvider, 'opencode');
      expect(state.selectedModel, 'oc-m2');
      expect(state.selectedPermission, 'bypass');
      expect(state.defaultPermission, 'bypass');
      expect(state.isFavoriteModel('opencode', 'oc-m2'), isTrue);
    });

    test(
      'bootstrap falls back to user provider and first model when persisted provider is unknown',
      () async {
        SharedPreferences.setMockInitialValues({
          'devinorium_selected_provider': 'unknown',
          'devinorium_selected_model': 'stale-model',
          'devinorium_selected_permission': 'bypass',
        });
        final state = AppState(
          api: ApiService(
            client: _clientForBootstrap([
              _json(200, {}),
              _json(200, {
                'id': 1,
                'username': 'owner',
                'role': 'user',
                'is_owner': true,
                'totp_enabled': false,
                'provider_id': 'devin-cli',
                'provider_command': 'devin',
              }),
              _json(200, [
                {'id': 'devin-cli', 'name': 'Devin CLI'},
              ]),
              _json(200, [
                {'id': 'glm-5-2', 'label': 'GLM'},
              ]),
              _json(200, [
                {
                  'id': 1,
                  'name': 'p',
                  'path': '/x',
                  'created_at': '',
                  'updated_at': '',
                },
              ]),
              _json(200, []),
              _json(200, []),
            ]),
          ),
        );

        await state.bootstrap();
        await pumpEventQueue();
        expect(state.view, AppView.app);
        expect(state.selectedProvider, 'devin-cli');
        expect(state.selectedModel, 'glm-5-2');
        expect(state.selectedPermission, 'bypass');
      },
    );

    test(
      'bootstrap falls back to first provider when user provider is also unknown',
      () async {
        SharedPreferences.setMockInitialValues({
          'devinorium_selected_provider': 'unknown',
          'devinorium_selected_model': 'stale',
        });
        final state = AppState(
          api: ApiService(
            client: _clientForBootstrap([
              _json(200, {}),
              _json(200, {
                'id': 1,
                'username': 'owner',
                'role': 'user',
                'is_owner': true,
                'totp_enabled': false,
                'provider_id': 'missing',
                'provider_command': 'devin',
              }),
              _json(200, [
                {'id': 'opencode', 'name': 'OpenCode'},
              ]),
              _json(200, [
                {
                  'id': 'oc-m2',
                  'label': 'OpenCode 2',
                  'cost_tier': 'free',
                  'family': 'OpenCode',
                },
              ]),
              _json(200, [
                {
                  'id': 1,
                  'name': 'p',
                  'path': '/x',
                  'created_at': '',
                  'updated_at': '',
                },
              ]),
              _json(200, []),
              _json(200, []),
            ]),
          ),
        );

        await state.bootstrap();
        await pumpEventQueue();
        expect(state.view, AppView.app);
        expect(state.selectedProvider, 'opencode');
        expect(state.selectedModel, 'oc-m2');
      },
    );

    test(
      'bootstrap falls back to the user provider when the persisted provider is unavailable',
      () async {
        SharedPreferences.setMockInitialValues({
          'devinorium_selected_provider': 'opencode',
        });
        final state = AppState(
          api: ApiService(
            client: _clientForBootstrap([
              _json(200, {}),
              _json(200, {
                'id': 1,
                'username': 'owner',
                'role': 'user',
                'is_owner': true,
                'totp_enabled': false,
                'provider_id': 'devin-cli',
                'provider_command': 'devin',
              }),
              _json(200, [
                {
                  'id': 'devin-cli',
                  'name': 'Devin CLI',
                  'installed': true,
                  'status': 'ready',
                },
                {
                  'id': 'opencode',
                  'name': 'OpenCode',
                  'installed': false,
                  'status': 'error',
                  'message': '`opencode` was not found on PATH',
                },
              ]),
              _json(200, [
                {'id': 'glm-5-2', 'label': 'GLM'},
              ]),
              _json(200, [
                {
                  'id': 1,
                  'name': 'p',
                  'path': '/x',
                  'created_at': '',
                  'updated_at': '',
                },
              ]),
              _json(200, []),
              _json(200, []),
            ]),
          ),
        );

        await state.bootstrap();
        await pumpEventQueue();
        expect(state.view, AppView.app);
        expect(state.selectedProvider, 'devin-cli');
        expect(state.selectedModel, 'glm-5-2');
      },
    );

    test(
      'bootstrap keeps the persisted provider when nothing is installed',
      () async {
        SharedPreferences.setMockInitialValues({
          'devinorium_selected_provider': 'opencode',
        });
        final state = AppState(
          api: ApiService(
            client: _clientForBootstrap([
              _json(200, {}),
              _json(200, {
                'id': 1,
                'username': 'owner',
                'role': 'user',
                'is_owner': true,
                'totp_enabled': false,
                'provider_id': 'devin-cli',
                'provider_command': 'devin',
              }),
              _json(200, [
                {
                  'id': 'devin-cli',
                  'name': 'Devin CLI',
                  'installed': false,
                  'status': 'error',
                },
                {
                  'id': 'opencode',
                  'name': 'OpenCode',
                  'installed': false,
                  'status': 'error',
                },
              ]),
              _json(200, []),
              _json(200, [
                {
                  'id': 1,
                  'name': 'p',
                  'path': '/x',
                  'created_at': '',
                  'updated_at': '',
                },
              ]),
              _json(200, []),
              _json(200, []),
            ], includeModels: false),
          ),
        );

        await state.bootstrap();
        await pumpEventQueue();
        expect(state.view, AppView.app);
        expect(state.selectedProvider, 'opencode');
        expect(state.models, isEmpty);
        expect(state.projects, hasLength(1));
      },
    );

    test(
      'bootstrap falls back to normal permission when persisted permission is invalid',
      () async {
        SharedPreferences.setMockInitialValues({
          'devinorium_selected_provider': 'devin-cli',
          'devinorium_selected_model': 'glm-5-2',
          'devinorium_selected_permission': 'owner',
        });
        final state = AppState(
          api: ApiService(
            client: _clientForBootstrap([
              _json(200, {}),
              _json(200, {
                'id': 1,
                'username': 'owner',
                'role': 'user',
                'is_owner': true,
                'totp_enabled': false,
                'provider_id': 'devin-cli',
                'provider_command': 'devin',
              }),
              _json(200, [
                {'id': 'devin-cli', 'name': 'Devin CLI'},
              ]),
              _json(200, [
                {'id': 'glm-5-2', 'label': 'GLM'},
              ]),
              _json(200, [
                {
                  'id': 1,
                  'name': 'p',
                  'path': '/x',
                  'created_at': '',
                  'updated_at': '',
                },
              ]),
              _json(200, []),
              _json(200, []),
            ]),
          ),
        );

        await state.bootstrap();
        await pumpEventQueue();
        expect(state.view, AppView.app);
        expect(state.selectedProvider, 'devin-cli');
        expect(state.selectedModel, 'glm-5-2');
        expect(state.selectedPermission, 'normal');
      },
    );

    test('bootstrap falls back to app on error', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, {}),
            http.Response('unauthorized', 401),
          ]),
        ),
      );
      await state.bootstrap();
      expect(state.view, AppView.app);
    });

    test('bootstrap keeps the token on a real 403', () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState(
        api: ApiService(
          client: _clientFor([_json(200, {}), http.Response('forbidden', 403)]),
        ),
      );
      await state.bootstrap();
      expect(state.view, AppView.app);
      expect(
        state.serverProfiles.firstWhere((p) => p.id == 'default').token,
        isNotEmpty,
      );
    });

    test('bootstrap lands on app when no server is configured', () async {
      SharedPreferences.setMockInitialValues({});
      // A real manager would adopt a devinorium server already running on the
      // host via its endpoint file, so keep this test hermetic.
      final state = AppState(localServerManager: LocalServerManager.disabled());
      await state.bootstrap();
      expect(state.view, AppView.app);
      expect(state.user, isNull);
    });

    test('logout clears user state', () async {
      SharedPreferences.setMockInitialValues({
        'devinorium_selected_provider': 'opencode',
        'devinorium_selected_model': 'oc-m2',
        'devinorium_selected_permission': 'bypass',
      });
      final state = AppState(
        api: ApiService(client: _clientFor([_json(200, {})])),
      );
      state.setView(AppView.app);
      state.setComposerText('hello');
      state.setSettingsTopicIndex(2);
      await state.logout();
      expect(state.view, AppView.app);
      expect(state.user, isNull);
      expect(state.composerText, isEmpty);
      expect(state.projects, isEmpty);
      expect(state.settingsTopicIndex, 0);
      expect(state.serverProfiles, isEmpty);
      expect(state.activeServerId, isNull);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('devinorium_selected_provider'), isNull);
      expect(prefs.getString('devinorium_selected_model'), isNull);
      expect(prefs.getString('devinorium_selected_permission'), isNull);
    });

    test('changePassword logs out after the server revokes sessions', () async {
      SharedPreferences.setMockInitialValues({});
      var patchCalls = 0;
      final state = AppState(
        api: ApiService(
          client: ApiClient.withClient(
            MockClient((req) async {
              if (req.url.path == '/api/auth/me/password') {
                patchCalls++;
                final body = jsonDecode(req.body);
                expect(body['current_password'], 'old-password-1');
                expect(body['new_password'], 'new-password-1');
                return _json(200, {'ok': true});
              }
              return _json(200, {});
            }),
          ),
        ),
      );
      final error = await state.changePassword(
        'old-password-1',
        'new-password-1',
      );
      expect(error, isNull);
      expect(patchCalls, 1);
      expect(state.user, isNull);
      expect(state.serverProfiles, isEmpty);
    });

    test('changePassword returns the error and stays logged in', () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(401, {'error': 'wrong password'}),
          ]),
        ),
      );
      final error = await state.changePassword(
        'bad-password-1',
        'new-password-1',
      );
      expect(error, isNotNull);
    });

    test('resetUserPassword patches the user password', () async {
      SharedPreferences.setMockInitialValues({});
      var patchCalls = 0;
      final state = AppState(
        api: ApiService(
          client: ApiClient.withClient(
            MockClient((req) async {
              if (req.url.path == '/api/users/2') {
                patchCalls++;
                final body = jsonDecode(req.body);
                expect(body['password'], 'fresh-password-1');
                return _json(200, {'ok': true});
              }
              return _json(404, {'error': 'unexpected ${req.url.path}'});
            }),
          ),
        ),
      );
      final error = await state.resetUserPassword(2, 'fresh-password-1');
      expect(error, isNull);
      expect(patchCalls, 1);
    });

    test('addServer adds a profile without changing the active view', () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, {
              'ok': true,
              'totp_required': false,
              'username': 'owner',
              'token': 'abc',
            }),
          ]),
        ),
      );
      state.setView(AppView.app);
      final result = await state.addServer(
        serverUrl: 'http://other',
        username: 'owner',
        password: 'pw',
      );
      expect(result, isNull);
      expect(state.view, AppView.app);
      expect(state.serverProfiles.length, 2);
      expect(state.activeServerId, 'default');
      expect(state.globalError, isEmpty);
    });

    test('addServer returns the TOTP prompt when required', () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, {
              'ok': true,
              'totp_required': true,
              'username': 'owner',
            }),
          ]),
        ),
      );
      final result = await state.addServer(
        serverUrl: 'http://other',
        username: 'owner',
        password: 'pw',
      );
      expect(result, isNotNull);
      expect(state.globalError, isEmpty);
    });

    test('webLogin signs in and loads user data', () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, {
              'ok': true,
              'totp_required': false,
              'username': 'owner',
              'token': 'abc',
            }),
            _json(200, {
              'id': 1,
              'username': 'owner',
              'role': 'user',
              'is_owner': true,
              'totp_enabled': false,
              'provider_id': 'devin-cli',
              'provider_command': 'devin',
            }),
            _json(200, []),
            _json(200, []),
            _json(200, []),
            _json(200, []),
          ]),
        ),
      );
      state.setView(AppView.app);
      final result = await state.webLogin(username: 'owner', password: 'pw');
      expect(result, isNull);
      expect(state.view, AppView.app);
      expect(state.user?.username, 'owner');
      expect(state.activeServerId, 'default');
      expect(state.serverProfiles.first.username, 'owner');
      expect(state.dialog, DialogKind.none);
      expect(state.globalError, isEmpty);
    });

    test('webLogin starts user and setup loading together', () async {
      SharedPreferences.setMockInitialValues({});
      final me = Completer<http.Response>();
      final setup = Completer<http.Response>();
      final requested = <String>[];
      final client = ApiClient.withClient(
        MockClient((req) async {
          requested.add(req.url.path);
          if (req.url.path == '/api/auth/login') {
            return _json(200, {
              'ok': true,
              'totp_required': false,
              'username': 'owner',
              'token': 'abc',
            });
          }
          if (req.url.path == '/api/auth/me') return me.future;
          if (req.url.path == '/api/setup') return setup.future;
          if (req.url.path == '/api/projects' ||
              req.url.path == '/api/project-groups' ||
              req.url.path == '/api/provider-instances' ||
              req.url.path == '/api/threads' ||
              req.url.path == '/api/thread-groups') {
            return _json(200, []);
          }
          if (req.url.path == '/api/threads/runs') {
            return _json(200, {'running_ids': []});
          }
          return _json(404, {'error': 'unexpected request to ${req.url.path}'});
        }),
      );
      final state = AppState(api: ApiService(client: client));
      state.setView(AppView.app);

      final login = state.webLogin(username: 'owner', password: 'pw');
      await _waitFor(
        () =>
            requested.contains('/api/auth/me') &&
            requested.contains('/api/setup'),
      );

      setup.complete(
        _json(200, {
          'setup_required': false,
          'setup_completed': true,
          'needs_owner_account': false,
        }),
      );
      me.complete(
        _json(200, {
          'id': 1,
          'username': 'owner',
          'role': 'user',
          'is_owner': true,
          'totp_enabled': false,
          'provider_id': 'devin-cli',
          'provider_command': 'devin',
        }),
      );
      expect(await login, isNull);
      expect(state.user?.username, 'owner');
    });

    test('webLogin returns the TOTP prompt when required', () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, {
              'ok': true,
              'totp_required': true,
              'username': 'owner',
            }),
          ]),
        ),
      );
      final result = await state.webLogin(username: 'owner', password: 'pw');
      expect(result, isNotNull);
      expect(state.globalError, isEmpty);
    });

    test('webLogin returns an error on failed authentication', () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState(
        api: ApiService(
          client: _clientFor([http.Response('unauthorized', 401)]),
        ),
      );
      final result = await state.webLogin(username: 'owner', password: 'wrong');
      expect(result, isNotNull);
      expect(state.globalError, isNotEmpty);
    });

    test(
      'switchServer falls back to app view when the server id is unknown',
      () async {
        SharedPreferences.setMockInitialValues({});
        final state = AppState(
          api: ApiService(client: _clientFor([_json(200, {})])),
        );
        state.setView(AppView.app);
        await state.switchServer('missing');
        expect(state.view, AppView.app);
        expect(state.globalError, contains('server not found'));
      },
    );

    test(
      'removeServer removes an inactive profile without resetting state',
      () async {
        SharedPreferences.setMockInitialValues({});
        final state = AppState(
          api: ApiService(
            client: _clientFor([
              _json(200, {
                'ok': true,
                'totp_required': false,
                'username': 'owner',
                'token': 'abc',
              }),
            ]),
          ),
        );
        state.setView(AppView.app);
        state.setComposerText('hello');
        await state.addServer(
          serverUrl: 'http://other',
          username: 'owner',
          password: 'pw',
        );
        expect(state.serverProfiles.length, 2);

        final other = state.serverProfiles.firstWhere(
          (p) => p.baseUrl == 'http://other',
        );
        await state.removeServer(other.id);
        expect(state.serverProfiles.length, 1);
        expect(state.activeServerId, 'default');
        expect(state.composerText, 'hello');
        expect(state.view, AppView.app);
      },
    );

    test(
      'removeServer for the active profile falls back to app view when none remain',
      () async {
        SharedPreferences.setMockInitialValues({});
        final state = AppState(
          api: ApiService(client: _clientFor([_json(200, {})])),
        );
        state.setView(AppView.app);
        state.setComposerText('hello');

        await state.removeServer('default');
        expect(state.activeServerId, isNull);
        expect(state.serverProfiles, isEmpty);
        expect(state.view, AppView.app);
        expect(state.composerText, '');
      },
    );

    AppState editorStateWithDirtyTab() {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, {
              'path': '/x/a.txt',
              'mime': 'text/plain',
              'size': 2,
              'base64': '',
              'text': 'hi',
              'sha256': 's',
            }),
          ]),
        ),
      );
      return AppState.test(
        api: state.api,
        projects: [
          Project(id: 1, name: 'p', path: '/x', createdAt: '', updatedAt: ''),
        ],
        activeProjectId: 1,
      );
    }

    test('logout is blocked by dirty editor tabs', () async {
      SharedPreferences.setMockInitialValues({});
      final base = editorStateWithDirtyTab();
      await base.openEditorFile('a.txt');
      base.setEditorTabText(base.editorTabs.single.path, 'changed');
      expect(base.hasDirtyEditorTabs, isTrue);

      await base.logout();
      expect(base.globalError, contains('unsaved'));
      expect(base.editorTabs, hasLength(1));
      expect(base.activeServerId, 'test');
    });

    test(
      'removeServer of the active profile is blocked by dirty editor tabs',
      () async {
        SharedPreferences.setMockInitialValues({});
        final base = editorStateWithDirtyTab();
        await base.openEditorFile('a.txt');
        base.setEditorTabText(base.editorTabs.single.path, 'changed');

        await base.removeServer('test');
        expect(base.globalError, contains('unsaved'));
        expect(base.activeServerId, 'test');
        expect(base.serverProfiles, isNotEmpty);
        expect(base.editorTabs, hasLength(1));
      },
    );

    test('forced logout completes despite dirty editor tabs', () async {
      SharedPreferences.setMockInitialValues({});
      final base = editorStateWithDirtyTab();
      await base.openEditorFile('a.txt');
      base.setEditorTabText(base.editorTabs.single.path, 'changed');
      expect(base.hasDirtyEditorTabs, isTrue);

      await base.logout(force: true);
      expect(base.user, isNull);
      expect(base.editorTabs, isEmpty);
      expect(base.activeServerId, isNull);
    });

    test('server removal drops the cached git connections view', () async {
      SharedPreferences.setMockInitialValues({});
      final base = AppState.test(
        api: ApiService(
          client: ApiClient.withClient(MockClient((_) async => _json(404, {}))),
        ),
        gitConnections: const [
          GitConnection(id: 'gitlab', name: 'GitLab', enabled: true),
        ],
      );
      expect(base.gitConnections, hasLength(1));

      await base.removeServer('test');
      expect(base.gitConnections, isEmpty);
    });

    test(
      'server removal clears scoped roots and ignores in-flight loads',
      () async {
        SharedPreferences.setMockInitialValues({});
        final completer = Completer<http.Response>();
        final state = AppState(
          api: ApiService(
            client: ApiClient.withClient(
              MockClient((req) async {
                if (req.url.path == '/api/settings/clone-root') {
                  return completer.future;
                }
                return _json(404, {'error': 'unexpected ${req.url.path}'});
              }),
            ),
          ),
        );
        final base = AppState.test(
          api: state.api,
          cloneRoot: '/keep',
          worktreeRoot: '/keep-wt',
          projectRoot: '/keep-p',
        );
        final load = base.loadCloneRoot();
        await pumpEventQueue();

        await base.removeServer('test');
        expect(base.cloneRoot, isNull);
        expect(base.worktreeRoot, isNull);
        expect(base.projectRoot, isNull);

        completer.complete(_json(200, {'path': '/old/clones'}));
        await load;
        await pumpEventQueue();
        expect(base.cloneRoot, isNull);
      },
    );

    test('in-flight user list does not write after server removal', () async {
      SharedPreferences.setMockInitialValues({});
      final completer = Completer<http.Response>();
      final state = AppState(
        api: ApiService(
          client: ApiClient.withClient(
            MockClient((req) async {
              if (req.url.path == '/api/users') {
                return completer.future;
              }
              return _json(404, {'error': 'unexpected ${req.url.path}'});
            }),
          ),
        ),
      );
      final base = AppState.test(api: state.api);
      final load = base.loadUsers();
      await pumpEventQueue();

      await base.removeServer('test');
      completer.complete(
        _json(200, [
          {
            'id': 9,
            'username': 'stale',
            'role': 'user',
            'totp_enabled': false,
            'provider_id': 'devin-cli',
            'provider_command': 'devin',
          },
        ]),
      );
      await load;
      await pumpEventQueue();
      expect(base.users, isEmpty);
    });
  });

  group('Projects and threads', () {
    test('loadProjects starts projects and groups together', () async {
      final projects = Completer<http.Response>();
      final groups = Completer<http.Response>();
      final requested = <String>[];
      final client = ApiClient.withClient(
        MockClient((req) async {
          requested.add(req.url.path);
          if (req.url.path == '/api/projects') return projects.future;
          if (req.url.path == '/api/project-groups') return groups.future;
          return _json(404, {'error': 'unexpected request to ${req.url.path}'});
        }),
      );
      final base = AppState.test(api: ApiService(client: client));

      final load = base.loadProjects();
      await _waitFor(
        () =>
            requested.contains('/api/projects') &&
            requested.contains('/api/project-groups'),
      );

      projects.complete(_json(200, []));
      groups.complete(_json(200, []));
      await load;
      expect(base.projects, isEmpty);
    });

    test(
      'loadProjects waits to page groups until the first chunk merges',
      () async {
        final projects = Completer<http.Response>();
        final offsets = <String>[];
        var projectRequests = 0;
        final client = ApiClient.withClient(
          MockClient((req) async {
            if (req.url.path == '/api/projects') {
              projectRequests++;
              offsets.add(req.url.queryParameters['offset'] ?? '0');
              if (projectRequests == 1) return projects.future;
              return _json(200, []);
            }
            if (req.url.path == '/api/project-groups') {
              return _json(200, [
                {'id': 1, 'name': 'group', 'position': 0, 'created_at': ''},
              ]);
            }
            return _json(404, {
              'error': 'unexpected request to ${req.url.path}',
            });
          }),
        );
        final base = AppState.test(api: ApiService(client: client));
        final chunk = List.generate(
          50,
          (i) => {
            'id': i + 1,
            'name': 'p${i + 1}',
            'path': '/x${i + 1}',
            'created_at': '',
            'updated_at': '',
          },
        );

        final load = base.loadProjects();
        await _waitFor(() => projectRequests == 1);
        await pumpEventQueue();
        expect(projectRequests, 1);

        projects.complete(_json(200, chunk));
        await load;
        await _waitFor(() => projectRequests == 2);
        expect(offsets, ['0', '50']);
      },
    );

    test('selectProject sets active and loads threads', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, [
              {
                'id': 'a',
                'title': 't',
                'project_id': 1,
                'model': '',
                'permission_mode': 'normal',
                'created_at': '',
                'updated_at': '',
              },
            ]),
            _json(200, []),
          ]),
        ),
      );
      final base = AppState.test(
        api: state.api,
        projects: [
          Project(id: 1, name: 'p', path: '/x', createdAt: '', updatedAt: ''),
        ],
      );
      base.setView(AppView.app);
      await base.selectProject(1);
      expect(base.activeProjectId, 1);
      expect(base.threads, hasLength(1));
      expect(base.page, MainPage.threads);
    });

    test('selectProject starts project threads in parallel', () async {
      final userThreads = Completer<http.Response>();
      final projectThreads = Completer<http.Response>();
      final requested = <String>[];
      final client = ApiClient.withClient(
        MockClient((req) async {
          requested.add(req.url.path);
          if (req.url.path == '/api/threads') return userThreads.future;
          if (req.url.path == '/api/thread-groups') return _json(200, []);
          if (req.url.path == '/api/projects/1/threads') {
            return projectThreads.future;
          }
          if (req.url.path == '/api/threads/runs') {
            return _json(200, {'running_ids': []});
          }
          return _json(404, {'error': 'unexpected request to ${req.url.path}'});
        }),
      );
      final base = AppState.test(
        api: ApiService(client: client),
        projects: [
          Project(id: 1, name: 'p', path: '/x', createdAt: '', updatedAt: ''),
        ],
      );
      base.setView(AppView.app);

      final selection = base.selectProject(1);
      await _waitFor(
        () =>
            requested.contains('/api/threads') &&
            requested.contains('/api/projects/1/threads'),
      );
      projectThreads.complete(
        _json(200, [
          {
            'id': 'project-thread',
            'title': 'project',
            'project_id': 1,
            'model': '',
            'permission_mode': 'normal',
            'created_at': '',
            'updated_at': '',
          },
        ]),
      );
      await pumpEventQueue();
      expect(base.threads, isEmpty);

      userThreads.complete(_json(200, []));
      await selection;
      expect(base.threads.single.id, 'project-thread');
    });

    test('selectProject preserves active thread and project', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, [
              {
                'id': 'a',
                'title': 't',
                'project_id': 1,
                'model': '',
                'permission_mode': 'normal',
                'created_at': '',
                'updated_at': '',
              },
            ]),
            _json(200, []),
          ]),
        ),
      );
      final base = AppState.test(
        api: state.api,
        projects: [
          Project(id: 1, name: 'p1', path: '/x', createdAt: '', updatedAt: ''),
          Project(id: 2, name: 'p2', path: '/y', createdAt: '', updatedAt: ''),
        ],
        activeProjectId: 1,
        activeThreadId: 'a',
        activeThreadDetail: ThreadDetail(
          thread: Thread(
            id: 'a',
            title: 't',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
        ),
      );
      base.setView(AppView.app);
      base.setComposerMode(ComposerMode.ask);
      base.setComposerText('draft text');
      base.addAttachments([
        (filename: 'f.txt', mime: 'text/plain', bytes: Uint8List.fromList([1])),
      ]);

      await base.selectProject(2);
      expect(base.activeThreadId, 'a');
      expect(base.activeProjectId, 1);
      expect(base.composerText, 'draft text');
      expect(base.attachments, hasLength(1));
      expect(base.threads, hasLength(1));
    });

    test('stale in-flight thread load cannot write after reset', () async {
      SharedPreferences.setMockInitialValues({});
      final pending = Completer<List<Thread>>();
      final api = _StreamableApiService(
        ApiClient.withClient(
          MockClient((_) async => _json(404, {'error': 'none'})),
        ),
      );
      api.listThreadsBuilder = () => pending.future;
      final state = AppState.test(api: api);

      final refresh = state.refreshThreadsAndGroups();
      expect(api.listThreadsCalls, 1);

      // A server switch resets thread state; the post-switch data load
      // unwinds when me() 404s.
      state.multiServerState.addTestConnection(
        ServerProfile(
          id: 'other',
          label: 'other',
          baseUrl: 'http://other',
          username: 'owner',
          token: 'token',
          createdAt: DateTime.fromMillisecondsSinceEpoch(0),
        ),
        ApiService(
          client: _clientFor([
            _json(200, {}),
            _json(404, {'error': 'none'}),
          ]),
        ),
      );
      final switching = state.switchServer('other');
      pending.complete([
        Thread(
          id: 'stale',
          title: 'stale',
          projectId: 1,
          model: '',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
        ),
      ]);
      await refresh;
      await switching;

      expect(state.threads, isEmpty);

      // The loading flag must also be cleared so the next target can load
      // instead of early-returning on a stuck flag. Switching back to the
      // original server puts the same api under test again.
      api.listThreadsBuilder = () async => [];
      await state.switchServer('test');
      await state.loadMoreThreads();
      expect(api.listThreadsCalls, 2);
    });

    test('mid-session 401 clears the token', () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState.test(
        api: ApiService(client: _clientFor([http.Response('expired', 401)])),
        activeProjectId: 1,
        setupStatus: const SetupStatus(
          setupRequired: true,
          setupCompleted: false,
          ownerRecoveryAvailable: true,
        ),
      );
      await state.openThread('a');
      expect(state.globalError, isEmpty);
      expect(state.setupStatus?.ownerRecoveryAvailable, isTrue);
      expect(
        state.serverProfiles.firstWhere((p) => p.id == 'test').token,
        isEmpty,
      );
    });

    test('run events 401 clears the session', () async {
      SharedPreferences.setMockInitialValues({});
      final api = _StreamableApiService(
        ApiClient.withClient(
          MockClient((req) async {
            if (req.url.path == '/healthz') return _json(200, {});
            if (req.url.path == '/api/server/version') {
              return _json(200, {'version': 'test'});
            }
            return _json(404, {'error': 'unexpected ${req.url.path}'});
          }),
        ),
      );
      api.runEventsBuilder = () =>
          Stream<SseEvent>.error(ApiException('expired', 401));
      final state = AppState.test(
        api: api,
        user: User(
          id: 1,
          username: 'member',
          role: 'user',
          totpEnabled: false,
          providerId: 'devin-cli',
          providerCommand: 'devin',
        ),
      );
      addTearDown(state.dispose);

      await state.checkConnection();
      await pumpEventQueue();

      expect(state.user, isNull);
      expect(
        state.serverProfiles.firstWhere((p) => p.id == 'test').token,
        isEmpty,
      );
      expect(api.watchRunEventsCalls, 1);
    });

    test('authentication gate skips workspace data loads', () async {
      SharedPreferences.setMockInitialValues({});
      final paths = <String>[];
      final api = _StreamableApiService(
        ApiClient.withClient(
          MockClient((req) async {
            paths.add(req.url.path);
            return _json(200, const []);
          }),
        ),
      );
      final state = AppState.test(
        api: api,
        authRequired: true,
        activeProjectId: 1,
        threads: [
          Thread(
            id: 'a',
            title: 'a',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
        ],
      );
      addTearDown(state.dispose);

      await state.loadProjects();
      await state.loadMoreProjects();
      await state.loadProjectGroups();
      await state.refreshThreadsAndGroups();
      await state.ensureThreadStoreLoaded('a');
      await state.openThread('a');
      await state.refreshRunningThreads();

      expect(api.listThreadsCalls, 0);
      expect(
        paths.where(
          (path) =>
              path.startsWith('/api/projects') ||
              path.startsWith('/api/threads'),
        ),
        isEmpty,
      );
    });

    test('authentication gate stops git polling', () {
      fakeAsync((async) {
        SharedPreferences.setMockInitialValues({});
        final paths = <String>[];
        final state = AppState.test(
          api: ApiService(
            client: ApiClient.withClient(
              MockClient((req) async {
                paths.add(req.url.path);
                return _json(200, const {});
              }),
            ),
          ),
          authRequired: true,
          activeProjectId: 1,
        );
        state.startGitRefresh();
        async.elapse(const Duration(seconds: 5));
        async.flushMicrotasks();
        state.dispose();

        expect(paths.where((path) => path.contains('/git')), isEmpty);
      });
    });

    test('mid-session 403 from an owner-gated route keeps the token', () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState.test(
        api: ApiService(client: _clientFor([http.Response('forbidden', 403)])),
        activeProjectId: 1,
      );
      await state.openThread('a');
      expect(state.globalError, isNotEmpty);
      expect(
        state.serverProfiles.firstWhere((p) => p.id == 'test').token,
        'token',
      );
    });

    test('background thread errors coexist with user errors', () async {
      SharedPreferences.setMockInitialValues({});
      var fail = true;
      final api = _StreamableApiService(
        ApiClient.withClient(MockClient((_) async => _json(200, []))),
      );
      api.listThreadsBuilder = () async {
        if (fail) throw ApiException('list down', 500);
        return [];
      };
      final state = AppState.test(api: api);
      addTearDown(state.dispose);

      await state.refreshThreadsAndGroups();
      expect(state.globalError, 'list down');

      state.setGlobalError('user op failed');
      expect(state.globalError, contains('list down'));
      expect(state.globalError, contains('user op failed'));

      fail = false;
      await state.refreshThreadsAndGroups();
      expect(state.globalError, 'user op failed');

      state.clearGlobalError();
      expect(state.globalError, isEmpty);
    });

    test('git refresh success does not clear unrelated errors', () {
      fakeAsync((async) {
        SharedPreferences.setMockInitialValues({});
        final state = AppState.test(
          api: ApiService(
            client: _clientFor([
              _json(200, {
                'is_repo': true,
                'branch': 'main',
                'worktree_path': '/x',
                'toplevel': '/x',
                'common_dir': '/x/.git',
                'ahead': 0,
                'behind': 0,
              }),
            ]),
          ),
          activeProjectId: 1,
        );
        addTearDown(state.dispose);

        state.setGlobalError('user op failed');
        state.startGitRefresh();
        async.elapse(const Duration(seconds: 6));

        expect(state.globalError, 'user op failed');
        state.stopGitRefresh();
      });
    });

    test(
      'selectProject preserves default draft when no thread is active',
      () async {
        final state = AppState(
          api: ApiService(client: _clientFor([_json(200, []), _json(200, [])])),
        );
        final base = AppState.test(
          api: state.api,
          projects: [
            Project(id: 1, name: 'p', path: '/x', createdAt: '', updatedAt: ''),
          ],
        );
        base.setView(AppView.app);
        base.setComposerText('draft text');
        base.addAttachments([
          (
            filename: 'f.txt',
            mime: 'text/plain',
            bytes: Uint8List.fromList([1]),
          ),
        ]);

        await base.selectProject(1);
        expect(base.activeProjectId, 1);
        expect(base.composerText, 'draft text');
        expect(base.attachments, hasLength(1));
        expect(base.activeThreadId, isNull);
      },
    );

    test('selectAllProjects preserves active thread and project', () async {
      final state = AppState(
        api: ApiService(client: _clientFor([_json(200, []), _json(200, [])])),
      );
      final base = AppState.test(
        api: state.api,
        projects: [
          Project(id: 1, name: 'p', path: '/x', createdAt: '', updatedAt: ''),
        ],
        activeProjectId: 1,
        activeThreadId: 'a',
        activeThreadDetail: ThreadDetail(
          thread: Thread(
            id: 'a',
            title: 't',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
        ),
      );
      base.setView(AppView.app);
      await base.selectAllProjects();
      expect(base.activeThreadId, 'a');
      expect(base.activeProjectId, 1);
      expect(base.page, MainPage.threads);
    });

    test(
      'refreshThreadsAndGroups updates cached threads without evicting project threads',
      () async {
        final api = _StreamableApiService(
          ApiClient.withClient(
            MockClient((req) async {
              if (req.url.path == '/api/thread-groups') return _json(200, []);
              return _json(404, {
                'error': 'unexpected request to ${req.url.path}',
              });
            }),
          ),
        );
        api.listThreadsBuilder = () async => [
          Thread(
            id: 'a',
            title: 'fresh title',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '2026-01-02T00:00:00Z',
            unread: false,
          ),
        ];
        final state = AppState.test(
          api: api,
          threads: [
            Thread(
              id: 'a',
              title: 'stale title',
              projectId: 1,
              model: '',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '2026-01-01T00:00:00Z',
            ),
            Thread(
              id: 'older',
              title: 'needs review',
              projectId: 1,
              model: '',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '2026-01-01T00:00:00Z',
              lastMessageRole: 'assistant',
            ),
          ],
          activeProjectId: 1,
        );

        await state.refreshThreadsAndGroups();

        expect(state.threads, hasLength(2));
        final fresh = state.threads.singleWhere((t) => t.id == 'a');
        expect(fresh.title, 'fresh title');
        expect(fresh.unread, isFalse);
        final older = state.threads.singleWhere((t) => t.id == 'older');
        expect(older.unread, isTrue);
      },
    );

    test('loadMoreProjectThreads appends chunk', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, [
              {
                'id': 'a',
                'title': 't',
                'project_id': 1,
                'model': '',
                'permission_mode': 'normal',
                'created_at': '',
                'updated_at': '',
              },
            ]),
          ]),
        ),
      );
      final base = AppState.test(
        api: state.api,
        projects: [
          Project(id: 1, name: 'p', path: '/x', createdAt: '', updatedAt: ''),
        ],
        activeProjectId: 1,
      );
      base.setView(AppView.app);
      expect(base.hasMoreProjectThreads(1), isTrue);
      await base.loadMoreProjectThreads(1);
      expect(base.threads, hasLength(1));
      expect(base.hasMoreProjectThreads(1), isFalse);
    });

    test('createProject adds to list and selects it', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, {
              'id': 2,
              'name': 'p2',
              'path': '/y',
              'created_at': '',
              'updated_at': '',
            }),
            _json(200, []),
            _json(200, []),
          ]),
        ),
      );
      final base = AppState.test(
        api: state.api,
        projects: [
          Project(id: 1, name: 'p1', path: '/x', createdAt: '', updatedAt: ''),
        ],
      );
      base.setView(AppView.app);
      await base.createProject(name: 'p2', path: '/y');
      expect(base.projects, hasLength(2));
      expect(base.activeProjectId, 2);
    });

    test('loadMoreProjects appends chunk', () async {
      final chunk = List.generate(
        50,
        (i) => {
          'id': i + 1,
          'name': 'p${i + 1}',
          'path': '/x',
          'created_at': '',
          'updated_at': '',
        },
      );
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, chunk),
            _json(200, []),
            _json(200, [
              {
                'id': 51,
                'name': 'p51',
                'path': '/y',
                'created_at': '',
                'updated_at': '',
              },
            ]),
          ]),
        ),
      );
      // The default uncategorized filter eagerly pages every project; the
      // "All" filter keeps lazy pagination so chunk appending is visible.
      final base = AppState.test(api: state.api, selectedProjectGroupId: null);
      base.setView(AppView.app);
      await base.loadProjects();
      expect(base.projects, hasLength(50));
      expect(base.hasMoreProjects, isTrue);
      await base.loadMoreProjects();
      expect(base.projects, hasLength(51));
      expect(base.hasMoreProjects, isFalse);
    });

    test('deleteProject removes project and selects another', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([_json(200, {}), _json(200, []), _json(200, [])]),
        ),
      );
      final base = AppState.test(
        api: state.api,
        projects: [
          Project(id: 1, name: 'p1', path: '/x', createdAt: '', updatedAt: ''),
          Project(id: 2, name: 'p2', path: '/y', createdAt: '', updatedAt: ''),
        ],
        threads: [
          Thread(
            id: 'deleted-project-thread',
            title: 't',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
          Thread(
            id: 'other-project-thread',
            title: 't',
            projectId: 2,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
        ],
        activeProjectId: 1,
      );
      base.setView(AppView.app);
      await base.deleteProject(1);
      expect(base.projects, hasLength(1));
      expect(base.activeProjectId, 2);
      expect(base.threads.single.id, 'other-project-thread');
    });

    test(
      'deleteProject does not clear active thread from a different project',
      () async {
        final state = AppState(
          api: ApiService(
            client: _clientFor([
              _json(200, {}),
              _json(200, []),
              _json(200, []),
            ]),
          ),
        );
        final base = AppState.test(
          api: state.api,
          projects: [
            Project(
              id: 1,
              name: 'p1',
              path: '/x',
              createdAt: '',
              updatedAt: '',
            ),
            Project(
              id: 2,
              name: 'p2',
              path: '/y',
              createdAt: '',
              updatedAt: '',
            ),
          ],
          activeProjectId: 1,
          activeThreadId: 'a',
          activeThreadDetail: ThreadDetail(
            thread: Thread(
              id: 'a',
              title: 't',
              projectId: 1,
              model: '',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
          ),
        );
        base.setView(AppView.app);
        await base.deleteProject(2);
        expect(base.projects, hasLength(1));
        expect(base.activeThreadId, 'a');
        expect(base.activeProjectId, 1);
      },
    );

    test(
      'checkConnection sets connected and serverVersion on success',
      () async {
        final state = AppState(
          api: ApiService(
            client: _clientFor([
              _json(200, {'status': 'ok'}),
              _json(200, {'version': '0.31.0'}),
            ]),
          ),
        );
        final base = AppState.test(api: state.api);
        base.setView(AppView.app);
        await base.checkConnection();
        expect(base.connectionStatus, ConnectionStatus.connected);
        expect(base.serverVersion, '0.31.0');
      },
    );

    test('checkConnection sets disconnected on failure', () async {
      final state = AppState(
        api: ApiService(client: _clientFor([http.Response('', 500)])),
      );
      final base = AppState.test(api: state.api);
      base.setView(AppView.app);
      await base.checkConnection();
      expect(base.connectionStatus, ConnectionStatus.disconnected);
    });

    test(
      'checkConnection keeps connected when version endpoint fails',
      () async {
        final state = AppState(
          api: ApiService(
            client: _clientFor([
              _json(200, {'status': 'ok'}),
              http.Response('', 500),
            ]),
          ),
        );
        final base = AppState.test(api: state.api);
        base.setView(AppView.app);
        await base.checkConnection();
        expect(base.connectionStatus, ConnectionStatus.connected);
        expect(base.serverVersion, isNull);
      },
    );

    test(
      'checkConnection clears serverVersion when server becomes unreachable',
      () async {
        final state = AppState(
          api: ApiService(client: _clientFor([http.Response('', 500)])),
        );
        final base = AppState.test(api: state.api, serverVersion: '0.31.0');
        base.setView(AppView.app);
        await base.checkConnection();
        expect(base.connectionStatus, ConnectionStatus.disconnected);
        expect(base.serverVersion, isNull);
      },
    );

    test('reorderProjects reorders list and calls API', () async {
      final state = AppState(
        api: ApiService(client: _clientFor([_json(200, {})])),
      );
      final base = AppState.test(
        api: state.api,
        projects: [
          Project(id: 1, name: 'p1', path: '/x', createdAt: '', updatedAt: ''),
          Project(id: 2, name: 'p2', path: '/y', createdAt: '', updatedAt: ''),
          Project(id: 3, name: 'p3', path: '/z', createdAt: '', updatedAt: ''),
        ],
      );
      base.setView(AppView.app);
      await base.reorderProjects([3, 1, 2]);
      expect(base.projects.map((p) => p.id).toList(), [3, 1, 2]);
    });

    test('reorderProjects keeps pinned projects first', () async {
      final state = AppState(
        api: ApiService(client: _clientFor([_json(200, {})])),
      );
      final base = AppState.test(
        api: state.api,
        projects: [
          Project(id: 1, name: 'p1', path: '/x', createdAt: '', updatedAt: ''),
          Project(
            id: 2,
            name: 'p2',
            path: '/y',
            pinned: true,
            createdAt: '',
            updatedAt: '',
          ),
        ],
      );
      base.setView(AppView.app);
      await base.reorderProjects([1, 2]);
      expect(base.projects.map((p) => p.id).toList(), [2, 1]);
    });

    test('openRenameProjectDialog sets dialog and initial name', () {
      final state = AppState.test(
        projects: [
          Project(id: 1, name: 'p', path: '/x', createdAt: '', updatedAt: ''),
        ],
      );
      state.openRenameProjectDialog(1, 'p');
      expect(state.dialog, DialogKind.renameProject);
      expect(state.renameProjectId, 1);
      expect(state.renameInitialName, 'p');
    });

    test('renameProject updates project list and closes dialog', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, {
              'id': 1,
              'name': 'renamed',
              'path': '/x',
              'created_at': '',
              'updated_at': '',
            }),
          ]),
        ),
      );
      final base = AppState.test(
        api: state.api,
        projects: [
          Project(id: 1, name: 'p', path: '/x', createdAt: '', updatedAt: ''),
        ],
      );
      base.setView(AppView.app);
      base.openRenameProjectDialog(1, 'p');
      await base.renameProject(1, 'renamed');
      expect(base.projects.first.name, 'renamed');
      expect(base.dialog, DialogKind.none);
      expect(base.renameProjectId, isNull);
    });

    test('openRenameThreadDialog sets dialog and initial name', () {
      final state = AppState.test(
        threads: [
          Thread(
            id: 'a',
            title: 't',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
        ],
      );
      state.openRenameThreadDialog('a', 't');
      expect(state.dialog, DialogKind.renameThread);
      expect(state.renameThreadId, 'a');
      expect(state.renameInitialName, 't');
    });

    test('renameThread updates thread title and closes dialog', () async {
      final state = AppState(
        api: ApiService(client: _clientFor([_json(200, {})])),
      );
      final base = AppState.test(
        api: state.api,
        threads: [
          Thread(
            id: 'a',
            title: 't',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
        ],
      );
      base.openRenameThreadDialog('a', 't');
      await base.renameThread('a', 'renamed');
      expect(base.threads.first.title, 'renamed');
      expect(base.dialog, DialogKind.none);
      expect(base.renameThreadId, isNull);
    });

    test('pinProject toggles pinned and sorts projects', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, {
              'id': 2,
              'name': 'p2',
              'path': '/y',
              'pinned': true,
              'position': 1,
              'created_at': '',
              'updated_at': '',
            }),
          ]),
        ),
      );
      final base = AppState.test(
        api: state.api,
        projects: [
          Project(
            id: 1,
            name: 'p1',
            path: '/x',
            position: 0,
            createdAt: '',
            updatedAt: '',
          ),
          Project(
            id: 2,
            name: 'p2',
            path: '/y',
            position: 1,
            createdAt: '',
            updatedAt: '',
          ),
        ],
      );
      base.setView(AppView.app);
      await base.pinProject(2, true);
      expect(base.projects.first.id, 2);
      expect(base.projects.first.pinned, isTrue);
      expect(base.projects.last.id, 1);
    });

    test('pinThread toggles pinned and sorts threads', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, {
              'id': 'a',
              'title': 't',
              'project_id': 1,
              'model': '',
              'permission_mode': 'normal',
              'pinned': true,
              'created_at': '',
              'updated_at': '2026-01-02T00:00:00Z',
            }),
          ]),
        ),
      );
      final base = AppState.test(
        api: state.api,
        threads: [
          Thread(
            id: 'a',
            title: 't',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '2026-01-01T00:00:00Z',
          ),
          Thread(
            id: 'b',
            title: 't',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '2026-01-02T00:00:00Z',
          ),
        ],
      );
      base.setView(AppView.app);
      await base.pinThread('a', true);
      expect(base.threads.first.id, 'a');
      expect(base.threads.first.pinned, isTrue);
      expect(base.threads.first.updatedAt, '2026-01-02T00:00:00Z');
      expect(base.threads.last.id, 'b');
    });

    test('openThread loads detail and updates active project', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, {
              'thread': {
                'id': 'a',
                'title': 't',
                'project_id': 1,
                'model': 'glm-5-2',
                'permission_mode': 'normal',
                'created_at': '',
                'updated_at': '',
              },
              'messages': [],
            }),
            _json(200, {'project_id': 1, 'path': '/x'}),
            _json(200, []),
            _json(200, []),
          ]),
        ),
      );
      final base = AppState.test(
        api: state.api,
        projects: [
          Project(id: 1, name: 'p', path: '/x', createdAt: '', updatedAt: ''),
        ],
      );
      await base.openThread('a');
      expect(base.activeThreadId, 'a');
      expect(base.activeThreadDetail, isNotNull);
      expect(base.selectedModel, 'glm-5-2');
      expect(base.activeProjectId, 1);
    });

    test('openThread refresh keeps already loaded project threads', () async {
      final client = ApiClient.withClient(
        MockClient((req) async {
          if (req.url.path == '/api/threads/a') {
            return _json(200, {
              'thread': {
                'id': 'a',
                'title': 'active',
                'project_id': 1,
                'model': '',
                'permission_mode': 'normal',
                'created_at': '',
                'updated_at': '',
              },
              'messages': [],
              'total_messages': 0,
            });
          }
          if (req.url.path == '/api/threads/a/project') {
            return _json(200, {'project_id': 1, 'path': '/x'});
          }
          if (req.url.path == '/api/thread-groups') return _json(200, []);
          if (req.url.path == '/api/projects/1/threads') {
            return _json(200, [
              {
                'id': 'older',
                'title': 'needs review',
                'project_id': 1,
                'model': '',
                'permission_mode': 'normal',
                'created_at': '',
                'updated_at': '2026-01-01T00:00:00Z',
                'last_message_role': 'assistant',
                'unread': true,
              },
            ]);
          }
          if (req.url.path == '/api/threads/a/context') {
            return _json(200, {
              'used_tokens': 0,
              'context_limit': 0,
              'output_limit': 0,
              'has_session': false,
            });
          }
          return _json(404, {'error': 'unexpected request to ${req.url.path}'});
        }),
      );
      final api = _StreamableApiService(client)
        ..runResponse = {'status': 'idle'};
      final state = AppState.test(
        api: api,
        projects: [
          Project(id: 1, name: 'p', path: '/x', createdAt: '', updatedAt: ''),
        ],
        activeProjectId: 1,
      );

      await state.loadMoreProjectThreads(1);
      expect(state.threads.single.id, 'older');
      await state.openThread('a');

      final older = state.threads.where((t) => t.id == 'older');
      expect(older, hasLength(1));
      expect(older.single.unread, isTrue);
      expect(api.listThreadsCalls, 0);
    });

    test('openThread preserves composer draft and attachments', () async {
      final client = _clientFor([
        _json(200, {
          'thread': {
            'id': 'b',
            'title': 't',
            'project_id': 1,
            'model': 'glm-5-2',
            'permission_mode': 'normal',
            'created_at': '',
            'updated_at': '',
          },
          'messages': [],
        }),
        _json(200, {'project_id': 1, 'path': '/x'}),
        _json(200, []),
        _json(200, []),
        _json(200, []),
        _json(200, {
          'used_tokens': 0,
          'context_limit': 0,
          'output_limit': 0,
          'has_session': false,
        }),
        _json(200, {
          'thread': {
            'id': 'a',
            'title': 't',
            'project_id': 1,
            'model': 'glm-5-2',
            'permission_mode': 'normal',
            'created_at': '',
            'updated_at': '',
          },
          'messages': [],
        }),
        _json(200, {'project_id': 1, 'path': '/x'}),
        _json(200, []),
        _json(200, []),
      ]);
      final api = _StreamableApiService(client)
        ..runResponse = {'status': 'running'}
        ..eventsBuilder = () => Stream<SseEvent>.empty();
      final base = AppState.test(
        api: api,
        projects: [
          Project(id: 1, name: 'p', path: '/x', createdAt: '', updatedAt: ''),
        ],
        activeThreadId: 'a',
      );
      base.setView(AppView.app);
      base.setComposerMode(ComposerMode.ask);
      base.setComposerText('draft text');
      base.addAttachments([
        (filename: 'f.txt', mime: 'text/plain', bytes: Uint8List.fromList([1])),
      ]);

      await base.openThread('b');
      expect(base.activeThreadId, 'b');

      await base.openThread('a');
      expect(base.activeThreadId, 'a');
      expect(base.composerText, 'draft text');
      expect(base.composerMode, ComposerMode.ask);
      expect(base.attachments, hasLength(1));
      expect(base.attachments.first.filename, 'f.txt');
    });

    test('openThread logs its duration in debug mode', () async {
      if (!kDebugMode) return;

      final original = debugPrint;
      final logs = <String>[];
      debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
      debugLogSink = (message) => debugPrint(message);
      debugLogEnabled = true;
      addTearDown(() {
        debugPrint = original;
        debugLogSink = null;
        debugLogEnabled = false;
      });

      final client = _clientFor([
        _json(200, {
          'thread': {
            'id': 'a',
            'title': 't',
            'project_id': 1,
            'model': 'glm-5-2',
            'permission_mode': 'normal',
            'provider_id': '',
            'created_at': '',
            'updated_at': '',
          },
          'messages': [],
          'total_messages': 0,
        }),
        _json(200, {'project_id': 1, 'path': '/x'}),
        _json(200, []),
        _json(200, []),
        _json(200, {
          'thread': {
            'id': 'a',
            'title': 't',
            'project_id': 1,
            'model': 'glm-5-2',
            'permission_mode': 'normal',
            'provider_id': '',
            'created_at': '',
            'updated_at': '',
          },
          'messages': [],
          'total_messages': 0,
        }),
      ]);
      final api = _StreamableApiService(client)
        ..runResponse = {'status': 'idle'};
      final state = AppState.test(
        api: api,
        projects: [
          Project(id: 1, name: 'p', path: '/x', createdAt: '', updatedAt: ''),
        ],
        activeProjectId: 1,
      );

      await state.openThread('a');

      expect(logs, anyElement(matches(RegExp(r'^Thread a opened in \d+ms$'))));
    });

    test('openThread duration includes initial message load', () async {
      if (!kDebugMode) return;

      final original = debugPrint;
      final logs = <String>[];
      debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
      debugLogSink = (message) => debugPrint(message);
      debugLogEnabled = true;
      addTearDown(() {
        debugPrint = original;
        debugLogSink = null;
        debugLogEnabled = false;
      });

      final messagesCompleter = Completer<MessagePage>();
      final client = _clientFor([
        _json(200, {
          'thread': {
            'id': 'a',
            'title': 't',
            'project_id': 1,
            'model': 'glm-5-2',
            'permission_mode': 'normal',
            'provider_id': '',
            'created_at': '',
            'updated_at': '',
          },
          'messages': [],
          'total_messages': 1,
        }),
        _json(200, {'project_id': 1, 'path': '/x'}),
        _json(200, []),
        _json(200, []),
        _json(200, {
          'thread': {
            'id': 'a',
            'title': 't',
            'project_id': 1,
            'model': 'glm-5-2',
            'permission_mode': 'normal',
            'provider_id': '',
            'created_at': '',
            'updated_at': '',
          },
          'messages': [],
          'total_messages': 1,
        }),
      ]);
      final api = _StreamableApiService(client)
        ..runResponse = {'status': 'idle'}
        ..messagesResponse = messagesCompleter.future;
      final state = AppState.test(
        api: api,
        projects: [
          Project(id: 1, name: 'p', path: '/x', createdAt: '', updatedAt: ''),
        ],
        activeProjectId: 1,
      );

      final openFuture = state.openThread('a');
      await pumpEventQueue();

      expect(api.getThreadMessagesCalls, 1);
      expect(
        logs,
        isNot(anyElement(matches(RegExp(r'^Thread a opened in \d+ms$')))),
      );

      messagesCompleter.complete(
        MessagePage(
          messages: [
            Message(id: 1, role: 'user', content: 'hello', model: 'glm-5-2'),
          ],
          total: 1,
        ),
      );
      await openFuture;

      expect(logs, anyElement(matches(RegExp(r'^Thread a opened in \d+ms$'))));
    });

    test(
      'openThread does not log when initial messages fail to load',
      () async {
        if (!kDebugMode) return;

        final original = debugPrint;
        final logs = <String>[];
        debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
        addTearDown(() => debugPrint = original);

        final client = _clientFor([
          _json(200, {
            'thread': {
              'id': 'a',
              'title': 't',
              'project_id': 1,
              'model': 'glm-5-2',
              'permission_mode': 'normal',
              'provider_id': '',
              'created_at': '',
              'updated_at': '',
            },
            'messages': [],
            'total_messages': 1,
          }),
          _json(200, {'project_id': 1, 'path': '/x'}),
          _json(200, []),
          _json(200, []),
          _json(200, {
            'thread': {
              'id': 'a',
              'title': 't',
              'project_id': 1,
              'model': 'glm-5-2',
              'permission_mode': 'normal',
              'provider_id': '',
              'created_at': '',
              'updated_at': '',
            },
            'messages': [],
            'total_messages': 1,
          }),
        ]);
        final messagesCompleter = Completer<MessagePage>();
        final api = _StreamableApiService(client)
          ..runResponse = {'status': 'idle'}
          ..messagesResponse = messagesCompleter.future;
        final state = AppState.test(
          api: api,
          projects: [
            Project(id: 1, name: 'p', path: '/x', createdAt: '', updatedAt: ''),
          ],
          activeProjectId: 1,
        );

        final openFuture = state.openThread('a');
        await pumpEventQueue();
        messagesCompleter.completeError(Exception('network down'));
        await openFuture;

        expect(
          logs,
          isNot(anyElement(matches(RegExp(r'^Thread a opened in \d+ms$')))),
        );
        expect(state.globalError, contains('network down'));
      },
    );

    test('createNewThread requires a project', () async {
      final state = AppState.test();
      await state.createNewThread();
      expect(state.globalError, contains('Select a project first'));
    });

    test('deleteThread clears active thread', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([_json(200, {}), _json(200, []), _json(200, [])]),
        ),
      );
      final base = AppState.test(
        api: state.api,
        activeThreadId: 'a',
        threads: [
          Thread(
            id: 'a',
            title: 't',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
        ],
      );
      await base.deleteThread('a');
      expect(base.activeThreadId, isNull);
      expect(base.threads, isEmpty);
    });

    test('deleteThread logs failure via debugPrint in debug mode', () async {
      if (!kDebugMode) return;

      final original = debugPrint;
      final logs = <String>[];
      debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
      debugLogSink = (message) => debugPrint(message);
      debugLogEnabled = true;
      addTearDown(() {
        debugPrint = original;
        debugLogSink = null;
        debugLogEnabled = false;
      });

      // A 500 response makes deleteThread throw, which the store catches.
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(500, {'error': 'boom'}),
          ]),
        ),
      );
      final base = AppState.test(api: state.api, activeThreadId: 'a');

      await base.deleteThread('a');

      expect(base.globalError, isNotEmpty);
      expect(
        logs,
        anyElement(matches(RegExp(r'threadList\.deleteThread failed.*a'))),
      );
    });

    test('saveThreadSettings updates active thread detail', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, {}),
            _json(200, {
              'thread': {
                'id': 'a',
                'title': 't',
                'project_id': 1,
                'model': 'glm-5-2',
                'permission_mode': 'normal',
                'created_at': '',
                'updated_at': '',
              },
              'messages': [],
            }),
            _json(200, []),
            _json(200, []),
          ]),
        ),
      );
      final base = AppState.test(api: state.api, activeThreadId: 'a');
      base.setSelectedModel('glm-5-2');
      base.setSelectedPermission('normal');
      await base.saveThreadSettings();
      expect(base.activeThreadDetail, isNotNull);
    });
  });

  group('Provider settings', () {
    test('saveProvider updates user and clears global error', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, {
              'id': 1,
              'username': 'owner',
              'role': 'user',
              'is_owner': true,
              'totp_enabled': false,
              'provider_id': 'devin-cli',
              'provider_command': 'devin-cli',
            }),
          ]),
        ),
      );
      final base = AppState.test(
        api: state.api,
        user: User(
          id: 1,
          username: 'owner',
          role: 'user',
          totpEnabled: false,
          providerId: 'devin-cli',
          providerCommand: 'devin',
        ),
      );
      await base.saveProvider(providerCommand: 'devin-cli');
      expect(base.user?.providerCommand, 'devin-cli');
      expect(base.globalError, isEmpty);
    });

    test(
      'saveProvider clears persisted composer selections when provider changes',
      () async {
        SharedPreferences.setMockInitialValues({
          'devinorium_selected_provider': 'opencode',
          'devinorium_selected_model': 'oc-m2',
        });
        final state = AppState(
          api: ApiService(
            client: _clientFor([
              _json(200, {
                'id': 1,
                'username': 'owner',
                'role': 'user',
                'is_owner': true,
                'totp_enabled': false,
                'provider_id': 'opencode',
                'provider_command': 'opencode',
              }),
            ]),
          ),
        );
        final base = AppState.test(
          api: state.api,
          user: User(
            id: 1,
            username: 'owner',
            role: 'user',
            totpEnabled: false,
            providerId: 'devin-cli',
            providerCommand: 'devin',
          ),
        );
        await base.saveProvider(providerId: 'opencode');
        await Future.delayed(Duration.zero);

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('devinorium_selected_provider'), isNull);
        expect(prefs.getString('devinorium_selected_model'), isNull);
        expect(base.selectedProvider, 'opencode');
      },
    );

    test(
      'saveProvider does not copy the outgoing command when switching',
      () async {
        String? updateBody;
        final api = ApiService(
          client: ApiClient.withClient(
            MockClient((req) async {
              if (req.url.path == '/api/auth/me') {
                updateBody = req.body;
              }
              return _json(200, {
                'id': 1,
                'username': 'owner',
                'role': 'user',
                'is_owner': true,
                'totp_enabled': false,
                'provider_id': 'opencode',
                'provider_command': 'opencode',
              });
            }),
          ),
        );
        final base = AppState.test(
          api: api,
          user: User(
            id: 1,
            username: 'owner',
            role: 'user',
            totpEnabled: false,
            isOwner: true,
            providerId: 'devin-cli',
            providerCommand: 'devin-custom',
          ),
        );

        await base.saveProvider(providerId: 'opencode');

        final payload = jsonDecode(updateBody!) as Map<String, dynamic>;
        expect(payload['provider_id'], 'opencode');
        expect(payload.containsKey('provider_command'), isFalse);
      },
    );

    test('testProvider sets global error on failure', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(400, {'error': 'not found'}),
          ]),
        ),
      );
      final base = AppState.test(
        api: state.api,
        user: User(
          id: 1,
          username: 'owner',
          role: 'user',
          totpEnabled: false,
          providerId: 'devin-cli',
          providerCommand: 'devin',
        ),
      );
      try {
        await base.testProvider(providerId: 'devin-cli', command: 'devin');
        fail('expected testProvider to throw');
      } catch (_) {
        expect(base.globalError, contains('not found'));
      }
    });
  });

  group('Clone root', () {
    test('loadCloneRoot populates state and clears global error', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, {'path': '/srv/clones'}),
          ]),
        ),
      );
      final base = AppState.test(api: state.api);
      await base.loadCloneRoot();
      expect(base.cloneRoot, '/srv/clones');
      expect(base.loadingCloneRoot, isFalse);
      expect(base.globalError, isEmpty);
    });

    test('loadCloneRoot sets global error on failure', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(500, {'error': 'database failed'}),
          ]),
        ),
      );
      final base = AppState.test(api: state.api);
      await base.loadCloneRoot();
      expect(base.cloneRoot, isNull);
      expect(base.globalError, contains('database failed'));
      expect(base.loadingCloneRoot, isFalse);
    });

    test('setCloneRoot updates state and clears global error', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, {'path': '/new/clones'}),
          ]),
        ),
      );
      final base = AppState.test(
        api: state.api,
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
      await base.setCloneRoot('/new/clones');
      expect(base.cloneRoot, '/new/clones');
      expect(base.globalError, isEmpty);
      expect(base.loadingCloneRoot, isFalse);
    });

    test('setCloneRoot clears value when passed null', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, {'path': null}),
          ]),
        ),
      );
      final base = AppState.test(
        api: state.api,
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
      await base.setCloneRoot(null);
      expect(base.cloneRoot, isNull);
      expect(base.globalError, isEmpty);
    });

    test('setCloneRoot surfaces validation errors', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(400, {'error': 'path must be absolute'}),
          ]),
        ),
      );
      final base = AppState.test(
        api: state.api,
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
      await base.setCloneRoot('relative');
      expect(base.cloneRoot, isNull);
      expect(base.globalError, contains('absolute'));
    });
  });

  group('Worktree root', () {
    test('loadWorktreeRoot populates state and clears global error', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, {'path': '/srv/worktrees'}),
          ]),
        ),
      );
      final base = AppState.test(api: state.api);
      await base.loadWorktreeRoot();
      expect(base.worktreeRoot, '/srv/worktrees');
      expect(base.loadingWorktreeRoot, isFalse);
      expect(base.globalError, isEmpty);
    });

    test('loadWorktreeRoot sets global error on failure', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(500, {'error': 'database failed'}),
          ]),
        ),
      );
      final base = AppState.test(api: state.api);
      await base.loadWorktreeRoot();
      expect(base.worktreeRoot, isNull);
      expect(base.globalError, contains('database failed'));
      expect(base.loadingWorktreeRoot, isFalse);
    });

    test('setWorktreeRoot updates state and clears global error', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, {'path': '/new/worktrees'}),
          ]),
        ),
      );
      final base = AppState.test(
        api: state.api,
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
      await base.setWorktreeRoot('/new/worktrees');
      expect(base.worktreeRoot, '/new/worktrees');
      expect(base.globalError, isEmpty);
      expect(base.loadingWorktreeRoot, isFalse);
    });

    test('setWorktreeRoot restores default when passed null', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, {'path': '/home/user'}),
          ]),
        ),
      );
      final base = AppState.test(
        api: state.api,
        user: User(
          id: 1,
          username: 'owner',
          role: 'user',
          totpEnabled: false,
          isOwner: true,
          providerId: 'devin-cli',
          providerCommand: 'devin',
        ),
        worktreeRoot: '/old',
      );
      await base.setWorktreeRoot(null);
      expect(base.worktreeRoot, '/home/user');
      expect(base.globalError, isEmpty);
    });

    test('setWorktreeRoot surfaces validation errors', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(400, {'error': 'path must be absolute'}),
          ]),
        ),
      );
      final base = AppState.test(
        api: state.api,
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
      await base.setWorktreeRoot('relative');
      expect(base.worktreeRoot, isNull);
      expect(base.globalError, contains('absolute'));
    });
  });

  group('Files', () {
    test('openFilesPanel loads entries', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, [
              {'name': 'a.txt', 'is_dir': false, 'size': 1},
            ]),
          ]),
        ),
      );
      final base = AppState.test(api: state.api, activeProjectId: 1);
      await base.openFilesPanel();
      expect(base.filesPanelOpen, isTrue);
      expect(base.filesEntries, hasLength(1));
      expect(base.filesError, isEmpty);
    });

    test('openFilesPanel scopes the listing to the thread worktree', () async {
      Uri? seen;
      final state = AppState(
        api: ApiService(
          client: ApiClient.withClient(
            MockClient((req) async {
              seen = req.url;
              return _json(200, [
                {'name': 'a.txt', 'is_dir': false, 'size': 1},
              ]);
            }),
          ),
        ),
      );
      final base = AppState.test(
        api: state.api,
        activeProjectId: 1,
        activeThreadId: 't1',
        activeThreadDetail: ThreadDetail(
          thread: Thread(
            id: 't1',
            title: 't',
            projectId: 1,
            model: 'm',
            permissionMode: 'normal',
            envMode: 'worktree',
            worktreePath: '/repo/wt',
            createdAt: '',
            updatedAt: '',
          ),
          messages: const [],
        ),
      );
      await base.openFilesPanel();
      expect(seen?.queryParameters['thread_id'], 't1');
      expect(base.filesScopeKey, 'worktree:/repo/wt');
      expect(base.activeFilesScopeKey, 'worktree:/repo/wt');
      expect(base.filesEntries, hasLength(1));
    });

    test('scope falls back to the project without a worktree', () async {
      final base = AppState.test(activeProjectId: 1);
      expect(base.activeFilesScopeKey, 'project:1');
      expect(base.filesScopeKey, isNull);
      expect(base.filesScopedPath('a.txt'), 'a.txt');
    });

    test(
      'mutations stay pinned to the loaded scope during transition',
      () async {
        final requests = <http.Request>[];
        var worktree = false;
        final state = AppState.test(
          api: ApiService(
            client: ApiClient.withClient(
              MockClient((req) async {
                requests.add(req);
                if (req.url.path == '/api/files' && req.method == 'GET') {
                  return _json(200, []);
                }
                if (req.url.path == '/api/threads/t1' && req.method == 'GET') {
                  return _json(200, {
                    'thread': {
                      'id': 't1',
                      'title': 't',
                      'project_id': 1,
                      'model': 'm',
                      'permission_mode': 'normal',
                      'env_mode': worktree ? 'worktree' : 'local',
                      'worktree_path': worktree ? '/wt' : null,
                      'created_at': '',
                      'updated_at': '',
                    },
                    'messages': [],
                  });
                }
                if (req.url.path == '/api/threads/runs') {
                  return _json(200, {'running_ids': []});
                }
                if (req.url.path.endsWith('/messages')) {
                  return _json(200, {'messages': []});
                }
                return _json(
                  200,
                  req.method == 'GET' ? [] : <String, dynamic>{},
                );
              }),
            ),
          ),
          projects: [
            Project(id: 1, name: 'p', path: '/x', createdAt: '', updatedAt: ''),
          ],
          activeProjectId: 1,
          activeThreadId: 't1',
          activeThreadDetail: ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 't',
              projectId: 1,
              model: 'm',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: const [],
          ),
        );
        await state.openFilesPanel();
        expect(state.filesScopeKey, 'project:1');

        // The thread moves into a worktree but the loaded tree is still the
        // project scope until the panel reloads.
        worktree = true;
        await state.setThreadEnvMode('t1', 'worktree');
        expect(state.activeFilesScopeKey, 'worktree:/wt');
        expect(state.filesScopeKey, 'project:1');

        await state.deleteFile('a.txt');
        var del = requests.lastWhere((r) => r.url.path == '/api/files/delete');
        expect(del.url.queryParameters['path'], 'a.txt');
        expect(del.url.queryParameters['thread_id'], isNull);

        // Once reloaded under the worktree, deletes carry the absolute path.
        await state.reloadFiles();
        expect(state.filesScopeKey, 'worktree:/wt');
        await state.deleteFile('b.txt');
        del = requests.lastWhere((r) => r.url.path == '/api/files/delete');
        expect(del.url.queryParameters['path'], '/wt/b.txt');
        expect(del.url.queryParameters['thread_id'], 't1');
      },
    );

    test('filesScopedPath joins relative paths onto the worktree', () {
      final base = AppState.test(
        activeProjectId: 1,
        activeThreadId: 't1',
        activeThreadDetail: ThreadDetail(
          thread: Thread(
            id: 't1',
            title: 't',
            projectId: 1,
            model: 'm',
            permissionMode: 'normal',
            envMode: 'worktree',
            worktreePath: '/repo/wt',
            createdAt: '',
            updatedAt: '',
          ),
          messages: const [],
        ),
      );
      // Establish the loaded scope; tree paths then resolve under it.
      base.setFilesEntries(const []);
      expect(base.filesScopeKey, 'worktree:/repo/wt');
      expect(base.filesScopedPath('a.txt'), '/repo/wt/a.txt');
      expect(base.filesScopedPath('dir/b.txt'), '/repo/wt/dir/b.txt');
      expect(base.filesScopedPath('/abs/c.txt'), '/abs/c.txt');
    });

    test('toggleFilesFolder expands a directory and loads children', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, [
              {'name': 'dir', 'is_dir': true, 'size': 0},
            ]),
            _json(200, [
              {'name': 'b.txt', 'is_dir': false, 'size': 2},
            ]),
          ]),
        ),
      );
      final base = AppState.test(api: state.api, activeProjectId: 1);
      await base.openFilesPanel();
      expect(base.filesEntries, hasLength(1));
      final dir = base.filesTreeRoot.children.first;
      expect(dir.entry.isDir, isTrue);
      await base.toggleFilesFolder(dir);
      expect(dir.isExpanded, isTrue);
      expect(dir.children, hasLength(1));
      expect(
        base.filesTreeRows.any((r) => r.node.entry.name == 'b.txt'),
        isTrue,
      );
    });

    test('mkdir creates directory and reloads', () async {
      final state = AppState(
        api: ApiService(client: _clientFor([_json(200, {}), _json(200, [])])),
      );
      final base = AppState.test(api: state.api, activeProjectId: 1);
      await base.mkdir('newdir');
      expect(base.filesError, isEmpty);
    });

    test('loadMoreFiles appends chunk', () async {
      final chunk = List.generate(
        100,
        (i) => {'name': 'f$i.txt', 'is_dir': false, 'size': i},
      );
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, chunk),
            _json(200, [
              {'name': 'f100.txt', 'is_dir': false, 'size': 100},
            ]),
          ]),
        ),
      );
      final base = AppState.test(api: state.api, activeProjectId: 1);
      await base.openFilesPanel();
      expect(base.filesEntries, hasLength(100));
      expect(base.hasMoreFiles, isTrue);
      await base.loadMoreFiles();
      expect(base.filesEntries, hasLength(101));
      expect(base.hasMoreFiles, isFalse);
    });

    test(
      'loadMoreFiles advances offset by chunk size and skips duplicates',
      () async {
        final initial = List<Map<String, Object>>.generate(
          100,
          (i) => {
            'name': i == 0 ? 'a.txt' : 'new${i - 1}.txt',
            'is_dir': false,
            'size': i,
          },
        );
        final more = [
          {'name': 'a.txt', 'is_dir': false, 'size': 0},
          for (var i = 0; i < 99; i++)
            {'name': 'new${99 + i}.txt', 'is_dir': false, 'size': 100 + i},
        ];
        final state = AppState(
          api: ApiService(
            client: _clientFor([
              _json(200, initial),
              _json(200, more),
              _json(200, []),
            ]),
          ),
        );
        final base = AppState.test(api: state.api, activeProjectId: 1);
        await base.openFilesPanel();
        expect(base.filesEntries, hasLength(100));
        expect(base.hasMoreFiles, isTrue);

        await base.loadMoreFiles();
        expect(base.filesEntries, hasLength(199));
        expect(base.filesTreeRoot.offset, 200);
        expect(base.hasMoreFiles, isTrue);

        await base.loadMoreFiles();
        expect(base.filesEntries, hasLength(199));
        expect(base.hasMoreFiles, isFalse);
      },
    );

    test('deleteFile removes and reloads', () async {
      final state = AppState(
        api: ApiService(client: _clientFor([_json(200, {}), _json(200, [])])),
      );
      final base = AppState.test(api: state.api, activeProjectId: 1);
      await base.deleteFile('a.txt');
      expect(base.filesError, isEmpty);
    });
  });

  group('Streaming send', () {
    test('sendMessage does nothing when composer is empty', () async {
      final state = AppState.test(activeThreadId: 'a');
      await state.sendMessage();
      expect(state.sending, isFalse);
    });

    test('sendMessage does nothing when no active thread', () async {
      final state = AppState.test();
      state.setComposerText('hello');
      await state.sendMessage();
      expect(state.sending, isFalse);
    });

    test('sendMessage streams chunks and done event', () async {
      final completer = Completer<void>();
      final client = _clientFor([
        _json(200, {}),
        _json(200, {
          'thread': {
            'id': 'a',
            'title': 't',
            'project_id': 1,
            'model': 'glm-5-2',
            'permission_mode': 'normal',
            'created_at': '',
            'updated_at': '',
          },
          'messages': [],
        }),
        _json(200, {
          'thread': {
            'id': 'a',
            'title': 't',
            'project_id': 1,
            'model': 'glm-5-2',
            'permission_mode': 'normal',
            'created_at': '',
            'updated_at': '',
          },
          'messages': [
            {
              'role': 'assistant',
              'content': 'hello world',
              'thinking': null,
              'attachments': [],
            },
          ],
          'total_messages': 1,
        }),
        _json(200, []),
        _json(200, []),
        _json(200, []),
      ]);
      final api = _StreamableApiService(client);
      final controller = StreamController<SseEvent>();
      api.streamBuilder = () => controller.stream;

      final state = AppState.test(
        api: api,
        activeProjectId: 1,
        activeThreadId: 'a',
        activeThreadDetail: ThreadDetail(
          thread: Thread(
            id: 'a',
            title: 't',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
          messages: [],
        ),
      );
      state.setSelectedModel('glm-5-2');
      state.setSelectedPermission('normal');
      state.setComposerText('hello');

      state.addListener(() {
        if (!state.sending && state.streamingParts.isEmpty) {
          if (!completer.isCompleted) completer.complete();
        }
      });

      await state.sendMessage();
      controller.add(SseEvent('part', '{"type":"text","content":"world"}'));
      controller.add(
        SseEvent('done', '{"role":"assistant","content":"hello world"}'),
      );

      await completer.future.timeout(Duration(seconds: 2));
      await controller.close();
      expect(state.activeThreadDetail!.messages, hasLength(1));
      expect(state.activeThreadDetail!.messages.first.content, 'hello world');
      expect(state.sending, isFalse);
    });

    test('sendMessage refreshes linked merge request on thread_update', () async {
      final client = _clientFor([_json(200, {})]);
      final api = _StreamableApiService(client);
      final controller = StreamController<SseEvent>();
      api.streamBuilder = () => controller.stream;
      api.findMergeRequestByIidBuilder = (projectId, iid) async {
        if (projectId == 1 && iid == 42) {
          return MergeRequestLink(
            iid: 42,
            title: 'Linked MR',
            state: 'opened',
            sourceBranch: 'feature/x',
            targetBranch: 'main',
            webUrl: 'https://gitlab.example.com/g/p/-/merge_requests/42',
          );
        }
        return null;
      };

      final state = AppState.test(
        api: api,
        activeProjectId: 1,
        activeThreadId: 'a',
        activeThreadDetail: ThreadDetail(
          thread: Thread(
            id: 'a',
            title: 't',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
          messages: [],
        ),
      );
      state.setSelectedModel('glm-5-2');
      state.setSelectedPermission('normal');
      state.setComposerText('hello');

      final completer = Completer<void>();
      state.addListener(() {
        if (state.linkedMergeRequest != null) {
          if (!completer.isCompleted) completer.complete();
        }
      });

      await state.sendMessage();
      controller.add(
        SseEvent(
          'thread_update',
          '{"linked_mr":{"hostname":"gitlab.example.com",'
              '"project_path":"g/p","iid":42,'
              '"web_url":"https://gitlab.example.com/g/p/-/merge_requests/42"},'
              '"updated_at":"2024-01-02T00:00:00.000Z"}',
        ),
      );

      await completer.future.timeout(Duration(seconds: 2));
      await controller.close();
      expect(state.linkedMergeRequest, isNotNull);
      expect(state.linkedMergeRequest!.iid, 42);
      expect(state.linkedMergeRequest!.title, 'Linked MR');
      expect(state.activeThreadDetail?.thread.linkedMr, isNotNull);
      expect(state.activeThreadDetail?.thread.linkedMr!.iid, 42);
    });

    test('sendMessage handles error event', () async {
      final client = _clientFor([
        _json(200, {}),
        _json(200, {
          'thread': {
            'id': 'a',
            'title': 't',
            'project_id': 1,
            'model': 'glm-5-2',
            'permission_mode': 'normal',
            'created_at': '',
            'updated_at': '',
          },
          'messages': [],
        }),
        _json(200, []),
        _json(200, []),
        _json(200, {
          'thread': {
            'id': 'a',
            'title': 't',
            'project_id': 1,
            'model': 'glm-5-2',
            'permission_mode': 'normal',
            'created_at': '',
            'updated_at': '',
          },
          'messages': [],
        }),
        _json(200, []),
        _json(200, []),
      ]);
      final api = _StreamableApiService(client);
      final controller = StreamController<SseEvent>();
      api.streamBuilder = () => controller.stream;

      final state = AppState.test(
        api: api,
        activeProjectId: 1,
        activeThreadId: 'a',
        activeThreadDetail: ThreadDetail(
          thread: Thread(
            id: 'a',
            title: 't',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
          messages: [],
        ),
      );
      state.setSelectedModel('glm-5-2');
      state.setSelectedPermission('normal');
      state.setComposerText('hello');

      final completer = Completer<void>();
      state.addListener(() {
        if (state.globalError.isNotEmpty) {
          if (!completer.isCompleted) completer.complete();
        }
      });

      await state.sendMessage();
      controller.add(SseEvent('error', 'blocked by policy'));

      await completer.future.timeout(Duration(seconds: 2));
      await controller.close();
      expect(state.globalError, 'blocked by policy');
      expect(state.sending, isFalse);
      expect(state.composerText, 'hello');
    });

    test('sendMessage preserves composer on stream error', () async {
      final client = _clientFor([
        _json(200, {}),
        _json(200, {
          'thread': {
            'id': 'a',
            'title': 't',
            'project_id': 1,
            'model': 'glm-5-2',
            'permission_mode': 'normal',
            'created_at': '',
            'updated_at': '',
          },
          'messages': [],
        }),
        _json(200, []),
        _json(200, []),
        _json(200, {
          'thread': {
            'id': 'a',
            'title': 't',
            'project_id': 1,
            'model': 'glm-5-2',
            'permission_mode': 'normal',
            'created_at': '',
            'updated_at': '',
          },
          'messages': [],
        }),
        _json(200, []),
        _json(200, []),
      ]);
      final api = _StreamableApiService(client);
      final controller = StreamController<SseEvent>();
      api.streamBuilder = () => controller.stream;

      final state = AppState.test(
        api: api,
        activeProjectId: 1,
        activeThreadId: 'a',
        activeThreadDetail: ThreadDetail(
          thread: Thread(
            id: 'a',
            title: 't',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
          messages: [],
        ),
      );
      state.setSelectedModel('glm-5-2');
      state.setSelectedPermission('normal');
      state.setComposerText('hello');

      final completer = Completer<void>();
      state.addListener(() {
        if (state.globalError.isNotEmpty) {
          if (!completer.isCompleted) completer.complete();
        }
      });

      await state.sendMessage();
      controller.addError(ApiException('network down', 500));

      await completer.future.timeout(Duration(seconds: 2));
      await controller.close();
      expect(state.sending, isFalse);
      expect(state.composerText, 'hello');
    });

    test('sendMessage keeps a newer draft on stream error', () async {
      final client = _clientFor([
        _json(200, {}),
        _json(200, {
          'thread': {
            'id': 'a',
            'title': 't',
            'project_id': 1,
            'model': 'glm-5-2',
            'permission_mode': 'normal',
            'created_at': '',
            'updated_at': '',
          },
          'messages': [],
        }),
        _json(200, []),
        _json(200, []),
        _json(200, {
          'thread': {
            'id': 'a',
            'title': 't',
            'project_id': 1,
            'model': 'glm-5-2',
            'permission_mode': 'normal',
            'created_at': '',
            'updated_at': '',
          },
          'messages': [],
        }),
        _json(200, []),
        _json(200, []),
      ]);
      final api = _StreamableApiService(client);
      final controller = StreamController<SseEvent>();
      api.streamBuilder = () => controller.stream;

      final state = AppState.test(
        api: api,
        activeProjectId: 1,
        activeThreadId: 'a',
        activeThreadDetail: ThreadDetail(
          thread: Thread(
            id: 'a',
            title: 't',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
          messages: [],
        ),
      );
      state.setSelectedModel('glm-5-2');
      state.setSelectedPermission('normal');
      state.setComposerText('hello');

      final completer = Completer<void>();
      state.addListener(() {
        if (state.globalError.isNotEmpty) {
          if (!completer.isCompleted) completer.complete();
        }
      });

      await state.sendMessage();
      // A draft typed while the run is in flight must not be overwritten by
      // the failed prompt's pending-send restore.
      state.setComposerText('next');
      controller.addError(ApiException('network down', 500));

      await completer.future.timeout(Duration(seconds: 2));
      await controller.close();
      expect(state.sending, isFalse);
      expect(state.composerText, 'next');
    });

    test('sendMessage handles stopped event', () async {
      final client = _clientFor([
        _json(200, {}),
        _json(200, {
          'thread': {
            'id': 'a',
            'title': 't',
            'project_id': 1,
            'model': 'glm-5-2',
            'permission_mode': 'normal',
            'created_at': '',
            'updated_at': '',
          },
          'messages': [],
        }),
        _json(200, []),
        _json(200, []),
        _json(200, {
          'thread': {
            'id': 'a',
            'title': 't',
            'project_id': 1,
            'model': 'glm-5-2',
            'permission_mode': 'normal',
            'created_at': '',
            'updated_at': '',
          },
          'messages': [],
        }),
        _json(200, []),
        _json(200, []),
      ]);
      final api = _StreamableApiService(client);
      final controller = StreamController<SseEvent>();
      api.streamBuilder = () => controller.stream;

      final state = AppState.test(
        api: api,
        activeProjectId: 1,
        activeThreadId: 'a',
        activeThreadDetail: ThreadDetail(
          thread: Thread(
            id: 'a',
            title: 't',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
          messages: [],
        ),
      );
      state.setSelectedModel('glm-5-2');
      state.setSelectedPermission('normal');
      state.setComposerText('hello');

      final completer = Completer<void>();
      state.addListener(() {
        if (!state.sending) {
          if (!completer.isCompleted) completer.complete();
        }
      });

      await state.sendMessage();
      controller.add(SseEvent('stopped', r'{"status":"stopped"}'));

      await completer.future.timeout(Duration(seconds: 2));
      await controller.close();
      expect(state.globalError, isEmpty);
      expect(state.sending, isFalse);
      expect(state.streamingParts, isEmpty);
      expect(state.lastRunStatus, 'stopped');
    });

    test('stopThread during the pending window cancels the send', () async {
      final client = _clientFor([_json(200, {})]);
      final api = _StreamableApiService(client);
      final state = AppState.test(
        api: api,
        activeProjectId: 1,
        activeThreadId: 'a',
        activeThreadDetail: ThreadDetail(
          thread: Thread(
            id: 'a',
            title: 't',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
          messages: [],
        ),
      );
      state.setComposerText('hello');

      unawaited(state.sendMessage());
      expect(state.sendPending, isTrue);
      await state.stopThread();

      expect(state.composerText, 'hello');
      expect(state.sendPending, isFalse);
      expect(state.sending, isFalse);
      await state.sendMessage();
    });

    test(
      'stopThread during pending send stops the run when the message landed',
      () async {
        final client = _clientFor([_json(200, {})]);
        final api = _StreamableApiService(client);
        final controller = StreamController<SseEvent>();
        api.streamBuilder = () => controller.stream;
        final state = AppState.test(
          api: api,
          activeProjectId: 1,
          activeThreadId: 'a',
          activeThreadDetail: ThreadDetail(
            thread: Thread(
              id: 'a',
              title: 't',
              projectId: 1,
              model: '',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: [],
          ),
        );
        addTearDown(() async {
          state.dispose();
          await controller.close();
        });
        state.setComposerText('hello');

        unawaited(state.sendMessage());
        expect(state.sendPending, isTrue);
        while (api.lastClientMessageId == null) {
          await pumpEventQueue();
        }

        api.messagesResponse = Future.value(
          MessagePage(
            messages: [
              Message(
                id: 7,
                role: 'user',
                content: 'hello',
                clientMessageId: api.lastClientMessageId,
              ),
            ],
            total: 1,
          ),
        );

        await state.stopThread();

        expect(api.stoppedThread, 'a');
        expect(state.sendPending, isFalse);
        expect(state.composerText, isEmpty);
        expect(state.activeThreadDetail!.messages.single.id, 7);
      },
    );

    test(
      'openThread during a pending send reconciles instead of restoring',
      () async {
        final client = ApiClient.withClient(
          MockClient((req) async {
            if (req.url.path == '/api/threads/b') {
              return _json(200, {
                'thread': {
                  'id': 'b',
                  'title': 't',
                  'project_id': 1,
                  'model': 'glm-5-2',
                  'permission_mode': 'normal',
                  'created_at': '',
                  'updated_at': '',
                },
                'messages': [],
              });
            }
            return _json(200, <String, dynamic>{});
          }),
        );
        final api = _StreamableApiService(client);
        final controller = StreamController<SseEvent>();
        api.streamBuilder = () => controller.stream;
        final state = AppState.test(
          api: api,
          activeProjectId: 1,
          activeThreadId: 'a',
          activeThreadDetail: ThreadDetail(
            thread: Thread(
              id: 'a',
              title: 't',
              projectId: 1,
              model: '',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: [],
          ),
          projects: [
            Project(id: 1, name: 'p', path: '/x', createdAt: '', updatedAt: ''),
          ],
        );
        addTearDown(() async {
          state.dispose();
          await controller.close();
        });
        state.setComposerText('hello');

        unawaited(state.sendMessage());
        expect(state.sendPending, isTrue);
        while (api.lastClientMessageId == null) {
          await pumpEventQueue();
        }

        api.messagesResponse = Future.value(
          MessagePage(
            messages: [
              Message(
                id: 9,
                role: 'user',
                content: 'hello',
                clientMessageId: api.lastClientMessageId,
              ),
            ],
            total: 1,
          ),
        );

        await state.openThread('b');
        await pumpEventQueue();

        expect(state.activeThreadId, 'b');
        // The aborted send on 'a' refetches its tail to learn whether the
        // message persisted; a blind draft restore would make no request.
        expect(api.messagesRequests, contains('a'));
      },
    );

    test('stopThread calls the stop endpoint', () async {
      final client = _clientFor([
        _json(200, {'status': 'stopped'}),
      ]);
      final api = _StreamableApiService(client);
      final state = AppState.test(
        api: api,
        activeProjectId: 1,
        activeThreadId: 'a',
        sending: true,
      );
      await state.stopThread();
      expect(api.stoppedThread, 'a');
    });

    test('sendMessage resumes on 409 conflict', () async {
      final client = _clientFor([
        _json(200, {}),
        _json(200, {
          'thread': {
            'id': 'a',
            'title': 't',
            'project_id': 1,
            'model': 'glm-5-2',
            'permission_mode': 'normal',
            'created_at': '',
            'updated_at': '',
          },
          'messages': [],
        }),
        _json(200, []),
        _json(200, []),
      ]);
      final api = _StreamableApiService(client);
      final sendController = StreamController<SseEvent>();
      api.streamBuilder = () => sendController.stream;

      final eventsController = StreamController<SseEvent>();
      api.eventsBuilder = () => eventsController.stream;
      api.runResponse = {'status': 'running'};

      final state = AppState.test(
        api: api,
        activeProjectId: 1,
        activeThreadId: 'a',
        activeThreadDetail: ThreadDetail(
          thread: Thread(
            id: 'a',
            title: 't',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
          messages: [],
        ),
      );
      state.setSelectedModel('glm-5-2');
      state.setSelectedPermission('normal');
      state.setComposerText('hello');

      final completer = Completer<void>();
      state.addListener(() {
        if (state.sending &&
            state.streamingParts.isNotEmpty &&
            state.streamingParts.first.content == 'world') {
          if (!completer.isCompleted) completer.complete();
        }
      });

      await state.sendMessage();
      sendController.addError(ApiException('already running', 409));
      eventsController.add(
        SseEvent('part', '{"type":"text","content":"world"}'),
      );

      await completer.future.timeout(Duration(seconds: 2));
      expect(state.sending, isTrue);
      expect(state.streamingParts.first.content, 'world');
      expect(state.composerText, 'hello');

      await sendController.close();
      await eventsController.close();
    });

    test('resumeThread attaches to a running backend run', () async {
      final client = _clientFor([
        _json(200, {
          'thread': {
            'id': 'a',
            'title': 't',
            'project_id': 1,
            'model': 'glm-5-2',
            'permission_mode': 'normal',
            'created_at': '',
            'updated_at': '',
          },
          'messages': [],
        }),
        _json(200, {'project_id': 1, 'path': '/'}),
        _json(200, []),
        _json(200, []),
        _json(200, {'status': 'running'}),
      ]);
      final api = _StreamableApiService(client);
      api.runResponse = {'status': 'running'};
      final controller = StreamController<SseEvent>();
      api.eventsBuilder = () => controller.stream;

      final state = AppState.test(api: api, activeProjectId: 1);
      await state.openThread('a');

      expect(state.sending, isTrue);
      expect(state.activeThreadDetail?.messages, hasLength(0));

      final completer = Completer<void>();
      state.addListener(() {
        if (!state.sending && state.activeThreadDetail!.messages.isNotEmpty) {
          if (!completer.isCompleted) completer.complete();
        }
      });

      controller.add(SseEvent('done', '{"role":"assistant","content":"hi"}'));
      await completer.future.timeout(Duration(seconds: 2));
      await controller.close();

      expect(state.sending, isFalse);
      expect(state.activeThreadDetail!.messages, hasLength(1));
      expect(state.activeThreadDetail!.messages.last.content, 'hi');
    });

    test('resumeThread refetches completed runs', () async {
      final client = _clientFor([
        _json(200, {
          'thread': {
            'id': 'a',
            'title': 't',
            'project_id': 1,
            'model': 'glm-5-2',
            'permission_mode': 'normal',
            'created_at': '',
            'updated_at': '',
          },
          'messages': [
            {
              'id': 1,
              'thread_id': 'a',
              'role': 'user',
              'content': 'hello',
              'thinking': null,
              'attachments': [],
              'created_at': '',
            },
          ],
        }),
        _json(200, {'project_id': 1, 'path': '/'}),
        _json(200, []),
        _json(200, []),
        _json(200, []),
        _json(200, {
          'thread': {
            'id': 'a',
            'title': 't',
            'project_id': 1,
            'model': 'glm-5-2',
            'permission_mode': 'normal',
            'created_at': '',
            'updated_at': '',
          },
          'messages': [
            {
              'id': 1,
              'thread_id': 'a',
              'role': 'user',
              'content': 'hello',
              'thinking': null,
              'attachments': [],
              'created_at': '',
            },
            {
              'id': 2,
              'thread_id': 'a',
              'role': 'assistant',
              'content': 'done',
              'thinking': null,
              'attachments': [],
              'created_at': '',
            },
          ],
        }),
        _json(200, {
          'messages': [
            {
              'id': 2,
              'thread_id': 'a',
              'role': 'assistant',
              'content': 'done',
              'thinking': null,
              'attachments': [],
              'created_at': '',
            },
          ],
          'total': 2,
        }),
      ]);
      final api = _StreamableApiService(client);
      api.runResponse = {'status': 'completed'};
      final state = AppState.test(api: api, activeProjectId: 1);
      await state.openThread('a');

      expect(state.sending, isFalse);
      expect(state.activeThreadDetail!.messages, hasLength(2));
      expect(state.activeThreadDetail!.messages.last.content, 'done');
    });

    test('resumeThread refetches idle runs with stale detail', () async {
      final client = _clientFor([
        _json(200, {
          'thread': {
            'id': 'a',
            'title': 't',
            'project_id': 1,
            'model': 'glm-5-2',
            'permission_mode': 'normal',
            'created_at': '',
            'updated_at': '',
          },
          'messages': [
            {
              'id': 1,
              'thread_id': 'a',
              'role': 'user',
              'content': 'hello',
              'thinking': null,
              'attachments': [],
              'created_at': '',
            },
          ],
        }),
        _json(200, {'project_id': 1, 'path': '/'}),
        _json(200, []),
        _json(200, []),
        _json(200, []),
        _json(200, {
          'thread': {
            'id': 'a',
            'title': 't',
            'project_id': 1,
            'model': 'glm-5-2',
            'permission_mode': 'normal',
            'created_at': '',
            'updated_at': '',
          },
          'messages': [
            {
              'id': 1,
              'thread_id': 'a',
              'role': 'user',
              'content': 'hello',
              'thinking': null,
              'attachments': [],
              'created_at': '',
            },
            {
              'id': 2,
              'thread_id': 'a',
              'role': 'assistant',
              'content': 'persisted',
              'thinking': null,
              'attachments': [],
              'created_at': '',
            },
          ],
        }),
        _json(200, {
          'messages': [
            {
              'id': 2,
              'thread_id': 'a',
              'role': 'assistant',
              'content': 'persisted',
              'thinking': null,
              'attachments': [],
              'created_at': '',
            },
          ],
          'total': 2,
        }),
      ]);
      final api = _StreamableApiService(client);
      api.runResponse = {'status': 'idle'};
      final state = AppState.test(api: api, activeProjectId: 1);
      await state.openThread('a');

      expect(state.sending, isFalse);
      expect(state.activeThreadDetail!.messages, hasLength(2));
      expect(state.activeThreadDetail!.messages.last.content, 'persisted');
    });

    test(
      'state event with completed status finishes run and stops sending',
      () async {
        final client = _clientFor([
          _json(200, {
            'thread': {
              'id': 'a',
              'title': 't',
              'project_id': 1,
              'model': 'glm-5-2',
              'permission_mode': 'normal',
              'created_at': '',
              'updated_at': '',
            },
            'messages': [],
          }),
          _json(200, {'project_id': 1, 'path': '/'}),
          _json(200, []),
          _json(200, []),
        ]);
        final api = _StreamableApiService(client);
        final eventsController = StreamController<SseEvent>();
        api.eventsBuilder = () => eventsController.stream;
        api.runResponse = {
          'status': 'running',
          'parts': [
            {'type': 'text', 'content': 'seeded'},
          ],
          'thinking_active': false,
        };

        final state = AppState.test(api: api, activeProjectId: 1);
        await state.openThread('a');

        expect(state.sending, isTrue);
        expect(state.streamingParts, hasLength(1));

        eventsController.add(
          SseEvent(
            'state',
            '{"status":"completed","parts":[{"type":"text","content":"done"}]}',
          ),
        );
        // The run really did finish: the recovery probe after the stream
        // closes reads the terminal status back.
        api.runResponse = {'status': 'completed', 'parts': []};
        await eventsController.close();
        await pumpEventQueue();

        expect(state.sending, isFalse);
        expect(state.runningThreadIds, isNot(contains('a')));
        expect(state.streamingParts, isEmpty);
      },
    );

    test(
      'state event with completed status clears stale error and permission',
      () async {
        final client = _clientFor([
          _json(200, {
            'thread': {
              'id': 'a',
              'title': 't',
              'project_id': 1,
              'model': 'glm-5-2',
              'permission_mode': 'normal',
              'created_at': '',
              'updated_at': '',
            },
            'messages': [],
          }),
          _json(200, {'project_id': 1, 'path': '/'}),
          _json(200, []),
          _json(200, []),
        ]);
        final api = _StreamableApiService(client);
        final eventsController = StreamController<SseEvent>();
        api.eventsBuilder = () => eventsController.stream;
        api.runResponse = {
          'status': 'running',
          'error': 'stale error',
          'permission_request': {
            'request_id': 'r1',
            'scope': 'Exec(curl)',
            'title': 'Run?',
            'options': [],
          },
        };
        final state = AppState.test(api: api, activeProjectId: 1);
        await state.openThread('a');

        expect(state.sending, isTrue);
        expect(state.globalError, 'stale error');
        expect(state.pendingPermissionRequest, isNotNull);
        expect(state.dialog, DialogKind.permissionRequest);

        eventsController.add(
          SseEvent('state', '{"status":"completed","parts":[]}'),
        );
        await pumpEventQueue();

        expect(state.sending, isFalse);
        expect(state.globalError, isEmpty);
        expect(state.pendingPermissionRequest, isNull);
        expect(state.dialog, DialogKind.none);

        await eventsController.close();
      },
    );

    test('resumeThread seeds streaming parts from run snapshot', () async {
      final client = _clientFor([
        _json(200, {
          'thread': {
            'id': 'a',
            'title': 't',
            'project_id': 1,
            'model': 'glm-5-2',
            'permission_mode': 'normal',
            'created_at': '',
            'updated_at': '',
          },
          'messages': [],
        }),
        _json(200, {'project_id': 1, 'path': '/'}),
        _json(200, []),
        _json(200, []),
      ]);
      final api = _StreamableApiService(client);
      final eventsController = StreamController<SseEvent>();
      api.eventsBuilder = () => eventsController.stream;
      api.runResponse = {
        'status': 'running',
        'parts': [
          {'type': 'text', 'content': 'seeded'},
          {'type': 'thinking', 'content': 'hmm'},
        ],
        'thinking_active': true,
      };

      final state = AppState.test(api: api, activeProjectId: 1);
      await state.openThread('a');

      expect(state.sending, isTrue);
      expect(state.streamingParts, hasLength(2));
      expect(state.streamingParts[0].content, 'seeded');
      expect(state.streamingParts[1].content, 'hmm');
      expect(state.streamingThinkingActive, isTrue);

      await eventsController.close();
    });

    test(
      'sendMessage clears composer immediately and replaces optimistic on user_message',
      () async {
        final client = _clientFor([
          _json(200, {}),
          _json(200, {
            'thread': {
              'id': 'a',
              'title': 't',
              'project_id': 1,
              'model': 'glm-5-2',
              'permission_mode': 'normal',
              'created_at': '',
              'updated_at': '',
            },
            'messages': [],
          }),
          _json(200, []),
          _json(200, []),
          _json(200, []),
          _json(200, []),
        ]);
        final api = _StreamableApiService(client);
        final controller = StreamController<SseEvent>();
        api.streamBuilder = () => controller.stream;

        final state = AppState.test(
          api: api,
          activeProjectId: 1,
          activeThreadId: 'a',
          activeThreadDetail: ThreadDetail(
            thread: Thread(
              id: 'a',
              title: 't',
              projectId: 1,
              model: '',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: [],
          ),
        );
        state.setSelectedModel('glm-5-2');
        state.setSelectedPermission('normal');
        state.setComposerText('hello');

        final completer = Completer<void>();
        state.addListener(() {
          if (state.activeThreadDetail!.messages.any((m) => m.id != null)) {
            if (!completer.isCompleted) completer.complete();
          }
        });

        await state.sendMessage();
        expect(state.composerText, '');
        expect(state.activeThreadDetail!.messages, hasLength(1));
        expect(
          state.activeThreadDetail!.messages.first.clientMessageId,
          isNotNull,
        );

        final clientId = api.lastClientMessageId;
        controller.add(
          SseEvent(
            'user_message',
            '{"id":2,"role":"user","content":"hello","client_message_id":"$clientId"}',
          ),
        );
        await completer.future.timeout(Duration(seconds: 2));
        expect(state.composerText, '');
        expect(state.activeThreadDetail!.messages, hasLength(1));
        expect(state.activeThreadDetail!.messages.first.id, 2);

        await controller.close();
      },
    );

    test(
      'sendMessage updates thread title in active thread and sidebar',
      () async {
        final completer = Completer<void>();
        final client = _clientFor([_json(200, {})]);
        final api = _StreamableApiService(client);
        final controller = StreamController<SseEvent>();
        api.streamBuilder = () => controller.stream;

        final state = AppState.test(
          api: api,
          activeProjectId: 1,
          activeThreadId: 'a',
          activeThreadDetail: ThreadDetail(
            thread: Thread(
              id: 'a',
              title: 'Old',
              projectId: 1,
              model: '',
              permissionMode: 'normal',
              createdAt: '2024-01-01T00:00:00.000Z',
              updatedAt: '2024-01-01T00:00:00.000Z',
            ),
            messages: [],
          ),
          threads: [
            Thread(
              id: 'a',
              title: 'Old',
              projectId: 1,
              model: '',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '2024-01-01T00:00:00.000Z',
            ),
          ],
        );
        addTearDown(() async {
          state.dispose();
          await controller.close();
        });
        state.setSelectedModel('m1');
        state.setSelectedPermission('normal');
        state.setComposerText('new title');

        state.addListener(() {
          if (state.threads.isNotEmpty &&
              state.threads.first.title == 'new title') {
            if (!completer.isCompleted) completer.complete();
          }
        });

        await state.sendMessage();
        controller.add(
          SseEvent(
            'thread_update',
            '{"title":"new title","updated_at":"2024-01-02T00:00:00.000Z"}',
          ),
        );

        await completer.future.timeout(const Duration(seconds: 2));

        expect(state.activeThreadDetail?.thread.title, 'new title');
        expect(state.threads.first.title, 'new title');
        expect(state.threads.first.updatedAt, '2024-01-02T00:00:00.000Z');
      },
    );

    test(
      'sendMessage updates thread worktree in active thread and sidebar',
      () async {
        final completer = Completer<void>();
        final client = _clientFor([_json(200, {})]);
        final api = _StreamableApiService(client);
        final controller = StreamController<SseEvent>();
        api.streamBuilder = () => controller.stream;

        final state = AppState.test(
          api: api,
          activeProjectId: 1,
          activeThreadId: 'a',
          activeThreadDetail: ThreadDetail(
            thread: Thread(
              id: 'a',
              title: 'Old',
              projectId: 1,
              model: '',
              permissionMode: 'normal',
              createdAt: '2024-01-01T00:00:00.000Z',
              updatedAt: '2024-01-01T00:00:00.000Z',
              envMode: 'local',
            ),
            messages: [],
          ),
          threads: [
            Thread(
              id: 'a',
              title: 'Old',
              projectId: 1,
              model: '',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '2024-01-01T00:00:00.000Z',
              envMode: 'local',
            ),
          ],
        );
        addTearDown(() async {
          state.dispose();
          await controller.close();
        });
        state.setSelectedModel('m1');
        state.setSelectedPermission('normal');
        state.setComposerText('switch worktree');

        state.addListener(() {
          if (state.threads.isNotEmpty &&
              state.threads.first.worktreePath ==
                  '/repo/.devinorium-worktrees/wt-1') {
            if (!completer.isCompleted) completer.complete();
          }
        });

        await state.sendMessage();
        controller.add(
          SseEvent(
            'thread_update',
            '{"worktree_path":"/repo/.devinorium-worktrees/wt-1",'
                '"branch":"devinorium/wt-1","env_mode":"worktree"}',
          ),
        );

        await completer.future.timeout(const Duration(seconds: 2));

        expect(
          state.activeThreadDetail?.thread.worktreePath,
          '/repo/.devinorium-worktrees/wt-1',
        );
        expect(state.activeThreadDetail?.thread.branch, 'devinorium/wt-1');
        expect(state.activeThreadDetail?.thread.envMode, 'worktree');
        expect(
          state.threads.first.worktreePath,
          '/repo/.devinorium-worktrees/wt-1',
        );
        expect(state.threads.first.branch, 'devinorium/wt-1');
        expect(state.threads.first.envMode, 'worktree');
      },
    );

    test(
      'sendMessage re-sorts sidebar when active thread becomes newer',
      () async {
        final completer = Completer<void>();
        final client = _clientFor([_json(200, {})]);
        final api = _StreamableApiService(client);
        final controller = StreamController<SseEvent>();
        api.streamBuilder = () => controller.stream;

        final state = AppState.test(
          api: api,
          activeProjectId: 1,
          activeThreadId: 'a',
          activeThreadDetail: ThreadDetail(
            thread: Thread(
              id: 'a',
              title: 'Old',
              projectId: 1,
              model: '',
              permissionMode: 'normal',
              createdAt: '2024-01-01T00:00:00.000Z',
              updatedAt: '2024-01-01T00:00:00.000Z',
            ),
            messages: [],
          ),
          threads: [
            Thread(
              id: 'b',
              title: 'Newer',
              projectId: 1,
              model: '',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '2024-01-02T00:00:00.000Z',
            ),
            Thread(
              id: 'a',
              title: 'Old',
              projectId: 1,
              model: '',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '2024-01-01T00:00:00.000Z',
            ),
          ],
        );
        addTearDown(() async {
          state.dispose();
          await controller.close();
        });
        state.setSelectedModel('m1');
        state.setSelectedPermission('normal');
        state.setComposerText('bump a');

        state.addListener(() {
          if (state.threads.isNotEmpty &&
              state.threads.first.id == 'a' &&
              state.threads.first.title == 'new title') {
            if (!completer.isCompleted) completer.complete();
          }
        });

        await state.sendMessage();
        controller.add(
          SseEvent(
            'thread_update',
            '{"title":"new title","updated_at":"2024-01-03T00:00:00.000Z"}',
          ),
        );

        await completer.future.timeout(const Duration(seconds: 2));

        expect(state.threads.first.id, 'a');
        expect(state.threads.first.title, 'new title');
        expect(state.threads[1].id, 'b');
      },
    );

    test(
      'resumeThread reuses a cached store and still updates sidebar',
      () async {
        final client = _clientFor([
          _json(200, []), // ensureModelsFor p1
          _json(200, {
            'id': 'b',
            'title': 'New',
            'project_id': 1,
            'provider_id': 'p1',
            'model': 'm1',
            'permission_mode': 'normal',
            'reasoning_effort': '',
            'created_at': '',
            'updated_at': '',
            'env_mode': 'local',
          }),
          _json(200, {
            'thread': {
              'id': 'b',
              'title': 'New',
              'project_id': 1,
              'provider_id': 'p1',
              'model': 'm1',
              'permission_mode': 'normal',
              'reasoning_effort': '',
              'created_at': '',
              'updated_at': '',
              'env_mode': 'local',
            },
            'messages': [],
            'total_messages': 0,
          }),
          _json(200, {
            'used_tokens': 0,
            'context_limit': 0,
            'output_limit': 0,
            'has_session': false,
          }), // getThreadContext
          _json(200, [
            {
              'id': 'a',
              'title': 'Old',
              'project_id': 1,
              'provider_id': 'p1',
              'model': 'm1',
              'permission_mode': 'normal',
              'reasoning_effort': '',
              'created_at': '',
              'updated_at': '2024-01-01T00:00:00.000Z',
              'env_mode': 'local',
            },
            {
              'id': 'b',
              'title': 'New',
              'project_id': 1,
              'provider_id': 'p1',
              'model': 'm1',
              'permission_mode': 'normal',
              'reasoning_effort': '',
              'created_at': '',
              'updated_at': '2024-01-01T00:00:00.000Z',
              'env_mode': 'local',
            },
          ]),
          _json(200, []), // listThreadGroups
        ]);
        final api = _StreamableApiService(client);
        final controller = StreamController<SseEvent>();
        api.eventsBuilder = () => controller.stream;

        final state = AppState.test(
          api: api,
          activeProjectId: 1,
          activeThreadId: 'a',
          activeThreadDetail: ThreadDetail(
            thread: Thread(
              id: 'a',
              title: 'Old',
              projectId: 1,
              providerId: 'p1',
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '2024-01-01T00:00:00.000Z',
            ),
            messages: [],
          ),
        );
        addTearDown(() async {
          state.dispose();
          await controller.close();
        });
        await state.setSelectedProvider('p1');
        state.setSelectedModel('m1');
        state.setSelectedPermission('normal');

        // Switch to a new thread, leaving thread a cached and inactive.
        api.runResponse = {'status': 'idle'};
        await state.createNewThread(projectId: 1);

        // Resume the cached thread with a running stream.
        api.runResponse = {'status': 'running'};
        final completer = Completer<void>();
        state.addListener(() {
          if (state.activeThreadDetail?.thread.worktreePath ==
                  '/repo/.devinorium-worktrees/wt-1' &&
              state.threads.any(
                (t) =>
                    t.id == 'a' &&
                    t.worktreePath == '/repo/.devinorium-worktrees/wt-1',
              )) {
            if (!completer.isCompleted) completer.complete();
          }
        });
        await state.resumeThread('a');
        controller.add(
          SseEvent(
            'thread_update',
            '{"worktree_path":"/repo/.devinorium-worktrees/wt-1",'
                '"branch":"devinorium/wt-1","env_mode":"worktree"}',
          ),
        );

        await completer.future.timeout(const Duration(seconds: 2));

        expect(
          state.activeThreadDetail?.thread.worktreePath,
          '/repo/.devinorium-worktrees/wt-1',
        );
        final a = state.threads.firstWhere((t) => t.id == 'a');
        expect(a.worktreePath, '/repo/.devinorium-worktrees/wt-1');
        expect(a.branch, 'devinorium/wt-1');
        expect(a.envMode, 'worktree');
      },
    );
  });

  group('TOTP, dialog and accounts', () {
    test('openTotpSetup sets secret and dialog', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, {'secret': 's', 'otpauth_uri': 'otpauth://x'}),
          ]),
        ),
      );
      await state.openTotpSetup('pw');
      expect(state.totpSecret, 's');
      expect(state.dialog, DialogKind.totpSetup);
    });

    test('verifyTotp closes dialog and refreshes user', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, {}),
            _json(200, {
              'id': 1,
              'username': 'owner',
              'role': 'user',
              'is_owner': true,
              'totp_enabled': true,
              'provider_id': 'devin-cli',
              'provider_command': 'devin',
            }),
          ]),
        ),
      );
      final base = AppState.test(api: state.api, dialog: DialogKind.totpSetup);
      await base.verifyTotp('123456');
      expect(base.dialog, DialogKind.none);
      expect(base.user?.totpEnabled, isTrue);
    });

    test('respondToPermissionRequest sends response', () async {
      final state = AppState(
        api: ApiService(client: _clientFor([_json(200, {})])),
      );
      final base = AppState.test(
        api: state.api,
        activeThreadId: 'a',
        dialog: DialogKind.permissionRequest,
        pendingPermissionRequest: PermissionRequest(
          requestId: 'r1',
          scope: 'Exec(curl)',
          title: 'Run?',
          options: [],
        ),
      );
      await base.respondToPermissionRequest('allow');
      expect(base.pendingPermissionRequest, isNull);
      expect(base.dialog, DialogKind.none);
    });

    test('closeDialog clears dialog', () {
      final state = AppState.test(dialog: DialogKind.totpSetup);
      state.closeDialog();
      expect(state.dialog, DialogKind.none);
    });

    test('loadUsers populates users list', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, [
              {
                'id': 1,
                'username': 'owner',
                'role': 'user',
                'is_owner': true,
                'disabled': false,
                'totp_enabled': false,
                'created_at': '',
              },
            ]),
          ]),
        ),
      );
      await state.loadUsers();
      expect(state.users, hasLength(1));
      expect(state.users.first.username, 'owner');
      expect(state.users.first.isOwner, isTrue);
    });

    test(
      'loadSettingsData fetches git connections, clone root and users in parallel',
      () async {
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
          api: ApiService(
            client: ApiClient.withClient(
              MockClient((req) async {
                final path = req.url.path;
                if (path == '/api/git-connections') {
                  return _json(200, [
                    {'id': 'gitlab', 'name': 'GitLab', 'enabled': true},
                  ]);
                }
                if (path == '/api/settings/clone-root') {
                  return _json(200, {'path': '/srv/clones'});
                }
                if (path == '/api/users') {
                  return _json(200, [
                    {
                      'id': 1,
                      'username': 'owner',
                      'role': 'user',
                      'is_owner': true,
                      'disabled': false,
                      'totp_enabled': false,
                      'created_at': '',
                    },
                  ]);
                }
                return _json(404, {'error': 'unexpected $path'});
              }),
            ),
          ),
        );
        await state.loadSettingsData();
        expect(state.gitConnections, hasLength(1));
        expect(state.gitConnections.first.id, 'gitlab');
        expect(state.cloneRoot, '/srv/clones');
        expect(state.users, hasLength(1));
        expect(state.users.first.username, 'owner');
      },
    );

    test('loadSettingsData does nothing without a server', () async {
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
      await state.loadSettingsData();
      expect(state.globalError, isEmpty);
      expect(state.gitConnections, isEmpty);
      expect(state.cloneRoot, isNull);
    });

    test('createUser reloads users', () async {
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, {'ok': true, 'id': 2, 'username': 'alice'}),
            _json(200, [
              {
                'id': 1,
                'username': 'owner',
                'role': 'user',
                'is_owner': true,
                'disabled': false,
                'totp_enabled': false,
                'created_at': '',
              },
              {
                'id': 2,
                'username': 'alice',
                'role': 'user',
                'is_owner': false,
                'disabled': false,
                'totp_enabled': false,
                'created_at': '',
              },
            ]),
          ]),
        ),
      );
      await state.createUser(username: 'alice', password: 'pw');
      expect(state.users, hasLength(2));
      expect(state.users.any((u) => u.username == 'alice'), isTrue);
    });

    test('isOwner reflects user', () {
      final owner = AppState.test(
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
      expect(owner.isOwner, isTrue);

      final regular = AppState.test(
        user: User(
          id: 2,
          username: 'alice',
          role: 'user',
          totpEnabled: false,
          providerId: 'devin-cli',
          providerCommand: 'devin',
        ),
      );
      expect(regular.isOwner, isFalse);
    });
  });

  group('Language persistence', () {
    setUpAll(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('setLanguage saves and loadLanguage restores the value', () async {
      final state = AppState.test();
      await state.setLanguage('en-GB');
      expect(state.locale, const Locale('en'));
      expect(
        (await SharedPreferences.getInstance()).getString(
          'devinorium_language',
        ),
        'en-GB',
      );

      final restored = AppState.test();
      await restored.bootstrap();
      expect(restored.locale, const Locale('en'));
    });

    test('setLanguage supports Simplified Chinese', () async {
      final state = AppState.test();
      await state.setLanguage('zh');
      expect(state.locale, const Locale('zh'));
      expect(lookupAppLocalizations(state.locale).language, '语言');
      expect(
        (await SharedPreferences.getInstance()).getString(
          'devinorium_language',
        ),
        'zh',
      );
    });

    test('language defaults to system when nothing is stored', () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState.test();
      await state.bootstrap();
      expect(state.language, 'system');
      // The resolved locale always lands on a supported language.
      expect(state.locale.languageCode, anyOf('en', 'zh'));
    });

    test('setLanguage system is persisted and reported', () async {
      final state = AppState.test();
      await state.setLanguage('zh');
      await state.setLanguage('system');
      expect(state.language, 'system');
      expect(
        (await SharedPreferences.getInstance()).getString(
          'devinorium_language',
        ),
        'system',
      );
    });

    test('handleLocalesChanged follows the OS only in system mode', () async {
      final state = AppState.test();
      await state.setLanguage('system');
      state.handleLocalesChanged([const Locale('zh'), const Locale('en')]);
      expect(state.locale, const Locale('zh'));

      // An explicit pick pins the locale; OS changes are ignored.
      await state.setLanguage('en');
      state.handleLocalesChanged([const Locale('zh')]);
      expect(state.locale, const Locale('en'));

      // Back to system mode: the OS preference list is walked for the first
      // supported language.
      await state.setLanguage('system');
      state.handleLocalesChanged([const Locale('fr'), const Locale('zh')]);
      expect(state.locale, const Locale('zh'));

      // Nothing supported at all falls back to en.
      state.handleLocalesChanged([const Locale('fr')]);
      expect(state.locale, const Locale('en'));
    });
  });

  group('Git state', () {
    test('loadGitRepoInfo updates project branch', () async {
      final client = _clientFor([
        _json(200, {
          'is_repo': true,
          'branch': 'develop',
          'toplevel': '/x',
          'common_dir': '/x/.git',
          'worktree_path': '/x',
        }),
      ]);
      final state = AppState.test(
        api: _StreamableApiService(client),
        projects: [
          Project(id: 1, name: 'p', path: '/x', createdAt: '', updatedAt: ''),
        ],
      );
      await state.loadGitRepoInfo(1);
      expect(state.projects[0].isRepo, true);
      expect(state.projects[0].gitBranch, 'develop');
    });

    test(
      'loadGitBranchData fetches repo, branches and worktrees in parallel',
      () async {
        final client = ApiClient.withClient(
          MockClient((req) async {
            final path = req.url.path;
            if (path == '/api/projects/1/git') {
              return _json(200, {
                'is_repo': true,
                'branch': 'main',
                'worktree_path': '/x',
                'toplevel': '/x',
                'common_dir': '/x/.git',
              });
            }
            if (path == '/api/projects/1/git/branches') {
              return _json(200, {
                'branches': [
                  {
                    'name': 'main',
                    'refname': 'refs/heads/main',
                    'is_current': true,
                    'is_default': true,
                    'is_remote': false,
                    'committer_date': 0,
                  },
                ],
              });
            }
            if (path == '/api/projects/1/git/worktrees') {
              return _json(200, []);
            }
            return _json(404, {'error': 'unexpected request'});
          }),
        );

        final state = AppState.test(api: ApiService(client: client));
        await state.loadGitBranchData(1);
        expect(state.gitRepoInfo(1)?.branch, 'main');
        expect(state.gitBranches(1), hasLength(1));
        expect(state.gitWorktrees(1), isEmpty);
      },
    );

    test('git branch data is cached separately for thread machines', () async {
      final client = ApiClient.withClient(
        MockClient((req) async {
          final path = req.url.path;
          final threadId = req.url.queryParameters['thread_id'];
          if (path == '/api/projects/1/git') {
            return _json(200, {
              'is_repo': true,
              'branch': threadId == 'thread-b' ? 'machine' : 'main',
              'worktree_path': '/x',
              'toplevel': '/x',
              'common_dir': '/x/.git',
            });
          }
          if (path == '/api/projects/1/git/branches') {
            return _json(200, {'branches': []});
          }
          if (path == '/api/projects/1/git/worktrees') {
            return _json(200, []);
          }
          return _json(404, {'error': 'unexpected request'});
        }),
      );

      final state = AppState.test(api: ApiService(client: client));
      await state.loadGitBranchData(1);
      await state.loadGitBranchData(1, threadId: 'thread-b');

      expect(state.gitRepoInfo(1)?.branch, 'main');
      expect(state.gitRepoInfo(1, threadId: 'thread-b')?.branch, 'machine');
    });

    test('gitCheckout refreshes project branch and project list', () async {
      final requests = <String>[];
      final client = ApiClient.withClient(
        MockClient((req) async {
          final path = req.url.path;
          requests.add(path);
          if (path == '/api/projects/1/git/checkout') {
            return _json(200, {});
          }
          if (path == '/api/projects/1/git') {
            return _json(200, {
              'is_repo': true,
              'branch': 'feature',
              'worktree_path': '/x',
              'toplevel': '/x',
              'common_dir': '/x/.git',
            });
          }
          if (path == '/api/projects/1/git/branches') {
            return _json(200, {
              'branches': [
                {
                  'name': 'feature',
                  'refname': 'refs/heads/feature',
                  'is_current': true,
                  'is_default': true,
                  'is_remote': false,
                  'committer_date': 0,
                },
              ],
            });
          }
          if (path == '/api/projects/1/git/worktrees') {
            return _json(200, []);
          }
          if (path == '/api/projects') {
            return _json(200, [
              {
                'id': 1,
                'name': 'p',
                'path': '/x',
                'position': 0,
                'pinned': false,
                'is_repo': true,
                'branch': 'feature',
                'project_type': 'generic',
                'created_at': '',
                'updated_at': '',
              },
            ]);
          }
          return _json(404, {'error': 'unexpected request'});
        }),
      );

      final state = AppState.test(
        api: ApiService(client: client),
        projects: [
          Project(id: 1, name: 'p', path: '/x', createdAt: '', updatedAt: ''),
        ],
      );
      await state.gitCheckout(1, 'feature');
      expect(requests, contains('/api/projects'));
      expect(state.projects[0].gitBranch, 'feature');
    });

    test('gitCreateBranch returns true and refreshes repo', () async {
      final client = ApiClient.withClient(
        MockClient((req) async {
          final path = req.url.path;
          final method = req.method;
          if (path == '/api/projects/1/git/branches' && method == 'POST') {
            return _json(200, {'name': 'new'});
          }
          if (path == '/api/projects/1/git/branches' && method == 'GET') {
            return _json(200, {
              'branches': [
                {
                  'name': 'new',
                  'refname': 'refs/heads/new',
                  'is_current': true,
                  'is_default': false,
                  'is_remote': false,
                  'committer_date': 0,
                },
              ],
            });
          }
          if (path == '/api/projects/1/git') {
            return _json(200, {
              'is_repo': true,
              'branch': 'new',
              'worktree_path': '/x',
              'toplevel': '/x',
              'common_dir': '/x/.git',
            });
          }
          if (path == '/api/projects/1/git/worktrees') {
            return _json(200, []);
          }
          if (path == '/api/projects') {
            return _json(200, []);
          }
          return _json(404, {'error': 'unexpected request'});
        }),
      );

      final state = AppState.test(
        api: ApiService(client: client),
        projects: [
          Project(id: 1, name: 'p', path: '/x', createdAt: '', updatedAt: ''),
        ],
      );
      final ok = await state.gitCreateBranch(1, 'new');
      expect(ok, isTrue);
      expect(state.gitRepoInfo(1)?.branch, 'new');
    });

    test('gitCreateBranch returns false when the API fails', () async {
      final client = ApiClient.withClient(
        MockClient((req) async {
          if (req.url.path == '/api/projects/1/git/branches') {
            return _json(500, {'error': 'nope'});
          }
          return _json(404, {'error': 'unexpected request'});
        }),
      );

      final state = AppState.test(api: ApiService(client: client));
      final ok = await state.gitCreateBranch(1, 'new');
      expect(ok, isFalse);
      expect(state.globalError, isNotEmpty);
    });

    test('gitCreateWorktree returns the created worktree', () async {
      final client = ApiClient.withClient(
        MockClient((req) async {
          final path = req.url.path;
          final method = req.method;
          if (path == '/api/projects/1/git/worktrees' && method == 'POST') {
            return _json(200, {
              'path': '/x/wt',
              'head': 'abc',
              'branch': 'main',
              'is_main': false,
            });
          }
          if (path == '/api/projects/1/git/worktrees' && method == 'GET') {
            return _json(200, [
              {
                'path': '/x/wt',
                'head': 'abc',
                'branch': 'main',
                'is_main': false,
              },
            ]);
          }
          if (path == '/api/projects/1/git') {
            return _json(200, {
              'is_repo': true,
              'branch': 'main',
              'worktree_path': '/x',
              'toplevel': '/x',
              'common_dir': '/x/.git',
            });
          }
          if (path == '/api/projects/1/git/branches') {
            return _json(200, {
              'branches': [
                {
                  'name': 'main',
                  'refname': 'refs/heads/main',
                  'is_current': true,
                  'is_default': true,
                  'is_remote': false,
                  'committer_date': 0,
                },
              ],
            });
          }
          if (path == '/api/projects') {
            return _json(200, []);
          }
          return _json(404, {'error': 'unexpected request'});
        }),
      );

      final state = AppState.test(api: ApiService(client: client));
      final worktree = await state.gitCreateWorktree(1, 'wt', 'main');
      expect(worktree, isNotNull);
      expect(worktree?.path, '/x/wt');
    });

    test('gitCreateWorktree returns null when the API fails', () async {
      final client = ApiClient.withClient(
        MockClient((req) async {
          if (req.url.path == '/api/projects/1/git/worktrees') {
            return _json(500, {'error': 'nope'});
          }
          return _json(404, {'error': 'unexpected request'});
        }),
      );

      final state = AppState.test(api: ApiService(client: client));
      final worktree = await state.gitCreateWorktree(1, 'wt', 'main');
      expect(worktree, isNull);
      expect(state.globalError, isNotEmpty);
    });

    test('gitPull returns true on success and refreshes repo', () async {
      final client = ApiClient.withClient(
        MockClient((req) async {
          final path = req.url.path;
          if (path == '/api/projects/1/git/pull') {
            return _json(200, {});
          }
          if (path == '/api/projects/1/git/merge-request') {
            return _json(204, {});
          }
          if (path == '/api/projects/1/git') {
            return _json(200, {
              'is_repo': true,
              'branch': 'main',
              'worktree_path': '/x',
              'toplevel': '/x',
              'common_dir': '/x/.git',
            });
          }
          if (path == '/api/projects/1/git/branches') {
            return _json(200, {
              'branches': [
                {
                  'name': 'main',
                  'refname': 'refs/heads/main',
                  'is_current': true,
                  'is_default': true,
                  'is_remote': false,
                  'committer_date': 0,
                },
              ],
            });
          }
          if (path == '/api/projects/1/git/worktrees') {
            return _json(200, []);
          }
          if (path == '/api/projects') {
            return _json(200, []);
          }
          return _json(404, {'error': 'unexpected request'});
        }),
      );

      final state = AppState.test(api: ApiService(client: client));
      final ok = await state.gitPull(1);
      expect(ok, isTrue);
    });

    test('gitPull returns false on error', () async {
      final client = ApiClient.withClient(
        MockClient((req) async {
          if (req.url.path == '/api/projects/1/git/pull') {
            return _json(500, {'error': 'nope'});
          }
          return _json(404, {'error': 'unexpected request'});
        }),
      );

      final state = AppState.test(api: ApiService(client: client));
      final ok = await state.gitPull(1);
      expect(ok, isFalse);
      expect(state.globalError, isNotEmpty);
    });

    test('gitPush returns true on success and refreshes repo', () async {
      final client = ApiClient.withClient(
        MockClient((req) async {
          final path = req.url.path;
          if (path == '/api/projects/1/git/push') {
            return _json(200, {});
          }
          if (path == '/api/projects/1/git/merge-request') {
            return _json(204, {});
          }
          if (path == '/api/projects/1/git') {
            return _json(200, {
              'is_repo': true,
              'branch': 'main',
              'worktree_path': '/x',
              'toplevel': '/x',
              'common_dir': '/x/.git',
            });
          }
          if (path == '/api/projects/1/git/branches') {
            return _json(200, {
              'branches': [
                {
                  'name': 'main',
                  'refname': 'refs/heads/main',
                  'is_current': true,
                  'is_default': true,
                  'is_remote': false,
                  'committer_date': 0,
                },
              ],
            });
          }
          if (path == '/api/projects/1/git/worktrees') {
            return _json(200, []);
          }
          if (path == '/api/projects') {
            return _json(200, []);
          }
          return _json(404, {'error': 'unexpected request'});
        }),
      );

      final state = AppState.test(api: ApiService(client: client));
      final ok = await state.gitPush(1);
      expect(ok, isTrue);
    });

    test('gitPush returns false on error', () async {
      final client = ApiClient.withClient(
        MockClient((req) async {
          if (req.url.path == '/api/projects/1/git/push') {
            return _json(500, {'error': 'nope'});
          }
          return _json(404, {'error': 'unexpected request'});
        }),
      );

      final state = AppState.test(api: ApiService(client: client));
      final ok = await state.gitPush(1);
      expect(ok, isFalse);
      expect(state.globalError, isNotEmpty);
    });

    test(
      'gitCheckout returns false and surfaces an error when checkout fails',
      () async {
        final client = ApiClient.withClient(
          MockClient((req) async {
            if (req.url.path == '/api/projects/1/git/checkout') {
              return _json(500, {'error': 'nope'});
            }
            return _json(404, {'error': 'unexpected request'});
          }),
        );

        final state = AppState.test(api: ApiService(client: client));
        final ok = await state.gitCheckout(1, 'feature');
        expect(ok, isFalse);
        expect(state.globalError, isNotEmpty);
      },
    );

    test('git refresh timer loads project branch periodically', () async {
      var calls = 0;
      final client = ApiClient.withClient(
        MockClient((req) async {
          final path = req.url.path;
          if (path == '/api/projects/1/git' &&
              req.url.queryParameters['force'] == 'true') {
            calls++;
            return _json(200, {
              'is_repo': true,
              'branch': 'main',
              'worktree_path': '/x',
              'toplevel': '/x',
              'common_dir': '/x/.git',
            });
          }
          if (path == '/api/projects') {
            return _json(200, []);
          }
          return _json(404, {'error': 'unexpected request'});
        }),
      );

      final state = AppState.test(
        api: ApiService(client: client),
        activeProjectId: 1,
      );
      state.startGitRefresh();
      // The timer fires immediately at t=0 in fake-async tests, or we can
      // pump one interval.
      await Future.delayed(const Duration(seconds: 6));
      expect(calls, greaterThan(0));
      state.stopGitRefresh();
    });
  });

  group('Notification preferences', () {
    setUpAll(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('starts disabled until prefs load', () {
      final state = AppState.test();
      expect(state.notificationsEnabled, isFalse);
    });

    test('bootstrap enables notifications when no pref is stored', () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState.test();
      await state.bootstrap();
      expect(state.notificationsEnabled, isTrue);
    });

    test('bootstrap respects a stored disabled pref', () async {
      SharedPreferences.setMockInitialValues({
        'devinorium_notifications': false,
      });
      final state = AppState.test();
      await state.bootstrap();
      expect(state.notificationsEnabled, isFalse);
    });

    test('setNotificationsEnabled persists the value', () async {
      final state = AppState.test();
      await state.setNotificationsEnabled(true);
      expect(state.notificationsEnabled, isTrue);
      expect(
        (await SharedPreferences.getInstance()).getBool(
          'devinorium_notifications',
        ),
        isTrue,
      );
    });

    test('bootstrap loads saved notification prefs', () async {
      SharedPreferences.setMockInitialValues({
        'devinorium_notifications': true,
      });
      final state = AppState.test();
      await state.bootstrap();
      expect(state.notificationsEnabled, isTrue);
    });

    test('onRunFinished fires when stream completes', () async {
      final completer = Completer<void>();
      final client = _clientFor([
        _json(200, {}),
        _json(200, {
          'thread': {
            'id': 'a',
            'title': 't',
            'project_id': 1,
            'model': 'glm-5-2',
            'permission_mode': 'normal',
            'created_at': '',
            'updated_at': '',
          },
          'messages': [],
        }),
        _json(200, {
          'thread': {
            'id': 'a',
            'title': 't',
            'project_id': 1,
            'model': 'glm-5-2',
            'permission_mode': 'normal',
            'created_at': '',
            'updated_at': '',
          },
          'messages': [
            {
              'role': 'assistant',
              'content': 'done',
              'thinking': null,
              'attachments': [],
            },
          ],
          'total_messages': 1,
        }),
        _json(200, []),
        _json(200, []),
        _json(200, []),
      ]);
      final api = _StreamableApiService(client);
      final controller = StreamController<SseEvent>();
      api.streamBuilder = () => controller.stream;

      final state = AppState.test(
        api: api,
        activeProjectId: 1,
        activeThreadId: 'a',
        activeThreadDetail: ThreadDetail(
          thread: Thread(
            id: 'a',
            title: 't',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
          messages: [],
        ),
      );
      state.setNotificationsEnabled(true);
      state.setSelectedModel('glm-5-2');
      state.setSelectedPermission('normal');
      state.setComposerText('hello');

      state.addListener(() {
        if (!state.sending && state.streamingParts.isEmpty) {
          if (!completer.isCompleted) completer.complete();
        }
      });

      await state.sendMessage();
      controller.add(SseEvent('part', '{"type":"text","content":"done"}'));
      controller.add(SseEvent('done', '{"role":"assistant","content":"done"}'));

      await completer.future.timeout(Duration(seconds: 2));
      await controller.close();
      // The notification service stub is a no-op, but the test verifies
      // that the flow completes without errors.
      expect(state.sending, isFalse);
    });
  });

  group('Merge request links', () {
    test('openLink opens the merge request panel for GitLab MR URLs', () async {
      final state = AppState.test();
      final url = 'https://gitlab.com/group/project/-/merge_requests/1';
      await state.openLink(url);

      expect(state.dialog, DialogKind.mergeRequest);
      expect(state.mergeRequestUrl, url);
    });

    test('closeDialog clears the merge request URL', () {
      final state = AppState.test(
        dialog: DialogKind.mergeRequest,
        mergeRequestUrl: 'https://gitlab.com/group/project/-/merge_requests/1',
      );
      state.closeDialog();

      expect(state.dialog, DialogKind.none);
      expect(state.mergeRequestUrl, isNull);
    });
  });

  group('Issue links', () {
    test('openLink opens the issue panel for classic issue URLs', () async {
      final state = AppState.test();
      final url = 'https://gitlab.com/group/project/-/issues/1';
      await state.openLink(url);

      expect(state.dialog, DialogKind.issue);
      expect(state.issueUrl, url);
    });

    test('openLink opens the issue panel for work item URLs', () async {
      final state = AppState.test();
      final url = 'https://gitlab.com/group/project/-/work_items/77';
      await state.openLink(url);

      expect(state.dialog, DialogKind.issue);
      expect(state.issueUrl, url);
    });

    test('openLink still routes merge requests over issues', () async {
      final state = AppState.test();
      await state.openLink(
        'https://gitlab.com/group/project/-/merge_requests/3',
      );

      expect(state.dialog, DialogKind.mergeRequest);
      expect(state.issueUrl, isNull);
    });

    test('closeDialog clears the issue URL', () {
      final state = AppState.test(
        dialog: DialogKind.issue,
        issueUrl: 'https://gitlab.com/group/project/-/issues/1',
      );
      state.closeDialog();

      expect(state.dialog, DialogKind.none);
      expect(state.issueUrl, isNull);
    });
  });

  group('Linked merge request', () {
    test('loadLinkedMergeRequest stores the MR summary', () async {
      final client = ApiClient.withClient(
        MockClient((req) async {
          if (req.url.path == '/api/projects/1/git/merge-request') {
            return _json(200, {
              'iid': 12,
              'title': 'Add feature',
              'state': 'opened',
              'source_branch': 'feature/x',
              'target_branch': 'main',
              'web_url': 'https://gitlab.example.com/g/p/-/merge_requests/12',
              'draft': false,
            });
          }
          return _json(404, {'error': 'unexpected'});
        }),
      );
      final state = AppState.test(
        api: ApiService(client: client),
        activeProjectId: 1,
      );
      await state.loadLinkedMergeRequest(1, 'feature/x');
      expect(state.loadingLinkedMergeRequest, isFalse);
      final mr = state.linkedMergeRequest;
      expect(mr, isNotNull);
      expect(mr!.iid, 12);
      expect(mr.title, 'Add feature');
      expect(mr.sourceBranch, 'feature/x');
    });

    test(
      'loadLinkedMergeRequest stores null when no MR exists (204)',
      () async {
        final client = ApiClient.withClient(
          MockClient((req) async {
            if (req.url.path == '/api/projects/1/git/merge-request') {
              return http.Response('', 204);
            }
            return _json(404, {'error': 'unexpected'});
          }),
        );
        final state = AppState.test(
          api: ApiService(client: client),
          activeProjectId: 1,
        );
        await state.loadLinkedMergeRequest(1, 'feature/x');
        expect(state.linkedMergeRequest, isNull);
        expect(state.loadingLinkedMergeRequest, isFalse);
      },
    );

    test(
      'loadLinkedMergeRequest stores null on 404 (no GitLab remote)',
      () async {
        final client = ApiClient.withClient(
          MockClient((req) async {
            if (req.url.path == '/api/projects/1/git/merge-request') {
              return _json(404, {'error': 'not a gitlab repository'});
            }
            return _json(404, {'error': 'unexpected'});
          }),
        );
        final state = AppState.test(
          api: ApiService(client: client),
          activeProjectId: 1,
        );
        await state.loadLinkedMergeRequest(1, 'feature/x');
        expect(state.linkedMergeRequest, isNull);
        expect(state.loadingLinkedMergeRequest, isFalse);
      },
    );

    test(
      'refreshLinkedMergeRequest clears state when no branch is active',
      () async {
        final state = AppState.test(activeProjectId: 1);
        await state.refreshLinkedMergeRequest();
        expect(state.linkedMergeRequest, isNull);
        expect(state.loadingLinkedMergeRequest, isFalse);
      },
    );

    test(
      'refreshLinkedMergeRequest uses repo branch when thread has none',
      () async {
        final client = ApiClient.withClient(
          MockClient((req) async {
            if (req.url.path == '/api/projects/1/git/merge-request') {
              expect(req.url.queryParameters['branch'], 'main');
              return _json(200, {
                'iid': 1,
                'title': 'T',
                'state': 'opened',
                'source_branch': 'main',
                'target_branch': 'main',
                'web_url': 'https://x/-/merge_requests/1',
                'draft': false,
              });
            }
            return _json(404, {'error': 'unexpected'});
          }),
        );
        final state = AppState.test(
          api: ApiService(client: client),
          activeProjectId: 1,
          gitRepoInfo: {
            1: GitRepoInfo(
              isRepo: true,
              branch: 'main',
              worktreePath: '/x',
              toplevel: '/x',
              commonDir: '/x/.git',
            ),
          },
        );
        await state.refreshLinkedMergeRequest();
        expect(state.linkedMergeRequest, isNotNull);
        expect(state.linkedMergeRequest!.iid, 1);
      },
    );

    test(
      'refreshLinkedMergeRequest prefers stored linked MR over branch lookup',
      () async {
        final client = ApiClient.withClient(
          MockClient((req) async {
            if (req.url.path == '/api/projects/1/git/merge-request') {
              expect(req.url.queryParameters['iid'], '42');
              return _json(200, {
                'iid': 42,
                'title': 'Linked MR',
                'state': 'merged',
                'source_branch': 'feature/x',
                'target_branch': 'main',
                'web_url': 'https://gitlab.example.com/g/p/-/merge_requests/42',
                'draft': false,
              });
            }
            return _json(404, {'error': 'unexpected'});
          }),
        );
        final state = AppState.test(
          api: ApiService(client: client),
          activeProjectId: 1,
          activeThreadId: 'a',
          activeThreadDetail: ThreadDetail(
            thread: Thread(
              id: 'a',
              title: 't',
              projectId: 1,
              model: '',
              permissionMode: 'normal',
              branch: 'feature/x',
              createdAt: '',
              updatedAt: '',
              linkedMr: LinkedMergeRequestRef(
                hostname: 'gitlab.example.com',
                projectPath: 'g/p',
                iid: 42,
                webUrl: 'https://gitlab.example.com/g/p/-/merge_requests/42',
              ),
            ),
          ),
        );
        await state.refreshLinkedMergeRequest();
        expect(state.linkedMergeRequest, isNotNull);
        expect(state.linkedMergeRequest!.iid, 42);
        expect(state.linkedMergeRequest!.state, 'merged');
      },
    );

    test(
      'loadLinkedMergeRequestByIid falls back to the stored ref on 204',
      () async {
        final client = ApiClient.withClient(
          MockClient((req) async {
            if (req.url.path == '/api/projects/1/git/merge-request') {
              return http.Response('', 204);
            }
            return _json(404, {'error': 'unexpected'});
          }),
        );
        final state = AppState.test(
          api: ApiService(client: client),
          activeProjectId: 1,
        );
        final ref = LinkedMergeRequestRef(
          hostname: 'gitlab.example.com',
          projectPath: 'g/p',
          iid: 7,
          webUrl: 'https://gitlab.example.com/g/p/-/merge_requests/7',
        );
        await state.loadLinkedMergeRequestByIid(1, ref);
        expect(state.loadingLinkedMergeRequest, isFalse);
        expect(state.linkedMergeRequest, isNotNull);
        expect(state.linkedMergeRequest!.iid, 7);
        expect(state.linkedMergeRequest!.webUrl, ref.webUrl);
      },
    );

    test('setThreadLinkedMr patches the linked MR field', () async {
      String? capturedBody;
      final client = ApiClient.withClient(
        MockClient((req) async {
          if (req.method == 'PATCH' && req.url.path == '/api/threads/a') {
            capturedBody = utf8.decode(req.bodyBytes);
            return _json(200, {'ok': true});
          }
          return _json(404, {'error': 'unexpected'});
        }),
      );
      final state = AppState.test(
        api: ApiService(client: client),
        activeProjectId: 1,
        activeThreadId: 'a',
        activeThreadDetail: ThreadDetail(
          thread: Thread(
            id: 'a',
            title: 't',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
        ),
      );
      await state.setThreadLinkedMr(
        'a',
        'https://gitlab.example.com/g/p/-/merge_requests/5',
      );
      expect(capturedBody, isNotNull);
      expect(capturedBody, contains('linked_mr'));
      expect(capturedBody, contains('merge_requests/5'));
    });

    test('unlinkThreadLinkedMr sends null linked_mr', () async {
      String? capturedBody;
      final client = ApiClient.withClient(
        MockClient((req) async {
          if (req.method == 'PATCH' && req.url.path == '/api/threads/a') {
            capturedBody = utf8.decode(req.bodyBytes);
            return _json(200, {'ok': true});
          }
          return _json(404, {'error': 'unexpected'});
        }),
      );
      final state = AppState.test(
        api: ApiService(client: client),
        activeProjectId: 1,
        activeThreadId: 'a',
        activeThreadDetail: ThreadDetail(
          thread: Thread(
            id: 'a',
            title: 't',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
        ),
      );
      await state.unlinkThreadLinkedMr('a');
      expect(capturedBody, isNotNull);
      expect(capturedBody, contains('"linked_mr":null'));
    });
  });

  group('Plan overlay', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('auto-opens when active thread has a plan', () {
      final state = AppState.test(
        activeProjectId: 1,
        activeThreadId: 'a',
        activeThreadDetail: ThreadDetail(
          thread: Thread(
            id: 'a',
            title: 't',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
          plan: Plan(
            explanation: 'Build',
            steps: [PlanStep(step: 'S', status: 'in_progress')],
          ),
        ),
      );
      expect(state.activePlan, isNotNull);
      expect(state.planOverlayVisible, isTrue);
      expect(state.planOverlayExpanded, isFalse);
    });

    test('dismissPlanOverlay hides overlay and openPlanOverlay reopens it', () {
      final state = AppState.test(
        activeProjectId: 1,
        activeThreadId: 'a',
        activeThreadDetail: ThreadDetail(
          thread: Thread(
            id: 'a',
            title: 't',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
          plan: Plan(
            steps: [PlanStep(step: 'S', status: 'pending')],
          ),
        ),
      );
      expect(state.planOverlayVisible, isTrue);
      expect(state.planOverlayExpanded, isFalse);
      state.dismissPlanOverlay();
      expect(state.planOverlayVisible, isFalse);
      expect(state.planOverlayDismissed, isTrue);
      state.openPlanOverlay();
      expect(state.planOverlayVisible, isTrue);
      expect(state.planOverlayExpanded, isFalse);
    });

    test(
      'activePlan falls back to detail plan when streaming plan is null',
      () {
        final state = AppState.test(
          activeProjectId: 1,
          activeThreadId: 'a',
          activeThreadDetail: ThreadDetail(
            thread: Thread(
              id: 'a',
              title: 't',
              projectId: 1,
              model: '',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            plan: Plan(steps: [PlanStep(step: 'S')]),
          ),
        );
        expect(state.activePlan?.steps[0].step, 'S');
      },
    );

    test('dismissPlanOverlay and openPlanOverlay preserve collapsed state', () {
      final state = AppState.test(
        activeProjectId: 1,
        activeThreadId: 'a',
        activeThreadDetail: ThreadDetail(
          thread: Thread(
            id: 'a',
            title: 't',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
          plan: Plan(
            steps: [PlanStep(step: 'S', status: 'pending')],
          ),
        ),
      );
      state.collapsePlanOverlay();
      expect(state.planOverlayExpanded, isFalse);
      state.dismissPlanOverlay();
      expect(state.planOverlayVisible, isFalse);
      expect(state.planOverlayExpanded, isFalse);
      state.openPlanOverlay();
      expect(state.planOverlayVisible, isTrue);
      expect(state.planOverlayExpanded, isFalse);
    });

    test('togglePlanOverlay preserves collapsed state', () {
      final state = AppState.test(
        activeProjectId: 1,
        activeThreadId: 'a',
        activeThreadDetail: ThreadDetail(
          thread: Thread(
            id: 'a',
            title: 't',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
          plan: Plan(
            steps: [PlanStep(step: 'S', status: 'pending')],
          ),
        ),
      );
      state.collapsePlanOverlay();
      state.togglePlanOverlay();
      expect(state.planOverlayVisible, isFalse);
      expect(state.planOverlayExpanded, isFalse);
      state.togglePlanOverlay();
      expect(state.planOverlayVisible, isTrue);
      expect(state.planOverlayExpanded, isFalse);
    });

    test('plan overlay state is persisted', () async {
      final state = AppState.test(
        activeProjectId: 1,
        activeThreadId: 'a',
        activeThreadDetail: ThreadDetail(
          thread: Thread(
            id: 'a',
            title: 't',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
          plan: Plan(
            steps: [PlanStep(step: 'S', status: 'pending')],
          ),
        ),
      );
      state.collapsePlanOverlay();
      state.dismissPlanOverlay();
      await pumpEventQueue();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('devinorium_plan_overlay_expanded_v2'), isFalse);
      expect(prefs.getBool('devinorium_plan_overlay_dismissed'), isNull);
      final raw = prefs.getString('devinorium_plan_overlay_thread_states');
      expect(raw, isNotNull);
      final states = jsonDecode(raw!) as Map<String, dynamic>;
      expect(states[':a'], {'expanded': false, 'dismissed': true});
    });

    test('bootstrap loads saved per-thread plan overlay state', () async {
      SharedPreferences.setMockInitialValues({
        'devinorium_plan_overlay_expanded_v2': true,
        'devinorium_plan_overlay_thread_states': jsonEncode({
          'default:a': {'expanded': true, 'dismissed': true},
        }),
      });
      final state = AppState(
        api: ApiService(
          client: _clientFor([
            _json(200, {}),
            _json(200, {
              'id': 1,
              'username': 'owner',
              'role': 'user',
              'is_owner': true,
              'totp_enabled': false,
              'provider_id': 'devin-cli',
              'provider_command': 'devin',
            }),
            _json(200, [
              {'id': 'devin-cli', 'name': 'Devin CLI'},
            ]),
            _json(200, [
              {'id': 'glm-5-2', 'label': 'GLM'},
            ]),
            _json(200, [
              {
                'id': 1,
                'name': 'p',
                'path': '/x',
                'created_at': '',
                'updated_at': '',
              },
            ]),
            _json(200, [
              {
                'id': 'a',
                'title': 't',
                'project_id': 1,
                'model': '',
                'permission_mode': 'normal',
                'created_at': '',
                'updated_at': '',
              },
            ]),
            _json(200, []),
          ]),
        ),
      );
      await state.bootstrap();
      expect(state.planOverlayExpandedFor('a'), isTrue);
      expect(state.planOverlayDismissedFor('a'), isTrue);
    });

    test(
      'bootstrap ignores the legacy expanded pref and stays collapsed',
      () async {
        SharedPreferences.setMockInitialValues({
          'devinorium_plan_overlay_expanded': true,
          'devinorium_plan_overlay_dismissed': true,
        });
        final state = AppState(
          api: ApiService(
            client: _clientFor([
              _json(200, {}),
              _json(200, {
                'id': 1,
                'username': 'owner',
                'role': 'user',
                'is_owner': true,
                'totp_enabled': false,
                'provider_id': 'devin-cli',
                'provider_command': 'devin',
              }),
              _json(200, [
                {'id': 'devin-cli', 'name': 'Devin CLI'},
              ]),
              _json(200, [
                {'id': 'glm-5-2', 'label': 'GLM'},
              ]),
              _json(200, [
                {
                  'id': 1,
                  'name': 'p',
                  'path': '/x',
                  'created_at': '',
                  'updated_at': '',
                },
              ]),
              _json(200, [
                {
                  'id': 'a',
                  'title': 't',
                  'project_id': 1,
                  'model': '',
                  'permission_mode': 'normal',
                  'created_at': '',
                  'updated_at': '',
                },
              ]),
              _json(200, []),
            ]),
          ),
        );
        await state.bootstrap();
        expect(state.planOverlayExpanded, isFalse);
        expect(state.planOverlayDismissedFor('a'), isFalse);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.containsKey('devinorium_plan_overlay_expanded'), isFalse);
        expect(prefs.containsKey('devinorium_plan_overlay_dismissed'), isFalse);
      },
    );
  });
}
