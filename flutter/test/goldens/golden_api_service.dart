part of 'golden_fixture.dart';

class GoldenApiService extends ApiService {
  GoldenApiService()
    : super(client: ApiClient.withClient(MockClient(_mockResponse)));

  bool failReads = false;
  bool emptyFiles = false;
  bool failFiles = false;
  bool emptyGit = false;
  bool unstagedOnlyGit = false;
  bool failGit = false;
  bool emptyReview = false;
  bool failReview = false;
  bool emptyUsage = false;
  bool failUsage = false;
  bool emptyAudit = false;
  bool failAudit = false;
  bool serverUpdateAvailable = false;
  bool blockFiles = false;
  bool blockGit = false;
  bool blockMessageChunks = false;
  bool failMessageChunks = false;
  Future<void>? readGate;

  static Future<http.Response> _mockResponse(http.Request request) async {
    Object? body;
    if (request.url.path.endsWith('/api/git-connections/gitlab/proxy')) {
      final proxyPath = request.url.queryParameters['path'] ?? '';
      if (proxyPath.contains('/merge_requests/86') ||
          proxyPath.contains('/issues/86')) {
        return Future.delayed(
          const Duration(seconds: 2),
          () => http.Response('{}', 200),
        );
      }
      if (proxyPath.contains('/merge_requests/85') ||
          proxyPath.contains('/issues/85')) {
        return http.Response(jsonEncode({'error': 'not found'}), 404);
      }
      body = _gitlabProxyBody(proxyPath);
    } else if (request.url.path.endsWith(
      '/api/git-connections/gitlab/pipelines/jobs/logs',
    )) {
      final cargo = request.url.queryParameters['job_id'] == '502';
      body = {
        'job': {
          'id': cargo ? 502 : 501,
          'name': cargo ? 'cargo test' : 'flutter test',
          'status': cargo ? 'success' : 'running',
          'stage': 'test',
          'web_url':
              'https://gitlab.com/HttpAnimations/devinorium/-/jobs/${cargo ? 502 : 501}',
          'started_at': '2026-01-02T11:58:00',
          'finished_at': cargo ? '2026-01-02T11:59:00' : null,
          'duration': cargo ? 120.0 : 42.0,
        },
        'trace':
            '\$ cargo test\n'
            '   Compiling devinorium v0.122.0\n'
            '    Finished test profile in 18.42s\n'
            'test result: ok. 412 passed; 0 failed\n',
      };
    } else if (request.url.path.endsWith(
      '/api/git-connections/gitlab/pipelines/jobs',
    )) {
      body = {
        '_list': [
          {
            'id': 501,
            'name': 'flutter test',
            'status': 'running',
            'stage': 'test',
            'web_url':
                'https://gitlab.com/HttpAnimations/devinorium/-/jobs/501',
            'started_at': '2026-01-02T11:58:00',
            'duration': 42.0,
          },
          {
            'id': 502,
            'name': 'cargo test',
            'status': 'success',
            'stage': 'test',
            'web_url':
                'https://gitlab.com/HttpAnimations/devinorium/-/jobs/502',
            'started_at': '2026-01-02T11:57:00',
            'finished_at': '2026-01-02T11:59:00',
            'duration': 120.0,
          },
        ],
      };
    } else if (request.url.path.endsWith(
      '/api/git-connections/gitlab/pipelines',
    )) {
      body = {
        '_list': [
          {
            'id': 9042,
            'status': 'running',
            'name': 'golden-tests',
            'web_url':
                'https://gitlab.com/HttpAnimations/devinorium/-/pipelines/9042',
            'ref_name': 'feat/golden-screenshots',
            'created_at': '2026-01-02T11:58:00',
            'updated_at': '2026-01-02T12:00:00',
            'can_cancel': true,
          },
        ],
      };
    }
    return http.Response(jsonEncode(body ?? <String, dynamic>{}), 200);
  }

