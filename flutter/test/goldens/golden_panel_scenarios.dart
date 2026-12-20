part of 'golden_scenarios.dart';

List<GoldenScenario> buildGoldenPanelScenarios() {
  return [
    GoldenScenario(
      id: 'agents-terminal-empty',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) {
        state.terminalStore.setOpen(true);
      },
    ),
    GoldenScenario(
      id: 'agents-terminal-panel',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        state.terminalStore.sessionFactory = goldenTerminalSession;
        state.terminalStore.setOpen(true);
        await state.terminalStore.addSession(local: true);
      },
    ),
    GoldenScenario(
      id: 'agents-terminal-grid',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        state.terminalStore.sessionFactory = goldenTerminalSession;
        state.terminalStore.setOpen(true);
        await state.terminalStore.addSession(local: true);
        await state.terminalStore.addSession(local: true);
      },
    ),
    GoldenScenario(
      id: 'agents-browser-panel',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) {
        state.browserPanelStore.feedFactory = goldenBrowserFeed;
        state.browserPanelStore.setOpen(true);
      },
    ),
    GoldenScenario(
      id: 'agents-browser-empty',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) {
        state.browserPanelStore.feedFactory = goldenIdleBrowserFeed;
        state.browserPanelStore.setOpen(true);
      },
    ),
    GoldenScenario(
      id: 'agents-browser-disabled',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        webAccessEnabled: false,
      ),
      arrange: (state, tester) {
        state.browserPanelStore.setOpen(true);
      },
    ),
    GoldenScenario(
      id: 'agents-files-panel',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await state.openFilesPanel();
      },
    ),
    GoldenScenario(
      id: 'agents-files-loading',
      build: (api, locale) {
        api.blockFiles = true;
        return goldenBaseState(api, locale, detail: goldenThreadDetail());
      },
      arrange: (state, tester) {
        unawaited(state.openFilesPanel());
      },
    ),
    GoldenScenario(
      id: 'agents-files-expanded',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await state.openFilesPanel();
        await tester.pump();
        await tester.tap(
          find.descendant(
            of: find.byType(FilesPanel),
            matching: find.text('lib'),
          ),
        );
        await pumpGoldenPopup(tester);
      },
    ),
    GoldenScenario(
      id: 'agents-files-empty',
      build: (api, locale) {
        api.emptyFiles = true;
        return goldenBaseState(api, locale, detail: goldenThreadDetail());
      },
      arrange: (state, tester) async {
        await state.openFilesPanel();
      },
    ),
    GoldenScenario(
      id: 'agents-files-error',
      build: (api, locale) {
        api.failFiles = true;
        return goldenBaseState(api, locale, detail: goldenThreadDetail());
      },
      arrange: (state, tester) async {
        await state.openFilesPanel();
      },
    ),
    GoldenScenario(
      id: 'file-viewer-content',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await state.openFilesPanel();
        await tester.pump();
        await tester.tap(
          find.descendant(
            of: find.byType(FilesPanel),
            matching: find.text('README.md'),
          ),
        );
      },
    ),
    GoldenScenario(
      id: 'file-viewer-diff',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await state.openFilesPanel();
        await tester.pump();
        await tester.tap(
          find.descendant(
            of: find.byType(FilesPanel),
            matching: find.text('pubspec.yaml'),
          ),
        );
      },
    ),
    GoldenScenario(
      id: 'file-viewer-image',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await state.openFilesPanel();
        await tester.pump();
        await tester.tap(
          find.descendant(
            of: find.byType(FilesPanel),
            matching: find.text('icon.png'),
          ),
        );
      },
    ),
    GoldenScenario(
      id: 'file-viewer-empty',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await state.openFilesPanel();
        await tester.pump();
        await tester.tap(
          find.descendant(
            of: find.byType(FilesPanel),
            matching: find.text('empty.txt'),
          ),
        );
      },
    ),
    GoldenScenario(
      id: 'file-viewer-loading',
      build: (api, locale) {
        api.readGate = Future.delayed(const Duration(seconds: 2));
        return goldenBaseState(api, locale, detail: goldenThreadDetail());
      },
      arrange: (state, tester) async {
        await state.openFilesPanel();
        await tester.pump();
        await tester.tap(
          find.descendant(
            of: find.byType(FilesPanel),
            matching: find.text('README.md'),
          ),
        );
      },
    ),
    GoldenScenario(
      id: 'file-viewer-binary',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await state.openFilesPanel();
        await tester.pump();
        await tester.tap(
          find.descendant(
            of: find.byType(FilesPanel),
            matching: find.text('archive.bin'),
          ),
        );
      },
    ),
    GoldenScenario(
      id: 'file-viewer-error',
      build: (api, locale) {
        api.failReads = true;
        return goldenBaseState(api, locale, detail: goldenThreadDetail());
      },
      arrange: (state, tester) async {
        await state.openFilesPanel();
        await tester.pump();
        await tester.tap(
          find.descendant(
            of: find.byType(FilesPanel),
            matching: find.text('README.md'),
          ),
        );
      },
    ),
    GoldenScenario(
      id: 'agents-git-panel',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await state.openGitPanel();
      },
    ),
    GoldenScenario(
      id: 'agents-git-loading',
      build: (api, locale) {
        api.blockGit = true;
        return goldenBaseState(api, locale, detail: goldenThreadDetail());
      },
      arrange: (state, tester) {
        unawaited(state.openGitPanel());
      },
    ),
    GoldenScenario(
      id: 'agents-git-empty',
      build: (api, locale) {
        api.emptyGit = true;
        return goldenBaseState(api, locale, detail: goldenThreadDetail());
      },
      arrange: (state, tester) async {
        await state.openGitPanel();
      },
    ),
    GoldenScenario(
      id: 'agents-git-error',
      build: (api, locale) {
        api.failGit = true;
        return goldenBaseState(api, locale, detail: goldenThreadDetail());
      },
      arrange: (state, tester) async {
        await state.openGitPanel();
      },
    ),
    GoldenScenario(
      id: 'agents-git-diff-expanded',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await state.openGitPanel();
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 80));
        }
        await tester.tap(
          find.byWidgetPredicate(
            (widget) =>
                widget is Text &&
                (widget.textSpan?.toPlainText().contains('thread_page.dart') ??
                    false),
          ),
        );
      },
    ),
    GoldenScenario(
      id: 'agents-review-panel',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await state.openReviewPanel();
      },
    ),
    GoldenScenario(
      id: 'agents-review-loading',
      build: (api, locale) {
        api.blockGit = true;
        return goldenBaseState(api, locale, detail: goldenThreadDetail());
      },
      arrange: (state, tester) {
        unawaited(state.openReviewPanel());
      },
    ),
    GoldenScenario(
      id: 'agents-review-issues',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await state.openReviewPanel();
        await pumpGoldenPopup(tester);
        final labels = find.descendant(
          of: find.byType(ReviewPanel),
          matching: find.textContaining('(1)'),
        );
        await tapGoldenFinder(tester, labels.last);
      },
    ),
    GoldenScenario(
      id: 'agents-review-empty',
      build: (api, locale) {
        api.emptyReview = true;
        return goldenBaseState(api, locale, detail: goldenThreadDetail());
      },
      arrange: (state, tester) async {
        await state.openReviewPanel();
      },
    ),
    GoldenScenario(
      id: 'agents-review-error',
      build: (api, locale) {
        api.failReview = true;
        return goldenBaseState(api, locale, detail: goldenThreadDetail());
      },
      arrange: (state, tester) async {
        await state.openReviewPanel();
      },
    ),
  ];
}
