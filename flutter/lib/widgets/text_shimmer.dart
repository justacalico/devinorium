import 'package:flutter/material.dart';

/// A light sweep across [text], matching OpenCode desktop's Working/Thinking
/// label. When [active] is false the words sit still in [style].
class TextShimmer extends StatefulWidget {
  final String text;
  final TextStyle? style;
  final bool active;

  const TextShimmer({
    super.key,
    required this.text,
    this.style,
    this.active = true,
  });

  @override
  State<TextShimmer> createState() => _TextShimmerState();
}

class _TextShimmerState extends State<TextShimmer>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant TextShimmer oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTicker();
  }

  bool get _shouldAnimate {
    if (!widget.active) return false;
    if (MediaQuery.disableAnimationsOf(context)) return false;
    if (WidgetsBinding.instance.runtimeType.toString() ==
        'AutomatedTestWidgetsFlutterBinding') {
      return false;
    }
    return true;
  }

  void _syncTicker() {
    if (_shouldAnimate) {
      if (!_controller.isAnimating) _controller.repeat();
    } else if (_controller.isAnimating) {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = widget.style ?? theme.textTheme.bodyMedium;
    if (!_shouldAnimate) {
      return Text(widget.text, style: style, maxLines: 1);
    }
    final weak = (style?.color ?? theme.colorScheme.onSurfaceVariant)
        .withValues(alpha: 0.55);
    final peak = style?.color ?? theme.colorScheme.onSurface;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (bounds) {
            final t = _controller.value;
            final center = t * 1.6 - 0.3;
            return LinearGradient(
              colors: [weak, weak, peak, weak, weak],
              stops: [
                0.0,
                (center - 0.22).clamp(0.0, 1.0),
                center.clamp(0.0, 1.0),
                (center + 0.22).clamp(0.0, 1.0),
                1.0,
              ],
            ).createShader(bounds);
          },
          child: Text(
            widget.text,
            style: style?.copyWith(color: Colors.white),
            maxLines: 1,
          ),
        );
      },
    );
  }
}