  static Map<String, dynamic> _gitlabProxyBody(String path) {
    const author = {'name': 'Owner', 'username': 'owner'};
    const mergeRequestPath =
        'projects/HttpAnimations%2Fdevinorium/merge_requests/84';
    const issuePath = 'projects/HttpAnimations%2Fdevinorium/issues/31';
    if (path == mergeRequestPath) {
      return {
        'title': 'Add golden screenshot coverage',
        'description':
            'Covers application pages, states, themes, and languages with deterministic screenshots.',
        'state': 'opened',
        'source_branch': 'feat/golden-screenshots',
        'target_branch': 'main',
        'iid': 84,
        'web_url':
            'https://gitlab.com/HttpAnimations/devinorium/-/merge_requests/84',
        'draft': false,
        'has_conflicts': false,
        'merge_when_pipeline_succeeds': false,
        'author': author,
        'created_at': '2026-01-02T10:00:00',
        'updated_at': '2026-01-02T12:00:00',
        'diff_refs': {'base_sha': '1111111', 'head_sha': 'a93c842'},
      };
    }
    if (path == '$mergeRequestPath/diffs?per_page=100') {
      return {
        '_list': [
          {
            'old_path': 'flutter/lib/views/thread_page.dart',
            'new_path': 'flutter/lib/views/thread_page.dart',
            'diff':
                '@@ -10,6 +10,7 @@ class ThreadPage extends StatelessWidget {\n'
                '   Widget build(BuildContext context) {\n'
                '-    return const SizedBox.shrink();\n'
                '+    return const GoldenThreadView();\n'
                '   }\n'
                ' }\n',
            'new_file': false,
            'deleted_file': false,
            'renamed_file': false,
            'generated_file': false,
          },
          {
            'old_path': 'test/goldens/golden_matrix_test.dart',
            'new_path': 'test/goldens/golden_matrix_test.dart',
            'diff':
                '@@ -0,0 +1,18 @@\n'
                '+void main() {\n'
                '+  testWidgets(\'golden matrix\', (tester) async {});\n'
                '+}\n',
            'new_file': true,
          },
        ],
      };
    }
    if (path == '$mergeRequestPath/notes?per_page=100' ||
        path == '$issuePath/notes?per_page=100') {
      return {
        '_list': [
          {
            'author': author,
            'body':
                'The matrix covers the populated shell and the narrow layout.',
            'created_at': '2026-01-02T11:30:00',
            'system': false,
            'resolved': false,
          },
          {
            'author': {'name': 'GitLab', 'username': 'gitlab'},
            'body': 'added 2 commits',
            'created_at': '2026-01-02T11:58:00',
            'system': true,
            'resolved': false,
          },
        ],
      };
    }
    if (path == issuePath) {
      return {
        'title': 'Golden coverage is missing',
        'description':
            'Every application page needs deterministic screenshots for visual regressions.',
        'state': 'opened',
        'iid': 31,
        'web_url': 'https://gitlab.com/HttpAnimations/devinorium/-/issues/31',
        'author': author,
        'created_at': '2026-01-01T09:00:00',
        'updated_at': '2026-01-02T11:00:00',
        'labels': ['testing', 'frontend'],
        'milestone': {'title': '0.123.0'},
        'assignees': [author],
      };
    }
    return {'_list': <dynamic>[]};
  }

  static const sampleFile = '''import 'package:flutter/material.dart';

class GoldenScreen extends StatelessWidget {
  const GoldenScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(child: Text('Golden coverage')),
    );
  }
}
''';

  static const updatedFile = '''import 'package:flutter/material.dart';

class GoldenScreen extends StatelessWidget {
  const GoldenScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(child: Text('Golden coverage complete')),
    );
  }
}
''';

  static const sampleMarkdown = '''# Devinorium

Golden screenshot fixture documentation.

- Capture every major application surface
- Compare light, dark, and OLED themes
- Keep English and Chinese text visible

## Verification

Run the Flutter test suite before merging.
''';

  static const sampleYaml = '''name: devinorium_frontend
version: 0.122.0+171

dependencies:
  flutter:
    sdk: flutter
  provider: ^6.1.0
  shared_preferences: ^2.5.5

dev_dependencies:
  flutter_test:
    sdk: flutter
''';

