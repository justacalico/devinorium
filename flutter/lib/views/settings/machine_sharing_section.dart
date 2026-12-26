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

  Future<void> _newCode(BuildContext context, AppState state) async {
    final error = await state.issueMachinePairingCode();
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

  String _pairingPayload(MachineSharingStatus sharing) {
    return 'devinorium://pair?url=${Uri.encodeComponent(sharing.url)}&code=${Uri.encodeComponent(sharing.pairingCode)}';
  }

  void _copyPairingPayload(BuildContext context, MachineSharingStatus sharing) {
    Clipboard.setData(ClipboardData(text: _pairingPayload(sharing)));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n(context).copied)));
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
        if (!model.available || !model.isOwner) {
          return const SizedBox.shrink();
        }
        final sharing = model.sharing ?? const MachineSharingStatus();
        final statusColor = sharing.running
            ? SemanticColors.of(context).success
            : theme.colorScheme.onSurfaceVariant;
        final hasCode = sharing.running && sharing.pairingCode.isNotEmpty;
        return _SectionCard(
          title: l.machineSharingTitle,
          children: [
            Text(
              l.machineSharingHint,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                FilledButton.tonalIcon(
                  key: const Key('machine_sharing_toggle'),
                  onPressed: model.busy
                      ? null
                      : () => unawaited(
                          _setEnabled(context, state, !sharing.running),
                        ),
                  icon: Icon(
                    sharing.running
                        ? Icons.stop_circle_outlined
                        : Icons.qr_code_2,
                    size: 18,
                  ),
                  label: Text(
                    sharing.running ? l.stop : l.machineSharingEnable,
                  ),
                ),
                if (model.busy) ...[
                  const SizedBox(width: 12),
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ],
                const Spacer(),
                Text(
                  !sharing.running
                      ? l.off
                      : sharing.paired
                      ? l.machineAlreadyPaired
                      : l.machineSharingReadyToPair,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: statusColor,
                  ),
                ),
              ],
            ),
            if (hasCode) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final compact = constraints.maxWidth < 460;
                    final code = Column(
                      crossAxisAlignment: compact
                          ? CrossAxisAlignment.center
                          : CrossAxisAlignment.start,
                      children: [
                        Text(
                          l.machinePairingReady,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 10),
                        SelectableText(
                          sharing.pairingCode,
                          style: theme.textTheme.displaySmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: 8,
                            fontFamily: 'monospace',
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            TextButton.icon(
                              key: const Key('machine_pairing_copy'),
                              onPressed: () =>
                                  _copyPairingPayload(context, sharing),
                              icon: const Icon(Icons.copy, size: 17),
                              label: Text(l.copy),
                            ),
                            TextButton.icon(
                              key: const Key('machine_pairing_new_code'),
                              onPressed: model.busy
                                  ? null
                                  : () => unawaited(_newCode(context, state)),
                              icon: const Icon(Icons.refresh, size: 17),
                              label: Text(l.machinePairingNewCode),
                            ),
                          ],
                        ),
                      ],
                    );
                    final qr = Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: QrImageView(
                        data: _pairingPayload(sharing),
                        size: 128,
                        backgroundColor: Colors.white,
                      ),
                    );
                    if (compact) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [qr, const SizedBox(height: 16), code],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        qr,
                        const SizedBox(width: 20),
                        Expanded(child: code),
                      ],
                    );
                  },
                ),
              ),
            ] else if (sharing.running) ...[
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('machine_pairing_show_code'),
                  onPressed: model.busy
                      ? null
                      : () => unawaited(_newCode(context, state)),
                  icon: const Icon(Icons.pin_outlined, size: 18),
                  label: Text(l.machinePairingShowCode),
                ),
              ),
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
