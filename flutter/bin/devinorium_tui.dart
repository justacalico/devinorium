import 'dart:io';

import 'package:devinorium_frontend/client/client_core_worker.dart';
import 'package:devinorium_frontend/tui/app/devinorium_tui_app.dart';
import 'package:devinorium_frontend/tui/tui_args.dart';
import 'package:devinorium_frontend/tui/tui_backend.dart';
import 'package:nocterm/nocterm.dart';

Future<void> main(List<String> args) async {
  if (args.contains('--client-core')) {
    await runClientCoreWorker();
    return;
  }

  final parsed = parseTuiArgs(args);
  if (parsed.showHelp) {
    stdout.writeln(
      'Usage: devinorium-tui [--server URL] [--project PATH|ID] [--thread ID]',
    );
    return;
  }
  if (parsed.error != null) {
    stderr.writeln(parsed.error!);
    exitCode = 64;
    return;
  }
  final options = parsed.options!;

  final backend = await ProcessTuiBackend.start();
  await runApp(
    DevinoriumTuiApp(
      backend: backend,
      serverUrl: options.serverUrl,
      projectTarget: options.projectTarget,
      initialThreadId: options.threadId,
    ),
  );
}