  static const updatedYaml = '''name: devinorium_frontend
version: 0.122.0+171

dependencies:
  flutter:
    sdk: flutter
  provider: ^6.1.0
  shared_preferences: ^2.5.5
  clock: ^1.1.3

dev_dependencies:
  flutter_test:
    sdk: flutter
''';

  @override
  Future<TotpSetupResponse> totpSetup({String? password, String? code}) async {
    return TotpSetupResponse(
      secret: 'JBSW Y3DP EHPK 3PXP',
      otpauthUri:
          'otpauth://totp/Devinorium:owner?secret=JBSWY3DPEHPK3PXP&issuer=Devinorium',
    );
  }

  @override
  Future<List<User>> listUsers() async => goldenUsers;

  @override
  Future<List<GitConnection>> listGitConnections() async => const [
    GitConnection(
      id: 'gitlab',
      name: 'GitLab',
      enabled: true,
      available: true,
      authed: true,
      account: 'owner',
    ),
    GitConnection(id: 'github', name: 'GitHub', enabled: true),
  ];

  @override
  Future<String?> getCloneRoot() async => '/srv/devinorium/clones';

  @override
  Future<String?> getWorktreeRoot() async => '/srv/devinorium/worktrees';

  @override
  Future<String?> getProjectRoot() async => '/srv/devinorium/projects';

  @override
  Future<ProviderVersion> providerVersion({String? provider}) async {
    if (provider == 'codex') {
      return const ProviderVersion(
        providerId: 'codex',
        providerName: 'Codex',
        installedVersion: '0.102.0',
        latestVersion: '0.102.0',
      );
    }
    if (provider == 'gemini') throw StateError('CLI not found');
    return const ProviderVersion(
      providerId: 'devin-cli',
      providerName: 'Devin CLI',
      installedVersion: '3000.17.27',
      latestVersion: '3000.17.27',
    );
  }

  @override
  Future<TailscaleInfo> tailscaleStatus() async => const TailscaleInfo(
    localMode: false,
    installed: true,
    backendState: 'Running',
    magicDnsName: 'builder.tail-example.ts.net',
    tailnetIpv4: ['100.64.0.8'],
    serveEnabled: true,
    serveDesired: true,
    httpsUrl: 'https://builder.tail-example.ts.net/',
    httpsReachable: true,
    endpoints: [
      TailscaleEndpoint(
        kind: 'tailscale-https',
        label: 'Tailscale HTTPS',
        url: 'https://builder.tail-example.ts.net/',
        reachable: true,
      ),
    ],
  );

  @override
  Future<ServerConfig> serverConfig() async {
    return const ServerConfig(
      host: '127.0.0.1',
      port: 7878,
      defaultModel: 'glm-5-2',
      maxBodyBytes: 16777216,
      dataDir: '/home/owner/.local/share/devinorium',
      pushContact: 'mailto:owner@example.com',
    );
  }

  @override
  Future<bool> saveServerConfig(Map<String, dynamic> body) async => false;

  @override
  Future<bool> getServerAutoUpdate() async => true;

  @override
  Future<bool> setServerAutoUpdate(bool enabled) async => enabled;

  @override
  Future<ServerUpdateCheck> checkServerUpdate() async {
    if (!serverUpdateAvailable) return const ServerUpdateCheck();
    return const ServerUpdateCheck(
      currentVersion: '0.122.0',
      latestVersion: '0.123.0',
      latestTag: 'v0.123.0',
      releaseUrl:
          'https://gitlab.com/HttpAnimations/devinorium/-/releases/v0.123.0',
      assetName: 'devinorium-linux-x64.tar.gz',
      updateAvailable: true,
      updatable: true,
    );
  }

  @override
  Future<List<Machine>> machines() async => goldenMachines;

  @override
  Future<List<McpServerConfig>> mcpServers() async => goldenMcpServers;

