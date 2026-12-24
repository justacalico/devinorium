part of 'tui_session_controller.dart';

extension TuiSessionWorkspace on TuiSessionController {
  void notice(String text) {
    notices.add(text);
    if (notices.length > 30) notices.removeAt(0);
    onChanged();
  }

  Future<List<Map<String, dynamic>>> listProjects() async {
    final result = await backend.call('projects/list');
    return asMapList(result['projects']);
  }

  Future<void> openProject(Map<String, dynamic> nextProject) async {
    busy = true;
    error = '';
    onChanged();
    try {
      _replace(project, nextProject);
      threadState.clear();
      streaming.clear();
      messages.clear();
      threads.clear();
      await refreshThreads();
      if (threads.isEmpty) {
        await createThread();
      } else {
        await openThread(asString(threads.first['id']));
      }
    } catch (e) {
      error = '$e';
    } finally {
      busy = false;
      onChanged();
    }
  }

  Future<void> openProjectTarget(String target) async {
    final projects = await listProjects();
    final match = findTuiItem(
      projects,
      target,
      id: (project) => '${asInt(project['id'])}',
      label: (project) => asString(project['name']),
      detail: (project) => asString(project['path']),
    );
    if (match == null) throw StateError('project not found: $target');
    await openProject(match);
  }

  Future<void> addProject(String path) async {
    final result = await backend.call('projects/add', {
      'path': expandTuiHomePath(path),
    });
    await openProject(asMap(result['project']));
  }

  Future<void> cloneProject(String url) async {
    final result = await backend.call('projects/clone', {'url': url});
    await openProject(asMap(result['project']));
  }

  Future<int> deleteProjectTarget(String target) async {
    final projects = await listProjects();
    final match = findTuiItem(
      projects,
      target,
      id: (project) => '${asInt(project['id'])}',
      label: (project) => asString(project['name']),
      detail: (project) => asString(project['path']),
    );
    if (match == null) throw StateError('project not found: $target');
    final id = asInt(match['id']);
    await backend.call('projects/delete', {'project_id': id});
    if (id == asInt(project['id'])) await leaveProject();
    return id;
  }

  Future<void> leaveProject() async {
    final threadId = activeThreadId;
    if (threadId != null) {
      try {
        await backend.call('threads/close', {'thread_id': threadId});
      } catch (_) {}
    }
    activeThreadId = null;
    project.clear();
    threadState.clear();
    streaming.clear();
    messagePaging.clear();
    threads.clear();
    messages.clear();
    runningThreadIds.clear();
    onChanged();
  }

  Future<void> renameThread(String threadId, String title) async {
    await backend.call('threads/rename', {
      'thread_id': threadId,
      'title': title,
    });
    await refreshThreads();
    if (threadId == activeThreadId) await openThread(threadId);
  }

  Future<void> closeThread(String threadId) async {
    await backend.call('threads/close', {'thread_id': threadId});
    if (threadId != activeThreadId) return;
    activeThreadId = null;
    messages.clear();
    threadState.clear();
    streaming.clear();
    messagePaging.clear();
    onChanged();
  }

  Future<List<Map<String, dynamic>>> listServers() async {
    final result = await backend.call('server/list');
    return asMapList(result['servers']);
  }

  Future<void> switchServer(String target) async {
    final result = await backend.call('server/switch', {'target': target});
    _launchTargetsAvailable = false;
    _replace(server, result);
    activeThreadId = null;
    project.clear();
    threadState.clear();
    streaming.clear();
    messagePaging.clear();
    threads.clear();
    messages.clear();
    runningThreadIds.clear();
    providers.clear();
    models.clear();
    allModels.clear();
    settingsLoaded = false;
    booted = false;
    authRequired = result['auth_required'] == true;
    error = asString(result['error']);
    onChanged();
    if (authRequired) return;
    if (result['connected'] != true) {
      booted = true;
      onChanged();
      throw StateError(error.isEmpty ? 'server is not connected' : error);
    }
    try {
      await _openWorkspace(useLaunchTargets: false);
    } catch (_) {
      booted = true;
      rethrow;
    }
    booted = true;
    onChanged();
  }

  Future<void> loadAllModels() async {
    if (providers.isEmpty) await loadSettings();
    allModels.clear();
    for (final provider in providers) {
      final providerId = asString(provider['id']);
      if (providerId.isEmpty || provider['available'] == false) continue;
      try {
        final result = await backend.call('models/list', {
          'provider': providerId,
        });
        for (final model in asMapList(result['models'])) {
          allModels.add({...model, 'provider_id': providerId});
        }
      } catch (_) {}
    }
    onChanged();
  }

  Future<void> selectProvider(String target) async {
    if (activeThreadId == null) throw StateError('No thread is open');
    if (providers.isEmpty) await loadSettings();
    final provider = findTuiItem(
      providers,
      target,
      id: (item) => asString(item['id']),
      label: (item) => asString(item['display_name'], asString(item['name'])),
    );
    if (provider == null) throw StateError('provider not found: $target');
    if (provider['available'] == false) {
      throw StateError('provider is unavailable: $target');
    }
    final providerId = asString(provider['id']);
    await reloadModels(providerId);
    final firstModel = models.isEmpty ? null : asString(models.first['id']);
    if (!await updateSettings(provider: providerId, model: firstModel)) {
      throw StateError(error);
    }
    if (asString(threadState['provider']) != providerId) {
      throw StateError(error.isEmpty ? 'provider was not selected' : error);
    }
  }

  Future<void> selectModel(String target) async {
    if (activeThreadId == null) throw StateError('No thread is open');
    if (providers.isEmpty) await loadSettings();
    if (allModels.isEmpty) await loadAllModels();
    final model = findTuiItem(
      allModels,
      target,
      id: (item) => asString(item['id']),
      label: (item) => asString(item['label']),
    );
    if (model == null) throw StateError('model not found: $target');
    if (!await updateSettings(
      provider: asString(model['provider_id']),
      model: asString(model['id']),
    )) {
      throw StateError(error);
    }
    if (asString(threadState['model']) != asString(model['id'])) {
      throw StateError(error.isEmpty ? 'model was not selected' : error);
    }
  }
}

String expandTuiHomePath(String path) {
  final home =
      Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '';
  if (home.isEmpty) return path;
  if (path == '~') return home;
  if (path.startsWith('~/') || path.startsWith('~\\')) {
    return '$home/${path.substring(2)}';
  }
  return path;
}

T? findTuiItem<T>(
  List<T> items,
  String target, {
  required String Function(T item) id,
  required String Function(T item) label,
  String Function(T item)? detail,
}) {
  final wanted = target.trim();
  if (wanted.isEmpty) return null;
  final index = int.tryParse(wanted);
  if (index != null && index >= 1 && index <= items.length) {
    return items[index - 1];
  }
  final lower = wanted.toLowerCase();
  for (final item in items) {
    if (id(item).toLowerCase() == lower ||
        label(item).toLowerCase() == lower ||
        (detail?.call(item).toLowerCase() ?? '') == lower) {
      return item;
    }
  }
  for (final item in items) {
    if (id(item).toLowerCase().contains(lower) ||
        label(item).toLowerCase().contains(lower) ||
        (detail?.call(item).toLowerCase().contains(lower) ?? false)) {
      return item;
    }
  }
  return null;
}
