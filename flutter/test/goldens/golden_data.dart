part of 'golden_fixture.dart';

final goldenOwner = User(
  id: 1,
  username: 'owner',
  role: 'user',
  totpEnabled: true,
  isOwner: true,
  createdAt: '2025-11-01T09:00:00',
  providerId: 'devin-cli',
  providerCommand: 'devin',
  providerCommands: const {'codex': 'codex'},
);

final goldenUsers = [
  goldenOwner,
  User(
    id: 2,
    username: 'teammate',
    role: 'user',
    totpEnabled: false,
    createdAt: '2025-12-12T10:30:00',
    providerId: 'codex',
    providerCommand: 'codex',
  ),
  User(
    id: 3,
    username: 'disabled-user',
    role: 'user',
    totpEnabled: false,
    disabled: true,
    providerId: 'gemini',
    providerCommand: 'gemini',
  ),
];

final goldenProviders = [
  ProviderInfo(
    id: 'devin-cli',
    name: 'Devin CLI',
    commandPath: 'devin',
    builtin: true,
    version: '3000.17.27',
  ),
  ProviderInfo(
    id: 'codex',
    name: 'Codex',
    commandPath: 'codex',
    builtin: true,
    version: '0.102.0',
  ),
  ProviderInfo(
    id: 'gemini',
    name: 'Gemini',
    commandPath: 'gemini',
    builtin: true,
    installed: false,
    status: 'error',
    message: 'CLI not found',
  ),
];

final goldenModels = [
  ModelInfo(
    id: 'swe-2.1',
    label: 'SWE 2.1',
    costTier: 'standard',
    family: 'devin',
    maxContextTokens: 256000,
    maxOutputTokens: 32000,
    defaultReasoningEffort: 'medium',
    supportedReasoningEfforts: const ['low', 'medium', 'high'],
  ),
  ModelInfo(
    id: 'gpt-5.3-codex',
    label: 'GPT 5.3 Codex',
    costTier: 'standard',
    family: 'openai',
    maxContextTokens: 400000,
    maxOutputTokens: 64000,
    isNew: true,
  ),
];

final goldenMachines = [
  Machine(
    id: 1,
    name: 'Build workstation',
    kind: Machine.kindSsh,
    host: 'builder.internal',
    port: 22,
    sshUser: 'builder',
    sshFingerprint: 'SHA256:golden',
    hasSshKey: true,
    createdAt: '2025-12-01T09:00:00',
  ),
  Machine(
    id: 2,
    name: 'Windows test desktop',
    host: 'windows-test.internal',
    port: 5900,
    hasPassword: true,
    createdAt: '2025-12-04T09:00:00',
  ),
];

final goldenMcpServers = [
  const McpServerConfig(
    name: 'gitlab',
    transport: McpServerConfig.transportHttp,
    url: 'https://gitlab.com/api/v4/mcp',
    headers: {'Authorization': 'Bearer token'},
  ),
  const McpServerConfig(
    name: 'local-tools',
    command: 'devinorium-mcp',
    args: ['serve', '--local'],
    enabled: false,
  ),
];

final goldenProjects = [
  Project(
    id: 1,
    name: 'devinorium',
    path: '/repo/devinorium',
    pinned: true,
    isRepo: true,
    gitBranch: 'feat/golden-screenshots',
    projectType: 'flutter',
    createdAt: '2025-10-01T09:00:00',
    updatedAt: '2026-01-02T12:00:00',
  ),
  Project(
    id: 2,
    name: 'landing-page',
    path: '/repo/landing-page',
    isRepo: true,
    gitBranch: 'main',
    createdAt: '2025-11-14T09:00:00',
    updatedAt: '2026-01-01T12:00:00',
  ),
];

Thread goldenThread({
  String id = 'thread-main',
  String title = 'Golden screenshot matrix',
  String envMode = 'local',
  String updatedAt = '2026-01-02T11:58:00',
  bool unread = false,
}) {
  return Thread(
    id: id,
    title: title,
    projectId: 1,
    providerId: 'devin-cli',
    model: 'swe-2.1',
    permissionMode: 'normal',
    reasoningEffort: 'medium',
    branch: 'feat/golden-screenshots',
    envMode: envMode,
    createdAt: '2026-01-02T09:30:00',
    updatedAt: updatedAt,
    lastMessageRole: 'assistant',
    unread: unread,
  );
}