  static const speechModelFixtures = [
    SpeechModel(
      id: 'handy-computer/parakeet-unified-en-0.6b-gguf',
      revision: '7e948f21b7bdbac698d3318db9d350f1096f3b6c',
      name: 'Parakeet Unified English 0.6B',
      description: 'Best all-around choice for English dictation',
      filename: 'parakeet-unified-en-0.6b-Q8_0.gguf',
      size: 731357568,
      sha256:
          '4b50b6dd862bf6e346929aaf4f5eaacec003bfa3f56462d6c874b41ef2f38795',
      license: 'NVIDIA Open Model License',
      languages: ['en'],
      recommended: true,
      supportsStreaming: true,
      supportsLanguageDetection: false,
      supportsTranslation: false,
      state: 'installed',
      selected: true,
      downloadedBytes: 731357568,
      totalBytes: 731357568,
    ),
    SpeechModel(
      id: 'handy-computer/cohere-transcribe-2.0-nano-gguf',
      revision: 'e964315c3683c5c767418452ccce0819f455ac11',
      name: 'Cohere Transcribe 2 Nano',
      description: 'Fast, accurate dictation in 14 languages',
      filename: 'cohere-transcribe-2.0-nano-Q8_0.gguf',
      size: 527797280,
      sha256:
          '2afb16bce03e75f2c25aefc3dbc0eaba8734a98a6ddb3bba50147d6b6fcbcd89',
      license: 'Apache 2.0',
      languages: ['en', 'zh', 'fr', 'de'],
      recommended: false,
      supportsStreaming: false,
      supportsLanguageDetection: true,
      supportsTranslation: false,
      state: 'downloadable',
      selected: false,
      downloadedBytes: 0,
      totalBytes: 527797280,
    ),
  ];

  @override
  Future<SpeechModelsResponse> speechModels() async =>
      const SpeechModelsResponse(
        models: speechModelFixtures,
        selectedModelId: 'handy-computer/parakeet-unified-en-0.6b-gguf',
      );

  @override
  Future<SpeechSettings> speechSettings() async => const SpeechSettings(
    language: 'auto',
    removeFillers: true,
    customVocabulary: ['Devinorium', 'GitLab'],
  );

  @override
  Future<SpeechSettings> saveSpeechSettings(SpeechSettings settings) async =>
      settings;

  @override
  Future<List<PluginInfo>> plugins({String? cwd}) async => const [
    PluginInfo(
      name: 'release-tools',
      version: '1.4.0',
      description: 'Release and changelog helpers',
      author: 'Devinorium',
      enabled: true,
      source: 'user',
      install: 'git',
      path: '/srv/plugins/release-tools',
      manageable: true,
      skills: ['release-check'],
      commands: ['/release'],
    ),
    PluginInfo(
      name: 'project-local',
      version: '0.2.0',
      description: 'Project scoped review helpers',
      enabled: false,
      source: 'project',
      skills: ['review-patch'],
    ),
  ];

  @override
  Future<FederationNodesResponse> federationNodes() async =>
      FederationNodesResponse(
        selfName: 'hub',
        selfVersion: '0.122.0',
        nodes: [
          FederationNode(
            id: 'node-workstation',
            name: 'Workstation',
            baseUrl: 'https://workstation.example.com',
            version: '0.122.0',
            online: true,
            lastSeenAt: '2026-01-02T12:00:00',
          ),
          FederationNode(
            id: 'node-mac',
            name: 'Mac mini',
            online: false,
            lastSeenAt: '2026-01-01T12:00:00',
          ),
        ],
      );

  @override
  Future<List<DiscoveredMachine>> discoveredMachines() async => [
    DiscoveredMachine(
      nodeId: 'node-office',
      name: 'Office PC',
      version: '0.122.0',
      url: 'http://192.168.1.20:7878',
    ),
    DiscoveredMachine(
      nodeId: 'node-workstation',
      name: 'Workstation',
      version: '0.122.0',
      url: 'http://192.168.1.21:7878',
      paired: true,
    ),
  ];

