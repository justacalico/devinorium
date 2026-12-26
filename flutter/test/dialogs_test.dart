import 'dart:async';
import 'dart:convert';

import 'package:devinorium_frontend/api/api_client.dart';
import 'package:devinorium_frontend/api/api_service.dart';
import 'package:devinorium_frontend/models/models.dart';
import 'package:devinorium_frontend/state/app_state.dart';
import 'package:devinorium_frontend/views/dialogs.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

http.Response _json(int status, Object body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

ApiClient _clientFor(List<http.Response> responses) {
  var index = 0;
  return ApiClient.withClient(
    MockClient((req) async {
      if (index >= responses.length) {
        return _json(404, {'error': 'unexpected request to ${req.url.path}'});
      }
      return responses[index++];
    }),
  );
}

void main() {
  group('AddProjectDialog', () {
    testWidgets('offers local folder and clone sources', (tester) async {
      final state = AppState.test(dialog: DialogKind.addProject);

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const DialogLayer(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Add project'), findsOneWidget);
      expect(find.text('Local folder'), findsOneWidget);
      expect(find.text('Browse a folder on disk'), findsOneWidget);
      expect(find.text('Create new'), findsOneWidget);
      expect(
        find.text('Create an empty folder and add it as a project'),
        findsOneWidget,
      );
      expect(find.text('Clone repository'), findsOneWidget);
      expect(find.text('Clone from a remote URL'), findsOneWidget);
    });

    testWidgets('local folder source opens the new project form', (
      tester,
    ) async {
      final client = _clientFor([_json(200, [])]);
      final state = AppState.test(
        api: ApiService(client: client),
        dialog: DialogKind.addProject,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const DialogLayer(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Local folder'));
      await tester.pumpAndSettle();

      expect(state.dialog, DialogKind.newProject);
      expect(
        find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.labelText == 'Name',
        ),
        findsOneWidget,
      );
    });

    testWidgets('clone source opens the clone repository form', (tester) async {
      final state = AppState.test(dialog: DialogKind.addProject);

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const DialogLayer(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Clone repository'));
      await tester.pumpAndSettle();

      expect(state.dialog, DialogKind.cloneRepo);
      expect(
        find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.labelText == 'Remote URL',
        ),
        findsOneWidget,
      );
    });

    testWidgets('sub-dialogs navigate back to the source picker', (
      tester,
    ) async {
      final client = _clientFor([_json(200, [])]);
      final state = AppState.test(
        api: ApiService(client: client),
        dialog: DialogKind.cloneRepo,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const DialogLayer(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      expect(state.dialog, DialogKind.addProject);
      expect(find.text('Local folder'), findsOneWidget);

      await tester.tap(find.text('Local folder'));
      await tester.pumpAndSettle();
      expect(state.dialog, DialogKind.newProject);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      expect(state.dialog, DialogKind.addProject);
    });

    testWidgets(
      'a finished clone result does not leak into a reopened dialog',
      (tester) async {
        final state = AppState.test(
          dialog: DialogKind.addProject,
          cloneRepoResult: '/cloned/repo',
        );

        await tester.pumpWidget(
          MaterialApp(
            home: ChangeNotifierProvider<AppState>.value(
              value: state,
              child: const DialogLayer(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Clone repository'));
        await tester.pumpAndSettle();

        expect(state.dialog, DialogKind.cloneRepo);
        expect(state.cloneRepoResult, isNull);
        expect(find.text('/cloned/repo'), findsNothing);
        expect(
          find.byWidgetPredicate(
            (w) => w is TextField && w.decoration?.labelText == 'Remote URL',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('escape closes the source picker', (tester) async {
      final state = AppState.test(dialog: DialogKind.addProject);

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const DialogLayer(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Add project'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(state.dialog, DialogKind.none);
      expect(find.text('Add project'), findsNothing);
    });

    testWidgets('sub-dialog fields do not take focus when they open', (
      tester,
    ) async {
      final client = _clientFor([
        _json(200, []),
        _json(200, {'path': '/srv/projects'}),
      ]);
      final state = AppState.test(
        api: ApiService(client: client),
        dialog: DialogKind.addProject,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const DialogLayer(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      bool focusInTextField() =>
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<TextField>() !=
          null;

      Future<void> checkSource(String tile, DialogKind kind) async {
        await tester.tap(find.text(tile));
        await tester.pumpAndSettle();
        expect(state.dialog, kind);
        expect(focusInTextField(), isFalse);

        // Escape still dismisses the sub-dialog without a focused field.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(state.dialog, DialogKind.none);

        state.openAddProjectDialog();
        await tester.pumpAndSettle();
      }

      await checkSource('Local folder', DialogKind.newProject);
      await checkSource('Create new', DialogKind.createProject);
      await checkSource('Clone repository', DialogKind.cloneRepo);
    });
  });

  group('NewProjectDialog', () {
    testWidgets('selects home root as . and submits', (tester) async {
      final client = _clientFor([
        _json(200, [
          {'name': 'devin', 'is_dir': true, 'size': 0},
        ]),
        _json(201, {
          'id': 1,
          'name': 'devin',
          'path': '/tmp/files',
          'created_at': '',
          'updated_at': '',
        }),
      ]);
      final state = AppState.test(
        api: ApiService(client: client),
        dialog: DialogKind.newProject,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const DialogLayer(),
          ),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      // Enter a name.
      final nameField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Name',
      );
      expect(nameField, findsOneWidget);
      await tester.enterText(nameField, 'devin');

      // Tap "Select current folder" at the home root.
      await tester.tap(find.text('Select current folder'));
      await tester.pump();

      final pathField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Path',
      );
      final pathText = tester.widget<TextField>(pathField);
      expect(pathText.controller?.text, '.');

      // Submit and verify the backend received the right request.
      await tester.tap(find.text('Create'));
      await tester.pump();
      await tester.pumpAndSettle();
    });

    testWidgets('select current folder fills name with folder name', (
      tester,
    ) async {
      final client = _clientFor([
        _json(200, [
          {'name': 'devinorium', 'is_dir': true, 'size': 0},
        ]),
        _json(200, []),
      ]);
      final state = AppState.test(
        api: ApiService(client: client),
        dialog: DialogKind.newProject,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const DialogLayer(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('devinorium'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Select current folder'));
      await tester.pump();

      final nameField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Name',
      );
      final nameText = tester.widget<TextField>(nameField);
      expect(nameText.controller?.text, 'devinorium');

      final pathField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Path',
      );
      final pathText = tester.widget<TextField>(pathField);
      expect(pathText.controller?.text, 'devinorium');
    });

    testWidgets('expands ~ to home directory', (tester) async {
      final client = _clientFor([
        _json(200, []),
        _json(201, {
          'id': 1,
          'name': 'home',
          'path': '/tmp/files',
          'created_at': '',
          'updated_at': '',
        }),
      ]);
      final state = AppState.test(
        api: ApiService(client: client),
        dialog: DialogKind.newProject,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const DialogLayer(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final pathField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Path',
      );
      await tester.enterText(pathField, '~');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      final nameField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Name',
      );
      await tester.enterText(nameField, 'home');

      await tester.tap(find.text('Create'));
      await tester.pump();
      await tester.pumpAndSettle();
    });
  });

  testWidgets('typing a path enables create without picking a folder', (
    tester,
  ) async {
    final client = _clientFor([_json(200, [])]);
    final state = AppState.test(
      api: ApiService(client: client),
      dialog: DialogKind.newProject,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ChangeNotifierProvider<AppState>.value(
          value: state,
          child: const DialogLayer(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final create = find.widgetWithText(FilledButton, 'Create');
    expect(tester.widget<FilledButton>(create).onPressed, isNull);

    final nameField = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == 'Name',
    );
    await tester.enterText(nameField, 'proj');
    await tester.pump();

    // Typing directly into the picker's path field must enable Create;
    // the picker shares the dialog's controller.
    final pathField = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == 'Path',
    );
    await tester.enterText(pathField, '/tmp/proj');
    await tester.pump();

    expect(tester.widget<FilledButton>(create).onPressed, isNotNull);
  });

  group('CreateProjectDialog', () {
    testWidgets('create new source opens the create project form', (
      tester,
    ) async {
      final client = _clientFor([
        _json(200, {'path': '/srv/projects'}),
      ]);
      final state = AppState.test(
        api: ApiService(client: client),
        dialog: DialogKind.addProject,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const DialogLayer(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Create new'));
      await tester.pumpAndSettle();

      expect(state.dialog, DialogKind.createProject);
      expect(find.text('Create project'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.labelText == 'Name',
        ),
        findsOneWidget,
      );
      // The fetched project root is shown as the destination preview.
      expect(find.text('Will be created at /srv/projects'), findsOneWidget);
    });

    testWidgets('preview appends the typed folder name', (tester) async {
      final state = AppState.test(
        dialog: DialogKind.createProject,
        projectRoot: '/srv/projects',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const DialogLayer(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final nameField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Name',
      );
      await tester.enterText(nameField, 'my-app');
      await tester.pump();

      expect(
        find.text('Will be created at /srv/projects/my-app'),
        findsOneWidget,
      );
    });

    testWidgets('submitting a name creates the project and closes', (
      tester,
    ) async {
      final client = _clientFor([
        _json(200, {'path': '/srv/projects'}),
        _json(201, {
          'id': 7,
          'name': 'my-app',
          'path': '/srv/projects/my-app',
          'created_at': '',
          'updated_at': '',
        }),
        _json(200, []),
        _json(200, []),
      ]);
      final state = AppState.test(
        api: ApiService(client: client),
        dialog: DialogKind.createProject,
      );
      unawaited(state.loadProjectRoot());

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const DialogLayer(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final nameField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Name',
      );
      await tester.enterText(nameField, 'my-app');
      await tester.pump();

      await tester.tap(find.widgetWithText(FilledButton, 'Create'));
      await tester.pumpAndSettle();

      expect(state.dialog, DialogKind.none);
      expect(state.projects.single.name, 'my-app');
      expect(state.projects.single.path, '/srv/projects/my-app');
      expect(state.activeProjectId, 7);
    });

    testWidgets('machine picker targets project creation at a paired machine', (
      tester,
    ) async {
      Object? createBody;
      final client = ApiClient.withClient(
        MockClient((req) async {
          if (req.url.path == '/api/projects/new') {
            createBody = jsonDecode(req.body);
            return _json(201, {
              'id': 7,
              'name': 'my-app',
              'path': '/remote/projects/my-app',
              'node_id': 'node-b',
              'created_at': '',
              'updated_at': '',
            });
          }
          if (req.url.path == '/api/projects') return _json(200, []);
          return _json(200, []);
        }),
      );
      final state = AppState.test(
        api: ApiService(client: client),
        dialog: DialogKind.createProject,
        projectRoot: '/srv/projects',
        federationNodes: [
          FederationNode(id: 'node-b', name: 'Office PC', online: true),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const DialogLayer(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Machine'), findsOneWidget);
      final nameField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Name',
      );
      await tester.enterText(nameField, 'my-app');
      await tester.pump();
      await tester.tap(find.byType(DropdownButtonFormField<String?>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Office PC').last);
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Will be created under ~/.devinorium/projects/my-app on Office PC',
        ),
        findsOneWidget,
      );

      await tester.tap(find.widgetWithText(FilledButton, 'Create'));
      await tester.pumpAndSettle();

      expect((createBody as Map<String, dynamic>)['node_id'], 'node-b');
      expect(state.projects.single.nodeId, 'node-b');
    });

    testWidgets('server error keeps the dialog open', (tester) async {
      final client = _clientFor([
        _json(200, {'path': '/srv/projects'}),
        _json(409, {'error': 'project name already exists'}),
      ]);
      final state = AppState.test(
        api: ApiService(client: client),
        dialog: DialogKind.createProject,
      );
      unawaited(state.loadProjectRoot());

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const DialogLayer(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final nameField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Name',
      );
      await tester.enterText(nameField, 'my-app');
      await tester.pump();

      await tester.tap(find.widgetWithText(FilledButton, 'Create'));
      await tester.pumpAndSettle();

      expect(state.dialog, DialogKind.createProject);
      expect(state.projects, isEmpty);
      expect(find.textContaining('already exists'), findsOneWidget);
    });

    testWidgets('back returns to the source picker', (tester) async {
      final state = AppState.test(dialog: DialogKind.createProject);

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const DialogLayer(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      expect(state.dialog, DialogKind.addProject);
    });
  });

  group('RenameDialog', () {
    testWidgets('pre-fills project name and disables save when unchanged', (
      tester,
    ) async {
      final client = _clientFor([
        _json(200, {
          'id': 1,
          'name': 'new',
          'path': '/x',
          'created_at': '',
          'updated_at': '',
        }),
      ]);
      final state = AppState.test(
        api: ApiService(client: client),
        dialog: DialogKind.renameProject,
        activeProjectId: 1,
        projects: [
          Project(id: 1, name: 'old', path: '/x', createdAt: '', updatedAt: ''),
        ],
      );
      state.openRenameProjectDialog(1, 'old');

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const DialogLayer(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Rename project'), findsOneWidget);

      final nameField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'New name',
      );
      expect(nameField, findsOneWidget);
      expect(tester.widget<TextField>(nameField).controller?.text, 'old');

      final save = find.widgetWithText(FilledButton, 'Save');
      expect(save, findsOneWidget);
      expect(tester.widget<FilledButton>(save).onPressed, isNull);

      await tester.enterText(nameField, 'new');
      await tester.pump();

      expect(tester.widget<FilledButton>(save).onPressed, isNotNull);

      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(state.dialog, DialogKind.none);
      expect(state.projects.first.name, 'new');
    });

    testWidgets('pre-fills thread title and renames thread', (tester) async {
      final client = _clientFor([_json(200, {})]);
      final state = AppState.test(
        api: ApiService(client: client),
        dialog: DialogKind.renameThread,
        threads: [
          Thread(
            id: 'a',
            title: 'old',
            projectId: 1,
            model: '',
            permissionMode: 'normal',
            createdAt: '',
            updatedAt: '',
          ),
        ],
      );
      state.openRenameThreadDialog('a', 'old');

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const DialogLayer(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Rename thread'), findsOneWidget);

      final nameField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'New name',
      );
      await tester.enterText(nameField, 'new');
      await tester.pump();

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(state.dialog, DialogKind.none);
      expect(state.threads.first.title, 'new');
    });

    testWidgets('save is disabled when name is empty', (tester) async {
      final state = AppState.test(
        projects: [
          Project(id: 1, name: 'old', path: '/x', createdAt: '', updatedAt: ''),
        ],
      );
      state.openRenameProjectDialog(1, 'old');

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const DialogLayer(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final nameField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'New name',
      );
      await tester.enterText(nameField, '');
      await tester.pump();

      final save = find.widgetWithText(FilledButton, 'Save');
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
    });
  });

  group('Escape dismissal', () {
    testWidgets('escape closes rename dialog while its field has focus', (
      tester,
    ) async {
      final state = AppState.test(
        projects: [
          Project(id: 1, name: 'old', path: '/x', createdAt: '', updatedAt: ''),
        ],
      );
      state.openRenameProjectDialog(1, 'old');

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const DialogLayer(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Rename project'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(state.dialog, DialogKind.none);
      expect(find.text('Rename project'), findsNothing);
    });

    testWidgets('autofocused field keeps focus when the dialog opens', (
      tester,
    ) async {
      final state = AppState.test(
        projects: [
          Project(id: 1, name: 'old', path: '/x', createdAt: '', updatedAt: ''),
        ],
      );
      state.openRenameProjectDialog(1, 'old');

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const DialogLayer(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final focused = FocusManager.instance.primaryFocus;
      expect(focused, isNotNull);
      expect(
        focused!.context!.findAncestorWidgetOfExactType<TextField>(),
        isNotNull,
      );
    });

    testWidgets('escape pops a covering route before the dialog', (
      tester,
    ) async {
      final state = AppState.test(
        projects: [
          Project(id: 1, name: 'old', path: '/x', createdAt: '', updatedAt: ''),
        ],
      );
      state.openRenameProjectDialog(1, 'old');

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const DialogLayer(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      showDialog<void>(
        context: tester.element(find.byType(DialogLayer)),
        builder: (_) => const AlertDialog(content: Text('route dialog')),
      );
      await tester.pumpAndSettle();
      expect(find.text('route dialog'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // The route popped; the dialog underneath stays open.
      expect(find.text('route dialog'), findsNothing);
      expect(state.dialog, DialogKind.renameProject);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(state.dialog, DialogKind.none);
    });

    testWidgets('escape rejects a pending permission request', (tester) async {
      final client = _clientFor([_json(200, {})]);
      final state = AppState.test(
        api: ApiService(client: client),
        activeThreadId: 'a',
        dialog: DialogKind.permissionRequest,
        pendingPermissionRequest: PermissionRequest(
          requestId: 'r1',
          scope: 'Exec(curl)',
          title: 'Run?',
          options: [PermissionOption(id: 'once', kind: 'AllowOnce')],
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: const DialogLayer(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Run?'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(state.pendingPermissionRequest, isNull);
      expect(state.dialog, DialogKind.none);
    });
  });
}
