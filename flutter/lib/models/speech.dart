class SpeechModel {
  final String id;
  final String revision;
  final String name;
  final String description;
  final String filename;
  final int size;
  final String sha256;
  final String license;
  final List<String> languages;
  final bool recommended;
  final bool supportsStreaming;
  final bool supportsLanguageDetection;
  final bool supportsTranslation;
  final String state;
  final bool selected;
  final int downloadedBytes;
  final int totalBytes;
  final String? error;

  const SpeechModel({
    required this.id,
    required this.revision,
    required this.name,
    required this.description,
    required this.filename,
    required this.size,
    required this.sha256,
    required this.license,
    required this.languages,
    required this.recommended,
    required this.supportsStreaming,
    required this.supportsLanguageDetection,
    required this.supportsTranslation,
    required this.state,
    required this.selected,
    required this.downloadedBytes,
    required this.totalBytes,
    this.error,
  });

  factory SpeechModel.fromJson(Map<String, dynamic> json) => SpeechModel(
    id: json['id'] as String? ?? '',
    revision: json['revision'] as String? ?? '',
    name: json['name'] as String? ?? '',
    description: json['description'] as String? ?? '',
    filename: json['filename'] as String? ?? '',
    size: (json['size'] as num?)?.toInt() ?? 0,
    sha256: json['sha256'] as String? ?? '',
    license: json['license'] as String? ?? '',
    languages:
        (json['languages'] as List<dynamic>?)?.whereType<String>().toList() ??
        const [],
    recommended: json['recommended'] as bool? ?? false,
    supportsStreaming: json['supports_streaming'] as bool? ?? false,
    supportsLanguageDetection:
        json['supports_language_detection'] as bool? ?? false,
    supportsTranslation: json['supports_translation'] as bool? ?? false,
    state: json['state'] as String? ?? 'downloadable',
    selected: json['selected'] as bool? ?? false,
    downloadedBytes: (json['downloaded_bytes'] as num?)?.toInt() ?? 0,
    totalBytes: (json['total_bytes'] as num?)?.toInt() ?? 0,
    error: json['error'] as String?,
  );

  bool get installed => state == 'installed';
  bool get downloading => state == 'downloading' || state == 'verifying';

  double get downloadProgress {
    if (totalBytes <= 0) return 0;
    return (downloadedBytes / totalBytes).clamp(0.0, 1.0);
  }
}

class SpeechModelsResponse {
  final List<SpeechModel> models;
  final String? selectedModelId;

  const SpeechModelsResponse({required this.models, this.selectedModelId});

  factory SpeechModelsResponse.fromJson(Map<String, dynamic> json) =>
      SpeechModelsResponse(
        models: (json['models'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(SpeechModel.fromJson)
            .toList(),
        selectedModelId: json['selected_model_id'] as String?,
      );
}

class SpeechStatus {
  final String? selectedModelId;
  final bool installed;
  final bool ready;
  final bool modelLoaded;
  final String? acceleration;
  final bool busy;

  const SpeechStatus({
    required this.selectedModelId,
    required this.installed,
    required this.ready,
    required this.modelLoaded,
    required this.acceleration,
    required this.busy,
  });

  factory SpeechStatus.fromJson(Map<String, dynamic> json) => SpeechStatus(
    selectedModelId: json['selected_model_id'] as String?,
    installed: json['installed'] as bool? ?? false,
    ready: json['ready'] as bool? ?? false,
    modelLoaded: json['model_loaded'] as bool? ?? false,
    acceleration: json['acceleration'] as String?,
    busy: json['busy'] as bool? ?? false,
  );
}

class SpeechSettings {
  final String language;
  final bool removeFillers;
  final List<String> customVocabulary;
  final bool llmCleanup;

  const SpeechSettings({
    this.language = 'auto',
    this.removeFillers = true,
    this.customVocabulary = const [],
    this.llmCleanup = false,
  });

  factory SpeechSettings.fromJson(Map<String, dynamic> json) => SpeechSettings(
    language: json['language'] as String? ?? 'auto',
    removeFillers: json['remove_fillers'] as bool? ?? true,
    customVocabulary: (json['custom_vocabulary'] as List<dynamic>? ?? const [])
        .whereType<String>()
        .toList(),
    llmCleanup: json['llm_cleanup'] as bool? ?? false,
  );

  Map<String, dynamic> toJson() => {
    'language': language,
    'remove_fillers': removeFillers,
    'custom_vocabulary': customVocabulary,
    'llm_cleanup': llmCleanup,
  };

  SpeechSettings copyWith({
    String? language,
    bool? removeFillers,
    List<String>? customVocabulary,
    bool? llmCleanup,
  }) => SpeechSettings(
    language: language ?? this.language,
    removeFillers: removeFillers ?? this.removeFillers,
    customVocabulary: customVocabulary ?? this.customVocabulary,
    llmCleanup: llmCleanup ?? this.llmCleanup,
  );
}
