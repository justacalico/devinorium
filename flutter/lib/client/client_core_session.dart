import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../api/api_client.dart';
import '../api/api_service.dart';
import '../api/native_api_client.dart';
import '../models/models.dart';
import '../servers/server_profile.dart';
import '../services/local_server_io.dart';
import '../services/local_server_types.dart';
import 'ipc/json_rpc.dart';
import 'serialization.dart';
import 'server_credential_store.dart';
import 'thread_store_supervisor.dart';

class ClientCoreSession {
  ClientCoreSession({
    ServerCredentialStore? credentialStore,
    LocalServerManager? localServerManager,
    ClientCoreNotification? notify,
    // ignore: prefer_initializing_formals
  }) : _localServerManager = localServerManager,
       credentials = credentialStore ?? ServerCredentialStore(),
       notify = notify ?? ((_, _) {});

  final ServerCredentialStore credentials;
  ClientCoreNotification notify;
  LocalServerManager? _localServerManager;
  ApiService? _api;
  ThreadStoreSupervisor? _threads;
  ServerProfile? _profile;
  User? _user;
  String? _serverVersion;
  String? _pendingServerUrl;
  bool _localConnection = false;
  bool _authRequired = false;
  String? _connectionError;
  StreamSubscription? _runsSubscription;
  Timer? _runsRestartTimer;
  Future<void>? _disposeInFlight;

  Future<Map<String, dynamic>> initialize(Map<String, dynamic> params) async {
    final serverUrl = params['server_url'];
    if (serverUrl is String && serverUrl.trim().isNotEmpty) {
      await connectSaved(serverUrl);
    }
    return {
      'protocol_version': clientCoreProtocolVersion,
      'server': serverStatus(),
    };
  }

  Future<void> connectSaved(String serverUrl) async {
    final normalized = ServerCredentialStore.normalizeServerUrl(serverUrl);
    _pendingServerUrl = normalized;
    final saved = await credentials.forServer(normalized);
    if (saved == null || saved.token.isEmpty) {
      await _clearConnection();
      _authRequired = true;
      _connectionError = null;
      _emitServerState();
      return;
    }
    try {
      await _configure(saved, local: false);
    } catch (error) {
      _pendingServerUrl = normalized;
      _authRequired =
          error is ApiException &&
          (error.statusCode == 401 || error.statusCode == 403);
      _connectionError = '$error';
      await _clearConnection(disposeProfile: false);
      _emitServerState();
    }
  }

  Future<Map<String, dynamic>> startLocal() async {
    final manager =
        _localServerManager ??
        LocalServerManager(
          executablePath: Platform.resolvedExecutable,
          binaryPath: Platform.environment['DEVINORIUM_SERVER_BINARY'],
          serverLogSink: stderr.writeln,
          preserveActiveRunsOnExit: true,
        );
    _localServerManager = manager;
    final endpoint = await manager.ensureRunning();
    if (endpoint == null) {
      throw StateError('bundled local server is unavailable');
    }
    final profile = _localProfile(endpoint);
    await _configure(profile, local: true);
    return serverStatus();
  }

  ServerProfile _localProfile(LocalServerEndpoint endpoint) {
    return ServerProfile(
      id: 'local',
      label: 'Local server',
      baseUrl: endpoint.baseUrl,
      token: endpoint.token,
      username: 'local',
      createdAt: DateTime.now().toUtc(),
      isPrimary: true,
      isLocal: true,
    );
  }

  Future<Map<String, dynamic>> login(Map<String, dynamic> params) async {
    final serverUrl = params['server_url'];
    final username = params['username'];
    final password = params['password'];
    final totp = params['totp'];
    if (serverUrl is! String || serverUrl.trim().isEmpty) {
      throw ArgumentError('server_url is required');
    }
    if (username is! String || username.trim().isEmpty) {
      throw ArgumentError('username is required');
    }
    if (password is! String) throw ArgumentError('password is required');

    final normalized = ServerCredentialStore.normalizeServerUrl(serverUrl);
    final client = NativeApiClient();
    await client.setServerUrl(normalized);
    final api = ApiService(client: client);
    final LoginResponse response;
    try {
      response = await api.login(
        username: username,
        password: password,
        totp: totp is String ? totp : null,
      );
    } catch (_) {
      api.dispose();
      rethrow;
    }
    if (response.totpRequired) {
      api.dispose();
      return {'totp_required': true, 'server': serverStatus()};
    }
    if (!response.ok || response.token.isEmpty) {
      api.dispose();
      throw StateError('login failed');
    }
    final profile = ServerProfile(
      id: ServerProfile.generateId(),
      label: Uri.parse(normalized).host.isEmpty
          ? normalized
          : Uri.parse(normalized).host,
      baseUrl: normalized,
      token: response.token,
      username: response.username,
      createdAt: DateTime.now().toUtc(),
      isPrimary: true,
    );
    await credentials.save(profile);
    api.dispose();
    await _configure(profile, local: false);
    return {'totp_required': false, 'server': serverStatus()};
  }

