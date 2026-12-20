import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import 'dock_layout.dart';
import 'layout_store.dart';
import 'panel_actions.dart';

class PanelLayoutSync extends StatefulWidget {
  const PanelLayoutSync({super.key, required this.child});

  final Widget child;

  @override
  State<PanelLayoutSync> createState() => _PanelLayoutSyncState();
}

class _PanelLayoutSyncState extends State<PanelLayoutSync> {
  LayoutStore? _provided;
  LayoutStore? _owned;
  AppState? _state;
  var _adopting = false;
  var _syncing = false;

  LayoutStore? get _store => _provided ?? _owned;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAdopt());
  }

  @override
  void dispose() {
    _provided?.removeListener(_onStore);
    _owned?.removeListener(_onStore);
    _owned?.dispose();
    _unbindState();
    super.dispose();
  }

  void _unbindState() {
    final state = _state;
    if (state == null) return;
    state.removeListener(_onState);
    state.terminalStore.removeListener(_onState);
    state.browserPanelStore.removeListener(_onState);
    _state = null;
  }

  void _attach(LayoutStore? provided, AppState state) {
    if (_state != state) {
      _unbindState();
      _state = state;
      state.addListener(_onState);
      state.terminalStore.addListener(_onState);
      state.browserPanelStore.addListener(_onState);
    }
    if (provided != null) {
      if (!identical(_provided, provided)) {
        _owned?.removeListener(_onStore);
        _owned?.dispose();
        _owned = null;
        _provided?.removeListener(_onStore);
        _provided = provided;
        provided.addListener(_onStore);
      }
      return;
    }
    if (_owned != null) return;
    final owned = LayoutStore();
    _owned = owned;
    owned.addListener(_onStore);
    unawaited(owned.load());
  }

  void _onStore() => _maybeAdopt();

  void _onState() {
    if (!mounted || _adopting) return;
    _sync();
  }

  void _maybeAdopt() {
    if (!mounted) return;
    final store = _store;
    if (store == null || !store.loaded || store.sessionAdopted) return;
    store.markSessionAdopted();
    _adopt();
  }

  void _adopt() {
    final state = _state;
    final store = _store;
    if (state == null || store == null) return;
    final workspace = _workspace(state);
    _adopting = true;
    try {
      pushLayoutFlags(
        state: state,
        layout: store.layoutFor(workspace),
        workspace: workspace,
      );
    } finally {
      _adopting = false;
    }
    _sync();
  }

  void _sync() {
    if (!mounted || _adopting || _syncing) return;
    final state = _state;
    final store = _store;
    if (state == null || store == null) return;
    final workspace = _workspace(state);
    _syncing = true;
    try {
      var layout = store.layoutFor(workspace).sanitize(workspace);
      layout = _align(layout, workspace, DockPanel.files, state.filesPanelOpen);
      layout = _align(layout, workspace, DockPanel.git, state.gitPanelOpen);
      layout = _align(
        layout,
        workspace,
        DockPanel.review,
        state.reviewPanelOpen,
      );
      layout = _align(
        layout,
        workspace,
        DockPanel.terminal,
        state.terminalStore.open,
      );
      layout = _align(
        layout,
        workspace,
        DockPanel.browser,
        state.browserPanelStore.open,
      );
      if (workspace == DockWorkspace.editor && state.agentPanelUserSet) {
        layout = _align(
          layout,
          workspace,
          DockPanel.agent,
          state.agentPanelOpen,
        );
      }
      if (!identical(layout, store.layoutFor(workspace))) {
        store.update(workspace, layout);
      }
    } finally {
      _syncing = false;
    }
  }

  DockLayout _align(
    DockLayout layout,
    DockWorkspace workspace,
    DockPanel panel,
    bool want,
  ) {
    if (layout.contains(panel) == want) return layout;
    final slot = defaultSlot(workspace, panel);
    return want ? layout.ensure(panel, slot) : layout.close(panel);
  }

  DockWorkspace _workspace(AppState state) => state.appMode == AppMode.editor
      ? DockWorkspace.editor
      : DockWorkspace.agents;

  @override
  Widget build(BuildContext context) {
    final provided = Provider.of<LayoutStore?>(context, listen: false);
    _attach(provided, context.read<AppState>());
    final store = _store;
    if (store == null) return widget.child;
    return ChangeNotifierProvider<LayoutStore>.value(
      value: store,
      child: widget.child,
    );
  }
}
