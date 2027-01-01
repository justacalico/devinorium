import 'package:devinorium_frontend/models/models.dart';
import 'package:devinorium_frontend/utils/live_activity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('defaults to working', () {
    expect(resolveLiveActivity(thinkingActive: false), LiveActivity.working);
  });

  test('permission and questions win', () {
    expect(
      resolveLiveActivity(
        thinkingActive: true,
        waitingApproval: true,
      ),
      LiveActivity.waitingApproval,
    );
    expect(
      resolveLiveActivity(
        thinkingActive: true,
        waitingAnswer: true,
      ),
      LiveActivity.waitingAnswer,
    );
  });

  test('thinkingActive maps to thinking', () {
    expect(
      resolveLiveActivity(thinkingActive: true),
      LiveActivity.thinking,
    );
  });

  test('a running shell is waiting for shell', () {
    expect(
      resolveLiveActivity(
        thinkingActive: false,
        parts: [
          MessagePart.toolCall(
            toolCall: ToolCallData(
              id: 't1',
              title: 'ls',
              kind: 'execute',
              status: 'running',
            ),
          ),
        ],
      ),
      LiveActivity.waitingShell,
    );
  });

  test('a trailing thinking part is thinking without the flag', () {
    expect(
      resolveLiveActivity(
        thinkingActive: false,
        parts: [
          MessagePart.text(content: 'hi'),
          MessagePart.thinking(content: 'next step'),
        ],
      ),
      LiveActivity.thinking,
    );
  });

  test('a finished shell does not wait', () {
    expect(
      resolveLiveActivity(
        thinkingActive: false,
        parts: [
          MessagePart.toolCall(
            toolCall: ToolCallData(
              id: 't1',
              title: 'ls',
              kind: 'execute',
              status: 'completed',
            ),
          ),
        ],
      ),
      LiveActivity.working,
    );
  });
}
