import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:devinorium_frontend/client/client_core_session.dart';
import 'package:devinorium_frontend/client/client_core_worker.dart';
import 'package:devinorium_frontend/client/ipc/frame_codec.dart';
import 'package:devinorium_frontend/client/ipc/json_rpc.dart';
import 'package:devinorium_frontend/client/server_credential_store.dart';
import 'package:devinorium_frontend/servers/server_profile.dart';
import 'package:devinorium_frontend/services/local_server_io.dart';
import 'package:devinorium_frontend/tui/ipc/json_rpc_client.dart';
import 'package:flutter_test/flutter_test.dart';

class _KillableFakeProcess implements Process {
  final Completer<int> exitCompleter = Completer<int>();
  final StreamController<List<int>> stdinController =
      StreamController<List<int>>();
  int killCalls = 0;

  @override
  Future<int> get exitCode => exitCompleter.future;

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    killCalls++;
    if (!exitCompleter.isCompleted) exitCompleter.complete(0);
    return true;
  }

  @override
  int get pid => 4242;

  @override
  Stream<List<int>> get stderr => const Stream<List<int>>.empty();

  @override
  IOSink get stdin => IOSink(stdinController);

  @override
  Stream<List<int>> get stdout => const Stream<List<int>>.empty();
}

void main() {
  group('NdjsonFrameSplitter', () {
    test('splits frames across chunk boundaries', () {
      final splitter = NdjsonFrameSplitter();
      expect(splitter.push(utf8.encode('{"a":1}')), isEmpty);
      final frames = splitter.push(utf8.encode('\n{"b":2}\n'));
      expect(frames, hasLength(2));
      expect(utf8.decode(frames[0]), '{"a":1}');
      expect(utf8.decode(frames[1]), '{"b":2}');
    });

    test('rejects oversized frames and resynchronizes at the next newline', () {
      final splitter = NdjsonFrameSplitter(maxFrameBytes: 8);
      expect(
        () => splitter.push(utf8.encode('123456789')),
        throwsA(isA<FrameTooLargeException>()),
      );
      expect(splitter.push(utf8.encode('tail\n')), isEmpty);
      final frames = splitter.push(utf8.encode('{}\n'));
      expect(frames, hasLength(1));
      expect(utf8.decode(frames.single), '{}');
    });
  });

  group('JsonRpcClient', () {
    test('resolves responses and surfaces notifications', () async {
      final input = StreamController<String>();
      final written = <String>[];
      final client = JsonRpcClient(lines: input.stream, writeLine: written.add);
      final future = client.call('initialize', {'protocol_version': 1});
      final request = jsonDecode(written.single) as Map<String, dynamic>;
      final notificationFuture = client.notifications.first;
      input.add(
        jsonEncode(jsonRpcNotification('server/state', {'connected': true})),
      );
      input.add(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': request['id'],
          'result': {'protocol_version': 1},
        }),
      );
      expect(await future, {'protocol_version': 1});
      final notification = await notificationFuture;
      expect(notification.method, 'server/state');
      expect(notification.params['connected'], isTrue);
      await input.close();
      await client.close();
    });

    test('times out requests that never receive a response', () async {
      final input = StreamController<String>();
      final client = JsonRpcClient(
        lines: input.stream,
        writeLine: (_) {},
        requestTimeout: const Duration(milliseconds: 10),
      );
      await expectLater(
        client.call('server/status'),
        throwsA(isA<TimeoutException>()),
      );
      await input.close();
      await client.close();
    });

    test('completes request errors as JsonRpcFailure', () async {
      final input = StreamController<String>();
      final written = <String>[];
      final client = JsonRpcClient(lines: input.stream, writeLine: written.add);
      final future = client.call('bogus');
      final request = jsonDecode(written.single) as Map<String, dynamic>;
      input.add(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': request['id'],
          'error': {'code': methodNotFound, 'message': 'unknown method'},
        }),
      );
      await expectLater(future, throwsA(isA<JsonRpcFailure>()));
      await input.close();
      await client.close();
    });
  });

  group('ClientCoreWorker', () {
    test('rejects malformed frames and unsupported versions', () async {
      final lines = <String>[];
      final worker = ClientCoreWorker(
        session: ClientCoreSession(
          credentialStore: ServerCredentialStore(
            filePath:
                '${Directory.systemTemp.path}/core-test-${DateTime.now().microsecondsSinceEpoch}.json',
          ),
        ),
        writeLine: lines.add,
      );
      await worker.handleLine('not-json');
      final malformed = jsonDecode(lines.removeLast()) as Map<String, dynamic>;
      expect(malformed['error']['code'], parseError);

      await worker.handleLine(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'initialize',
          'params': {'protocol_version': 999},
        }),
      );
      final version = jsonDecode(lines.removeLast()) as Map<String, dynamic>;
      expect(version['error']['code'], invalidParams);

      await worker.handleLine(
        jsonEncode({'jsonrpc': '2.0', 'id': 2, 'method': 'server/status'}),
      );
      final uninitialized =
          jsonDecode(lines.removeLast()) as Map<String, dynamic>;
      expect(uninitialized['error']['code'], invalidRequest);
      await worker.close();
    });

    test('accepts shutdown before initialize', () async {
      final lines = <String>[];
      final worker = ClientCoreWorker(
        session: ClientCoreSession(
          credentialStore: ServerCredentialStore(
            filePath:
                '${Directory.systemTemp.path}/core-test-${DateTime.now().microsecondsSinceEpoch}.json',
          ),
        ),
        writeLine: lines.add,
      );
      await worker.handleLine(
        jsonEncode({'jsonrpc': '2.0', 'id': 1, 'method': 'shutdown'}),
      );
      final shutdown = jsonDecode(lines.removeLast()) as Map<String, dynamic>;
      expect(shutdown['result']['ok'], isTrue);
      await worker.done;
    });

    test('initializes, rejects unknown methods, and shuts down', () async {
      final lines = <String>[];
      final worker = ClientCoreWorker(
        session: ClientCoreSession(
          credentialStore: ServerCredentialStore(
            filePath:
                '${Directory.systemTemp.path}/core-test-${DateTime.now().microsecondsSinceEpoch}.json',
          ),
        ),
        writeLine: lines.add,
      );
      await worker.handleLine(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'initialize',
          'params': {'protocol_version': clientCoreProtocolVersion},
        }),
      );
      final initialized =
          jsonDecode(lines.removeLast()) as Map<String, dynamic>;
      expect(
        initialized['result']['protocol_version'],
        clientCoreProtocolVersion,
      );

      await worker.handleLine(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 2,
          'method': 'initialize',
          'params': {'protocol_version': clientCoreProtocolVersion},
        }),
      );
      final duplicate = jsonDecode(lines.removeLast()) as Map<String, dynamic>;
      expect(duplicate['error']['code'], invalidRequest);

      await worker.handleLine(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 3,
          'method': 'threads/send',
          'params': {'prompt': 'missing thread'},
        }),
      );
      final missingThread =
          jsonDecode(lines.removeLast()) as Map<String, dynamic>;
      expect(missingThread['error']['code'], invalidParams);

      await worker.handleLine(
        jsonEncode({'jsonrpc': '2.0', 'id': 4, 'method': 'unknown/method'}),
      );
      final unknown = jsonDecode(lines.removeLast()) as Map<String, dynamic>;
      expect(unknown['error']['code'], methodNotFound);

      await worker.handleLine(
        jsonEncode({'jsonrpc': '2.0', 'id': 5, 'method': 'shutdown'}),
      );
      final shutdown = jsonDecode(lines.removeLast()) as Map<String, dynamic>;
      expect(shutdown['result']['ok'], isTrue);
      await worker.done;
    });
  });

  group('ClientCoreSession', () {
    Future<({ClientCoreSession session, _KillableFakeProcess process})>
    startFakeLocalSession(
      Directory dir, {
      bool preserveActiveRunsOnExit = true,
    }) async {
      final binary = File('${dir.path}/devinorium')..createSync();
      final process = _KillableFakeProcess();
      HttpServer? apiServer;
      Future<HttpServer>? startingApi;

      Future<HttpServer> startApi(int port) async {
        final server = await HttpServer.bind(
          InternetAddress.loopbackIPv4,
          port,
        );
        server.listen((request) {
          void writeJson(Object body, [int status = 200]) {
            request.response.statusCode = status;
            request.response.headers.contentType = ContentType.json;
            request.response.write(jsonEncode(body));
            request.response.close();
          }

          switch (request.uri.path) {
            case '/api/auth/me':
              writeJson({
                'id': 1,
                'username': 'local',
                'role': 'owner',
                'totp_enabled': false,
                'is_owner': true,
              });
            case '/api/server/version':
              writeJson({'version': 'test'});
            case '/api/threads/runs':
              writeJson({'running_ids': <String>[]});
            case '/api/threads/runs/events':
              request.response.statusCode = 200;
              request.response.headers.contentType = ContentType(
                'text',
                'event-stream',
              );
              request.response.write(
                'event: runs\ndata: {"running_ids":[],"runs":[]}\n\n',
              );
            default:
              writeJson({'error': 'not found'}, 404);
          }
        });
        return server;
      }

      final manager = LocalServerManager(
        supported: true,
        executablePath: '${dir.path}/runner',
        environment: const {},
        binaryPath: binary.path,
        dataDir: dir.path,
        preserveActiveRunsOnExit: preserveActiveRunsOnExit,
        spawnProcess:
            (exe, args, {required environment, required workingDirectory}) =>
                Future.value(process),
        healthCheck: (url) async {
          final starting = startingApi ??= startApi(url.port);
          apiServer = await starting;
          return true;
        },
      );
      final session = ClientCoreSession(
        credentialStore: ServerCredentialStore(
          filePath: '${dir.path}/servers.json',
        ),
        localServerManager: manager,
      );
      await session.startLocal();
      expect(session.serverStatus()['connected'], isTrue);
      for (var i = 0; i < 40; i++) {
        if (File('${dir.path}/endpoint.json').existsSync()) break;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      addTearDown(() async {
        await apiServer?.close(force: true);
      });
      return (session: session, process: process);
    }

    test('leaves worker-owned servers for stdin watchdog teardown', () async {
      final dir = await Directory.systemTemp.createTemp(
        'devinorium-core-local-active',
      );
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final fixture = await startFakeLocalSession(dir);

      await fixture.session.dispose();

      expect(fixture.process.killCalls, 0);
      expect(File('${dir.path}/endpoint.json').existsSync(), isTrue);
    });

    test('dispose is serialized and idempotent', () async {
      final dir = await Directory.systemTemp.createTemp(
        'devinorium-core-dispose',
      );
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final fixture = await startFakeLocalSession(
        dir,
        preserveActiveRunsOnExit: false,
      );

      await Future.wait([fixture.session.dispose(), fixture.session.dispose()]);
      await fixture.session.dispose();

      expect(fixture.process.killCalls, 1);
    });

    test('stops a local server that does not preserve runs', () async {
      final dir = await Directory.systemTemp.createTemp(
        'devinorium-core-local-idle',
      );
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final fixture = await startFakeLocalSession(
        dir,
        preserveActiveRunsOnExit: false,
      );

      await fixture.session.dispose();

      expect(fixture.process.killCalls, 1);
      expect(File('${dir.path}/endpoint.json').existsSync(), isFalse);
    });

    test('keeps unreachable saved servers out of the login flow', () async {
      final dir = await Directory.systemTemp.createTemp(
        'devinorium-core-session',
      );
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = probe.port;
      await probe.close();
      final url = 'http://127.0.0.1:$port';
      final store = ServerCredentialStore(filePath: '${dir.path}/servers.json');
      await store.save(
        ServerProfile(
          id: 'saved',
          label: 'saved',
          baseUrl: url,
          token: 'token',
          username: 'user',
          createdAt: DateTime.utc(2026),
        ),
      );
      final session = ClientCoreSession(credentialStore: store);
      addTearDown(session.dispose);

      await session.connectSaved(url);
      final status = session.serverStatus();
      expect(status['connected'], isFalse);
      expect(status['auth_required'], isFalse);
      expect(status['error'], isNotNull);
    });
  });

  group('ServerCredentialStore', () {
    test('uses the native config directory for each desktop platform', () {
      expect(
        ServerCredentialStore.defaultFilePath(const {
          'HOME': '/home/alice',
        }, operatingSystem: 'linux'),
        '/home/alice/.config/devinorium/tui-servers.json',
      );
      expect(
        ServerCredentialStore.defaultFilePath(const {
          'HOME': '/home/alice',
        }, operatingSystem: 'macos'),
        '/home/alice/Library/Application Support/devinorium/tui-servers.json',
      );
      expect(
        ServerCredentialStore.defaultFilePath(const {
          'APPDATA': r'C:\Users\alice\AppData\Roaming',
        }, operatingSystem: 'windows'),
        r'C:\Users\alice\AppData\Roaming\devinorium\tui-servers.json',
      );
    });

    test(
      'stores profiles privately and finds them by normalized URL',
      () async {
        final dir = await Directory.systemTemp.createTemp(
          'devinorium-tui-store',
        );
        addTearDown(() async {
          if (await dir.exists()) await dir.delete(recursive: true);
        });
        final path = '${dir.path}/servers.json';
        final store = ServerCredentialStore(filePath: path);
        final profile = ServerProfile(
          id: 'id',
          label: 'server',
          baseUrl: 'http://example.test/',
          token: 'secret',
          username: 'user',
          createdAt: DateTime.utc(2026),
        );
        await store.save(profile);
        final found = await store.forServer('http://example.test');
        expect(found?.token, 'secret');
        if (!Platform.isWindows) {
          final mode = FileStat.statSync(path).mode;
          expect(mode & 0x1ff, 0x180);
        }
      },
    );
  });
}
