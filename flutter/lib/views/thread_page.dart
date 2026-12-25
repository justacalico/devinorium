import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:clock/clock.dart';
import 'package:diacritic/diacritic.dart';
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
import '../models/thread_drag.dart';
import '../state/app_state.dart';
import '../state/thread_store.dart';
import '../theme/semantic_colors.dart';
import '../utils/attachment_reader.dart';
import '../utils/clipboard_image.dart';
import '../utils/enriched_autolink_syntax.dart';
import '../utils/link_metadata_cache.dart';
import '../utils/markdown_stream.dart';
import '../utils/message_runs.dart';
import '../utils/path_attachment.dart';
import '../utils/plan_markup_stream.dart';
import '../utils/permission_modes.dart';
import '../utils/plan_markup.dart';
import '../utils/thread_status.dart';
import '../utils/transcript_insertion.dart';
import '../services/editor_launcher.dart';
import '../services/speech_socket.dart';
import '../services/voice_input_controller.dart';
import '../widgets/attachment_thumbnail.dart';
import '../widgets/message_view.dart';
import '../widgets/open_in_button.dart';
import '../widgets/provider_icons.dart';
import '../widgets/thread_tag.dart';
import '../widgets/speech_model_download_dialog.dart';
import 'settings/topics.dart';
import 'ask_request_panel.dart';
import 'branch_toolbar.dart';
import 'settings_page.dart';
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
import 'thread/composer_mode_label.dart';
import 'thread/external_link_icon.dart';
import 'thread/link_metadata_refresh.dart';

part 'thread/chat_view.dart';
part 'thread/messages_panel.dart';
part 'thread/message_item.dart';
part 'thread/message_actions.dart';
part 'thread/thinking_block.dart';
part 'thread/thinking_dots.dart';
part 'thread/composer.dart';
part 'thread/composer_voice.dart';
part 'thread/skill_picker.dart';
part 'thread/permission_dropdown.dart';
part 'thread/model_selector.dart';
part 'thread/model_selector_popover.dart';
part 'thread/model_selector_sidebar.dart';
part 'thread/model_selector_rows.dart';
part 'thread/model_search.dart';
part 'thread/reasoning_dropdown.dart';
part 'thread/mode_dropdown.dart';
part 'thread/tool_call_item.dart';
part 'thread/tool_group_row.dart';
part 'thread/tool_detail_row.dart';
part 'thread/pre_builder.dart';
part 'thread/linked_mr_chip.dart';
part 'thread/plan_overlay.dart';

class ThreadPage extends StatelessWidget {
  const ThreadPage({
    super.key,
    this.openInLauncher,
    this.embedBrowser = true,
    this.threadId,
  });

  /// Injectable editor launcher for tests; the real one probes the desktop
  /// for installed editors.
  final EditorLauncher? openInLauncher;
  final bool embedBrowser;
  final String? threadId;

  @override
  Widget build(BuildContext context) {
    return Selector<AppState, ({ThreadStore? store, bool noThread})>(
      selector: (_, state) => (
        store: threadId == null
            ? state.activeThreadStore
            : state.threadStoreFor(threadId!),
        noThread: threadId == null && state.activeThreadId == null,
      ),
      builder: (context, model, _) {
        final store = model.store;
        final requestedId = threadId;
        if (store == null && requestedId != null) {
          final state = context.read<AppState>();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            unawaited(state.ensureThreadStoreLoaded(requestedId));
          });
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final body = _ThreadPageBody(
          openInLauncher: openInLauncher,
          embedBrowser: embedBrowser,
        );
        if (store == null) return body;
        return Provider<ThreadStore>.value(
          key: ObjectKey(store),
          value: store,
          child: body,
        );
      },
    );
  }
}

class _ThreadPageBody extends StatelessWidget {
  const _ThreadPageBody({this.openInLauncher, required this.embedBrowser});

  final EditorLauncher? openInLauncher;
  final bool embedBrowser;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isNarrow = MediaQuery.of(context).size.width < 768;
    final state = context.read<AppState>();
    final threadStore = context.read<ThreadStore?>();

    return Selector<
      AppState,
      ({
        Thread? thread,
        String? tag,
        MergeRequestLink? linkedMergeRequest,
        Plan? activePlan,
        bool planOverlayVisible,
        String? openInPath,
        bool active,
      })
    >(
      selector: (_, s) {
        final store = threadStore;
        final detail = store == null
            ? s.activeThreadDetail
            : store.displayDetail;
        final thread = detail?.thread;
        final messages = detail?.messages ?? const [];
        final active = store == null || s.activeThreadId == store.threadId;
        return (
          thread: thread,
          openInPath: _openInPath(s, thread),
          tag: thread != null
              ? activeThreadTag(
                  sending: store?.sending ?? s.sending,
                  messages: messages,
                  pendingPermissionRequest: store == null
                      ? s.pendingPermissionRequest
                      : store.pendingPermissionRequest,
                  pendingAskRequest: store == null
                      ? s.pendingAskRequest
                      : store.pendingAskRequest,
                  runStatus: store == null
                      ? s.lastRunStatus
                      : store.lastRunStatus,
                  rateLimited:
                      (store == null ? s.rateLimit : store.rateLimit) != null,
                )
              : null,
          linkedMergeRequest: active ? s.linkedMergeRequest : null,
          activePlan: store == null ? s.activePlan : store.plan,
          planOverlayVisible: store == null
              ? s.planOverlayVisible
              : s.planOverlayVisibleFor(store.threadId),
          active: active,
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
              if (model.activePlan != null && model.active)
                IconButton(
                  tooltip: model.planOverlayVisible
                      ? l10n(context).planHide
                      : l10n(context).planShow,
                  icon: Icon(
                    model.planOverlayVisible
                        ? Icons.playlist_add_check
                        : Icons.playlist_add_check_outlined,
                  ),
                  onPressed: () {
                    final store = threadStore;
                    state.togglePlanOverlay(threadId: store?.threadId);
                  },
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
              if (embedBrowser && model.active)
                BrowserPanel(store: state.browserPanelStore),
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
