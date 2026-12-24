import 'dart:async';
import 'dart:io';

import '../../client/ipc/json_rpc.dart';
import '../ipc/json_rpc_client.dart';
import '../tui_backend.dart';
import 'tui_data.dart';

part 'tui_session_notifications.dart';
part 'tui_session_workspace.dart';

class TuiSessionController {
  TuiSessionController({
    required this.backend,
    this.serverUrl,
    this.projectTarget,
    this.initialThreadId,
    required this.onChanged,
    this.onDraftRestored,
  });

  final TuiBackend backend;
  final String? serverUrl;
  final String? projectTarget;
  final String? initialThreadId;
  final void Function() onChanged;
  final void Function(String draft)? onDraftRestored;

  final server = <String, dynamic>{};
  final project = <String, dynamic>{};
  final threadState = <String, dynamic>{};
  final streaming = <String, dynamic>{};
  final messagePaging = <String, dynamic>{};
  final threads = <Map<String, dynamic>>[];
  final messages = <Map<String, dynamic>>[];
  final runningThreadIds = <String>{};
  final providers = <Map<String, dynamic>>[];
  final models = <Map<String, dynamic>>[];
  final allModels = <Map<String, dynamic>>[];
  final notices = <String>[];

  String? activeThreadId;
  String error = '';
  bool booted = false;
  bool busy = false;
  bool authRequired = false;
  bool settingsLoaded = false;
  bool loadingOlderMessages = false;

  StreamSubscription<JsonRpcNotification>? _subscription;
  String? _restoredDraft;
  Future<void>? _boot;
  bool _launchTargetsAvailable = true;

  Future<void> start() {
    _subscription ??= backend.notifications.listen(
      _handleNotification,
      onError: (Object e) {
        final stderrTail = backend.stderrLines.reversed
            .take(4)
            .toList()
            .reversed
            .join('\n');
        error = stderrTail.isEmpty ? '$e' : '$e\n$stderrTail';
        onChanged();
      },
    );
    return _boot ??= _bootstrap();
  }

  Future<void> _bootstrap() async {
    error = '';
    busy = true;
    onChanged();
    try {
      await backend.call('initialize', {
        'protocol_version': clientCoreProtocolVersion,
        if (serverUrl != null && serverUrl!.isNotEmpty) 'server_url': serverUrl,
      });
      if (serverUrl != null && serverUrl!.isNotEmpty) {
        _replace(server, await backend.call('server/status'));
        if (server['auth_required'] == true) {
          error = asString(server['error']);
          authRequired = true;
          busy = false;
          onChanged();
          return;
        }
        if (server['connected'] != true) {
          throw StateError(
            asString(server['error'], 'could not connect to ${serverUrl!}'),
          );
        }
      } else {
        try {
          _replace(server, await backend.call('server/startLocal'));
        } catch (e) {
          error =
              'Could not start the bundled local server. Restart with --server URL to use a remote server. $e';
          busy = false;
          onChanged();
          return;
        }
      }
      try {
        await _openWorkspace();
      } catch (_) {
        booted = true;
        rethrow;
      }
      booted = true;
    } catch (e) {
      error = '$e';
    } finally {
      busy = false;
      onChanged();
    }
  }

  Future<bool> login({
    required String username,
    required String password,
    String? totp,
  }) async {
    final url = asString(server['server_url'], serverUrl ?? '');
    if (url.isEmpty) throw StateError('server URL is not configured');
    busy = true;
    error = '';
    onChanged();
    try {
      final result = await backend.call('server/login', {
        'server_url': url,
        'username': username,
        'password': password,
        if (totp != null && totp.isNotEmpty) 'totp': totp,
      });
      if (result['totp_required'] == true) {
        error = 'TOTP code required';
        return false;
      }
      _replace(server, asMap(result['server']));
      authRequired = false;
      try {
        await _openWorkspace(useLaunchTargets: _launchTargetsAvailable);
      } catch (_) {
        booted = true;
        rethrow;
      }
      booted = true;
      return true;
    } catch (e) {
      error = '$e';
      rethrow;
    } finally {
      busy = false;
      onChanged();
    }
  }

