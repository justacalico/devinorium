import 'dart:convert';
import 'dart:typed_data';

import '../client/core_strings.dart';
import '../models/models.dart';
import 'api_client.dart';
import 'client_factory.dart';

/// High-level API methods returning typed models. Wraps [ApiClient].
class ApiService {
  /// Reachability probes like `/healthz` must fail fast: an unreachable
  /// server would otherwise hold the caller for the OS TCP timeout.
  static const _probeTimeout = Duration(seconds: 5);

  /// Bound for small requests that gate UI flows (login, session load).
  static const _defaultRequestTimeout = Duration(seconds: 15);

  /// Bound for file content reads/writes, which can carry larger bodies.
  static const _defaultFileContentTimeout = Duration(seconds: 30);

  final BaseApiClient _client;
  final Duration _requestTimeout;
  final Duration _fileContentTimeout;

  ApiService({
    BaseApiClient? client,
    Duration? requestTimeout,
    Duration? fileContentTimeout,
  }) : _client = client ?? createApiClient(),
       _requestTimeout = requestTimeout ?? _defaultRequestTimeout,
       _fileContentTimeout = fileContentTimeout ?? _defaultFileContentTimeout;

  BaseApiClient get client => _client;

  /// Release the underlying HTTP client. The service must not be used after.
  void dispose() => _client.close();

  // ---- Auth ----

  Future<User> me() async {
    final j = await _client
        .get('/api/auth/me')
        .timeout(_requestTimeout, onTimeout: _timedOut);
    return User.fromJson(j);
  }

  Future<LoginResponse> login({
    required String username,
    required String password,
    String? totp,
  }) async {
    final body = <String, dynamic>{
      'username': username.trim(),
      'password': password,
    };
    if (totp != null && totp.trim().isNotEmpty) {
      body['totp'] = totp.trim();
    }
    final j = await _client
        .post('/api/auth/login', body)
        .timeout(_requestTimeout, onTimeout: _timedOut);
    return LoginResponse.fromJson(j);
  }

  Future<void> logout() async {
    await _client.post('/api/auth/logout', {});
  }

  Future<LinkMetadata> linkMetadata(String url) async {
    final j = await _client
        .get(_buildPath('/api/link-metadata', {'url': url}))
        .timeout(_requestTimeout, onTimeout: _timedOut);
    return LinkMetadata.fromJson(j);
  }

  Future<TotpSetupResponse> totpSetup({String? password, String? code}) async {
    final j = await _client.post('/api/auth/totp/setup', {
      'password': ?password,
      'code': ?code,
    });
    return TotpSetupResponse.fromJson(j);
  }

  Future<void> totpVerify(String code) async {
    await _client.post('/api/auth/totp/verify', {'code': code});
  }

  Future<void> totpDisable({String? password, String? code}) async {
    await _client.post('/api/auth/totp/disable', {
      'password': ?password,
      'code': ?code,
    });
  }

  // ---- Git ----

  Future<GitRepoInfo> gitRepoStatus(
    int projectId, {
    bool force = false,
    String? threadId,
  }) async {
    final params = <String, String>{};
    if (force) params['force'] = 'true';
    if (threadId != null && threadId.isNotEmpty) params['thread_id'] = threadId;
    final uri = _buildPath('/api/projects/$projectId/git', params);
    final j = await _client.get(uri);
    return GitRepoInfo.fromJson(j);
  }

  Future<GitStatus> gitStatus(
    int projectId, {
    bool force = false,
    String? threadId,
  }) async {
    final params = <String, String>{};
    if (force) params['force'] = 'true';
    if (threadId != null && threadId.isNotEmpty) params['thread_id'] = threadId;
    final uri = _buildPath('/api/projects/$projectId/git/status', params);
    final j = await _client.get(uri);
    return GitStatus.fromJson(j);
  }

  /// Staged and unstaged changes for the project, or for the thread's
  /// worktree when [threadId] names a thread running in worktree mode.
  Future<GitChanges> gitChanges(
    int projectId, {
    bool force = false,
    String? threadId,
  }) async {
    final params = <String, String>{};
    if (force) params['force'] = 'true';
    if (threadId != null && threadId.isNotEmpty) params['thread_id'] = threadId;
    final uri = _buildPath('/api/projects/$projectId/git/changes', params);
    final j = await _client.get(uri);
    return GitChanges.fromJson(j);
  }

  /// Inline diff for one change-list entry, used by the git panel's
  /// expanded row. Staged entries diff index vs HEAD; unstaged entries diff
  /// the working tree vs the index. Returns null when there is nothing
  /// renderable (binary, oversized, or unchanged).
  Future<FileDiff?> gitDiff(
    int projectId,
    String path, {
    bool staged = false,
    String? origPath,
    String? threadId,
  }) async {
    final params = <String, String>{'path': path};
    if (staged) params['staged'] = 'true';
    if (origPath != null && origPath.isNotEmpty) {
      params['orig_path'] = origPath;
    }
    if (threadId != null && threadId.isNotEmpty) params['thread_id'] = threadId;
    final uri = _buildPath('/api/projects/$projectId/git/diff', params);
    final j = await _client.get(uri);
    final diff = j['diff'];
    if (diff is! Map<String, dynamic>) return null;
    return FileDiff.fromJson(diff);
  }

  /// Discard the changes for [paths]. When [staged] is true the index and
  /// working tree reset to HEAD; otherwise the working tree is restored
  /// from the index. Untracked files are deleted either way. Irreversible —
  /// the caller confirms with the user first.
  Future<void> gitDiscard(
    int projectId, {
    required List<String> paths,
    bool staged = false,
    String? threadId,
  }) async {
    await _client.post('/api/projects/$projectId/git/discard', {
      'paths': paths,
      'staged': staged,
      if (threadId != null && threadId.isNotEmpty) 'thread_id': threadId,
    });
  }

  /// Commit history for the panel's history section, newest first.
  Future<GitLogPage> gitLog(
    int projectId, {
    int limit = 30,
    int offset = 0,
    String? threadId,
  }) async {
    final params = <String, String>{'limit': limit.toString()};
    if (offset > 0) params['offset'] = offset.toString();
    if (threadId != null && threadId.isNotEmpty) params['thread_id'] = threadId;
    final uri = _buildPath('/api/projects/$projectId/git/log', params);
    final j = await _client.get(uri);
    return GitLogPage.fromJson(j);
  }

  Future<void> gitStage(
    int projectId, {
    List<String> paths = const [],
    bool all = false,
    String? threadId,
  }) async {
    await _client.post('/api/projects/$projectId/git/stage', {
      'paths': paths,
      'all': all,
      if (threadId != null && threadId.isNotEmpty) 'thread_id': threadId,
    });
  }

  Future<void> gitUnstage(
    int projectId, {
    List<String> paths = const [],
    bool all = false,
    String? threadId,
  }) async {
    await _client.post('/api/projects/$projectId/git/unstage', {
      'paths': paths,
      'all': all,
      if (threadId != null && threadId.isNotEmpty) 'thread_id': threadId,
    });
  }

  /// Commit staged changes. With [all], the whole working tree is staged
  /// first so the commit includes unstaged and untracked files.
  Future<GitCommitResult> gitCommit(
    int projectId,
    String message, {
    bool all = false,
    String? threadId,
  }) async {
    final j = await _client.post('/api/projects/$projectId/git/commit', {
      'message': message,
      'all': all,
      if (threadId != null && threadId.isNotEmpty) 'thread_id': threadId,
    });
    return GitCommitResult.fromJson(j);
  }

