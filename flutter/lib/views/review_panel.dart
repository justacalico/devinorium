import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../models/models.dart';
import '../state/app_state.dart';

typedef _ReviewPanelModel = ({
  int? projectId,
  String? activeThreadId,
  AppMode appMode,
  GitChanges? changes,
  bool loading,
  bool unsupported,
  String error,
  String? scopeKey,
  String? loadedScopeKey,
  GitRemoteInfo? remote,
  bool remoteLoading,
  List<MergeRequestLink> mergeRequests,
  bool mrsLoading,
  String mrsError,
  String remoteError,
  List<GitIssueSummary> issues,
  bool issuesLoading,
  String issuesError,
});

/// Sidebar list of the repo's open merge requests and issues.
///
/// Scoped like the git panel. A worktree thread uses that worktree's remote.
class ReviewPanel extends StatefulWidget {
  const ReviewPanel({super.key});

  @override
  State<ReviewPanel> createState() => _ReviewPanelState();
}

class _ReviewPanelState extends State<ReviewPanel> {
  bool _showIssues = false;

  @override
  void initState() {
    super.initState();
    _loadIfNeeded(context.read<AppState>());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _loadIfNeeded(context.read<AppState>());
  }

  void _loadIfNeeded(AppState state) {
    if (state.gitPanelScopeKey == state.activeFilesScopeKey) return;
    if (state.appMode == AppMode.editor && state.activeThreadId == null) {
      return;
    }
    unawaited(state.reloadGitChanges());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);
    final state = context.read<AppState>();

