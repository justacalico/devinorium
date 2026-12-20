import '../state/app_state.dart';
import 'dock_layout.dart';
import 'layout_store.dart';

void applyPanelOpen({
  required AppState state,
  required LayoutStore store,
  required DockWorkspace workspace,
  required DockPanel panel,
  required bool open,
}) {
  switch (panel) {
    case DockPanel.terminal:
      _setTree(store, workspace, panel, open);
      state.terminalStore.setOpen(open);
    case DockPanel.browser:
      _setTree(store, workspace, panel, open);
      state.browserPanelStore.setOpen(open);
    case DockPanel.agent:
      state.setAgentPanelOpen(open);
      _setTree(store, workspace, panel, open);
    case DockPanel.threads || DockPanel.chat || DockPanel.editor:
      _setTree(store, workspace, panel, open);
  }
}

void pushLayoutFlags({
  required AppState state,
  required DockLayout layout,
  required DockWorkspace workspace,
  bool includeAgent = false,
}) {
  final terminal = layout.contains(DockPanel.terminal);
  if (state.terminalStore.open != terminal) {
    state.terminalStore.setOpen(terminal);
  }
  final browser = layout.contains(DockPanel.browser);
  if (state.browserPanelStore.open != browser) {
    state.browserPanelStore.setOpen(browser);
  }
  if (includeAgent && workspace == DockWorkspace.editor) {
    final agent = layout.contains(DockPanel.agent);
    if (state.agentPanelOpen != agent) state.setAgentPanelOpen(agent);
  }
}

void applySavedLayout({
  required AppState state,
  required LayoutStore store,
  required String id,
}) {
  final saved = store.loadSaved(id);
  if (saved == null) return;
  pushLayoutFlags(
    state: state,
    layout: saved.layout,
    workspace: saved.workspace,
    includeAgent: true,
  );
}

void resetWorkspace({
  required AppState state,
  required LayoutStore store,
  required DockWorkspace workspace,
}) {
  state.terminalStore.setOpen(false);
  state.browserPanelStore.setOpen(false);
  if (workspace == DockWorkspace.editor) {
    state.setAgentPanelOpen(true);
  }
  store.reset(workspace);
}

void _setTree(
  LayoutStore store,
  DockWorkspace workspace,
  DockPanel panel,
  bool open,
) {
  final layout = store.layoutFor(workspace);
  store.update(
    workspace,
    open
        ? layout.ensure(panel, defaultSlot(workspace, panel))
        : layout.close(panel),
  );
}
