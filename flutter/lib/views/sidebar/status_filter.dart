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

  Widget _dot(Color color) {
    return Container(
      width: 7,
      height: 7,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);

    return MenuAnchor(
      onClose: () => _clearMenuFocus(context),
      menuChildren: [
        for (final filter in _ThreadStatusFilter.values)
          MenuItemButton(
            key: Key('status_filter_${filter.name}'),
            leadingIcon: _dot(_color(theme, filter)),
            trailingIcon: value == filter
                ? const Icon(Icons.check, size: 18)
                : null,
            onPressed: () => onChanged(filter),
            child: Text(_label(l, filter)),
          ),
      ],
      builder: (context, controller, child) {
        return Material(
          color: theme.colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(8),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const Key('status_filter'),
            onTap: () {
              if (controller.isOpen) {
                controller.close();
              } else {
                controller.open();
              }
            },
            child: SizedBox(
              height: 36,
              child: Row(
                children: [
                  const SizedBox(width: 12),
                  _dot(_color(theme, value)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _label(l, value),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                  Icon(
                    Icons.arrow_drop_down,
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
