part of '../settings_page.dart';

class _SettingsRow extends StatelessWidget {
  final String label;
  final String value;
  final Widget trailing;
  const _SettingsRow({
    required this.label,
    required this.value,
    this.trailing = const SizedBox.shrink(),
  });

  bool get _hasTrailing {
    final widget = trailing;
    return widget is! SizedBox || widget.width != 0 || widget.height != 0;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (_hasTrailing) ...[const SizedBox(width: 12), trailing],
        ],
      ),
    );
  }
}
