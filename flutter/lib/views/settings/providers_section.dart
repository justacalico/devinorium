part of '../settings_page.dart';

class _ProvidersSection extends StatelessWidget {
  final AppState state;

  const _ProvidersSection({required this.state});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final l = l10n(context);
        final theme = Theme.of(context);
        final providers = state.providers;
        final addButton = state.isOwner
            ? FilledButton.icon(
                key: const Key('add_provider_instance'),
                onPressed: () =>
                    unawaited(showProviderInstanceDialog(context, state)),
                icon: const Icon(Icons.add, size: 18),
                label: Text(l.addProviderInstance),
              )
            : null;

        return LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 620;
            final heading = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l.providers,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  l.providersDescription,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            );

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (compact)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      heading,
                      if (addButton != null) const SizedBox(height: 16),
                      ?addButton,
                    ],
                  )
                else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: heading),
                      ?addButton,
                    ],
                  ),
                const SizedBox(height: 24),
                if (providers.isEmpty)
                  _ProvidersEmptyState(canAdd: state.isOwner)
                else
                  for (var i = 0; i < providers.length; i++) ...[
                    if (i > 0) const SizedBox(height: 10),
                    _ProviderTile(state: state, provider: providers[i]),
                  ],
              ],
            );
          },
        );
      },
    );
  }
}

class _ProvidersEmptyState extends StatelessWidget {
  final bool canAdd;

  const _ProvidersEmptyState({required this.canAdd});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        children: [
          Icon(
            Icons.cloud_off_outlined,
            color: theme.colorScheme.onSurfaceVariant,
            size: 32,
          ),
          const SizedBox(height: 12),
          Text(l.noProvidersConfigured, style: theme.textTheme.titleMedium),
          if (canAdd) ...[
            const SizedBox(height: 6),
            Text(
              l.noProvidersDescription,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
