import 'package:nocterm/nocterm.dart';

import '../app/tui_data.dart';
import 'modal_frame.dart';

class TuiAskModal extends StatelessComponent {
  const TuiAskModal({
    super.key,
    required this.ask,
    required this.questionIndex,
    required this.textController,
    required this.singleSelection,
    required this.multiSelection,
    required this.booleanValue,
    required this.onSubmit,
  });

  final Map<String, dynamic> ask;
  final int questionIndex;
  final TextEditingController textController;
  final int singleSelection;
  final Set<String> multiSelection;
  final bool booleanValue;
  final VoidCallback onSubmit;

  @override
  Component build(BuildContext context) {
    final questions = asMapList(ask['questions']);
    if (questions.isEmpty) {
      return TuiModalFrame(
        title: 'Agent question',
        height: 12,
        child: Text('No questions', style: TextStyle(color: Colors.gray)),
      );
    }
    final index = questionIndex.clamp(0, questions.length - 1);
    final question = questions[index];
    final type = asString(question['field_type'], 'text');
    final options = asMapList(question['options']);
    return TuiModalFrame(
      title: 'Agent question ${index + 1}/${questions.length}',
      height: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (asString(ask['message']).isNotEmpty)
            Text(
              asString(ask['message']),
              style: TextStyle(color: Colors.gray),
            ),
          Text(
            asString(question['prompt'], 'Answer'),
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
          ),
          if (asString(question['description']).isNotEmpty)
            Text(
              asString(question['description']),
              style: TextStyle(color: Colors.gray),
              maxLines: 2,
            ),
          const SizedBox(height: 1),
          Expanded(child: _input(type, options)),
          Text(_help(type), style: TextStyle(color: Colors.gray), maxLines: 2),
        ],
      ),
    );
  }

  Component _input(String type, List<Map<String, dynamic>> options) {
    switch (type) {
      case 'boolean':
        return Row(
          children: [
            Text(
              booleanValue ? '[x] yes' : '[ ] yes',
              style: TextStyle(
                color: booleanValue ? Colors.green : Colors.white,
              ),
            ),
            const SizedBox(width: 3),
            Text(
              !booleanValue ? '[x] no' : '[ ] no',
              style: TextStyle(
                color: !booleanValue ? Colors.red : Colors.white,
              ),
            ),
          ],
        );
      case 'single_select':
        return ListView.builder(
          itemCount: options.length,
          itemBuilder: (context, index) => Text(
            '${index == singleSelection ? '>' : ' '} ${asString(options[index]['label'], asString(options[index]['value']))}',
            style: TextStyle(
              color: index == singleSelection ? Colors.cyan : Colors.white,
            ),
          ),
        );
      case 'multi_select':
        return ListView.builder(
          itemCount: options.length,
          itemBuilder: (context, index) {
            final value = asString(options[index]['value']);
            final selected = multiSelection.contains(value);
            return Text(
              '${selected ? '[x]' : '[ ]'} ${asString(options[index]['label'], value)}',
              style: TextStyle(color: selected ? Colors.green : Colors.white),
            );
          },
        );
      default:
        return TextField(
          controller: textController,
          focused: true,
          height: 3,
          maxLines: 3,
          placeholder: type == 'number' ? 'number' : 'answer',
          onKeyEvent: (event) {
            if (event.matches(LogicalKey.keyJ, ctrl: true)) return true;
            return event.logicalKey == LogicalKey.enter &&
                (event.isControlPressed || event.isAltPressed) &&
                !event.isShiftPressed;
          },
          onSubmitted: (_) => onSubmit(),
        );
    }
  }

  String _help(String type) {
    switch (type) {
      case 'boolean':
        return 'Left/Right choose · Enter next · Esc cancel';
      case 'single_select':
        return 'Up/Down choose · Enter next · Esc cancel';
      case 'multi_select':
        return 'Up/Down move · Space toggle · Enter next · Esc cancel';
      default:
        return 'Shift+Enter newline · Enter next · Esc cancel';
    }
  }
}
