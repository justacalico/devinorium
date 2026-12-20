import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import 'syntax_highlighter.dart';

/// Renders code with syntax highlighting, wrapping long lines to avoid
/// scroll gesture conflicts with ancestor ListViews.
class CodeBlock extends StatefulWidget {
  final String code;
  final String language;
  final SyntaxHighlighter? highlighter;
  final bool highlight;

  const CodeBlock({
    super.key,
    required this.code,
    this.language = '',
    this.highlighter,
    this.highlight = true,
  });

  @override
  State<CodeBlock> createState() => _CodeBlockState();
}

class _CodeBlockState extends State<CodeBlock> {
  bool _copied = false;
  TextSpan? _span;
  SyntaxHighlighter? _highlighter;
  ThemeData? _lastTheme;

  String get _language => widget.language.isNotEmpty ? widget.language : 'text';

  TextSpan _plainSpan(ThemeData theme) => TextSpan(
    text: widget.code,
    style: TextStyle(
      color: theme.colorScheme.onSurface,
      fontFamily: 'monospace',
    ),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.highlight) {
      _span = _plainSpan(Theme.of(context));
      return;
    }
    _ensureHighlighter();
    _span ??= _highlighter?.highlight(widget.code, _language);
  }

  @override
  void didUpdateWidget(covariant CodeBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.highlight) {
      _span = _plainSpan(Theme.of(context));
      return;
    }
    _ensureHighlighter();
    if (oldWidget.code != widget.code ||
        oldWidget.language != widget.language ||
        oldWidget.highlighter != widget.highlighter ||
        oldWidget.highlight != widget.highlight ||
        _span == null) {
      _span = null;
      _span = _highlighter?.highlight(widget.code, _language);
    }
  }

  void _ensureHighlighter() {
    final provided = widget.highlighter;
    if (provided != null) {
      if (_highlighter != provided) {
        _highlighter = provided;
        _span = null;
      }
      return;
    }
    final theme = Theme.of(context);
    if (theme != _lastTheme) {
      _lastTheme = theme;
      _highlighter = SyntaxHighlighter(theme);
      _span = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);
    final span = !widget.highlight
        ? _plainSpan(theme)
        : _span ??
              (_highlighter ?? SyntaxHighlighter(theme)).highlight(
                widget.code,
                _language,
              );
    final lang = _language;

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header bar with language label and copy button.
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              border: Border(
                bottom: BorderSide(color: theme.dividerColor.withAlpha(80)),
              ),
            ),
            child: Row(
              children: [
                Text(
                  lang,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                InkWell(
                  onTap: _copied
                      ? null
                      : () {
                          Clipboard.setData(ClipboardData(text: widget.code));
                          setState(() => _copied = true);
                          Future.delayed(const Duration(seconds: 1), () {
                            if (mounted) setState(() => _copied = false);
                          });
                        },
                  borderRadius: BorderRadius.circular(4),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _copied ? Icons.check : Icons.copy,
                          size: 14,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _copied ? l.copied : l.copy,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Code content.
          Padding(
            padding: const EdgeInsets.all(12),
            child: SelectionContainer.disabled(
              child: Text.rich(
                span,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
