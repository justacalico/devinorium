import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../state/thread_store.dart';
import '../widgets/error_prompt.dart';

part 'branch_toolbar_items.dart';

const _kCreateBranch = '__create_branch__';

typedef _BranchToolbarModel = ({
  int? projectId,
  String? threadId,
  bool sending,
  Thread? thread,
  bool conversationStarted,
  Project? project,
  List<FederationNode> machines,
  String selfMachineName,
  GitRepoInfo? repo,
  List<GitBranch>? branches,
  List<GitWorktree>? worktrees,
  String envMode,
});

/// Compact Git branch and worktree controls that live beneath the chat
/// composer, similar to t3code. Branch display tracks the repo's current
/// checkout (or the checked-out branch of the selected worktree) so the UI
/// never claims the thread is on a branch it is not actually on.
class BranchToolbar extends StatefulWidget {
  const BranchToolbar({super.key});

  @override
  State<BranchToolbar> createState() => _BranchToolbarState();
}

class _BranchToolbarState extends State<BranchToolbar> {
  bool _pulling = false;
  bool _pushing = false;
  bool _machineBusy = false;

  String? _loadedGitTarget;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);
    final state = context.read<AppState>();
    final scopedThreadStore = context.read<ThreadStore?>();

    return Selector<AppState, _BranchToolbarModel>(
      selector: (_, s) {
        final store = scopedThreadStore;
        final projectId = store?.projectId ?? s.activeProjectId;
        final threadId = store?.threadId ?? s.activeThreadId;
        final detail = store == null
            ? s.activeThreadDetail
            : store.displayDetail;
        final thread = detail?.thread;
        final repo = projectId != null
            ? s.gitRepoInfo(projectId, threadId: threadId)
            : null;
        final branches = projectId != null
            ? s.gitBranches(projectId, threadId: threadId)
            : null;
        final worktrees = projectId != null
            ? s.gitWorktrees(projectId, threadId: threadId)
            : null;
        Project? project;
        for (final candidate in s.projects) {
          if (candidate.id == projectId) {
            project = candidate;
            break;
          }
        }
        return (
          projectId: projectId,
          threadId: threadId,
          sending: store?.sending ?? s.sending,
          thread: thread,
          conversationStarted:
              (detail?.messages.isNotEmpty ?? false) ||
              (detail?.totalMessages ?? 0) > 0,
          project: project,
          machines: s.federationNodes,
          selfMachineName: s.federationSelfName,
          repo: repo,
          branches: branches,
          worktrees: worktrees,
          envMode: thread?.envMode ?? 'local',
        );
      },
      builder: (context, model, _) {
        final projectId = model.projectId;
        final threadId = model.threadId;
        if (projectId != null) {
          final gitTarget = '$projectId:${threadId ?? ''}';
          if (gitTarget != _loadedGitTarget) {
            _loadedGitTarget = gitTarget;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              unawaited(state.loadGitBranchData(projectId, threadId: threadId));
            });
          }
        }
        if (projectId == null || threadId == null || threadId.isEmpty) {
          return const SizedBox.shrink();
        }

        final repo = model.repo;
        if (repo == null || !repo.isRepo || repo.branch.isEmpty) {
          return const SizedBox.shrink();
        }

        final thread = model.thread;
        final branches = model.branches ?? const [];
        final worktrees = model.worktrees ?? const [];
        final mainWorktreePath = repo.worktreePath.isNotEmpty
            ? repo.worktreePath
            : repo.toplevel;
        final activeWorktreePath = thread?.worktreePath;
        final activeWorktree = activeWorktreePath != null
            ? _findWorktree(worktrees, activeWorktreePath)
            : null;
        final isOnMainWorktree =
            model.envMode != 'worktree' ||
            activeWorktreePath == null ||
            activeWorktreePath.isEmpty ||
            activeWorktreePath == mainWorktreePath ||
            (activeWorktree != null && activeWorktree.isMain);
        final worktreeBranch = activeWorktree?.branch;
        final effectiveBranch = isOnMainWorktree
            ? repo.branch
            : (worktreeBranch?.isNotEmpty == true
                  ? worktreeBranch!
                  : (activeWorktree?.head ?? repo.branch));

        return LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 420;
            return Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Flexible(
                  child: _buildBranchButton(
                    state: state,
                    projectId: projectId,
                    threadId: threadId,
                    repo: repo,
                    branches: branches,
                    effectiveBranch: effectiveBranch,
                    isOnMainWorktree: isOnMainWorktree,
                    sending: model.sending,
                    compact: compact,
                    theme: theme,
                    l: l,
                  ),
                ),
                const SizedBox(width: 6),
                _buildMachineButton(
                  store: scopedThreadStore,
                  thread: thread,
                  conversationStarted: model.conversationStarted,
                  project: model.project,
                  machines: model.machines,
                  selfMachineName: model.selfMachineName,
                  sending: model.sending,
                  busy: _machineBusy,
                  compact: compact,
                  theme: theme,
                  l: l,
                ),
                if (repo.behind > 0) ...[
                  const SizedBox(width: 2),
                  _HeaderAction(
                    label: '↓${repo.behind}',
                    tooltip: l.pull,
                    loading: _pulling,
                    onPressed: isOnMainWorktree && !model.sending
                        ? () => _pull(state, projectId, thread?.id)
                        : null,
                  ),
                ],
                if (repo.ahead > 0) ...[
                  const SizedBox(width: 2),
                  _HeaderAction(
                    label: '↑${repo.ahead}',
                    tooltip: l.push,
                    loading: _pushing,
                    onPressed: isOnMainWorktree && !model.sending
                        ? () => _push(state, projectId, thread?.id)
                        : null,
                  ),
                ],
              ],
            );
          },
        );
      },
    );
  }

  GitBranch? _findBranch(List<GitBranch> branches, String name) {
    for (final b in branches) {
      if (b.name == name) return b;
    }
    return null;
  }

  GitWorktree? _findWorktree(List<GitWorktree> worktrees, String path) {
    for (final w in worktrees) {
      if (w.path == path) return w;
    }
    return null;
  }

  Widget _buildMachineButton({
    required ThreadStore? store,
    required Thread? thread,
    required bool conversationStarted,
    required Project? project,
    required List<FederationNode> machines,
    required String selfMachineName,
    required bool sending,
    required bool busy,
    required bool compact,
    required ThemeData theme,
    required AppLocalizations l,
  }) {
    if (thread == null) return const SizedBox.shrink();
    final projectMachine = project?.nodeId ?? 'local';
    final selected = thread.nodeId ?? projectMachine;
    final started =
        conversationStarted ||
        (thread.devinSessionId != null && thread.devinSessionId!.isNotEmpty);
    final enabled = store != null && !sending && !started && !busy;

    String machineName(String id) {
      if (id == 'local') {
        return selfMachineName.isEmpty ? l.thisComputer : selfMachineName;
      }
      for (final machine in machines) {
        if (machine.id == id) return machine.name;
      }
      return l.machineOffline;
    }

    return Tooltip(
      message: started ? l.threadMachineLocked : l.threadMachine,
      child: Builder(
        builder: (anchor) {
          return InkWell(
            key: const Key('thread_machine_menu'),
            onTap: enabled
                ? () => unawaited(
                    _openMachineMenu(
                      anchor: anchor,
                      thread: thread,
                      project: project,
                      selfMachineName: selfMachineName,
                      theme: theme,
                      l: l,
                    ),
                  )
                : null,
            child: _ToolbarButton(
              icon: Icons.computer_outlined,
              label: machineName(selected),
              compact: compact,
              foreground: theme.colorScheme.onSurfaceVariant,
              theme: theme,
              busy: busy,
            ),
          );
        },
      ),
    );
  }

  Future<void> _openMachineMenu({
    required BuildContext anchor,
    required Thread thread,
    required Project? project,
    required String selfMachineName,
    required ThemeData theme,
    required AppLocalizations l,
  }) async {
    if (_machineBusy) return;
    final store = context.read<ThreadStore?>();
    final state = context.read<AppState>();
    setState(() => _machineBusy = true);
    try {
      await state.refreshFederationNodes();
    } finally {
      if (mounted) setState(() => _machineBusy = false);
    }
    if (!mounted || !anchor.mounted) return;
    final box = anchor.findRenderObject();
    final overlay = Overlay.maybeOf(anchor)?.context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || overlay is! RenderBox) return;
    final projectMachine = project?.nodeId ?? 'local';
    final selected = thread.nodeId ?? projectMachine;
    final machines = state.federationNodes;
    final selfName = state.federationSelfName.isEmpty
        ? selfMachineName
        : state.federationSelfName;
    const offset = Offset(0, -4);
    final position = RelativeRect.fromRect(
      Rect.fromPoints(
        box.localToGlobal(offset, ancestor: overlay),
        box.localToGlobal(
          box.size.bottomRight(Offset.zero) + offset,
          ancestor: overlay,
        ),
      ),
      Offset.zero & overlay.size,
    );
    final value = await showMenu<String>(
      context: anchor,
      position: position,
      items: [
        CheckedPopupMenuItem(
          value: 'local',
          checked: selected == 'local',
          child: _MachineMenuLabel(
            name: selfName.isEmpty ? l.thisComputer : selfName,
            online: true,
            theme: theme,
          ),
        ),
        for (final machine in machines)
          CheckedPopupMenuItem(
            key: Key('thread_machine_${machine.id}'),
            value: machine.id,
            checked: selected == machine.id,
            enabled: machine.online,
            child: _MachineMenuLabel(
              name: machine.name,
              online: machine.online,
              theme: theme,
            ),
          ),
      ],
    );
    if (!mounted || value == null || store == null) return;
    final nodeId = value == projectMachine ? null : value;
    await _selectMachine(store, nodeId);
  }

  Widget _buildBranchButton({
    required AppState state,
    required int projectId,
    required String threadId,
    required GitRepoInfo repo,
    required List<GitBranch> branches,
    required String effectiveBranch,
    required bool isOnMainWorktree,
    required bool sending,
    required bool compact,
    required ThemeData theme,
    required AppLocalizations l,
  }) {
    final enabled = isOnMainWorktree && !sending;
    final foreground = theme.colorScheme.onSurfaceVariant;

    return Tooltip(
      message: enabled ? l.gitBranches : l.worktreeBranchLocked,
      child: PopupMenuButton<String?>(
        key: const Key('branch_toolbar_branch'),
        enabled: enabled,
        tooltip: '',
        offset: const Offset(0, -4),
        onSelected: (value) =>
            _onBranchMenuSelected(state, projectId, threadId, branches, value),
        itemBuilder: (context) => _buildBranchMenuItems(
          branches: branches,
          currentBranch: effectiveBranch,
          l: l,
          theme: theme,
        ),
        child: _ToolbarButton(
          icon: Icons.call_split,
          label: effectiveBranch,
          compact: compact,
          foreground: foreground,
          theme: theme,
        ),
      ),
    );
  }

  List<PopupMenuEntry<String?>> _buildBranchMenuItems({
    required List<GitBranch> branches,
    required String currentBranch,
    required AppLocalizations l,
    required ThemeData theme,
  }) {
    final items = <PopupMenuEntry<String?>>[];
    items.add(
      PopupMenuItem<String?>(
        enabled: false,
        child: Text(
          l.gitBranches,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
    items.add(const PopupMenuDivider(height: 8));

    final defaultIndex = branches.indexWhere((b) => b.isDefault);
    final defaultBranch = defaultIndex >= 0 ? branches[defaultIndex] : null;
    final others = branches.where((b) => !b.isDefault).toList();

    void addBranch(GitBranch b) {
      final isCurrent = b.name == currentBranch;
      items.add(
        CheckedPopupMenuItem(
          value: b.name,
          checked: isCurrent,
          child: _BranchItem(branch: b, isCurrent: isCurrent, theme: theme),
        ),
      );
    }

    if (defaultBranch != null) addBranch(defaultBranch);
    for (final b in others) {
      addBranch(b);
    }

    if (branches.isEmpty && currentBranch.isNotEmpty) {
      items.add(
        PopupMenuItem<String?>(
          value: currentBranch,
          enabled: false,
          child: _BranchItem(
            name: currentBranch,
            isCurrent: true,
            theme: theme,
          ),
        ),
      );
    }

    items.add(const PopupMenuDivider(height: 8));
    items.add(
      PopupMenuItem<String?>(
        key: const Key('branch_create_menu_item'),
        value: _kCreateBranch,
        child: Row(
          children: [
            Icon(Icons.add, size: 16, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            Text(l.createBranch),
          ],
        ),
      ),
    );
    return items;
  }

  Future<void> _selectMachine(ThreadStore store, String? nodeId) async {
    if (_machineBusy) return;
    setState(() => _machineBusy = true);
    try {
      final state = context.read<AppState>();
      await store.setMachine(nodeId);
      if (!mounted) return;
      await state.loadGitBranchData(store.projectId, threadId: store.threadId);
      await state.ensureModelsFor(state.selectedProvider, threadStore: store);
    } finally {
      if (mounted) setState(() => _machineBusy = false);
    }
  }

  Future<void> _onBranchMenuSelected(
    AppState state,
    int projectId,
    String threadId,
    List<GitBranch> branches,
    String? value,
  ) async {
    if (value == null) return;
    if (value == _kCreateBranch) {
      if (!mounted) return;
      await _showCreateBranchDialog(
        context,
        state,
        projectId,
        threadId,
        branches,
      );
      return;
    }
    final branch = _findBranch(branches, value);
    if (branch == null) return;
    final ok = await state.gitCheckout(
      projectId,
      branch.name,
      track: branch.isRemote,
      threadId: threadId,
    );
    if (!ok) return;
    final repo = state.gitRepoInfo(projectId, threadId: threadId);
    final current = repo?.branch ?? branch.name;
    if (current.isNotEmpty) {
      await state.setThreadGit(threadId, branch: current);
    }
  }

  Future<void> _showCreateBranchDialog(
    BuildContext context,
    AppState state,
    int projectId,
    String threadId,
    List<GitBranch> branches,
  ) async {
    final l = l10n(context);
    final branchNames = branches.map((b) => b.name).toList();
    String? base;
    var name = '';
    var submitting = false;
    var error = '';

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setState) {
            Future<void> submit(bool switchBranch) async {
              if (name.trim().isEmpty) return;
              setState(() {
                submitting = true;
                error = '';
              });
              final ok = await state.gitCreateBranch(
                projectId,
                name.trim(),
                base: base?.trim(),
                switchBranch: switchBranch,
                threadId: threadId,
              );
              if (!dialogContext.mounted) return;
              if (ok) {
                Navigator.of(dialogContext).pop();
                if (switchBranch) {
                  final currentRepo = state.gitRepoInfo(
                    projectId,
                    threadId: threadId,
                  );
                  final current = currentRepo?.branch ?? name;
                  if (current.isNotEmpty) {
                    await state.setThreadGit(threadId, branch: current);
                  }
                }
                return;
              }
              setState(() {
                submitting = false;
                error = state.globalError;
              });
            }

            return AlertDialog(
              scrollable: true,
              title: Text(l.createBranch),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      enabled: !submitting,
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: l.branchName,
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (v) => setState(() => name = v),
                    ),
                    const SizedBox(height: 16),
                    InputDecorator(
                      decoration: InputDecoration(
                        labelText: l.baseBranchOptional,
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String?>(
                          isExpanded: true,
                          isDense: true,
                          value: base,
                          hint: Text(l.none),
                          items: [
                            DropdownMenuItem<String?>(
                              value: null,
                              child: Text(l.none),
                            ),
                            ...branchNames.map(
                              (name) => DropdownMenuItem<String?>(
                                value: name,
                                child: Text(name),
                              ),
                            ),
                          ],
                          onChanged: submitting
                              ? null
                              : (v) => setState(() => base = v),
                        ),
                      ),
                    ),
                    if (error.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      ErrorPrompt(message: error),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: submitting
                      ? null
                      : () => Navigator.of(context).pop(),
                  child: Text(l.close),
                ),
                OutlinedButton(
                  onPressed: submitting || name.trim().isEmpty
                      ? null
                      : () => submit(false),
                  child: submitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(l.createBranch),
                ),
                FilledButton(
                  onPressed: submitting || name.trim().isEmpty
                      ? null
                      : () => submit(true),
                  child: submitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(l.createAndSwitchBranch),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _pull(AppState state, int projectId, String? threadId) async {
    setState(() => _pulling = true);
    try {
      await state.gitPull(projectId, threadId: threadId);
    } finally {
      if (mounted) setState(() => _pulling = false);
    }
  }

  Future<void> _push(AppState state, int projectId, String? threadId) async {
    setState(() => _pushing = true);
    try {
      await state.gitPush(projectId, threadId: threadId);
    } finally {
      if (mounted) setState(() => _pushing = false);
    }
  }
}

class _ToolbarButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool compact;
  final Color? foreground;
  final ThemeData theme;
  final bool busy;

  const _ToolbarButton({
    required this.icon,
    required this.label,
    required this.compact,
    required this.foreground,
    required this.theme,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (busy)
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: foreground?.withValues(alpha: 0.85),
              ),
            )
          else
            Icon(icon, size: 14, color: foreground?.withValues(alpha: 0.85)),
          if (!compact) ...[
            const SizedBox(width: 4),
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 160),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: foreground,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(width: 2),
          Icon(
            Icons.arrow_drop_down,
            size: 16,
            color: foreground?.withValues(alpha: 0.6),
          ),
        ],
      ),
    );
  }
}
