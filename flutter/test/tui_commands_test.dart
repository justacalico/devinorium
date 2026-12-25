import 'dart:io';
import 'dart:typed_data';

import 'package:devinorium_frontend/client/serialization.dart';
import 'package:devinorium_frontend/models/attachment.dart';
import 'package:devinorium_frontend/models/git.dart';
import 'package:devinorium_frontend/models/thread.dart';
import 'package:devinorium_frontend/tui/app/model_picker_data.dart';
import 'package:devinorium_frontend/tui/app/tui_clipboard.dart';
import 'package:devinorium_frontend/tui/app/tui_commands.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('slash command parsing', () {
    test('parses actions and quoted arguments', () {
      final command = parseTuiSlashCommand('/project open "/tmp/my project"');
      expect(command, isNotNull);
      expect(command!.name, 'project');
      expect(command.action, 'open');
      expect(command.args, ['/tmp/my project']);
    });

    test('parses ls aliases and plain input is not a command', () {
      final command = parseTuiSlashCommand('/thread ls');
      expect(command!.action, 'ls');
      expect(parseTuiSlashCommand('fix the bug'), isNull);
    });

    test('keeps escaped spaces inside arguments', () {
      final command = parseTuiSlashCommand(r'/project open /tmp/my\ project');
      expect(command, isNotNull);
      expect(command!.args, ['/tmp/my project']);
    });

    test('keeps windows path separators inside arguments', () {
      final command = parseTuiSlashCommand(r'/project add C:\Users\alice\demo');
      expect(command, isNotNull);
      expect(command!.args, [r'C:\Users\alice\demo']);
    });
  });

  group('command errors', () {
    test('shows state error messages without the type prefix', () {
      expect(
        tuiCommandErrorMessage(StateError('server not found')),
        'server not found',
      );
    });
  });

  group('paste path extraction', () {
    test('reads uri-list paths and quoted plain paths', () {
      expect(
        extractTuiFilePaths('file:///tmp/screen%20shot.png\n/tmp/other.jpg\n'),
        ['/tmp/screen shot.png', '/tmp/other.jpg'],
      );
      expect(extractTuiFilePaths('"/tmp/a b.png"'), ['/tmp/a b.png']);
    });

    test('keeps paths with literal percent characters', () {
      expect(extractTuiFilePaths('/tmp/100%real.png'), ['/tmp/100%real.png']);
      expect(extractTuiFilePaths('/tmp/100%20real.png'), [
        '/tmp/100%20real.png',
      ]);
      expect(extractTuiFilePaths('file:///tmp/100%2520real.png'), [
        '/tmp/100%20real.png',
      ]);
    });

    test('unescapes spaces in shell pasted paths', () {
      expect(extractTuiFilePaths(r'/tmp/my\ image.png'), ['/tmp/my image.png']);
    });
  });

  group('model picker data', () {
    test('filters models in the active provider', () {
      final choices = tuiModelChoices(
        providers: [
          {'id': 'devin-cli', 'display_name': 'Devin'},
          {'id': 'codex', 'display_name': 'Codex'},
        ],
        models: [
          {'id': 'devin', 'label': 'Devin', 'provider_id': 'devin-cli'},
          {'id': 'swe-2-1', 'label': 'SWE-2.1', 'provider_id': 'devin-cli'},
          {'id': 'gpt-5', 'label': 'GPT-5', 'provider_id': 'codex'},
        ],
        providerId: 'devin-cli',
        query: 'swe',
      );
      expect(choices, hasLength(1));
      expect(choices.single.modelId, 'swe-2-1');
      expect(choices.single.providerLabel, 'Devin');
    });

    test('searches models across providers', () {
      final choices = tuiModelChoices(
        providers: [
          {'id': 'devin-cli', 'display_name': 'Devin'},
          {'id': 'codex', 'display_name': 'Codex'},
        ],
        models: [
          {'id': 'devin', 'label': 'Devin', 'provider_id': 'devin-cli'},
          {'id': 'gpt-5', 'label': 'GPT-5', 'provider_id': 'codex'},
        ],
        providerId: 'devin-cli',
        query: 'gpt',
      );
      expect(choices, hasLength(1));
      expect(choices.single.providerId, 'codex');
      expect(choices.single.providerLabel, 'Codex');
    });
  });

  group('clipboard readers', () {
    test('reads linux clipboard images with their mime type', () async {
      final calls = <String>[];
      final clipboard = TuiClipboard(
        operatingSystem: 'linux',
        runner: (executable, arguments) async {
          calls.add('$executable ${arguments.join(' ')}');
          if (executable == 'wl-paste' && arguments.first == '--list-types') {
            return ProcessResult(1, 0, 'image/png\n', '');
          }
          if (executable == 'wl-paste' && arguments.first == '--type') {
            return ProcessResult(1, 0, const [1, 2, 3], '');
          }
          return ProcessResult(1, 1, '', 'missing');
        },
      );

      final paste = await clipboard.read();

      expect(paste.imageBytes, Uint8List.fromList(const [1, 2, 3]));
      expect(paste.imageMimeType, 'image/png');
      expect(calls.where((call) => call.startsWith('xclip')), isEmpty);
    });

    test('falls back to xclip uri lists', () async {
      final clipboard = TuiClipboard(
        operatingSystem: 'linux',
        runner: (executable, arguments) async {
          if (executable == 'wl-paste') return ProcessResult(1, 1, '', '');
          if (arguments.contains('TARGETS')) {
            return ProcessResult(1, 0, 'text/uri-list\n', '');
          }
          if (arguments.contains('text/uri-list')) {
            return ProcessResult(1, 0, 'file:///tmp/screen%2520shot.png\n', '');
          }
          return ProcessResult(1, 1, '', '');
        },
      );

      final paste = await clipboard.read();

      expect(paste.files, ['/tmp/screen%20shot.png']);
    });

    test('reads macos clipboard images through pngpaste', () async {
      final clipboard = TuiClipboard(
        operatingSystem: 'macos',
        runner: (executable, arguments) async {
          if (executable == 'pngpaste') {
            await File(arguments.single).writeAsBytes(const [4, 5, 6]);
            return ProcessResult(1, 0, '', '');
          }
          return ProcessResult(1, 1, '', '');
        },
      );

      final paste = await clipboard.read();

      expect(paste.imageBytes, Uint8List.fromList(const [4, 5, 6]));
      expect(paste.imageMimeType, 'image/png');
    });

    test('reads windows clipboard images through powershell', () async {
      final clipboard = TuiClipboard(
        operatingSystem: 'windows',
        runner: (executable, arguments) async {
          if (arguments.contains('Get-Clipboard')) {
            return ProcessResult(1, 0, '', '');
          }
          return ProcessResult(1, 0, 'AQID', '');
        },
      );

      final paste = await clipboard.read();

      expect(paste.imageBytes, Uint8List.fromList(const [1, 2, 3]));
      expect(paste.imageMimeType, 'image/png');
    });

    test(
      'writes pasted images with an extension matching the mime type',
      () async {
        final path = await writeTuiPastedImage(
          Uint8List.fromList(const [1, 2, 3]),
          mimeType: 'image/jpeg',
        );
        addTearDown(() async {
          final file = File(path);
          if (await file.exists()) await file.delete();
        });
        expect(path, endsWith('.jpg'));
        expect(await File(path).readAsBytes(), [1, 2, 3]);
      },
    );
  });

  group('thread serialization', () {
    test('includes the linked merge request url', () {
      final json = threadToJson(
        Thread(
          id: 't1',
          title: 'thread',
          projectId: 1,
          model: 'devin',
          permissionMode: 'normal',
          createdAt: '',
          updatedAt: '',
          linkedMr: const LinkedMergeRequestRef(
            hostname: 'gitlab.com',
            projectPath: 'group/demo',
            iid: 7,
            webUrl: 'https://gitlab.com/group/demo/-/merge_requests/7',
          ),
        ),
      );
      expect(
        (json['linked_mr'] as Map<String, dynamic>)['web_url'],
        'https://gitlab.com/group/demo/-/merge_requests/7',
      );
    });

    test('serializes git reference attachments', () {
      final json = attachmentToJson(
        Attachment(
          filename: 'Something broke',
          size: 0,
          mime: 'application/x-devinorium-git-ref',
          isGitRef: true,
          gitRefKind: 'issue',
          gitRefProvider: 'gitlab',
          gitRefIid: 5,
          gitRefUrl: 'https://gitlab.example.com/group/project/-/issues/5',
        ),
      );

      expect(json['kind'], 'git');
      expect(json['git_kind'], 'issue');
      expect(json['provider'], 'gitlab');
      expect(json['iid'], 5);
      expect(
        json['web_url'],
        'https://gitlab.example.com/group/project/-/issues/5',
      );
    });
  });
}