  Map<String, dynamic> serverStatus() {
    return {
      'connected': _api != null && _user != null,
      'auth_required': _authRequired,
      'error': _connectionError,
      'server_url': _profile?.baseUrl ?? _pendingServerUrl,
      'username': _user?.username,
      'user': _user == null
          ? null
          : {
              'id': _user!.id,
              'username': _user!.username,
              'role': _user!.role,
              'totp_enabled': _user!.totpEnabled,
              'is_owner': _user!.isOwner,
              'provider_id': _user!.providerId,
              'default_thread_env_mode': _user!.defaultThreadEnvMode,
              'isolated_workspaces_enabled': _user!.isolatedWorkspacesEnabled,
              'default_thread_isolation': _user!.defaultThreadIsolation,
            },
      'server_version': _serverVersion,
      'local': _localConnection,
      'profile_label': _profile?.label,
    };
  }

  Future<void> _configure(ServerProfile profile, {required bool local}) async {
    await _clearConnection();
    final client = NativeApiClient.fromProfile(profile);
    final api = ApiService(client: client);
    final User user;
    final String? version;
    try {
      user = await api.me();
      version = await api.serverVersion();
    } catch (_) {
      api.dispose();
      rethrow;
    }
    _api = api;
    _profile = profile;
    _user = user;
    _serverVersion = version;
    _localConnection = local;
    _pendingServerUrl = local ? null : profile.baseUrl;
    _authRequired = false;
    _connectionError = null;
    _threads = ThreadStoreSupervisor(api: api, notify: notify);
    _subscribeRuns();
    _emitServerState();
  }

  Future<void> _clearConnection({bool disposeProfile = true}) async {
    _runsRestartTimer?.cancel();
    _runsRestartTimer = null;
    await _runsSubscription?.cancel();
    _runsSubscription = null;
    final threads = _threads;
    _threads = null;
    if (threads != null) await threads.dispose();
    final api = _api;
    _api = null;
    api?.dispose();
    _user = null;
    _serverVersion = null;
    _localConnection = false;
    if (disposeProfile) _profile = null;
  }

  void _subscribeRuns() {
    final api = _api;
    if (api == null) return;
    late final StreamSubscription subscription;
    subscription = api.watchRunEvents().listen(
      (event) {
        Object? payload;
        try {
          payload = jsonDecode(event.data);
        } catch (_) {
          payload = event.data;
        }
        notify('runs/state', {
          'kind': event.event,
          'payload': payload,
          'seq': event.id,
        });
        _syncOpenRunStores(event.event, payload);
      },
      onError: (Object error) => _runEventsClosed(api, subscription, error),
      onDone: () => _runEventsClosed(api, subscription, null),
    );
    _runsSubscription = subscription;
  }

  void _syncOpenRunStores(String kind, Object? payload) {
    final threads = _threads;
    if (threads == null || payload is! Map) return;
    if (kind == 'run_status') {
      final threadId = payload['thread_id'];
      if (payload['status'] == 'running' && threadId is String) {
        unawaited(threads.syncRunningThread(threadId));
      }
      return;
    }
    if (kind != 'runs') return;
    final runningIds = payload['running_ids'];
    if (runningIds is! List) return;
    for (final threadId in runningIds.whereType<String>()) {
      unawaited(threads.syncRunningThread(threadId));
    }
  }

  void _runEventsClosed(
    ApiService api,
    StreamSubscription subscription,
    Object? error,
  ) {
    if (!identical(_runsSubscription, subscription) || !identical(_api, api)) {
      return;
    }
    _runsSubscription = null;
    if (error is ApiException &&
        (error.statusCode == 404 ||
            error.statusCode == 405 ||
            error.statusCode == 501)) {
      return;
    }
    _runsRestartTimer?.cancel();
    _runsRestartTimer = Timer(const Duration(seconds: 2), () {
      if (identical(_api, api) && _runsSubscription == null) _subscribeRuns();
    });
  }