final goldenThreads = [
  goldenThread(),
  goldenThread(
    id: 'thread-review',
    title: 'Review merge request panel',
    updatedAt: '2026-01-02T11:20:00',
    unread: true,
  ),
  goldenThread(
    id: 'thread-release',
    title: 'Prepare release automation',
    updatedAt: '2026-01-02T10:30:00',
  ),
  goldenThread(
    id: 'thread-docs',
    title: 'Update contributor documentation',
    updatedAt: '2026-01-02T09:40:00',
  ),
];

List<Message> goldenMessages() => [
  Message(
    id: 1,
    role: 'user',
    content:
        'Add complete golden screenshot coverage for the app. Cover every page, every meaningful state, every theme, and every language.',
    createdAt: DateTime(2026, 1, 2, 10),
  ),
  Message(
    id: 2,
    role: 'assistant',
    content:
        'I will build a deterministic scenario matrix and generate the screenshots from the real application shell.',
    model: 'swe-2.1',
    createdAt: DateTime(2026, 1, 2, 10, 1),
    parts: [
      MessagePart.thinking(
        content:
            'First I need to inventory the routes, settings topics, panels, themes, and locales.',
      ),
      MessagePart.toolCall(
        toolCall: ToolCallData(
          id: 'tool-read',
          title: 'Read app shell',
          kind: 'read',
          status: 'completed',
          command: '{"file_path":"flutter/lib/views/app_view.dart"}',
          output:
              'import \'package:flutter/material.dart\';\n\n'
              'class AppView extends StatelessWidget {\n'
              '  const AppView({super.key});\n'
              '}\n',
        ),
      ),
      MessagePart.toolCall(
        toolCall: ToolCallData(
          id: 'tool-edit',
          title: 'Add golden harness',
          kind: 'edit',
          status: 'completed',
          changedFiles: const ['test/goldens/app_golden_test.dart'],
          diffs: [
            FileDiff(
              path: 'test/goldens/app_golden_test.dart',
              newText:
                  'void main() {\n'
                  '  testWidgets(\'golden matrix\', (tester) async {});\n'
                  '}\n',
            ),
          ],
        ),
      ),
      MessagePart.toolCall(
        toolCall: ToolCallData(
          id: 'tool-test',
          title: 'Run Flutter tests',
          kind: 'execute',
          status: 'completed',
          command: 'flutter test test/golden_matrix_test.dart',
          output: '00:04 +682: All tests passed!\n',
        ),
      ),
      MessagePart.text(
        content:
            'The matrix renders the real application shell at a fixed desktop size. Each scenario is captured in light, dark, and OLED themes for English and Chinese.',
      ),
    ],
  ),
  Message(
    id: 3,
    role: 'user',
    content:
        'Include populated data, loading and empty states, panels, dialogs, the editor, and narrow layouts.',
    createdAt: DateTime(2026, 1, 2, 10, 3),
  ),
  Message(
    id: 4,
    role: 'assistant',
    content:
        'Done. The scenario catalog is explicit, so adding a new page or state without adding it to the golden matrix fails the catalog test.',
    model: 'swe-2.1',
    createdAt: DateTime(2026, 1, 2, 10, 8),
  ),
];

ThreadDetail goldenThreadDetail({List<Message>? messages, Plan? plan}) {
  final items = messages ?? goldenMessages();
  return ThreadDetail(
    thread: goldenThread(),
    messages: items,
    totalMessages: items.length,
    plan: plan,
  );
}

Plan goldenPlan() => Plan(
  explanation: 'Build a complete and maintainable golden matrix.',
  steps: [
    PlanStep(
      step: 'Inventory screens, themes, and locales',
      status: 'completed',
    ),
    PlanStep(step: 'Create deterministic golden harness', status: 'completed'),
    PlanStep(step: 'Capture populated page states', status: 'in_progress'),
    PlanStep(step: 'Verify both test suites'),
  ],
);
