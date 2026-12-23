part of '../thread_page.dart';

class _VoiceLevelMeter extends StatelessWidget {
  final double level;

  const _VoiceLevelMeter({required this.level});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    const factors = [0.45, 0.8, 1.0, 0.75, 0.5];
    return Row(
      key: const Key('voice_level_meter'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        for (final factor in factors)
          AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 3,
            height: 4 + 12 * level * factor,
            margin: const EdgeInsets.symmetric(horizontal: 1),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
      ],
    );
  }
}

class _ComposerVoiceFeedback extends StatelessWidget {
  final VoiceInputController voice;
  final String Function(VoiceInputState state) errorText;
  final void Function(String action) onAction;

  const _ComposerVoiceFeedback({
    required this.voice,
    required this.errorText,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: voice,
      builder: (context, _) {
        final current = voice.state;
        final l = l10n(context);
        final theme = Theme.of(context);
        if (current.phase == VoiceInputPhase.error) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Container(
              key: const Key('voice_error_pill'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: theme.colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 16,
                    color: theme.colorScheme.onErrorContainer,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      errorText(current),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                  if (current.errorAction != null) ...[
                    const SizedBox(width: 8),
                    TextButton(
                      key: const Key('voice_error_action'),
                      style: TextButton.styleFrom(
                        minimumSize: Size.zero,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () => onAction(current.errorAction!),
                      child: Text(
                        current.errorAction == 'settings'
                            ? l.settings
                            : l.retry,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        }
        if (!current.busy) return const SizedBox.shrink();
        final label = switch (current.phase) {
          VoiceInputPhase.preparing => l.preparingVoiceInput,
          VoiceInputPhase.recording =>
            current.partialText.isEmpty ? l.dictating : current.partialText,
          VoiceInputPhase.transcribing => l.transcribing,
          VoiceInputPhase.postProcessing => l.cleaningUpTranscript,
          _ => '',
        };
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Container(
            key: const Key('voice_live_transcript'),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (current.phase == VoiceInputPhase.recording)
                  _VoiceLevelMeter(level: current.level)
                else
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ComposerMicButton extends StatelessWidget {
  final VoiceInputController voice;
  final bool enabled;
  final VoidCallback onPressed;

  const _ComposerMicButton({
    required this.voice,
    required this.enabled,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: voice,
      builder: (context, _) {
        final current = voice.state;
        final recording = current.phase == VoiceInputPhase.recording;
        final cancelling =
            current.phase == VoiceInputPhase.preparing ||
            current.phase == VoiceInputPhase.transcribing ||
            current.phase == VoiceInputPhase.postProcessing;
        return IconButton(
          key: const Key('composer_mic_button'),
          tooltip: recording
              ? l.stopDictation
              : cancelling
              ? l.cancelDictation
              : l.startDictation,
          color: recording ? theme.colorScheme.error : null,
          icon: Icon(
            recording || cancelling ? Icons.stop : Icons.mic_none,
            size: 20,
          ),
          onPressed: enabled || current.busy ? onPressed : null,
        );
      },
    );
  }
}
