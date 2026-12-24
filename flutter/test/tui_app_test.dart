import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:devinorium_frontend/tui/app/devinorium_tui_app.dart';
import 'package:devinorium_frontend/tui/app/tui_clipboard.dart';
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
  var threadTitle = 'First thread';
  var selectedProvider = 'devin-cli';
  var selectedModel = 'devin';
  var serverUrl = 'http://127.0.0.1:1';
  var switchRequiresAuth = false;
  var switchDropsConnection = false;
  var switchedServer = false;

  Map<String, dynamic> get thread => {
    'id': 't1',
    'project_id': 1,
    'title': threadTitle,
    'draft': '',
    'permission_mode': 'normal',
    'provider': selectedProvider,
    'model': selectedModel,
    'composer_mode': 'code',
    'linked_mr': {
      'provider': 'gitlab',
      'hostname': 'gitlab.com',
      'project_path': 'group/demo',
      'iid': 7,
      'web_url': 'https://gitlab.com/group/demo/-/merge_requests/7',
    },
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
      case 'server/list':
        return {
          'servers': [
            {
              'index': 1,
              'id': 'local',
              'label': 'Local server',
              'base_url': 'http://127.0.0.1:1',
              'username': 'local',
              'is_local': true,
              'current': true,
            },
            {
              'index': 2,
              'id': 'remote',
              'label': 'Remote',
              'base_url': 'https://devinorium.example',
              'username': 'alice',
              'is_local': false,
              'current': false,
            },
          ],
        };
      case 'server/switch':
        switchedServer = true;
        serverUrl = 'https://devinorium.example';
        if (switchRequiresAuth) requireAuth = true;
        return serverStatus;
      case 'projects/createForPath':
        return {
          'project': {'id': 1, 'name': 'demo', 'path': '/tmp/demo'},
        };
      case 'projects/add':
        return {
          'project': {'id': 2, 'name': 'added', 'path': params['path']},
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
      case 'threads/rename':
        threadTitle = params['title'] as String? ?? threadTitle;
        return {'ok': true};
      case 'threads/delete':
        return {'ok': true};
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
        selectedProvider = params['provider'] as String? ?? selectedProvider;
        selectedModel = params['model'] as String? ?? selectedModel;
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
            {'id': 'devin-cli', 'display_name': 'Devin', 'available': true},
            {'id': 'codex', 'display_name': 'Codex', 'available': true},
          ],
        };
      case 'models/list':
        final provider = params['provider'] as String? ?? 'devin-cli';
        return {
          'models': provider == 'codex'
              ? [
                  {
                    'id': 'gpt-5',
                    'label': 'GPT-5',
                    'supported_reasoning_efforts': ['high'],
                  },
                ]
              : [
                  {
                    'id': 'devin',
                    'label': 'Devin',
                    'supported_reasoning_efforts': ['high'],
                  },
                  {
                    'id': 'swe-2-1',
                    'label': 'SWE-2.1',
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
    'connected': !requireAuth && !(switchedServer && switchDropsConnection),
    'auth_required': requireAuth,
    'error': switchedServer && switchDropsConnection
        ? 'connection refused'
        : null,
    'server_url': serverUrl,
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
      'provider': selectedProvider,
      'model': selectedModel,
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

class MultiProjectFakeTuiBackend extends FakeTuiBackend {
  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, dynamic> params = const {},
  ]) async {
    if (method == 'projects/createForPath' && params['path'] == '/tmp/other') {
      return {
        'project': {'id': 2, 'name': 'other', 'path': '/tmp/other'},
      };
    }
    if (method == 'projects/list') {
      return {
        'projects': [
          {'id': 1, 'name': 'demo', 'path': '/tmp/demo'},
          {'id': 2, 'name': 'other', 'path': '/tmp/other'},
        ],
      };
    }
    if (method == 'threads/list' && params['project_id'] == 2) {
      return {'threads': <Map<String, dynamic>>[]};
    }
    return super.call(method, params);
  }
}

class FakeClipboard extends TuiClipboard {
  FakeClipboard(this.paste)
    : super(
        operatingSystem: 'linux',
        runner: (executable, arguments) async => ProcessResult(0, 0, '', ''),
      );

  final TuiClipboardPaste paste;

  @override
  Future<TuiClipboardPaste> read() async => paste;
}

Future<void> pumpTui(NoctermTester tester, [int frames = 3]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 1));
  }
}