  @override
  Future<UsageSummary> usageSummary({int days = 30}) async {
    if (failUsage) throw Exception('usage backend unavailable');
    if (emptyUsage) {
      return const UsageSummary(
        sinceDay: '2026-01-01',
        untilDay: '2026-01-30',
        buckets: [],
        totals: UsageTotals(
          records: 0,
          inputTokens: 0,
          outputTokens: 0,
          thoughtTokens: 0,
          cachedReadTokens: 0,
          cachedWriteTokens: 0,
          totalTokens: 0,
          costs: [],
        ),
      );
    }
    final buckets = [
      for (var i = 0; i < 12; i++)
        UsageBucket(
          day: '2026-01-${(i + 1).toString().padLeft(2, '0')}',
          providerId: i.isEven ? 'devin-cli' : 'codex',
          model: i.isEven ? 'swe-2.1' : 'gpt-5.3-codex',
          records: 2 + i,
          inputTokens: 12000 + i * 1800,
          outputTokens: 2800 + i * 500,
          thoughtTokens: 1000 + i * 240,
          cachedReadTokens: 3000 + i * 600,
          cachedWriteTokens: 200 + i * 40,
          totalTokens: 18800 + i * 3140,
          costAmount: 0.4 + i * 0.08,
          costCurrency: 'USD',
        ),
    ];
    return UsageSummary(
      sinceDay: '2026-01-01',
      untilDay: '2026-01-30',
      buckets: buckets,
      totals: const UsageTotals(
        records: 102,
        inputTokens: 214000,
        outputTokens: 52000,
        thoughtTokens: 18000,
        cachedReadTokens: 72000,
        cachedWriteTokens: 4200,
        totalTokens: 360200,
        costs: [UsageCost(currency: 'USD', amount: 8.74)],
      ),
    );
  }

  @override
  Future<List<AuditEntry>> listAudit({int? limit, int? offset}) async {
    if (failAudit) throw Exception('audit backend unavailable');
    if (emptyAudit) return const [];
    final entries = [
      const AuditEntry(
        id: 4,
        userId: 1,
        username: 'owner',
        action: 'project.create',
        detail: {'project': 'devinorium'},
        ipHash: 'a94a8fe5',
        createdAt: '2026-01-02T11:58:00',
      ),
      const AuditEntry(
        id: 3,
        userId: 1,
        username: 'owner',
        action: 'settings.update',
        detail: {'key': 'web_access'},
        createdAt: '2026-01-02T11:42:00',
      ),
      const AuditEntry(
        id: 2,
        userId: 2,
        username: 'teammate',
        action: 'thread.create',
        detail: {'thread': 'Golden screenshots'},
        createdAt: '2026-01-02T10:16:00',
      ),
      const AuditEntry(
        id: 1,
        action: 'server.start',
        createdAt: '2026-01-02T09:00:00',
      ),
    ];
    final start = offset ?? 0;
    if (start >= entries.length) return const [];
    final end = limit == null || start + limit > entries.length
        ? entries.length
        : start + limit;
    return entries.sublist(start, end);
  }

  @override
  Future<FileContent> readFile({
    required String path,
    int? projectId,
    String? threadId,
    bool includeDiff = false,
  }) async {
    final gate = readGate;
    if (gate != null) await gate;
    if (failReads) throw Exception('file backend unavailable');
    if (path.endsWith('.bin')) {
      final bytes = List<int>.generate(256, (index) => index);
      return FileContent(
        path: path,
        mime: 'application/octet-stream',
        size: bytes.length,
        base64: base64Encode(bytes),
        sha256: '456789abcdef0123',
        lastModified: DateTime.utc(2026, 1, 2, 12),
      );
    }
    if (path.endsWith('.png')) {
      final bytes = goldenImageBytes();
      return FileContent(
        path: path,
        mime: 'image/png',
        size: bytes.length,
        base64: base64Encode(bytes),
        sha256: '89abcdef01234567',
        lastModified: DateTime.utc(2026, 1, 2, 12),
      );
    }
    if (path.endsWith('empty.txt')) {
      return FileContent(
        path: path,
        mime: 'text/plain',
        size: 0,
        base64: '',
        text: '',
        sha256: 'empty',
        lastModified: DateTime.utc(2026, 1, 2, 12),
      );
    }
    final text = path.endsWith('README.md')
        ? sampleMarkdown
        : path.endsWith('pubspec.yaml')
        ? sampleYaml
        : sampleFile;
    final updated = path.endsWith('pubspec.yaml') ? updatedYaml : updatedFile;
    return FileContent(
      path: path,
      mime: 'text/plain',
      size: utf8.encode(text).length,
      base64: base64Encode(utf8.encode(text)),
      text: text,
      diff: includeDiff
          ? FileDiff(path: path, oldText: text, newText: updated)
          : null,
      sha256: '0123456789abcdef',
      lastModified: DateTime.utc(2026, 1, 2, 12),
    );
  }

