import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../l10n/l10n.dart';

Widget formErrorBuilder(BuildContext context, String errorText) {
  return Padding(
    padding: const EdgeInsets.only(top: 6),
    child: ErrorPrompt(message: errorText),
  );
}

void installCustomErrorWidget() {
  ErrorWidget.builder = (details) => BuildFailurePrompt(details: details);
}

class BuildFailurePrompt extends StatelessWidget {
  final FlutterErrorDetails details;

  const BuildFailurePrompt({super.key, required this.details});

  @override
  Widget build(BuildContext context) {
    final message = kDebugMode ? _debugLine(details) : _releaseMessage(context);
    return ErrorPrompt(message: message);
  }
}

String _releaseMessage(BuildContext context) {
  final localized = Localizations.of<AppLocalizations>(
    context,
    AppLocalizations,
  );
  return localized?.screenFailed ?? 'This part of the screen failed to load';
}

String _debugLine(FlutterErrorDetails details) {
  final text = details.exceptionAsString().trim();
  if (text.isEmpty) return 'Error';
  final line = text.split('\n').first.trim();
  return line.isEmpty ? 'Error' : line;
}

class ErrorPrompt extends StatelessWidget {
  final String message;
  final VoidCallback? onDismiss;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Widget? trailing;
  final int? maxLines;

  const ErrorPrompt({
    super.key,
    required this.message,
    this.onDismiss,
    this.actionLabel,
    this.onAction,
    this.trailing,
    this.maxLines,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final error = theme.colorScheme.error;
    final foreground = theme.colorScheme.onSurface;
    final action = actionLabel == null || onAction == null
        ? null
        : TextButton(
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: Size.zero,
            ),
            onPressed: onAction,
            child: Text(actionLabel!),
          );

    return Semantics(
      liveRegion: true,
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: error.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
          border: Border(left: BorderSide(color: error, width: 3)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(Icons.error_outline, size: 16, color: error),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  maxLines: maxLines,
                  overflow: maxLines == null
                      ? TextOverflow.visible
                      : TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: foreground,
                    height: 1.35,
                  ),
                ),
              ),
              ?action,
              ?trailing,
              if (onDismiss != null)
                IconButton(
                  tooltip: l10n(context).close,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 28,
                    height: 28,
                  ),
                  onPressed: onDismiss,
                  icon: Icon(
                    Icons.close,
                    size: 16,
                    color: foreground.withValues(alpha: 0.7),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
