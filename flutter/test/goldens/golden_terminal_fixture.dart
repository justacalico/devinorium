part of 'golden_fixture.dart';

Future<TerminalSession> goldenTerminalSession({
  required ApiService api,
  required String? threadId,
  required bool local,
  String? workingDir,
}) async {
  final session = TerminalSession(id: 'build-shell', isLocal: local);
  session.terminal.write(
    'owner@builder:/repo/devinorium\r\n'
    '\$ cargo test\r\n'
    '   Compiling devinorium v0.122.0\r\n'
    '    Finished test profile in 18.42s\r\n'
    '     Running unittests src/main.rs\r\n'
    'test result: ok. 412 passed; 0 failed\r\n'
    'owner@builder:/repo/devinorium\r\n',
  );
  return session;
}
