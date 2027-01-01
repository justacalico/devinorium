class ProviderInfo {
  final String id;
  final String name;
  final String driver;
  final String driverName;
  final String displayName;
  final String? commandPath;
  final List<String> commandArgs;
  final List<ProviderEnvironmentEntry> environment;
  final bool enabled;
  final List<ModelInfo> customModels;
  final ProviderCapabilities capabilities;
  final String icon;
  final String accentColor;
  final int sortOrder;
  final bool builtin;

  /// True when the backend found the provider's CLI on the host. Absent means
  /// available, matching t3code's rule that a missing `availability` field is
  /// interpreted as available.
  final bool installed;

  /// `"ready"` when usable, `"error"` when the binary is missing or broken.
  final String status;

  /// Version reported by the installed binary, when detected.
  final String? version;

  /// Why the provider is unavailable, when the backend reported one.
  final String? message;

  ProviderInfo({
    required this.id,
    required this.name,
    String? driver,
    String? driverName,
    String? displayName,
    this.commandPath,
    this.commandArgs = const [],
    this.environment = const [],
    this.enabled = true,
    this.customModels = const [],
    this.capabilities = const ProviderCapabilities(),
    this.icon = '',
    this.accentColor = '',
    this.sortOrder = 0,
    this.builtin = false,
    this.installed = true,
    this.status = 'ready',
    this.version,
    this.message,
  }) : driver = driver ?? legacyProviderDriver(id),
       driverName = driverName ?? '',
       displayName = displayName ?? name;

  /// Whether the provider may be selected in pickers — the same check t3code's
  /// `isProviderInstancePickerReady` makes for the default instance.
  bool get isAvailable => enabled && installed && status == 'ready';

  factory ProviderInfo.fromJson(Map<String, dynamic> j) => ProviderInfo(
    id: j['id'] as String,
    name: j['name'] as String? ?? j['id'] as String,
    driver: j['driver'] as String?,
    driverName: j['driver_name'] as String?,
    displayName: j['display_name'] as String?,
    commandPath: j['command_path'] as String?,
    commandArgs:
        (j['command_args'] as List?)?.whereType<String>().toList() ?? const [],
    environment:
        (j['environment'] as List?)
            ?.whereType<Map>()
            .map(
              (entry) => ProviderEnvironmentEntry.fromJson(
                Map<String, dynamic>.from(entry),
              ),
            )
            .toList() ??
        const [],
    enabled: j['enabled'] as bool? ?? true,
    customModels:
        (j['custom_models'] as List?)
            ?.whereType<Map>()
            .map(
              (model) => ModelInfo.fromJson(Map<String, dynamic>.from(model)),
            )
            .toList() ??
        const [],
    capabilities: j['capabilities'] is Map
        ? ProviderCapabilities.fromJson(
            Map<String, dynamic>.from(j['capabilities'] as Map),
          )
        : const ProviderCapabilities(),
    icon: j['icon'] as String? ?? '',
    accentColor: j['accent_color'] as String? ?? '',
    sortOrder: (j['sort_order'] as num?)?.toInt() ?? 0,
    builtin: j['builtin'] as bool? ?? false,
    installed: j['installed'] as bool? ?? true,
    status: j['status'] as String? ?? 'ready',
    version: j['version'] as String?,
    message: j['message'] as String?,
  );
}

String legacyProviderDriver(String providerId) => switch (providerId) {
  'devin' => 'devin',
  'devin-cli' => 'devin',
  'opencode' || 'codex' || 'grok' || 'gemini' || 'agy' => providerId,
  _ => 'acp',
};

class ProviderCapabilities {
  final bool nativeSlashCommands;
  final bool sessionResume;
  final bool pluginMcpInjection;
  final bool structuredAsk;
  final bool usageMetadata;
  final bool rateLimitAutoRetry;
  final bool reasoningEffort;
  final bool dynamicModelDiscovery;
  final bool exactInstanceContinuity;

  const ProviderCapabilities({
    this.nativeSlashCommands = false,
    this.sessionResume = false,
    this.pluginMcpInjection = false,
    this.structuredAsk = false,
    this.usageMetadata = false,
    this.rateLimitAutoRetry = false,
    this.reasoningEffort = false,
    this.dynamicModelDiscovery = false,
    this.exactInstanceContinuity = false,
  });

  factory ProviderCapabilities.fromJson(Map<String, dynamic> j) =>
      ProviderCapabilities(
        nativeSlashCommands: j['native_slash_commands'] as bool? ?? false,
        sessionResume: j['session_resume'] as bool? ?? false,
        pluginMcpInjection: j['plugin_mcp_injection'] as bool? ?? false,
        structuredAsk: j['structured_ask'] as bool? ?? false,
        usageMetadata: j['usage_metadata'] as bool? ?? false,
        rateLimitAutoRetry: j['rate_limit_auto_retry'] as bool? ?? false,
        reasoningEffort: j['reasoning_effort'] as bool? ?? false,
        dynamicModelDiscovery: j['dynamic_model_discovery'] as bool? ?? false,
        exactInstanceContinuity:
            j['exact_instance_continuity'] as bool? ?? false,
      );
}

class ProviderEnvironmentEntry {
  final String name;
  final String value;
  final bool sensitive;
  final bool redacted;

  const ProviderEnvironmentEntry({
    required this.name,
    this.value = '',
    this.sensitive = false,
    this.redacted = false,
  });

  factory ProviderEnvironmentEntry.fromJson(Map<String, dynamic> j) =>
      ProviderEnvironmentEntry(
        name: j['name'] as String? ?? j['key'] as String? ?? '',
        value: j['value'] as String? ?? '',
        sensitive: j['sensitive'] as bool? ?? false,
        redacted: j['redacted'] as bool? ?? false,
      );
}