  ThreadStoreSupervisor _requireThreads() {
    final threads = _threads;
    if (threads == null) throw StateError('server is not connected');
    return threads;
  }

  ApiService _requireApi() {
    final api = _api;
    if (api == null) throw StateError('server is not connected');
    return api;
  }

  Future<List<ServerProfile>> _profilesForPicker() async {
    final profiles = await credentials.load();
    final endpoint = _localServerManager?.endpoint;
    if (endpoint != null &&
        !profiles.any(
          (profile) =>
              ServerCredentialStore.normalizeServerUrl(profile.baseUrl) ==
              ServerCredentialStore.normalizeServerUrl(endpoint.baseUrl),
        )) {
      return [_localProfile(endpoint), ...profiles];
    }
    return profiles;
  }

  Future<List<Map<String, dynamic>>> listServerProfiles() async {
    final profiles = await _profilesForPicker();
    final currentUrl = _profile?.baseUrl ?? _pendingServerUrl ?? '';
    return [
      for (var i = 0; i < profiles.length; i++)
        {
          'index': i + 1,
          'id': profiles[i].id,
          'label': profiles[i].label,
          'base_url': profiles[i].baseUrl,
          'username': profiles[i].username,
          'is_local': profiles[i].isLocal,
          'current':
              ServerCredentialStore.normalizeServerUrl(profiles[i].baseUrl) ==
              ServerCredentialStore.normalizeServerUrl(currentUrl),
        },
    ];
  }

  Future<Map<String, dynamic>> switchServer(String target) async {
    final wanted = target.trim();
    if (wanted.isEmpty) throw ArgumentError('server target is required');
    if (wanted.toLowerCase() == 'local') return startLocal();
    final profiles = await _profilesForPicker();
    ServerProfile? profile;
    final index = int.tryParse(wanted);
    if (index != null && index >= 1 && index <= profiles.length) {
      profile = profiles[index - 1];
    } else {
      final normalized = ServerCredentialStore.normalizeServerUrl(wanted);
      for (final candidate in profiles) {
        if (candidate.id == wanted ||
            candidate.label.toLowerCase() == wanted.toLowerCase() ||
            ServerCredentialStore.normalizeServerUrl(candidate.baseUrl) ==
                normalized) {
          profile = candidate;
          break;
        }
      }
    }
    if (profile == null) {
      final looksLikeUrl = wanted.contains('://');
      if (!looksLikeUrl) throw StateError('server not found: $target');
    }
    if (profile?.isLocal == true) {
      await startLocal();
    } else {
      await connectSaved(profile?.baseUrl ?? wanted);
    }
    return serverStatus();
  }

  Future<List<Map<String, dynamic>>> listProjects() async {
    final projects = await _requireApi().listProjects(limit: 200);
    return [for (final project in projects) projectToJson(project)];
  }

  Future<void> deleteProject(int projectId) =>
      _requireApi().deleteProject(projectId);

  Future<Map<String, dynamic>> cloneProject(String url) async {
    final path = await _requireApi().cloneRepo(url);
    final project = await addProjectForPath(path);
    return {'path': path, 'project': project};
  }

  Future<Map<String, dynamic>> createProjectForPath(String inputPath) async {
    final api = _requireApi();
    final target = p.normalize(Directory(inputPath).absolute.path);
    final projects = await api.listProjects(limit: 500);
    Project? best;
    for (final project in projects) {
      final projectPath = p.normalize(project.path);
      final matches =
          p.equals(projectPath, target) ||
          (projectPath != p.separator && p.isWithin(projectPath, target));
      if (!matches) continue;
      if (best == null || projectPath.length > p.normalize(best.path).length) {
        best = project;
      }
    }
    if (best != null) return projectToJson(best);
    return _createProjectAt(target);
  }

  Future<Map<String, dynamic>> addProjectForPath(String inputPath) async {
    final target = p.normalize(Directory(inputPath).absolute.path);
    final projects = await _requireApi().listProjects(limit: 500);
    for (final project in projects) {
      if (p.equals(p.normalize(project.path), target)) {
        return projectToJson(project);
      }
    }
    return _createProjectAt(target);
  }

