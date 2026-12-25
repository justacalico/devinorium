part of '../sidebar.dart';

class _StatusFilter extends StatelessWidget {
  final _ThreadStatusFilter value;
  final ValueChanged<_ThreadStatusFilter> onChanged;

  const _StatusFilter({required this.value, required this.onChanged});

  String _label(AppLocalizations l, _ThreadStatusFilter filter) {
    return switch (filter) {
      _ThreadStatusFilter.all => l.statusFilterAll,
      _ThreadStatusFilter.running => l.active,
      _ThreadStatusFilter.done => l.threadStatusDone,
      _ThreadStatusFilter.failed => l.threadStatusFailed,
    };
  }

  Color _color(ThemeData theme, _ThreadStatusFilter filter) {
    return switch (filter) {
      _ThreadStatusFilter.all => theme.colorScheme.primary,
      _ThreadStatusFilter.running => threadStatusStyle(theme, 'running').color,
      _ThreadStatusFilter.done => threadStatusStyle(theme, 'done').color,
      _ThreadStatusFilter.failed => threadStatusStyle(theme, 'failed').color,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);

    Widget chip(_ThreadStatusFilter filter) {
      final color = _color(theme, filter);
      final selected = value == filter;
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Material(
          color: selected
              ? color.withValues(alpha: 0.14)
              : theme.colorScheme.surfaceContainer,
          shape: StadiumBorder(
            side: BorderSide(
              color: selected
                  ? color.withValues(alpha: 0.75)
                  : theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: Key('status_filter_${filter.name}'),
            onTap: () => onChanged(filter),
            child: SizedBox(
              height: 28,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _label(l, filter),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: selected
                            ? theme.colorScheme.onSurface
                            : theme.colorScheme.onSurfaceVariant,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      key: const Key('status_filter'),
      height: 30,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            chip(_ThreadStatusFilter.all),
            chip(_ThreadStatusFilter.running),
            chip(_ThreadStatusFilter.done),
            chip(_ThreadStatusFilter.failed),
          ],
        ),
      ),
    );
  }
}
