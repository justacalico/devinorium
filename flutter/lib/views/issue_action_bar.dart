import 'package:flutter/material.dart';

import '../issue/issue_models.dart';
import '../l10n/l10n.dart';

class IssueActionBar extends StatefulWidget {
  final IssueDetail detail;
  final Future<void> Function(IssueAction action) onAction;

  const IssueActionBar({
    super.key,
    required this.detail,
    required this.onAction,
  });

  @override
  State<IssueActionBar> createState() => _IssueActionBarState();
}

class _IssueActionBarState extends State<IssueActionBar> {
  IssueAction? _pending;
  bool _confirming = false;
  String? _error;

  @override
  void didUpdateWidget(IssueActionBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.detail != widget.detail) _error = null;
  }

  Future<void> _run(IssueAction action) async {
    if (_pending != null || _confirming) return;
    final l = l10n(context);

    if (action == IssueAction.close) {
      setState(() {
        _confirming = true;
        _error = null;
      });
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: Text(l.closeIssueConfirm),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l.closeIssue),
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
    if (detail.state.isEmpty) return const SizedBox.shrink();

    final busy = _pending != null || _confirming;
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
    final secondaryStyle = OutlinedButton.styleFrom(
      minimumSize: const Size(0, 30),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      iconSize: 18,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
      foregroundColor: theme.colorScheme.onSurface,
      backgroundColor: theme.colorScheme.onSurface.withValues(alpha: 0.05),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(7)),
      ),
    );

    final buttons = <Widget>[
      if (detail.isOpen)
        OutlinedButton.icon(
          style: secondaryStyle,
          onPressed: busy ? null : () => _run(IssueAction.close),
          icon: const Icon(Icons.block, size: 18),
          label: Text(l10n(context).closeIssue),
        ),
      if (detail.isClosed)
        FilledButton.icon(
          style: primaryStyle,
          onPressed: busy ? null : () => _run(IssueAction.reopen),
          icon: const Icon(Icons.restart_alt, size: 18),
          label: Text(l10n(context).reopenIssue),
        ),
    ];

    if (buttons.isEmpty) return const SizedBox.shrink();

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
                  l10n(context).working,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 6),
            Text(
              _error!,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