  @override
  Future<FileContent> writeFile({
    required String path,
    int? projectId,
    String? threadId,
    required String content,
    String? expectedSha256,
  }) async {
    return FileContent(
      path: path,
      mime: 'text/plain',
      size: utf8.encode(content).length,
      base64: base64Encode(utf8.encode(content)),
      text: content,
      sha256: 'fedcba9876543210',
      lastModified: DateTime.utc(2026, 1, 2, 12),
    );
  }

  @override
  Future<List<DirEntry>> listFiles({
    String? path,
    int? projectId,
    String? threadId,
    String? nodeId,
    int? limit,
    int? offset,
  }) async {
    if (blockFiles) await Completer<void>().future;
    if (failFiles) throw Exception('file listing unavailable');
    if (emptyFiles) return const [];
    if (path == 'lib' || path == '/repo/devinorium/lib') {
      return [
        DirEntry(name: 'main.dart', isDir: false, size: 8200),
        DirEntry(name: 'views', isDir: true, size: 0),
        DirEntry(name: 'state', isDir: true, size: 0),
      ];
    }
    return [
      DirEntry(name: 'lib', isDir: true, size: 0),
      DirEntry(name: 'test', isDir: true, size: 0),
      DirEntry(
        name: 'pubspec.yaml',
        isDir: false,
        size: 1447,
        gitStatus: 'modified',
      ),
      DirEntry(name: 'README.md', isDir: false, size: 7512),
      DirEntry(name: 'icon.png', isDir: false, size: 3438),
      DirEntry(name: 'archive.bin', isDir: false, size: 20480),
      DirEntry(
        name: 'notes.txt',
        isDir: false,
        size: 230,
        gitStatus: 'untracked',
      ),
      DirEntry(name: 'empty.txt', isDir: false, size: 0),
    ];
  }

  @override
  Future<GitChanges> gitChanges(
    int projectId, {
    bool force = false,
    String? threadId,
  }) async {
    if (blockGit) await Completer<void>().future;
    if (failGit) throw Exception('git backend unavailable');
    if (emptyGit) {
      return GitChanges(
        branch: 'feat/golden-screenshots',
        ahead: 0,
        behind: 0,
        staged: const [],
        unstaged: const [],
      );
    }
    return GitChanges(
      branch: 'feat/golden-screenshots',
      ahead: 2,
      behind: 1,
      staged: unstagedOnlyGit
          ? const []
          : [
              GitChangeEntry(
                path: 'test/goldens/app_golden_test.dart',
                status: 'added',
              ),
            ],
      unstaged: [
        GitChangeEntry(
          path: 'flutter/lib/views/thread_page.dart',
          status: 'modified',
        ),
        GitChangeEntry(path: 'notes.txt', status: 'untracked'),
      ],
    );
  }

  @override
  Future<GitRepoInfo> gitRepoStatus(
    int projectId, {
    bool force = false,
    String? threadId,
  }) async {
    return GitRepoInfo(
      isRepo: true,
      branch: 'feat/golden-screenshots',
      worktreePath: '/repo/devinorium',
      toplevel: '/repo/devinorium',
      commonDir: '/repo/devinorium/.git',
      ahead: 2,
      behind: 1,
    );
  }

