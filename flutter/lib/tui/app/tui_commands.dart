import 'tui_command_format.dart';
import 'tui_data.dart';
import 'tui_session_controller.dart';

class TuiSlashCommand {
  const TuiSlashCommand({
    required this.name,
    required this.action,
    required this.args,
  });

  final String name;
  final String action;
  final List<String> args;

  String get rest => args.join(' ');
}

TuiSlashCommand? parseTuiSlashCommand(String input) {
  final value = input.trim();
  if (!value.startsWith('/') || value.length == 1) return null;
  final tokens = tokenizeTuiCommandArgs(value.substring(1));
  if (tokens.isEmpty) return null;
  return TuiSlashCommand(
    name: tokens.first.toLowerCase(),
    action: tokens.length > 1 ? tokens[1].toLowerCase() : '',
    args: tokens.length > 2 ? tokens.sublist(2) : const [],
  );
}

List<String> tokenizeTuiCommandArgs(String input) {
  final tokens = <String>[];
  final current = StringBuffer();
  String? quote;
  var escaped = false;
  for (var index = 0; index < input.length; index++) {
    final char = input[index];
    if (escaped) {
      current.write(char);
      escaped = false;
      continue;
    }
    if (char == '\\') {
      final next = index + 1 < input.length ? input[index + 1] : '';
      if (next == '\\' || next == '"' || next == "'" || next.trim().isEmpty) {
        escaped = true;
        continue;
      }
      current.write(char);
      continue;
    }
    if (quote != null) {
      if (char == quote) {
        quote = null;
      } else {
        current.write(char);
      }
      continue;
    }
    if (char == '"' || char == "'") {
      quote = char;
      continue;
    }
    if (char.trim().isEmpty) {
      if (current.isNotEmpty) {
        tokens.add(current.toString());
        current.clear();
      }
      continue;
    }
    current.write(char);
  }
  if (escaped) current.write('\\');
  if (current.isNotEmpty) tokens.add(current.toString());
  return tokens;
}

String tuiCommandErrorMessage(Object error) {
  if (error is StateError) return error.message;
  if (error is ArgumentError) {
    final message = error.message;
    if (message is String && message.isNotEmpty) return message;
  }
  final text = '$error';
  return text.startsWith('Bad state: ') ? text.substring(11) : text;
}

class TuiCommandRunner {
  TuiCommandRunner({
    required this.session,
    required this.openHelp,
    required this.openModelPicker,
  });

  final TuiSessionController session;
  final void Function() openHelp;
  final void Function() openModelPicker;

  Future<void> execute(String input) async {
    final command = parseTuiSlashCommand(input);
    if (command == null) return;
    try {
      await _execute(command);
    } catch (e) {
      session.notice(tuiCommandErrorMessage(e));
    }
  }

  Future<void> _execute(TuiSlashCommand command) async {
    switch (command.name) {
      case 'help':
        openHelp();
      case 'new':
        if (await session.createThread()) {
          session.notice('Started a new thread');
        } else {
          session.notice(session.error);
        }
      case 'project':
        await _project(command);
      case 'thread':
        await _thread(command);
      case 'server':
        await _server(command);
      case 'provider':
        await _provider(command);
      case 'model':
        await _model(command);
      default:
        session.notice('Unknown command /${command.name}. Use /help.');
    }
  }

  Future<void> _project(TuiSlashCommand command) async {
    final action = command.action == 'ls' ? 'list' : command.action;
    switch (action) {
      case 'list':
        final projects = await session.listProjects();
        session.notice(formatTuiProjectList(projects, session.project));
      case 'open':
        if (command.rest.isEmpty) {
          session.notice('Usage: /project open <number, id, name, or path>');
          return;
        }
        await session.openProjectTarget(command.rest);
        session.notice('Opened project ${asString(session.project['name'])}');
      case 'add':
        if (command.rest.isEmpty) {
          session.notice('Usage: /project add <path>');
          return;
        }
        await session.addProject(command.rest);
        session.notice('Added project ${asString(session.project['name'])}');
      case 'clone':
        if (command.rest.isEmpty) {
          session.notice('Usage: /project clone <git-url>');
          return;
        }
        session.notice('Cloning ${command.rest}…');
        await session.cloneProject(command.rest);
        session.notice('Cloned project ${asString(session.project['name'])}');
      case 'remove':
        if (command.rest.isEmpty) {
          session.notice('Usage: /project remove <number, id, name, or path>');
          return;
        }
        final id = await session.deleteProjectTarget(command.rest);
        session.notice('Removed project $id');
      case 'leave':
        await session.leaveProject();
        session.notice('Left the project. Use /project open to open another.');
      default:
        session.notice(
          'Usage: /project list, open, add, clone, remove, or leave',
        );
    }
  }

