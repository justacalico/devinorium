import 'tui_data.dart';

class TuiSettingsDraft {
  var activeField = 0;
  var providerIndex = 0;
  var modelIndex = 0;
  var permissionIndex = 0;
  var reasoningIndex = 0;

  static const permissionModes = ['normal', 'accept-edits', 'smart', 'bypass'];

  void configure({
    required List<Map<String, dynamic>> providers,
    required List<Map<String, dynamic>> models,
    required Map<String, dynamic> threadState,
  }) {
    final provider = asString(threadState['provider']);
    final model = asString(threadState['model']);
    final permission = asString(threadState['permission_mode'], 'normal');
    final reasoning = asString(threadState['reasoning_effort']);
    providerIndex = providers.indexWhere(
      (entry) => asString(entry['id']) == provider,
    );
    if (providerIndex < 0) providerIndex = 0;
    modelIndex = models.indexWhere((entry) => asString(entry['id']) == model);
    if (modelIndex < 0) modelIndex = 0;
    permissionIndex = permissionModes.indexOf(permission);
    if (permissionIndex < 0) permissionIndex = 0;
    final efforts = reasoningEfforts(models);
    reasoningIndex = efforts.indexOf(reasoning);
    if (reasoningIndex < 0) reasoningIndex = 0;
  }

  bool cycle(
    int delta, {
    required List<Map<String, dynamic>> providers,
    required List<Map<String, dynamic>> models,
  }) {
    switch (activeField) {
      case 0:
        if (providers.isEmpty) return false;
        providerIndex = (providerIndex + delta) % providers.length;
        if (providerIndex < 0) providerIndex += providers.length;
        modelIndex = 0;
        reasoningIndex = 0;
        return true;
      case 1:
        if (models.isEmpty) return false;
        modelIndex = (modelIndex + delta) % models.length;
        if (modelIndex < 0) modelIndex += models.length;
        reasoningIndex = 0;
      case 2:
        permissionIndex = (permissionIndex + delta) % permissionModes.length;
        if (permissionIndex < 0) permissionIndex += permissionModes.length;
      case 3:
        final efforts = reasoningEfforts(models);
        if (efforts.isEmpty) return false;
        reasoningIndex = (reasoningIndex + delta) % efforts.length;
        if (reasoningIndex < 0) reasoningIndex += efforts.length;
    }
    return false;
  }

  List<String> reasoningEfforts(List<Map<String, dynamic>> models) {
    if (models.isEmpty) return const [''];
    final index = modelIndex.clamp(0, models.length - 1);
    final values = (models[index]['supported_reasoning_efforts'] as List? ?? [])
        .whereType<String>()
        .toList();
    if (values.isEmpty) return const [''];
    if (values.contains('')) return values;
    return ['', ...values];
  }

  String providerLabel(
    List<Map<String, dynamic>> providers,
    Map<String, dynamic> threadState,
  ) {
    if (providers.isEmpty) {
      return asString(threadState['provider'], 'default');
    }
    final provider = providers[providerIndex.clamp(0, providers.length - 1)];
    return asString(provider['display_name'], asString(provider['id']));
  }

  String modelLabel(
    List<Map<String, dynamic>> models,
    Map<String, dynamic> threadState,
  ) {
    if (models.isEmpty) return asString(threadState['model'], 'default');
    final model = models[modelIndex.clamp(0, models.length - 1)];
    return asString(model['label'], asString(model['id']));
  }
}