Future<void> pumpTuiUntil(
  NoctermTester tester,
  bool Function() condition, {
  int frames = 60,
}) async {
  for (var i = 0; i < frames; i++) {
    await pumpTui(tester);
    if (condition()) return;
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

    test('removes the sidebar, input hint, and idle status details', () async {
      await testNocterm('simplified interface', (tester) async {
        final backend = FakeTuiBackend();
        await tester.pumpComponent(
          DevinoriumTuiApp(backend: backend, projectTarget: '/tmp/demo'),
        );
        await pumpTui(tester, 6);
        final text = tester.terminalState.getText();
        expect(text.contains('/tmp/demo'), isFalse);
        expect(text.contains('Enter sends'), isFalse);
        expect(text.contains('Ctrl+J'), isFalse);
        expect(text.contains('connected'), isFalse);
        expect(text.contains('idle'), isFalse);
        expect(text.contains('devin-cli'), isFalse);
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

    test(
      'runs thread slash commands and shows merge request details',
      () async {
        await testNocterm('thread slash commands', (tester) async {
          final backend = FakeTuiBackend();
          await tester.pumpComponent(
            DevinoriumTuiApp(backend: backend, projectTarget: '/tmp/demo'),
          );
          await pumpTui(tester, 6);

          tester.enterText('/thread rename Fix the parser');
          await pumpTui(tester);
          tester.sendEnter();
          await pumpTui(tester, 8);
          expect(backend.called('threads/rename'), isTrue);
          expect(
            backend.lastCall('threads/rename')['params']['title'],
            'Fix the parser',
          );

          tester.enterText('/thread details');
          await pumpTui(tester);
          tester.sendEnter();
          await pumpTui(tester, 5);
          expect(tester.terminalState, containsText('Thread details'));
          expect(
            tester.terminalState,
            containsText('gitlab.com/group/demo/-/merge_requests/7'),
          );
        }, size: const Size(110, 32));
      },
    );

    test(
      'lists projects, servers, and models through slash commands',
      () async {
        await testNocterm('resource slash commands', (tester) async {
          final backend = FakeTuiBackend();
          await tester.pumpComponent(
            DevinoriumTuiApp(backend: backend, projectTarget: '/tmp/demo'),
          );
          await pumpTui(tester, 6);

          tester.enterText('/project ls');
          await pumpTui(tester);
          tester.sendEnter();
          await pumpTui(tester, 4);
          expect(tester.terminalState, containsText('Projects:'));
          expect(tester.terminalState, containsText('/tmp/demo'));

          tester.enterText('/server ls');
          await pumpTui(tester);
          tester.sendEnter();
          await pumpTui(tester, 4);
          expect(tester.terminalState, containsText('Servers:'));
          expect(tester.terminalState, containsText('Remote'));

          tester.enterText('/model ls');
          await pumpTui(tester);
          tester.sendEnter();
          await pumpTui(tester, 8);
          expect(tester.terminalState, containsText('Models:'));
          expect(tester.terminalState, containsText('SWE-2.1'));
        }, size: const Size(110, 34));
      },
    );

    test('selects providers and models through slash commands', () async {
      await testNocterm('provider model slash commands', (tester) async {
        final backend = FakeTuiBackend();
        await tester.pumpComponent(
          DevinoriumTuiApp(backend: backend, projectTarget: '/tmp/demo'),
        );
        await pumpTui(tester, 6);

        tester.enterText('/provider select codex');
        await pumpTui(tester);
        tester.sendEnter();
        await pumpTui(tester, 8);
        var params = backend.lastCall('threads/updateSettings')['params'];
        expect(params['provider'], 'codex');
        expect(params['model'], 'gpt-5');

        tester.enterText('/model select swe-2-1');
        await pumpTui(tester);
        tester.sendEnter();
        await pumpTui(tester, 8);
        params = backend.lastCall('threads/updateSettings')['params'];
        expect(params['provider'], 'devin-cli');
        expect(params['model'], 'swe-2-1');
      }, size: const Size(100, 30));
    });

    test('uses shift enter for newlines and disables ctrl j', () async {
      await testNocterm('shift enter newline', (tester) async {
        final backend = FakeTuiBackend();
        await tester.pumpComponent(
          DevinoriumTuiApp(backend: backend, projectTarget: '/tmp/demo'),
        );
        await pumpTui(tester, 6);
        final state = tester.findState<DevinoriumTuiAppState>();

        tester.enterText('first');
        await pumpTui(tester);
        tester.sendKeyEvent(
          const KeyboardEvent(
            logicalKey: LogicalKey.enter,
            modifiers: ModifierKeys(shift: true),
          ),
        );
        await pumpTui(tester);
        tester.enterText('second');
        await pumpTui(tester);
        expect(state.composerController.text, 'first\nsecond');

        state.composerController.clear();
        tester.enterText('first');
        await pumpTui(tester);
        tester.sendKeyEvent(
          const KeyboardEvent(
            logicalKey: LogicalKey.keyJ,
            modifiers: ModifierKeys(ctrl: true),
          ),
        );
        await pumpTui(tester);
        tester.enterText('second');
        await pumpTui(tester);
        expect(state.composerController.text, 'firstsecond');

        state.composerController.clear();
        tester.enterText('first');
        await pumpTui(tester);
        tester.sendKeyEvent(
          const KeyboardEvent(
            logicalKey: LogicalKey.enter,
            modifiers: ModifierKeys(ctrl: true),
          ),
        );
        await pumpTui(tester);
        tester.enterText('second');
        await pumpTui(tester);
        expect(state.composerController.text, 'firstsecond');
      }, size: const Size(100, 30));
    });

    test('pastes clipboard images as message attachments', () async {
      await testNocterm('image paste', (tester) async {
        final backend = FakeTuiBackend();
        final clipboard = FakeClipboard(
          TuiClipboardPaste(
            imageBytes: Uint8List.fromList(const [137, 80, 78, 71, 13, 10]),
          ),
        );
        await tester.pumpComponent(
          DevinoriumTuiApp(
            backend: backend,
            projectTarget: '/tmp/demo',
            clipboard: clipboard,
          ),
        );
        await pumpTui(tester, 6);
        final state = tester.findState<DevinoriumTuiAppState>();

        tester.sendKeyEvent(
          const KeyboardEvent(
            logicalKey: LogicalKey.keyV,
            modifiers: ModifierKeys(ctrl: true),
          ),
        );
        await pumpTuiUntil(
          tester,
          () => tester.terminalState.containsText('1 attachment'),
        );
        expect(state.attachments.paths, hasLength(1));
        final pastedImagePath = state.attachments.paths.single;
        expect(File(pastedImagePath).existsSync(), isTrue);
        expect(tester.terminalState, containsText('1 attachment'));

        tester.enterText('what is in this image');
        await pumpTui(tester);
        tester.sendEnter();
        await pumpTui(tester, 8);
        final params = backend.lastCall('threads/send')['params'];
        expect(params['files'], [pastedImagePath]);
        expect(state.attachments.paths, hasLength(0));
      }, size: const Size(100, 30));
    });

    test('pastes image file paths without inserting the path text', () async {
      await testNocterm('file path paste', (tester) async {
        final file = await File(
          '${Directory.systemTemp.path}/devinorium-tui-test-${DateTime.now().microsecondsSinceEpoch}.png',
        ).create();
        addTearDown(() async {
          if (await file.exists()) await file.delete();
        });
        final backend = FakeTuiBackend();
        final clipboard = FakeClipboard(TuiClipboardPaste(text: file.path));
        await tester.pumpComponent(
          DevinoriumTuiApp(
            backend: backend,
            projectTarget: '/tmp/demo',
            clipboard: clipboard,
          ),
        );
        await pumpTui(tester, 6);
        final state = tester.findState<DevinoriumTuiAppState>();

        tester.sendKeyEvent(
          const KeyboardEvent(
            logicalKey: LogicalKey.keyV,
            modifiers: ModifierKeys(ctrl: true),
          ),
        );
        await pumpTui(tester, 8);
        expect(state.attachments.paths, [file.path]);
        expect(state.composerController.text, '');
      }, size: const Size(100, 30));
    });

    test('opens the model picker and selects a model with the mouse', () async {
      await testNocterm('mouse model picker', (tester) async {
        final backend = FakeTuiBackend();
        await tester.pumpComponent(
          DevinoriumTuiApp(backend: backend, projectTarget: '/tmp/demo'),
        );
        await pumpTui(tester, 6);

        final modelButtons = tester.terminalState.findText('devin ▾');
        expect(modelButtons.length, greaterThan(0));
        await tester.tap(modelButtons.first.x + 1, modelButtons.first.y);
        await pumpTui(tester, 10);
        expect(tester.terminalState, containsText('Select model'));
        expect(tester.terminalState, containsText('Search models'));

        final matches = tester.terminalState.findText('SWE-2.1');
        expect(matches.length, greaterThan(0));
        await tester.tap(matches.first.x + 1, matches.first.y);
        await pumpTui(tester, 8);
        expect(backend.called('threads/updateSettings'), isTrue);
        final params = backend.lastCall('threads/updateSettings')['params'];
        expect(params['provider'], 'devin-cli');
        expect(params['model'], 'swe-2-1');
      }, size: const Size(110, 34));
    });

    test('logs into the newly selected server after switching', () async {
      await testNocterm('login after server switch', (tester) async {
        final backend = FakeTuiBackend()
          ..serverUrl = 'http://original.example'
          ..switchRequiresAuth = true;
        await tester.pumpComponent(
          DevinoriumTuiApp(
            backend: backend,
            serverUrl: 'http://original.example',
            projectTarget: '/tmp/demo',
          ),
        );
        await pumpTui(tester, 6);

        tester.enterText('/server switch remote');
        await pumpTui(tester);
        tester.sendEnter();
        await pumpTui(tester, 8);
        expect(tester.terminalState, containsText('Log in'));
        expect(
          tester.terminalState,
          containsText('https://devinorium.example'),
        );

        tester.enterText('user');
        tester.sendEnter();
        await pumpTui(tester);
        tester.enterText('password');
        tester.sendEnter();
        await pumpTui(tester);
        final projectCalls = backend.calls
            .where((call) => call['method'] == 'projects/createForPath')
            .length;
        tester.sendEnter();
        await pumpTui(tester, 6);
        expect(backend.called('server/login'), isTrue);
        expect(
          backend.lastCall('server/login')['params']['server_url'],
          'https://devinorium.example',
        );
        expect(
          backend.calls
              .where((call) => call['method'] == 'projects/createForPath')
              .length,
          projectCalls,
        );
      }, size: const Size(110, 32));
    });

    test(
      'switches servers and leaves projects through slash commands',
      () async {
        await testNocterm('server project slash commands', (tester) async {
          final backend = FakeTuiBackend();
          await tester.pumpComponent(
            DevinoriumTuiApp(backend: backend, projectTarget: '/tmp/demo'),
          );
          await pumpTui(tester, 6);
          final state = tester.findState<DevinoriumTuiAppState>();

          tester.enterText('/project leave');
          await pumpTui(tester);
          tester.sendEnter();
          await pumpTui(tester, 6);
          expect(state.session.project.length, 0);
          expect(state.session.activeThreadId, isNull);

          tester.enterText('ordinary prompt');
          await pumpTui(tester);
          tester.sendEnter();
          await pumpTui(tester, 4);
          expect(backend.called('threads/send'), isFalse);
          expect(state.composerController.text, 'ordinary prompt');
          state.composerController.clear();

          tester.enterText('/thread new');
          await pumpTui(tester);
          tester.sendEnter();
          await pumpTui(tester, 4);
          expect(state.session.notices, contains('No project is open'));

          tester.enterText('/model select swe-2-1');
          await pumpTui(tester);
          tester.sendEnter();
          await pumpTui(tester, 6);
          expect(state.session.notices, contains('No thread is open'));

          tester.enterText('/project open demo');
          await pumpTui(tester);
          tester.sendEnter();
          await pumpTui(tester, 8);
          expect(state.session.project.length, greaterThan(0));
          expect(state.session.activeThreadId, isNotNull);

          tester.enterText('/server switch remote');
          await pumpTui(tester);
          tester.sendEnter();
          await pumpTui(tester, 8);
          expect(backend.called('server/switch'), isTrue);
          expect(
            backend.lastCall('server/switch')['params']['target'],
            'remote',
          );
          expect(state.session.project.length, 0);
          expect(state.session.activeThreadId, isNull);
          expect(
            state.session.notices,
            anyElement(contains('Use /project list')),
          );
        }, size: const Size(110, 32));
      },
    );

    test('expands the home directory when adding a project', () async {
      await testNocterm('project add home path', (tester) async {
        final backend = FakeTuiBackend();
        await tester.pumpComponent(
          DevinoriumTuiApp(backend: backend, projectTarget: '/tmp/demo'),
        );
        await pumpTui(tester, 6);

        tester.enterText('/project add ~/demo');
        await pumpTui(tester);
        tester.sendEnter();
        await pumpTui(tester, 8);

        expect(backend.called('projects/add'), isTrue);
        expect(
          backend.lastCall('projects/add')['params']['path'],
          '${Platform.environment['HOME']}/demo',
        );
      }, size: const Size(100, 30));
    });

    test('closes the previous worker after opening another project', () async {
      await testNocterm('project switch closes worker', (tester) async {
        final backend = MultiProjectFakeTuiBackend();
        await tester.pumpComponent(
          DevinoriumTuiApp(backend: backend, projectTarget: '/tmp/demo'),
        );
        await pumpTui(tester, 6);

        tester.enterText('/project add /tmp/other');
        await pumpTui(tester);
        tester.sendEnter();
        await pumpTui(tester, 10);

        expect(backend.called('threads/close'), isTrue);
        expect(backend.lastCall('threads/close')['params']['thread_id'], 't1');
        expect(backend.called('threads/create'), isTrue);
      }, size: const Size(100, 30));
    });

    test('selects a model picker row with the keyboard', () async {
      await testNocterm('keyboard model picker', (tester) async {
        final backend = FakeTuiBackend();
        await tester.pumpComponent(
          DevinoriumTuiApp(backend: backend, projectTarget: '/tmp/demo'),
        );
        await pumpTui(tester, 6);

        tester.enterText('/model');
        await pumpTui(tester);
        tester.sendEnter();
        await pumpTui(tester, 10);
        expect(tester.terminalState, containsText('Select model'));

        tester.sendKeyEvent(
          const KeyboardEvent(logicalKey: LogicalKey.arrowDown),
        );
        await pumpTui(tester);
        tester.sendEnter();
        await pumpTui(tester, 8);
        expect(backend.called('threads/updateSettings'), isTrue);
        var params = backend.lastCall('threads/updateSettings')['params'];
        expect(params['provider'], 'devin-cli');
        expect(params['model'], 'swe-2-1');

        tester.enterText('/model');
        await pumpTui(tester);
        tester.sendEnter();
        await pumpTui(tester, 10);
        tester.enterText('gpt');
        await pumpTui(tester, 3);
        tester.sendEnter();
        await pumpTui(tester, 8);
        params = backend.lastCall('threads/updateSettings')['params'];
        expect(params['provider'], 'codex');
        expect(params['model'], 'gpt-5');
      }, size: const Size(110, 34));
    });

    test('keeps commands available when a server switch fails', () async {
      await testNocterm('failed server switch', (tester) async {
        final backend = FakeTuiBackend()..switchDropsConnection = true;
        await tester.pumpComponent(
          DevinoriumTuiApp(backend: backend, projectTarget: '/tmp/demo'),
        );
        await pumpTui(tester, 6);
        final state = tester.findState<DevinoriumTuiAppState>();

        tester.enterText('/server switch remote');
        await pumpTui(tester);
        tester.sendEnter();
        await pumpTui(tester, 8);

        expect(backend.called('server/switch'), isTrue);
        expect(state.session.booted, isTrue);
        expect(state.session.error, contains('connection refused'));
        expect(tester.terminalState, containsText('Ask Devinorium'));
      }, size: const Size(110, 32));
    });

    test(
      'does not reopen the initial thread after switching servers',
      () async {
        await testNocterm('server switch ignores initial thread', (
          tester,
        ) async {
          final backend = FakeTuiBackend();
          await tester.pumpComponent(
            DevinoriumTuiApp(backend: backend, initialThreadId: 'old-thread'),
          );
          await pumpTui(tester, 8);
          expect(
            backend.lastCall('threads/open')['params']['thread_id'],
            'old-thread',
          );

          final openCount = backend.calls
              .where((call) => call['method'] == 'threads/open')
              .length;
          tester.enterText('/server switch remote');
          await pumpTui(tester);
          tester.sendEnter();
          await pumpTui(tester, 10);

          expect(
            backend.calls
                .where((call) => call['method'] == 'threads/open')
                .length,
            openCount,
          );
        }, size: const Size(110, 32));
      },
    );

    test('closes the active thread view through the slash command', () async {
      await testNocterm('close thread slash command', (tester) async {
        final backend = FakeTuiBackend();
        await tester.pumpComponent(
          DevinoriumTuiApp(backend: backend, projectTarget: '/tmp/demo'),
        );
        await pumpTui(tester, 6);
        final state = tester.findState<DevinoriumTuiAppState>();
        tester.enterText('/thread close');
        await pumpTui(tester);
        tester.sendEnter();
        await pumpTui(tester, 8);
        expect(backend.called('threads/close'), isTrue);
        expect(backend.lastCall('threads/close')['params']['thread_id'], 't1');
        expect(backend.called('threads/delete'), isFalse);
        expect(state.session.activeThreadId, isNull);
        expect(state.session.threads, hasLength(1));
      }, size: const Size(100, 30));
    });

    test('opens complete help through the slash command', () async {
      await testNocterm('help slash command', (tester) async {
        final backend = FakeTuiBackend();
        await tester.pumpComponent(
          DevinoriumTuiApp(backend: backend, projectTarget: '/tmp/demo'),
        );
        await pumpTui(tester, 6);
        tester.enterText('/help');
        await pumpTui(tester);
        tester.sendEnter();
        await pumpTui(tester, 4);
        expect(tester.terminalState, containsText('Help'));
        expect(tester.terminalState, containsText('/project list|ls'));
        expect(tester.terminalState, containsText('/thread details'));
        expect(tester.terminalState, containsText('/server switch'));
        expect(tester.terminalState.getText().contains('Ctrl+J'), isFalse);
        tester.sendKeyEvent(const KeyboardEvent(logicalKey: LogicalKey.end));
        await pumpTui(tester, 3);
        expect(tester.terminalState, containsText('Shift+Enter'));
        expect(tester.terminalState, containsText('Ctrl+V'));
      }, size: const Size(100, 36));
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
        expect(tester.terminalState, containsText('Help'));
        expect(tester.terminalState, containsText('/project list|ls'));
      }, size: const Size(60, 20));
    });
  });
}