    return Selector<AppState, _ReviewPanelModel>(
      selector: (_, s) => (
        projectId: s.activeProjectId,
        activeThreadId: s.activeThreadId,
        appMode: s.appMode,
        changes: s.gitPanelChanges,
        loading: s.gitPanelLoading,
        unsupported: s.gitPanelUnsupported,
        error: s.gitPanelError,
        scopeKey: s.activeFilesScopeKey,
        loadedScopeKey: s.gitPanelScopeKey,
        remote: s.gitPanelRemote,
        remoteLoading: s.gitRemoteLoading,
        mergeRequests: s.gitMergeRequests,
        mrsLoading: s.gitMrsLoading,
        mrsError: s.gitMrsError,
        remoteError: s.gitRemoteError,
        issues: s.gitIssues,
        issuesLoading: s.gitIssuesLoading,
        issuesError: s.gitIssuesError,
      ),
      builder: (context, model, _) {
        final showPanel =
            model.projectId != null &&
            (model.appMode != AppMode.editor || model.activeThreadId != null);
        if (showPanel && model.scopeKey != model.loadedScopeKey) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            unawaited(state.reloadGitChanges());
          });
        }
        final scopeKey = model.scopeKey;
        final worktreeScope =
            scopeKey != null && scopeKey.startsWith('worktree:')
            ? scopeKey.substring('worktree:'.length)
            : null;
        final spinning = model.loading || model.remoteLoading;

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l.git.toUpperCase(),
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (worktreeScope != null)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Tooltip(
                        message: worktreeScope,
                        child: Icon(
                          Icons.folder_copy_outlined,
                          size: 14,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (showPanel)
                    if (spinning)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else
                      IconButton(
                        tooltip: l.refresh,
                        icon: const Icon(Icons.refresh, size: 18),
                        onPressed: () => state.reloadGitChanges(),
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.all(4),
                      ),
                ],
              ),
            ),
            const Divider(height: 1),
            if (model.error.isNotEmpty && model.changes != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
                child: Text(
                  model.error,
                  style: TextStyle(
                    color: theme.colorScheme.error,
                    fontSize: 12,
                  ),
                ),
              ),
            Expanded(child: _buildBody(context, state, model)),
          ],
        );
      },
    );
  }

  Widget _buildBody(
    BuildContext context,
    AppState state,
    _ReviewPanelModel model,
  ) {
    final theme = Theme.of(context);
    final l = l10n(context);

    if (model.projectId == null) {
      return _Placeholder(text: l.selectProjectFirst);
    }
    if (model.appMode == AppMode.editor && model.activeThreadId == null) {
      return _Placeholder(text: l.selectOrCreateThread);
    }
    if (model.unsupported) {
      return _Placeholder(text: l.gitUnsupportedBackend);
    }
    if (model.changes == null) {
      if (model.loading) {
        return _pendingShell(context, l);
      }
      if (model.error.isNotEmpty) {
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            model.error,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        );
      }
      return _Placeholder(text: l.notGitRepo);
    }
    final remote = model.remote;
    if (remote == null ||
        (remote.provider != 'gitlab' && remote.provider != 'github')) {
      if (model.loading || model.remoteLoading) {
        return _pendingShell(context, l);
      }
      if (model.remoteError.isNotEmpty) {
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            model.remoteError,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        );
      }
      return _Placeholder(text: l.reviewNoRemote);
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: _ListSwitch(
                  label:
                      '${remote.provider == 'github' ? l.pullRequests : l.mergeRequests} (${model.mergeRequests.length})',
                  selected: !_showIssues,
                  onTap: () => setState(() => _showIssues = false),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _ListSwitch(
                  label: '${l.issues} (${model.issues.length})',
                  selected: _showIssues,
                  onTap: () => setState(() => _showIssues = true),
                ),
              ),
            ],
          ),
        ),
        if (model.remoteError.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
            child: Text(
              model.remoteError,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        Expanded(
          child: _showIssues
              ? _issueList(context, state, remote, model, l, theme)
              : _mergeRequestList(context, state, remote, model, l, theme),
        ),
      ],
    );
  }

  Widget _pendingShell(BuildContext context, AppLocalizations l) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: _ListSwitch(
                  label: l.mergeRequests,
                  selected: !_showIssues,
                  onTap: () => setState(() => _showIssues = false),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _ListSwitch(
                  label: l.issues,
                  selected: _showIssues,
                  onTap: () => setState(() => _showIssues = true),
                ),
              ),
            ],
          ),
        ),
        const Expanded(child: SizedBox()),
      ],
    );
  }

  Widget _mergeRequestList(
    BuildContext context,
    AppState state,
    GitRemoteInfo remote,
    _ReviewPanelModel model,
    AppLocalizations l,
    ThemeData theme,
  ) {
    if (model.mergeRequests.isEmpty && model.mrsLoading) {
      return const SizedBox.expand();
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        if (model.mrsError.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
            child: Text(
              model.mrsError,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        for (final mr in model.mergeRequests)
          _mergeRequestRow(context, state, remote, mr, l, theme),
        if (!model.mrsLoading &&
            model.mergeRequests.isEmpty &&
            model.mrsError.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
            child: Text(
              remote.provider == 'github'
                  ? l.noPullRequests
                  : l.noMergeRequests,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }

  Widget _issueList(
    BuildContext context,
    AppState state,
    GitRemoteInfo remote,
    _ReviewPanelModel model,
    AppLocalizations l,
    ThemeData theme,
  ) {
    if (model.issues.isEmpty && model.issuesLoading) {
      return const SizedBox.expand();
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        if (model.issuesError.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
            child: Text(
              model.issuesError,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        for (final issue in model.issues)
          _issueRow(context, state, remote, issue, theme),
        if (!model.issuesLoading &&
            model.issues.isEmpty &&
            model.issuesError.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
            child: Text(
              l.noIssues,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }

  Widget _mergeRequestRow(
    BuildContext context,
    AppState state,
    GitRemoteInfo remote,
    MergeRequestLink mr,
    AppLocalizations l,
    ThemeData theme,
  ) {
    return _gitRefDrag(
      reference: GitReference.fromMergeRequest(mr, remote),
      child: InkWell(
        onTap: () => unawaited(state.openLink(mr.webUrl)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    '${mr.refMarker}${mr.iid}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontFamily: 'monospace',
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      mr.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  if (mr.draft)
                    Text(
                      l.draft,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 1),
              Text(
                '${mr.sourceBranch} → ${mr.targetBranch}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _issueRow(
    BuildContext context,
    AppState state,
    GitRemoteInfo remote,
    GitIssueSummary issue,
    ThemeData theme,
  ) {
    return _gitRefDrag(
      reference: GitReference.fromIssue(issue, remote),
      child: InkWell(
        onTap: () => unawaited(state.openLink(issue.webUrl)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    '#${issue.iid}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontFamily: 'monospace',
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      issue.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
              if (issue.labels.isNotEmpty) ...[
                const SizedBox(height: 1),
                Text(
                  issue.labels.join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _gitRefDrag({required GitReference reference, required Widget child}) {
    return Draggable<GitReference>(
      data: reference,
      affinity: Axis.horizontal,
      feedback: Material(
        color: Colors.transparent,
        child: _GitRefDragFeedback(reference: reference),
      ),
      childWhenDragging: Opacity(opacity: 0.55, child: child),
      child: child,
    );
  }
}

class _GitRefDragFeedback extends StatelessWidget {
  final GitReference reference;

  const _GitRefDragFeedback({required this.reference});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      constraints: const BoxConstraints(maxWidth: 280),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: theme.colorScheme.shadow.withValues(alpha: 0.18),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Text(
        reference.displayLabel,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall,
      ),
    );
  }
}

class _ListSwitch extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ListSwitch({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: selected
          ? theme.colorScheme.surfaceContainerHigh
          : Colors.transparent,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Text(
            label.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: selected
                  ? theme.colorScheme.onSurface
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  final String text;

  const _Placeholder({required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
