part of '../settings_page.dart';

class _MachineSharingSection extends StatelessWidget {
  const _MachineSharingSection();

  Future<void> _setEnabled(
    BuildContext context,
    AppState state,
    bool enabled,
  ) async {
    final error = await state.setMachineSharingEnabled(enabled);
    if (error != null && context.mounted) state.setGlobalError(error);
  }

  Future<void> _repair(BuildContext context, AppState state) async {
    final error = await state.repairMachineSharing();
    if (error != null && context.mounted) state.setGlobalError(error);
  }

  Future<void> _setStartup(
    BuildContext context,
    AppState state,
    bool enabled,
  ) async {
    final error = await state.setMachineSharingStartup(enabled);
    if (error != null && context.mounted) state.setGlobalError(error);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);
    final state = context.read<AppState>();
    return Selector<
      AppState,
      ({
        bool available,
        bool busy,
        bool isOwner,
        MachineSharingStatus? sharing,
        MachineSharingStartupStatus startup,
      })
    >(
      selector: (_, s) => (
        available: s.machineSharingAvailable,
        busy: s.machineSharingBusy,
        isOwner: s.isOwner,
        sharing: s.machineSharing,
        startup: s.machineSharingStartup,
      ),
      builder: (context, model, _) {
        if (!model.available || !model.isOwner || kIsWeb) {
          return const SizedBox.shrink();
        }
        final sharing = model.sharing ?? const MachineSharingStatus();
        final color = sharing.running
            ? SemanticColors.of(context).success
            : theme.colorScheme.onSurfaceVariant;
        return _SectionCard(
          title: l.machineSharingTitle,
          children: [
            Text(
              l.machineSharingHint,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              key: const Key('machine_sharing_switch'),
              contentPadding: EdgeInsets.zero,
              title: Text(l.machineSharingEnable),
              subtitle: Text(
                sharing.detail.isEmpty ? sharing.health : sharing.detail,
                style: TextStyle(color: color),
              ),
              value: sharing.running,
              onChanged: model.busy
                  ? null
                  : (value) => unawaited(_setEnabled(context, state, value)),
            ),
            if (sharing.running && !sharing.paired) ...[
              if (sharing.pairingCode.isNotEmpty)
                _SettingsRow(label: l.pairingCode, value: sharing.pairingCode),
              if (sharing.url.isNotEmpty)
                _SettingsRow(label: l.nodeUrl, value: sharing.url),
            ],
            if (model.startup.supported)
              CheckboxListTile(
                key: const Key('machine_sharing_startup'),
                contentPadding: EdgeInsets.zero,
                title: Text(l.machineSharingStartup),
                value: model.startup.enabled,
                onChanged: (value) =>
                    unawaited(_setStartup(context, state, value ?? false)),
              ),
            Row(
              children: [
                TextButton.icon(
                  key: const Key('machine_sharing_repair'),
                  onPressed: sharing.running
                      ? () => unawaited(_repair(context, state))
                      : null,
                  icon: const Icon(Icons.build_outlined, size: 18),
                  label: Text(l.machineSharingRepair),
                ),
              ],
            ),
            if (sharing.events.isNotEmpty)
              ExpansionTile(
                key: const Key('machine_sharing_logs'),
                tilePadding: EdgeInsets.zero,
                title: Text(l.machineSharingLogs),
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SelectableText(
                      sharing.events.reversed.take(12).join('\n'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                ],
              ),
          ],
        );
      },
    );
  }
}