class ProviderDriverField {
  final String key;
  final String label;
  final String description;
  final String fieldType;
  final String placeholder;
  final bool secret;
  final bool required;
  final int order;

  const ProviderDriverField({
    required this.key,
    required this.label,
    this.description = '',
    this.fieldType = 'text',
    this.placeholder = '',
    this.secret = false,
    this.required = false,
    this.order = 0,
  });

  factory ProviderDriverField.fromJson(Map<String, dynamic> j) =>
      ProviderDriverField(
        key: j['key'] as String? ?? '',
        label: j['label'] as String? ?? '',
        description: j['description'] as String? ?? '',
        fieldType: j['field_type'] as String? ?? 'text',
        placeholder: j['placeholder'] as String? ?? '',
        secret: j['secret'] as bool? ?? false,
        required: j['required'] as bool? ?? false,
        order: (j['order'] as num?)?.toInt() ?? 0,
      );
}

class ProviderDriverInfo {
  final String id;
  final String name;
  final String description;
  final ProviderCapabilities capabilities;
  final List<ProviderDriverField> configSchema;
  final bool customAcp;

  const ProviderDriverInfo({
    required this.id,
    required this.name,
    this.description = '',
    this.capabilities = const ProviderCapabilities(),
    this.configSchema = const [],
    this.customAcp = false,
  });

  factory ProviderDriverInfo.fromJson(Map<String, dynamic> j) =>
      ProviderDriverInfo(
        id: j['id'] as String? ?? '',
        name: j['name'] as String? ?? '',
        description: j['description'] as String? ?? '',
        capabilities: j['capabilities'] is Map
            ? ProviderCapabilities.fromJson(
                Map<String, dynamic>.from(j['capabilities'] as Map),
              )
            : const ProviderCapabilities(),
        configSchema:
            (j['config_schema'] as List?)
                ?.whereType<Map>()
                .map(
                  (field) => ProviderDriverField.fromJson(
                    Map<String, dynamic>.from(field),
                  ),
                )
                .toList() ??
            const [],
        customAcp: j['custom_acp'] as bool? ?? false,
      );
}

class ProviderInstanceProbe {
  final bool healthy;
  final String? healthError;
  final String? installedVersion;
  final String? latestVersion;
  final List<ModelInfo> models;

  const ProviderInstanceProbe({
    this.healthy = false,
    this.healthError,
    this.installedVersion,
    this.latestVersion,
    this.models = const [],
  });

  factory ProviderInstanceProbe.fromJson(Map<String, dynamic> j) =>
      ProviderInstanceProbe(
        healthy: j['healthy'] as bool? ?? false,
        healthError: j['health_error'] as String?,
        installedVersion: j['installed_version'] as String?,
        latestVersion: j['latest_version'] as String?,
        models:
            (j['models'] as List?)
                ?.whereType<Map>()
                .map(
                  (model) =>
                      ModelInfo.fromJson(Map<String, dynamic>.from(model)),
                )
                .toList() ??
            const [],
      );
}

/// Installed and latest versions for a single provider.
/// Either version is null when it could not be determined.
class ProviderVersion {
  final String providerId;
  final String providerName;
  final String? installedVersion;
  final String? latestVersion;
  final bool updateAvailable;

  const ProviderVersion({
    this.providerId = '',
    this.providerName = '',
    this.installedVersion,
    this.latestVersion,
    this.updateAvailable = false,
  });

  factory ProviderVersion.fromJson(Map<String, dynamic> j) => ProviderVersion(
    providerId: j['provider_id'] as String? ?? '',
    providerName: j['provider_name'] as String? ?? '',
    installedVersion: j['installed_version'] as String?,
    latestVersion: j['latest_version'] as String?,
    updateAvailable: j['update_available'] as bool? ?? false,
  );
}

class ModelInfo {
  final String id;
  final String label;
  final String costTier;
  final String family;
  final String costSummary;
  final int maxContextTokens;
  final int maxOutputTokens;
  final bool isNew;
  final bool isBeta;
  final String defaultReasoningEffort;
  final List<String> supportedReasoningEfforts;

  ModelInfo({
    required this.id,
    required this.label,
    required this.costTier,
    required this.family,
    this.costSummary = '',
    this.maxContextTokens = 0,
    this.maxOutputTokens = 0,
    this.isNew = false,
    this.isBeta = false,
    this.defaultReasoningEffort = '',
    this.supportedReasoningEfforts = const [],
  });

  bool get isFree =>
      costTier.toLowerCase().contains('free') ||
      costSummary.toLowerCase().contains('free');

  bool get isPromo =>
      costTier.toLowerCase().contains('promo') ||
      costSummary.toLowerCase().contains('promo');

  factory ModelInfo.fromJson(Map<String, dynamic> j) => ModelInfo(
    id: j['id'] as String,
    label: j['label'] as String? ?? j['id'] as String,
    costTier: j['cost_tier'] as String? ?? '',
    family: j['family'] as String? ?? '',
    costSummary: j['cost_summary'] as String? ?? '',
    maxContextTokens: (j['max_context_tokens'] as num?)?.toInt() ?? 0,
    maxOutputTokens: (j['max_output_tokens'] as num?)?.toInt() ?? 0,
    isNew: j['is_new'] as bool? ?? false,
    isBeta: j['is_beta'] as bool? ?? false,
    defaultReasoningEffort: j['default_reasoning_effort'] as String? ?? '',
    supportedReasoningEfforts:
        (j['supported_reasoning_efforts'] as List<dynamic>?)
            ?.whereType<String>()
            .toList() ??
        const [],
  );
}
