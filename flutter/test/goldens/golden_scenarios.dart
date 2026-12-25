import 'dart:async';
import 'dart:typed_data';

import 'package:devinorium_frontend/models/composer_mode.dart';
import 'package:devinorium_frontend/models/models.dart';
import 'package:devinorium_frontend/terminal/terminal_grid.dart';
import 'package:devinorium_frontend/views/git_panel.dart';
import 'package:devinorium_frontend/views/dev_merge_request_dialog.dart';
import 'package:devinorium_frontend/l10n/l10n.dart';
import 'package:devinorium_frontend/servers/multi_server_state.dart';
import 'package:devinorium_frontend/servers/server_profile.dart';
import 'package:devinorium_frontend/state/app_state.dart';
import 'package:devinorium_frontend/views/attachment_source_sheet.dart';
import 'package:devinorium_frontend/views/create_user_dialog.dart';
import 'package:devinorium_frontend/views/editor/editor_tab_bar.dart';
import 'package:devinorium_frontend/widgets/attachment_thumbnail.dart';
import 'package:devinorium_frontend/views/files_panel.dart';
import 'package:devinorium_frontend/views/folder_picker_dialog.dart';
import 'package:devinorium_frontend/views/issue_panel.dart';
import 'package:devinorium_frontend/views/merge_request_panel.dart';
import 'package:devinorium_frontend/views/password_dialogs.dart';
import 'package:devinorium_frontend/views/review_panel.dart';
import 'package:devinorium_frontend/views/settings_page.dart';
import 'package:devinorium_frontend/views/settings/topics.dart';
import 'package:devinorium_frontend/services/editor_launcher.dart';
import 'package:devinorium_frontend/views/sidebar/link_merge_request_dialog.dart';
import 'package:devinorium_frontend/terminal/terminal_tabs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'golden_fixture.dart';
import 'golden_harness.dart';

part 'golden_agent_scenarios.dart';
part 'golden_panel_scenarios.dart';
part 'golden_editor_scenarios.dart';
part 'golden_dialog_scenarios.dart';
part 'golden_dialog_core_scenarios.dart';
part 'golden_project_dialog_scenarios.dart';
part 'golden_review_dialog_scenarios.dart';
part 'golden_settings_scenarios.dart';

