import 'package:devinorium_frontend/tui/tui_args.dart';
import 'package:devinorium_frontend/tui/tui_backend.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseTuiArgs', () {
    test('parses separated and equals forms', () {
      final separated = parseTuiArgs([
        '--server',
        'http://example.test',
        '--project',
        '42',
        '--thread',
        'thread-1',
      ]);
      expect(separated.error, isNull);
      expect(separated.options?.serverUrl, 'http://example.test');
      expect(separated.options?.projectTarget, '42');
      expect(separated.options?.threadId, 'thread-1');

      final equals = parseTuiArgs([
        '--server=http://example.test',
        '--project=/tmp/demo',
        '--thread=thread-2',
      ]);
      expect(equals.options?.serverUrl, 'http://example.test');
      expect(equals.options?.projectTarget, '/tmp/demo');
      expect(equals.options?.threadId, 'thread-2');
    });

    test('recognizes help and rejects unknown arguments', () {
      expect(parseTuiArgs(['--help']).showHelp, isTrue);
      expect(parseTuiArgs(['-h']).showHelp, isTrue);
      expect(parseTuiArgs(['--bogus']).error, 'unknown argument: --bogus');
      expect(parseTuiArgs(['--server']).error, '--server requires a value');
      expect(
        parseTuiArgs(['--server', '--project', '/tmp/demo']).error,
        '--server requires a value',
      );
    });
  });
  test(
    'client core command reruns the source entrypoint during development',
    () {
      final command = clientCoreCommand(
        resolvedExecutable: '/usr/bin/dart',
        script: Uri.file('/repo/flutter/bin/devinorium_tui.dart'),
      );
      expect(command.executable, '/usr/bin/dart');
      expect(command.arguments, [
        '/repo/flutter/bin/devinorium_tui.dart',
        '--client-core',
      ]);
    },
  );

  test('client core command reuses the compiled executable', () {
    final command = clientCoreCommand(
      resolvedExecutable: '/opt/devinorium/devinorium-tui',
      script: Uri.file('/opt/devinorium/devinorium-tui'),
    );
    expect(command.executable, '/opt/devinorium/devinorium-tui');
    expect(command.arguments, ['--client-core']);
  });
}
