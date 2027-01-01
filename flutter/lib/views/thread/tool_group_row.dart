part of '../thread_page.dart';

/// Collapsed summary for a streak of finished tool calls. Expands to show the
/// individual tool rows.
class _ToolGroupRow extends StatefulWidget {
  final List<ToolCallData> tools;
  const _ToolGroupRow({super.key, required this.tools});

  @override
  State<_ToolGroupRow> createState() => _ToolGroupRowState();
}

class _ToolGroupRowState extends State<_ToolGroupRow> {
  bool _expanded = false;

  String _summary(AppLocalizations l) {
    final c = toolGroupFacts(widget.tools);
    final cars = <String>[];
    if (c.edits > 0) {
      if (c.editedNames.isNotEmpty && c.editedNames.length <= 2) {
        cars.add('${l.activityEdited} ${c.editedNames.join(', ')}');
      } else {
        cars.add('${l.activityEdited} ${l.activityFiles(c.edits)}');
      }
    }
    if (c.commands > 0) {
      cars.add('${l.activityRan} ${l.activityCommands(c.commands)}');
    }
    if (c.others > 0) {
      cars.add('${l.activityUsed} ${l.activityTools(c.others)}');
    }
    if (c.reads > 0 || c.searches > 0) {
      final bits = <String>[
        if (c.reads > 0) l.activityFiles(c.reads),
        if (c.searches > 0) l.activitySearches(c.searches),
      ];
      final verb = c.reads > 0 ? l.activityRead : l.activityExplored;
      cars.add('$verb ${bits.join(', ')}');
    }
    return cars.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);
    final hasFailed = widget.tools.any((t) => t.status == 'failed');
    final label = _summary(l);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: () => setState(() => _expanded = !_expanded),
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (hasFailed)
                  Icon(
                    Icons.error_outline,
                    size: 14,
                    color: theme.colorScheme.error,
                  ),
                Icon(
                  _expanded ? Icons.expand_less : Icons.expand_more,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
        if (_expanded)
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < widget.tools.length; i++)
                  _ToolCallItem(key: ValueKey(i), tool: widget.tools[i]),
              ],
            ),
          ),
      ],
    );
  }
}
