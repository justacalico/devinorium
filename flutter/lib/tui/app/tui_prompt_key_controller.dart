import 'package:nocterm/nocterm.dart';

import 'ask_answer_draft.dart';
import 'tui_data.dart';

class TuiPromptKeyController {
  TuiPromptKeyController({required this.askTextController});

  final TextEditingController askTextController;
  final askDraft = AskAnswerDraft();
  var permissionIndexForPrompt = 0;

  bool handlePermissionKey(
    KeyboardEvent event,
    Map<String, dynamic> permission, {
    required void Function(String? optionId) respond,
    required void Function() changed,
  }) {
    final options = asMapList(permission['options']);
    if (event.matches(LogicalKey.keyC, ctrl: true)) {
      respond(null);
      permissionIndexForPrompt = 0;
      changed();
      return true;
    }
    if (event.logicalKey == LogicalKey.arrowUp) {
      permissionIndexForPrompt = permissionIndexForPrompt <= 0
          ? 0
          : permissionIndexForPrompt - 1;
      changed();
      return true;
    }
    if (event.logicalKey == LogicalKey.arrowDown) {
      permissionIndexForPrompt = options.isEmpty
          ? 0
          : (permissionIndexForPrompt + 1).clamp(0, options.length - 1);
      changed();
      return true;
    }
    if (event.logicalKey == LogicalKey.enter) {
      final index = options.isEmpty
          ? 0
          : permissionIndexForPrompt.clamp(0, options.length - 1);
      respond(options.isEmpty ? null : asString(options[index]['id']));
      permissionIndexForPrompt = 0;
      changed();
      return true;
    }
    if (event.logicalKey == LogicalKey.escape) {
      respond(null);
      permissionIndexForPrompt = 0;
      changed();
      return true;
    }
    return true;
  }

  bool handleAskKey(
    KeyboardEvent event,
    Map<String, dynamic> ask, {
    required void Function(Map<String, dynamic>? answers) respond,
    required void Function() changed,
  }) {
    final questions = asMapList(ask['questions']);
    if (questions.isEmpty) {
      if (event.logicalKey == LogicalKey.escape ||
          event.matches(LogicalKey.keyC, ctrl: true)) {
        respond(null);
      }
      return true;
    }
    final index = askDraft.questionIndex.clamp(0, questions.length - 1);
    final question = questions[index];
    final type = asString(question['field_type'], 'text');
    final options = asMapList(question['options']);

    if (event.logicalKey == LogicalKey.escape ||
        event.matches(LogicalKey.keyC, ctrl: true)) {
      respond(null);
      resetAskState();
      return true;
    }
    if (type == 'boolean' &&
        (event.logicalKey == LogicalKey.arrowLeft ||
            event.logicalKey == LogicalKey.arrowRight)) {
      askDraft.booleanValue = !askDraft.booleanValue;
      changed();
      return true;
    }
    if ((type == 'single_select' || type == 'multi_select') &&
        event.logicalKey == LogicalKey.arrowUp) {
      askDraft.optionIndex = askDraft.optionIndex <= 0
          ? 0
          : askDraft.optionIndex - 1;
      changed();
      return true;
    }
    if ((type == 'single_select' || type == 'multi_select') &&
        event.logicalKey == LogicalKey.arrowDown) {
      askDraft.optionIndex = options.isEmpty
          ? 0
          : (askDraft.optionIndex + 1).clamp(0, options.length - 1);
      changed();
      return true;
    }
    if (type == 'multi_select' && event.character == ' ') {
      if (options.isEmpty) return true;
      final value = asString(
        options[askDraft.optionIndex.clamp(0, options.length - 1)]['value'],
      );
      if (!askDraft.multiSelection.remove(value)) {
        askDraft.multiSelection.add(value);
      }
      changed();
      return true;
    }
    if (event.logicalKey == LogicalKey.enter) {
      askDraft.text = askTextController.text;
      askDraft.storeCurrent(question);
      if (index + 1 >= questions.length) {
        respond(Map.of(askDraft.answers));
        resetAskState();
      } else {
        askDraft.advance();
        askTextController.clear();
        changed();
      }
      return true;
    }
    return type == 'text' || type == 'number' ? false : true;
  }

  void submitAskAnswer(
    Map<String, dynamic> ask,
    void Function(Map<String, dynamic>?) respond,
  ) {
    handleAskKey(
      const KeyboardEvent(logicalKey: LogicalKey.enter),
      ask,
      respond: respond,
      changed: () {},
    );
  }

  void resetAskState() {
    askDraft.reset();
    askTextController.clear();
  }
}
