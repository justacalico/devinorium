part of '../settings_page.dart';

class _ComputerUseSection extends StatelessWidget {
  const _ComputerUseSection();

  Future<void> _setEnabled(
    BuildContext context,
    AppState state,
    bool enabled,
  ) async {
    final error = await state.setComputerUseEnabled(enabled);
    if (error != null && context.mounted) state.setGlobalError(error);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);
    final state = context.read<AppState>();
    return Selector<AppState, ({bool? enabled, bool busy, bool isOwner})>(
      selector: (_, s) => (
        enabled: s.computerUseEnabled,
        busy: s.computerUseBusy,
        isOwner: s.isOwner,
      ),
      builder: (context, model, _) {
        final enabled = model.enabled;
        if (!model.isOwner || enabled == null) {
          return const SizedBox.shrink();
        }
        return _SectionCard(
          title: l.computerUseTitle,
          children: [
            Text(
              l.computerUseHint,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            SwitchListTile(
              key: const Key('computer_use_toggle'),
              contentPadding: EdgeInsets.zero,
              title: Text(l.computerUseEnabled),
              value: enabled,
              onChanged: model.busy
                  ? null
                  : (value) => unawaited(_setEnabled(context, state, value)),
            ),
          ],
        );
      },
    );
  }
}
