part of '../sidebar.dart';

class _SettingsNav extends StatelessWidget {
  const _SettingsNav();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);
    final state = context.read<AppState>();

    return Selector<
      AppState,
      ({bool isOwner, int settingsTopicIndex, bool hasServer, Locale locale})
    >(
      selector: (_, s) => (
        isOwner: s.isOwner,
        settingsTopicIndex: s.settingsTopicIndex,
        hasServer: s.multiServerState.hasAnyServer,
        locale: s.locale,
      ),
      builder: (context, model, _) {
        final topics = settingsTopics(model.isOwner, l);
        int indexOf(SettingsTopic t) => topics.indexWhere((e) => e.topic == t);
        final serversIndex = indexOf(SettingsTopic.servers);
        // Personalization, About, and Servers stay usable without a server.
        bool enabled(int i) =>
            model.hasServer ||
            i == indexOf(SettingsTopic.personalization) ||
            i == indexOf(SettingsTopic.about) ||
            i == serversIndex;
        var selectedIndex = model.settingsTopicIndex;
        if (!enabled(selectedIndex)) selectedIndex = serversIndex;

        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final group in SettingsNavGroup.values) ...[
                _SectionHeader(settingsGroupLabel(group, l)),
                for (var i = 0; i < topics.length; i++)
                  if (topics[i].group == group)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 1),
                      child: Material(
                        color: Colors.transparent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          leading: Icon(
                            topics[i].icon,
                            size: 18,
                            color: !enabled(i)
                                ? null
                                : i == selectedIndex
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                          title: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  topics[i].label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (topics[i].topic == SettingsTopic.extensions ||
                                  topics[i].topic == SettingsTopic.audit) ...[
                                const SizedBox(width: 6),
                                const OwnerBadge(),
                              ],
                            ],
                          ),
                          enabled: enabled(i),
                          selected: i == selectedIndex,
                          selectedTileColor:
                              theme.colorScheme.surfaceContainerHighest,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                          ),
                          minLeadingWidth: 20,
                          onTap: enabled(i)
                              ? () {
                                  state.setSettingsTopicIndex(i);
                                  state.closeSidebar();
                                }
                              : null,
                        ),
                      ),
                    ),
              ],
            ],
          ),
        );
      },
    );
  }
}