AppState goldenBaseState(
  GoldenApiService api,
  Locale locale, {
  ThreadDetail? detail,
  String? activeThreadId,
  bool threadLoading = false,
  bool sending = false,
  List<MessagePart> streamingParts = const [],
  bool streamingThinkingActive = false,
  PermissionRequest? pendingPermissionRequest,
  AskRequest? pendingAskRequest,
  RateLimitWait? rateLimit,
  String? composerText,
  ComposerMode composerMode = ComposerMode.code,
  List<({String filename, String mime, Uint8List bytes})> attachments =
      const [],
  List<PathRef> pathRefs = const [],
  List<ThreadReference> threadReferences = const [],
  List<MachineReference> machineReferences = const [],
  DialogKind? dialog,
  bool authRequired = false,
  SetupStatus? setupStatus,
  String? mergeRequestUrl,
  String? issueUrl,
  String? globalError,
  int? settingsTopicIndex,
  ConnectionStatus connectionStatus = ConnectionStatus.connected,
  String? startedAt,
  MergeRequestLink? linkedMergeRequest,
  String? lastRunStatus,
  bool cloningRepo = false,
  String? cloneRepoResult,
  bool projectList = false,
  bool extraServer = false,
  EditorLauncher? editorLauncher,
}) {
  final threadId = activeThreadId ?? detail?.thread.id ?? 'thread-main';
  final servers = extraServer ? MultiServerState() : null;
  if (servers != null) {
    servers.addTestConnection(
      ServerProfile(
        id: 'staging',
        label: 'staging',
        baseUrl: 'https://staging.example.com',
        token: 'token',
        username: 'owner',
        createdAt: DateTime.utc(2026, 1, 1),
        isPrimary: false,
      ),
      api,
    );
  }
  return AppState.test(
    editorLauncher: editorLauncher,
    multiServerState: servers,
    api: api,
    user: goldenOwner,
    users: goldenUsers,
    projects: goldenProjects,
    threads: goldenThreads,
    groups: [
      ThreadGroup(
        id: 1,
        name: 'Releases',
        position: 0,
        createdAt: '2025-12-01T09:00:00Z',
      ),
    ],
    projectGroups: [
      ProjectGroup(
        id: 1,
        name: 'Product',
        position: 0,
        createdAt: '2025-11-01T09:00:00Z',
      ),
    ],
    models: goldenModels,
    providers: goldenProviders,
    providerVersions: const {
      'devin-cli': ProviderVersion(
        providerId: 'devin-cli',
        providerName: 'Devin CLI',
        installedVersion: '3000.17.27',
        latestVersion: '3000.17.27',
      ),
    },
    machines: goldenMachines,
    mcpServers: goldenMcpServers,
    skills: const [
      Skill(
        name: 'release-check',
        description: 'Validate release readiness',
        argumentHint: '[version]',
        source: 'user',
      ),
    ],
    activeProjectId: projectList ? null : 1,
    activeThreadId: projectList ? null : threadId,
    activeThreadDetail: projectList ? null : detail,
    threadLoading: threadLoading,
    sending: sending,
    streamingParts: streamingParts,
    streamingThinkingActive: streamingThinkingActive,
    startedAt: startedAt,
    pendingPermissionRequest: pendingPermissionRequest,
    pendingAskRequest: pendingAskRequest,
    rateLimit: rateLimit,
    composerText: composerText,
    composerMode: composerMode,
    attachments: attachments,
    pathRefs: pathRefs,
    threadReferences: threadReferences,
    machineReferences: machineReferences,
    selectedModel: 'swe-2.1',
    selectedReasoning: 'medium',
    selectedPermission: 'normal',
    selectedProvider: 'devin-cli',
    locale: locale,
    settingsTopicIndex: settingsTopicIndex,
    dialog: dialog,
    authRequired: authRequired,
    setupStatus: setupStatus,
    mergeRequestUrl: mergeRequestUrl,
    issueUrl: issueUrl,
    globalError: globalError,
    connectionStatus: connectionStatus,
    linkedMergeRequest: linkedMergeRequest,
    lastRunStatus: lastRunStatus,
    serverVersion: '0.122.0',
    cloningRepo: cloningRepo,
    cloneRepoResult: cloneRepoResult,
    threadContextUsage: const ThreadContextUsage(
      hasSession: true,
      usage: UsageTotals(
        records: 18,
        inputTokens: 148000,
        outputTokens: 26000,
        thoughtTokens: 9100,
        cachedReadTokens: 44000,
        cachedWriteTokens: 1200,
        totalTokens: 228300,
        costs: [UsageCost(currency: 'USD', amount: 3.84)],
      ),
    ),
  );
}

ThreadDetail emptyGoldenThreadDetail() {
  return ThreadDetail(
    thread: goldenThread(id: 'thread-empty', title: 'New empty thread'),
    messages: const [],
    totalMessages: 0,
  );
}

List<Message> goldenMessageTypeSamples() {
  final image = goldenImageBytes();
  return [
    Message(
      id: 10,
      role: 'system',
      content: 'Thread sharing was enabled for the release reviewers.',
      createdAt: DateTime(2026, 1, 2, 9, 58),
    ),
    Message(
      id: 11,
      role: 'user',
      content: 'Use these inputs for the visual pass.',
      createdAt: DateTime(2026, 1, 2, 10),
      attachments: [
        Attachment(
          filename: 'layout.png',
          size: image.length,
          mime: 'image/png',
          index: 0,
          bytes: image,
        ),
        Attachment(filename: 'pubspec.yaml', size: 1447, mime: 'text/plain'),
        Attachment(
          filename: 'flutter/lib',
          size: 0,
          isPathRef: true,
          isDir: true,
        ),
        Attachment(
          filename: 'Review merge request panel',
          size: 0,
          isThreadRef: true,
        ),
        Attachment(
          filename: 'Build workstation',
          size: 0,
          isMachineRef: true,
          machineKind: Machine.kindSsh,
        ),
      ],
    ),
    Message(
      id: 12,
      role: 'assistant',
      content: '',
      model: 'swe-2.1',
      createdAt: DateTime(2026, 1, 2, 10, 2),
      parts: [
        MessagePart.toolCall(
          toolCall: ToolCallData(
            id: 'failed-test',
            title: 'Run Flutter tests',
            kind: 'execute',
            status: 'failed',
            command: 'flutter test',
            output: '00:12 +140 -1: Some tests failed.\n',
          ),
        ),
        MessagePart.text(
          content:
              'The failing golden is isolated in the terminal output above.',
        ),
      ],
    ),
  ];
}

