import 'package:devinorium_frontend/tui/app/ask_answer_draft.dart';
import 'package:devinorium_frontend/tui/app/settings_draft.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('settings draft resets reasoning when the model changes', () {
    final models = [
      {
        'id': 'small',
        'label': 'Small',
        'supported_reasoning_efforts': ['low', 'high'],
      },
      {
        'id': 'large',
        'label': 'Large',
        'supported_reasoning_efforts': ['high'],
      },
    ];
    final draft = TuiSettingsDraft()
      ..activeField = 3
      ..cycle(1, providers: const [], models: models);
    expect(draft.reasoningIndex, 1);

    draft.activeField = 1;
    draft.cycle(1, providers: const [], models: models);
    expect(draft.modelIndex, 1);
    expect(draft.reasoningIndex, 0);
  });

  test('ask draft stores text, boolean, and multi-select answers', () {
    final draft = AskAnswerDraft();
    draft.text = '42';
    draft.storeCurrent({
      'id': 'count',
      'field_type': 'number',
      'options': const [],
    });
    draft.booleanValue = false;
    draft.storeCurrent({
      'id': 'confirm',
      'field_type': 'boolean',
      'options': const [],
    });
    draft.multiSelection.addAll(['a', 'b']);
    draft.storeCurrent({
      'id': 'choices',
      'field_type': 'multi_select',
      'options': const [],
    });
    expect(draft.answers['count'], 42);
    expect(draft.answers['confirm'], isFalse);
    expect(draft.answers['choices'], containsAll(['a', 'b']));
  });
}
