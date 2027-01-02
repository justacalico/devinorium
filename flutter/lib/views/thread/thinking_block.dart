part of '../thread_page.dart';

class _ThinkingBlock extends StatefulWidget {
  final String text;
  final bool working;
  const _ThinkingBlock({super.key, required this.text, required this.working});

  @override
  State<_ThinkingBlock> createState() => _ThinkingBlockState();
}

class _ThinkingBlockState extends State<_ThinkingBlock> {
  final _stripper = PlanMarkupStreamStripper();
  late String _text;
  String? _heading;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _text = _stripper.update(widget.text);
    _heading = reasoningHeading(_text);
  }

  @override
  void didUpdateWidget(covariant _ThinkingBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text != oldWidget.text) {
      _text = _stripper.update(widget.text);
      if (!_expanded) {
        _heading = reasoningHeading(_text);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);
    final text = _text;
    final heading = _heading;
    final hasDetails = text.trim().isNotEmpty;
    final word = widget.working ? l.thinking : l.thought;
    final wordStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurface,
      fontWeight: FontWeight.w500,
    );
    final headingStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: hasDetails
              ? () => setState(() {
                  _expanded = !_expanded;
                  if (!_expanded) _heading = reasoningHeading(_text);
                })
              : null,
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                TextShimmer(
                  text: word,
                  style: wordStyle,
                  active: widget.working,
                ),
                if (!_expanded && heading != null && heading.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 280),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      layoutBuilder: (current, previous) {
                        return Stack(
                          alignment: Alignment.centerLeft,
                          children: [...previous, ?current],
                        );
                      },
                      transitionBuilder: (child, animation) {
                        final offset = Tween<Offset>(
                          begin: const Offset(0, 0.55),
                          end: Offset.zero,
                        ).animate(animation);
                        return FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: offset,
                            child: child,
                          ),
                        );
                      },
                      child: Text(
                        heading,
                        key: ValueKey(heading),
                        style: headingStyle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ] else
                  const Spacer(),
                if (hasDetails)
                  Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    size: 16,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
              ],
            ),
          ),
        ),
        AnimatedCrossFade(
          firstChild: const SizedBox.shrink(),
          secondChild: text.isEmpty
              ? const SizedBox.shrink(key: ValueKey('empty'))
              : Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 4, bottom: 4),
                  padding: const EdgeInsets.only(left: 12, top: 4, bottom: 4),
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(
                        color: theme.colorScheme.outlineVariant,
                        width: 2,
                      ),
                    ),
                  ),
                  child: Text(
                    text,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      height: 1.5,
                      fontSize: 13,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
          crossFadeState: _expanded
              ? CrossFadeState.showSecond
              : CrossFadeState.showFirst,
          duration: const Duration(milliseconds: 200),
          sizeCurve: Curves.easeInOut,
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}
