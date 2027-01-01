import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../merge_request/merge_request_models.dart';
import '../widgets/error_prompt.dart';

/// Buttons that change the state of a merge request.
///
/// Owns the in-flight and error state so a failed action does not wipe out the
/// loaded merge request.
class MergeRequestActionBar extends StatefulWidget {
  final MergeRequestDetail detail;
  final Future<void> Function(MergeRequestAction action) onAction;

  const MergeRequestActionBar({
    super.key,
    required this.detail,
    required this.onAction,
  });

  @override
  State<MergeRequestActionBar> createState() => _MergeRequestActionBarState();
}

class _MergeRequestActionBarState extends State<MergeRequestActionBar> {
  MergeRequestAction? _pending;
  bool _confirming = false;
  String? _error;

  @override
  void didUpdateWidget(MergeRequestActionBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A reload means the failure the user saw is no longer current.
    if (oldWidget.detail != widget.detail) _error = null;
  }

  Future<void> _run(MergeRequestAction action) async {
    final l = l10n(context);
    final (needsConfirm, confirmLabel) = switch (action) {
      MergeRequestAction.merge => (l.mergeMergeRequestConfirm, l.merge),
      MergeRequestAction.close => (
        l.closeMergeRequestConfirm,
        l.closeMergeRequest,
      ),
      _ => (null, null),
    };
    if (_pending != null || _confirming) return;
    if (needsConfirm != null) {
      setState(() {
        _confirming = true;
        _error = null;
      });
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: Text(needsConfirm),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(confirmLabel!),
            ),
          ],
        ),
      );
      if (mounted) setState(() => _confirming = false);
      if (confirmed != true || !mounted) return;
    }
    setState(() {
      _pending = action;
      _error = null;
    });
    try {
      await widget.onAction(action);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _pending = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final detail = widget.detail;
    if (detail.isMerged || detail.state.isEmpty) return const SizedBox.shrink();

    final busy = _pending != null || _confirming;
    final latest = detail.pipelines.isNotEmpty ? detail.pipelines.first : null;
    final showAutoMerge =
        detail.canMerge &&
        !detail.mergeWhenPipelineSucceeds &&
        (latest?.isActive ?? false);
    final showCancelAutoMerge =
        detail.isOpen && detail.mergeWhenPipelineSucceeds;

    final primaryStyle = FilledButton.styleFrom(
      minimumSize: const Size(0, 30),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      iconSize: 18,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(7)),
      ),
    );
    final secondaryStyle =
        OutlinedButton.styleFrom(
          minimumSize: const Size(0, 30),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          iconSize: 18,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
          foregroundColor: theme.colorScheme.onSurface,
          backgroundColor: theme.colorScheme.onSurface.withValues(alpha: 0.05),
          disabledForegroundColor: theme.colorScheme.onSurface.withValues(
            alpha: 0.38,
          ),
          disabledBackgroundColor: theme.colorScheme.onSurface.withValues(
            alpha: 0.02,
          ),
          disabledIconColor: theme.colorScheme.onSurface.withValues(
            alpha: 0.38,
          ),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(7)),
          ),
        ).copyWith(
          side: WidgetStateProperty.resolveWith((states) {
            final dim = states.contains(WidgetState.disabled);
            return BorderSide(
              color: dim
                  ? theme.colorScheme.outlineVariant.withValues(alpha: 0.5)
                  : theme.colorScheme.outlineVariant,
            );
          }),
        );

    final buttons = <Widget>[
      if (detail.isOpen &&
          detail.hasMergePermission &&
          !detail.mergeWhenPipelineSucceeds)
        FilledButton.icon(
          style: primaryStyle,
          onPressed: busy || !detail.canMerge
              ? null
              : () => _run(MergeRequestAction.merge),
          icon: const Icon(Icons.merge, size: 18),
          label: Text(l10n(context).merge),
        ),
      if (showAutoMerge)
        OutlinedButton.icon(
          style: secondaryStyle,
          onPressed: busy
              ? null
              : () => _run(MergeRequestAction.mergeWhenPipelineSucceeds),
          icon: const Icon(Icons.schedule, size: 18),
          label: Text(l10n(context).mergeWhenPipelineSucceeds),
        ),
      if (showCancelAutoMerge)
        OutlinedButton.icon(
          style: secondaryStyle,
          onPressed: busy
              ? null
              : () => _run(MergeRequestAction.cancelAutoMerge),
          icon: const Icon(Icons.cancel, size: 18),
          label: Text(l10n(context).cancelAutoMerge),
        ),
      if (detail.isOpen)
        OutlinedButton.icon(
          style: secondaryStyle,
          onPressed: busy ? null : () => _run(MergeRequestAction.close),
          icon: const Icon(Icons.block, size: 18),
          label: Text(l10n(context).closeMergeRequest),
        ),
      if (detail.isClosed)
        FilledButton.icon(
          style: primaryStyle,
          onPressed: busy ? null : () => _run(MergeRequestAction.reopen),
          icon: const Icon(Icons.restart_alt, size: 18),
          label: Text(l10n(context).reopenMergeRequest),
        ),
    ];

    if (buttons.isEmpty) return const SizedBox.shrink();

    final hint = _hint(context, detail);

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(spacing: 6, runSpacing: 6, children: buttons),
              ),
              if (_pending != null) ...[
                const SizedBox(width: 12),
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 8),
                Text(
                  l10n(context).mergeRequestWorking,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
          if (hint != null) ...[
            const SizedBox(height: 6),
            Text(
              hint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 6),
            ErrorPrompt(message: _error!, maxLines: 3),
          ],
        ],
      ),
    );
  }

  String? _hint(BuildContext context, MergeRequestDetail detail) {
    if (!detail.hasMergePermission) return null;
    if (detail.isOpen && detail.draft) {
      return l10n(context).mergeRequestDraftBlocked;
    }
    if (detail.isOpen && detail.hasConflicts) {
      return l10n(context).mergeRequestConflictsBlocked;
    }
    if (detail.isOpen && detail.mergeWhenPipelineSucceeds) {
      return l10n(context).mergeRequestAutoMergeSet;
    }
    return null;
  }
}
