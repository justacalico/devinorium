import 'dart:async';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_linkify/flutter_linkify.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart'
    hide SyntaxHighlighter;
import 'package:markdown/markdown.dart' as markdown;
import 'package:provider/provider.dart';

import '../browser/browser_panel.dart';
import '../l10n/l10n.dart';
import '../models/composer_mode.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/semantic_colors.dart';
import '../utils/attachment_reader.dart';
import '../utils/clipboard_image.dart';
import '../utils/message_runs.dart';
import '../utils/path_attachment.dart';
import '../utils/permission_modes.dart';
import '../utils/plan_markup.dart';
import '../utils/thread_status.dart';
import '../services/editor_launcher.dart';
import '../widgets/attachment_thumbnail.dart';
import '../widgets/message_view.dart';
import '../widgets/open_in_button.dart';
import '../widgets/provider_icons.dart';
import '../widgets/thread_tag.dart';
import 'ask_request_panel.dart';
import 'branch_toolbar.dart';
import 'drop_zone.dart';
import 'code_block.dart';
import 'edit_file_tool.dart';
import 'elapsed_time_indicator.dart';
import 'plan_overlay.dart';
import 'rate_limit_countdown.dart';
import 'thread_usage_indicator.dart';
import 'read_file_tool.dart';
import 'run_command_tool.dart';
import 'window_title_drag.dart';
import 'syntax_highlighter.dart';

part 'thread/chat_view.dart';
part 'thread/messages_panel.dart';
part 'thread/message_item.dart';
part 'thread/message_actions.dart';
part 'thread/thinking_block.dart';
part 'thread/thinking_dots.dart';
part 'thread/composer.dart';
part 'thread/skill_picker.dart';
part 'thread/permission_dropdown.dart';
part 'thread/model_selector.dart';
part 'thread/reasoning_dropdown.dart';
part 'thread/mode_dropdown.dart';
part 'thread/tool_call_item.dart';
part 'thread/tool_group_row.dart';
part 'thread/tool_detail_row.dart';
part 'thread/pre_builder.dart';
part 'thread/linked_mr_chip.dart';
part 'thread/plan_overlay.dart';

class ThreadPage extends StatelessWidget {
  const ThreadPage({super.key, this.openInLauncher, this.embedBrowser = true});

  /// Injectable editor launcher for tests; the real one probes the desktop
  /// for installed editors.
  final EditorLauncher? openInLauncher;
  final bool embedBrowser;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isNarrow = MediaQuery.of(context).size.width < 768;
    final state = context.read<AppState>();

    return Selector<
      AppState,
      ({
        Thread? thread,
        String? tag,
        MergeRequestLink? linkedMergeRequest,
        Plan? activePlan,
        bool planOverlayVisible,
        String? openInPath,
      })
    >(
      selector: (_, s) {
        final detail = s.activeThreadDetail;
        final thread = detail?.thread;
        final messages = detail?.messages ?? const [];
        return (
          thread: thread,
          openInPath: _openInPath(s, thread),
          tag: thread != null
              ? activeThreadTag(
                  sending: s.sending,
                  messages: messages,
                  pendingPermissionRequest: s.pendingPermissionRequest,
                  pendingAskRequest: s.pendingAskRequest,
                  runStatus: s.lastRunStatus,
                  rateLimited: s.rateLimit != null,
                )
              : null,
          linkedMergeRequest: s.linkedMergeRequest,
          activePlan: s.activePlan,
          planOverlayVisible: s.planOverlayVisible,
        );
      },
      builder: (context, model, _) {
        final title = model.thread?.title ?? l10n(context).selectOrCreateThread;

        return Scaffold(
          appBar: AppBar(
            leading: isNarrow
                ? IconButton(
                    icon: const Icon(Icons.menu),
                    onPressed: () => context.read<AppState>().openSidebar(),
                  )
                : null,
            title: WindowTitleDrag(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (model.tag != null) ...[
                    ThreadTag(model.tag!),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              if (model.linkedMergeRequest != null)
                LinkedMergeRequestChip(mr: model.linkedMergeRequest!),
              if (model.openInPath != null)
                OpenInButton(
                  path: model.openInPath!,
                  launcher: openInLauncher ?? state.editorLauncher,
                ),
              if (model.activePlan != null)
                IconButton(
                  tooltip: model.planOverlayVisible
                      ? l10n(context).planHide
                      : l10n(context).planShow,
                  icon: Icon(
                    model.planOverlayVisible
                        ? Icons.playlist_add_check
                        : Icons.playlist_add_check_outlined,
                  ),
                  onPressed: state.togglePlanOverlay,
                ),
              IconButton(
                tooltip: l10n(context).browser,
                icon: const Icon(Icons.public),
                onPressed: state.browserPanelStore.toggleOpen,
              ),
              IconButton(
                tooltip: l10n(context).terminal,
                icon: const Icon(Icons.terminal),
                onPressed: state.terminalStore.toggleOpen,
              ),
            ],
            centerTitle: false,
            backgroundColor: theme.colorScheme.surface,
            scrolledUnderElevation: 0,
          ),
          body: Column(
            children: [
              const Expanded(child: ChatView()),
              if (embedBrowser) BrowserPanel(store: state.browserPanelStore),
            ],
          ),
        );
      },
    );
  }
}

/// The local directory an "Open in" action should target: the thread's
/// worktree when it has one, otherwise its project's path. Only the bundled
/// server runs on this machine, so the button is hidden for remote profiles
/// and for projects that live on a satellite node.
String? _openInPath(AppState s, Thread? thread) {
  if (thread == null) return null;
  if (s.multiServerState.activeProfile?.isLocal != true) return null;
  Project? project;
  for (final p in s.projects) {
    if (p.id == thread.projectId) {
      project = p;
      break;
    }
  }
  // The project list is paginated — if the thread's project has not loaded
  // yet, nodeId cannot be checked, so fail closed rather than open a path
  // that lives on a satellite's filesystem.
  if (project == null || project.nodeId != null) return null;
  final worktree = thread.worktreePath;
  if (worktree != null && worktree.isNotEmpty) return worktree;
  return project.path.isEmpty ? null : project.path;
}

(IconData, Color) _toolIconAndColor(String kind, ThemeData theme) {
  return switch (kind) {
    'read' => (Icons.file_open_outlined, theme.colorScheme.primary),
    'edit' => (Icons.edit_outlined, theme.colorScheme.tertiary),
    'delete' || 'move' => (Icons.delete_outlined, theme.colorScheme.error),
    'search' => (Icons.search, theme.colorScheme.primary),
    'execute' => (Icons.terminal, theme.colorScheme.secondary),
    'fetch' => (Icons.download_outlined, theme.colorScheme.primary),
    'think' => (Icons.psychology_outlined, theme.colorScheme.tertiary),
    _ => (Icons.build_outlined, theme.colorScheme.onSurfaceVariant),
  };
}
