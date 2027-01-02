import 'package:flutter/material.dart';

import '../models/models.dart';
import '../theme/semantic_colors.dart';

/// The foreground and background colors used for a thread status tag.
///
/// The mapping lives here so the sidebar tile and the app bar tag share the
/// same theme-aware colors.
({Color color, Color background}) threadStatusStyle(
  ThemeData theme,
  String tag,
) {
  final semantic =
      theme.extension<SemanticColors>() ??
      SemanticColors.fallback(theme.brightness);
  final scheme = theme.colorScheme;
  return switch (tag.toLowerCase()) {
    'needs approval' || 'rate limited' => (
      color: semantic.warning,
      background: semantic.warningContainer,
    ),
    'needs answer' => (
      color: theme.brightness == Brightness.dark
          ? const Color(0xFFA5B4FC)
          : const Color(0xFF4F46E5),
      background: theme.brightness == Brightness.dark
          ? const Color(0xFF312E81)
          : const Color(0xFFE0E7FF),
    ),
    'running' ||
    'working' => (color: semantic.info, background: semantic.infoContainer),
    'failed' => (color: scheme.error, background: scheme.errorContainer),
    'done' || 'completed' => (
      color: semantic.success,
      background: semantic.successContainer,
    ),
    'stopped' => (
      color: scheme.onSurfaceVariant,
      background: scheme.surfaceContainerHighest,
    ),
    _ => (
      color: scheme.onSurfaceVariant,
      background: scheme.surfaceContainerHighest,
    ),
  };
}

bool isReviewStatusTag(String? tag) {
  return tag == 'done' || tag == 'failed' || tag == 'stopped';
}

String? activeThreadTag({
  required bool sending,
  required List<Message> messages,
  required PermissionRequest? pendingPermissionRequest,
  AskRequest? pendingAskRequest,
  String? runStatus,
  bool rateLimited = false,
}) {
  if (pendingPermissionRequest != null) return 'needs approval';
  if (pendingAskRequest != null) return 'needs answer';
  if (rateLimited && sending) return 'rate limited';
  if (sending) return 'running';
  if (runStatus == 'stopped') return 'stopped';
  if (runStatus == 'failed') return 'failed';
  if (runStatus == 'completed') return 'done';

  if (messages.isEmpty) return null;
  final last = messages.last;
  return switch (last.role) {
    'error' => 'failed',
    'user' => 'working',
    'assistant' => 'done',
    _ => null,
  };
}

/// Status tag for a thread that is not currently open. Live values come from
/// the global run-events stream; when no event is known the thread's last
/// persisted message role stands in so cold tiles still show a tag.
///
/// [unread] is the server's seen-watermark flag: it gates "done" so a thread
/// the user already opened stops asking for attention until new output
/// arrives. Failure and stop tags stay put either way.
String? backgroundThreadTag({
  required bool running,
  required bool unread,
  String? runStatus,
  String? attention,
  String? lastMessageRole,
}) {
  if (running || runStatus == 'running') {
    return switch (attention) {
      'permission' => 'needs approval',
      'ask' => 'needs answer',
      'rate_limit' => 'rate limited',
      _ => 'running',
    };
  }
  if (runStatus == 'failed') return 'failed';
  if (runStatus == 'stopped') return 'stopped';
  // A completed run asks for attention only until the thread is opened;
  // once read, the persisted message role decides like any cold tile.
  if (runStatus == 'completed' && unread) return 'done';
  return switch (lastMessageRole) {
    'assistant' => unread ? 'done' : null,
    'error' => 'failed',
    'user' => 'working',
    _ => null,
  };
}
