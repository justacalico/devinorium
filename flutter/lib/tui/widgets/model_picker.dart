import 'package:nocterm/nocterm.dart';

import '../app/model_picker_data.dart';
import '../app/tui_data.dart';
import 'modal_frame.dart';

class TuiModelPicker extends StatelessComponent {
  const TuiModelPicker({
    super.key,
    required this.providers,
    required this.choices,
    required this.providerIndex,
    required this.modelIndex,
    required this.searchController,
    required this.currentProvider,
    required this.currentModel,
    required this.loading,
    required this.onQueryChanged,
    required this.onProviderSelected,
    required this.onChoiceSelected,
    required this.onKeyEvent,
  });

  final List<Map<String, dynamic>> providers;
  final List<TuiModelChoice> choices;
  final int providerIndex;
  final int modelIndex;
  final TextEditingController searchController;
  final String currentProvider;
  final String currentModel;
  final bool loading;
  final void Function() onQueryChanged;
  final void Function(int index) onProviderSelected;
  final void Function(TuiModelChoice choice) onChoiceSelected;
  final bool Function(KeyboardEvent event) onKeyEvent;

  @override
  Component build(BuildContext context) {
    return TuiModalFrame(
      title: 'Select model',
      width: 86,
      height: 24,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Row(
              children: [
                SizedBox(width: 24, child: _providerList()),
                Container(
                  width: 1,
                  decoration: BoxDecoration(color: Color.fromRGB(30, 45, 60)),
                ),
                const SizedBox(width: 1),
                Expanded(child: _modelPane()),
              ],
            ),
          ),
          Text(
            'Type search · Left/Right provider · Enter select · Esc close',
            style: TextStyle(color: Colors.gray),
            maxLines: 1,
          ),
        ],
      ),
    );
  }

  Component _providerList() {
    return ListView.builder(
      itemCount: providers.length,
      itemBuilder: (context, index) {
        final provider = providers[index];
        final id = asString(provider['id']);
        final label = asString(
          provider['display_name'],
          asString(provider['name'], id),
        );
        final selected = index == providerIndex;
        final current = id == currentProvider;
        final unavailable = provider['available'] == false;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: unavailable ? null : () => onProviderSelected(index),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 1),
            decoration: BoxDecoration(
              color: selected ? Color.fromRGB(28, 62, 84) : null,
            ),
            child: Text(
              '${selected ? '>' : ' '} $label${current ? ' ✓' : ''}',
              maxLines: 1,
              style: TextStyle(
                color: unavailable
                    ? Colors.gray
                    : selected
                    ? Colors.cyan
                    : Colors.white,
              ),
            ),
          ),
        );
      },
    );
  }

  Component _modelPane() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: searchController,
          focused: true,
          height: 1,
          maxLines: 1,
          placeholder: 'Search models…',
          onChanged: (_) => onQueryChanged(),
          onKeyEvent: onKeyEvent,
        ),
        const SizedBox(height: 1),
        Expanded(
          child: loading
              ? Text('Loading models…', style: TextStyle(color: Colors.gray))
              : choices.isEmpty
              ? Text('No models found', style: TextStyle(color: Colors.gray))
              : ListView.builder(
                  itemCount: choices.length,
                  itemBuilder: (context, index) {
                    final choice = choices[index];
                    final selected = index == modelIndex;
                    final current =
                        choice.providerId == currentProvider &&
                        choice.modelId == currentModel;
                    final searching = searchController.text.trim().isNotEmpty;
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onChoiceSelected(choice),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 1),
                        decoration: BoxDecoration(
                          color: selected ? Color.fromRGB(28, 62, 84) : null,
                        ),
                        child: Text(
                          '${selected ? '>' : ' '} ${choice.modelLabel}${searching ? '  ${choice.providerLabel}' : ''}${current ? ' ✓' : ''}',
                          maxLines: 1,
                          style: TextStyle(
                            color: current
                                ? Colors.green
                                : selected
                                ? Colors.cyan
                                : Colors.white,
                            fontWeight: selected
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
