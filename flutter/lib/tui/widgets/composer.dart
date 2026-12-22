import 'package:nocterm/nocterm.dart';

class TuiComposer extends StatelessComponent {
  const TuiComposer({
    super.key,
    required this.controller,
    required this.focused,
    required this.enabled,
    required this.onSubmitted,
    this.onKeyEvent,
  });

  final TextEditingController controller;
  final bool focused;
  final bool enabled;
  final ValueChanged<String> onSubmitted;
  final bool Function(KeyboardEvent event)? onKeyEvent;

  @override
  Component build(BuildContext context) {
    return Container(
      height: 4,
      padding: const EdgeInsets.symmetric(horizontal: 1),
      decoration: BoxDecoration(
        border: BoxBorder(
          top: BorderSide(color: focused ? Colors.cyan : Colors.gray),
        ),
        color: Color.fromRGB(8, 15, 25),
      ),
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
              placeholder: enabled
                  ? 'Ask Devinorium…  Enter sends, Ctrl+J newline'
                  : 'Connecting…',
              style: TextStyle(color: Colors.white),
              onSubmitted: onSubmitted,
              onKeyEvent: onKeyEvent,
            ),
          ),
        ],
      ),
    );
  }
}
