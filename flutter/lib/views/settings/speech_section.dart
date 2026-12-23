part of '../settings_page.dart';

class _SpeechSection extends StatefulWidget {
  final AppState state;

  const _SpeechSection({required this.state});

  @override
  State<_SpeechSection> createState() => _SpeechSectionState();
}

class _SpeechSectionState extends State<_SpeechSection> {
  SpeechModelsResponse? _models;
  SpeechSettings? _settings;
  String? _error;
  bool _saving = false;
  Timer? _poll;
  final _vocabularyController = TextEditingController();

  AppState get state => widget.state;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _vocabularyController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([
        state.api.speechModels(),
        state.api.speechSettings(),
      ]);
      if (!mounted) return;
      final models = results[0] as SpeechModelsResponse;
      final settings = results[1] as SpeechSettings;
      setState(() {
        _models = models;
        _settings = settings;
        _error = null;
        if (_vocabularyController.text !=
            settings.customVocabulary.join(', ')) {
          _vocabularyController.value = TextEditingValue(
            text: settings.customVocabulary.join(', '),
            selection: TextSelection.collapsed(
              offset: settings.customVocabulary.join(', ').length,
            ),
          );
        }
      });
      _syncPolling(models);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    }
  }

  void _syncPolling(SpeechModelsResponse models) {
    final active = models.models.any((model) => model.downloading);
    if (active && _poll == null) {
      _poll = Timer.periodic(const Duration(seconds: 1), (_) {
        unawaited(_refreshModels());
      });
    } else if (!active) {
      _poll?.cancel();
      _poll = null;
    }
  }

  Future<void> _refreshModels() async {
    try {
      final models = await state.api.speechModels();
      if (!mounted) return;
      setState(() => _models = models);
      _syncPolling(models);
    } catch (_) {}
  }

  Future<void> _modelAction(
    Future<SpeechModelsResponse> Function() action,
  ) async {
    try {
      final models = await action();
      if (!mounted) return;
      setState(() {
        _models = models;
        _error = null;
      });
      _syncPolling(models);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    }
  }

  Future<void> _saveSettings(SpeechSettings settings) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final saved = await state.api.saveSpeechSettings(settings);
      if (!mounted) return;
      setState(() {
        _settings = saved;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  List<String> _vocabulary() => _vocabularyController.text
      .split(RegExp('[,\\n]'))
      .map((word) => word.trim())
      .where((word) => word.isNotEmpty)
      .toList();

  String _sizeGb(int bytes) => (bytes / 1024 / 1024 / 1024).toStringAsFixed(2);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);
    final models = _models;
    final settings = _settings;

    return _SectionCard(
      title: l.speechDictation,
      children: [
        Text(
          l.speechModelSettingsDescription,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(
            _error!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
        const SizedBox(height: 20),
        if (models == null || settings == null)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ),
          )
        else ...[
          Text(l.speechModel, style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          for (final model in models.models) ...[
            _SpeechModelTile(
              model: model,
              sizeLabel: l.modelSizeGigabytes(_sizeGb(model.size)),
              onDownload: () =>
                  _modelAction(() => state.api.downloadSpeechModel(model.id)),
              onCancelDownload: () => _modelAction(
                () => state.api.cancelSpeechModelDownload(model.id),
              ),
              onSelect: () =>
                  _modelAction(() => state.api.selectSpeechModel(model.id)),
              onDelete: () =>
                  _modelAction(() => state.api.deleteSpeechModel(model.id)),
            ),
            const SizedBox(height: 8),
          ],
          Text(
            l.speechModelDownloadedAutomaticallySelected,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Text(
                l.speechLanguage,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: DropdownButton<String>(
                  key: const Key('speech_language_dropdown'),
                  value: settings.language,
                  isExpanded: true,
                  underline: const SizedBox.shrink(),
                  items: [
                    DropdownMenuItem(
                      value: 'auto',
                      child: Text(l.speechLanguageAuto),
                    ),
                    for (final language in const [
                      'en',
                      'zh',
                      'fr',
                      'de',
                      'it',
                      'es',
                      'pt',
                      'el',
                      'nl',
                      'pl',
                      'ja',
                      'ko',
                      'vi',
                      'ar',
                    ])
                      DropdownMenuItem(value: language, child: Text(language)),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      unawaited(
                        _saveSettings(settings.copyWith(language: value)),
                      );
                    }
                  },
                ),
              ),
            ],
          ),
          SwitchListTile(
            key: const Key('speech_remove_fillers_switch'),
            title: Text(l.removeFillerWords),
            subtitle: Text(l.removeFillerWordsHint),
            value: settings.removeFillers,
            onChanged: (value) => unawaited(
              _saveSettings(settings.copyWith(removeFillers: value)),
            ),
          ),
          SwitchListTile(
            key: const Key('speech_llm_cleanup_switch'),
            title: Text(l.cleanupTranscriptsWithAi),
            subtitle: Text(l.cleanupTranscriptsWithAiHint),
            value: settings.llmCleanup,
            onChanged: (value) =>
                unawaited(_saveSettings(settings.copyWith(llmCleanup: value))),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('speech_vocabulary_field'),
            controller: _vocabularyController,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(
              labelText: l.customVocabulary,
              helperText: l.customVocabularyHint,
              border: const OutlineInputBorder(),
            ),
            onEditingComplete: () => unawaited(
              _saveSettings(settings.copyWith(customVocabulary: _vocabulary())),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.tonal(
              key: const Key('speech_vocabulary_save'),
              onPressed: _saving
                  ? null
                  : () => unawaited(
                      _saveSettings(
                        settings.copyWith(customVocabulary: _vocabulary()),
                      ),
                    ),
              child: Text(l.save),
            ),
          ),
        ],
      ],
    );
  }
}

