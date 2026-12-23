class TuiLaunchOptions {
  TuiLaunchOptions({this.serverUrl, this.projectTarget, this.threadId});

  final String? serverUrl;
  final String? projectTarget;
  final String? threadId;
}

class TuiArgsParseResult {
  TuiArgsParseResult.options(this.options) : showHelp = false, error = null;

  TuiArgsParseResult.help() : options = null, showHelp = true, error = null;

  TuiArgsParseResult.failure(this.error) : options = null, showHelp = false;

  final TuiLaunchOptions? options;
  final bool showHelp;
  final String? error;
}

TuiArgsParseResult parseTuiArgs(List<String> args) {
  final options = TuiLaunchOptions();
  String? serverUrl;
  String? projectTarget;
  String? threadId;

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if ((arg == '--server' || arg == '--project' || arg == '--thread') &&
        (i + 1 >= args.length || args[i + 1].startsWith('--'))) {
      return TuiArgsParseResult.failure('$arg requires a value');
    }
    String? value(String name) {
      if (arg == name && i + 1 < args.length) return args[++i];
      if (arg.startsWith('$name=')) return arg.substring(name.length + 1);
      return null;
    }

    final server = value('--server');
    final project = value('--project');
    final thread = value('--thread');
    if (server != null) {
      serverUrl = server;
    } else if (project != null) {
      projectTarget = project;
    } else if (thread != null) {
      threadId = thread;
    } else if (arg == '--help' || arg == '-h') {
      return TuiArgsParseResult.help();
    } else {
      return TuiArgsParseResult.failure('unknown argument: $arg');
    }
  }
  if (serverUrl != null || projectTarget != null || threadId != null) {
    return TuiArgsParseResult.options(
      TuiLaunchOptions(
        serverUrl: serverUrl,
        projectTarget: projectTarget,
        threadId: threadId,
      ),
    );
  }
  return TuiArgsParseResult.options(options);
}
