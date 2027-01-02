import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';

/// Stable identity for a settings topic, so callers locate a section by
/// name instead of list position (the list changes with ownership).
enum SettingsTopic {
  account,
  providers,
  personalization,
  workspace,
  servers,
  usage,
  extensions,
  audit,
  about,
}

enum SettingsNavGroup { you, work, system }

/// Sidebar topic order. [SettingsTopic.extensions] and [SettingsTopic.audit]
/// are owner-only. Workspace stays visible to everyone because directory
/// paths are, and owner-only blocks are hidden inside that page.
List<SettingsTopic> settingsTopicOrder(bool isOwner) {
  return [
    SettingsTopic.account,
    SettingsTopic.providers,
    SettingsTopic.personalization,
    SettingsTopic.workspace,
    SettingsTopic.servers,
    SettingsTopic.usage,
    if (isOwner) SettingsTopic.extensions,
    if (isOwner) SettingsTopic.audit,
    SettingsTopic.about,
  ];
}

String settingsGroupLabel(SettingsNavGroup group, AppLocalizations l) {
  return switch (group) {
    SettingsNavGroup.you => l.settingsYou,
    SettingsNavGroup.work => l.settingsWork,
    SettingsNavGroup.system => l.settingsSystem,
  };
}

/// The sidebar topic list, in display order.
List<
  ({SettingsTopic topic, SettingsNavGroup group, IconData icon, String label})
>
settingsTopics(bool isOwner, AppLocalizations l) {
  return [
    for (final topic in settingsTopicOrder(isOwner))
      switch (topic) {
        SettingsTopic.account => (
          topic: topic,
          group: SettingsNavGroup.you,
          icon: Icons.person_outline,
          label: l.account,
        ),
        SettingsTopic.providers => (
          topic: topic,
          group: SettingsNavGroup.work,
          icon: Icons.cloud_outlined,
          label: l.providers,
        ),
        SettingsTopic.personalization => (
          topic: topic,
          group: SettingsNavGroup.you,
          icon: Icons.palette_outlined,
          label: l.personalization,
        ),
        SettingsTopic.workspace => (
          topic: topic,
          group: SettingsNavGroup.work,
          icon: Icons.folder_outlined,
          label: l.workspace,
        ),
        SettingsTopic.servers => (
          topic: topic,
          group: SettingsNavGroup.system,
          icon: Icons.dns_outlined,
          label: l.servers,
        ),
        SettingsTopic.usage => (
          topic: topic,
          group: SettingsNavGroup.system,
          icon: Icons.bar_chart_outlined,
          label: l.usage,
        ),
        SettingsTopic.extensions => (
          topic: topic,
          group: SettingsNavGroup.system,
          icon: Icons.extension_outlined,
          label: l.extensions,
        ),
        SettingsTopic.audit => (
          topic: topic,
          group: SettingsNavGroup.system,
          icon: Icons.receipt_long_outlined,
          label: l.auditLog,
        ),
        SettingsTopic.about => (
          topic: topic,
          group: SettingsNavGroup.system,
          icon: Icons.info_outlined,
          label: l.about,
        ),
      },
  ];
}
