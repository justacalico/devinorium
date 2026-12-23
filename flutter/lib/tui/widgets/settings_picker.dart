import 'package:nocterm/nocterm.dart';

import 'modal_frame.dart';

class TuiSettingsPicker extends StatelessComponent {
  const TuiSettingsPicker({
    super.key,
    required this.activeField,
    required this.providerLabel,
    required this.modelLabel,
    required this.permissionMode,
    required this.reasoningEffort,
    required this.loading,
  });

  final int activeField;
  final String providerLabel;
  final String modelLabel;
  final String permissionMode;
  final String reasoningEffort;
  final bool loading;

  @override
  Component build(BuildContext context) {
    final rows = [
      ('Provider', providerLabel),
      ('Model', modelLabel),
      ('Permission', permissionMode),
      ('Reasoning', reasoningEffort.isEmpty ? 'default' : reasoningEffort),
    ];
    return TuiModalFrame(
      title: 'Thread settings',
      height: 15,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (loading)
            Text(
              'Loading providers and models…',
              style: TextStyle(color: Colors.gray),
            ),
          for (var i = 0; i < rows.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 1),
              child: Text(
                '${i == activeField ? '>' : ' '} ${rows[i].$1.padRight(10)} ${rows[i].$2}',
                maxLines: 1,
                style: TextStyle(
                  color: i == activeField ? Colors.cyan : Colors.white,
                  fontWeight: i == activeField
                      ? FontWeight.bold
                      : FontWeight.normal,
                ),
              ),
            ),
          const Spacer(),
          Text(
            'Up/Down field · Left/Right change · Enter apply · Esc cancel',
            style: TextStyle(color: Colors.gray),
          ),
        ],
      ),
    );
  }
}
