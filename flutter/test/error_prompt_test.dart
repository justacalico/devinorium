import 'dart:io';

import 'package:devinorium_frontend/widgets/app_text_form_field.dart';
import 'package:devinorium_frontend/widgets/error_prompt.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows the message and an action', (tester) async {
    var acted = false;
    var dismissed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ErrorPrompt(
            message: 'Could not save',
            actionLabel: 'Retry',
            onAction: () => acted = true,
            onDismiss: () => dismissed = true,
          ),
        ),
      ),
    );

    expect(find.text('Could not save'), findsOneWidget);
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.tap(find.byIcon(Icons.close));
    expect(acted, isTrue);
    expect(dismissed, isTrue);
  });

  testWidgets('form errors inside a dialog keep their intrinsic size', (
    tester,
  ) async {
    final formKey = GlobalKey<FormState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return TextButton(
                onPressed: () {
                  showDialog<void>(
                    context: context,
                    builder: (context) => AlertDialog(
                      content: Form(
                        key: formKey,
                        child: AppTextFormField(
                          decoration: const InputDecoration(labelText: 'Name'),
                          validator: (value) => value == null || value.isEmpty
                              ? 'Required'
                              : null,
                        ),
                      ),
                    ),
                  );
                },
                child: const Text('Open'),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(formKey.currentState!.validate(), isFalse);
    await tester.pumpAndSettle();

    expect(find.byType(ErrorPrompt), findsOneWidget);
    expect(find.text('Required'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('form fields use the custom prompt', (tester) async {
    final formKey = GlobalKey<FormState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Form(
            key: formKey,
            child: AppTextFormField(
              decoration: const InputDecoration(labelText: 'Name'),
              validator: (value) =>
                  value == null || value.isEmpty ? 'Required' : null,
            ),
          ),
        ),
      ),
    );

    expect(formKey.currentState!.validate(), isFalse);
    await tester.pump();

    expect(find.byType(ErrorPrompt), findsOneWidget);
    expect(find.text('Required'), findsOneWidget);
    final decorator = tester.widget<InputDecorator>(
      find.byType(InputDecorator),
    );
    expect(decorator.decoration.errorText, isNull);
    expect(decorator.decoration.error, isA<Padding>());
  });

  testWidgets('a build failure uses the custom prompt', (tester) async {
    final previous = ErrorWidget.builder;
    installCustomErrorWidget();
    try {
      await tester.pumpWidget(const MaterialApp(home: _Exploding()));

      final thrown = <Object>[];
      Object? error;
      while ((error = tester.takeException()) != null) {
        thrown.add(error!);
      }
      expect(thrown, isNotEmpty);
      expect(find.byType(ErrorPrompt), findsOneWidget);
      expect(find.textContaining('kaboom'), findsOneWidget);
      expect(find.byType(ErrorWidget), findsNothing);
    } finally {
      ErrorWidget.builder = previous;
    }
  });

  test('the default flutter error prompt is not constructed', () {
    final banned = <String>[];
    final textFormField = RegExp(r'(?<!App)TextFormField\(');
    final errorText = RegExp(r'\berrorText\s*:');
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path;
      if (path.contains(
            '${Platform.pathSeparator}generated${Platform.pathSeparator}',
          ) ||
          path.endsWith(
            '${Platform.pathSeparator}app_text_form_field.dart',
          )) {
        continue;
      }
      final text = entity.readAsStringSync();
      if (textFormField.hasMatch(text)) {
        banned.add('$path still constructs TextFormField');
      }
      if (text.contains('SnackBar(') || text.contains('showSnackBar(')) {
        banned.add('$path still uses SnackBar');
      }
      if (errorText.hasMatch(text)) {
        banned.add('$path still sets errorText');
      }
    }
    expect(banned, isEmpty);
  });
}

class _Exploding extends StatelessWidget {
  const _Exploding();

  @override
  Widget build(BuildContext context) => throw StateError('kaboom');
}