  @override
  Future<GitLogPage> gitLog(
    int projectId, {
    int limit = 30,
    int offset = 0,
    String? threadId,
  }) async {
    if (offset > 0) return GitLogPage();
    return GitLogPage(
      commits: [
        GitCommit(
          sha: 'a93c84210f8e65f00112233445566778899aabb',
          subject: 'feat: add sidebar project tools',
          author: 'Owner',
          email: 'owner@example.com',
          timestamp: DateTime(2026, 1, 2, 12).millisecondsSinceEpoch ~/ 1000,
          refs: 'HEAD -> feat/golden-screenshots',
        ),
        GitCommit(
          sha: 'f3a225610f8e65f00112233445566778899aabb',
          subject: 'fix: keep sidebar version inside narrow layouts',
          author: 'Owner',
          email: 'owner@example.com',
          timestamp: DateTime(2026, 1, 2, 11).millisecondsSinceEpoch ~/ 1000,
        ),
      ],
    );
  }

  @override
  Future<List<GitBranch>> gitBranches(
    int projectId, {
    String? query,
    int limit = 100,
    bool force = false,
    String? threadId,
  }) async {
    return [
      GitBranch(
        name: 'main',
        refname: 'refs/heads/main',
        isDefault: true,
        committerDate: 1767210000,
      ),
      GitBranch(
        name: 'feat/golden-screenshots',
        refname: 'refs/heads/feat/golden-screenshots',
        isCurrent: true,
        committerDate: 1767220800,
        ahead: 2,
        behind: 1,
      ),
    ];
  }

  @override
  Future<List<GitWorktree>> gitWorktrees(
    int projectId, {
    bool force = false,
    String? threadId,
  }) async {
    return [
      GitWorktree(
        path: '/repo/devinorium',
        head: 'a93c842',
        branch: 'feat/golden-screenshots',
        isMain: true,
      ),
    ];
  }

  @override
  Future<GitRemoteInfo?> gitRemote(int projectId, {String? threadId}) async {
    return const GitRemoteInfo(
      provider: 'gitlab',
      hostname: 'gitlab.com',
      projectPath: 'HttpAnimations/devinorium',
      webUrl: 'https://gitlab.com/HttpAnimations/devinorium',
    );
  }

  @override
  Future<List<MergeRequestLink>> gitMergeRequests(
    int projectId, {
    String? threadId,
  }) async {
    if (failReview) throw Exception('review backend unavailable');
    if (emptyReview) return const [];
    return const [
      MergeRequestLink(
        iid: 84,
        title: 'Add golden screenshot coverage',
        state: 'opened',
        sourceBranch: 'feat/golden-screenshots',
        targetBranch: 'main',
        webUrl:
            'https://gitlab.com/HttpAnimations/devinorium/-/merge_requests/84',
      ),
    ];
  }

  @override
  Future<List<GitIssueSummary>> gitIssues(
    int projectId, {
    String? threadId,
  }) async {
    if (emptyReview) return const [];
    return const [
      GitIssueSummary(
        iid: 31,
        title: 'Golden coverage is missing',
        state: 'opened',
        webUrl: 'https://gitlab.com/HttpAnimations/devinorium/-/issues/31',
        labels: ['testing', 'frontend'],
      ),
    ];
  }

  @override
  Future<Uri> browserWebSocketUri(String threadId) async =>
      Uri.parse('ws://localhost/api/threads/$threadId/browser/ws');

  @override
  Future<FileDiff?> gitDiff(
    int projectId,
    String path, {
    bool staged = false,
    String? origPath,
    String? threadId,
  }) async {
    return const FileDiff(
      path: 'flutter/lib/views/thread_page.dart',
      oldText:
          'class ThreadPage extends StatelessWidget {\n'
          '  const ThreadPage({super.key});\n'
          '}\n',
      newText:
          'class ThreadPage extends StatelessWidget {\n'
          '  const ThreadPage({super.key, this.threadId});\n'
          '  final String? threadId;\n'
          '}\n',
    );
  }

  @override
  Future<Message> getMessageChunk(
    String threadId,
    int messageId, {
    int offset = 0,
    int limit = 100000,
  }) async {
    if (blockMessageChunks) await Completer<void>().future;
    if (failMessageChunks) {
      throw Exception('message history backend unavailable');
    }
    return Message(
      id: messageId,
      role: 'assistant',
      content: '',
      totalChars: offset,
    );
  }

  @override
  Future<String?> get terminalToken async => 'golden-token';
}
