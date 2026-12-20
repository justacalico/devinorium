part of 'golden_scenarios.dart';

List<GoldenScenario> buildGoldenDialogCoreScenarios() {
  return [
    GoldenScenario(
      id: 'dialog-terminal-rename',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        state.terminalStore.sessionFactory = goldenTerminalSession;
        state.terminalStore.setOpen(true);
        await state.terminalStore.addSession(local: true);
        await pumpGoldenPopup(tester);
        final tabs = find.byType(TerminalTabs);
        await tester.longPressAt(
          tester.getTopLeft(tabs) + const Offset(70, 18),
        );
        await pumpGoldenPopup(tester);
      },
    ),
    GoldenScenario(
      id: 'dialog-terminal-close',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        state.terminalStore.sessionFactory = goldenTerminalSession;
        state.terminalStore.setOpen(true);
        await state.terminalStore.addSession(local: true);
        await pumpGoldenPopup(tester);
        final tabs = find.byType(TerminalTabs);
        await tester.tapAt(tester.getTopLeft(tabs) + const Offset(130, 18));
        await pumpGoldenPopup(tester);
      },
    ),
    GoldenScenario(
      id: 'dialog-terminal-close-session',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        state.terminalStore.sessionFactory = goldenTerminalSession;
        state.terminalStore.setOpen(true);
        await state.terminalStore.addSession(local: true);
        await pumpGoldenPopup(tester);
        await tapGoldenFinder(
          tester,
          find.descendant(
            of: find.byType(TerminalGrid),
            matching: find.byIcon(Icons.close),
          ),
        );
      },
    ),
    GoldenScenario(
      id: 'dialog-model-selector',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await tester.tap(find.byKey(const Key('model_selector')));
      },
    ),
    GoldenScenario(
      id: 'dialog-thread-usage',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await tester.tap(find.byKey(const Key('thread_usage_indicator')));
      },
    ),
    GoldenScenario(
      id: 'dialog-link-merge-request',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) {
        showGoldenDialog(tester, const LinkMergeRequestDialog());
      },
    ),
    GoldenScenario(
      id: 'dialog-edit-message',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await tester.tap(find.byIcon(Icons.edit_outlined).first);
      },
    ),
    GoldenScenario(
      id: 'dialog-create-branch',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.tap(find.byKey(const Key('branch_toolbar_branch')));
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.tap(find.byKey(const Key('branch_create_menu_item')));
      },
    ),
    GoldenScenario(
      id: 'dialog-attachment-preview',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) {
        showAttachmentPreview(
          goldenDialogContext(tester),
          bytes: goldenPngBytes(),
          filename: 'screen-capture.png',
        );
      },
    ),
    GoldenScenario(
      id: 'dialog-panel-layout',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        settingsTopicIndex: goldenTopicIndex(SettingsTopic.personalization),
      ),
      arrange: (state, tester) async {
        await openGoldenSettings(state, tester);
        await tapGoldenKey(tester, 'panel_layout_open');
      },
    ),
    GoldenScenario(
      id: 'dialog-create-user',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        settingsTopicIndex: goldenTopicIndex(SettingsTopic.manage),
      ),
      arrange: (state, tester) async {
        await openGoldenSettings(state, tester);
        showGoldenDialog(tester, CreateUserDialog(state: state));
      },
    ),
    GoldenScenario(
      id: 'dialog-reset-password',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        settingsTopicIndex: goldenTopicIndex(SettingsTopic.manage),
      ),
      arrange: (state, tester) async {
        await openGoldenSettings(state, tester);
        showGoldenDialog(
          tester,
          ResetPasswordDialog(state: state, user: goldenUsers[1]),
        );
      },
    ),
    GoldenScenario(
      id: 'dialog-change-password',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        settingsTopicIndex: goldenTopicIndex(SettingsTopic.account),
      ),
      arrange: (state, tester) async {
        await openGoldenSettings(state, tester);
        showGoldenDialog(tester, ChangePasswordDialog(state: state));
      },
    ),
    GoldenScenario(
      id: 'dialog-add-server',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        settingsTopicIndex: goldenTopicIndex(SettingsTopic.servers),
      ),
      arrange: (state, tester) async {
        await openGoldenSettings(state, tester);
        await tapGoldenKey(tester, 'server_add');
      },
    ),
    GoldenScenario(
      id: 'dialog-machine-edit',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        settingsTopicIndex: goldenTopicIndex(SettingsTopic.servers),
      ),
      arrange: (state, tester) async {
        await openGoldenSettings(state, tester);
        await tapGoldenKey(tester, 'machine_edit_1');
      },
    ),
    GoldenScenario(
      id: 'dialog-machine-delete',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        settingsTopicIndex: goldenTopicIndex(SettingsTopic.servers),
      ),
      arrange: (state, tester) async {
        await openGoldenSettings(state, tester);
        await tapGoldenKey(tester, 'machine_delete_1');
      },
    ),
    GoldenScenario(
      id: 'dialog-server-delete',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        settingsTopicIndex: goldenTopicIndex(SettingsTopic.servers),
        extraServer: true,
      ),
      arrange: (state, tester) async {
        await openGoldenSettings(state, tester);
        await tapGoldenFinder(tester, find.byIcon(Icons.delete_outline).first);
      },
    ),
    GoldenScenario(
      id: 'dialog-server-update-confirm',
      build: (api, locale) {
        api.serverUpdateAvailable = true;
        return goldenBaseState(
          api,
          locale,
          detail: goldenThreadDetail(),
          settingsTopicIndex: goldenTopicIndex(SettingsTopic.servers),
        );
      },
      arrange: (state, tester) async {
        await openGoldenSettings(state, tester);
        await tapGoldenKey(tester, 'server_update_check_button');
        await pumpGoldenPopup(tester);
        await tapGoldenKey(tester, 'server_update_apply_button');
        await pumpGoldenPopup(tester);
      },
    ),
    GoldenScenario(
      id: 'dialog-pair-node',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        settingsTopicIndex: goldenTopicIndex(SettingsTopic.servers),
      ),
      arrange: (state, tester) async {
        await openGoldenSettings(state, tester);
        await tapGoldenKey(tester, 'node_pair_button');
      },
    ),
    GoldenScenario(
      id: 'dialog-node-delete',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        settingsTopicIndex: goldenTopicIndex(SettingsTopic.servers),
      ),
      arrange: (state, tester) async {
        await openGoldenSettings(state, tester);
        await tapGoldenKey(tester, 'node_remove_node-workstation');
      },
    ),
    GoldenScenario(
      id: 'dialog-mcp-server-edit',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        settingsTopicIndex: goldenTopicIndex(SettingsTopic.mcp),
      ),
      arrange: (state, tester) async {
        await openGoldenSettings(state, tester);
        await tapGoldenKey(tester, 'mcp_edit_gitlab');
      },
    ),
    GoldenScenario(
      id: 'dialog-mcp-server-delete',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        settingsTopicIndex: goldenTopicIndex(SettingsTopic.mcp),
      ),
      arrange: (state, tester) async {
        await openGoldenSettings(state, tester);
        await tapGoldenKey(tester, 'mcp_delete_gitlab');
      },
    ),
    GoldenScenario(
      id: 'dialog-mcp-bundle-install',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        settingsTopicIndex: goldenTopicIndex(SettingsTopic.mcp),
      ),
      arrange: (state, tester) async {
        await openGoldenSettings(state, tester);
        showGoldenDialog(
          tester,
          McpbInstallDialog(
            state: state,
            filename: 'gitlab-tools.mcpb',
            bytes: Uint8List.fromList(const [1, 2, 3]),
            info: const McpbInfo(
              name: 'gitlab-tools',
              displayName: 'GitLab Tools',
              version: '1.4.0',
              description: 'Search and update GitLab projects from the agent.',
              author: 'Devinorium',
              license: 'MIT',
              serverType: 'node',
              warnings: ['This server can read every visible project.'],
              userConfig: [
                McpbUserConfig(
                  key: 'token',
                  title: 'Access token',
                  description: 'GitLab personal access token',
                  required: true,
                  sensitive: true,
                ),
                McpbUserConfig(
                  key: 'read_only',
                  title: 'Read only',
                  type: McpbUserConfig.typeBoolean,
                  defaultValue: true,
                ),
              ],
            ),
          ),
        );
      },
    ),
    GoldenScenario(
      id: 'dialog-file-new-folder',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await state.openFilesPanel();
        await pumpGoldenPopup(tester);
        await tapGoldenFinder(
          tester,
          find.byIcon(Icons.create_new_folder_outlined),
        );
      },
    ),
    GoldenScenario(
      id: 'dialog-file-delete',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await state.openFilesPanel();
        await pumpGoldenPopup(tester);
        await tapGoldenFinder(tester, find.byIcon(Icons.delete_outline).first);
      },
    ),
    GoldenScenario(
      id: 'dialog-git-commit-all',
      build: (api, locale) {
        api.unstagedOnlyGit = true;
        return goldenBaseState(api, locale, detail: goldenThreadDetail());
      },
      arrange: (state, tester) async {
        await state.openGitPanel();
        await pumpGoldenPopup(tester);
        await tester.enterText(
          find.descendant(
            of: find.byType(GitPanel),
            matching: find.byType(TextField),
          ),
          'test: add golden coverage',
        );
        await tester.pump();
        await tester.tap(
          find.descendant(
            of: find.byType(GitPanel),
            matching: find.byType(FilledButton),
          ),
        );
        await pumpGoldenPopup(tester);
      },
    ),
    GoldenScenario(
      id: 'dialog-git-discard-file',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await state.openGitPanel();
        await pumpGoldenPopup(tester);
        await tapGoldenFinder(
          tester,
          find
              .descendant(
                of: find.byType(GitPanel),
                matching: find.byIcon(Icons.undo),
              )
              .first,
        );
      },
    ),
    GoldenScenario(
      id: 'dialog-git-restore-file',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await state.openGitPanel();
        await pumpGoldenPopup(tester);
        await tapGoldenFinder(
          tester,
          find
              .descendant(
                of: find.byType(GitPanel),
                matching: find.byIcon(Icons.undo),
              )
              .at(1),
        );
      },
    ),
    GoldenScenario(
      id: 'dialog-git-discard-all',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await state.openGitPanel();
        await pumpGoldenPopup(tester);
        final context = tester.element(find.byType(GitPanel));
        await tester.tap(find.text(l10n(context).discardAll).last);
        await pumpGoldenPopup(tester);
      },
    ),
    GoldenScenario(
      id: 'dialog-totp-proof',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        settingsTopicIndex: goldenTopicIndex(SettingsTopic.account),
      ),
      arrange: (state, tester) async {
        await openGoldenSettings(state, tester);
        await tapGoldenFinder(tester, find.byIcon(Icons.lock_open_outlined));
      },
    ),
    GoldenScenario(
      id: 'dialog-plugin-uninstall',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        settingsTopicIndex: goldenTopicIndex(SettingsTopic.plugins),
      ),
      arrange: (state, tester) async {
        await openGoldenSettings(state, tester);
        await pumpGoldenPopup(tester);
        await tapGoldenFinder(tester, find.byIcon(Icons.delete_outline).first);
      },
    ),
    GoldenScenario(
      id: 'dialog-folder-picker',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        settingsTopicIndex: goldenTopicIndex(SettingsTopic.directories),
      ),
      arrange: (state, tester) async {
        await openGoldenSettings(state, tester);
        unawaited(
          showFolderPickerDialog(goldenDialogContext(tester), api: state.api),
        );
      },
    ),
    GoldenScenario(
      id: 'sheet-attachment-source',
      size: const Size(430, 860),
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) {
        unawaited(showAttachSourceSheet(goldenDialogContext(tester)));
      },
    ),
    GoldenScenario(
      id: 'sheet-camera-capture',
      size: const Size(430, 860),
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) {
        unawaited(showCameraCaptureSheet(goldenDialogContext(tester)));
      },
    ),
  ];
}
