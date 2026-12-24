import 'tui_data.dart';

class TuiModelChoice {
  const TuiModelChoice({
    required this.providerId,
    required this.providerLabel,
    required this.modelId,
    required this.modelLabel,
  });

  final String providerId;
  final String providerLabel;
  final String modelId;
  final String modelLabel;
}

List<TuiModelChoice> tuiModelChoices({
  required List<Map<String, dynamic>> providers,
  required List<Map<String, dynamic>> models,
  required String providerId,
  String query = '',
}) {
  final providerLabels = {
    for (final provider in providers)
      asString(provider['id']): asString(
        provider['display_name'],
        asString(provider['name'], asString(provider['id'])),
      ),
  };
  final normalizedQuery = query.trim().toLowerCase();
  final searching = normalizedQuery.isNotEmpty;
  return [
    for (final model in models)
      if (searching || asString(model['provider_id']) == providerId)
        TuiModelChoice(
          providerId: asString(model['provider_id']),
          providerLabel:
              providerLabels[asString(model['provider_id'])] ??
              asString(model['provider_id']),
          modelId: asString(model['id']),
          modelLabel: asString(model['label'], asString(model['id'])),
        ),
  ].where((choice) {
    if (normalizedQuery.isEmpty) return true;
    return choice.modelId.toLowerCase().contains(normalizedQuery) ||
        choice.modelLabel.toLowerCase().contains(normalizedQuery) ||
        choice.providerLabel.toLowerCase().contains(normalizedQuery);
  }).toList();
}
