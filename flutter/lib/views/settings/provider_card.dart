part of '../settings_page.dart';

String _providerName(List<ProviderInfo> providers, String id) {
  for (final p in providers) {
    if (p.id == id) return p.displayName;
  }
  return id.isEmpty ? '—' : id;
}

class _ProviderCard extends StatelessWidget {
  final AppState state;
  const _ProviderCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final user = state.user;
    final providers = state.providers;
    final l = l10n(context);

    return _SectionCard(
      title: l.provider,
      children: [
        _SettingsRow(
          label: l.provider,
          value: _providerName(providers, user?.providerId ?? ''),
          trailing: _ProviderDropdown(state: state),
        ),
        if (state.isOwner) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              key: const Key('add_provider_instance'),
              onPressed: () => unawaited(
                showDialog<void>(
                  context: context,
                  builder: (_) => _ProviderInstanceDialog(state: state),
                ),
              ),
              icon: const Icon(Icons.add, size: 18),
              label: Text(l.addProviderInstance),
            ),
          ),
        ],
        for (final p in providers) ...[
          const Divider(),
          _ProviderInstanceRow(state: state, provider: p),
        ],
        if (providers.isEmpty && (user?.providerId ?? '').isNotEmpty) ...[
          const Divider(),
          _ProviderVersionRow(state: state, providerId: user!.providerId),
        ],
      ],
    );
  }
}

class _ProviderVersionRow extends StatelessWidget {
  final AppState state;
  final String providerId;
  const _ProviderVersionRow({required this.state, required this.providerId});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final l = l10n(context);
        final theme = Theme.of(context);
        final version = state.providerVersionFor(providerId);
        final installed = version?.installedVersion;
        final latest = version?.latestVersion;

        Widget trailing;
        if (version != null && version.updateAvailable && latest != null) {
          trailing = Chip(
            label: Text(l.providerUpdateAvailable(latest)),
            visualDensity: VisualDensity.compact,
          );
        } else if (installed != null && latest != null) {
          trailing = Text(
            l.providerUpToDate,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          );
        } else {
          trailing = const SizedBox.shrink();
        }

        return _SettingsRow(
          label: l.providerVersion,
          value: installed ?? l.noValue,
          trailing: trailing,
        );
      },
    );
  }
}

class _ProviderDropdown extends StatelessWidget {
  final AppState state;
  const _ProviderDropdown({required this.state});

  @override
  Widget build(BuildContext context) {
    final providers = state.providers;
    final currentId = state.user?.providerId ?? '';
    if (providers.isEmpty) return const SizedBox.shrink();

    final ids = providers.map((p) => p.id).toSet();
    final effectiveId = ids.contains(currentId)
        ? currentId
        : providers.first.id;

    return DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        key: const Key('settings_provider_dropdown'),
        value: effectiveId,
        isDense: true,
        items: providers
            .map(
              (p) => DropdownMenuItem(
                value: p.id,
                enabled: p.isAvailable,
                child: Opacity(
                  opacity: p.isAvailable ? 1.0 : 0.5,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ProviderIcon(
                        providerId: p.id,
                        driver: p.driver,
                        icon: p.icon,
                        accentColor: p.accentColor,
                        size: 16,
                      ),
                      const SizedBox(width: 8),
                      Text(p.displayName),
                    ],
                  ),
                ),
              ),
            )
            .toList(),
        onChanged: (id) {
          if (id != null && id != currentId) {
            final user = state.user;
            if (user != null) {
              state.saveProvider(providerId: id);
            }
          }
        },
      ),
    );
  }
}

class _ProviderInstanceRow extends StatelessWidget {
  final AppState state;
  final ProviderInfo provider;
  const _ProviderInstanceRow({required this.state, required this.provider});

  Future<void> _toggle(bool enabled) async {
    await state.updateProviderInstance(provider.id, enabled: enabled);
  }

