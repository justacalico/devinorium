part of '../settings_page.dart';

class _WorkspaceSection extends StatelessWidget {
  final AppState state;

  const _WorkspaceSection({required this.state});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l.workspace,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          l.workspaceDescription,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 20),
        _DirectoriesSection(state: state),
        if (state.isOwner) ...[
          _GitSection(state: state),
          _AccountsSection(state: state),
        ],
      ],
    );
  }
}