  Future<void> _openWorkspace({bool useLaunchTargets = true}) async {
    var openedInitial = false;
    if (useLaunchTargets &&
        _launchTargetsAvailable &&
        initialThreadId != null &&
        initialThreadId!.isNotEmpty &&
        (projectTarget == null || projectTarget!.isEmpty)) {
      if (!await openThread(initialThreadId!)) throw StateError(error);
      openedInitial = true;
      final thread = asMap(threadState['thread']);
      final projectId = asInt(thread['project_id']);
      if (projectId > 0) {
        final result = await backend.call('projects/list');
        final projects = asMapList(result['projects']);
        final match = projects.where((p) => asInt(p['id']) == projectId);
        if (match.isNotEmpty) _replace(project, match.first);
      }
    }

    if (project.isEmpty) {
      if (!useLaunchTargets) {
        notice(
          'No project is open. Use /project list, then /project open <project>.',
        );
        return;
      }
      final numericId = int.tryParse(projectTarget ?? '');
      if (numericId != null) {
        final result = await backend.call('projects/list');
        final projects = asMapList(result['projects']);
        final match = projects.where((p) => asInt(p['id']) == numericId);
        if (match.isEmpty) throw StateError('project $numericId was not found');
        _replace(project, match.first);
      } else {
        final path = projectTarget == null || projectTarget!.isEmpty
            ? Directory.current.path
            : projectTarget!;
        final result = await backend.call('projects/createForPath', {
          'path': path,
        });
        _replace(project, asMap(result['project']));
      }
    }

    await refreshThreads();
    if (!openedInitial &&
        useLaunchTargets &&
        _launchTargetsAvailable &&
        initialThreadId != null &&
        initialThreadId!.isNotEmpty) {
      if (!await openThread(initialThreadId!)) throw StateError(error);
      return;
    }
    if (activeThreadId == null) {
      if (threads.isNotEmpty) {
        await openThread(asString(threads.first['id']));
      } else {
        await createThread();
      }
    }
  }

  Future<void> refreshThreads() async {
    final projectId = asInt(project['id']);
    if (projectId == 0) return;
    final result = await backend.call('threads/list', {
      'project_id': projectId,
    });
    threads
      ..clear()
      ..addAll(asMapList(result['threads']));
    onChanged();
  }

  Future<bool> createThread({String? title}) async {
    final projectId = asInt(project['id']);
    if (projectId == 0) {
      error = 'No project is open';
      onChanged();
      return false;
    }
    busy = true;
    onChanged();
    try {
      final result = await backend.call('threads/create', {
        'project_id': projectId,
        if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
      });
      final thread = asMap(result['thread']);
      threads.insert(0, thread);
      await openThread(asString(thread['id']));
      return true;
    } catch (e) {
      error = '$e';
      return false;
    } finally {
      busy = false;
      onChanged();
    }
  }

  Future<bool> openThread(String threadId) async {
    if (threadId.isEmpty) return false;
    final previousThreadId = activeThreadId;
    busy = true;
    error = '';
    onChanged();
    try {
      final result = await backend.call('threads/open', {
        'thread_id': threadId,
      });
      _applyThreadSnapshot(result);
      if (previousThreadId != null && previousThreadId != activeThreadId) {
        try {
          await backend.call('threads/close', {'thread_id': previousThreadId});
        } catch (_) {}
      }
      return true;
    } catch (e) {
      error = '$e';
      return false;
    } finally {
      busy = false;
      onChanged();
    }
  }

  Future<bool> send(String prompt, {List<String> files = const []}) async {
    final threadId = activeThreadId;
    if (threadId == null || prompt.trim().isEmpty) return false;
    error = '';
    _restoredDraft = null;
    try {
      final result = await backend.call('threads/send', {
        'thread_id': threadId,
        'prompt': prompt,
        'mode': asString(threadState['composer_mode'], 'code'),
        if (files.isNotEmpty) 'files': files,
      });
      _applyThreadSnapshot(result);
      return true;
    } catch (e) {
      error = '$e';
      onChanged();
      return false;
    }
  }

