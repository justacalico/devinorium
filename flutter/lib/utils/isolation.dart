import '../generated/l10n/app_localizations.dart';

List<(String, String)> isolationModeLabels(AppLocalizations l) => [
  ('isolated', l.isolationIsolated),
  ('host', l.isolationThisMachine),
];

String? isolationFailureText(AppLocalizations l, String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  if (text.contains('Needs a Linux machine with Incus')) {
    return l.isolationNeedsLinux;
  }
  if (text.toLowerCase().contains('cannot run isolated workspaces')) {
    return l.isolationCannotRun;
  }
  if (text.contains('Start a new thread on a Linux machine')) {
    return l.isolationStartNewThread;
  }
  return null;
}
