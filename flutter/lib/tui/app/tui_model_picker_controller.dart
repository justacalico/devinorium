import 'dart:async';

import 'package:nocterm/nocterm.dart';

import 'model_picker_data.dart';
import 'tui_data.dart';
import 'tui_session_controller.dart';

class TuiModelPickerController {
  TuiModelPickerController({
    required this.session,
    required this.onChanged,
    required this.setOpen,
  });

  final TuiSessionController session;
  final void Function() onChanged;
  final void Function(bool open) setOpen;
  final searchController = TextEditingController();
  var providerIndex = 0;
  var modelIndex = 0;
  var loading = false;

  void dispose() {
    searchController.dispose();
  }

  void open() {
    searchController.clear();
    modelIndex = 0;
    loading = true;
    setOpen(true);
    onChanged();
    unawaited(() async {
      try {
        await session.loadAllModels();
        final currentProvider = asString(session.threadState['provider']);
        final index = session.providers.indexWhere(
          (provider) => asString(provider['id']) == currentProvider,
        );
        providerIndex = index >= 0 ? index : 0;
        final choices = visibleChoices;
        final currentModel = asString(session.threadState['model']);
        final modelPosition = choices.indexWhere(
          (choice) => choice.modelId == currentModel,
        );
        modelIndex = modelPosition >= 0 ? modelPosition : 0;
      } catch (e) {
        session.error = '$e';
      } finally {
        loading = false;
        onChanged();
      }
    }());
  }

  String get activeProviderId {
    if (session.providers.isEmpty) return '';
    final index = providerIndex.clamp(0, session.providers.length - 1);
    return asString(session.providers[index]['id']);
  }

  List<TuiModelChoice> get visibleChoices => tuiModelChoices(
    providers: session.providers,
    models: session.allModels,
    providerId: activeProviderId,
    query: searchController.text,
  );

  void queryChanged() {
    modelIndex = 0;
    onChanged();
  }

  void selectProvider(int index) {
    if (session.providers.isEmpty) return;
    providerIndex = index.clamp(0, session.providers.length - 1);
    modelIndex = 0;
    onChanged();
  }

  void selectChoice(TuiModelChoice choice) {
    unawaited(() async {
      final selected = await session.updateSettings(
        provider: choice.providerId,
        model: choice.modelId,
      );
      if (selected) setOpen(false);
      onChanged();
    }());
  }

  bool handleKey(KeyboardEvent event) {
    final choices = visibleChoices;
    if (event.logicalKey == LogicalKey.arrowUp) {
      modelIndex = modelIndex <= 0 ? 0 : modelIndex - 1;
      onChanged();
      return true;
    }
    if (event.logicalKey == LogicalKey.arrowDown) {
      modelIndex = choices.isEmpty
          ? 0
          : (modelIndex + 1).clamp(0, choices.length - 1);
      onChanged();
      return true;
    }
    if (event.logicalKey == LogicalKey.arrowLeft) {
      selectProvider(
        session.providers.isEmpty
            ? 0
            : (providerIndex - 1) % session.providers.length,
      );
      return true;
    }
    if (event.logicalKey == LogicalKey.arrowRight) {
      selectProvider(
        session.providers.isEmpty
            ? 0
            : (providerIndex + 1) % session.providers.length,
      );
      return true;
    }
    if (event.logicalKey == LogicalKey.enter) {
      if (choices.isNotEmpty) {
        selectChoice(choices[modelIndex.clamp(0, choices.length - 1)]);
      }
      return true;
    }
    return false;
  }
}