  Future<void> stop() async {
    final threadId = activeThreadId;
    if (threadId == null) return;
    try {
      await backend.call('threads/stop', {'thread_id': threadId});
    } catch (e) {
      error = '$e';
      onChanged();
    }
  }

  Future<void> respondPermission(String? optionId) async {
    final threadId = activeThreadId;
    if (threadId == null) return;
    try {
      await backend.call('threads/respondPermission', {
        'thread_id': threadId,
        'option_id': optionId,
      });
    } catch (e) {
      error = '$e';
      onChanged();
    }
  }

  Future<void> respondAsk(Map<String, dynamic>? answers) async {
    final threadId = activeThreadId;
    if (threadId == null) return;
    try {
      await backend.call('threads/respondAsk', {
        'thread_id': threadId,
        'answers': answers,
      });
    } catch (e) {
      error = '$e';
      onChanged();
    }
  }

  Future<void> loadOlderMessages() async {
    final threadId = activeThreadId;
    if (threadId == null ||
        loadingOlderMessages ||
        messagePaging['has_more'] != true) {
      return;
    }
    loadingOlderMessages = true;
    onChanged();
    try {
      final result = await backend.call('threads/loadMoreMessages', {
        'thread_id': threadId,
      });
      _applyThreadSnapshot(result);
    } catch (e) {
      error = '$e';
    } finally {
      loadingOlderMessages = false;
      onChanged();
    }
  }

  Future<void> loadSettings() async {
    final result = await backend.call('providers/list');
    providers
      ..clear()
      ..addAll(asMapList(result['providers']));
    await reloadModels(asString(threadState['provider']));
    settingsLoaded = true;
    onChanged();
  }

  Future<void> reloadModels(String provider) async {
    try {
      final result = await backend.call('models/list', {
        if (provider.isNotEmpty) 'provider': provider,
      });
      models
        ..clear()
        ..addAll(asMapList(result['models']));
    } catch (e) {
      error = '$e';
    }
    onChanged();
  }

  Future<bool> updateSettings({
    String? provider,
    String? model,
    String? permissionMode,
    String? reasoningEffort,
  }) async {
    final threadId = activeThreadId;
    if (threadId == null) {
      error = 'No thread is open';
      onChanged();
      return false;
    }
    try {
      final result = await backend.call('threads/updateSettings', {
        'thread_id': threadId,
        'provider': ?provider,
        'model': ?model,
        'permission_mode': ?permissionMode,
        'reasoning_effort': ?reasoningEffort,
      });
      _applyThreadSnapshot(result);
      return true;
    } catch (e) {
      error = '$e';
      onChanged();
      return false;
    }
  }

  void _applyThreadSnapshot(Map<String, dynamic> snapshot) {
    activeThreadId = asString(snapshot['thread_id'], activeThreadId ?? '');
    _replace(messagePaging, {
      'total_messages': snapshot['total_messages'],
      'before_cursor': snapshot['before_cursor'],
      'has_more': snapshot['has_more'] == true,
    });
    _replace(threadState, asMap(snapshot['state']));
    _replace(streaming, asMap(snapshot['streaming']));
    messages
      ..clear()
      ..addAll(asMapList(snapshot['messages']));
    final thread = asMap(threadState['thread']);
    if (thread.isNotEmpty) _upsertThread(thread);
    _publishRestoredDraft();
    onChanged();
  }

  void _publishRestoredDraft() {
    final draft = asString(threadState['draft']);
    if (draft.isEmpty) {
      _restoredDraft = null;
      return;
    }
    if (draft == _restoredDraft) return;
    _restoredDraft = draft;
    onDraftRestored?.call(draft);
  }

  void _upsertThread(Map<String, dynamic> thread) {
    final id = asString(thread['id']);
    if (id.isEmpty) return;
    final index = threads.indexWhere((entry) => asString(entry['id']) == id);
    if (index >= 0) {
      threads[index] = thread;
    } else {
      threads.insert(0, thread);
    }
  }

  void _replace(Map<String, dynamic> target, Map<String, dynamic> source) {
    target
      ..clear()
      ..addAll(source);
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
  }
}
