part of 'package:devinorium_frontend/state/app_state.dart';

const _planOverlayStatesKey = 'devinorium_plan_overlay_thread_states';
const _planOverlayDefaultExpandedKey = 'devinorium_plan_overlay_expanded_v2';

class _PlanOverlayThreadState {
  bool visible;
  bool expanded;
  bool userDismissed;
  bool customized = false;

  _PlanOverlayThreadState({
    this.visible = false,
    this.expanded = false,
    this.userDismissed = false,
  });
}

mixin PlanOverlayStore on AppStateBase {
  final Map<String, _PlanOverlayThreadState> _planOverlayStates = {};
  bool _planOverlayStatesLoaded = false;
  bool _planOverlayDefaultExpanded = false;

  @override
  Plan? get activePlan => _activeStore?.plan;

  String _planOverlayKey(String? threadId) {
    final serverId = multiServerState.activeServerId ?? '';
    return '$serverId:${threadId ?? ''}';
  }

  String get _activePlanOverlayKey => _planOverlayKey(_activeStore?.threadId);

  _PlanOverlayThreadState _planOverlayStateForKey(String key) =>
      _planOverlayStates.putIfAbsent(
        key,
        () => _PlanOverlayThreadState(expanded: _planOverlayDefaultExpanded),
      );

  @override
  bool get planOverlayVisible =>
      _planOverlayStateForKey(_activePlanOverlayKey).visible;
  @override
  bool get planOverlayExpanded =>
      _planOverlayStateForKey(_activePlanOverlayKey).expanded;
  @override
  bool get planOverlayDismissed =>
      _planOverlayStateForKey(_activePlanOverlayKey).userDismissed;

  @override
  bool planOverlayVisibleFor(String threadId) =>
      _planOverlayStateForKey(_planOverlayKey(threadId)).visible;
  @override
  bool planOverlayExpandedFor(String threadId) =>
      _planOverlayStateForKey(_planOverlayKey(threadId)).expanded;
  @override
  bool planOverlayDismissedFor(String threadId) =>
      _planOverlayStateForKey(_planOverlayKey(threadId)).userDismissed;

  @override
  Future<void> _loadPlanOverlayState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('devinorium_plan_overlay_expanded');
      await prefs.remove('devinorium_plan_overlay_dismissed');
      _planOverlayDefaultExpanded =
          prefs.getBool(_planOverlayDefaultExpandedKey) ??
          _planOverlayDefaultExpanded;
      final raw = prefs.getString(_planOverlayStatesKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            final value = entry.value;
            if (value is! Map) continue;
            final key = entry.key.toString();
            final existing = _planOverlayStates[key];
            if (existing?.customized == true) continue;
            _planOverlayStates[key] = _PlanOverlayThreadState(
              visible: existing?.visible ?? false,
              expanded: value['expanded'] == true,
              userDismissed: value['dismissed'] == true,
            );
          }
        }
      }
    } catch (_) {}
    _planOverlayStatesLoaded = true;
    notifyListeners();
  }

  @override
  Future<void> _savePlanOverlayState() async {
    if (!_planOverlayStatesLoaded) await _loadPlanOverlayState();
    try {
      final prefs = await SharedPreferences.getInstance();
      final states = <String, Object?>{};
      for (final entry in _planOverlayStates.entries) {
        final state = entry.value;
        states[entry.key] = {
          'expanded': state.expanded,
          'dismissed': state.userDismissed,
        };
      }
      await prefs.setString(_planOverlayStatesKey, jsonEncode(states));
      await prefs.setBool(
        _planOverlayDefaultExpandedKey,
        _planOverlayDefaultExpanded,
      );
    } catch (_) {}
  }

  _PlanOverlayThreadState _customizePlanOverlayState(String? threadId) {
    final state = _planOverlayStateForKey(
      _planOverlayKey(threadId ?? _activeStore?.threadId),
    );
    state.customized = true;
    return state;
  }

  @override
  void openPlanOverlay({String? threadId}) {
    final state = _customizePlanOverlayState(threadId);
    state.visible = true;
    state.userDismissed = false;
    notifyListeners();
    unawaited(_savePlanOverlayState());
  }

  @override
  void dismissPlanOverlay({String? threadId}) {
    final state = _customizePlanOverlayState(threadId);
    state.visible = false;
    state.userDismissed = true;
    notifyListeners();
    unawaited(_savePlanOverlayState());
  }

  @override
  void togglePlanOverlay({String? threadId}) {
    final id = threadId ?? _activeStore?.threadId;
    if (_planOverlayStateForKey(_planOverlayKey(id)).visible) {
      dismissPlanOverlay(threadId: threadId);
    } else {
      openPlanOverlay(threadId: threadId);
    }
  }

  @override
  void expandPlanOverlay({String? threadId}) {
    final state = _customizePlanOverlayState(threadId);
    state.visible = true;
    state.expanded = true;
    state.userDismissed = false;
    notifyListeners();
    unawaited(_savePlanOverlayState());
  }

  @override
  void collapsePlanOverlay({String? threadId}) {
    final state = _customizePlanOverlayState(threadId);
    state.visible = true;
    state.expanded = false;
    state.userDismissed = false;
    notifyListeners();
    unawaited(_savePlanOverlayState());
  }

  @override
  void togglePlanOverlayExpanded({String? threadId}) {
    final state = _customizePlanOverlayState(threadId);
    if (state.visible) {
      state.expanded = !state.expanded;
    } else {
      state.visible = true;
      state.userDismissed = false;
    }
    notifyListeners();
    unawaited(_savePlanOverlayState());
  }

  void _syncPlanOverlayAutoOpen(ThreadStore store) {
    final state = _planOverlayStateForKey(_planOverlayKey(store.threadId));
    if (!state.userDismissed &&
        !state.visible &&
        store.plan != null &&
        store.plan!.steps.isNotEmpty) {
      state.visible = true;
    }
  }
}
