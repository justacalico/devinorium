part of 'golden_scenarios.dart';

List<GoldenScenario> buildGoldenProjectDialogScenarios() {
  return [
    GoldenScenario(
      id: 'dialog-add-project',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        dialog: DialogKind.addProject,
      ),
    ),
    GoldenScenario(
      id: 'dialog-new-project',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        dialog: DialogKind.newProject,
      ),
    ),
    GoldenScenario(
      id: 'dialog-create-project',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        dialog: DialogKind.createProject,
      ),
    ),
    GoldenScenario(
      id: 'dialog-clone-repo',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        dialog: DialogKind.cloneRepo,
      ),
    ),
    GoldenScenario(
      id: 'dialog-clone-repo-running',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        dialog: DialogKind.cloneRepo,
        cloningRepo: true,
      ),
    ),
    GoldenScenario(
      id: 'dialog-clone-repo-result',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        dialog: DialogKind.cloneRepo,
        cloneRepoResult: 'devinorium',
      ),
    ),
    GoldenScenario(
      id: 'dialog-rename-project',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await state.openRenameProjectDialog(1, 'devinorium');
      },
    ),
    GoldenScenario(
      id: 'dialog-rename-thread',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await state.openRenameThreadDialog(
          'thread-main',
          'Golden screenshot matrix',
        );
      },
    ),
    GoldenScenario(
      id: 'dialog-delete-project',
      build: (api, locale) => goldenBaseState(api, locale, projectList: true),
      arrange: (state, tester) async {
        await tapGoldenFinder(tester, find.byIcon(Icons.more_vert).first);
        final label = l10n(goldenDialogContext(tester)).deleteProject;
        await tester.tap(find.text(label));
        await pumpGoldenPopup(tester);
      },
    ),
    GoldenScenario(
      id: 'dialog-delete-thread',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await tapGoldenKey(tester, 'thread_options_thread-main');
        await pumpGoldenPopup(tester);
        final label = l10n(goldenDialogContext(tester)).deleteThread;
        await tester.tap(find.text(label));
        await pumpGoldenPopup(tester);
      },
    ),
    GoldenScenario(
      id: 'dialog-new-project-group',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) {
        state.openNewProjectGroupDialog();
      },
    ),
    GoldenScenario(
      id: 'dialog-rename-project-group',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) {
        state.openRenameProjectGroupDialog(1, 'Product');
      },
    ),
    GoldenScenario(
      id: 'dialog-manage-project-groups',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        dialog: DialogKind.manageProjectGroups,
      ),
    ),
    GoldenScenario(
      id: 'dialog-delete-project-group',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        dialog: DialogKind.manageProjectGroups,
      ),
      arrange: (state, tester) async {
        await tapGoldenKey(tester, 'delete_group_1');
      },
    ),
    GoldenScenario(
      id: 'dialog-dev-merge-request',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        showGoldenDialog(
          tester,
          const DevMergeRequestDialog(
            mergeRequestId: '84',
            mergeRequestUrl:
                'https://gitlab.com/HttpAnimations/devinorium/-/merge_requests/84',
          ),
        );
        await pumpGoldenPopup(tester);
      },
    ),
  ];
}
