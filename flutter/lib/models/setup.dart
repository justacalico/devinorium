class SetupStatus {
  final bool setupRequired;
  final bool setupCompleted;
  final bool needsOwnerAccount;
  final bool legacyEnvDetected;
  final bool legacyDatabaseCopied;
  final String? legacyDatabasePath;
  final bool ownerRecoveryAvailable;
  final bool usernameRequired;

  const SetupStatus({
    this.setupRequired = false,
    this.setupCompleted = true,
    this.needsOwnerAccount = false,
    this.legacyEnvDetected = false,
    this.legacyDatabaseCopied = false,
    this.legacyDatabasePath,
    this.ownerRecoveryAvailable = false,
    this.usernameRequired = true,
  });

  factory SetupStatus.fromJson(Map<String, dynamic> j) {
    return SetupStatus(
      setupRequired: j['setup_required'] as bool? ?? false,
      setupCompleted: j['setup_completed'] as bool? ?? true,
      needsOwnerAccount: j['needs_owner_account'] as bool? ?? false,
      legacyEnvDetected: j['legacy_env_detected'] as bool? ?? false,
      legacyDatabaseCopied: j['legacy_database_copied'] as bool? ?? false,
      legacyDatabasePath: j['legacy_database_path'] as String?,
      ownerRecoveryAvailable: j['owner_recovery_available'] as bool? ?? false,
      usernameRequired: j['username_required'] as bool? ?? true,
    );
  }
}

class ServerConfig {
  final String host;
  final int port;
  final String defaultModel;
  final int maxBodyBytes;
  final String dataDir;
  final String? browserBinaryPath;
  final bool secureCookie;
  final bool trustProxy;
  final String allowedOrigin;
  final String? pushContact;
  final bool setupCompleted;

  const ServerConfig({
    this.host = '127.0.0.1',
    this.port = 7878,
    this.defaultModel = 'glm-5-2',
    this.maxBodyBytes = 16777216,
    this.dataDir = '',
    this.browserBinaryPath,
    this.secureCookie = false,
    this.trustProxy = false,
    this.allowedOrigin = '',
    this.pushContact,
    this.setupCompleted = true,
  });

  factory ServerConfig.fromJson(Map<String, dynamic> j) {
    return ServerConfig(
      host: j['host'] as String? ?? '127.0.0.1',
      port: (j['port'] as num?)?.toInt() ?? 7878,
      defaultModel: j['default_model'] as String? ?? 'glm-5-2',
      maxBodyBytes: (j['max_body_bytes'] as num?)?.toInt() ?? 16777216,
      dataDir: j['data_dir'] as String? ?? '',
      browserBinaryPath: j['browser_binary_path'] as String?,
      secureCookie: j['secure_cookie'] as bool? ?? false,
      trustProxy: j['trust_proxy'] as bool? ?? false,
      allowedOrigin: j['allowed_origin'] as String? ?? '',
      pushContact: j['push_contact'] as String?,
      setupCompleted: j['setup_completed'] as bool? ?? true,
    );
  }
}
