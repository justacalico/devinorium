import 'dart:async';

import 'package:devinorium_frontend/tui/app/devinorium_tui_app.dart';
import 'package:devinorium_frontend/tui/ipc/json_rpc_client.dart';
import 'package:devinorium_frontend/tui/tui_backend.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nocterm/nocterm.dart';

class FakeTuiBackend implements TuiBackend {
  final _notifications = StreamController<JsonRpcNotification>.broadcast();
  final calls = <Map<String, dynamic>>[];
  final messages = <Map<String, dynamic>>[];
  var nextThreadNumber = 2;
  var hasMore = false;
  var requireAuth = false;
  var totpRequired = false;

  Map<String, dynamic> get thread => {
    'id': 't1',
    'project_id': 1,
    'title': 'First thread',
    'draft': '',
    'permission_mode': 'normal',
    'provider': 'devin-cli',
    'model': 'devin',
    'composer_mode': 'code',
  };

  @override
  Stream<JsonRpcNotification> get notifications => _notifications.stream;

  @override
  List<String> get stderrLines => const [];

  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, dynamic> params = const {},
  ]) async {
    calls.add({'method': method, 'params': params});
    switch (method) {
      case 'initialize':
        return {'protocol_version': 1, 'server': serverStatus};
      case 'server/startLocal':
      case 'server/status':
        return serverStatus;
      case 'projects/createForPath':
        return {
          'project': {'id': 1, 'name': 'demo', 'path': '/tmp/demo'},
        };
      case 'projects/list':
        return {
          'projects': [
            {'id': 1, 'name': 'demo', 'path': '/tmp/demo'},
          ],
        };
      case 'threads/list':
        return {
          'threads': [thread],
        };
      case 'threads/open':
        return snapshot(params['thread_id'] as String? ?? 't1');
      case 'threads/create':
        final id = 't$nextThreadNumber';
        nextThreadNumber += 1;
        return {
          'thread': {...thread, 'id': id, 'title': 'New thread'},
        };
      case 'threads/send':
        messages.add({
          'id': 'm${messages.length + 1}',
          'role': 'user',
          'content': params['prompt'],
          'parts': [
            {'type': 'text', 'content': params['prompt']},
          ],
        });
        return snapshot(params['thread_id'] as String? ?? 't1');
      case 'threads/close':
      case 'threads/stop':
      case 'threads/respondPermission':
      case 'threads/respondAsk':
        return {'ok': true};
      case 'server/login':
        final totp = params['totp'] as String?;
        if (totpRequired && (totp == null || totp.isEmpty)) {
          return {'totp_required': true, 'server': serverStatus};
        }
        requireAuth = false;
        return {'totp_required': false, 'server': serverStatus};
      case 'threads/updateSettings':
        return snapshot(params['thread_id'] as String? ?? 't1');
      case 'threads/loadMoreMessages':
        messages.insert(0, {
          'id': 'older1',
          'role': 'assistant',
          'content': 'older transcript page',
          'parts': [
            {'type': 'text', 'content': 'older transcript page'},
          ],
        });
        hasMore = false;
        return snapshot(params['thread_id'] as String? ?? 't1');
      case 'providers/list':
        return {
          'providers': [
            {'id': 'devin-cli', 'display_name': 'Devin'},
          ],
        };
      case 'models/list':
        return {
          'models': [
            {
              'id': 'devin',
              'label': 'Devin',
              'supported_reasoning_efforts': ['high'],
            },
          ],
        };
      case 'shutdown':
        return {'ok': true};
      default:
        throw StateError('unexpected method $method');
    }
  }

  Map<String, dynamic> get serverStatus => {
    'connected': !requireAuth,
    'auth_required': requireAuth,
    'server_url': 'http://127.0.0.1:1',
    'username': 'local',
    'user': {'username': 'local'},
    'server_version': 'test',
    'local': true,
    'profile_label': 'Local server',
  };

  Map<String, dynamic> snapshot(String threadId) => {
    'thread_id': threadId,
    'state': {
      'thread_id': threadId,
      'revision': messages.length,
      'thread': thread,
      'draft': '',
      'can_send': true,
      'composer_mode': 'code',
      'sending': false,
      'has_more': false,
      'loading_more': false,
      'last_run_status': 'idle',
      'attention': 'none',
      'context_usage_percent': null,
      'provider': 'devin-cli',
      'model': 'devin',
      'permission_mode': 'normal',
      'reasoning_effort': '',
    },
    'streaming': {'phase': 'idle', 'parts': []},
    'messages': List.of(messages),
    'has_more': hasMore,
  };

  void emit(String method, Map<String, dynamic> params) {
    _notifications.add(JsonRpcNotification(method, params));
  }

  bool called(String method) => calls.any((call) => call['method'] == method);

  Map<String, dynamic> lastCall(String method) =>
      calls.lastWhere((call) => call['method'] == method);

  @override
  Future<void> dispose() async {
    await _notifications.close();
  }
}