  Future<Map<String, dynamic>> _createProjectAt(String target) async {
    final name = p.basename(target).isEmpty ? 'project' : p.basename(target);
    final created = await _requireApi().createProject(name: name, path: target);
    return projectToJson(created);
  }

  Future<List<Map<String, dynamic>>> listThreads(int projectId) async {
    final threads = await _requireApi().listThreadsForProject(
      projectId,
      limit: 200,
    );
    return [for (final thread in threads) threadToJson(thread)];
  }

  Future<Map<String, dynamic>> createThread(Map<String, dynamic> params) async {
    final projectId = (params['project_id'] as num?)?.toInt();
    if (projectId == null) throw ArgumentError('project_id is required');
    final thread = await _requireApi().createThread(
      projectId: projectId,
      title: params['title'] as String?,
      provider: params['provider'] as String?,
      model: params['model'] as String?,
      permissionMode: params['permission_mode'] as String?,
      reasoningEffort: params['reasoning_effort'] as String?,
      envMode: params['env_mode'] as String?,
      isolation: params['isolation'] as String?,
    );
    return threadToJson(thread);
  }

  Future<Map<String, dynamic>> openThread(String threadId) {
    return _requireThreads().openSnapshot(threadId);
  }

  Future<void> closeThread(String threadId) =>
      _requireThreads().close(threadId);
  Future<void> renameThread(String threadId, String title) async {
    await _requireApi().renameThread(threadId, title);
    final store = _requireThreads()[threadId];
    if (store != null) {
      await store.reloadDetail();
      _requireThreads().publish(store, force: true);
    }
  }

  Future<Map<String, dynamic>> sendThread(Map<String, dynamic> params) {
    final files = params['files'] is List
        ? (params['files'] as List).whereType<String>().toList()
        : const <String>[];
    return _requireThreads().send(
      threadId: params['thread_id'] as String? ?? '',
      prompt: params['prompt'] as String? ?? '',
      mode: params['mode'] as String?,
      files: files,
      provider: params['provider'] as String?,
      model: params['model'] as String?,
      permissionMode: params['permission_mode'] as String?,
      reasoningEffort: params['reasoning_effort'] as String?,
    );
  }

  Future<void> stopThread(String threadId) => _requireThreads().stop(threadId);

  Future<void> respondPermission(String threadId, String? optionId) =>
      _requireThreads().respondPermission(threadId, optionId);

  Future<void> respondAsk(String threadId, Map<String, dynamic>? answers) =>
      _requireThreads().respondAsk(threadId, answers);

  Future<Map<String, dynamic>> loadMoreMessages(String threadId) =>
      _requireThreads().loadMoreMessages(threadId);

  Future<Map<String, dynamic>> updateThreadSettings(
    Map<String, dynamic> params,
  ) {
    return _requireThreads().updateSettings(
      params['thread_id'] as String? ?? '',
      provider: params['provider'] as String?,
      model: params['model'] as String?,
      permissionMode: params['permission_mode'] as String?,
      reasoningEffort: params['reasoning_effort'] as String?,
      isolation: params['isolation'] as String?,
    );
  }

  Future<Map<String, dynamic>> getMessages(Map<String, dynamic> params) async {
    final threadId = params['thread_id'] as String?;
    if (threadId == null || threadId.isEmpty) {
      throw ArgumentError('thread_id is required');
    }
    final page = await _requireApi().getThreadMessages(
      threadId,
      beforeCursor: params['before_cursor'] as String?,
      beforeId: (params['before_id'] as num?)?.toInt(),
      afterId: (params['after_id'] as num?)?.toInt(),
      turnLimit: (params['turn_limit'] as num?)?.toInt(),
      limit: (params['limit'] as num?)?.toInt() ?? 50,
    );
    return messagePageToJson(page);
  }

  Future<List<Map<String, dynamic>>> listProviders() async {
    final providers = await _requireApi().listProviders();
    return [for (final provider in providers) providerToJson(provider)];
  }

  Future<List<Map<String, dynamic>>> listModels(String? provider) async {
    final models = await _requireApi().listModels(provider: provider);
    return [for (final model in models) modelToJson(model)];
  }

  Future<void> dispose() {
    return _disposeInFlight ??= _disposeOnce();
  }

  Future<void> _disposeOnce() async {
    final manager = _localServerManager;
    await _clearConnection();
    if (manager != null && !manager.preserveActiveRunsOnExit) {
      await manager.stop();
    }
  }

  void _emitServerState() {
    notify('server/state', serverStatus());
  }
}
