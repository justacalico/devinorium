import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../api/api_service.dart';
import '../l10n/l10n.dart';
import '../layout/dock_layout.dart';
import '../layout/layout_menu.dart';
import '../layout/layout_store.dart';
import '../layout/panel_actions.dart';
import '../models/models.dart';
import '../servers/server_profile.dart';
import '../services/version_checker.dart';
import '../state/app_state.dart';
import '../theme/theme.dart';
import '../utils/link_opener.dart';
import '../utils/pairing_payload.dart';
import '../utils/isolation.dart';
import '../utils/permission_modes.dart';
import '../utils/time_ago.dart';
import '../widgets/git_provider_icons.dart';
import '../widgets/git_provider_tile.dart';
import '../widgets/message_view.dart';
import '../widgets/app_text_form_field.dart';
import '../widgets/error_prompt.dart';
import '../widgets/owner_badge.dart';
import '../widgets/provider_icons.dart';
import 'create_user_dialog.dart';
import 'folder_picker_dialog.dart';
import 'password_dialogs.dart';
import 'pairing_scanner.dart';
import 'settings/topics.dart';
import 'window_title_drag.dart';

part 'settings/account_section.dart';
part 'settings/providers_section.dart';
part 'settings/provider_tile.dart';
part 'settings/provider_instance_editor.dart';
part 'settings/personalization_section.dart';
part 'settings/accounts_section.dart';
part 'settings/audit_section.dart';
part 'settings/about_section.dart';
part 'settings/git_section.dart';
part 'settings/directories_section.dart';
part 'settings/worktree_cleanup_section.dart';
part 'settings/usage_section.dart';
part 'settings/server_config_section.dart';
part 'settings/local_webui_section.dart';
part 'settings/servers_section.dart';
part 'settings/tailscale_section.dart';
part 'settings/machines_section.dart';
part 'settings/machine_sharing_section.dart';
part 'settings/computer_use_section.dart';
part 'settings/mcp_section.dart';
part 'settings/plugins_section.dart';
part 'settings/speech_section.dart';
part 'settings/nodes_section.dart';
part 'settings/section_card.dart';
part 'settings/settings_row.dart';
part 'settings/workspace_section.dart';
part 'settings/extensions_section.dart';

/// Map a settings topic to its section widget. Kept in sync with
/// [settingsTopics] so the sidebar list and this page always agree.
Widget _sectionFor(SettingsTopic topic, AppState state) => switch (topic) {
  SettingsTopic.account => _AccountSection(state: state),
  SettingsTopic.providers => _ProvidersSection(state: state),
  SettingsTopic.personalization => _PersonalizationSection(state: state),
  SettingsTopic.workspace => _WorkspaceSection(state: state),
  SettingsTopic.usage => _UsageSection(state: state),
  SettingsTopic.audit => _AuditSection(state: state),
  SettingsTopic.about => _AboutSection(state: state),
  SettingsTopic.servers => const _ServersSection(),
  SettingsTopic.extensions => _ExtensionsSection(state: state),
};

Future<void> showProviderInstanceDialog(
  BuildContext context,
  AppState state, {
  ProviderInfo? instance,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _ProviderInstanceDialog(state: state, instance: instance),
  );
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<AppState>().loadSettingsData();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isNarrow = MediaQuery.of(context).size.width < 768;
    final state = context.read<AppState>();

    return Selector<
      AppState,
      ({
        bool isOwner,
        int settingsTopicIndex,
        bool hasServer,
        Locale locale,
        String language,
        bool notificationsEnabled,
        bool multiWindowEnabled,
        bool supportsIsolatedWorkspaces,
        bool isolatedWorkspacesEnabled,
        String defaultThreadIsolation,
        String globalError,
      })
    >(
      selector: (_, s) => (
        isOwner: s.isOwner,
        settingsTopicIndex: s.settingsTopicIndex,
        hasServer: s.multiServerState.hasAnyServer,
        locale: s.locale,
        // Choice-level fields so the section rebuilds even when the resolved
        // locale/notifications outcome is unchanged.
        language: s.language,
        notificationsEnabled: s.notificationsEnabled,
        multiWindowEnabled: s.multiWindowEnabled,
        supportsIsolatedWorkspaces: s.user?.supportsIsolatedWorkspaces ?? false,
        isolatedWorkspacesEnabled: s.isolatedWorkspacesEnabled,
        defaultThreadIsolation: s.defaultThreadIsolation,
        globalError: s.globalError,
      ),
      builder: (context, model, _) {
        final l = l10n(context);
        final topics = settingsTopics(model.isOwner, l);
        final sections = [for (final t in topics) _sectionFor(t.topic, state)];
        var index = model.settingsTopicIndex.clamp(0, sections.length - 1);
        int indexOf(SettingsTopic t) => topics.indexWhere((e) => e.topic == t);
        final serversIndex = indexOf(SettingsTopic.servers);
        if (!model.hasServer &&
            index != indexOf(SettingsTopic.personalization) &&
            index != indexOf(SettingsTopic.about) &&
            index != serversIndex) {
          index = serversIndex;
        }

        return Scaffold(
          appBar: AppBar(
            leading: isNarrow
                ? IconButton(
                    icon: const Icon(Icons.menu),
                    onPressed: () => context.read<AppState>().openSidebar(),
                  )
                : null,
            title: WindowTitleDrag(
              child: Text(
                l10n(context).settings,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            centerTitle: false,
            backgroundColor: theme.colorScheme.surface,
            scrolledUnderElevation: 0,
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 840),
                child: sections[index],
              ),
            ),
          ),
        );
      },
    );
  }
}
