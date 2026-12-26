part of 'golden_scenarios.dart';

List<GoldenScenario> buildGoldenSettingsScenarios() {
  return [
    GoldenScenario(
      id: 'settings-narrow',
      size: const Size(430, 860),
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        settingsTopicIndex: goldenTopicIndex(SettingsTopic.account),
      ),
      arrange: (state, tester) {
        state.setPage(MainPage.settings);
      },
    ),
    for (final topic in SettingsTopic.values) settingsScenario(topic),
    GoldenScenario(
      id: 'settings-providers-narrow',
      size: const Size(430, 860),
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        settingsTopicIndex: goldenTopicIndex(SettingsTopic.providers),
      ),
      arrange: (state, tester) {
        state.setPage(MainPage.settings);
      },
    ),
    settingsDropdownScenario(
      id: 'settings-theme-menu',
      key: 'settings_theme_dropdown',
    ),
    settingsDropdownScenario(
      id: 'settings-language-menu',
      key: 'settings_language_dropdown',
    ),
    settingsDropdownScenario(
      id: 'settings-default-permission-menu',
      key: 'settings_default_permission_dropdown',
    ),
    GoldenScenario(
      id: 'settings-usage-empty',
      build: (api, locale) {
        api.emptyUsage = true;
        return goldenBaseState(
          api,
          locale,
          detail: goldenThreadDetail(),
          settingsTopicIndex: goldenTopicIndex(SettingsTopic.usage),
        );
      },
      arrange: (state, tester) {
        state.setPage(MainPage.settings);
      },
    ),
    GoldenScenario(
      id: 'settings-usage-error',
      build: (api, locale) {
        api.failUsage = true;
        return goldenBaseState(
          api,
          locale,
          detail: goldenThreadDetail(),
          settingsTopicIndex: goldenTopicIndex(SettingsTopic.usage),
        );
      },
      arrange: (state, tester) {
        state.setPage(MainPage.settings);
      },
    ),
    GoldenScenario(
      id: 'settings-audit-empty',
      build: (api, locale) {
        api.emptyAudit = true;
        return goldenBaseState(
          api,
          locale,
          detail: goldenThreadDetail(),
          settingsTopicIndex: goldenTopicIndex(SettingsTopic.audit),
        );
      },
      arrange: (state, tester) {
        state.setPage(MainPage.settings);
      },
    ),
    GoldenScenario(
      id: 'settings-audit-error',
      build: (api, locale) {
        api.failAudit = true;
        return goldenBaseState(
          api,
          locale,
          detail: goldenThreadDetail(),
          settingsTopicIndex: goldenTopicIndex(SettingsTopic.audit),
        );
      },
      arrange: (state, tester) {
        state.setPage(MainPage.settings);
      },
    ),
    GoldenScenario(
      id: 'settings-servers-empty',
      build: (api, locale) => AppState.test(
        user: goldenOwner,
        users: goldenUsers,
        locale: locale,
        settingsTopicIndex: goldenTopicIndex(SettingsTopic.servers),
      ),
      arrange: (state, tester) {
        state.setPage(MainPage.settings);
      },
    ),
    GoldenScenario(
      id: 'settings-account-non-owner',
      build: (api, locale) {
        final user = User(
          id: 2,
          username: 'teammate',
          role: 'user',
          totpEnabled: false,
          providerId: 'codex',
          providerCommand: 'codex',
        );
        return AppState.test(
          api: api,
          user: user,
          users: goldenUsers,
          projects: goldenProjects,
          threads: goldenThreads,
          models: goldenModels,
          providers: goldenProviders,
          activeProjectId: 1,
          activeThreadId: 'thread-main',
          activeThreadDetail: goldenThreadDetail(),
          locale: locale,
          serverVersion: '0.122.0',
        );
      },
      arrange: (state, tester) {
        state.setPage(MainPage.settings);
      },
    ),
  ];
}

GoldenScenario settingsDropdownScenario({
  required String id,
  required String key,
  SettingsTopic topic = SettingsTopic.personalization,
}) {
  return GoldenScenario(
    id: id,
    build: (api, locale) => goldenBaseState(
      api,
      locale,
      detail: goldenThreadDetail(),
      settingsTopicIndex: goldenTopicIndex(topic),
    ),
    arrange: (state, tester) async {
      await openGoldenSettings(state, tester);
      await tapGoldenKey(tester, key);
      await pumpGoldenPopup(tester);
    },
  );
}
