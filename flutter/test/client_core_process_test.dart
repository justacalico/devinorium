import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:async/async.dart';
import 'package:devinorium_frontend/client/ipc/json_rpc.dart';
import 'package:flutter_test/flutter_test.dart';

class _FixtureServer {
  _FixtureServer(this.server);

  final HttpServer server;
  final threads = <Map<String, dynamic>>[];
  final runEventsController = StreamController<String>.broadcast();
  var projectCreated = false;
  var runStatus = 'idle';
  var threadEventSubscriptions = 0;

  String get baseUrl => 'http://127.0.0.1:${server.port}';

  static Future<_FixtureServer> start() async {
    final fixture = _FixtureServer(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    unawaited(fixture._serve());
    return fixture;
  }

  Future<void> _serve() async {
    await for (final request in server) {
      unawaited(_handle(request));
    }
  }

  Map<String, dynamic> get user => {
    'id': 1,
    'username': 'fixture',
    'role': 'owner',
    'totp_enabled': false,
    'is_owner': true,
    'provider_id': 'devin-cli',
    'provider_command': 'devin',
  };

  Map<String, dynamic> get project => {
    'id': 1,
    'name': 'fixture-project',
    'path': '/tmp/fixture-project',
    'position': 0,
    'pinned': false,
    'is_repo': false,
    'branch': '',
    'project_type': 'generic',
    'created_at': '',
    'updated_at': '',
  };

  Map<String, dynamic> _thread(String id, Object? title) => {
    'id': id,
    'title': title ?? 'fixture',
    'project_id': 1,
    'provider_id': 'devin-cli',
    'model': 'devin',
    'permission_mode': 'normal',
    'reasoning_effort': '',
    'env_mode': 'local',
    'pinned': false,
    'created_at': '',
    'updated_at': '',
    'unread': false,
  };

  Future<void> _handle(HttpRequest request) async {
    final path = request.uri.path;
    if (path != '/api/auth/login' &&
        request.headers.value('authorization') != 'Bearer fixture-token') {
      await _json(request, 401, {'error': 'unauthorized'});
      return;
    }

    if (request.method == 'POST' && path == '/api/auth/login') {
      await _json(request, 200, {
        'ok': true,
        'totp_required': false,
        'username': 'fixture',
        'token': 'fixture-token',
      });
      return;
    }
    if (request.method == 'GET' && path == '/api/auth/me') {
      await _json(request, 200, user);
      return;
    }
    if (request.method == 'GET' && path == '/api/server/version') {
      await _json(request, 200, {'version': 'fixture'});
      return;
    }
    if (request.method == 'GET' && path == '/api/projects') {
      await _json(request, 200, projectCreated ? [project] : <dynamic>[]);
      return;
    }
    if (request.method == 'POST' && path == '/api/projects') {
      projectCreated = true;
      await _json(request, 200, project);
      return;
    }
    if (request.method == 'GET' && path == '/api/projects/1/threads') {
      await _json(request, 200, threads);
      return;
    }
    if (request.method == 'POST' && path == '/api/threads') {
      final body = jsonDecode(await utf8.decoder.bind(request).join());
      final thread = _thread(
        't${threads.length + 1}',
        body['title'] ?? 'fixture',
      );
      threads.add(thread);
      await _json(request, 200, thread);
      return;
    }

    if (request.method == 'GET' && path == '/api/threads/runs/events') {
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      request.response.bufferOutput = false;
      request.response.write('event: runs\ndata: {"runs":[]}\n\n');
      await request.response.flush();
      final forward = runEventsController.stream.listen((event) {
        request.response.write(event);
        unawaited(request.response.flush());
      });
      try {
        await request.response.done;
      } finally {
        await forward.cancel();
      }
      return;
    }

    final threadMatch = RegExp(
      r'^/api/threads/([^/]+)(?:/([^/]+))?$',
    ).firstMatch(path);
    if (threadMatch != null) {
      final id = threadMatch.group(1)!;
      final action = threadMatch.group(2);
      Map<String, dynamic>? thread;
      for (final item in threads) {
        if (item['id'] == id) thread = item;
      }
      if (thread == null) {
        await _json(request, 404, {'error': 'not found'});
        return;
      }
      if (request.method == 'GET' && action == null) {
        await _json(request, 200, {
          'thread': thread,
          'messages': <dynamic>[],
          'total_messages': 0,
          'before_cursor': null,
          'has_more': false,
        });
        return;
      }
      if (request.method == 'GET' && action == 'events') {
        threadEventSubscriptions++;
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        request.response.bufferOutput = false;
        request.response.write(
          'event: state\ndata: {"status":"running","parts":[]}\n\n',
        );
        await request.response.flush();
        await request.response.done;
        return;
      }
      if (request.method == 'GET' && action == 'run') {
        await _json(request, 200, {
          'run_id': null,
          'thread_id': id,
          'status': runStatus,
          'started_at': null,
          'updated_at': null,
          'error': null,
          'thinking_active': false,
          'parts': <dynamic>[],
          'permission_request': null,
          'ask_request': null,
          'plan': null,
          'rate_limit': null,
          'last_seq': 0,
        });
        return;
      }
      if (request.method == 'GET' && action == 'messages') {
        await _json(request, 200, {
          'messages': <dynamic>[],
          'total': 0,
          'before_cursor': null,
          'has_more': false,
        });
        return;
      }
      if (request.method == 'GET' && action == 'context') {
        await _json(request, 200, {
          'has_session': false,
          'usage': {
            'input_tokens': 0,
            'output_tokens': 0,
            'cache_read_tokens': 0,
            'cache_write_tokens': 0,
            'cost_usd': 0,
          },
        });
        return;
      }
    }

    await _json(request, 404, {'error': 'not found'});
  }

  Future<void> _json(HttpRequest request, int status, Object body) async {
    request.response.statusCode = status;
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode(body));
    await request.response.close();
  }

