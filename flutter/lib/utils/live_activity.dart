import '../models/models.dart';

/// What a running turn's status line says, matching OpenCode desktop's
/// `LiveActivity`.
enum LiveActivity {
  working,
  thinking,
  waitingShell,
  waitingApproval,
  waitingAnswer,
}

/// Picks the status line from the live stream: a pending permission or
/// question wins, then thinking if that is the last visible part, then a
/// running shell, then Working.
LiveActivity resolveLiveActivity({
  required bool thinkingActive,
  List<MessagePart> parts = const [],
  bool waitingApproval = false,
  bool waitingAnswer = false,
}) {
  if (waitingApproval) return LiveActivity.waitingApproval;
  if (waitingAnswer) return LiveActivity.waitingAnswer;
  if (thinkingActive) return LiveActivity.thinking;

  for (var i = parts.length - 1; i >= 0; i--) {
    final part = parts[i];
    if (part.type == 'thinking' && (part.content ?? '').trim().isNotEmpty) {
      return LiveActivity.thinking;
    }
    if (part.type == 'tool_call') {
      final tool = part.toolCall;
      if (tool == null) continue;
      if (tool.status == 'completed' || tool.status == 'failed') continue;
      if (tool.kind == 'execute') return LiveActivity.waitingShell;
      return LiveActivity.working;
    }
    if (part.type == 'text' && (part.content ?? '').trim().isNotEmpty) {
      return LiveActivity.working;
    }
  }
  return LiveActivity.working;
}