  Future<List<GitBranch>> gitBranches(
    int projectId, {
    String? query,
    int limit = 100,
    bool force = false,
    String? threadId,
  }) async {
    final params = <String, String>{'limit': limit.toString()};
    if (query != null && query.isNotEmpty) params['query'] = query;
    if (force) params['force'] = 'true';
    if (threadId != null && threadId.isNotEmpty) params['thread_id'] = threadId;
    final uri = _buildPath('/api/projects/$projectId/git/branches', params);
    final j = await _client.get(uri);
    final list = (j['branches'] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>();
    return list.map(GitBranch.fromJson).toList();
  }

  Future<String> gitCreateBranch(
    int projectId,
    String name, {
    String? base,
    bool switchBranch = false,
    String? threadId,
  }) async {
    final j = await _client.post('/api/projects/$projectId/git/branches', {
      'name': name,
      'base': base,
      'switch': switchBranch,
      if (threadId != null && threadId.isNotEmpty) 'thread_id': threadId,
    });
    return j['name'] as String;
  }

  Future<void> gitCheckout(
    int projectId,
    String refName, {
    bool track = false,
    String? threadId,
  }) async {
    await _client.post('/api/projects/$projectId/git/checkout', {
      'ref_name': refName,
      'track': track,
      if (threadId != null && threadId.isNotEmpty) 'thread_id': threadId,
    });
  }

  Future<void> gitPull(int projectId, {String? threadId}) async {
    await _client.post('/api/projects/$projectId/git/pull', {
      if (threadId != null && threadId.isNotEmpty) 'thread_id': threadId,
    });
  }

  Future<void> gitPullBranch(
    int projectId,
    String name, {
    String? threadId,
  }) async {
    await _client.post('/api/projects/$projectId/git/branches/pull', {
      'name': name,
      if (threadId != null && threadId.isNotEmpty) 'thread_id': threadId,
    });
  }

  Future<void> gitPush(int projectId, {String? threadId}) async {
    await _client.post('/api/projects/$projectId/git/push', {
      if (threadId != null && threadId.isNotEmpty) 'thread_id': threadId,
    });
  }

  Future<List<GitWorktree>> gitWorktrees(
    int projectId, {
    bool force = false,
    String? threadId,
  }) async {
    final params = <String, String>{};
    if (force) params['force'] = 'true';
    if (threadId != null && threadId.isNotEmpty) params['thread_id'] = threadId;
    final uri = _buildPath('/api/projects/$projectId/git/worktrees', params);
    final list = await _client.getList(uri);
    return list.map(GitWorktree.fromJson).toList();
  }

  Future<GitWorktree> gitCreateWorktree(
    int projectId,
    String name,
    String base, {
    bool newBranch = false,
    String? threadId,
  }) async {
    final j = await _client.post('/api/projects/$projectId/git/worktrees', {
      'name': name,
      'base': base,
      'new_branch': newBranch,
      if (threadId != null && threadId.isNotEmpty) 'thread_id': threadId,
    });
    return GitWorktree.fromJson(j);
  }

  Future<void> gitDeleteWorktree(
    int projectId,
    String worktreePath, {
    String? threadId,
  }) async {
    await _client.deleteWithBody('/api/projects/$projectId/git/worktrees', {
      'worktree_path': worktreePath,
      if (threadId != null && threadId.isNotEmpty) 'thread_id': threadId,
    });
  }

  /// Find the open merge request linked to [branch] in the project's GitLab
  /// remote. Returns `null` when there is no open MR, the project has no
  /// GitLab remote, or glab is unavailable — those are expected "no linked
  /// MR" states rather than errors worth surfacing to the user.
  Future<MergeRequestLink?> findMergeRequestForBranch(
    int projectId,
    String branch,
  ) async {
    if (branch.isEmpty) return null;
    final uri = _buildPath('/api/projects/$projectId/git/merge-request', {
      'branch': branch,
    });
    try {
      final j = await _client.get(uri);
      // 204 No Content comes back as an empty map.
      if (j.isEmpty) return null;
      return MergeRequestLink.fromJson(j);
    } on ApiException catch (e) {
      // 404 covers "not a GitLab remote" and "glab not installed".
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// Load a merge request by its project and IID.
  Future<MergeRequestLink?> findMergeRequestByIid(
    int projectId,
    int iid,
  ) async {
    if (iid <= 0) return null;
    final uri = _buildPath('/api/projects/$projectId/git/merge-request', {
      'iid': iid.toString(),
    });
    try {
      final j = await _client.get(uri);
      if (j.isEmpty) return null;
      return MergeRequestLink.fromJson(j);
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// The git host the repo's remote points at, or `null` when the scope is
  /// not a repository, has no remote, or the remote is not a supported
  /// host — all "no remote panel" states rather than errors.
  Future<GitRemoteInfo?> gitRemote(int projectId, {String? threadId}) async {
    final params = <String, String>{};
    if (threadId != null && threadId.isNotEmpty) params['thread_id'] = threadId;
    final uri = _buildPath('/api/projects/$projectId/git/remote', params);
    try {
      final j = await _client.get(uri);
      if (j.isEmpty) return null;
      return GitRemoteInfo.fromJson(j);
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// The repo's open merge requests on its git host, for the review panel.
  Future<List<MergeRequestLink>> gitMergeRequests(
    int projectId, {
    String? threadId,
  }) async {
    final params = <String, String>{};
    if (threadId != null && threadId.isNotEmpty) params['thread_id'] = threadId;
    final uri = _buildPath(
      '/api/projects/$projectId/git/merge-requests',
      params,
    );
    final list = await _client.getList(uri);
    return list.map(MergeRequestLink.fromJson).toList();
  }

  /// The repo's open issues on its git host, for the review panel.
  Future<List<GitIssueSummary>> gitIssues(
    int projectId, {
    String? threadId,
  }) async {
    final params = <String, String>{};
    if (threadId != null && threadId.isNotEmpty) params['thread_id'] = threadId;
    final uri = _buildPath('/api/projects/$projectId/git/issues', params);
    final list = await _client.getList(uri);
    return list.map(GitIssueSummary.fromJson).toList();
  }

  // ---- Git connections ----

  Future<List<GitConnection>> listGitConnections() async {
    final list = await _client.getList('/api/git-connections');
    return list.map(GitConnection.fromJson).toList();
  }

  Future<GitConnection> connectGitLab({String? hostname}) async {
    final body = <String, dynamic>{
      if (hostname != null && hostname.isNotEmpty) 'hostname': hostname,
    };
    final j = await _client.post('/api/git-connections/gitlab', body);
    return GitConnection.fromJson(j);
  }

  Future<void> disconnectGitLab({String? hostname}) async {
    await _client.deleteWithBody('/api/git-connections/gitlab', {
      if (hostname != null && hostname.isNotEmpty) 'hostname': hostname,
    });
  }

  Future<GitConnection> connectGitHub({String? hostname}) async {
    final body = <String, dynamic>{
      if (hostname != null && hostname.isNotEmpty) 'hostname': hostname,
    };
    final j = await _client.post('/api/git-connections/github', body);
    return GitConnection.fromJson(j);
  }

  Future<void> disconnectGitHub({String? hostname}) async {
    await _client.deleteWithBody('/api/git-connections/github', {
      if (hostname != null && hostname.isNotEmpty) 'hostname': hostname,
    });
  }

  // ---- Projects ----

  Future<List<Project>> listProjects({int? limit, int? offset}) async {
    final params = <String, String>{};
    if (limit != null) params['limit'] = limit.toString();
    if (offset != null && offset > 0) params['offset'] = offset.toString();
    final uri = _buildPath('/api/projects', params);
    final list = await _client.getList(uri);
    return list.map(Project.fromJson).toList();
  }

  Future<Project> createProject({
    required String name,
    required String path,
    String? nodeId,
  }) async {
    final body = <String, dynamic>{'name': name.trim(), 'path': path.trim()};
    if (nodeId != null && nodeId.isNotEmpty) body['node_id'] = nodeId;
    final j = await _client.post('/api/projects', body);
    return Project.fromJson(j);
  }

  /// Create a fresh project folder under the configured project root and
  /// register it. The name doubles as the folder name.
  Future<Project> createNewProject({
    required String name,
    String? nodeId,
  }) async {
    final body = <String, dynamic>{'name': name.trim()};
    if (nodeId != null && nodeId.isNotEmpty) body['node_id'] = nodeId;
    final j = await _client.post('/api/projects/new', body);
    return Project.fromJson(j);
  }

  Future<void> deleteProject(int id) async {
    await _client.delete('/api/projects/$id');
  }

  Future<void> reorderProjects(List<int> projectIds) async {
    await _client.patch('/api/projects/reorder', {'project_ids': projectIds});
  }

  Future<Project> renameProject(int id, String name) async {
    final j = await _client.patch('/api/projects/$id', {'name': name.trim()});
    return Project.fromJson(j);
  }

  Future<Project> pinProject(int id, bool pinned) async {
    final j = await _client.post('/api/projects/$id/pin', {'pinned': pinned});
    return Project.fromJson(j);
  }

  /// Assign a project to a group; `null` ungroups it.
  Future<Project> setProjectGroup(int id, int? groupId) async {
    final j = await _client.patch('/api/projects/$id/group', {
      'group_id': groupId,
    });
    return Project.fromJson(j);
  }

  Future<List<Thread>> listThreadsForProject(
    int id, {
    int? limit,
    int? offset,
  }) async {
    final params = <String, String>{};
    if (limit != null) params['limit'] = limit.toString();
    if (offset != null && offset > 0) params['offset'] = offset.toString();
    final uri = _buildPath('/api/projects/$id/threads', params);
    final list = await _client
        .getList(uri)
        .timeout(_requestTimeout, onTimeout: _timedOut);
    return list.map(Thread.fromJson).toList();
  }

  Future<Map<String, dynamic>> getThreadProject(String id) async {
    return await _client
        .get('/api/threads/$id/project')
        .timeout(_requestTimeout, onTimeout: _timedOut);
  }

  // ---- Threads ----

  Future<List<Thread>> listThreads({int? limit, int? offset}) async {
    final params = <String, String>{};
    if (limit != null) params['limit'] = limit.toString();
    if (offset != null && offset > 0) params['offset'] = offset.toString();
    final uri = _buildPath('/api/threads', params);
    final list = await _client
        .getList(uri)
        .timeout(_requestTimeout, onTimeout: _timedOut);
    return list.map(Thread.fromJson).toList();
  }

  Future<Thread> createThread({
    required int projectId,
    String? title,
    int? threadGroupId,
    String? provider,
    String? model,
    String? permissionMode,
    String? reasoningEffort,
    String? permissions,
    String? branch,
    String? worktreePath,
    String? envMode,
    String? isolation,
  }) async {
    final body = <String, dynamic>{'project_id': projectId};
    if (title != null) body['title'] = title;
    if (threadGroupId != null) body['thread_group_id'] = threadGroupId;
    if (provider != null && provider.isNotEmpty) body['provider'] = provider;
    if (model != null) body['model'] = model;
    if (permissionMode != null) body['permission_mode'] = permissionMode;
    if (reasoningEffort != null) body['reasoning_effort'] = reasoningEffort;
    if (permissions != null) body['permissions'] = permissions;
    if (branch != null) body['branch'] = branch;
    if (worktreePath != null) body['worktree_path'] = worktreePath;
    if (envMode != null && envMode.isNotEmpty) body['env_mode'] = envMode;
    if (isolation != null && isolation.isNotEmpty) {
      body['isolation'] = isolation;
    }
    final j = await _client.post('/api/threads', body);
    return Thread.fromJson(j);
  }

  Future<ThreadDetail> getThread(
    String id, {
    bool includeMessages = false,
    int? turnLimit,
  }) async {
    final params = <String, String>{};
    if (includeMessages) params['include_messages'] = '1';
    if (turnLimit != null) params['turn_limit'] = turnLimit.toString();
    final uri = _buildPath('/api/threads/$id', params);
    final meta = await _client
        .get(uri)
        .timeout(_requestTimeout, onTimeout: _timedOut);
    return ThreadDetail.fromJson(meta);
  }

  Future<MessagePage> getThreadMessages(
    String id, {
    int? beforeId,
    int? afterId,
    int? turnLimit,
    String? beforeCursor,
    int limit = 50,
  }) async {
    final params = <String, String>{};
    if (turnLimit != null || beforeCursor != null) {
      params['turn_limit'] = (turnLimit ?? 50).toString();
      if (beforeCursor != null) params['before_cursor'] = beforeCursor;
    } else {
      params['limit'] = limit.toString();
      if (beforeId != null) params['before_id'] = beforeId.toString();
      if (afterId != null) params['after_id'] = afterId.toString();
    }
    final uri = _buildPath('/api/threads/$id/messages', params);
    final j = await _client
        .get(uri)
        .timeout(_requestTimeout, onTimeout: _timedOut);
    return MessagePage.fromJson(j);
  }

  Future<Message> getMessageFull(String threadId, int messageId) async {
    final j = await _client.get(
      '/api/threads/$threadId/messages/$messageId/full',
    );
    return Message.fromJson(j['message'] as Map<String, dynamic>);
  }

  Future<Message> getMessageChunk(
    String threadId,
    int messageId, {
    int offset = 0,
    int limit = 100000,
  }) async {
    final params = <String, String>{
      'offset': offset.toString(),
      'limit': limit.toString(),
    };
    final uri = _buildPath(
      '/api/threads/$threadId/messages/$messageId',
      params,
    );
    final j = await _client.get(uri);
    return Message.fromJson(j['message'] as Map<String, dynamic>);
  }

  Future<void> renameThread(String id, String title) async {
    await _client.patch('/api/threads/$id', {'title': title.trim()});
  }

  Future<Thread> pinThread(String id, bool pinned) async {
    final j = await _client.post('/api/threads/$id/pin', {'pinned': pinned});
    return Thread.fromJson(j);
  }

  /// Watermark the thread as seen: clears its unread flag so the sidebar
  /// drops the done badge until new output arrives.
  Future<void> markThreadViewed(String id) async {
    await _client.post('/api/threads/$id/viewed');
  }

  /// Publish the thread transcript at a public `/shared/<id>` page, or
  /// refresh the snapshot when a share already exists. The share id (and
  /// the link) stays stable across refreshes.
  Future<Thread> shareThread(String id) async {
    final j = await _client.post('/api/threads/$id/share');
    return Thread.fromJson(j);
  }

  /// Revoke the thread's public share. The `/shared/<id>` page 404s after.
  Future<Thread> unshareThread(String id) async {
    final j = await _client.delete('/api/threads/$id/share');
    return Thread.fromJson(j);
  }

  /// Absolute URL of a share page. Web resolves the path against the page
  /// origin; native resolves it against the connected server's base URL.
  Future<String> shareUrl(String shareId) async {
    const path = '/shared/';
    final base = await _client.serverUrl;
    if (base != null && base.isNotEmpty) {
      final trimmed = base.endsWith('/')
          ? base.substring(0, base.length - 1)
          : base;
      return '$trimmed$path$shareId';
    }
    if (!_client.isNative) {
      return Uri.base.resolve('$path$shareId').toString();
    }
    return '$path$shareId';
  }

  Future<void> updateThreadMachine(String id, String? nodeId) async {
    await _client.patch('/api/threads/$id', {'node_id': nodeId});
  }

  Future<void> updateThreadSettings(
    String id, {
    String? provider,
    String? model,
    String? permissionMode,
    String? reasoningEffort,
    String? permissions,
    String? envMode,
    String? isolation,
  }) async {
    final body = <String, dynamic>{};
    if (provider != null && provider.isNotEmpty) body['provider'] = provider;
    if (model != null && model.isNotEmpty) body['model'] = model;
    if (permissionMode != null) body['permission_mode'] = permissionMode;
    if (reasoningEffort != null) body['reasoning_effort'] = reasoningEffort;
    // An empty permissions string is sent as JSON null, which clears the field.
    if (permissions != null) {
      body['permissions'] = permissions.isEmpty ? null : permissions;
    }
    if (envMode != null && envMode.isNotEmpty) body['env_mode'] = envMode;
    if (isolation != null && isolation.isNotEmpty) {
      body['isolation'] = isolation;
    }
    if (body.isNotEmpty) {
      await _client.patch('/api/threads/$id', body);
    }
  }

  Future<ThreadWorkspace?> getThreadWorkspace(String id) async {
    try {
      final j = await _client.get('/api/threads/$id/workspace');
      return ThreadWorkspace.fromJson(j);
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  Future<Uint8List?> getThreadWorkspaceDisplay(String id) async {
    try {
      final j = await _client.get('/api/threads/$id/workspace/display');
      final raw = j['png_base64'];
      if (raw is! String || raw.isEmpty) return null;
      return base64Decode(raw);
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    } on FormatException {
      return null;
    }
  }

  /// The server's estimate of the tokens the provider session would carry
  /// into the next send, plus the model's advertised limits.
  Future<ThreadContextUsage> getThreadContext(String id) async {
    final j = await _client.get('/api/threads/$id/context');
    return ThreadContextUsage.fromJson(j);
  }

  /// Drop the provider session and move the usage watermark to now. The
  /// next send starts a fresh session; history stays visible but is no
  /// longer sent to the model.
  Future<void> resetThreadContext(String id) async {
    await _client.post('/api/threads/$id/context/reset', {});
  }

  Future<void> respondPermission(
    String threadId,
    String requestId,
    String? optionId,
  ) async {
    await _client.post('/api/threads/$threadId/permission/$requestId', {
      'option_id': optionId,
    });
  }

  Future<void> respondAsk(
    String threadId,
    String requestId,
    Map<String, dynamic>? answers,
  ) async {
    await _client.post('/api/threads/$threadId/ask/$requestId', {
      'answers': answers,
    });
  }

  Future<void> updateThreadGit(
    String id, {
    String? branch,
    String? worktreePath,
  }) async {
    final body = <String, dynamic>{};
    if (branch != null) body['branch'] = branch;
    if (worktreePath != null) body['worktree_path'] = worktreePath;
    if (body.isNotEmpty) {
      await _client.patch('/api/threads/$id', body);
    }
  }

  Future<void> setThreadLinkedMr(String id, String? url) async {
    await _client.patch('/api/threads/$id', {'linked_mr': url});
  }

  Future<void> moveThreadToGroup(String id, int? groupId) async {
    // null means ungroup; absent means don't change. We always send the field.
    await _client.patch('/api/threads/$id', {'thread_group_id': groupId});
  }

  Future<void> deleteThread(String id) async {
    await _client.delete('/api/threads/$id');
  }

  Future<Thread> deleteThreadWorktree(String id, {bool force = false}) async {
    final suffix = force ? '?force=true' : '';
    final j = await _client.delete('/api/threads/$id/worktree$suffix');
    return Thread.fromJson(j);
  }

  Future<WorktreeCleanupSettings> getWorktreeCleanupSettings() async {
    final j = await _client.get('/api/settings/worktree-cleanup');
    return WorktreeCleanupSettings.fromJson(j);
  }

  Future<WorktreeCleanupSettings> setWorktreeCleanupSettings(
    WorktreeCleanupSettings settings,
  ) async {
    final j = await _client.put(
      '/api/settings/worktree-cleanup',
      settings.toJson(),
    );
    return WorktreeCleanupSettings.fromJson(j);
  }

  // ---- Thread Groups ----

  Future<List<ThreadGroup>> listThreadGroups({int? limit, int? offset}) async {
    final params = <String, String>{};
    if (limit != null) params['limit'] = limit.toString();
    if (offset != null && offset > 0) params['offset'] = offset.toString();
    final uri = _buildPath('/api/thread-groups', params);
    final list = await _client
        .getList(uri)
        .timeout(_requestTimeout, onTimeout: _timedOut);
    return list.map(ThreadGroup.fromJson).toList();
  }

  Future<ThreadGroup> createThreadGroup({
    String? name,
    List<String>? threadIds,
  }) async {
    final body = <String, dynamic>{};
    if (name != null) body['name'] = name;
    if (threadIds != null) body['thread_ids'] = threadIds;
    final j = await _client.post('/api/thread-groups', body);
    return ThreadGroup.fromJson(j);
  }

  Future<void> renameThreadGroup(int id, String name) async {
    await _client.patch('/api/thread-groups/$id', {'name': name});
  }

  Future<void> deleteThreadGroup(int id) async {
    await _client.delete('/api/thread-groups/$id');
  }

  // ---- Project Groups ----

  Future<List<ProjectGroup>> listProjectGroups({
    int? limit,
    int? offset,
  }) async {
    final params = <String, String>{};
    if (limit != null) params['limit'] = limit.toString();
    if (offset != null && offset > 0) params['offset'] = offset.toString();
    final uri = _buildPath('/api/project-groups', params);
    final list = await _client.getList(uri);
    return list.map(ProjectGroup.fromJson).toList();
  }

  Future<ProjectGroup> createProjectGroup({
    required String name,
    List<int>? projectIds,
  }) async {
    final body = <String, dynamic>{'name': name.trim()};
    if (projectIds != null) body['project_ids'] = projectIds;
    final j = await _client.post('/api/project-groups', body);
    return ProjectGroup.fromJson(j);
  }

  Future<void> renameProjectGroup(int id, String name) async {
    await _client.patch('/api/project-groups/$id', {'name': name.trim()});
  }

  Future<void> deleteProjectGroup(int id) async {
    await _client.delete('/api/project-groups/$id');
  }

  // ---- Models ----

  Future<List<ModelInfo>> listModels({String? provider, String? nodeId}) async {
    final params = <String, String>{};
    if (provider != null && provider.isNotEmpty) {
      params['provider'] = provider;
    }
    if (nodeId != null && nodeId.isNotEmpty) {
      params['node_id'] = nodeId;
    }
    final uri = _buildPath('/api/models', params);
    final list = await _client.getList(uri);
    return list.map(ModelInfo.fromJson).toList();
  }

  // ---- Providers ----

  Future<List<ProviderInfo>> listProviders({String? nodeId}) async {
    final params = <String, String>{};
    if (nodeId != null && nodeId.isNotEmpty) params['node_id'] = nodeId;
    final list = await _client.getList(
      _buildPath('/api/provider-instances', params),
    );
    return list.map(ProviderInfo.fromJson).toList();
  }

  Future<List<ProviderDriverInfo>> listProviderDrivers() async {
    final list = await _client.getList('/api/provider-drivers');
    return list.map(ProviderDriverInfo.fromJson).toList();
  }

  Future<ProviderInfo> createProviderInstance({
    required String driver,
    required String displayName,
    required String commandPath,
    List<String> commandArgs = const [],
    List<Map<String, dynamic>> environment = const [],
    List<Map<String, dynamic>> customModels = const [],
    bool enabled = true,
    String? icon,
    String? accentColor,
  }) async {
    final j = await _client.post('/api/provider-instances', {
      'driver': driver,
      'display_name': displayName.trim(),
      'command_path': commandPath.trim(),
      'command_args': commandArgs,
      'environment': environment,
      'enabled': enabled,
      'config': {'customModels': customModels},
      'icon': ?icon,
      'accent_color': ?accentColor,
    });
    return ProviderInfo.fromJson(j);
  }

  Future<ProviderInfo> updateProviderInstance(
    String id, {
    String? displayName,
    bool? enabled,
    String? commandPath,
    List<String>? commandArgs,
    List<Map<String, dynamic>>? environment,
    List<Map<String, dynamic>>? customModels,
    String? icon,
    String? accentColor,
  }) async {
    final body = <String, dynamic>{};
    if (displayName != null) body['display_name'] = displayName.trim();
    if (enabled != null) body['enabled'] = enabled;
    if (commandPath != null) body['command_path'] = commandPath.trim();
    if (commandArgs != null) body['command_args'] = commandArgs;
    if (environment != null) body['environment'] = environment;
    if (customModels != null) {
      body['config'] = {'customModels': customModels};
    }
    if (icon != null) body['icon'] = icon;
    if (accentColor != null) body['accent_color'] = accentColor;
    final j = await _client.patch('/api/provider-instances/$id', body);
    return ProviderInfo.fromJson(j);
  }

  Future<void> deleteProviderInstance(String id) async {
    await _client.delete('/api/provider-instances/$id');
  }

  Future<void> testProviderInstance(String id) async {
    await _client.post('/api/provider-instances/$id/test', {});
  }

  Future<ProviderInstanceProbe> probeProviderInstance(String id) async {
    final j = await _client.post('/api/provider-instances/$id/probe', {});
    return ProviderInstanceProbe.fromJson(j);
  }

  Future<User> updateMe({
    String? providerId,
    String? providerCommand,
    Map<String, String>? providerCommands,
    String? defaultThreadEnvMode,
    List<String>? favoriteModels,
    bool? isolatedWorkspacesEnabled,
    String? defaultThreadIsolation,
  }) async {
    final body = <String, dynamic>{};
    if (providerId != null) body['provider_id'] = providerId;
    // Provider command fields are owner-only; non-owners must omit them or
    // the server rejects the whole update.
    if (providerCommand != null) {
      body['provider_command'] = providerCommand;
    }
    if (providerCommands != null) {
      body['provider_commands'] = providerCommands;
    }
    if (defaultThreadEnvMode != null) {
      body['default_thread_env_mode'] = defaultThreadEnvMode;
    }
    if (favoriteModels != null) {
      body['favorite_models'] = favoriteModels;
    }
    if (isolatedWorkspacesEnabled != null) {
      body['isolated_workspaces_enabled'] = isolatedWorkspacesEnabled;
    }
    if (defaultThreadIsolation != null) {
      body['default_thread_isolation'] = defaultThreadIsolation;
    }
    final j = await _client.patch('/api/auth/me', body);
    return User.fromJson(j);
  }

  Future<void> testProvider({
    required String providerId,
    required String command,
  }) async {
    await _client.post('/api/providers/health', {
      'provider_id': providerId,
      'command': command,
    });
  }

  /// Version info for a provider, defaulting to the user's configured one.
  Future<ProviderVersion> providerVersion({String? provider}) async {
    final params = <String, String>{};
    if (provider != null && provider.isNotEmpty) {
      params['provider'] = provider;
    }
    final j = await _client.get(_buildPath('/api/providers/version', params));
    return ProviderVersion.fromJson(j);
  }

  // ---- Files ----

  Future<FileContent> readFile({
    required String path,
    int? projectId,
    String? threadId,
    bool includeDiff = false,
  }) async {
    final params = <String, String>{'path': path};
    if (projectId != null) params['project_id'] = projectId.toString();
    if (threadId != null && threadId.isNotEmpty) {
      params['thread_id'] = threadId;
    }
    if (includeDiff) params['diff'] = 'true';
    final uri = _buildPath('/api/files/content', params);
    final j = await _client
        .get(uri)
        .timeout(_fileContentTimeout, onTimeout: _timedOut);
    return FileContent.fromJson(j);
  }

  Future<FileContent> writeFile({
    required String path,
    int? projectId,
    String? threadId,
    required String content,
    String? expectedSha256,
  }) async {
    final body = <String, dynamic>{'path': path, 'content': content};
    if (projectId != null) body['project_id'] = projectId;
    if (threadId != null && threadId.isNotEmpty) body['thread_id'] = threadId;
    if (expectedSha256 != null && expectedSha256.isNotEmpty) {
      body['expected_sha256'] = expectedSha256;
    }
    try {
      final j = await _client
          .put('/api/files/content', body)
          .timeout(_fileContentTimeout, onTimeout: _timedOut);
      return FileContent.fromJson(j);
    } on ApiException catch (e) {
      if (e.statusCode == 409 && e.data != null) {
        final current = e.data!['current'];
        if (current is Map<String, dynamic>) {
          throw FileConflictException(FileContent.fromJson(current));
        }
      }
      rethrow;
    }
  }

  Future<List<DirEntry>> listFiles({
    String? path,
    int? projectId,
    String? threadId,
    String? nodeId,
    int? limit,
    int? offset,
  }) async {
    final params = <String, String>{};
    if (path != null && path.isNotEmpty) params['path'] = path;
    if (projectId != null) params['project_id'] = projectId.toString();
    if (threadId != null && threadId.isNotEmpty) {
      params['thread_id'] = threadId;
    }
    if (nodeId != null && nodeId.isNotEmpty) params['node_id'] = nodeId;
    if (limit != null) params['limit'] = limit.toString();
    if (offset != null && offset > 0) params['offset'] = offset.toString();
    final uri = _buildPath('/api/files', params);
    final list = await _client
        .getList(uri)
        .timeout(_requestTimeout, onTimeout: _timedOut);
    return list.map(DirEntry.fromJson).toList();
  }

  Future<void> mkdir(String path, {int? projectId, String? threadId}) async {
    final body = <String, dynamic>{'path': path};
    if (projectId != null) body['project_id'] = projectId;
    if (threadId != null && threadId.isNotEmpty) body['thread_id'] = threadId;
    await _client
        .post('/api/files/dir', body)
        .timeout(_requestTimeout, onTimeout: _timedOut);
  }

  Future<void> deleteFile(
    String path, {
    int? projectId,
    String? threadId,
  }) async {
    final params = <String, String>{'path': path};
    if (projectId != null) params['project_id'] = projectId.toString();
    if (threadId != null && threadId.isNotEmpty) {
      params['thread_id'] = threadId;
    }
    final uri = _buildPath('/api/files/delete', params);
    await _client.delete(uri).timeout(_requestTimeout, onTimeout: _timedOut);
  }

  Future<void> uploadFiles({
    String? destDir,
    int? projectId,
    String? threadId,
    required List<({String filename, String mime, Uint8List bytes})> files,
  }) async {
    final fields = <String, String>{};
    if (destDir != null && destDir.isNotEmpty) fields['path'] = destDir;
    if (projectId != null) fields['project_id'] = projectId.toString();
    if (threadId != null && threadId.isNotEmpty) fields['thread_id'] = threadId;
    await _client.uploadMultipart('/api/files', fields, files);
  }

  // ---- Speech dictation ----

  Future<SpeechModelsResponse> speechModels() async {
    final j = await _client
        .get('/api/speech/models')
        .timeout(_requestTimeout, onTimeout: _timedOut);
    return SpeechModelsResponse.fromJson(j);
  }

  Future<SpeechStatus> speechStatus() async {
    final j = await _client
        .get('/api/speech/status')
        .timeout(_requestTimeout, onTimeout: _timedOut);
    return SpeechStatus.fromJson(j);
  }

  Future<SpeechModelsResponse> downloadSpeechModel(String id) async {
    final j = await _client.post(
      '/api/speech/models/${Uri.encodeComponent(id)}/download',
      {},
    );
    return SpeechModelsResponse.fromJson(j);
  }

  Future<SpeechModelsResponse> cancelSpeechModelDownload(String id) async {
    final j = await _client.post(
      '/api/speech/models/${Uri.encodeComponent(id)}/download/cancel',
      {},
    );
    return SpeechModelsResponse.fromJson(j);
  }

  Future<SpeechModelsResponse> selectSpeechModel(String id) async {
    final j = await _client.post(
      '/api/speech/models/${Uri.encodeComponent(id)}/select',
      {},
    );
    return SpeechModelsResponse.fromJson(j);
  }

  Future<SpeechModelsResponse> deleteSpeechModel(String id) async {
    final j = await _client.delete(
      '/api/speech/models/${Uri.encodeComponent(id)}',
    );
    return SpeechModelsResponse.fromJson(j);
  }

  Future<SpeechSettings> speechSettings() async {
    final j = await _client
        .get('/api/speech/settings')
        .timeout(_requestTimeout, onTimeout: _timedOut);
    return SpeechSettings.fromJson(j);
  }

  Future<SpeechSettings> saveSpeechSettings(SpeechSettings settings) async {
    final j = await _client.put('/api/speech/settings', settings.toJson());
    return SpeechSettings.fromJson(j);
  }

  Future<Uri> voiceWebSocketUri() async {
    return _webSocketUri('/ws/voice');
  }

  // ---- Users ----

  Future<List<User>> listUsers() async {
    final list = await _client.getList('/api/users');
    return list.map(User.fromJson).toList();
  }

  Future<void> createUser({
    required String username,
    required String password,
  }) async {
    await _client.post('/api/users', {
      'username': username.trim(),
      'password': password,
    });
  }

  Future<void> setUserDisabled(int id, bool disabled) async {
    await _client.patch('/api/users/$id', {'disabled': disabled});
  }

  /// Owner path: set another account's password. Revokes their sessions.
  Future<void> resetUserPassword(int id, String password) async {
    await _client.patch('/api/users/$id', {'password': password});
  }

  /// Self-service password change. Succeeds only with the current password;
  /// the server revokes every session on success.
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await _client.patch('/api/auth/me/password', {
      'current_password': currentPassword,
      'new_password': newPassword,
    });
  }

  // ---- Audit log ----

  /// List audit log entries, newest first. Owner-only on the server.
  Future<List<AuditEntry>> listAudit({int? limit, int? offset}) async {
    final params = <String, String>{};
    if (limit != null) params['limit'] = limit.toString();
    if (offset != null && offset > 0) params['offset'] = offset.toString();
    final uri = _buildPath('/api/audit', params);
    final list = await _client.getList(uri);
    return list.map(AuditEntry.fromJson).toList();
  }

  // ---- Streaming send ----

  /// Get the current run status for a thread.
  Future<Map<String, dynamic>> getThreadRun(String id) async {
    return await _client
        .get('/api/threads/$id/run')
        .timeout(_requestTimeout, onTimeout: _timedOut);
  }

  /// Get the latest plan for a thread.
  Future<Plan?> getThreadPlan(String id) async {
    final j = await _client.get('/api/threads/$id/plan');
    final plan = j['plan'];
    if (plan is Map<String, dynamic>) {
      try {
        return Plan.fromJson(plan);
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  Future<List<String>> getThreadRuns() async {
    final j = await _client.get('/api/threads/runs');
    final list = (j['running_ids'] as List<dynamic>?) ?? [];
    return list.cast<String>();
  }

  /// Watch an existing backend run as an SSE event stream.
  Stream<SseEvent> watchThreadEvents(String id) {
    return _client.getStream(path: '/api/threads/$id/events');
  }

  /// Watch run status transitions across all of the user's threads. The
  /// stream opens with a `runs` snapshot event, then emits `run_status`
  /// events whenever a run starts, waits for input, or finishes.
  Stream<SseEvent> watchRunEvents() {
    return _client.getStream(path: '/api/threads/runs/events');
  }

  /// Watch the message stream for a thread.
  Stream<SseEvent> watchMessageStream(
    String threadId, {
    int? sinceSeq,
    int? turnLimit,
    bool live = true,
  }) {
    final params = <String, String>{
      'since_seq': (sinceSeq ?? 0).toString(),
      'turn_limit': (turnLimit ?? 50).toString(),
      'live': live.toString(),
    };
    final uri = _buildPath('/api/threads/$threadId/messages/stream', params);
    return _client.getStream(path: uri);
  }

  /// Stop the currently running model/ACP session for a thread.
  Future<void> stopThread(String id) async {
    await _client.post('/api/threads/$id/stop', {});
  }

  /// Resolved project icons, keyed by project id. Each ApiService instance
  /// belongs to one server, so the cache is naturally server-scoped. Entries
  /// expire after a minute so a newly added or changed icon shows up without
  /// an app restart.
  static const _projectIconTtl = Duration(minutes: 1);
  final Map<int, (Future<({String mime, Uint8List bytes})?>, DateTime)>
  _projectIconCache = {};

  /// Fetch the project's app icon resolved by the server, or `null` when the
  /// project has none. Results are memoized for [_projectIconTtl]; failed
  /// requests are evicted so the next call retries.
  Future<({String mime, Uint8List bytes})?> projectIcon(int projectId) {
    final hit = _projectIconCache[projectId];
    if (hit != null && DateTime.now().difference(hit.$2) < _projectIconTtl) {
      return hit.$1;
    }
    late final Future<({String mime, Uint8List bytes})?> future;
    future = _fetchProjectIcon(projectId).catchError((_) {
      if (identical(_projectIconCache[projectId]?.$1, future)) {
        _projectIconCache.remove(projectId);
      }
      return null;
    });
    _projectIconCache[projectId] = (future, DateTime.now());
    return future;
  }

  Future<({String mime, Uint8List bytes})?> _fetchProjectIcon(
    int projectId,
  ) async {
    try {
      final j = await _client.get('/api/projects/$projectId/icon');
      final b64 = j['base64'];
      if (b64 is! String || b64.isEmpty) return null;
      return (
        mime: j['mime'] as String? ?? 'application/octet-stream',
        bytes: base64Decode(b64),
      );
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// Fetch a stored message attachment. [index] is the attachment's `index`
  /// from the message metadata (its position among the uploaded files).
  Future<({String filename, String mime, Uint8List bytes})>
  getMessageAttachment(String threadId, int messageId, int index) async {
    final j = await _client.get(
      '/api/threads/$threadId/messages/$messageId/attachments/$index',
    );
    return (
      filename: j['filename'] as String? ?? '',
      mime: j['mime'] as String? ?? 'application/octet-stream',
      bytes: base64Decode(j['base64'] as String? ?? ''),
    );
  }

  /// Stream a message send. Returns a stream of [SseEvent] records with
  /// `event` ∈ {`user_message`, `permission_request`, `plan_update`, `part`, `part_update`, `thinking_active`, `done`, `stopped`, `error`}.
  Stream<SseEvent> sendMessageStream({
    required String threadId,
    required String prompt,
    String? mode,
    String? clientMessageId,
    List<({String filename, String mime, Uint8List bytes})> attachments =
        const [],
    List<PathRef> contextPaths = const [],
    List<String> referencedThreadIds = const [],
    List<GitReference> gitReferences = const [],
    List<int> machineIds = const [],
  }) {
    return _client.sendStream(
      path: '/api/threads/$threadId/send/stream',
      prompt: prompt,
      mode: mode,
      clientMessageId: clientMessageId,
      attachments: attachments,
      contextPaths: contextPaths,
      referencedThreadIds: referencedThreadIds,
      gitReferences: gitReferences,
      machineIds: machineIds,
    );
  }

  /// Resend a turn anchored at [messageId]. With [editedPrompt] the stored
  /// user message is replaced by the new text; without it the turn's reply
  /// is regenerated. Events are the same SSE stream as a normal send.
  Stream<SseEvent> resendMessageStream({
    required String threadId,
    required int messageId,
    String? editedPrompt,
    String? mode,
    String? clientMessageId,
  }) {
    return _client.postStream(
      path: '/api/threads/$threadId/messages/$messageId/resend',
      fields: buildSendFields(
        prompt: editedPrompt,
        mode: mode,
        clientMessageId: clientMessageId,
      ),
    );
  }

  static Never _timedOut() =>
      throw ApiException(coreStrings.requestTimedOut, 0);

  /// Build a path with optional query parameters, encoding values safely.
  static String _buildPath(String path, Map<String, String> params) {
    if (params.isEmpty) return path;
    final buffer = StringBuffer(path);
    var first = true;
    for (final e in params.entries) {
      buffer.write(first ? '?' : '&');
      buffer.write('${Uri.encodeQueryComponent(e.key)}=');
      buffer.write(Uri.encodeQueryComponent(e.value));
      first = false;
    }
    return buffer.toString();
  }

  /// Check if the backend is reachable. Returns true on a successful
  /// `/healthz` response, false on any error or when the server does not
  /// answer before [_probeTimeout].
  Future<bool> checkHealth() async {
    try {
      await _client.get('/healthz').timeout(_probeTimeout);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Fetch the backend version from `/api/server/version`.
  /// Returns `null` if the request fails or times out.
  Future<String?> serverVersion() async {
    try {
      final j = await _client.get('/api/server/version').timeout(_probeTimeout);
      return j['version'] as String?;
    } catch (_) {
      return null;
    }
  }

  // ---- First-run setup ----

  Future<SetupStatus> setupStatus() async {
    final j = await _client.get('/api/setup');
    return SetupStatus.fromJson(j);
  }

  Future<LoginResponse> createSetupOwner({
    required String username,
    required String password,
  }) async {
    final j = await _client
        .post('/api/setup/owner', {
          'username': username.trim(),
          'password': password,
        })
        .timeout(_requestTimeout, onTimeout: _timedOut);
    return LoginResponse.fromJson(j);
  }

  Future<LoginResponse> recoverSetupOwner({
    required String username,
    required String password,
    required String recoveryCode,
  }) async {
    final j = await _client
        .post('/api/setup/recover-owner', {
          'username': username.trim(),
          'password': password,
          'recovery_code': recoveryCode.trim(),
        })
        .timeout(_requestTimeout, onTimeout: _timedOut);
    return LoginResponse.fromJson(j);
  }

  Future<ServerConfig> serverConfig() async {
    final j = await _client.get('/api/server/config');
    return ServerConfig.fromJson(j);
  }

  Future<bool> saveServerConfig(Map<String, dynamic> body) async {
    final j = await _client.put('/api/server/config', body);
    return j['restart_required'] as bool? ?? false;
  }

  Future<LocalWebuiStatus> localWebuiStatus() async {
    final j = await _client.get('/api/local-webui');
    return LocalWebuiStatus.fromJson(j);
  }

  Future<LocalWebuiStatus> saveLocalWebui({
    required bool enabled,
    int? port,
  }) async {
    final j = await _client.put('/api/local-webui', {
      'enabled': enabled,
      'port': ?port,
    });
    return LocalWebuiStatus.fromJson(j);
  }

  Future<bool> completeSetup(Map<String, dynamic>? config) async {
    final body = <String, dynamic>{};
    if (config != null) body['config'] = config;
    final j = await _client.post('/api/setup/complete', body);
    return j['restart_required'] as bool? ?? false;
  }

  // ---- Server self-update ----

  /// Owner-only: ask the backend whether a newer server release exists.
  Future<ServerUpdateCheck> checkServerUpdate() async {
    final j = await _client.get('/api/server/update/check');
    return ServerUpdateCheck.fromJson(j);
  }

  Future<bool> getServerAutoUpdate() async {
    final j = await _client.get('/api/server/update/auto');
    return j['enabled'] as bool? ?? true;
  }

  Future<bool> setServerAutoUpdate(bool enabled) async {
    final j = await _client.put('/api/server/update/auto', {
      'enabled': enabled,
    });
    return j['enabled'] as bool? ?? enabled;
  }

  /// Owner-only: download the new server binary, swap it in, and restart
  /// the server. Resolves to the version being installed; the connection
  /// drops for the restart right after this returns.
  Future<String> applyServerUpdate() async {
    final j = await _client.post('/api/server/update/apply', {});
    return j['version'] as String? ?? '';
  }

  // ---- Clone ----

  /// Clone a remote repository into the clone root on this server or on a
  /// paired node when [nodeId] is set. Returns the path on that machine.
  Future<String> cloneRepo(String url, {String? nodeId, int? groupId}) async {
    final body = <String, dynamic>{'url': url, 'group_id': ?groupId};
    if (nodeId != null && nodeId.isNotEmpty) body['node_id'] = nodeId;
    final j = await _client.post('/api/clones', body);
    return j['path'] as String;
  }

  // ---- Clone root ----

  Future<String?> getCloneRoot() async {
    final j = await _client.get('/api/settings/clone-root');
    return j['path'] as String?;
  }

  Future<String?> setCloneRoot(String? path) async {
    final j = await _client.put('/api/settings/clone-root', {'path': path});
    return j['path'] as String?;
  }

  // ---- Tailscale ----

  /// Read the server's Tailscale status and advertised endpoints.
  Future<TailscaleInfo> tailscaleStatus() async {
    final j = await _client.get('/api/tailscale');
    return TailscaleInfo.fromJson(j);
  }

  /// Enable or disable the `tailscale serve` HTTPS mapping (owner only).
  /// `port` picks the tailnet HTTPS port when enabling; the choice is
  /// persisted server-side and re-applied on restart. Returns the refreshed
  /// status.
  Future<TailscaleInfo> setTailscaleServe({
    required bool enabled,
    int? port,
  }) async {
    final j = await _client.put('/api/tailscale/serve', {
      'enabled': enabled,
      'port': ?port,
    });
    return TailscaleInfo.fromJson(j);
  }

  // ---- Machines ----

  /// Machines configured on this server (VNC/SSH endpoints an agent can
  /// remote-control when a message references them).
  Future<List<Machine>> machines() async {
    final list = await _client.getList('/api/machines');
    return [for (final m in list) Machine.fromJson(m)];
  }

  Future<Machine> createMachine({
    required String name,
    required String kind,
    required String host,
    required int port,
    String? sshUser,
    String? password,
    String? sshKey,
  }) async {
    final j = await _client.post('/api/machines', {
      'name': name.trim(),
      'kind': kind,
      'host': host.trim(),
      'port': port,
      if (sshUser != null && sshUser.isNotEmpty) 'ssh_user': sshUser.trim(),
      if (password != null && password.isNotEmpty) 'password': password,
      if (sshKey != null && sshKey.trim().isNotEmpty) 'ssh_key': sshKey,
    });
    return Machine.fromJson(j);
  }

  /// Update a machine. Null fields keep their stored values; an empty
  /// [password], [sshKey], or [sshUser] clears the stored value; any other
  /// value replaces it.
  Future<Machine> updateMachine(
    int id, {
    String? name,
    String? kind,
    String? host,
    int? port,
    String? sshUser,
    String? password,
    String? sshKey,
    String? sshFingerprint,
  }) async {
    final j = await _client.patch('/api/machines/$id', {
      if (name != null) 'name': name.trim(),
      'kind': ?kind,
      if (host != null) 'host': host.trim(),
      'port': ?port,
      'ssh_user': ?sshUser,
      'password': ?password,
      'ssh_key': ?sshKey,
      'ssh_fingerprint': ?sshFingerprint,
    });
    return Machine.fromJson(j);
  }

  Future<void> deleteMachine(int id) => _client.delete('/api/machines/$id');

  /// Probe the machine's endpoint (owner only). VNC reports the negotiated
  /// framebuffer size and desktop name; SSH reports the remote hostname.
  Future<MachineTestResult> testMachine(int id) async {
    final j = await _client.post('/api/machines/$id/test', const {});
    return MachineTestResult.fromJson(j);
  }

  // ---- MCP servers ----

  /// The owner's configured MCP servers (owner only — entries carry
  /// credentials in `env`/`headers`).
  Future<List<McpServerConfig>> mcpServers() async {
    final j = await _client.get('/api/settings/mcp-servers');
    return [
      for (final s in (j['servers'] as List? ?? const []))
        McpServerConfig.fromJson(s as Map<String, dynamic>),
    ];
  }

  /// Replace the whole MCP server list. Returns the stored list.
  Future<List<McpServerConfig>> saveMcpServers(
    List<McpServerConfig> servers,
  ) async {
    final j = await _client.put('/api/settings/mcp-servers', {
      'servers': [for (final s in servers) s.toJson()],
    });
    return [
      for (final s in (j['servers'] as List? ?? const []))
        McpServerConfig.fromJson(s as Map<String, dynamic>),
    ];
  }

  /// Inspect an `.mcpb` bundle without installing it: the manifest metadata
  /// and the `user_config` fields the owner has to fill in.
  Future<McpbInfo> inspectMcpb({
    required String filename,
    required Uint8List bytes,
  }) async {
    final j = await _client.uploadMultipart(
      '/api/settings/mcp-servers/mcpb/inspect',
      const {},
      [(filename: filename, mime: 'application/octet-stream', bytes: bytes)],
    );
    return McpbInfo.fromJson(j);
  }

  /// Install an `.mcpb` bundle: the server extracts it, resolves the
  /// manifest's `user_config` values, and returns the updated server list.
  Future<List<McpServerConfig>> installMcpb({
    required String filename,
    required Uint8List bytes,
    required Map<String, dynamic> config,
  }) async {
    final j = await _client.uploadMultipart(
      '/api/settings/mcp-servers/mcpb/install',
      {'config': jsonEncode(config)},
      [(filename: filename, mime: 'application/octet-stream', bytes: bytes)],
    );
    return [
      for (final s in (j['servers'] as List? ?? const []))
        McpServerConfig.fromJson(s as Map<String, dynamic>),
    ];
  }

  // ---- Skills ----

  /// Skills discoverable in the thread's working directory, feeding the
  /// composer `/` picker.
  Future<List<Skill>> skills(String threadId) async {
    final j = await _client.get('/api/threads/$threadId/skills');
    return [
      for (final s in (j['skills'] as List? ?? const []))
        Skill.fromJson(s as Map<String, dynamic>),
    ];
  }

  // ---- Plugins ----

  /// Plugins installed on the server (owner only). Pass a working
  /// directory to also list the project-scope plugins under
  /// `.devinorium/plugins` there.
  Future<List<PluginInfo>> plugins({String? cwd}) async {
    final uri = cwd == null || cwd.isEmpty
        ? '/api/plugins'
        : '/api/plugins?cwd=${Uri.encodeQueryComponent(cwd)}';
    final j = await _client.get(uri);
    return [
      for (final p in (j['plugins'] as List? ?? const []))
        PluginInfo.fromJson(p as Map<String, dynamic>),
    ];
  }

  /// Install plugin(s) from a git URL or a local directory path. Returns
  /// the installed plugin names.
  Future<List<String>> installPlugin(String source) async {
    final j = await _client.post('/api/plugins/install', {'source': source});
    return [
      for (final n in (j['installed'] as List? ?? const []))
        if (n is String) n,
    ];
  }

  /// Toggle a user-scope plugin on or off.
  Future<void> setPluginEnabled(String name, bool enabled) =>
      _client.put('/api/plugins/$name/enabled', {'enabled': enabled});

  /// `git pull` a git-installed plugin. Returns the pull output.
  Future<String> updatePlugin(String name) async {
    final j = await _client.post('/api/plugins/$name/update', const {});
    return j['output'] as String? ?? '';
  }

  /// Remove a user-scope plugin from the server.
  Future<void> deletePlugin(String name) =>
      _client.delete('/api/plugins/$name');

  Future<bool> computerUse() async {
    final j = await _client.get('/api/settings/computer-use');
    final enabled = j['enabled'];
    if (enabled is! bool) {
      throw const FormatException('invalid computer use response');
    }
    return enabled;
  }

  Future<bool> setComputerUse(bool enabled) async {
    final j = await _client.put('/api/settings/computer-use', {
      'enabled': enabled,
    });
    final value = j['enabled'];
    if (value is! bool) {
      throw const FormatException('invalid computer use response');
    }
    return value;
  }

  Future<MachineSharingStatus> machineSharing() async {
    final j = await _client.get('/api/machine-sharing');
    return MachineSharingStatus.fromJson(j);
  }

  Future<MachineSharingStatus> setMachineSharing(bool enabled) async {
    final j = await _client.post('/api/machine-sharing', {'enabled': enabled});
    return MachineSharingStatus.fromJson(j);
  }

  Future<MachineSharingStatus> repairMachineSharing() async {
    final j = await _client.post('/api/machine-sharing/repair', const {});
    return MachineSharingStatus.fromJson(j);
  }

  Future<MachineSharingStatus> issueMachinePairingCode() async {
    final j = await _client.post('/api/machine-sharing/pairing-code', const {});
    return MachineSharingStatus.fromJson(j);
  }

  Future<MachineSharingStartupStatus> machineSharingStartup() async {
    final j = await _client.get('/api/machine-sharing/startup');
    return MachineSharingStartupStatus.fromJson(j);
  }

  Future<MachineSharingStartupStatus> setMachineSharingStartup(
    bool enabled,
  ) async {
    final j = await _client.post('/api/machine-sharing/startup', {
      'enabled': enabled,
    });
    return MachineSharingStartupStatus.fromJson(j);
  }

  // ---- Federation ----

  /// Satellite nodes paired with this hub (owner only).
  Future<FederationNodesResponse> federationNodes() async {
    final j = await _client.get('/api/federation/nodes');
    return FederationNodesResponse.fromJson(j);
  }

  /// Actively scan the LAN for unpaired or already paired satellites.
  Future<List<DiscoveredMachine>> discoveredMachines() async {
    final list = await _client.getList('/api/federation/discovered');
    return [for (final item in list) DiscoveredMachine.fromJson(item)];
  }

  /// Pair a satellite: exchange its printed pairing code for a node
  /// credential and register it with this hub (owner only).
  Future<FederationNode> pairFederationNode({
    required String url,
    required String code,
    String? name,
    String? hubUrl,
  }) async {
    final body = <String, dynamic>{'url': url.trim(), 'code': code.trim()};
    if (name != null && name.trim().isNotEmpty) body['name'] = name.trim();
    if (hubUrl != null && hubUrl.trim().isNotEmpty) {
      body['hub_url'] = hubUrl.trim();
    }
    final j = await _client.post('/api/federation/nodes/pair', body);
    return FederationNode.fromJson(j);
  }

  Future<String> probeSshMachine({required String host, int port = 22}) async {
    final j = await _client.post('/api/federation/ssh/probe', {
      'host': host.trim(),
      'port': port,
    });
    return j['fingerprint'] as String? ?? '';
  }

  Future<FederationNode> pairSshFederationNode({
    required String host,
    required int port,
    required String username,
    required String fingerprint,
    String password = '',
    String privateKey = '',
    String? name,
    String? hubUrl,
  }) async {
    final body = <String, dynamic>{
      'host': host.trim(),
      'port': port,
      'username': username.trim(),
      'fingerprint': fingerprint,
    };
    if (password.isNotEmpty) body['password'] = password;
    if (privateKey.trim().isNotEmpty) body['private_key'] = privateKey;
    if (name != null && name.trim().isNotEmpty) body['name'] = name.trim();
    if (hubUrl != null && hubUrl.trim().isNotEmpty) {
      body['hub_url'] = hubUrl.trim();
    }
    final j = await _client.post('/api/federation/nodes/pair-ssh', body);
    return FederationNode.fromJson(j);
  }

  Future<List<FederationNodeLogEntry>> federationNodeLog(String nodeId) async {
    final list = await _client.getList('/api/federation/nodes/$nodeId/log');
    return [for (final item in list) FederationNodeLogEntry.fromJson(item)];
  }

  Future<String> repairFederationNode(String nodeId) async {
    final j = await _client.post(
      '/api/federation/nodes/$nodeId/repair',
      const {},
    );
    return j['message'] as String? ?? '';
  }

  Future<String> updateFederationNode(String nodeId) async {
    final j = await _client.post(
      '/api/federation/nodes/$nodeId/update',
      const {},
    );
    return j['version'] as String? ?? '';
  }

  /// Remove a satellite registration from this hub (owner only).
  Future<void> removeFederationNode(String nodeId) =>
      _client.delete('/api/federation/nodes/$nodeId');

  Future<FederationNode> renameFederationNode(
    String nodeId,
    String name,
  ) async {
    final j = await _client.patch('/api/federation/nodes/$nodeId', {
      'name': name.trim(),
    });
    return FederationNode.fromJson(j);
  }

  // ---- Worktree root ----

  Future<String?> getWorktreeRoot() async {
    final j = await _client.get('/api/settings/worktree-root');
    return j['path'] as String?;
  }

  Future<String?> setWorktreeRoot(String? path) async {
    final j = await _client.put('/api/settings/worktree-root', {'path': path});
    return j['path'] as String?;
  }

  // ---- Project root ----

  Future<String?> getProjectRoot() async {
    final j = await _client.get('/api/settings/project-root');
    return j['path'] as String?;
  }

  Future<String?> setProjectRoot(String? path) async {
    final j = await _client.put('/api/settings/project-root', {'path': path});
    return j['path'] as String?;
  }

  // ---- Usage ----

  /// Fetch the caller's usage summary for the last [days] local days. The
  /// device's timezone offset is sent so day buckets match what the user
  /// experienced.
  Future<UsageSummary> usageSummary({int days = 30}) async {
    final uri = _buildPath('/api/usage', {
      'days': '$days',
      'tz_offset': '${DateTime.now().timeZoneOffset.inMinutes}',
    });
    final j = await _client.get(uri);
    return UsageSummary.fromJson(j);
  }

  // ---- Web Push ----

  /// The instance's VAPID public key, or `null` when the server has push
  /// disabled (404) — clients should fall back to in-page notifications.
  Future<String?> pushVapidKey() async {
    try {
      final j = await _client.get('/api/push/vapid-key');
      return j['public_key'] as String?;
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// Register a browser push subscription. The endpoint is globally unique
  /// server-side, so resubscribing refreshes keys in place.
  Future<void> pushSubscribe({
    required String endpoint,
    required String p256dh,
    required String auth,
    String lang = 'en',
  }) async {
    await _client.put('/api/push/subscriptions', {
      'endpoint': endpoint,
      'keys': {'p256dh': p256dh, 'auth': auth},
      'lang': lang,
    });
  }

  /// Remove a push subscription by endpoint.
  Future<void> pushUnsubscribe(String endpoint) async {
    await _client.deleteWithBody('/api/push/subscriptions', {
      'endpoint': endpoint,
    });
  }

  /// Fire a test push at every subscription the caller owns. Returns the
  /// number of endpoints that accepted it.
  Future<int> sendTestPush() async {
    final j = await _client.post('/api/push/test', const {});
    return (j['sent'] as num?)?.toInt() ?? 0;
  }

  // ---- Terminal ----

  /// Create a remote terminal session. [threadId] is optional bookkeeping —
  /// the terminal workspace is global and may outlive the active thread.
  /// Returns the session id.
  Future<String> createTerminalSession(String? threadId) async {
    final j = await _client.post('/api/terminal/sessions', {
      'thread_id': threadId,
    });
    return j['id'] as String;
  }

  /// Kill a remote terminal session.
  Future<void> killTerminalSession(String sessionId) async {
    await _client.delete('/api/terminal/sessions/$sessionId');
  }

  /// Build the WebSocket URL for a remote terminal session.
  Future<Uri> terminalWebSocketUri(String sessionId) async {
    return _webSocketUri('/api/terminal/sessions/$sessionId/ws');
  }

  /// Build the WebSocket URL synchronizing a thread's browser tabs.
  Future<Uri> browserWebSocketUri(String threadId) async {
    return _webSocketUri('/api/threads/$threadId/browser/ws');
  }

  Future<Uri> _webSocketUri(String apiPath) async {
    final base = await _client.serverUrl;
    final path = '${_client.pathPrefix}$apiPath';
    if (base == null || base.isEmpty) {
      // Web build: same origin, but the DOM WebSocket still needs an
      // absolute ws(s) URL — a path-only URI is rejected. Keep any subpath
      // the app is hosted under (in tests Uri.base is file:///, so the
      // prefix only applies to real http(s) deployments).
      final webBase = Uri.base;
      final httpBase = webBase.isScheme('http') || webBase.isScheme('https');
      final prefix = !httpBase
          ? ''
          : (webBase.path.endsWith('/')
                ? webBase.path.substring(0, webBase.path.length - 1)
                : webBase.path);
      return Uri(
        scheme: webBase.scheme == 'https' ? 'wss' : 'ws',
        host: webBase.host,
        port: webBase.hasPort ? webBase.port : null,
        path: '$prefix$path',
      );
    }
    // Keep any subpath the server is hosted under; replace(path:) alone
    // would drop it and the WS dial would 404 behind a prefix.
    final uri = Uri.parse(base);
    final prefix = uri.path.endsWith('/')
        ? uri.path.substring(0, uri.path.length - 1)
        : uri.path;
    return uri.replace(
      path: '$prefix$path',
      scheme: uri.scheme == 'https' ? 'wss' : 'ws',
    );
  }

  /// Native bearer token for WebSocket auth headers.
  Future<String?> get terminalToken => _client.token;
}

/// Decode a JSON-serialized SSE `data` payload into a [Message].
Message? parseSseMessage(String data) {
  try {
    final decoded = jsonDecode(data);
    if (decoded is Map<String, dynamic>) return Message.fromJson(decoded);
  } catch (_) {}
  return null;
}