  void emitRunStatus(String threadId, String status) {
    runEventsController.add(
      'event: run_status\ndata: ${jsonEncode({'thread_id': threadId, 'status': status, 'run_id': 'r1'})}\n\n',
    );
  }

  Future<void> close() async {
    await runEventsController.close();
    await server.close(force: true);
  }
}

class _WorkerProcess {
  _WorkerProcess(this.process, this.lines);

  final Process process;
  final StreamQueue<String> lines;
  var _nextId = 0;

  static Future<_WorkerProcess> start(
    Directory configHome, {
    Map<String, String> extraEnvironment = const {},
  }) async {
    final process = await Process.start(
      'dart',
      ['run', 'bin/devinorium_tui.dart', '--client-core'],
      workingDirectory: Directory.current.path,
      environment: {
        ...Platform.environment,
        'XDG_CONFIG_HOME': configHome.path,
        ...extraEnvironment,
      },
    );
    final lines = StreamQueue(
      process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    return _WorkerProcess(process, lines);
  }

  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, dynamic> params = const {},
  ]) async {
    final id = ++_nextId;
    process.stdin.writeln(
      jsonEncode({
        'jsonrpc': '2.0',
        'id': id,
        'method': method,
        'params': params,
      }),
    );
    await process.stdin.flush();
    while (true) {
      final line = await lines.next.timeout(const Duration(seconds: 45));
      final frame = jsonDecode(line) as Map<String, dynamic>;
      if (frame['id'] != id) continue;
      if (frame['error'] != null) {
        throw StateError(frame['error'].toString());
      }
      return Map<String, dynamic>.from(frame['result'] as Map);
    }
  }

  Future<void> writeRaw(String line) async {
    process.stdin.writeln(line);
    await process.stdin.flush();
  }

  Future<Map<String, dynamic>> nextFrame() async {
    final line = await lines.next.timeout(const Duration(seconds: 45));
    return Map<String, dynamic>.from(jsonDecode(line) as Map);
  }

  Future<void> closeStdin() async {
    await process.stdin.close();
  }
}

