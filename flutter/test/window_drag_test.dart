import 'dart:io';

import 'package:devinorium_frontend/models/git.dart';
import 'package:devinorium_frontend/models/thread.dart';
import 'package:devinorium_frontend/models/thread_drag.dart';
import 'package:devinorium_frontend/models/window_drag.dart';
import 'package:devinorium_frontend/services/window_drag_hub.dart';
import 'package:devinorium_frontend/services/window_drag_marker_io.dart';
import 'package:devinorium_frontend/widgets/window_drag_region.dart';
import 'package:devinorium_frontend/widgets/window_drag_starter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

GitReference _reference() => const GitReference(
  kind: 'merge_request',
  provider: 'gitlab',
  hostname: 'gitlab.com',
  projectPath: 'group/app',
  iid: 7,
  title: 'Fix drag',
  webUrl: 'https://gitlab.com/group/app/-/merge_requests/7',
  state: 'opened',
  sourceBranch: 'fix-drag',
  targetBranch: 'main',
  draft: true,
  labels: ['ui'],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WindowDragPayload', () {
    test('round trips a thread, a path, and a git ref', () {
      final thread = WindowDragPayload.thread(
        id: 'thread-1',
        title: 'Hello',
        source: ThreadDragSource.pane,
      );
      final path = WindowDragPayload.path(path: '/work/src', isDir: true);
      final git = WindowDragPayload.git(_reference());

      expect(WindowDragPayload.decode(thread.toJson()), isNotNull);
      final decodedThread = WindowDragPayload.decode(thread.toJson())!;
      expect(decodedThread.kind, WindowDragKind.thread);
      expect(decodedThread.id, 'thread-1');
      expect(decodedThread.title, 'Hello');
      expect(decodedThread.source, ThreadDragSource.pane);

      final decodedPath = WindowDragPayload.decode(path.toJson())!;
      expect(decodedPath.path, '/work/src');
      expect(decodedPath.isDir, isTrue);

      final decodedGit = WindowDragPayload.decode(git.toJson())!;
      expect(decodedGit.git!.iid, 7);
      expect(decodedGit.git!.draft, isTrue);
      expect(decodedGit.git!.labels, ['ui']);
      expect(decodedGit.git!.sourceBranch, 'fix-drag');
    });

    test('rejects a payload that cannot be dropped', () {
      expect(WindowDragPayload.decode(null), isNull);
      expect(WindowDragPayload.decode({'kind': 'nope'}), isNull);
      expect(WindowDragPayload.decode({'kind': 'thread', 'id': ''}), isNull);
      expect(WindowDragPayload.decode({'kind': 'path', 'path': ''}), isNull);
      expect(WindowDragPayload.decode({'kind': 'git', 'git': {}}), isNull);
      final unknown = WindowDragPayload.decode({
        'kind': 'thread',
        'id': 'thread-1',
        'source': 'elsewhere',
      });
      expect(unknown!.source, ThreadDragSource.sidebar);
    });

    test('uses a known thread and otherwise builds a stub', () {
      final known = Thread(
        id: 'thread-1',
        title: 'Listed',
        projectId: 4,
        model: 'm',
        permissionMode: 'normal',
        createdAt: 't',
        updatedAt: 't',
      );
      final payload = WindowDragPayload.thread(
        id: 'missing',
        title: 'Dragged',
        source: ThreadDragSource.sidebar,
      );
      expect(
        threadForWindowDrag(
          WindowDragPayload.thread(
            id: 'thread-1',
            title: 'Dragged',
            source: ThreadDragSource.sidebar,
          ),
          [known],
        ),
        same(known),
      );
      final stub = threadForWindowDrag(payload, [known]);
      expect(stub.id, 'missing');
      expect(stub.title, 'Dragged');
      expect(stub.permissionMode, 'normal');
      expect(stub.projectId, 0);
    });
  });

  group('desktop drop resolution', () {
    test('keeps a real file drop', () {
      final hovering = WindowDragPayload.path(path: '/a', isDir: false);
      expect(
        payloadForDesktopDrop(
          paths: ['/home/me/notes.txt'],
          rawText: 'file:///home/me/notes.txt',
          hovering: hovering,
          readActive: () => hovering,
        ),
        isNull,
      );
    });

    test('uses the marker file, then the payload still in memory', () {
      final active = WindowDragPayload.thread(
        id: 'thread-1',
        title: 'Hello',
        source: ThreadDragSource.sidebar,
      );
      final hovering = WindowDragPayload.thread(
        id: 'other',
        title: 'Other',
        source: ThreadDragSource.pane,
      );
      expect(
        payloadForDesktopDrop(
          paths: [r'C:\Users\me\AppData\devinorium\window_drag.json'],
          hovering: hovering,
          readActive: () => active,
        )!.id,
        'thread-1',
      );
      expect(
        payloadForDesktopDrop(
          paths: const [],
          rawText: 'file:///tmp/window_drag.json',
          hovering: hovering,
          readActive: () => null,
        )!.id,
        'other',
      );
      expect(
        payloadForDesktopDrop(
          paths: ['/tmp/window_drag.json'],
          hovering: null,
          readActive: () => null,
        ),
        isNull,
      );
    });
  });

  group('WindowDragMarker', () {
    late Directory directory;

    setUp(() {
      directory = Directory.systemTemp.createTempSync('devinorium-drag');
      WindowDragMarker.now = () => 1_000_000;
    });

    tearDown(() {
      WindowDragMarker.now = () => DateTime.now().millisecondsSinceEpoch;
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    });

    test('writes a marker another window can read', () async {
      final payload = WindowDragPayload.thread(
        id: 'thread-1',
        title: 'Hello',
        source: ThreadDragSource.sidebar,
      );
      final path = await WindowDragMarker.write(
        payload,
        directory: directory.path,
      );
      expect(path, endsWith('window_drag.json'));
      final read = WindowDragMarker.readActive(directory: directory.path);
      expect(read!.id, 'thread-1');
      await WindowDragMarker.clear(directory: directory.path);
      expect(WindowDragMarker.readActive(directory: directory.path), isNull);
    });

    test('drops a stale or future marker', () async {
      final payload = WindowDragPayload.path(path: '/work/a.txt', isDir: false);
      await WindowDragMarker.write(payload, directory: directory.path);
      WindowDragMarker.now = () =>
          1_000_000 + const Duration(minutes: 3).inMilliseconds;
      expect(WindowDragMarker.readActive(directory: directory.path), isNull);
      expect(File('${directory.path}/window_drag.json').existsSync(), isFalse);

      WindowDragMarker.now = () => 5_000;
      await WindowDragMarker.write(payload, directory: directory.path);
      WindowDragMarker.now = () => 1_000;
      expect(WindowDragMarker.readActive(directory: directory.path), isNull);
      expect(File('${directory.path}/window_drag.json').existsSync(), isFalse);
    });
  });

  group('WindowDragHub', () {
    test('picks the smallest region that accepts the point', () {
      final outer = const Rect.fromLTWH(0, 0, 200, 200);
      final inner = const Rect.fromLTWH(80, 80, 40, 40);
      expect(
        pickWindowDragTarget(
          point: const Offset(100, 100),
          rects: [outer, inner],
          accepts: [true, true],
        ),
        1,
      );
      expect(
        pickWindowDragTarget(
          point: const Offset(100, 100),
          rects: [inner, outer],
          accepts: [false, true],
        ),
        1,
      );
      expect(
        pickWindowDragTarget(
          point: const Offset(4, 4),
          rects: [outer, inner],
          accepts: [true, true],
        ),
        0,
      );
    });

    testWidgets('an inner target wins, and a reject falls through', (
      tester,
    ) async {
      final hub = WindowDragHub();
      final hits = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: WindowDragRegion(
            hub: hub,
            accepts: (payload) => payload.kind == WindowDragKind.thread,
            onAccept: (_, _) => hits.add('outer'),
            child: SizedBox(
              key: const Key('outer'),
              width: 200,
              height: 200,
              child: Center(
                child: WindowDragRegion(
                  hub: hub,
                  accepts: (payload) =>
                      payload.kind == WindowDragKind.thread &&
                      payload.source == ThreadDragSource.sidebar,
                  onAccept: (_, _) => hits.add('inner'),
                  child: const SizedBox(
                    key: Key('inner'),
                    width: 40,
                    height: 40,
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      final sidebar = WindowDragPayload.thread(
        id: 'thread-1',
        title: 'Hello',
        source: ThreadDragSource.sidebar,
      );
      final pane = WindowDragPayload.thread(
        id: 'thread-2',
        title: 'Pane',
        source: ThreadDragSource.pane,
      );
      final inner = tester.getCenter(find.byKey(const Key('inner')));
      hub.dropAt(inner, sidebar);
      hub.dropAt(inner, pane);
      hub.dropAt(const Offset(-10, -10), sidebar);
      expect(hits, ['inner', 'outer']);
    });

    testWidgets('same-window drag still delivers its data', (tester) async {
      String? got;
      await tester.pumpWidget(
        MaterialApp(
          home: Column(
            children: [
              WindowDragStarter<String>(
                payload: WindowDragPayload.path(
                  path: '/work/a.txt',
                  isDir: false,
                ),
                data: 'file',
                feedback: const SizedBox(width: 8, height: 8),
                childWhenDragging: const Text('moving'),
                child: const Text('source'),
              ),
              DragTarget<String>(
                onAcceptWithDetails: (details) => got = details.data,
                builder: (context, _, _) => const SizedBox(
                  key: Key('target'),
                  width: 240,
                  height: 120,
                  child: Text('target'),
                ),
              ),
            ],
          ),
        ),
      );

      await tester.drag(find.text('source'), const Offset(0, 80));
      await tester.pumpAndSettle();
      expect(got, 'file');
    });
  });
}
