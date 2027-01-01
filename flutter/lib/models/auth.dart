class User {
  final int id;
  final String username;
  final String role;
  final bool totpEnabled;
  final bool isOwner;
  final bool disabled;
  final String createdAt;
  final String providerId;
  final String providerCommand;
  final String defaultThreadEnvMode;
  final bool supportsDefaultThreadEnvMode;
  final bool isolatedWorkspacesEnabled;
  final bool supportsIsolatedWorkspaces;
  final String defaultThreadIsolation;

  /// CLI command configured per provider id.
  final Map<String, String> providerCommands;
  final List<String> favoriteModels;
  final bool supportsFavoriteModels;

  User({
    required this.id,
    required this.username,
    required this.role,
    required this.totpEnabled,
    this.isOwner = false,
    this.disabled = false,
    this.createdAt = '',
    required this.providerId,
    required this.providerCommand,
    this.defaultThreadEnvMode = 'worktree',
    this.supportsDefaultThreadEnvMode = true,
    this.isolatedWorkspacesEnabled = false,
    this.supportsIsolatedWorkspaces = false,
    this.defaultThreadIsolation = 'isolated',
    this.providerCommands = const {},
    this.favoriteModels = const [],
    this.supportsFavoriteModels = true,
  });

  factory User.fromJson(Map<String, dynamic> j) => User(
    id: (j['id'] as num).toInt(),
    username: j['username'] as String,
    role: j['role'] as String,
    totpEnabled: (j['totp_enabled'] as bool?) ?? false,
    isOwner: (j['is_owner'] as bool?) ?? false,
    disabled: (j['disabled'] as bool?) ?? false,
    createdAt: j['created_at'] as String? ?? '',
    providerId: j['provider_id'] as String? ?? 'devin-cli',
    providerCommand: j['provider_command'] as String? ?? '',
    defaultThreadEnvMode: j['default_thread_env_mode'] as String? ?? 'worktree',
    supportsDefaultThreadEnvMode: j.containsKey('default_thread_env_mode'),
    isolatedWorkspacesEnabled:
        (j['isolated_workspaces_enabled'] as bool?) ?? false,
    supportsIsolatedWorkspaces: j.containsKey('isolated_workspaces_enabled'),
    defaultThreadIsolation:
        j['default_thread_isolation'] as String? ?? 'isolated',
    providerCommands:
        (j['provider_commands'] as Map<String, dynamic>?)?.map(
          (k, v) => MapEntry(k, v as String),
        ) ??
        const {},
    favoriteModels:
        (j['favorite_models'] as List<dynamic>?)
            ?.map((model) => model as String)
            .toList() ??
        const [],
    supportsFavoriteModels: j.containsKey('favorite_models'),
  );

  User copyWith({
    String? providerId,
    String? providerCommand,
    String? defaultThreadEnvMode,
    bool? supportsDefaultThreadEnvMode,
    bool? isolatedWorkspacesEnabled,
    bool? supportsIsolatedWorkspaces,
    String? defaultThreadIsolation,
    Map<String, String>? providerCommands,
    List<String>? favoriteModels,
    bool? supportsFavoriteModels,
    bool? isOwner,
    bool? disabled,
    String? createdAt,
  }) => User(
    id: id,
    username: username,
    role: role,
    totpEnabled: totpEnabled,
    isOwner: isOwner ?? this.isOwner,
    disabled: disabled ?? this.disabled,
    createdAt: createdAt ?? this.createdAt,
    providerId: providerId ?? this.providerId,
    providerCommand: providerCommand ?? this.providerCommand,
    defaultThreadEnvMode: defaultThreadEnvMode ?? this.defaultThreadEnvMode,
    supportsDefaultThreadEnvMode:
        supportsDefaultThreadEnvMode ?? this.supportsDefaultThreadEnvMode,
    isolatedWorkspacesEnabled:
        isolatedWorkspacesEnabled ?? this.isolatedWorkspacesEnabled,
    supportsIsolatedWorkspaces:
        supportsIsolatedWorkspaces ?? this.supportsIsolatedWorkspaces,
    defaultThreadIsolation: defaultThreadIsolation ?? this.defaultThreadIsolation,
    providerCommands: providerCommands ?? this.providerCommands,
    favoriteModels: favoriteModels ?? this.favoriteModels,
    supportsFavoriteModels:
        supportsFavoriteModels ?? this.supportsFavoriteModels,
  );
}

class LoginResponse {
  final bool ok;
  final bool totpRequired;
  final String username;
  final String token;

  LoginResponse({
    required this.ok,
    required this.totpRequired,
    required this.username,
    this.token = '',
  });

  factory LoginResponse.fromJson(Map<String, dynamic> j) => LoginResponse(
    ok: (j['ok'] as bool?) ?? false,
    totpRequired: (j['totp_required'] as bool?) ?? false,
    username: j['username'] as String? ?? '',
    token: j['token'] as String? ?? '',
  );
}
