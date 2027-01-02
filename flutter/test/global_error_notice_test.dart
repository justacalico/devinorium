import 'package:devinorium_frontend/widgets/global_error_notice.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows the error as a top-right banner', (tester) async {
    var dismissed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              const SizedBox.expand(),
              GlobalErrorNotice(
                message: 'not found',
                onDismiss: () => dismissed = true,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Devinorium'), findsOneWidget);
    expect(find.text('not found'), findsOneWidget);
    expect(find.byIcon(Icons.error_outline), findsOneWidget);

    final card = tester.getRect(find.byType(ClipRRect));
    final message = tester.getRect(find.text('not found'));
    final view = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(card.top, 12);
    expect(card.right, view.width - 12);
    expect(card.width, lessThanOrEqualTo(360));
    expect(message.top, lessThan(80));
    expect(message.bottom, lessThan(view.height / 2));

    await tester.tap(find.byIcon(Icons.close));
    expect(dismissed, isTrue);
  });
}