  Future<void> _delete(BuildContext context) async {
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
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l.delete),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await state.deleteProviderInstance(provider.id);
    }
  }

  Future<void> _probe(BuildContext context) async {
    final probe = await state.probeProviderInstance(provider.id);
    if (!context.mounted || probe == null) return;
    final l = l10n(context);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.probeProvider),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              probe.healthy
                  ? l.providerIsReachable
                  : probe.healthError ?? l.providerUnavailable,
            ),
            if (probe.installedVersion != null)
              Text('${l.providerVersion}: ${probe.installedVersion}'),
            if (probe.models.isNotEmpty)
              Text(probe.models.map((model) => model.label).join(', ')),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l.cancel),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);
    final message = provider.message?.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ProviderIcon(
              providerId: provider.id,
              driver: provider.driver,
              icon: provider.icon,
              accentColor: provider.accentColor,
              size: 18,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                provider.displayName,
                style: theme.textTheme.labelLarge,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (provider.driverName.isNotEmpty) ...[
              const SizedBox(width: 8),
              Text(
                provider.driverName,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (!provider.enabled) ...[
              const SizedBox(width: 8),
              Text(
                l.disabled,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ] else if (!provider.isAvailable) ...[
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  message?.isNotEmpty == true
                      ? message!
                      : l.providerUnavailable,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
            if (state.isOwner) ...[
              const Spacer(),
              Switch(
                key: Key('provider_instance_enabled_${provider.id}'),
                value: provider.enabled,
                onChanged: (value) => unawaited(_toggle(value)),
              ),
              IconButton(
                key: Key('provider_instance_edit_${provider.id}'),
                tooltip: l.editProviderInstance,
                icon: const Icon(Icons.edit_outlined, size: 19),
                onPressed: () => unawaited(
                  showDialog<void>(
                    context: context,
                    builder: (_) => _ProviderInstanceDialog(
                      state: state,
                      instance: provider,
                    ),
                  ),
                ),
              ),
              IconButton(
                key: Key('provider_instance_probe_${provider.id}'),
                tooltip: l.probeProvider,
                icon: const Icon(Icons.troubleshoot_outlined, size: 19),
                onPressed: () => unawaited(_probe(context)),
              ),
              if (!provider.builtin)
                IconButton(
                  key: Key('provider_instance_delete_${provider.id}'),
                  tooltip: l.delete,
                  icon: const Icon(Icons.delete_outline, size: 19),
                  onPressed: () => unawaited(_delete(context)),
                ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        if (state.isOwner) ...[
          _ProviderCommandField(state: state, provider: provider),
          const SizedBox(height: 12),
        ] else if ((provider.commandPath ?? '').isNotEmpty) ...[
          SelectableText(
            provider.commandPath!,
            style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
          ),
          const SizedBox(height: 12),
        ],
        _ProviderVersionRow(state: state, providerId: provider.id),
      ],
    );
  }
}

class _ProviderCommandField extends StatefulWidget {
  final AppState state;
  final ProviderInfo provider;
  const _ProviderCommandField({required this.state, required this.provider});

  @override
  State<_ProviderCommandField> createState() => _ProviderCommandFieldState();
}

class _ProviderCommandFieldState extends State<_ProviderCommandField> {
  final _controller = TextEditingController();
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    _controller.text = widget.provider.commandPath ?? '';
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<bool> _save() async {
    final command = _controller.text.trim();
    if (command.isEmpty) return false;
    return widget.state.updateProviderInstance(
      widget.provider.id,
      commandPath: command,
    );
  }

  Future<void> _test() async {
    if (!await _save()) return;
    setState(() => _testing = true);
    try {
      await widget.state.testProviderInstance(widget.provider.id);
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

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextField(
            controller: _controller,
            decoration: InputDecoration(
              labelText: l10n(context).command,
              hintText:
                  widget.provider.commandPath ??
                  l10n(context).providerCommandHint,
              isDense: true,
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (_) => unawaited(_save()),
          ),
        ),
        const SizedBox(width: 8),
        OutlinedButton(
          onPressed: _testing ? null : () => unawaited(_test()),
          child: _testing
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(l10n(context).test),
        ),
      ],
    );
  }
}
