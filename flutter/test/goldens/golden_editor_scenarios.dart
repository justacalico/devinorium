part of 'golden_scenarios.dart';

List<GoldenScenario> buildGoldenEditorScenarios() {
  return [
    GoldenScenario(
      id: 'editor-empty',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) {
        state.setAppMode(AppMode.editor);
      },
    ),
    GoldenScenario(
      id: 'editor-file',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        state.setAppMode(AppMode.editor);
        await state.openEditorFile('lib/main.dart');
      },
    ),
    GoldenScenario(
      id: 'editor-file-loading',
      build: (api, locale) {
        api.readGate = Future.delayed(const Duration(seconds: 2));
        return goldenBaseState(api, locale, detail: goldenThreadDetail());
      },
      arrange: (state, tester) {
        state.setAppMode(AppMode.editor);
        unawaited(state.openEditorFile('lib/main.dart'));
      },
    ),
    GoldenScenario(
      id: 'editor-file-error',
      build: (api, locale) {
        api.failReads = true;
        return goldenBaseState(api, locale, detail: goldenThreadDetail());
      },
      arrange: (state, tester) async {
        state.setAppMode(AppMode.editor);
        await state.openEditorFile('lib/main.dart');
      },
    ),
    GoldenScenario(
      id: 'editor-file-image',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        state.setAppMode(AppMode.editor);
        await state.openEditorFile('icon.png');
      },
    ),
    GoldenScenario(
      id: 'editor-file-binary',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        state.setAppMode(AppMode.editor);
        await state.openEditorFile('archive.bin');
      },
    ),
    GoldenScenario(
      id: 'editor-file-dirty',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        state.setAppMode(AppMode.editor);
        await state.openEditorFile('lib/main.dart');
        state.setEditorTabText(
          'lib/main.dart',
          '${GoldenApiService.sampleFile}\n// unsaved local edit\n',
        );
      },
    ),
    GoldenScenario(
      id: 'dialog-editor-unsaved-close',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        state.setAppMode(AppMode.editor);
        await state.openEditorFile('lib/main.dart');
        state.setEditorTabText(
          'lib/main.dart',
          '${GoldenApiService.sampleFile}\n// unsaved local edit\n',
        );
        await tester.pump();
        await tester.tap(
          find.descendant(
            of: find.byType(EditorTabBar),
            matching: find.byIcon(Icons.close),
          ),
        );
      },
    ),
    GoldenScenario(
      id: 'editor-without-agent-panel',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        state.setAppMode(AppMode.editor);
        await state.openEditorFile('lib/main.dart');
        state.setAgentPanelOpen(false);
      },
    ),
    GoldenScenario(
      id: 'editor-narrow',
      size: const Size(430, 860),
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        state.setAppMode(AppMode.editor);
        await state.openEditorFile('lib/main.dart');
        state.closeFilesPanel();
        state.closeSidebar();
      },
    ),
  ];
}
