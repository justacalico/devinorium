import 'package:nocterm/nocterm.dart';

class TuiComposer extends StatelessComponent {
  const TuiComposer({
    super.key,
    required this.controller,
    required this.focused,
    required this.enabled,
    required this.onSubmitted,
    required this.modelLabel,
    required this.attachmentLabel,
    required this.onModelPicker,
    this.onKeyEvent,
  });

  final TextEditingController controller;
  final bool focused;
  final bool enabled;
  final ValueChanged<String> onSubmitted;
  final String modelLabel;
  final String attachmentLabel;
  final void Function() onModelPicker;
  final bool Function(KeyboardEvent event)? onKeyEvent;

  @override
  Component build(BuildContext context) {
    return Container(
      height: attachmentLabel.isEmpty ? 4 : 5,
      padding: const EdgeInsets.symmetric(horizontal: 1),
      decoration: BoxDecoration(
        border: BoxBorder(
          top: BorderSide(color: focused ? Colors.cyan : Colors.gray),
        ),
        color: Color.fromRGB(8, 15, 25),
      ),
      child: Column(
        children: [
          if (attachmentLabel.isNotEmpty)
            Row(
              children: [
                Text(
                  attachmentLabel,
                  maxLines: 1,
                  style: TextStyle(color: Colors.yellow),
                ),
              ],
            ),
          Expanded(
            child: Row(
              children: [
                Text('> ', style: TextStyle(color: Colors.green)),
                Expanded(
                  child: TextField(
                    controller: controller,
                    focused: focused,
                    enabled: enabled,
                    maxLines: 2,
                    height: 2,
                    placeholder: enabled ? 'Ask Devinorium…' : 'Connecting…',
                    style: TextStyle(color: Colors.white),
                    onSubmitted: onSubmitted,
                    onKeyEvent: onKeyEvent,
                  ),
                ),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: enabled ? onModelPicker : null,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 1),
                    decoration: BoxDecoration(
                      color: Color.fromRGB(22, 38, 54),
                      border: BoxBorder.all(color: Colors.gray),
                    ),
                    child: Text(
                      '${modelLabel.isEmpty ? 'model' : modelLabel} ▾',
                      maxLines: 1,
                      style: TextStyle(color: Colors.cyan),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