void main() {
  test('worker process rejects malformed and oversized frames', () async {
    final configHome = await Directory.systemTemp.createTemp(
      'devinorium-tui-config',
    );
    Process? process;
    try {
      final worker = await _WorkerProcess.start(configHome);
      process = worker.process;
      await worker.writeRaw('not json');
      final malformed = await worker.nextFrame();
      expect(malformed['id'], isNull);
      expect(malformed['error']['code'], parseError);

      final padding = 'x' * (8 * 1024 * 1024);
      await worker.writeRaw(
        '{"jsonrpc":"2.0","id":99,"method":"initialize","params":{"pad":"$padding"}}',
      );
      final oversized = await worker.nextFrame();
      expect(oversized['id'], isNull);
      expect(oversized['error']['code'], invalidRequest);

      await worker.closeStdin();
      expect(
        await worker.process.exitCode.timeout(const Duration(seconds: 45)),
        0,
      );
      process = null;
    } finally {
      process?.kill();
      if (await configHome.exists()) {
        await configHome.delete(recursive: true);
      }
    }
  }, timeout: const Timeout(Duration(seconds: 120)));

  test('worker smoke adopts a real backend and does not orphan it', () async {
    final binary = File('../target/debug/devinorium');
    if (!binary.existsSync()) return;

    final root = await Directory.systemTemp.createTemp('devinorium-tui-smoke');
    final configHome = Directory('${root.path}/config')..createSync();
    final dataHome = Directory('${root.path}/data')..createSync();
    final projectDir = Directory('${root.path}/project')..createSync();
    Process? process;
    final http = HttpClient();
    try {
      final worker = await _WorkerProcess.start(
        configHome,
        extraEnvironment: {
          'XDG_DATA_HOME': dataHome.path,
          'DEVINORIUM_SERVER_BINARY': binary.absolute.path,
        },
      );
      process = worker.process;
      await worker.call('initialize', {
        'protocol_version': clientCoreProtocolVersion,
      });
      final server = await worker.call('server/startLocal');
      expect(server['connected'], isTrue);
      expect(server['local'], isTrue);
      final serverUrl = server['server_url'] as String;

      final project = await worker.call('projects/createForPath', {
        'path': projectDir.path,
      });
      final projectId = project['project']['id'];
      final created = await worker.call('threads/create', {
        'project_id': projectId,
      });
      final threadId = created['thread']['id'] as String;
      final opened = await worker.call('threads/open', {'thread_id': threadId});
      expect(opened['state']['thread']['id'], threadId);

      await worker.closeStdin();
      expect(
        await worker.process.exitCode.timeout(const Duration(seconds: 45)),
        0,
      );
      process = null;

      var backendExited = false;
      final deadline = DateTime.now().add(const Duration(seconds: 25));
      while (DateTime.now().isBefore(deadline)) {
        try {
          final request = await http.getUrl(Uri.parse('$serverUrl/healthz'));
          final response = await request.close().timeout(
            const Duration(seconds: 1),
          );
          await response.drain<void>();
        } catch (_) {
          backendExited = true;
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      expect(backendExited, isTrue);
    } finally {
      http.close(force: true);
      process?.kill();
      if (await root.exists()) await root.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(seconds: 180)));

  test('worker fixture flow opens a thread and exits on stdin EOF', () async {
    final fixture = await _FixtureServer.start();
    final configHome = await Directory.systemTemp.createTemp(
      'devinorium-tui-config',
    );
    Process? process;
    try {
      final worker = await _WorkerProcess.start(configHome);
      process = worker.process;
      final initialized = await worker.call('initialize', {
        'protocol_version': clientCoreProtocolVersion,
      });
      expect(initialized['protocol_version'], clientCoreProtocolVersion);

      final login = await worker.call('server/login', {
        'server_url': fixture.baseUrl,
        'username': 'fixture',
        'password': 'password',
      });
      expect(login['server']['connected'], isTrue);
      expect(login['server']['user']['username'], 'fixture');

      final project = await worker.call('projects/createForPath', {
        'path': '/tmp/fixture-project',
      });
      expect(project['project']['id'], 1);

      final thread = await worker.call('threads/create', {'project_id': 1});
      expect(thread['thread']['id'], 't1');

      final opened = await worker.call('threads/open', {'thread_id': 't1'});
      expect(opened['state']['thread']['id'], 't1');
      expect(opened['messages'], isEmpty);
      expect(fixture.threadEventSubscriptions, 0);

      fixture.runStatus = 'running';
      fixture.emitRunStatus('t1', 'running');
      for (var i = 0; i < 100; i++) {
        if (fixture.threadEventSubscriptions == 1) break;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(fixture.threadEventSubscriptions, 1);

      await worker.closeStdin();
      final exitCode = await worker.process.exitCode.timeout(
        const Duration(seconds: 45),
      );
      expect(exitCode, 0);
      process = null;
    } finally {
      process?.kill();
      await fixture.close();
      if (await configHome.exists()) {
        await configHome.delete(recursive: true);
      }
    }
  }, timeout: const Timeout(Duration(seconds: 120)));
}
