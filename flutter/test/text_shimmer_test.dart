import 'package:devinorium_frontend/widgets/text_shimmer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('paints the label', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: TextShimmer(text: 'Working')),
      ),
    );
    expect(find.text('Working'), findsOneWidget);
  });

  testWidgets('stays still when inactive', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: TextShimmer(text: 'Thought', active: false),
        ),
      ),
    );
    expect(find.byType(ShaderMask), findsNothing);
    expect(find.text('Thought'), findsOneWidget);
  });
}
