typedef DebugLogSink = void Function(String message);

DebugLogSink? debugLogSink;
bool debugLogEnabled = false;

/// Logs a failure through the platform-provided sink when debug logging is
/// enabled. Production builds leave this disabled so internal error details
/// never leak into release logs.
void debugLogFailure(String context, Object? error, {String? threadId}) {
  final sink = debugLogSink;
  if (!debugLogEnabled || sink == null) return;
  final id = threadId == null ? '' : ' thread=$threadId';
  sink('[devinorium] $context failed$id: $error');
}
