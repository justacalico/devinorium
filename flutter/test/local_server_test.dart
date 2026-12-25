import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:devinorium_frontend/services/local_server_io.dart';
import 'package:devinorium_frontend/services/local_server_types.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeProcess implements Process {
  final Completer<int> exitCompleter = Completer<int>();
  final StreamController<List<int>> _stdin = StreamController<List<int>>();
  int killCalls = 0;

  @override
  Future<int> get exitCode => exitCompleter.future;

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    killCalls++;
    return true;
  }

  @override
  int get pid => 4242;

  @override
  Stream<List<int>> get stderr => const Stream<List<int>>.empty();

  @override
  IOSink get stdin => IOSink(_stdin);

  @override
  Stream<List<int>> get stdout => const Stream<List<int>>.empty();
}

void main() {
  group('LocalServerManager', () {
    test('disabled manager is unsupported and never runs', () async {
      final manager = LocalServerManager.disabled();
      expect(manager.isSupported, isFalse);
      expect(await manager.ensureRunning(), isNull);
      manager.dispose();
    });

    test('binaryCandidates prefers the override then the bundled paths', () {
      final manager = LocalServerManager(
        supported: true,
        executablePath: '/app/runner/devinorium-app',
        environment: const {},
        binaryPath: '/x/devinorium',
      );
      final candidates = manager.binaryCandidates();
      expect(candidates[0], '/x/devinorium');
      expect(candidates[1], '/app/runner/server/devinorium');
      expect(candidates[2], '/app/runner/devinorium');
      manager.dispose();
    });

    test('binaryFileName adds .exe only on windows', () {
      expect(LocalServerManager.binaryFileName('linux'), 'devinorium');
      expect(LocalServerManager.binaryFileName('macos'), 'devinorium');
      expect(LocalServerManager.binaryFileName('windows'), 'devinorium.exe');
    });

    test('dataDirPath resolves a per-user directory on every platform', () {
      expect(
        LocalServerManager.dataDirPath('windows', {
          'LOCALAPPDATA': r'C:\Users\me\AppData\Local',
        }),
        r'C:\Users\me\AppData\Local\devinorium',
      );
      expect(
        LocalServerManager.dataDirPath('macos', {'HOME': '/Users/me'}),
        '/Users/me/Library/Application Support/devinorium',
      );
      expect(
        LocalServerManager.dataDirPath('linux', {
          'XDG_DATA_HOME': '/data',
          'HOME': '/home/me',
        }),
        '/data/devinorium',
      );
      expect(
        LocalServerManager.dataDirPath('linux', {'HOME': '/home/me'}),
        '/home/me/.local/share/devinorium',
      );
      // No usable env at all falls back to a temp directory.
      expect(
        LocalServerManager.dataDirPath('linux', const {}),
        contains('devinorium'),
      );
    });

    test('generateToken returns 64 random hex characters', () {
      final a = LocalServerManager.generateToken();
      final b = LocalServerManager.generateToken();
      expect(a, hasLength(64));
      expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(a), isTrue);
      expect(a, isNot(b));
    });

    test('ensureRunning returns null when no binary exists', () async {
      final dir = Directory.systemTemp.createTempSync('local_server_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final manager = LocalServerManager(
        supported: true,
        executablePath: '${dir.path}/app/devinorium-app',
        environment: const {},
        dataDir: dir.path,
      );
      addTearDown(() async {
        await manager.stop();
        manager.dispose();
      });
      expect(await manager.ensureRunning(), isNull);
    });

    Future<LocalServerManager> fakeManager({
      required Directory dir,
      ServerProcessStarter? spawnProcess,
      Future<bool> Function(Uri)? healthCheck,
      Future<bool> Function(LocalServerEndpoint)? verifyEndpoint,
      void Function(int)? onExit,
      void Function(String line)? serverLogSink,
      List<Map<String, String>>? capturedEnv,
      List<List<String>>? capturedArgs,
      bool preserveActiveRunsOnExit = false,
    }) async {
      final binary = File('${dir.path}/devinorium')..createSync();
      return LocalServerManager(
        supported: true,
        executablePath: '${dir.path}/app/runner',
        environment: const {},
        binaryPath: binary.path,
        dataDir: dir.path,
        spawnProcess:
            spawnProcess ??
            (exe, args, {required environment, required workingDirectory}) {
              capturedEnv?.add(environment);
              capturedArgs?.add(args);
              return Process.start('sleep', ['30']);
            },
        healthCheck: healthCheck ?? (_) async => true,
        verifyEndpoint: verifyEndpoint ?? (_) async => true,
        serverLogSink: serverLogSink,
        onExit: onExit,
        preserveActiveRunsOnExit: preserveActiveRunsOnExit,
      );
    }

    test('ensureRunning spawns the server and returns its endpoint', () async {
      final dir = Directory.systemTemp.createTempSync('local_server_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final capturedEnv = <Map<String, String>>[];
      final capturedArgs = <List<String>>[];
      final manager = await fakeManager(
        dir: dir,
        capturedEnv: capturedEnv,
        capturedArgs: capturedArgs,
      );
      addTearDown(() async {
        await manager.stop();
        manager.dispose();
      });

      final endpoint = await manager.ensureRunning();
      expect(endpoint, isNotNull);
      expect(endpoint!.baseUrl, matches(r'^http://127\.0\.0\.1:\d+$'));
      expect(endpoint.token, hasLength(64));

      expect(capturedArgs.single, ['--data-dir', dir.path]);

      final env = capturedEnv.single;
      expect(env['DEVINORIUM_LOCAL_TOKEN'], endpoint.token);
      expect(env['DEVINORIUM_HOST'], '127.0.0.1');
      expect(env['DEVINORIUM_PORT'], endpoint.baseUrl.split(':').last);
      expect(env['DEVINORIUM_DB_URL'], startsWith('sqlite:'));
      expect(env['DEVINORIUM_DB_URL'], contains(dir.path));
      expect(env['DEVINORIUM_SESSION_KEY'], hasLength(64));

      // A second call returns the same endpoint without respawning.
      expect(await manager.ensureRunning(), same(endpoint));
      expect(capturedEnv, hasLength(1));
    });

    test('worker-owned servers opt into waiting for active runs', () async {
      final dir = Directory.systemTemp.createTempSync('local_server_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final capturedEnv = <Map<String, String>>[];
      final manager = await fakeManager(
        dir: dir,
        capturedEnv: capturedEnv,
        preserveActiveRunsOnExit: true,
      );
      addTearDown(() async {
        await manager.stop();
        manager.dispose();
      });

      expect(await manager.ensureRunning(), isNotNull);
      expect(capturedEnv.single['DEVINORIUM_STDIN_EOF_WAIT_FOR_RUNS'], '1');
    });

    test('forwards bundled server output to the configured sink', () async {
      final dir = Directory.systemTemp.createTempSync('local_server_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final logs = <String>[];
      final manager = await fakeManager(
        dir: dir,
        serverLogSink: logs.add,
        spawnProcess:
            (exe, args, {required environment, required workingDirectory}) =>
                Process.start('sh', ['-c', 'echo server-ready >&2; sleep 30']),
      );
      addTearDown(() async {
        await manager.stop();
        manager.dispose();
      });

      expect(await manager.ensureRunning(), isNotNull);
      for (var i = 0; i < 20 && logs.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(logs, contains('server-ready'));
    });

    test(
      'ensureRunning returns null when the process dies at startup',
      () async {
        final dir = Directory.systemTemp.createTempSync('local_server_test');
        addTearDown(() => dir.deleteSync(recursive: true));
        int? exitCode;
        final manager = await fakeManager(
          dir: dir,
          onExit: (code) => exitCode = code,
          spawnProcess:
              (exe, args, {required environment, required workingDirectory}) =>
                  Process.start('sh', ['-c', 'exit 1']),
          healthCheck: (_) async => false,
        );
        addTearDown(() async {
          await manager.stop();
          manager.dispose();
        });

        expect(await manager.ensureRunning(), isNull);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(exitCode, 1);
        expect(manager.endpoint, isNull);
      },
    );

    test('ensureRunning returns null when spawn fails', () async {
      final dir = Directory.systemTemp.createTempSync('local_server_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final manager = await fakeManager(
        dir: dir,
        spawnProcess:
            (exe, args, {required environment, required workingDirectory}) =>
                throw ProcessException(exe, args, 'no such file'),
      );
      addTearDown(() async {
        await manager.stop();
        manager.dispose();
      });
      expect(await manager.ensureRunning(), isNull);
    });

    test('unexpected exit clears the endpoint and fires onExit', () async {
      final dir = Directory.systemTemp.createTempSync('local_server_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final spawned = <Process>[];
      int? exitCode;
      final manager = await fakeManager(
        dir: dir,
        onExit: (code) => exitCode = code,
        // The old endpoint file is stale once the process is gone.
        verifyEndpoint: (_) async => false,
        spawnProcess:
            (
              exe,
              args, {
              required environment,
              required workingDirectory,
            }) async {
              final proc = await Process.start('sleep', ['30']);
              spawned.add(proc);
              return proc;
            },
      );
      addTearDown(() async {
        await manager.stop();
        manager.dispose();
      });

      expect(await manager.ensureRunning(), isNotNull);
      spawned.single.kill();
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(manager.endpoint, isNull);
      expect(exitCode, isNotNull);

      // The next ensureRunning spawns a fresh process.
      expect(await manager.ensureRunning(), isNotNull);
      expect(spawned, hasLength(2));
    });

    test('stop kills the process without firing onExit', () async {
      final dir = Directory.systemTemp.createTempSync('local_server_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final spawned = <Process>[];
      var exitFired = false;
      final manager = await fakeManager(
        dir: dir,
        onExit: (_) => exitFired = true,
        spawnProcess:
            (
              exe,
              args, {
              required environment,
              required workingDirectory,
            }) async {
              final proc = await Process.start('sleep', ['30']);
              spawned.add(proc);
              return proc;
            },
      );
      addTearDown(() async {
        await manager.stop();
        manager.dispose();
      });

      await manager.ensureRunning();
      await manager.stop();

      await spawned.single.exitCode.timeout(const Duration(seconds: 5));
      expect(exitFired, isFalse);
      expect(manager.endpoint, isNull);
    });

    test('adopts a published endpoint instead of spawning again', () async {
      final dir = Directory.systemTemp.createTempSync('local_server_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      // Simulate another app instance's endpoint file.
      File('${dir.path}/endpoint.json').writeAsStringSync(
        '{"base_url": "http://127.0.0.1:45000", "token": "adopted-tok"}',
      );
      var spawns = 0;
      final manager = await fakeManager(
        dir: dir,
        spawnProcess:
            (exe, args, {required environment, required workingDirectory}) {
              spawns++;
              return Process.start('sleep', ['30']);
            },
      );
      addTearDown(() async {
        await manager.stop();
        manager.dispose();
      });

      final endpoint = await manager.ensureRunning();
      expect(endpoint!.baseUrl, 'http://127.0.0.1:45000');
      expect(endpoint.token, 'adopted-tok');
      expect(spawns, 0);
    });

    test(
      'spawns fresh when the published endpoint no longer verifies',
      () async {
        final dir = Directory.systemTemp.createTempSync('local_server_test');
        addTearDown(() => dir.deleteSync(recursive: true));
        File('${dir.path}/endpoint.json').writeAsStringSync(
          '{"base_url": "http://127.0.0.1:1", "token": "stale"}',
        );
        var spawns = 0;
        final manager = await fakeManager(
          dir: dir,
          verifyEndpoint: (_) async => false,
          spawnProcess:
              (exe, args, {required environment, required workingDirectory}) {
                spawns++;
                return Process.start('sleep', ['30']);
              },
        );
        addTearDown(() async {
          await manager.stop();
          manager.dispose();
        });

        final endpoint = await manager.ensureRunning();
        expect(endpoint, isNotNull);
        expect(endpoint!.token, isNot('stale'));
        expect(spawns, 1);
        final endpointFile = File('${dir.path}/endpoint.json');
        for (var i = 0; i < 40; i++) {
          if (endpointFile.existsSync() &&
              jsonDecode(endpointFile.readAsStringSync())['token'] != 'stale') {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
        expect(
          jsonDecode(endpointFile.readAsStringSync()),
          isNot(containsPair('token', 'stale')),
        );
      },
    );

    test('stops retrying after repeated quick exits', () async {
      final dir = Directory.systemTemp.createTempSync('local_server_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      var spawns = 0;
      final manager = await fakeManager(
        dir: dir,
        spawnProcess:
            (exe, args, {required environment, required workingDirectory}) {
              spawns++;
              return Process.start('sh', ['-c', 'exit 1']);
            },
        healthCheck: (_) async => false,
      );
      addTearDown(() async {
        await manager.stop();
        manager.dispose();
      });

      for (var i = 0; i < 5; i++) {
        expect(await manager.ensureRunning(), isNull);
      }
      expect(spawns, 3);
    });

    test(
      'stop during an in-flight start kills it and keeps the retry budget',
      () async {
        final dir = Directory.systemTemp.createTempSync('local_server_test');
        addTearDown(() => dir.deleteSync(recursive: true));
        var spawns = 0;
        final manager = await fakeManager(
          dir: dir,
          spawnProcess:
              (exe, args, {required environment, required workingDirectory}) {
                spawns++;
                // The first spawn stays alive so stop() can abort it mid-start;
                // later spawns die instantly and consume the quick-exit budget.
                return spawns == 1
                    ? Process.start('sleep', ['30'])
                    : Process.start('sh', ['-c', 'exit 1']);
              },
          healthCheck: (_) async => false,
        );
        addTearDown(() async {
          await manager.stop();
          manager.dispose();
        });

        final first = manager.ensureRunning();
        // Let _start reach the health-wait loop, then abort it.
        await Future<void>.delayed(const Duration(milliseconds: 300));
        await manager.stop();
        expect(await first, isNull);

        // The aborted spawn was not counted as a quick exit: exactly three
        // more starts happen before the cooldown kicks in.
        for (var i = 0; i < 4; i++) {
          expect(await manager.ensureRunning(), isNull);
        }
        expect(spawns, 4);
      },
    );

    test(
      'a second stop while one is in flight cannot reopen spawning',
      () async {
        final dir = Directory.systemTemp.createTempSync('local_server_test');
        addTearDown(() => dir.deleteSync(recursive: true));
        final procs = <_FakeProcess>[];
        final manager = await fakeManager(
          dir: dir,
          spawnProcess:
              (
                exe,
                args, {
                required environment,
                required workingDirectory,
              }) async {
                final proc = _FakeProcess();
                procs.add(proc);
                return proc;
              },
        );
        addTearDown(() async {
          await manager.stop();
          manager.dispose();
        });
        expect(await manager.ensureRunning(), isNotNull);

        final stop1 = manager.stop();
        final stop2 = manager.stop();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        // The first stop still waits for a child that refuses to die; the
        // second stop must share it instead of dropping _stopping early and
        // letting a fresh spawn slip through.
        expect(await manager.ensureRunning(), isNull);
        expect(procs, hasLength(1));

        procs.single.exitCompleter.complete(0);
        await Future.wait([stop1, stop2]);
        expect(procs.single.killCalls, 1);
      },
    );
  });
}
