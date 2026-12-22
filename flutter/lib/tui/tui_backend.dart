import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'ipc/json_rpc_client.dart';

({String executable, List<String> arguments}) clientCoreCommand({
  required String resolvedExecutable,
  required Uri script,
}) {
  final scriptPath = script.scheme == 'file' ? script.toFilePath() : '';
  if (scriptPath.endsWith('.dart')) {
    return (
      executable: resolvedExecutable,
      arguments: [scriptPath, '--client-core'],
    );
  }
  return (executable: resolvedExecutable, arguments: const ['--client-core']);
}

abstract class TuiBackend {
  Stream<JsonRpcNotification> get notifications;
  List<String> get stderrLines;

  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, dynamic> params = const {},
  ]);

  Future<void> dispose();
}

class ProcessTuiBackend implements TuiBackend {
  ProcessTuiBackend._(this._process, this._rpc) {
    _stderrSubscription = _process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          _stderr.add(line);
          if (_stderr.length > 80) _stderr.removeAt(0);
        });
  }

  final Process _process;
  final JsonRpcClient _rpc;
  late final StreamSubscription<String> _stderrSubscription;
  final _stderr = <String>[];

  static Future<ProcessTuiBackend> start() async {
    final command = clientCoreCommand(
      resolvedExecutable: Platform.resolvedExecutable,
      script: Platform.script,
    );
    final process = await Process.start(command.executable, command.arguments);
    final lines = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter());
    final rpc = JsonRpcClient(lines: lines, writeLine: process.stdin.writeln);
    return ProcessTuiBackend._(process, rpc);
  }

  @override
  Stream<JsonRpcNotification> get notifications => _rpc.notifications;

  @override
  List<String> get stderrLines => List.unmodifiable(_stderr);

  @override
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, dynamic> params = const {},
  ]) => _rpc.call(method, params);

  @override
  Future<void> dispose() async {
    try {
      await _rpc.call('shutdown').timeout(const Duration(seconds: 2));
    } catch (_) {}
    try {
      await _process.stdin.close();
    } catch (_) {}
    try {
      await _process.exitCode.timeout(const Duration(seconds: 2));
    } catch (_) {
      _process.kill();
    }
    await _stderrSubscription.cancel();
    await _rpc.close();
  }
}
