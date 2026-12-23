import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api_service.dart';
import '../l10n/l10n.dart';
import '../models/models.dart';

class SpeechModelDownloadDialog extends StatefulWidget {
  final ApiService api;

  const SpeechModelDownloadDialog({super.key, required this.api});

  static Future<bool> show(BuildContext context, ApiService api) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (_) => SpeechModelDownloadDialog(api: api),
    );
    return result ?? false;
  }

  @override
  State<SpeechModelDownloadDialog> createState() =>
      _SpeechModelDownloadDialogState();
}

class _SpeechModelDownloadDialogState extends State<SpeechModelDownloadDialog> {
  SpeechModelsResponse? _models;
  String? _error;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final models = await widget.api.speechModels();
      if (!mounted) return;
      setState(() {
        _models = models;
        _error = null;
      });
      if (models.models.any((model) => model.selected && model.installed)) {
        Navigator.of(context).pop(true);
        return;
      }
      _syncPolling(models);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    }
  }

  void _syncPolling(SpeechModelsResponse models) {
    final active = models.models.any((model) => model.downloading);
    _poll?.cancel();
    _poll = null;
    if (active) {
      _poll = Timer.periodic(const Duration(seconds: 1), (_) {
        unawaited(_load());
      });
    }
  }

  Future<void> _download(SpeechModel model) async {
    try {
      final models = await widget.api.downloadSpeechModel(model.id);
      if (!mounted) return;
      setState(() => _models = models);
      _syncPolling(models);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    }
  }

  String _sizeGb(int bytes) => (bytes / 1024 / 1024 / 1024).toStringAsFixed(2);

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final theme = Theme.of(context);
    final models = _models;
    return AlertDialog(
      key: const Key('speech_model_download_dialog'),
      title: Text(l.downloadSpeechModelTitle),
      content: SizedBox(
        width: 520,
        child: models == null
            ? const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.downloadSpeechModelBody),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    for (final model in models.models) ...[
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  model.name,
                                  style: theme.textTheme.titleSmall,
                                ),
                                Text(
                                  '${model.description} · ${l.modelSizeGigabytes(_sizeGb(model.size))}',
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
                                if (model.downloading)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: LinearProgressIndicator(
                                      value: model.state == 'verifying'
                                          ? 1
                                          : model.downloadProgress,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          FilledButton.tonal(
                            key: Key('first_run_download_${model.id}'),
                            onPressed: model.installed || model.downloading
                                ? null
                                : () => unawaited(_download(model)),
                            child: Text(
                              model.downloading ? l.downloading : l.download,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ],
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l.close),
        ),
      ],
    );
  }
}
