import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import 'dock_layout.dart';

String panelLabel(AppLocalizations l, DockPanel panel) {
  return switch (panel) {
    DockPanel.threads => l.threadsPanel,
    DockPanel.chat => l.chat,
    DockPanel.files => l.files,
    DockPanel.git => l.git,
    DockPanel.review => l.review,
    DockPanel.terminal => l.terminal,
    DockPanel.browser => l.browser,
    DockPanel.editor => l.editorMode,
    DockPanel.agent => l.agentPanel,
  };
}

IconData panelIcon(DockPanel panel) {
  return switch (panel) {
    DockPanel.threads => Icons.forum_outlined,
    DockPanel.chat => Icons.chat_bubble_outline,
    DockPanel.files => Icons.folder_outlined,
    DockPanel.git => Icons.account_tree_outlined,
    DockPanel.review => Icons.merge_type,
    DockPanel.terminal => Icons.terminal,
    DockPanel.browser => Icons.public,
    DockPanel.editor => Icons.code,
    DockPanel.agent => Icons.chat_outlined,
  };
}
