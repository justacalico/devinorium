import '../../l10n/l10n.dart';
import '../../models/composer_mode.dart';

extension ComposerModeLabel on ComposerMode {
  String label(AppLocalizations l10n) => switch (this) {
    ComposerMode.code => l10n.composerModeCode,
    ComposerMode.plan => l10n.composerModePlan,
    ComposerMode.ask => l10n.composerModeAsk,
  };
}
