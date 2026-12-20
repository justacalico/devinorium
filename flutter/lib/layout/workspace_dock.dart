import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../browser/browser_panel.dart';
import '../state/app_state.dart';
import '../terminal/terminal_panel.dart';
import '../views/editor/agent_panel.dart';
import '../views/editor/editor_page.dart';
import '../views/files_panel.dart';
import '../views/git_panel.dart';
import '../views/review_panel.dart';
import '../views/settings_page.dart';
import '../views/sidebar.dart';
import '../views/thread_page.dart';
import 'dock_layout.dart';
import 'dock_view.dart';
import 'layout_menu.dart';
import 'layout_store.dart';
import 'panel_actions.dart';

class WorkspaceDock extends StatefulWidget {
  const WorkspaceDock({super.key, required this.workspace, this.chatKey});

  final DockWorkspace workspace;
  final GlobalKey? chatKey;

  @override
  State<WorkspaceDock> createState() => _WorkspaceDockState();
}

class _WorkspaceDockState extends State<WorkspaceDock> {
  LayoutStore? _provided;
  LayoutStore? _owned;
  final _panelKeys = <DockPanel, GlobalKey>{};

  LayoutStore? get _store => _provided ?? _owned;

  @override
  void dispose() {
    _provided?.removeListener(_onStore);
    _owned?.removeListener(_onStore);
    _owned?.dispose();
    super.dispose();
  }

  void _attach(LayoutStore? provided) {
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

  void _onStore() {
    if (!mounted) return;
    setState(() {});
  }

  void _reset() {
    final store = _store;
    if (store == null) return;
    resetWorkspace(
      state: context.read<AppState>(),
      store: store,
      workspace: widget.workspace,
    );
  }

  void _openMenu() {
    final store = _store;
    if (store == null) return;
    final state = context.read<AppState>();
    showPanelLayoutDialog(
      context: context,
      store: store,
      workspace: widget.workspace,
      onReset: _reset,
      setOpen: (panel, open) => applyPanelOpen(
        state: state,
        store: store,
        workspace: widget.workspace,
        panel: panel,
        open: open,
      ),
    );
  }

  Map<DockPanel, GlobalKey> _keys() {
    return {
      for (final panel in DockPanel.values)
        panel: panel == DockPanel.chat && widget.chatKey != null
            ? widget.chatKey!
            : _panelKeys.putIfAbsent(panel, GlobalKey.new),
    };
  }

  Widget _buildPanel(DockPanel panel) {
    final state = context.read<AppState>();
    final local = state.multiServerState.activeProfile?.isLocal ?? false;
    return switch (panel) {
      DockPanel.threads => const Sidebar(embedTools: false),
      DockPanel.chat => const ThreadPage(embedBrowser: false),
      DockPanel.files => const FilesPanel(),
      DockPanel.git => const GitPanel(),
      DockPanel.review => const ReviewPanel(),
      DockPanel.terminal => TerminalPanel(
        store: state.terminalStore,
        allowRemote: !local,
        fitted: true,
      ),
      DockPanel.browser => BrowserPanel(
        store: state.browserPanelStore,
        fitted: true,
      ),
      DockPanel.editor => const EditorSurface(),
      DockPanel.agent => const AgentPanel(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final provided = context.watch<LayoutStore?>();
    final state = context.read<AppState>();
    _attach(provided);
    final store = _store;
    if (store == null) return const SizedBox.shrink();
    final page = context.select<AppState, MainPage>((s) => s.page);
    if (page == MainPage.settings) {
      return _SettingsFrame(
        store: store,
        workspace: widget.workspace,
        state: state,
      );
    }
    return DockView(
      layout: store.layoutFor(widget.workspace),
      workspace: widget.workspace,
      onChanged: (layout) => store.update(widget.workspace, layout),
      onClose: (panel) => applyPanelOpen(
        state: state,
        store: store,
        workspace: widget.workspace,
        panel: panel,
        open: false,
      ),
      onLayoutMenu: _openMenu,
      buildPanel: _buildPanel,
      panelKeys: _keys(),
    );
  }
}

class _SettingsFrame extends StatelessWidget {
  const _SettingsFrame({
    required this.store,
    required this.workspace,
    required this.state,
  });

  final LayoutStore store;
  final DockWorkspace workspace;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final local = state.multiServerState.activeProfile?.isLocal ?? false;
    return LayoutBuilder(
      builder: (context, constraints) {
        final layout = store.layoutFor(workspace);
        final root = layout.root;
        final ratio = root is DockSplit && root.axis == Axis.horizontal
            ? root.ratio
            : 0.28;
        final width = (constraints.maxWidth * ratio)
            .clamp(240.0, math.max(240.0, constraints.maxWidth - 240))
            .toDouble();
        return Column(
          children: [
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: width, child: const Sidebar()),
                  _SettingsGutter(
                    onRatio: (ratio) {
                      if (root is! DockSplit || root.axis != Axis.horizontal) {
                        return;
                      }
                      store.update(workspace, layout.resizeAt(const [], ratio));
                    },
                  ),
                  const Expanded(child: SettingsPage()),
                ],
              ),
            ),
            TerminalPanel(store: state.terminalStore, allowRemote: !local),
          ],
        );
      },
    );
  }
}

class _SettingsGutter extends StatelessWidget {
  const _SettingsGutter({required this.onRatio});

  final ValueChanged<double> onRatio;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (details) {
          final box = context.findRenderObject() as RenderBox?;
          final parent = box?.parent;
          if (parent is! RenderBox || !parent.hasSize) return;
          final local = parent.globalToLocal(details.globalPosition);
          final total = parent.size.width;
          if (total <= 0) return;
          onRatio(local.dx / total);
        },
        child: ColoredBox(
          color: theme.colorScheme.outlineVariant.withAlpha(70),
          child: const SizedBox(width: 8),
        ),
      ),
    );
  }
}