int goldenTopicIndex(SettingsTopic topic) {
  return settingsTopicOrder(true).indexOf(topic);
}

GoldenScenario settingsScenario(SettingsTopic topic) {
  return GoldenScenario(
    id: 'settings-${topic.name}',
    build: (api, locale) => goldenBaseState(
      api,
      locale,
      detail: goldenThreadDetail(),
      settingsTopicIndex: goldenTopicIndex(topic),
    ),
    arrange: (state, tester) {
      state.setPage(MainPage.settings);
    },
  );
}

BuildContext goldenDialogContext(WidgetTester tester) {
  return tester.element(find.byType(Scaffold).first);
}

void showGoldenDialog(WidgetTester tester, Widget child) {
  unawaited(
    showDialog<void>(
      context: goldenDialogContext(tester),
      builder: (_) => child,
    ),
  );
}

Future<void> tapGoldenKey(WidgetTester tester, String key) async {
  final target = find.byKey(Key(key));
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
}

Future<void> pumpGoldenPopup(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> tapGoldenFinder(WidgetTester tester, Finder target) async {
  await tester.tap(target);
  await pumpGoldenPopup(tester);
}

Future<void> openGoldenSettings(AppState state, WidgetTester tester) async {
  state.setPage(MainPage.settings);
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> selectMergeRequestTab(WidgetTester tester, int index) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  final tabs = find.descendant(
    of: find.byType(MergeRequestPanel),
    matching: find.byType(Tab),
  );
  await tester.tapAt(tester.getCenter(tabs.at(index)));
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> openGoldenPipelineJobs(WidgetTester tester) async {
  await selectMergeRequestTab(tester, 3);
  final tile = find.ancestor(
    of: find.text('golden-tests'),
    matching: find.byType(InkWell),
  );
  for (final element in tile.evaluate().toSet()) {
    (element.widget as InkWell).onTap?.call();
  }
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

PermissionRequest goldenPermissionRequest() {
  return PermissionRequest(
    requestId: 'permission-1',
    scope: 'Exec(git)',
    title: 'Run git commit?',
    input: 'git commit -m "test: add golden screenshots"',
    options: [
      PermissionOption(id: 'once', kind: 'AllowOnce', label: 'Allow once'),
      PermissionOption(
        id: 'always',
        kind: 'AllowAlways',
        label: 'Always allow',
      ),
      PermissionOption(id: 'reject', kind: 'Reject', label: 'Reject'),
    ],
  );
}

AskRequest goldenAskRequest() {
  return AskRequest(
    requestId: 'ask-1',
    message:
        'A few details are needed before the release automation can continue.',
    questions: [
      AskQuestion(
        id: 'channel',
        prompt: 'Which release channel should be used?',
        description: 'The channel decides which users receive the build.',
        fieldType: 'single_select',
        required: true,
        options: [
          AskOption(value: 'stable', label: 'Stable'),
          AskOption(value: 'beta', label: 'Beta'),
        ],
      ),
      AskQuestion(
        id: 'notes',
        prompt: 'Release notes',
        description: 'A short summary for the changelog.',
        fieldType: 'text',
      ),
      AskQuestion(
        id: 'publish',
        prompt: 'Publish immediately?',
        fieldType: 'boolean',
        required: true,
      ),
    ],
  );
}

List<GoldenScenario> buildGoldenScenarios() {
  return [
    ...buildGoldenAgentScenarios(),
    ...buildGoldenPanelScenarios(),
    ...buildGoldenEditorScenarios(),
    ...buildGoldenDialogScenarios(),
    ...buildGoldenSettingsScenarios(),
  ];
}
