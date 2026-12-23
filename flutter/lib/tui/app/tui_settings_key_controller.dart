import 'dart:async';

import 'package:nocterm/nocterm.dart';

import 'settings_draft.dart';
import 'tui_data.dart';
import 'tui_session_controller.dart';

class TuiSettingsKeyController {
  TuiSettingsKeyController({
    required this.session,
    required this.onChanged,
    required this.setModalOpen,
  });

  final TuiSessionController session;
  final void Function() onChanged;
  final void Function(bool open) setModalOpen;
  final draft = TuiSettingsDraft();
  var loading = false;

  void open() {
    loading = true;
    setModalOpen(true);
    onChanged();
    unawaited(() async {
      try {
        if (!session.settingsLoaded) await session.loadSettings();
        draft.configure(
          providers: session.providers,
          models: session.models,
          threadState: session.threadState,
        );
      } catch (e) {
        session.error = '$e';
      } finally {
        loading = false;
        onChanged();
      }
    }());
  }

  bool handleKey(KeyboardEvent event) {
    if (event.logicalKey == LogicalKey.arrowUp) {
      draft.activeField = (draft.activeField + 3) % 4;
      onChanged();
      return true;
    }
    if (event.logicalKey == LogicalKey.arrowDown) {
      draft.activeField = (draft.activeField + 1) % 4;
      onChanged();
      return true;
    }
    if (event.logicalKey == LogicalKey.arrowLeft) {
      _cycleSetting(-1);
      return true;
    }
    if (event.logicalKey == LogicalKey.arrowRight) {
      _cycleSetting(1);
      return true;
    }
    if (event.logicalKey == LogicalKey.enter) {
      final providerIndex = session.providers.isEmpty
          ? 0
          : draft.providerIndex.clamp(0, session.providers.length - 1);
      final modelIndex = session.models.isEmpty
          ? 0
          : draft.modelIndex.clamp(0, session.models.length - 1);
      final provider = session.providers.isEmpty
          ? null
          : asString(session.providers[providerIndex]['id']);
      final model = session.models.isEmpty
          ? null
          : asString(session.models[modelIndex]['id']);
      final efforts = draft.reasoningEfforts(session.models);
      unawaited(
        session.updateSettings(
          provider: provider,
          model: model,
          permissionMode:
              TuiSettingsDraft.permissionModes[draft.permissionIndex],
          reasoningEffort: efforts.isEmpty
              ? ''
              : efforts[draft.reasoningIndex.clamp(0, efforts.length - 1)],
        ),
      );
      setModalOpen(false);
      onChanged();
      return true;
    }
    return true;
  }

  void _cycleSetting(int delta) {
    final providerChanged = draft.cycle(
      delta,
      providers: session.providers,
      models: session.models,
    );
    if (providerChanged) {
      final providerIndex = draft.providerIndex.clamp(
        0,
        session.providers.length - 1,
      );
      unawaited(
        session.reloadModels(asString(session.providers[providerIndex]['id'])),
      );
    }
    onChanged();
  }
}
