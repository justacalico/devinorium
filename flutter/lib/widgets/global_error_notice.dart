import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';

class GlobalErrorNotice extends StatefulWidget {
  final String message;
  final VoidCallback onDismiss;

  const GlobalErrorNotice({
    super.key,
    required this.message,
    required this.onDismiss,
  });

  @override
  State<GlobalErrorNotice> createState() => _GlobalErrorNoticeState();
}

class _GlobalErrorNoticeState extends State<GlobalErrorNotice>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  )..forward();
  late final CurvedAnimation _curve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );
  late final Animation<Offset> _slide = Tween<Offset>(
    begin: const Offset(1, 0),
    end: Offset.zero,
  ).animate(_curve);

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = math.min(
      360.0,
      math.max(0.0, MediaQuery.sizeOf(context).width - 24),
    );
    return Positioned(
      top: 12,
      right: 12,
      width: width,
      child: FadeTransition(
        opacity: _curve,
        child: SlideTransition(
          position: _slide,
          child: _NoticeCard(
            message: widget.message,
            onDismiss: widget.onDismiss,
          ),
        ),
      ),
    );
  }
}

class _NoticeCard extends StatelessWidget {
  final String message;
  final VoidCallback onDismiss;

  const _NoticeCard({required this.message, required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final foreground = theme.colorScheme.onSurface;
    final error = theme.colorScheme.error;
    final fill = theme.colorScheme.surface.withValues(
      alpha: dark ? 0.82 : 0.92,
    );
    final strings = l10n(context);

    return Semantics(
      liveRegion: true,
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.48 : 0.18),
              blurRadius: 28,
              offset: const Offset(0, 12),
              spreadRadius: -12,
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: foreground.withValues(alpha: dark ? 0.14 : 0.1),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 6, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: error.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: SizedBox(
                          width: 32,
                          height: 32,
                          child: Icon(
                            Icons.error_outline,
                            size: 18,
                            color: error,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              strings.appTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: foreground,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              message,
                              maxLines: 6,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: foreground.withValues(alpha: 0.88),
                                height: 1.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: strings.close,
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
          ),
        ),
      ),
    );
  }
}
