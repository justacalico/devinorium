import 'dart:async';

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
    case DockPanel.files:
      _setTree(store, workspace, panel, open);
      if (open) {
        unawaited(state.openFilesPanel());
      } else {
        state.closeFilesPanel();
      }
    case DockPanel.git:
      _setTree(store, workspace, panel, open);
      if (open) {
        unawaited(state.openGitPanel());
      } else {
        state.closeGitPanel();
      }
    case DockPanel.review:
      _setTree(store, workspace, panel, open);
      if (open) {
        unawaited(state.openReviewPanel());
      } else {
        state.closeReviewPanel();
      }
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
  final review = layout.contains(DockPanel.review);
  final git = layout.contains(DockPanel.git) && !review;
  final files = layout.contains(DockPanel.files) && !git && !review;
  if (review) {
    if (!state.reviewPanelOpen) unawaited(state.openReviewPanel());
  } else if (state.reviewPanelOpen) {
    state.closeReviewPanel();
  }
  if (git) {
    if (!state.gitPanelOpen) unawaited(state.openGitPanel());
  } else if (state.gitPanelOpen) {
    state.closeGitPanel();
  }
  if (files) {
    if (!state.filesPanelOpen) unawaited(state.openFilesPanel());
  } else if (state.filesPanelOpen) {
    state.closeFilesPanel();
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
  state.closeFilesPanel();
  state.closeGitPanel();
  state.closeReviewPanel();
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
