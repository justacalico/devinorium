import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../utils/live_activity.dart';
import '../widgets/text_shimmer.dart';

/// Status line under a running turn: shimmering Working / Thinking / waiting
/// words and how long the run has been going, matching OpenCode desktop.
class ElapsedTimeIndicator extends StatefulWidget {
  final String? startedAt;
  final bool active;
  final bool thinking;
  final LiveActivity activity;

  const ElapsedTimeIndicator({
    super.key,
    required this.startedAt,
    required this.active,
    this.thinking = false,
    this.activity = LiveActivity.working,
  });

  LiveActivity get resolvedActivity =>
      thinking ? LiveActivity.thinking : activity;

  @override
  State<ElapsedTimeIndicator> createState() => _ElapsedTimeIndicatorState();
}

class _ElapsedTimeIndicatorState extends State<ElapsedTimeIndicator> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.active && widget.startedAt != null) _startTimer();
  }

  @override
  void didUpdateWidget(covariant ElapsedTimeIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    final shouldTick = widget.active && widget.startedAt != null;
    if (shouldTick) {
      _startTimer();
    } else {
      _stopTimer();
    }
  }

  void _startTimer() {
    if (_timer?.isActive ?? false) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    _stopTimer();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final startedAt = widget.startedAt;

    if (!widget.active) return const SizedBox.shrink();

    final l = l10n(context);
    final status = liveActivityLabel(widget.resolvedActivity, l);
    final style = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurface,
      fontWeight: FontWeight.w500,
    );
    final faint = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    String? duration;
    if (startedAt != null) {
      final start = DateTime.tryParse(startedAt);
      if (start != null) {
        duration = _formatDuration(clock.now().toUtc().difference(start));
      }
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextShimmer(text: status, style: style, active: true),
        if (duration != null) ...[
          Text(' · ', style: faint),
          Text(duration, style: faint),
        ],
      ],
    );
  }

  String _formatDuration(Duration d) {
    final s = d.inSeconds;
    if (s < 60) return '${s}s';
    final m = d.inMinutes;
    final rem = s % 60;
    if (m < 60) return rem == 0 ? '${m}m' : '${m}m ${rem}s';
    final h = d.inHours;
    final remM = m % 60;
    return remM == 0 ? '${h}h' : '${h}h ${remM}m';
  }
}

String liveActivityLabel(LiveActivity activity, AppLocalizations l) {
  return switch (activity) {
    LiveActivity.thinking => l.thinking,
    LiveActivity.waitingShell => l.waitingForShell,
    LiveActivity.waitingApproval => l.waitingForApproval,
    LiveActivity.waitingAnswer => l.waitingForAnswer,
    LiveActivity.working => l.threadStatusWorking,
  };
}
