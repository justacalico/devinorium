import 'tui_data.dart';

class AskAnswerDraft {
  var questionIndex = 0;
  var optionIndex = 0;
  var booleanValue = true;
  final multiSelection = <String>{};
  final answers = <String, dynamic>{};
  var text = '';

  void reset() {
    questionIndex = 0;
    optionIndex = 0;
    booleanValue = true;
    multiSelection.clear();
    answers.clear();
    text = '';
  }

  void advance() {
    questionIndex += 1;
    optionIndex = 0;
    booleanValue = true;
    multiSelection.clear();
    text = '';
  }

  void storeCurrent(Map<String, dynamic> question) {
    final id = asString(question['id']);
    if (id.isEmpty) return;
    final type = asString(question['field_type'], 'text');
    final options = asMapList(question['options']);
    switch (type) {
      case 'number':
        answers[id] = num.tryParse(text.trim()) ?? 0;
      case 'boolean':
        answers[id] = booleanValue;
      case 'single_select':
        if (options.isNotEmpty) {
          answers[id] = asString(
            options[optionIndex.clamp(0, options.length - 1)]['value'],
          );
        }
      case 'multi_select':
        answers[id] = multiSelection.toList();
      default:
        answers[id] = text;
    }
  }
}
