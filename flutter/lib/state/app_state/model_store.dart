part of 'package:devinorium_frontend/state/app_state.dart';

const _selectedProviderKey = 'devinorium_selected_provider';
const _unavailableProviderRefresh = Duration(seconds: 3);

/// How long a model catalog stays cached before it is refreshed. Providers
/// such as opencode read new models from their own config while devinorium is
/// running, so a catalog cached forever would never show them.
const _modelCatalogRefresh = Duration(seconds: 15);
const _selectedModelKey = 'devinorium_selected_model';
const _selectedReasoningKey = 'devinorium_selected_reasoning';
const _selectedPermissionKey = 'devinorium_selected_permission';
const _favoriteModelsKey = 'devinorium_favorite_models';
const _knownPermissionModes = {...permissionModeIds};

mixin ModelStore on AppStateBase {
  @override
  List<ModelInfo> _models = [];
  @override
  List<ProviderInfo> _providers = [];
  @override
  List<ProviderDriverInfo> _providerDrivers = [];

  /// Installed/latest version per provider id. Revisited on settings open
  /// and whenever a provider command changes.
  @override
  final Map<String, ProviderVersion> _providerVersions = {};
  @override
  String _selectedModel = '';
  @override
  String _selectedReasoning = '';
  @override
  String _selectedPermission = 'normal';
  @override
  String _selectedProvider = '';
  @override
  /// Cache key of the catalog currently held in `_models`: provider id
  /// plus the node the catalog came from ('' = this server).
  String _modelsProvider = '';
  @override
  String _modelsNode = '';
  String _catalogKey(String providerId, String? nodeId) =>
      '$providerId@${nodeId ?? ''}';
  String get _modelsCatalogKey => '$_modelsProvider@$_modelsNode';
  @override
  int _modelsRequestSeq = 0;

  /// In-memory model catalog per provider. Tapping through providers in the
  /// model switch does not refetch a provider once it is in here.
  @override
  final Map<String, List<ModelInfo>> _modelsByProvider = {};
  @override
  final Map<String, DateTime> _modelsFetchedAt = {};
  @override
  final Map<String, Future<List<ModelInfo>>> _modelsInflight = {};
  @override
  final Map<String, List<ProviderInfo>> _providersByMachine = {};
  final Map<String, DateTime> _providersFetchedAt = {};
  String _providersMachine = '';
  int _providersRequestSeq = 0;
  @override
  final Set<String> _favoriteModelKeys = {};
  Future<void> _favoriteModelsWrite = Future.value();
  @override
  List<ModelInfo> get models => _models;
  @override
  List<ProviderInfo> get providers => _providers;
  @override
  List<ProviderDriverInfo> get providerDrivers => _providerDrivers;

  @override
  Future<List<ProviderDriverInfo>> loadProviderDrivers() async {
    if (_providerDrivers.isNotEmpty) return _providerDrivers;
    try {
      _providerDrivers = await api.listProviderDrivers();
      notifyListeners();
    } catch (_) {}
    return _providerDrivers;
  }

  @override
  ProviderVersion? providerVersionFor(String providerId) =>
      _providerVersions[providerId];

  String _favoriteKey(String providerId, String modelId) =>
      '$providerId:$modelId';

  @override
  bool get hasFavoriteModels => _favoriteModelKeys.isNotEmpty;

  @override
  bool isFavoriteModel(String providerId, String modelId) =>
      _favoriteModelKeys.contains(_favoriteKey(providerId, modelId));

  @override
  void toggleFavoriteModel(String providerId, String modelId) {
    final key = _favoriteKey(providerId, modelId);
    if (!_favoriteModelKeys.remove(key)) {
      _favoriteModelKeys.add(key);
    }
    _queueFavoriteModelsSave();
    notifyListeners();
  }

  void _queueFavoriteModelsSave() {
    final keys = _favoriteModelKeys.toList()..sort();
    final service = api;
    final serverBacked = _user?.supportsFavoriteModels ?? false;
    final gen = _serverSeq;
    _favoriteModelsWrite = _favoriteModelsWrite.then(
      (_) => _saveFavoriteModels(keys, service, serverBacked, gen),
    );
    unawaited(_favoriteModelsWrite);
  }

  Future<void> _saveFavoriteModels(
    List<String> keys,
    ApiService service,
    bool serverBacked,
    int gen,
  ) async {
    try {
      if (serverBacked) {
        final updated = await service.updateMe(favoriteModels: keys);
        final user = _user;
        if (gen == _serverSeq && user != null) {
          _user = user.copyWith(favoriteModels: updated.favoriteModels);
        }
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_favoriteModelsKey, keys);
    } catch (_) {}
  }

  @override
  List<ModelInfo> modelsForProvider(String providerId) {
    final nodeId = _activeProjectNodeId;
    final key = _catalogKey(providerId, nodeId);
    if (_modelsCatalogKey == key) return _models;
    final selected = _activeStore?.selectedProvider ?? _selectedProvider;
    if (providerId == selected) return _models;
    final cached = _modelsByProvider[key];
    if (cached != null) return cached;
    return const [];
  }

  @override
  void _rememberProviders(String machine, List<ProviderInfo> providers) {
    _providersByMachine[machine] = providers;
    _providersFetchedAt[machine] = clock.now();
    _providers = providers;
    _providersMachine = machine;
    notifyListeners();
  }

  @override
  void _clearCachedProviders() {
    _providersByMachine.clear();
    _providersFetchedAt.clear();
    _providers = [];
    _providersMachine = '';
  }

  @override
  Future<void> _ensureProvidersForMachine(
    String? nodeId, {
    bool force = false,
  }) async {
    final machine = nodeId ?? '';
    final cached = _providersByMachine[machine];
    if (cached != null && !force && !_unavailableListIsStale(machine, cached)) {
      if (_providersMachine == machine) return;
      _providers = List.of(cached);
      _providersMachine = machine;
      notifyListeners();
      return;
    }
    final seq = ++_providersRequestSeq;
    try {
      final providers = await api.listProviders(
        nodeId: machine.isEmpty ? null : machine,
      );
      if (seq != _providersRequestSeq || _isDisposed) return;
      _providersByMachine[machine] = providers;
      _providersFetchedAt[machine] = clock.now();
      if ((_activeProjectNodeId ?? '') == machine) {
        _providers = providers;
        _providersMachine = machine;
        notifyListeners();
      }
    } catch (_) {}
  }

  bool _unavailableListIsStale(String machine, List<ProviderInfo> providers) {
    if (!providers.any(
      (provider) => provider.enabled && !provider.isAvailable,
    )) {
      return false;
    }
    final fetched = _providersFetchedAt[machine];
    if (fetched == null) return true;
    return clock.now().difference(fetched) >= _unavailableProviderRefresh;
  }

  bool _providerIsBlocked(String id) {
    for (final provider in _providers) {
      if (provider.id == id && !provider.isAvailable) return true;
    }
    return false;
  }

  bool _catalogIsStale(String key) {
    final fetched = _modelsFetchedAt[key];
    if (fetched == null) return true;
    return clock.now().difference(fetched) >= _modelCatalogRefresh;
  }

  /// Fetch one provider's catalog, sharing an in-flight request so the
  /// picker's `ensureModelsFor` and `preloadModelCatalogs` do not duplicate it.
  Future<List<ModelInfo>> _fetchModels(
    String providerId,
    String? nodeId,
    String key,
  ) {
    final existing = _modelsInflight[key];
    if (existing != null) return existing;
    final future = api
        .listModels(provider: providerId, nodeId: nodeId)
        .whenComplete(() {
          _modelsInflight.remove(key);
        });
    _modelsInflight[key] = future;
    return future;
  }

  @override
  Future<void> preloadModelCatalogs() async {
    final nodeId = _activeProjectNodeId;
    await _ensureProvidersForMachine(nodeId);
    final generation = _serverSeq;
    final requests = <Future<MapEntry<String, List<ModelInfo>>?>>[];
    for (final provider in _providers) {
      if (!provider.enabled) continue;
      if (nodeId == null && !provider.isAvailable) continue;
      final key = _catalogKey(provider.id, nodeId);
      final hasCached =
          _modelsByProvider.containsKey(key) ||
          (_modelsCatalogKey == key && _models.isNotEmpty);
      if (hasCached && !_catalogIsStale(key)) {
        continue;
      }
      requests.add(() async {
        try {
          final models = await _fetchModels(provider.id, nodeId, key);
          return MapEntry(key, models);
        } catch (_) {
          return null;
        }
      }());
    }
    if (requests.isEmpty) return;
    final results = await Future.wait(requests);
    if (generation != _serverSeq || _isDisposed) return;
    var changed = false;
    for (final result in results) {
      if (result == null) continue;
      if (_modelsByProvider.containsKey(result.key) &&
          !_catalogIsStale(result.key)) {
        continue;
      }
      _modelsByProvider[result.key] = result.value;
      _modelsFetchedAt[result.key] = clock.now();
      changed = true;
    }
    if (changed) {
      final active = _modelsByProvider[_modelsCatalogKey];
      if (active != null) {
        _models = List.of(active);
        _revalidateSelectedModel();
        _revalidateSelectedReasoning();
      }
      notifyListeners();
    }
  }

  /// Refresh the cached version info for one provider, or for every known
  /// provider when [providerId] is null. Failures keep the last known value
  /// so the row stays unchanged rather than flashing to an unknown state.
  @override
  Future<void> refreshProviderVersion({String? providerId}) async {
    final gen = _serverSeq;
    final ids = providerId != null && providerId.isNotEmpty
        ? [providerId]
        : [for (final p in _providers) p.id];
    if (ids.isEmpty) {
      // The provider list has not loaded yet; without a query param the
      // endpoint reports the user's configured provider.
      try {
        final v = await api.providerVersion();
        if (gen != _serverSeq) return;
        if (v.providerId.isNotEmpty) {
          _providerVersions[v.providerId] = v;
          notifyListeners();
        }
      } catch (_) {}
      return;
    }
    final found = <String, ProviderVersion>{};
    await Future.wait(
      ids.map((id) async {
        try {
          found[id] = await api.providerVersion(provider: id);
        } catch (_) {}
      }),
    );
    if (gen != _serverSeq) return;
    _providerVersions.addAll(found);
    notifyListeners();
  }

  @override
  String get selectedModel => _activeStore?.selectedModel ?? _selectedModel;
  @override
  String get selectedReasoning =>
      _activeStore?.selectedReasoning ?? _selectedReasoning;
  @override
  String get selectedPermission =>
      _activeStore?.selectedPermission ?? _selectedPermission;

  @override
  String get selectedIsolation {
    final store = _activeStore;
    if (store != null) return store.selectedIsolation;
    final user = _user;
    if (user != null &&
        user.supportsIsolatedWorkspaces &&
        user.isolatedWorkspacesEnabled) {
      final mode = user.defaultThreadIsolation;
      if (mode == 'host' || mode == 'isolated') return mode;
    }
    return 'host';
  }

  @override
  String get defaultPermission => _selectedPermission;
  @override
  String get selectedProvider {
    final storeProvider = _activeStore?.selectedProvider;
    if (storeProvider != null && storeProvider.isNotEmpty) {
      return storeProvider;
    }
    if (_selectedProvider.isNotEmpty) return _selectedProvider;
    return _user?.providerId ?? 'devin-cli';
  }

  @override
  void setSelectedModel(String m, {ThreadStore? threadStore}) {
    final store = threadStore ?? _activeStore;
    if (store != null) {
      store.selectedModel = m;
    }
    _selectedModel = m;
    _revalidateSelectedReasoning(threadStore: threadStore);
    unawaited(_saveSelectedModel(m));
    unawaited(_saveSelectedReasoning(selectedReasoning));
    notifyListeners();
  }

  @override
  void setSelectedReasoning(String effort, {ThreadStore? threadStore}) {
    final store = threadStore ?? _activeStore;
    if (store != null) {
      store.selectedReasoning = effort;
    }
    _selectedReasoning = effort;
    unawaited(_saveSelectedReasoning(effort));
    notifyListeners();
  }

  @override
  void setSelectedPermission(String p, {ThreadStore? threadStore}) {
    final store = threadStore ?? _activeStore;
    if (store != null) {
      store.selectedPermission = p;
    }
    _selectedPermission = p;
    unawaited(_saveSelectedPermission(p));
    notifyListeners();
  }

  @override
  void setSelectedIsolation(String isolation, {ThreadStore? threadStore}) {
    if (isolation != 'host' && isolation != 'isolated') return;
    final store = threadStore ?? _activeStore;
    if (store == null || store.selectedIsolation == isolation) return;
    store.selectedIsolation = isolation;
    notifyListeners();
  }

  /// Set the permission mode new threads start with. Unlike
  /// [setSelectedPermission] this does not touch the active thread; each open
  /// thread keeps its own mode. The reverse direction still holds: changing
  /// the composer dropdown on a thread also updates this default, matching how
  /// the model and reasoning selections behave.
  @override
  void setDefaultPermission(String p) {
    if (!_knownPermissionModes.contains(p)) return;
    _selectedPermission = p;
    unawaited(_saveSelectedPermission(p));
    notifyListeners();
  }

  @override
  Future<void> setSelectedProvider(
    String id, {
    ThreadStore? threadStore,
  }) async {
    // A provider known to be missing its CLI cannot be selected. Ids not in
    // the fetched list are allowed so the selection still works before the
    // provider list has loaded. Recheck first: the CLI may have been
    // installed since the last probe.
    if (_providerIsBlocked(id)) {
      await _ensureProvidersForMachine(_activeProjectNodeId);
      if (_providerIsBlocked(id)) return;
    }
    final store = threadStore ?? _activeStore;
    if (store != null) {
      store.selectedProvider = id;
    }
    _selectedProvider = id;
    await ensureModelsFor(id, threadStore: store);
    if (_selectedProvider == id && _modelsProvider == id) {
      if (_models.isNotEmpty) {
        if (!_models.any((m) => m.id == _selectedModel)) {
          _selectedModel = _models.first.id;
          if (store != null) {
            store.selectedModel = _selectedModel;
          }
        }
        _revalidateSelectedReasoning(threadStore: store);
        await _saveSelectedProvider(_selectedProvider);
        await _saveSelectedModel(_selectedModel);
        await _saveSelectedReasoning(selectedReasoning);
      } else {
        _selectedModel = '';
        if (store != null) {
          store.selectedModel = '';
        }
        _revalidateSelectedReasoning(threadStore: store);
        await _saveSelectedProvider(_selectedProvider);
        await _saveSelectedModel('');
        await _saveSelectedReasoning('');
      }
    } else if (_selectedProvider == id) {
      // The provider changed but the catalog is missing or stale; keep the
      // provider choice but drop the model so the next relaunch does not pair
      // this provider with an unrelated model.
      _selectedModel = '';
      if (store != null) {
        store.selectedModel = '';
      }
      _revalidateSelectedReasoning(threadStore: store);
      await _saveSelectedProvider(_selectedProvider);
      await _saveSelectedModel('');
      await _saveSelectedReasoning('');
    }
    notifyListeners();
  }

  /// Load the model catalog for [providerId] when it is not the one currently
  /// held, then drop a selection the provider does not offer. Later calls win:
  /// a stale response for a provider the user already switched away from is
  /// discarded.
  @override
  Future<void> ensureModelsFor(
    String providerId, {
    ThreadStore? threadStore,
  }) async {
    if (providerId.isEmpty) return;

    final nodeId = _activeProjectNodeId;
    await _ensureProvidersForMachine(nodeId);
    for (final p in _providers) {
      if (p.id == providerId && !p.isAvailable) {
        ++_modelsRequestSeq;
        _models = [];
        _modelsProvider = providerId;
        _modelsNode = _activeProjectNodeId ?? '';
        notifyListeners();
        return;
      }
    }

    final key = _catalogKey(providerId, nodeId);
    final cached = _modelsByProvider[key];
    final active = _modelsCatalogKey == key && _models.isNotEmpty;
    if ((cached != null || active) && !_catalogIsStale(key)) {
      ++_modelsRequestSeq;
      _models = List.of(cached ?? _models);
      _modelsProvider = providerId;
      _modelsNode = nodeId ?? '';
      _revalidateSelectedModel(threadStore: threadStore);
      _revalidateSelectedReasoning(threadStore: threadStore);
      notifyListeners();
      return;
    }

    final seq = ++_modelsRequestSeq;
    try {
      final models = await _fetchModels(providerId, nodeId, key);
      if (seq != _modelsRequestSeq) return;
      _modelsByProvider[key] = models;
      _modelsFetchedAt[key] = clock.now();
      _models = models;
      _modelsProvider = providerId;
      _modelsNode = nodeId ?? '';
      _revalidateSelectedModel(threadStore: threadStore);
      _revalidateSelectedReasoning(threadStore: threadStore);
      notifyListeners();
    } catch (_) {
      // Keep the previous list on failure; the provider may be offline.
      if (cached != null && seq == _modelsRequestSeq) {
        _models = List.of(cached);
        _modelsProvider = providerId;
        _modelsNode = nodeId ?? '';
        notifyListeners();
      }
    }
  }

  void _revalidateSelectedModel({ThreadStore? threadStore}) {
    final store = threadStore ?? _activeStore;
    final selected = store?.selectedModel ?? _selectedModel;
    if (_models.isEmpty || _models.any((m) => m.id == selected)) return;
    final fallback = _models.first.id;
    if (store != null) {
      store.selectedModel = fallback;
    } else {
      _selectedModel = fallback;
    }
  }

  /// Keep the selected reasoning effort inside the model's advertised set.
  /// When the model changes or the catalog first loads, a stale value is
  /// replaced by the model's default (or the first supported level).
  void _revalidateSelectedReasoning({ThreadStore? threadStore}) {
    final store = threadStore ?? _activeStore;
    final selectedModel = store?.selectedModel ?? _selectedModel;
    final selectedReasoning = store?.selectedReasoning ?? _selectedReasoning;
    ModelInfo? model;
    for (final m in _models) {
      if (m.id == selectedModel) {
        model = m;
        break;
      }
    }
    final supported = model?.supportedReasoningEfforts ?? const <String>[];
    String next;
    if (supported.isEmpty) {
      next = '';
    } else if (supported.contains(selectedReasoning)) {
      next = selectedReasoning;
    } else {
      final fallback = model?.defaultReasoningEffort ?? '';
      next = supported.contains(fallback) ? fallback : supported.first;
    }
    if (store != null) {
      store.selectedReasoning = next;
    } else {
      _selectedReasoning = next;
    }
  }

  @override
  Future<void> _loadComposerSelections() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final provider = prefs.getString(_selectedProviderKey) ?? '';
      final model = prefs.getString(_selectedModelKey) ?? '';
      final reasoning = prefs.getString(_selectedReasoningKey) ?? '';
      final permission = prefs.getString(_selectedPermissionKey) ?? '';
      final user = _user;
      _favoriteModelKeys
        ..clear()
        ..addAll(
          user?.supportsFavoriteModels == true
              ? user!.favoriteModels
              : prefs.getStringList(_favoriteModelsKey) ?? const [],
        );
      if (provider.isNotEmpty) _selectedProvider = provider;
      if (model.isNotEmpty) _selectedModel = model;
      if (reasoning.isNotEmpty) _selectedReasoning = reasoning;
      if (permission.isNotEmpty && _knownPermissionModes.contains(permission)) {
        _selectedPermission = permission;
      }
    } catch (_) {
      // SharedPreferences may be unavailable in tests; keep the defaults.
    }
  }

  @override
  Future<void> _saveSelectedProvider(String id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (id.isEmpty) {
        await prefs.remove(_selectedProviderKey);
      } else {
        await prefs.setString(_selectedProviderKey, id);
      }
    } catch (_) {}
  }

  @override
  Future<void> _saveSelectedModel(String m) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (m.isEmpty) {
        await prefs.remove(_selectedModelKey);
      } else {
        await prefs.setString(_selectedModelKey, m);
      }
    } catch (_) {}
  }

  @override
  Future<void> _saveSelectedReasoning(String effort) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (effort.isEmpty) {
        await prefs.remove(_selectedReasoningKey);
      } else {
        await prefs.setString(_selectedReasoningKey, effort);
      }
    } catch (_) {}
  }

  @override
  Future<void> _saveSelectedPermission(String p) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (p.isEmpty) {
        await prefs.remove(_selectedPermissionKey);
      } else {
        await prefs.setString(_selectedPermissionKey, p);
      }
    } catch (_) {}
  }

  @override
  Future<void> _loadModelsAndProviders() async {
    final userProvider = _user?.providerId ?? '';
    final seq = ++_modelsRequestSeq;

    try {
      final machine = _activeProjectNodeId ?? '';
      final providers = await api.listProviders(
        nodeId: machine.isEmpty ? null : machine,
      );
      if (seq != _modelsRequestSeq) return;
      _providers = providers;
      _providersMachine = machine;
      _providersByMachine[machine] = providers;
    } catch (_) {
      if (seq != _modelsRequestSeq) return;
      _providers = [];
    }

    ProviderInfo? findProvider(String id) {
      for (final p in _providers) {
        if (p.id == id) return p;
      }
      return null;
    }

    // Same fallback order as t3code's resolveSelectableProviderInstanceEntry:
    // keep the requested provider only while it is usable, then the account
    // default, then the first available one. When nothing is usable the
    // stored selection is retained so the picker can show it greyed out.
    final selected = findProvider(_selectedProvider);
    final userDefault = findProvider(userProvider);
    ProviderInfo? firstAvailable;
    for (final p in _providers) {
      if (p.isAvailable) {
        firstAvailable = p;
        break;
      }
    }
    final String effectiveProvider;
    if (selected != null && selected.isAvailable) {
      effectiveProvider = selected.id;
    } else if (userDefault != null && userDefault.isAvailable) {
      effectiveProvider = userDefault.id;
    } else if (firstAvailable != null) {
      effectiveProvider = firstAvailable.id;
    } else {
      effectiveProvider =
          selected?.id ?? (_providers.isNotEmpty ? _providers.first.id : '');
    }

    final effectiveEntry = findProvider(effectiveProvider);
    final nodeId = _activeProjectNodeId;
    final key = _catalogKey(effectiveProvider, nodeId);
    if (effectiveProvider.isEmpty ||
        (effectiveEntry != null && !effectiveEntry.isAvailable)) {
      // A provider whose CLI is missing has no catalog to list; skip the
      // request rather than making the backend spawn a binary that is not
      // there.
      _models = [];
      _modelsProvider = '';
      _modelsNode = '';
    } else if (_modelsCatalogKey == key &&
        _models.isNotEmpty &&
        !_catalogIsStale(key)) {
      _revalidateSelectedModel();
    } else {
      try {
        final models = await _fetchModels(effectiveProvider, nodeId, key);
        if (seq != _modelsRequestSeq) return;
        _modelsByProvider[key] = models;
        _modelsFetchedAt[key] = clock.now();
        _models = models;
        _modelsProvider = effectiveProvider;
        _modelsNode = nodeId ?? '';
        _revalidateSelectedModel();
      } catch (_) {
        if (seq != _modelsRequestSeq) return;
        _models = [];
        _modelsProvider = '';
        _modelsNode = '';
      }
    }

    _selectedProvider = effectiveProvider;
    if (_models.isEmpty) _selectedModel = '';
    _revalidateSelectedReasoning();
    if (!_knownPermissionModes.contains(_selectedPermission)) {
      _selectedPermission = 'normal';
    }
    notifyListeners();
  }
}
