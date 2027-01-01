part of 'package:devinorium_frontend/state/app_state.dart';

mixin AuthStore on AppStateBase {
  @override
  bool _switchingServer = false;
  @override
  int _serverSeq = 0;
  @override
  Future<void>? _deferredUserLoad;

  @override
  User? _user;
  @override
  bool _authRequired = false;
  @override
  List<User> _users = [];
  @override
  String _totpSecret = '';
  @override
  User? get user => _user;
  @override
  bool get authRequired => _authRequired;

  SetupStatus? _setupStatus;
  SetupStatus? get setupStatus => _setupStatus;
  @override
  List<User> get users => _users;
  @override
  bool get isOwner => _user?.isOwner ?? false;

  @override
  bool get isolatedWorkspacesEnabled =>
      _user?.isolatedWorkspacesEnabled ?? false;

  @override
  String get defaultThreadIsolation {
    final mode = _user?.defaultThreadIsolation;
    if (mode == 'host' || mode == 'isolated') return mode!;
    return 'isolated';
  }
  @override
  String get totpSecret => _totpSecret;

  @override
  Future<void> bootstrap() async {
    await Future.wait([
      _loadLanguage(),
      _loadComposerMode(),
      _loadComposerDrafts(),
      _loadNotificationPrefs(),
      _loadMultiWindowPref(),
      _loadPlanOverlayState(),
    ]);
    setAppL10n(_locale);
    try {
      if (!multiServerState.hasAnyServer) {
        await multiServerState.loadFromRegistry();
      }
      await _ensureLocalServer();
      final active = multiServerState.activeApi;
      if (active == null || !(await active.client.isConfigured)) {
        // A local profile whose bundled server failed to start would
        // otherwise sit dead forever — keep the health-check loop running so
        // it can re-ensure and come back.
        if (multiServerState.activeProfile?.isLocal == true) {
          startHealthChecks();
        }
        _view = AppView.app;
        notifyListeners();
        return;
      }
      await _loadUserDataWhenReachable();
    } catch (e) {
      if (e is ApiException && _isUnauthenticated(e)) {
        if (multiServerState.activeProfile?.isLocal == true) {
          // The bundled server may have restarted with a fresh token while a
          // stale profile survived — re-ensure once before giving up.
          await _ensureLocalServer();
          try {
            await _loadUserAndData();
            return;
          } catch (_) {}
        }
        await multiServerState.clearActiveToken();
      } else {
        _globalError = '$e';
      }
      final setupStatus = _setupStatus;
      await _resetServerState();
      if (e is ApiException && _isUnauthenticated(e)) {
        if (kIsWeb) _authRequired = true;
        await _restoreLoginSetupStatus(setupStatus);
      }
      // Keep the health-check loop running for every profile, not just the
      // bundled one: when the failure was a dead server the loop is what
      // brings the deferred load back once it answers again.
      startHealthChecks();
      _view = AppView.app;
      notifyListeners();
    }
  }

  /// Run the initial data load only when the active server answers a
  /// bounded health probe. A dead server used to leave the UI waiting on a
  /// socket that takes minutes to give up; instead mark it disconnected and
  /// let the health-check loop finish the load on recovery.
  Future<void> _loadUserDataWhenReachable() async {
    final serverId = multiServerState.activeServerId;
    final active = multiServerState.activeApi;
    if (active == null) {
      _view = AppView.app;
      notifyListeners();
      return;
    }
    final healthLoad = active.checkHealth();
    final setupLoad = active
        .setupStatus()
        .then<SetupStatus?>((status) => status)
        .catchError((_) => null);
    final userLoad = active.me()..ignore();
    if (!(await healthLoad)) {
      if (_isDisposed || multiServerState.activeServerId != serverId) return;
      _connectionStatus = ConnectionStatus.disconnected;
      startHealthChecks();
      _view = AppView.app;
      notifyListeners();
      return;
    }
    if (_isDisposed || multiServerState.activeServerId != serverId) return;
    final setupStatus = await setupLoad;
    if (_isDisposed || multiServerState.activeServerId != serverId) return;
    if (setupStatus == null) {
      await _refreshSetupStatus();
    } else {
      _setupStatus = setupStatus;
    }
    if ((_setupStatus?.needsOwnerAccount ?? false) &&
        (_setupStatus?.setupRequired ?? false)) {
      _dialog = DialogKind.setup;
      _view = AppView.app;
      notifyListeners();
      return;
    }
    await _loadUserAndData(userLoad: userLoad);
  }

  /// The initial load was skipped because the server was down; run it now
  /// that the health check sees it answer again. A cleared token or a login
  /// dialog means there is nothing to retry against, so the loop stops.
  @override
  Future<void> _loadDeferredUserData() {
    return _deferredUserLoad ??= _runDeferredUserData().whenComplete(
      () => _deferredUserLoad = null,
    );
  }

  Future<void> _runDeferredUserData() async {
    final serverId = multiServerState.activeServerId;
    final active = multiServerState.activeApi;
    if (_isDisposed ||
        _authRequired ||
        _switchingServer ||
        active == null ||
        !(await active.client.isConfigured)) {
      return;
    }
    try {
      await _loadUserAndData();
    } catch (e) {
      if (_isDisposed || multiServerState.activeServerId != serverId) return;
      if (e is ApiException && _isUnauthenticated(e)) {
        await _routeToLogin();
        return;
      }
      _globalError = '$e';
      notifyListeners();
    }
  }

  @override
  Future<String?> addServer({
    required String serverUrl,
    required String username,
    required String password,
    String? totp,
  }) async {
    _globalError = '';
    notifyListeners();
    try {
      final profile = await _performServerLogin(
        serverUrl: serverUrl,
        username: username,
        password: password,
        totp: totp,
      );
      if (profile == null) {
        final prompt = appL10n.totpPrompt;
        notifyListeners();
        return prompt;
      }
      final makeActive = multiServerState.activeServerId == null;
      await multiServerState.addProfile(
        profile.copyWith(isPrimary: makeActive),
        setActive: makeActive,
        api: _apiForNewProfile(),
      );
      if (makeActive) {
        _view = AppView.app;
        notifyListeners();
        await _loadUserAndData();
      }
      _globalError = '';
      notifyListeners();
      return null;
    } catch (e) {
      _globalError = '$e';
      notifyListeners();
      return _globalError;
    }
  }

  @override
  Future<String?> webLogin({
    required String username,
    required String password,
    String? totp,
    String? recoveryCode,
  }) async {
    _globalError = '';
    notifyListeners();
    try {
      // Login always targets the hub, never a selected satellite — the
      // proxied satellite has no user accounts to authenticate against.
      final res = recoveryCode == null
          ? await hubApi.login(
              username: username,
              password: password,
              totp: totp,
            )
          : await hubApi.recoverSetupOwner(
              username: username,
              password: password,
              recoveryCode: recoveryCode,
            );
      if (res.totpRequired) {
        final prompt = appL10n.totpPrompt;
        notifyListeners();
        return prompt;
      }
      // Web auth rides the HttpOnly session cookie; ApiClient.setToken is a
      // no-op here, so the bearer token is never used. Keep it out of the
      // profile entirely so it cannot end up in localStorage.
      final active = multiServerState.activeProfile;
      final updated = active != null
          ? active.copyWith(
              username: res.username.isNotEmpty
                  ? res.username
                  : username.trim(),
              token: '',
            )
          : ServerProfile(
              id: 'web',
              label: 'web',
              baseUrl: '',
              token: '',
              username: res.username.isNotEmpty
                  ? res.username
                  : username.trim(),
              createdAt: DateTime.now().toUtc(),
              isPrimary: true,
            );
      await multiServerState.addProfile(
        updated,
        setActive: true,
        api: _apiForNewProfile(),
      );
      _view = AppView.app;
      notifyListeners();
      await _loadUserAndData();
      if (_dialog != DialogKind.setup) closeDialog();
      _globalError = '';
      notifyListeners();
      return null;
    } catch (e) {
      _globalError = '$e';
      notifyListeners();
      return _globalError;
    }
  }

  Future<void> _restoreLoginSetupStatus(SetupStatus? status) async {
    _setupStatus = status;
    if (_setupStatus == null) await _refreshSetupStatus();
  }

  Future<void> _refreshSetupStatus() async {
    final active = multiServerState.activeApi;
    if (active == null) return;
    try {
      _setupStatus = await active.setupStatus();
    } catch (_) {}
  }

  Future<String?> createSetupOwner({
    required String username,
    required String password,
  }) async {
    try {
      final res = await hubApi.createSetupOwner(
        username: username,
        password: password,
      );
      final active = multiServerState.activeProfile;
      if (active != null) {
        await multiServerState.addProfile(
          active.copyWith(
            username: res.username.isNotEmpty ? res.username : username.trim(),
            token: kIsWeb ? '' : res.token,
          ),
          setActive: true,
          api: _apiForNewProfile(),
        );
      }
      await _refreshSetupStatus();
      return null;
    } catch (e) {
      return '$e';
    }
  }

  Future<bool> finishSetup(Map<String, dynamic>? config) async {
    final restartRequired = await api.completeSetup(config);
    await _refreshSetupStatus();
    if (_user == null) unawaited(_loadDeferredUserData());
    notifyListeners();
    return restartRequired;
  }

  Future<ServerProfile?> _performServerLogin({
    required String serverUrl,
    required String username,
    required String password,
    String? totp,
  }) async {
    final trimmedUrl = serverUrl.trim();
    final login = _loginApiFor(trimmedUrl);
    late final LoginResponse res;
    try {
      res = await login.api.login(
        username: username,
        password: password,
        totp: totp,
      );
    } finally {
      if (login.owned) login.api.dispose();
    }
    if (res.totpRequired) return null;
    await _configureLoginClient(
      trimmedUrl,
      res.token,
      res.username.isNotEmpty ? res.username : username.trim(),
    );
    return ServerProfile(
      id: ServerProfile.generateId(),
      label: _serverLabel(trimmedUrl),
      baseUrl: trimmedUrl,
      token: res.token,
      username: res.username.isNotEmpty ? res.username : username.trim(),
      createdAt: DateTime.now().toUtc(),
      isPrimary: true,
    );
  }

  ({ApiService api, bool owned}) _loginApiFor(String serverUrl) {
    if (_isRealNativeClient(hubApi.client)) {
      final tempProfile = ServerProfile(
        id: ServerProfile.generateId(),
        label: _serverLabel(serverUrl),
        baseUrl: serverUrl,
        token: '',
        username: '',
        createdAt: DateTime.now().toUtc(),
        isPrimary: true,
      );
      return (
        api: ApiService(client: createApiClient(tempProfile)),
        owned: true,
      );
    }
    return (api: hubApi, owned: false);
  }

  Future<void> _configureLoginClient(
    String serverUrl,
    String token,
    String username,
  ) async {
    final client = hubApi.client;
    if (_isRealNativeClient(client)) {
      // Real native clients get a fresh service per profile; no need to mutate
      // the transient unconfigured client.
      return;
    }
    await client.setServerUrl(serverUrl);
    await client.setToken(token);
    await client.setUsername(username);
  }

  bool _isRealNativeClient(BaseApiClient client) {
    if (client is NativeApiClient) return true;
    if (client is PreloaderClient) return client.inner is NativeApiClient;
    return false;
  }

  ApiService? _apiForNewProfile() {
    if (_isRealNativeClient(hubApi.client)) return null;
    if (kIsWeb) return ApiService(client: createApiClient());
    return ApiService(client: hubApi.client);
  }

  /// Spawn the bundled server on desktop and register its profile. No-ops on
  /// web/mobile or when the binary is not bundled (plain `flutter run`).
  @override
  Future<void> _ensureLocalServer() async {
    final manager = localServerManager;
    if (_isDisposed || !manager.isSupported) return;
    try {
      final endpoint = await manager.ensureRunning();
      if (_isDisposed) return;
      if (endpoint != null) {
        final previous = multiServerState.profileById(
          MultiServerState.localProfileId,
        );
        await multiServerState.upsertLocalProfile(
          baseUrl: endpoint.baseUrl,
          token: endpoint.token,
        );
        // Thread stores and terminals belong to the active server, so the
        // teardown only applies while the local profile is the one in use —
        // a respawn behind a remote profile must not wipe its state. The
        // check sits after the upsert await so a switch to a remote profile
        // during the write is honored.
        if (multiServerState.activeProfile?.isLocal == true &&
            previous != null &&
            (previous.baseUrl != endpoint.baseUrl ||
                previous.token != endpoint.token)) {
          // The bundled server respawned on a new port; open thread stores
          // still hold the dead endpoint, so drop them and let threads
          // reopen against the fresh connection.
          for (final store in _threadStores.values) {
            store.dispose();
          }
          _threadStores.clear();
          _visibleThreadIds.clear();
          _setActiveStore(null);
          // Remote terminal sessions point at the dead process as well.
          await terminalStore.clear();
          browserPanelStore.clear();
        }
      } else if (!manager.hasBinary &&
          multiServerState
                  .profileById(MultiServerState.localProfileId)
                  ?.isLocal ==
              true) {
        // The bundled binary vanished (e.g. a dev run without it); drop the
        // stale profile so it does not linger as a dead entry. A transient
        // start failure keeps the profile — health checks retry ensure.
        final wasActive =
            multiServerState.activeServerId == MultiServerState.localProfileId;
        await multiServerState.removeServer(
          MultiServerState.localProfileId,
          force: true,
        );
        if (wasActive) {
          await _resetServerState();
        }
      }
    } catch (e) {
      debugLogFailure('appState.ensureLocalServer', e);
    }
  }

  /// Re-ensure the bundled server whenever it dies so it stays warm for a
  /// switch back. If it crash-loops, the spawn cooldown wins and recovery is
  /// left to the next switch back to the local profile. The connection probe
  /// only runs while the local profile is active; a remote server's own
  /// health loop owns its recovery.
  void _onLocalServerExit(int exitCode) {
    debugLogFailure('localServer.exit', 'exit code $exitCode');
    unawaited(() async {
      await _ensureLocalServer();
      if (multiServerState.activeProfile?.isLocal == true) {
        await checkConnection();
      }
    }());
  }

  @override
  Future<void> loadUsers() async {
    final gen = _serverSeq;
    try {
      // Account management is a hub concern: satellites only have the
      // passwordless `local` owner, so listing them via the node-bound api
      // would show the wrong user table.
      final users = await hubApi.listUsers();
      if (gen != _serverSeq) return;
      _users = users;
      _globalError = '';
    } catch (e) {
      if (gen != _serverSeq) return;
      _globalError = '$e';
    }
    notifyListeners();
  }

  @override
  Future<void> loadSettingsData() async {
    if (multiServerState.activeApi == null) return;
    final futures = <Future<void>>[
      loadCloneRoot(),
      loadWorktreeRoot(),
      loadProjectRoot(),
      refreshProviderVersion(),
      _refreshProviders(),
      loadProviderDrivers().then((_) {}),
      loadTailscaleStatus(),
      loadMachines(),
      loadMcpServers(),
      loadPlugins(),
      refreshFederationNodes(),
      refreshMachineSharing(),
      refreshComputerUse(),
    ];
    if (isOwner) {
      futures.add(loadGitConnections());
      futures.add(loadUsers());
    }
    await Future.wait(futures);
  }

  @override
  Future<bool> createUser({
    required String username,
    required String password,
  }) async {
    final gen = _serverSeq;
    try {
      await hubApi.createUser(username: username, password: password);
      if (gen != _serverSeq) return false;
      _globalError = '';
      await loadUsers();
      return true;
    } catch (e) {
      if (gen != _serverSeq) return false;
      _globalError = '$e';
      notifyListeners();
      return false;
    }
  }

  @override
  Future<void> setUserDisabled(int id, bool disabled) async {
    final gen = _serverSeq;
    try {
      await hubApi.setUserDisabled(id, disabled);
      if (gen != _serverSeq) return;
      _globalError = '';
      await loadUsers();
    } catch (e) {
      if (gen != _serverSeq) return;
      _globalError = '$e';
      notifyListeners();
    }
  }

  /// Change the signed-in account's password. On success the server has
  /// revoked every session, so the user is logged out to sign in again.
  /// Returns an error string on failure.
  @override
  Future<String?> changePassword(String current, String newPassword) async {
    try {
      await hubApi.changePassword(
        currentPassword: current,
        newPassword: newPassword,
      );
    } catch (e) {
      return '$e';
    }
    await logout(force: true);
    return null;
  }

  /// Owner path: reset another account's password. Returns an error string
  /// on failure.
  @override
  Future<String?> resetUserPassword(int id, String password) async {
    try {
      await hubApi.resetUserPassword(id, password);
      return null;
    } catch (e) {
      return '$e';
    }
  }

  @override
  Future<void> logout({bool force = false}) async {
    // A switch or removal is already tearing the connection down; forcing
    // still proceeds because a revoked session must finish signing out.
    if (_switchingServer && !force) return;
    if (!force && hasDirtyEditorTabs) {
      _globalError = appL10n.editorUnsavedSignOut;
      notifyListeners();
      return;
    }
    // A forced logout may run while a switch owns the flag; only clear it
    // when this call set it so the in-flight teardown keeps its lock.
    final ownsSwitchLock = !_switchingServer;
    if (ownsSwitchLock) _switchingServer = true;
    // Snapshot the account to sign out before the awaits below: a switch in
    // flight can move activeServerId, and reading it later would delete the
    // profile the user just switched to.
    final logoutServerId = multiServerState.activeServerId;
    final logoutIsLocal = multiServerState.activeProfile?.isLocal ?? false;
    try {
      stopHealthChecks();
      stopGitRefresh();
      for (final store in _threadStores.values) {
        store.dispose();
      }
      _threadStores.clear();
      _visibleThreadIds.clear();
      _setActiveStore(null);
      // Kill terminals while the old connection is still authenticated —
      // after logout/server removal the kills would be rejected. Same for
      // the push subscription: the logged-out browser should not keep
      // receiving this account's notifications.
      await terminalStore.clear();
      browserPanelStore.clear();
      await _teardownPushSubscription();
      try {
        await hubApi.logout();
      } catch (_) {}
      // Sign-out removes the server profile so no stale unauthenticated
      // connection is left behind. On web the implicit same-origin profile is
      // kept since it is recreated from the registry anyway. The bundled local
      // profile is kept too: it has no credentials to sign out of.
      final activeId = logoutServerId;
      final isLocal = logoutIsLocal;
      if (!kIsWeb && activeId != null && !isLocal) {
        await _removeServerImpl(activeId, discardDirtyTabs: true);
      } else if (isLocal) {
        // Nothing to sign out of; just drop the in-memory state and reload.
        await _resetServerState();
        await _loadUserAndData();
      } else {
        final setupStatus = _setupStatus;
        await multiServerState.clearActiveToken();
        await _resetServerState();
        if (kIsWeb) {
          _authRequired = true;
          await _restoreLoginSetupStatus(setupStatus);
        }
      }
      _settingsTopicIndex = 0;
      _userMenuOpen = false;
      _view = AppView.app;
      notifyListeners();
    } finally {
      if (ownsSwitchLock) _switchingServer = false;
    }
  }

  @override
  Future<void> switchServer(String serverId) async {
    if (_switchingServer) return;
    if (hasDirtyEditorTabs) {
      _globalError = appL10n.editorUnsavedSwitch;
      notifyListeners();
      return;
    }
    _switchingServer = true;
    stopHealthChecks();
    stopGitRefresh();
    try {
      if (hasDirtyEditorTabs) {
        _globalError = appL10n.editorUnsavedSwitch;
        startHealthChecks();
        startGitRefresh();
        notifyListeners();
        return;
      }
      // Terminals belong to the current server — kill them before the
      // active connection changes underneath us. Same for the push
      // subscription: it must be removed while the old server is still
      // authenticated, or it keeps pushing this account's events.
      await terminalStore.clear();
      browserPanelStore.clear();
      await _teardownPushSubscription();
      if (hasDirtyEditorTabs) {
        _globalError = appL10n.editorUnsavedSwitch;
        startHealthChecks();
        startGitRefresh();
        unawaited(_syncPushSubscription());
        notifyListeners();
        return;
      }
      final ok = await multiServerState.setActiveServer(serverId);
      if (!ok) throw StateError('server not found');
      // The bundled server may have died while a remote profile was active;
      // bring it back before the stored (possibly stale) endpoint is used.
      if (multiServerState.activeProfile?.isLocal == true) {
        await _ensureLocalServer();
      }
      await _resetServerState();
      // Refresh the Tailscale card for the new server even if the rest of
      // the user data load fails below.
      unawaited(loadTailscaleStatus());
      await _loadUserDataWhenReachable();
    } catch (e) {
      _globalError = '$e';
      // Keep retrying every server, not just the bundled one: a dead remote
      // must come back on its own once it answers the probe again.
      startHealthChecks();
      startGitRefresh();
      notifyListeners();
    } finally {
      _switchingServer = false;
    }
  }

  @override
  Future<void> removeServer(String serverId) async {
    if (_switchingServer) return;
    // The bundled profile refuses removal; nothing to tear down.
    if (multiServerState.profileById(serverId)?.isLocal == true) return;
    if (multiServerState.activeServerId == serverId && hasDirtyEditorTabs) {
      _globalError = appL10n.editorUnsavedRemoveServer;
      notifyListeners();
      return;
    }
    await _removeServerImpl(serverId);
  }

  Future<void> _removeServerImpl(
    String serverId, {
    bool discardDirtyTabs = false,
  }) async {
    // A forced logout can call this while a switch owns the flag; only
    // release it in the finally when this call took it.
    final ownsSwitchLock = !_switchingServer;
    if (ownsSwitchLock) _switchingServer = true;
    try {
      final wasActive = multiServerState.activeServerId == serverId;
      if (wasActive) {
        stopHealthChecks();
        stopGitRefresh();
        if (!discardDirtyTabs && hasDirtyEditorTabs) {
          _globalError = appL10n.editorUnsavedRemoveServer;
          startHealthChecks();
          startGitRefresh();
          notifyListeners();
          return;
        }
        await terminalStore.clear();
        browserPanelStore.clear();
        await _teardownPushSubscription();
        if (!discardDirtyTabs && hasDirtyEditorTabs) {
          _globalError = appL10n.editorUnsavedRemoveServer;
          startHealthChecks();
          startGitRefresh();
          unawaited(_syncPushSubscription());
          notifyListeners();
          return;
        }
      }
      await multiServerState.removeServer(serverId);
      if (wasActive) {
        await _resetServerState();
        unawaited(loadTailscaleStatus());
        if (multiServerState.activeProfile?.isLocal == true) {
          await _ensureLocalServer();
        }
        if (multiServerState.activeApi != null) {
          await _loadUserDataWhenReachable();
        } else {
          if (multiServerState.activeProfile?.isLocal == true) {
            startHealthChecks();
          }
          _view = AppView.app;
          notifyListeners();
        }
      }
    } catch (e) {
      _globalError = '$e';
      startHealthChecks();
      startGitRefresh();
      notifyListeners();
    } finally {
      if (ownsSwitchLock) _switchingServer = false;
    }
  }

  @override
  Future<void> saveProvider({
    String? providerId,
    String? providerCommand,
    Map<String, String>? providerCommands,
  }) async {
    final user = _user;
    if (user == null) return;
    final gen = _serverSeq;
    try {
      // Provider commands are owner-only; non-owners omit them so a
      // provider switch is not rejected.
      final commands = user.isOwner;
      final updated = await api.updateMe(
        providerId: providerId ?? user.providerId,
        providerCommand: commands ? providerCommand : null,
        providerCommands: commands ? providerCommands : null,
      );
      if (gen != _serverSeq) return;
      _user = updated;
      if (providerId != null && providerId != user.providerId) {
        // The global composer selection followed the old default provider;
        // reset it so new threads start on the new provider's catalog.
        _selectedProvider = '';
        _selectedModel = '';
        _modelsProvider = '';
        _modelsNode = '';
        _models = [];
        await _saveSelectedProvider('');
        await _saveSelectedModel('');
        await ensureModelsFor(updated.providerId);
      }
      _globalError = '';
      // The installed version and the availability probe both depend on the
      // provider command, so re-check them whenever the saved config changes.
      final touched = <String>{
        if (providerId != null || providerCommand != null)
          providerId ?? user.providerId,
        ...?providerCommands?.keys,
      };
      for (final id in touched) {
        unawaited(refreshProviderVersion(providerId: id));
      }
      unawaited(_refreshProviders());
    } catch (e) {
      if (gen != _serverSeq) return;
      _globalError = '$e';
    }
    notifyListeners();
  }

  @override
  Future<void> setDefaultThreadEnvMode(String mode) async {
    if (mode != 'local' && mode != 'worktree') return;
    final user = _user;
    if (user == null ||
        !user.supportsDefaultThreadEnvMode ||
        user.defaultThreadEnvMode == mode) {
      return;
    }
    final gen = _serverSeq;
    try {
      final updated = await api.updateMe(defaultThreadEnvMode: mode);
      if (gen != _serverSeq) return;
      _user = updated;
      _globalError = '';
    } catch (e) {
      if (gen != _serverSeq) return;
      _globalError = '$e';
    }
    notifyListeners();
  }

  @override
  Future<void> setIsolatedWorkspacesEnabled(bool enabled) async {
    final user = _user;
    if (user == null ||
        !user.supportsIsolatedWorkspaces ||
        user.isolatedWorkspacesEnabled == enabled) {
      return;
    }
    final gen = _serverSeq;
    try {
      final updated = await api.updateMe(isolatedWorkspacesEnabled: enabled);
      if (gen != _serverSeq) return;
      _user = updated;
      _globalError = '';
    } catch (e) {
      if (gen != _serverSeq) return;
      _globalError = '$e';
    }
    notifyListeners();
  }

  @override
  Future<void> setDefaultThreadIsolation(String isolation) async {
    if (isolation != 'host' && isolation != 'isolated') return;
    final user = _user;
    if (user == null ||
        !user.supportsIsolatedWorkspaces ||
        !user.isolatedWorkspacesEnabled ||
        user.defaultThreadIsolation == isolation) {
      return;
    }
    final gen = _serverSeq;
    try {
      final updated = await api.updateMe(defaultThreadIsolation: isolation);
      if (gen != _serverSeq) return;
      _user = updated;
      _globalError = '';
    } catch (e) {
      if (gen != _serverSeq) return;
      _globalError = '$e';
    }
    notifyListeners();
  }

  /// Refetch the provider list so availability flags follow the last probe —
  /// e.g. after a command edit or a successful health check.
  Future<void> _refreshProviders() async {
    try {
      final providers = await api.listProviders();
      _rememberProviders('', providers);
    } catch (_) {
      // Keep the last known list on failure.
    }
  }

  /// Save the CLI command for a single provider without changing the
  /// user's default provider.
  @override
  Future<void> saveProviderCommand(String providerId, String command) async {
    final user = _user;
    if (user == null) return;
    await saveProvider(
      providerId: user.providerId,
      providerCommand: providerId == user.providerId
          ? command
          : user.providerCommand,
      providerCommands: {providerId: command},
    );
  }

  void _invalidateProviderInstanceCaches(String id) {
    _modelsByProvider.removeWhere((key, _) => key.startsWith('$id@'));
    _modelsFetchedAt.removeWhere((key, _) => key.startsWith('$id@'));
    _modelsInflight.removeWhere((key, _) => key.startsWith('$id@'));
    if (_modelsProvider == id) {
      _models = [];
      _modelsProvider = '';
      _modelsNode = '';
    }
    _providerVersions.remove(id);
  }

  @override
  Future<ProviderInfo?> createProviderInstance({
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
    final gen = _serverSeq;
    try {
      final created = await api.createProviderInstance(
        driver: driver,
        displayName: displayName,
        commandPath: commandPath,
        commandArgs: commandArgs,
        environment: environment,
        customModels: customModels,
        enabled: enabled,
        icon: icon,
        accentColor: accentColor,
      );
      if (gen != _serverSeq) return null;
      _globalError = '';
      await _refreshProviders();
      return created;
    } catch (e) {
      if (gen == _serverSeq) {
        _globalError = '$e';
        notifyListeners();
      }
      return null;
    }
  }

  @override
  Future<bool> updateProviderInstance(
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
    final gen = _serverSeq;
    try {
      await api.updateProviderInstance(
        id,
        displayName: displayName,
        enabled: enabled,
        commandPath: commandPath,
        commandArgs: commandArgs,
        environment: environment,
        customModels: customModels,
        icon: icon,
        accentColor: accentColor,
      );
      if (gen != _serverSeq) return false;
      _globalError = '';
      _invalidateProviderInstanceCaches(id);
      await _refreshProviders();
      unawaited(refreshProviderVersion(providerId: id));
      return true;
    } catch (e) {
      if (gen == _serverSeq) {
        _globalError = '$e';
        notifyListeners();
      }
      return false;
    }
  }

  @override
  Future<bool> deleteProviderInstance(String id) async {
    final gen = _serverSeq;
    try {
      await api.deleteProviderInstance(id);
      if (gen != _serverSeq) return false;
      _globalError = '';
      _invalidateProviderInstanceCaches(id);
      await _refreshProviders();
      return true;
    } catch (e) {
      if (gen == _serverSeq) {
        _globalError = '$e';
        notifyListeners();
      }
      return false;
    }
  }

  @override
  Future<void> testProviderInstance(String id) async {
    final gen = _serverSeq;
    try {
      await api.testProviderInstance(id);
      if (gen != _serverSeq) return;
      _globalError = '';
      unawaited(_refreshProviders());
      notifyListeners();
    } catch (e) {
      if (gen == _serverSeq) {
        _globalError = '$e';
        notifyListeners();
      }
      rethrow;
    }
  }

  @override
  Future<ProviderInstanceProbe?> probeProviderInstance(String id) async {
    final gen = _serverSeq;
    try {
      final probe = await api.probeProviderInstance(id);
      if (gen != _serverSeq) return null;
      _globalError = '';
      unawaited(_refreshProviders());
      return probe;
    } catch (e) {
      if (gen == _serverSeq) {
        _globalError = '$e';
        notifyListeners();
      }
      return null;
    }
  }

  @override
  Future<void> testProvider({
    required String providerId,
    required String command,
  }) async {
    final gen = _serverSeq;
    try {
      await api.testProvider(providerId: providerId, command: command);
      if (gen != _serverSeq) return;
      _globalError = '';
      // A passing health check means the binary answers; refresh the
      // availability flags without waiting for the server-side TTL.
      unawaited(_refreshProviders());
      notifyListeners();
    } catch (e) {
      if (gen == _serverSeq) {
        _globalError = '$e';
        notifyListeners();
      }
      rethrow;
    }
  }

  // The backend accepts either the account password or a current TOTP code
  // as proof for enrollment changes. Codes are exactly 6 digits; passwords
  // are at least 12 chars, so the shape decides which field to send.
  static ({String? password, String? code}) _totpProof(String proof) {
    final p = proof.trim();
    return RegExp(r'^\d{6}$').hasMatch(p)
        ? (password: null, code: p)
        : (password: p, code: null);
  }

  @override
  Future<void> openTotpSetup(String proof) async {
    final gen = _serverSeq;
    try {
      // TOTP guards the hub login, not the satellite's `local` account.
      final res = await hubApi.totpSetup(
        password: _totpProof(proof).password,
        code: _totpProof(proof).code,
      );
      if (gen != _serverSeq) return;
      _totpSecret = res.secret;
      _dialog = DialogKind.totpSetup;
      _userMenuOpen = false;
      notifyListeners();
    } catch (e) {
      if (gen != _serverSeq) return;
      _globalError = '$e';
      notifyListeners();
    }
  }

  @override
  Future<void> verifyTotp(String code) async {
    final gen = _serverSeq;
    try {
      await hubApi.totpVerify(code);
      if (gen != _serverSeq) return;
      _dialog = DialogKind.none;
      _user = await api.me();
      _globalError = '';
      notifyListeners();
    } catch (e) {
      if (gen != _serverSeq) return;
      _globalError = '$e';
      notifyListeners();
    }
  }

  @override
  Future<void> disableTotp(String proof) async {
    final gen = _serverSeq;
    try {
      await hubApi.totpDisable(
        password: _totpProof(proof).password,
        code: _totpProof(proof).code,
      );
      if (gen != _serverSeq) return;
      _user = await api.me();
      _globalError = '';
      notifyListeners();
    } catch (e) {
      if (gen != _serverSeq) return;
      _globalError = '$e';
      notifyListeners();
    }
  }

  @override
  Future<void> _loadUserAndData({Future<User>? userLoad}) async {
    final serverId = multiServerState.activeServerId;
    final seq = _serverSeq;
    bool stale() =>
        _isDisposed ||
        seq != _serverSeq ||
        multiServerState.activeServerId != serverId;
    final active = multiServerState.activeApi;
    final setupLoad = userLoad == null && active != null
        ? active
              .setupStatus()
              .then<SetupStatus?>((status) => status)
              .catchError((_) => null)
        : null;
    final user = await (userLoad ?? api.me());
    // The load can outlive the server switch that spawned it; a stale
    // completion must not write the old server's user over the new state.
    if (stale()) return;
    _user = user;
    _authRequired = false;
    notifyListeners();
    if (setupLoad != null) {
      final setupStatus = await setupLoad;
      if (stale()) return;
      if (setupStatus == null) {
        await _refreshSetupStatus();
      } else {
        _setupStatus = setupStatus;
      }
    } else if (_setupStatus == null) {
      await _refreshSetupStatus();
    }
    if (stale()) return;
    if ((_setupStatus?.setupRequired ?? false) && user.isOwner) {
      _dialog = DialogKind.setup;
    }
    final composerSelections = _loadComposerSelections();
    unawaited(composerSelections.then((_) => _loadModelsAndProviders()));
    await Future.wait([
      _loadPlanOverlayState(),
      composerSelections,
      loadProjects(),
    ]);
    if (stale()) return;
    if (_projects.isNotEmpty) {
      await selectProject(_projects.first.id);
    } else {
      await selectAllProjects();
    }
    _view = AppView.app;
    notifyListeners();
    startHealthChecks();
    startGitRefresh();
    _ensureRunEvents();
    // Re-register the browser push endpoint for this server+user and, on a
    // push-notification cold start, jump straight to the tapped thread.
    unawaited(_syncPushSubscription());
    final deepLinkThread = _notifications.initialThreadId();
    if (deepLinkThread != null) {
      unawaited(openThread(deepLinkThread));
    }
    // Machines power the composer's `@` picker; warm the cache so it is
    // ready without visiting settings first.
    unawaited(loadMachines());
    unawaited(refreshFederationNodes());
  }

  @override
  Future<void> _resetServerState() async {
    // Bump first: every guarded async load from the old server notices the
    // generation change and stops writing before the fields clear.
    _serverSeq++;
    _stopRunEvents();
    _computerUseEnabled = null;
    _computerUseBusy = false;
    _user = null;
    _users = [];
    _setupStatus = null;
    _projects = [];
    _projectsOffset = 0;
    _projectsHasMore = true;
    _loadingMoreProjects = false;
    _projectsListSeq++;
    _allProjectsLoad = null;
    _projectGroups = [];
    _selectedProjectGroupId = kUncategorizedProjectGroupId;
    _groupAssignProjectId = null;
    _renameProjectGroupId = null;
    _projectGroupsUnsupported = false;
    _newGroupFromManage = false;
    _threads = [];
    _userThreadsOffset = 0;
    _userThreadsHasMore = true;
    _loadingMoreUserThreads = false;
    _userThreadsResetPending = false;
    _threadOpening = false;
    _projectThreadOffsets.clear();
    _projectThreadsHasMore.clear();
    _loadingMoreProjectThreads.clear();
    _projectThreadsResetPending.clear();
    _filesTreeRoot = FileTreeNode.root();
    _filesScopeKey = null;
    _filesScopeThreadId = null;
    _filesScopeProjectId = null;
    _filesPanelOpen = false;
    _sidebarOpen = false;
    _filesError = '';
    _gitPanelOpen = false;
    _reviewPanelOpen = false;
    _gitPanelChanges = null;
    _gitPanelRepoInfo = null;
    _gitPanelLoading = false;
    _gitActionBusy = false;
    _gitPanelUnsupported = false;
    _gitPanelError = '';
    _gitPanelScopeKey = null;
    _gitPanelThreadId = null;
    _gitPanelProjectId = null;
    // Invalidate any in-flight panel load so its result cannot write stale
    // state from the old server back into the reset fields.
    _gitPanelSeq++;
    _gitPanelSnapshots.clear();
    _mergeRequestDetailCache.clear();
    _activeProjectId = null;
    _activeThreadId = null;
    // Open editor tabs hold content from the old target; leaving them would
    // let a save land on the new machine under a reused path.
    closeAllEditorTabs();
    for (final store in _threadStores.values) {
      store.dispose();
    }
    _threadStores.clear();
    _visibleThreadIds.clear();
    _setActiveStore(null);
    await terminalStore.clear();
    browserPanelStore.clear();
    _gitRepoInfo.clear();
    _gitBranches.clear();
    _gitWorktrees.clear();
    _gitConnections = [];
    _bumpGitConnections();
    _cloneRoot = null;
    _worktreeRoot = null;
    _projectRoot = null;
    _cloneRepoSeq++;
    _cloningRepo = false;
    _cloneRepoResult = null;
    _loadingGitConnections = false;
    _loadingCloneRoot = false;
    _loadingWorktreeRoot = false;
    _loadingProjectRoot = false;
    _totpSecret = '';
    _skills = [];
    _skillsThreadId = null;
    _skillsSeq++;
    _threadRunStatuses.clear();
    _threadRunAttention.clear();
    _tailscaleInfo = null;
    _tailscaleBusy = false;
    // Invalidate in-flight status loads so a slow response from the old
    // server cannot write back over the reset state.
    _tailscaleSeq++;
    _machines = [];
    _machinesSeq++;
    // MCP servers carry credentials and must not leak into the next
    // server's settings.
    _mcpServers = [];
    _mcpSeq++;
    _plugins = [];
    _pluginsSeq++;
    // The node list belongs to the previous hub.
    _federationNodes = [];
    _federationSelfName = '';
    _federationSupported = false;
    _federationSeq++;
    _linkedMergeRequest = null;
    _composerText = '';
    _composerTextThreadId = null;
    _attachments = [];
    _pathRefs = [];
    _threadReferences = [];
    _gitReferences = [];
    _machineReferences = [];
    _selectedModel = '';
    _selectedPermission = 'normal';
    _selectedProvider = '';
    _favoriteModelKeys.clear();
    _favoriteModelsWrite = Future.value();
    _modelsProvider = '';
    _modelsNode = '';
    _models = [];
    _modelsByProvider.clear();
    _modelsFetchedAt.clear();
    _modelsInflight.clear();
    _clearCachedProviders();
    _providerDrivers = [];
    ++_modelsRequestSeq;
    await _saveSelectedProvider('');
    await _saveSelectedModel('');
    await _saveSelectedPermission('');
    _providerVersions.clear();
    _runningThreadIds.clear();
    _connectionStatus = ConnectionStatus.checking;
    _serverVersion = null;
    _page = MainPage.threads;
    _dialog = DialogKind.none;
    _globalErrors.clear();
  }

  static String _serverLabel(String url) {
    try {
      return Uri.parse(url).host;
    } catch (_) {
      return url;
    }
  }

  /// Only 401 means the credential itself was rejected; a 403 is a real
  /// forbidden (CSRF, a non-owner route, an owner-gated proxy call) and
  /// must surface as an error rather than bounce the user to login.
  bool _isUnauthenticated(ApiException e) => e.statusCode == 401;

  @override
  bool _checkAuthFailure(Object e) {
    if (e is! ApiException || e.statusCode != 401) return false;
    unawaited(_routeToLogin());
    return true;
  }

  @override
  Future<void> _routeToLogin() async {
    if (kIsWeb) {
      _authRequired = true;
      notifyListeners();
    }
    final setupStatus = _setupStatus;
    await multiServerState.clearActiveToken();
    await _resetServerState();
    await _restoreLoginSetupStatus(setupStatus);
    if (multiServerState.activeProfile?.isLocal == true) {
      startHealthChecks();
    }
    _view = AppView.app;
    notifyListeners();
  }
}