  Future<void> _thread(TuiSlashCommand command) async {
    final action = command.action == 'ls' ? 'list' : command.action;
    switch (action) {
      case 'new':
        final created = await session.createThread(
          title: command.rest.isEmpty ? null : command.rest,
        );
        session.notice(created ? 'Started a new thread' : session.error);
      case 'list':
        await session.refreshThreads();
        session.notice(
          formatTuiThreadList(session.threads, session.activeThreadId),
        );
      case 'open':
        if (command.rest.isEmpty) {
          session.notice('Usage: /thread open <number, id, or title>');
          return;
        }
        await session.refreshThreads();
        final thread = findTuiItem(
          session.threads,
          command.rest,
          id: (item) => asString(item['id']),
          label: (item) => asString(item['title']),
        );
        if (thread == null) {
          session.notice('Thread not found: ${command.rest}');
          return;
        }
        await session.openThread(asString(thread['id']));
        session.notice(
          'Opened thread ${asString(thread['title'], 'Untitled')}',
        );
      case 'rename':
        if (command.rest.isEmpty) {
          session.notice('Usage: /thread rename <title>');
          return;
        }
        final id = session.activeThreadId;
        if (id == null) {
          session.notice('No thread is open');
          return;
        }
        await session.renameThread(id, command.rest);
        session.notice('Renamed thread');
      case 'close':
        if (command.rest.isEmpty && session.activeThreadId == null) {
          session.notice('No thread is open');
          return;
        }
        final target = command.rest.isEmpty
            ? session.activeThreadId ?? ''
            : command.rest;
        await session.refreshThreads();
        final thread = findTuiItem(
          session.threads,
          target,
          id: (item) => asString(item['id']),
          label: (item) => asString(item['title']),
        );
        if (thread == null) {
          session.notice('Thread not found');
          return;
        }
        await session.closeThread(asString(thread['id']));
        session.notice(
          'Closed thread ${asString(thread['title'], 'Untitled')}',
        );
      case 'details':
        session.notice(formatTuiThreadDetails(session));
      default:
        session.notice(
          'Usage: /thread new, open, list, rename, close, or details',
        );
    }
  }

  Future<void> _server(TuiSlashCommand command) async {
    final action = command.action == 'ls' ? 'list' : command.action;
    switch (action) {
      case 'list':
        final servers = await session.listServers();
        session.notice(formatTuiServerList(servers));
      case 'switch':
        if (command.rest.isEmpty) {
          session.notice(
            'Usage: /server switch <number, id, label, URL, or local>',
          );
          return;
        }
        await session.switchServer(command.rest);
        if (session.authRequired) {
          session.notice('Server requires login');
        } else {
          session.notice(
            'Switched to ${asString(session.server['profile_label'], asString(session.server['server_url']))}',
          );
        }
      default:
        session.notice('Usage: /server list or /server switch <server>');
    }
  }

  Future<void> _provider(TuiSlashCommand command) async {
    if (session.providers.isEmpty) await session.loadSettings();
    final action = command.action == 'ls' ? 'list' : command.action;
    switch (action) {
      case 'list':
        session.notice(formatTuiProviderList(session));
      case 'select':
        if (command.rest.isEmpty) {
          session.notice('Usage: /provider select <number, id, or name>');
          return;
        }
        await session.selectProvider(command.rest);
        session.notice(
          'Selected provider ${asString(session.threadState['provider'])}',
        );
      case '':
        openModelPicker();
      default:
        session.notice('Usage: /provider list or /provider select <provider>');
    }
  }

  Future<void> _model(TuiSlashCommand command) async {
    if (session.providers.isEmpty) await session.loadSettings();
    if (session.allModels.isEmpty) await session.loadAllModels();
    final action = command.action == 'ls' ? 'list' : command.action;
    switch (action) {
      case 'list':
        session.notice(formatTuiModelList(session));
      case 'select':
        if (command.rest.isEmpty) {
          session.notice('Usage: /model select <number, id, or label>');
          return;
        }
        await session.selectModel(command.rest);
        session.notice(
          'Selected model ${asString(session.threadState['model'])}',
        );
      case '':
        openModelPicker();
      default:
        session.notice('Usage: /model list or /model select <model>');
    }
  }
}
