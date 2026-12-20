part of 'golden_scenarios.dart';

List<GoldenScenario> buildGoldenAgentScenarios() {
  return [
    GoldenScenario(
      id: 'startup-loading',
      view: AppView.loading,
      build: (api, locale) => AppState.test(api: api, locale: locale),
    ),
    GoldenScenario(
      id: 'agents-no-server',
      build: (api, locale) => AppState.test(locale: locale),
    ),
    GoldenScenario(
      id: 'agents-no-projects',
      build: (api, locale) => AppState.test(
        api: api,
        user: goldenOwner,
        users: goldenUsers,
        models: goldenModels,
        providers: goldenProviders,
        locale: locale,
        serverVersion: '0.122.0',
      ),
    ),
    GoldenScenario(
      id: 'agents-no-threads',
      build: (api, locale) => AppState.test(
        api: api,
        user: goldenOwner,
        users: goldenUsers,
        projects: goldenProjects,
        threads: const [],
        models: goldenModels,
        providers: goldenProviders,
        activeProjectId: 1,
        locale: locale,
        serverVersion: '0.122.0',
      ),
    ),
    GoldenScenario(
      id: 'agents-connection-checking',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        connectionStatus: ConnectionStatus.checking,
      ),
    ),
    GoldenScenario(
      id: 'agents-thread-loading',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        activeThreadId: 'thread-main',
        threadLoading: true,
      ),
    ),
    GoldenScenario(
      id: 'agents-thread-empty',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: emptyGoldenThreadDetail()),
    ),
    GoldenScenario(
      id: 'agents-conversation',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
    ),
    GoldenScenario(id: 'agents-open-in', build: goldenOpenInState),
    GoldenScenario(
      id: 'agents-open-in-menu',
      build: goldenOpenInState,
      arrange: (state, tester) async {
        await pumpGoldenPopup(tester);
        await tapGoldenKey(tester, 'open_in_menu');
        await pumpGoldenPopup(tester);
      },
    ),
    GoldenScenario(
      id: 'agents-projects',
      build: (api, locale) => goldenBaseState(api, locale, projectList: true),
    ),
    GoldenScenario(
      id: 'agents-project-menu',
      build: (api, locale) => goldenBaseState(api, locale, projectList: true),
      arrange: (state, tester) async {
        await tapGoldenFinder(tester, find.byIcon(Icons.more_vert).first);
      },
    ),
    GoldenScenario(
      id: 'agents-branch-menu',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await tapGoldenKey(tester, 'branch_toolbar_branch');
        await pumpGoldenPopup(tester);
      },
    ),
    GoldenScenario(
      id: 'agents-server-switcher',
      build: (api, locale) =>
          goldenBaseState(api, locale, projectList: true, extraServer: true),
      arrange: (state, tester) async {
        await tapGoldenFinder(tester, find.byIcon(Icons.expand_more).first);
      },
    ),
    GoldenScenario(
      id: 'agents-group-filter-menu',
      build: (api, locale) => goldenBaseState(api, locale, projectList: true),
      arrange: (state, tester) async {
        await tapGoldenKey(tester, 'group_filter');
        await pumpGoldenPopup(tester);
      },
    ),
    GoldenScenario(
      id: 'agents-status-filter-menu',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await tapGoldenKey(tester, 'status_filter');
        await pumpGoldenPopup(tester);
      },
    ),
    GoldenScenario(
      id: 'agents-thread-menu',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await tapGoldenFinder(tester, find.byIcon(Icons.more_vert).first);
      },
    ),
    GoldenScenario(
      id: 'agents-message-menu',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await tester.longPress(
          find.text(
            'Add complete golden screenshot coverage for the app. Cover every page, every meaningful state, every theme, and every language.',
          ),
        );
        await pumpGoldenPopup(tester);
      },
    ),
    GoldenScenario(
      id: 'agents-run-failed',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        lastRunStatus: 'failed',
      ),
    ),
    GoldenScenario(
      id: 'agents-run-stopped',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        lastRunStatus: 'stopped',
      ),
    ),
    GoldenScenario(
      id: 'agents-global-error',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        globalError: 'The screenshot fixture backend rejected the last save.',
      ),
    ),
    GoldenScenario(
      id: 'agents-error-message',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(
          messages: [
            ...goldenMessages(),
            Message(
              id: 5,
              role: 'error',
              content:
                  'The provider exited before the final response could be written.',
              createdAt: DateTime.utc(2026, 1, 2, 10, 10),
            ),
          ],
        ),
      ),
    ),
    GoldenScenario(
      id: 'agents-message-types',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(messages: goldenMessageTypeSamples()),
      ),
    ),
    GoldenScenario(
      id: 'agents-message-collapsed',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(
          messages: [
            Message(
              id: 20,
              role: 'user',
              content: List.generate(
                14,
                (index) =>
                    'Step ${index + 1}: capture the remaining application state.',
              ).join('\n'),
              createdAt: DateTime(2026, 1, 2, 10),
            ),
          ],
        ),
      ),
    ),
    GoldenScenario(
      id: 'agents-message-loading-more',
      build: (api, locale) {
        api.blockMessageChunks = true;
        return goldenBaseState(
          api,
          locale,
          detail: goldenThreadDetail(
            messages: [
              Message(
                id: 21,
                role: 'assistant',
                content: 'The first visible part of a very long response.',
                truncated: true,
                totalChars: 4800,
                createdAt: DateTime(2026, 1, 2, 10),
              ),
            ],
          ),
        );
      },
    ),
    GoldenScenario(
      id: 'agents-message-history-error',
      build: (api, locale) {
        api.failMessageChunks = true;
        return goldenBaseState(
          api,
          locale,
          detail: goldenThreadDetail(
            messages: [
              Message(
                id: 22,
                role: 'assistant',
                content: 'The first visible part of a very long response.',
                truncated: true,
                totalChars: 4800,
                createdAt: DateTime(2026, 1, 2, 10),
              ),
            ],
          ),
        );
      },
    ),
    GoldenScenario(
      id: 'agents-tool-group-expanded',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await tapGoldenFinder(tester, find.byIcon(Icons.handyman_outlined));
      },
    ),
    GoldenScenario(
      id: 'agents-linked-merge-request',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        linkedMergeRequest: const MergeRequestLink(
          iid: 84,
          title: 'Add golden screenshot coverage',
          state: 'opened',
          sourceBranch: 'feat/golden-screenshots',
          targetBranch: 'main',
          webUrl:
              'https://gitlab.com/HttpAnimations/devinorium/-/merge_requests/84',
        ),
      ),
    ),
    GoldenScenario(
      id: 'agents-composer-draft',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        composerText:
            'Review the screenshot matrix, then update the release checklist.',
        composerMode: ComposerMode.plan,
        attachments: [
          (
            filename: 'screen-capture.png',
            mime: 'image/png',
            bytes: goldenPngBytes(),
          ),
        ],
        pathRefs: const [
          (path: 'flutter/lib/views/thread_page.dart', isDir: false),
        ],
        threadReferences: const [
          ThreadReference(
            id: 'thread-review',
            title: 'Review merge request panel',
          ),
        ],
        machineReferences: const [
          MachineReference(
            id: 1,
            name: 'Build workstation',
            kind: Machine.kindSsh,
          ),
        ],
      ),
    ),
    GoldenScenario(
      id: 'agents-reasoning-menu',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await tapGoldenFinder(
          tester,
          find.byType(DropdownButton<String>).first,
        );
      },
    ),
    GoldenScenario(
      id: 'agents-permission-menu',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await tapGoldenFinder(
          tester,
          find.byType(DropdownButton<String>).at(1),
        );
      },
    ),
    GoldenScenario(
      id: 'agents-mode-menu',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await tapGoldenFinder(
          tester,
          find.byType(DropdownButton<ComposerMode>),
        );
      },
    ),
    GoldenScenario(
      id: 'agents-running',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        sending: true,
        streamingThinkingActive: true,
        startedAt: '2026-01-02T11:59:42',
        streamingParts: [
          MessagePart.thinking(
            content:
                'The settings matrix needs one scenario for each owner-only topic.',
          ),
          MessagePart.toolCall(
            toolCall: ToolCallData(
              id: 'running-edit',
              title: 'Update golden scenarios',
              kind: 'edit',
              status: 'running',
              changedFiles: const ['test/goldens/golden_scenarios.dart'],
            ),
          ),
        ],
      ),
    ),
    GoldenScenario(
      id: 'agents-permission-request',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        sending: true,
        pendingPermissionRequest: goldenPermissionRequest(),
      ),
    ),
    GoldenScenario(
      id: 'agents-ask-request',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        sending: true,
        pendingAskRequest: goldenAskRequest(),
      ),
    ),
    GoldenScenario(
      id: 'agents-rate-limit',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        sending: true,
        rateLimit: RateLimitWait(
          retryAt: DateTime(2026, 1, 2, 14),
          attempt: 2,
          maxAttempts: 5,
          message: 'Provider rate limit reached',
        ),
      ),
    ),
    GoldenScenario(
      id: 'agents-plan-overlay',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(plan: goldenPlan()),
        composerMode: ComposerMode.plan,
      ),
    ),
    GoldenScenario(
      id: 'agents-plan-overlay-expanded',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(plan: goldenPlan()),
        composerMode: ComposerMode.plan,
      ),
      arrange: (state, tester) {
        state.expandPlanOverlay();
      },
    ),
    GoldenScenario(
      id: 'agents-disconnected-error',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        connectionStatus: ConnectionStatus.disconnected,
        globalError: 'Connection to the server was lost. Reconnecting failed.',
      ),
    ),
    GoldenScenario(
      id: 'agents-user-menu',
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) async {
        await tester.tap(find.byIcon(Icons.more_vert).last);
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      },
    ),
    GoldenScenario(
      id: 'agents-composer-ask-mode',
      build: (api, locale) => goldenBaseState(
        api,
        locale,
        detail: goldenThreadDetail(),
        composerText: 'Which screenshots still need review before merging?',
        composerMode: ComposerMode.ask,
      ),
    ),
    GoldenScenario(
      id: 'agents-narrow-conversation',
      size: const Size(430, 860),
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
    ),
    GoldenScenario(
      id: 'agents-narrow-sidebar',
      size: const Size(430, 860),
      build: (api, locale) =>
          goldenBaseState(api, locale, detail: goldenThreadDetail()),
      arrange: (state, tester) {
        state.openSidebar();
      },
    ),
  ];
}

AppState goldenOpenInState(GoldenApiService api, Locale locale) {
  final state = goldenBaseState(
    api,
    locale,
    detail: goldenThreadDetail(),
    editorLauncher: GoldenEditorLauncher(),
  );
  state.multiServerState.addTestConnection(
    ServerProfile(
      id: 'local',
      label: 'local',
      baseUrl: 'http://localhost',
      token: 'token',
      username: 'owner',
      createdAt: DateTime.utc(2026, 1, 1),
      isPrimary: true,
      isLocal: true,
    ),
    api,
  );
  return state;
}
