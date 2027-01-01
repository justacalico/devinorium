import 'package:clock/clock.dart';
import 'package:devinorium_frontend/utils/live_activity.dart';
import 'package:devinorium_frontend/views/elapsed_time_indicator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ElapsedTimeIndicator', () {
    testWidgets('shows nothing when not active', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ElapsedTimeIndicator(
              startedAt: DateTime.now().toUtc().toIso8601String(),
              active: false,
            ),
          ),
        ),
      );

      expect(find.byType(ElapsedTimeIndicator), findsOneWidget);
      expect(find.text('Working'), findsNothing);
    });

    testWidgets('shows the status without a duration when startedAt is null', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ElapsedTimeIndicator(startedAt: null, active: true),
          ),
        ),
      );

      expect(find.text('Working'), findsOneWidget);
      expect(find.textContaining('s'), findsNothing);
    });

    testWidgets('shows the status without a duration when startedAt is invalid', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ElapsedTimeIndicator(startedAt: 'not-a-date', active: true),
          ),
        ),
      );

      expect(find.text('Working'), findsOneWidget);
    });

    testWidgets('shows elapsed seconds when active', (tester) async {
      final startedAt = DateTime.now().toUtc().toIso8601String();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ElapsedTimeIndicator(
              startedAt: startedAt,
              active: true,
            ),
          ),
        ),
      );

      expect(find.text('Working'), findsOneWidget);
      expect(find.textContaining('s'), findsOneWidget);
    });

    testWidgets('shows minutes format after 60 seconds', (tester) async {
      final start = DateTime.now().toUtc().subtract(const Duration(seconds: 90));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ElapsedTimeIndicator(
              startedAt: start.toIso8601String(),
              active: true,
            ),
          ),
        ),
      );

      expect(find.textContaining('m'), findsOneWidget);
    });

    testWidgets('shows hours format after 60 minutes', (tester) async {
      final start =
          DateTime.now().toUtc().subtract(const Duration(minutes: 75));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ElapsedTimeIndicator(
              startedAt: start.toIso8601String(),
              active: true,
            ),
          ),
        ),
      );

      expect(find.textContaining('h'), findsOneWidget);
    });

    testWidgets('shows correct elapsed time from startedAt', (tester) async {
      final now = DateTime.utc(2026, 1, 2, 12, 0, 5);
      final start = now.subtract(const Duration(seconds: 5));

      await withClock(Clock.fixed(now), () async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ElapsedTimeIndicator(
                startedAt: start.toIso8601String(),
                active: true,
              ),
            ),
          ),
        );

        expect(find.text('Working'), findsOneWidget);
        expect(find.text('5s'), findsOneWidget);
      });
    });

    testWidgets('labels the elapsed time as thinking while reasoning', (
      tester,
    ) async {
      final now = DateTime.utc(2026, 1, 2, 12, 0, 5);
      final start = now.subtract(const Duration(seconds: 5));

      await withClock(Clock.fixed(now), () async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ElapsedTimeIndicator(
                startedAt: start.toIso8601String(),
                active: true,
                thinking: true,
              ),
            ),
          ),
        );

        expect(find.text('Thinking'), findsOneWidget);
        expect(find.text('5s'), findsOneWidget);
      });
    });

    testWidgets('thinking wins over a waiting activity', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ElapsedTimeIndicator(
              startedAt: null,
              active: true,
              thinking: true,
              activity: LiveActivity.waitingShell,
            ),
          ),
        ),
      );

      expect(find.text('Thinking'), findsOneWidget);
      expect(find.text('Waiting for shell'), findsNothing);
    });

    testWidgets('labels waiting for shell, approval, and answer', (
      tester,
    ) async {
      Future<void> pumpActivity(LiveActivity activity) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ElapsedTimeIndicator(
                startedAt: null,
                active: true,
                activity: activity,
              ),
            ),
          ),
        );
      }

      await pumpActivity(LiveActivity.waitingShell);
      expect(find.text('Waiting for shell'), findsOneWidget);

      await pumpActivity(LiveActivity.waitingApproval);
      expect(find.text('Waiting for approval'), findsOneWidget);

      await pumpActivity(LiveActivity.waitingAnswer);
      expect(find.text('Waiting for answer'), findsOneWidget);
    });

    testWidgets('stops timer when active becomes false', (tester) async {
      final start = DateTime.now().toUtc();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ElapsedTimeIndicator(
              startedAt: start.toIso8601String(),
              active: true,
            ),
          ),
        ),
      );

      expect(find.text('Working'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ElapsedTimeIndicator(
              startedAt: start.toIso8601String(),
              active: false,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Working'), findsNothing);
    });
  });
}