class _SpeechModelTile extends StatelessWidget {
  final SpeechModel model;
  final String sizeLabel;
  final VoidCallback onDownload;
  final VoidCallback onCancelDownload;
  final VoidCallback onSelect;
  final VoidCallback onDelete;

  const _SpeechModelTile({
    required this.model,
    required this.sizeLabel,
    required this.onDownload,
    required this.onCancelDownload,
    required this.onSelect,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);
    final status = switch (model.state) {
      'downloading' => '${l.downloading} · $sizeLabel',
      'verifying' => '${l.verifyingDownload} · $sizeLabel',
      'installed' => '${l.installed} · $sizeLabel',
      _ => sizeLabel,
    };
    return Container(
      key: Key('speech_model_${model.id}'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  model.name,
                  style: theme.textTheme.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (model.selected)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Chip(
                    label: Text(l.selected),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${model.description} · $status',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            '${l.speechLanguages}: ${model.languages.join(', ')} · ${model.supportsStreaming ? l.speechStreaming : l.speechBatch}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (model.downloading) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(
              key: Key('speech_download_progress_${model.id}'),
              value: model.state == 'verifying' ? 1 : model.downloadProgress,
            ),
          ],
          if (model.error != null) ...[
            const SizedBox(height: 4),
            Text(
              model.error!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              if (!model.installed && !model.downloading)
                FilledButton.tonal(
                  key: Key('speech_download_${model.id}'),
                  onPressed: onDownload,
                  child: Text(l.download),
                ),
              if (model.downloading)
                FilledButton.tonal(
                  key: Key('speech_cancel_download_${model.id}'),
                  onPressed: onCancelDownload,
                  child: Text(l.cancel),
                ),
              if (model.installed && !model.selected)
                FilledButton.tonal(
                  key: Key('speech_select_${model.id}'),
                  onPressed: onSelect,
                  child: Text(l.select),
                ),
              if (model.installed)
                TextButton(
                  key: Key('speech_delete_${model.id}'),
                  onPressed: onDelete,
                  child: Text(l.delete),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
