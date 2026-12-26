part of '../settings_page.dart';

class _ProviderTile extends StatefulWidget {
  final AppState state;
  final ProviderInfo provider;

  const _ProviderTile({required this.state, required this.provider});

  @override
  State<_ProviderTile> createState() => _ProviderTileState();
}

class _ProviderTileState extends State<_ProviderTile> {
  bool _testing = false;

  ProviderInfo get provider => widget.provider;

  Future<void> _toggle(bool enabled) async {
    await widget.state.updateProviderInstance(provider.id, enabled: enabled);
  }

  Future<void> _test() async {
    setState(() => _testing = true);
    try {
      await widget.state.testProviderInstance(provider.id);
      if (mounted) {
        showAppMessage(
          context,
          l10n(context).providerIsReachable,
          kind: MessageKind.success,
        );
      }
    } catch (e) {
      if (mounted) {
        showAppMessage(
          context,
          l10n(context).providerTestFailed('$e'),
          kind: MessageKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _delete() async {
    final l = l10n(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(l.deleteProviderInstanceConfirm(provider.displayName)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l.delete),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.state.deleteProviderInstance(provider.id);
    }
  }

  Color _statusColor(BuildContext context, ProviderVersion? version) {
    final theme = Theme.of(context);
    final semantic = SemanticColors.of(context);
    if (!provider.enabled) return theme.colorScheme.onSurfaceVariant;
    if (!provider.isAvailable) return theme.colorScheme.error;
    if (version?.updateAvailable == true) return semantic.warning;
    return semantic.success;
  }

  String _details(AppLocalizations l, ProviderVersion? version) {
    final parts = <String>[];
    final command = provider.commandPath?.trim() ?? '';
    if (command.isNotEmpty) parts.add(command);
    if (!provider.enabled) {
      parts.add(l.disabled);
    } else if (!provider.isAvailable) {
      final message = provider.message?.trim() ?? '';
      parts.add(message.isNotEmpty ? message : l.providerUnavailable);
    } else {
      final installed = version?.installedVersion ?? provider.version;
      final latest = version?.latestVersion;
      if (installed != null && installed.isNotEmpty) parts.add(installed);
      if (version?.updateAvailable == true &&
          latest != null &&
          latest.isNotEmpty) {
        parts.add(l.providerUpdateAvailable(latest));
      } else if (installed != null &&
          installed.isNotEmpty &&
          latest != null &&
          latest.isNotEmpty) {
        parts.add(l.providerUpToDate);
      }
    }
    return parts.isEmpty ? l.noValue : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);
    final version = widget.state.providerVersionFor(provider.id);
    final statusColor = _statusColor(context, version);
    final actions = widget.state.isOwner
        ? [
            Switch(
              key: Key('provider_instance_enabled_${provider.id}'),
              value: provider.enabled,
              onChanged: (value) => unawaited(_toggle(value)),
            ),
            TextButton(
              key: Key('provider_instance_test_${provider.id}'),
              onPressed: _testing ? null : () => unawaited(_test()),
              child: _testing
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(l.test),
            ),
            IconButton(
              key: Key('provider_instance_edit_${provider.id}'),
              tooltip: l.editProviderInstance,
              onPressed: () => unawaited(
                showProviderInstanceDialog(
                  context,
                  widget.state,
                  instance: provider,
                ),
              ),
              icon: const Icon(Icons.edit_outlined, size: 20),
            ),
            if (!provider.builtin)
              IconButton(
                key: Key('provider_instance_delete_${provider.id}'),
                tooltip: l.delete,
                onPressed: () => unawaited(_delete()),
                icon: Icon(
                  Icons.delete_outline,
                  size: 20,
                  color: theme.colorScheme.error,
                ),
              ),
          ]
        : const <Widget>[];

    final content = Row(
      children: [
        ProviderIcon(
          providerId: provider.id,
          driver: provider.driver,
          icon: provider.icon,
          accentColor: provider.accentColor,
          size: 22,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                provider.displayName,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: statusColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      _details(l, version),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 360 && actions.isNotEmpty) {
            return Column(
              children: [
                content,
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: actions,
                ),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: content),
              ...actions,
            ],
          );
        },
      ),
    );
  }
}