Future<void> pumpTui(NoctermTester tester, [int frames = 3]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 1));
  }
}

void main() {
  group('Devinorium TUI', () {
    test('boots, renders a thread, and sends composer text', () async {
      await testNocterm('boot and send', (tester) async {
        final backend = FakeTuiBackend();
        await tester.pumpComponent(
          DevinoriumTuiApp(backend: backend, projectTarget: '/tmp/demo'),
        );
        await pumpTui(tester, 6);
        expect(backend.called('threads/open'), isTrue);
        expect(tester.terminalState, containsText('First thread'));

        tester.enterText('fix the parser');
        await pumpTui(tester);
        tester.sendEnter();
        await pumpTui(tester, 5);
        expect(backend.called('threads/send'), isTrue);
        expect(
          backend.lastCall('threads/send')['params']['prompt'],
          'fix the parser',
        );
      }, size: const Size(100, 30));
    });

    test(
      'renders streaming markdown updates from worker notifications',
      () async {
        await testNocterm('streaming update', (tester) async {
          final backend = FakeTuiBackend();
          await tester.pumpComponent(
            DevinoriumTuiApp(backend: backend, projectTarget: '/tmp/demo'),
          );
          await pumpTui(tester, 6);
          backend.emit('thread/streaming', {
            'thread_id': 't1',
            'streaming': {
              'phase': 'running',
              'parts': [
                {'type': 'markdown', 'content': 'working on it'},
              ],
            },
          });
          await pumpTui(tester, 3);
          expect(tester.terminalState, containsText('working on it'));
          expect(tester.terminalState, containsText('running'));
        }, size: const Size(100, 30));
      },
    );

    test('answers permission prompts with the selected option', () async {
      await testNocterm('permission prompt', (tester) async {
        final backend = FakeTuiBackend();
        await tester.pumpComponent(
          DevinoriumTuiApp(backend: backend, projectTarget: '/tmp/demo'),
        );
        await pumpTui(tester, 6);
        backend.emit('thread/streaming', {
          'thread_id': 't1',
          'streaming': {
            'phase': 'waiting_permission',
            'parts': [],
            'permission': {
              'request_id': 'r1',
              'title': 'Run command',
              'input': 'sh test.sh',
              'options': [
                {'id': 'deny', 'label': 'Deny'},
                {'id': 'allow', 'label': 'Allow'},
              ],
            },
          },
        });
        await pumpTui(tester, 3);
        expect(tester.terminalState, containsText('Run command'));
        tester.sendKeyEvent(
          const KeyboardEvent(logicalKey: LogicalKey.arrowDown),
        );
        await pumpTui(tester);
        tester.sendEnter();
        await pumpTui(tester, 3);
        expect(backend.called('threads/respondPermission'), isTrue);
        expect(
          backend.lastCall('threads/respondPermission')['params']['option_id'],
          'allow',
        );
      }, size: const Size(100, 30));
    });

    test('answers a text ask prompt', () async {
      await testNocterm('ask prompt', (tester) async {
        final backend = FakeTuiBackend();
        await tester.pumpComponent(
          DevinoriumTuiApp(backend: backend, projectTarget: '/tmp/demo'),
        );
        await pumpTui(tester, 6);
        backend.emit('thread/streaming', {
          'thread_id': 't1',
          'streaming': {
            'phase': 'waiting_ask',
            'parts': [],
            'ask': {
              'request_id': 'a1',
              'message': 'Need input',
              'questions': [
                {
                  'id': 'q1',
                  'prompt': 'What should change?',
                  'description': '',
                  'field_type': 'text',
                  'required': true,
                  'options': [],
                },
              ],
            },
          },
        });
        await pumpTui(tester, 3);
        expect(tester.terminalState, containsText('What should change?'));
        tester.enterText('use the shared parser');
        await pumpTui(tester);
        tester.sendEnter();
        await pumpTui(tester, 3);
        expect(backend.called('threads/respondAsk'), isTrue);
        expect(backend.lastCall('threads/respondAsk')['params']['answers'], {
          'q1': 'use the shared parser',
        });
      }, size: const Size(100, 30));
    });

    test('Ctrl+C stops a running turn when the composer is empty', () async {
      await testNocterm('stop running turn', (tester) async {
        final backend = FakeTuiBackend();
        await tester.pumpComponent(
          DevinoriumTuiApp(backend: backend, projectTarget: '/tmp/demo'),
        );
        await pumpTui(tester, 6);
        backend.emit('thread/streaming', {
          'thread_id': 't1',
          'streaming': {'phase': 'running', 'parts': []},
        });
        await pumpTui(tester, 2);
        tester.sendKeyEvent(
          const KeyboardEvent(
            logicalKey: LogicalKey.keyC,
            modifiers: ModifierKeys(ctrl: true),
          ),
        );
        await pumpTui(tester, 2);
        expect(backend.called('threads/stop'), isTrue);
      }, size: const Size(100, 30));
    });

    test(
      'applies provider, model, permission, and reasoning settings',
      () async {
        await testNocterm('settings picker', (tester) async {
          final backend = FakeTuiBackend();
          await tester.pumpComponent(
            DevinoriumTuiApp(backend: backend, projectTarget: '/tmp/demo'),
          );
          await pumpTui(tester, 6);
          tester.sendKeyEvent(
            const KeyboardEvent(
              logicalKey: LogicalKey.keyP,
              modifiers: ModifierKeys(ctrl: true),
            ),
          );
          await pumpTui(tester, 8);
          expect(tester.terminalState, containsText('Thread settings'));
          tester.sendEnter();
          await pumpTui(tester, 4);
          expect(backend.called('threads/updateSettings'), isTrue);
          final params = backend.lastCall('threads/updateSettings')['params'];
          expect(params['provider'], 'devin-cli');
          expect(params['model'], 'devin');
          expect(params['permission_mode'], 'normal');
          expect(params['reasoning_effort'], '');
        }, size: const Size(100, 30));
      },
    );

    test('moves through login fields before submitting', () async {
      await testNocterm('login fields', (tester) async {
        final backend = FakeTuiBackend()..requireAuth = true;
        await tester.pumpComponent(
          DevinoriumTuiApp(
            backend: backend,
            serverUrl: 'http://example.test',
            projectTarget: '/tmp/demo',
          ),
        );
        await pumpTui(tester, 6);
        expect(tester.terminalState, containsText('Log in'));
        tester.enterText('user');
        await pumpTui(tester);
        tester.sendEnter();
        await pumpTui(tester, 4);
        expect(backend.called('server/login'), isFalse);
        tester.enterText('password');
        await pumpTui(tester);
        tester.sendEnter();
        await pumpTui(tester, 4);
        expect(backend.called('server/login'), isFalse);
        tester.sendEnter();
        await pumpTui(tester, 5);
        expect(backend.called('server/login'), isTrue);
        expect(backend.lastCall('server/login')['params']['username'], 'user');
      }, size: const Size(100, 30));
    });

    test('keeps the password when the server asks for TOTP', () async {
      await testNocterm('totp login retry', (tester) async {
        final backend = FakeTuiBackend()
          ..requireAuth = true
          ..totpRequired = true;
        await tester.pumpComponent(
          DevinoriumTuiApp(
            backend: backend,
            serverUrl: 'http://example.test',
            projectTarget: '/tmp/demo',
          ),
        );
        await pumpTui(tester, 6);
        tester.enterText('user');
        tester.sendEnter();
        await pumpTui(tester);
        tester.enterText('password');
        tester.sendEnter();
        await pumpTui(tester);
        tester.sendEnter();
        await pumpTui(tester, 4);
        expect(backend.called('projects/createForPath'), isFalse);
        tester.enterText('123456');
        await pumpTui(tester);
        tester.sendEnter();
        await pumpTui(tester, 6);
        final logins = backend.calls
            .where((call) => call['method'] == 'server/login')
            .toList();
        expect(logins, hasLength(2));
        expect(logins.last['params']['password'], 'password');
        expect(logins.last['params']['totp'], '123456');
      }, size: const Size(100, 30));
    });

    test('loads an older transcript page at the transcript top', () async {
      await testNocterm('older transcript page', (tester) async {
        final backend = FakeTuiBackend()..hasMore = true;
        await tester.pumpComponent(
          DevinoriumTuiApp(backend: backend, projectTarget: '/tmp/demo'),
        );
        await pumpTui(tester, 6);
        tester.sendKeyEvent(const KeyboardEvent(logicalKey: LogicalKey.tab));
        await pumpTui(tester);
        tester.sendKeyEvent(const KeyboardEvent(logicalKey: LogicalKey.tab));
        await pumpTui(tester);
        tester.sendKeyEvent(const KeyboardEvent(logicalKey: LogicalKey.pageUp));
        await pumpTui(tester, 5);
        expect(backend.called('threads/loadMoreMessages'), isTrue);
        expect(tester.terminalState, containsText('older transcript page'));
      }, size: const Size(100, 30));
    });

    test('closes the previous worker thread after switching threads', () async {
      await testNocterm('close switched thread', (tester) async {
        final backend = FakeTuiBackend();
        await tester.pumpComponent(
          DevinoriumTuiApp(backend: backend, projectTarget: '/tmp/demo'),
        );
        await pumpTui(tester, 6);
        tester.sendKeyEvent(
          const KeyboardEvent(
            logicalKey: LogicalKey.keyN,
            modifiers: ModifierKeys(ctrl: true),
          ),
        );
        await pumpTui(tester, 6);
        tester.sendKeyEvent(
          const KeyboardEvent(
            logicalKey: LogicalKey.keyO,
            modifiers: ModifierKeys(ctrl: true),
          ),
        );
        await pumpTui(tester);
        tester.sendKeyEvent(
          const KeyboardEvent(logicalKey: LogicalKey.arrowDown),
        );
        await pumpTui(tester);
        tester.sendEnter();
        await pumpTui(tester, 6);
        expect(backend.called('threads/close'), isTrue);
        expect(backend.lastCall('threads/close')['params']['thread_id'], 't2');
      }, size: const Size(100, 30));
    });

    test('Ctrl+C cancels a permission prompt', () async {
      await testNocterm('cancel permission prompt', (tester) async {
        final backend = FakeTuiBackend();
        await tester.pumpComponent(
          DevinoriumTuiApp(backend: backend, projectTarget: '/tmp/demo'),
        );
        await pumpTui(tester, 6);
        backend.emit('thread/streaming', {
          'thread_id': 't1',
          'streaming': {
            'phase': 'waiting_permission',
            'parts': [],
            'permission': {
              'request_id': 'r1',
              'title': 'Run command',
              'input': 'sh test.sh',
              'options': [
                {'id': 'allow', 'label': 'Allow'},
              ],
            },
          },
        });
        await pumpTui(tester, 3);
        tester.sendKeyEvent(
          const KeyboardEvent(
            logicalKey: LogicalKey.keyC,
            modifiers: ModifierKeys(ctrl: true),
          ),
        );
        await pumpTui(tester, 3);
        expect(backend.called('threads/respondPermission'), isTrue);
        expect(
          backend.lastCall('threads/respondPermission')['params']['option_id'],
          isNull,
        );
      }, size: const Size(100, 30));
    });

    test('opens the thread picker and help overlay at a narrow size', () async {
      await testNocterm('overlays narrow', (tester) async {
        final backend = FakeTuiBackend();
        await tester.pumpComponent(
          DevinoriumTuiApp(backend: backend, projectTarget: '/tmp/demo'),
        );
        await pumpTui(tester, 6);
        final listCallsBefore = backend.calls
            .where((call) => call['method'] == 'threads/list')
            .length;
        tester.sendKeyEvent(
          const KeyboardEvent(
            logicalKey: LogicalKey.keyO,
            modifiers: ModifierKeys(ctrl: true),
          ),
        );
        await pumpTui(tester, 2);
        expect(
          backend.calls.where((call) => call['method'] == 'threads/list'),
          hasLength(greaterThan(listCallsBefore)),
        );
        expect(tester.terminalState, containsText('Open thread'));
        tester.sendKeyEvent(const KeyboardEvent(logicalKey: LogicalKey.escape));
        await pumpTui(tester);
        tester.sendKeyEvent(const KeyboardEvent(logicalKey: LogicalKey.tab));
        await pumpTui(tester);
        tester.enterText('?');
        await pumpTui(tester);
        expect(tester.terminalState, containsText('Keyboard help'));
      }, size: const Size(60, 20));
    });
  });
}
