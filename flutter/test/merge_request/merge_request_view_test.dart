import 'dart:convert';
import 'dart:typed_data';

import 'package:devinorium_frontend/generated/l10n/app_localizations.dart';
import 'package:devinorium_frontend/merge_request/merge_request_models.dart';
import 'package:devinorium_frontend/state/async_value.dart';
import 'package:devinorium_frontend/views/merge_request_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MergeRequestView', () {
    const detail = MergeRequestDetail(
      title: 'Add feature',
      description: '## Summary',
      state: 'opened',
      sourceBranch: 'feature',
      targetBranch: 'main',
      iid: 1,
      webUrl: 'https://gitlab.com/group/project/-/merge_requests/1',
      changes: [
        MergeRequestChange(
          oldPath: 'a.txt',
          newPath: 'a.txt',
          diff: '@@ -0,0 +1 @@\n+hello',
          newFile: true,
        ),
      ],
      comments: [
        MergeRequestComment(
          author: MergeRequestAuthor(name: 'Reviewer', username: 'reviewer'),
          body: 'Looks good',
        ),
        MergeRequestComment(
          author: MergeRequestAuthor(name: 'GitLab', username: 'GitLab'),
          body:
              'added 1 commit\n\n<ul><li><a href="/diffs">126cdcc5 - refactor: remove token</a></li></ul>\n\n[Compare with previous version](/compare)',
          system: true,
        ),
      ],
    );

    Widget wrap(AsyncValue<MergeRequestDetail> value, {String? url}) =>
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MergeRequestView(
              detail: value,
              url: url ?? value.valueOrNull?.webUrl,
            ),
          ),
        );

    testWidgets('shows the merge request shell while loading', (tester) async {
      await tester.pumpWidget(
        wrap(
          const AsyncValue.loading(),
          url: 'https://gitlab.com/group/project/-/merge_requests/1',
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.text('group/project'), findsOneWidget);
      expect(find.text('MR !1'), findsOneWidget);
      expect(find.text('Changes'), findsOneWidget);
      expect(find.text('Comments'), findsOneWidget);
      expect(find.text('Pipelines'), findsOneWidget);
      expect(find.text('Changes (0)'), findsNothing);
      expect(find.text('Comments (0)'), findsNothing);
      expect(find.text('Pipelines (0)'), findsNothing);
    });

    testWidgets('shows the pull request shell while loading', (tester) async {
      await tester.pumpWidget(
        wrap(
          const AsyncValue.loading(),
          url: 'https://github.com/owner/repo/pull/7',
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.text('owner/repo'), findsOneWidget);
      expect(find.text('PR #7'), findsOneWidget);
    });

    testWidgets('shows title and branches when ready', (tester) async {
      await tester.pumpWidget(wrap(const AsyncValue.ready(detail)));
      await tester.pumpAndSettle();

      expect(find.text('Add feature'), findsOneWidget);
      expect(find.text('MR !1'), findsOneWidget);
      expect(find.text('feature → main'), findsOneWidget);
    });

    testWidgets('ellipsizes long branch names without overflowing', (
      tester,
    ) async {
      const detailWithLongBranches = MergeRequestDetail(
        title: 'Add feature',
        state: 'merged',
        sourceBranch: 'fix/composer-mobile-autofocus-with-a-long-name',
        targetBranch: 'fix/composer-mobile-dropdowns-with-more-text',
        iid: 222,
        webUrl: 'https://gitlab.com/group/project/-/merge_requests/222',
        author: MergeRequestAuthor(name: 'Http', username: 'Http'),
      );

      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        wrap(const AsyncValue.ready(detailWithLongBranches)),
      );
      await tester.pumpAndSettle();

      expect(find.text('MR !222'), findsOneWidget);
      expect(find.text(detailWithLongBranches.branches), findsOneWidget);
      expect(find.text('@Http'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ellipsizes long branch names without author or icon', (
      tester,
    ) async {
      const detailWithLongBranches = MergeRequestDetail(
        title: 'Add feature',
        state: 'merged',
        sourceBranch: 'fix/composer-mobile-autofocus-with-a-long-name',
        targetBranch: 'fix/composer-mobile-dropdowns-with-more-text',
        iid: 222,
        webUrl: '',
      );

      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        wrap(const AsyncValue.ready(detailWithLongBranches), url: ''),
      );
      await tester.pumpAndSettle();

      expect(find.text('MR !222'), findsOneWidget);
      expect(find.text(detailWithLongBranches.branches), findsOneWidget);
      expect(find.textContaining('@'), findsNothing);
      expect(find.byIcon(Icons.open_in_new), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('switches to changes tab and expands a file', (tester) async {
      await tester.pumpWidget(wrap(const AsyncValue.ready(detail)));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Changes (1)'));
      await tester.pumpAndSettle();

      expect(find.text('a.txt'), findsOneWidget);
      expect(find.text('@@ -0,0 +1 @@'), findsNothing);

      await tester.tap(find.text('a.txt'));
      await tester.pumpAndSettle();

      expect(find.textContaining('+hello', findRichText: true), findsOneWidget);
    });

    testWidgets('shows line counts on the changes tab', (tester) async {
      const detailWithDiffs = MergeRequestDetail(
        title: 'Add feature',
        state: 'opened',
        sourceBranch: 'feature',
        targetBranch: 'main',
        iid: 1,
        webUrl: '',
        changes: [
          MergeRequestChange(
            oldPath: 'a.txt',
            newPath: 'a.txt',
            diff: '@@ -1,2 +1,3 @@\n ctx\n-old\n+new\n+more\n',
          ),
          MergeRequestChange(
            oldPath: 'b.txt',
            newPath: 'b.txt',
            diff: '@@ -1 +1 @@\n-x\n+y\n',
          ),
          MergeRequestChange(
            oldPath: 'bin.png',
            newPath: 'bin.png',
            diff: 'Binary files a/bin.png and b/bin.png differ',
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: MergeRequestView(
              detail: AsyncValue.ready(detailWithDiffs),
              url: '',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Changes (3)'));
      await tester.pumpAndSettle();

      expect(find.text('3 files'), findsOneWidget);
      expect(find.text('+3 -2', findRichText: true), findsOneWidget);
      expect(find.text('+2 -1', findRichText: true), findsOneWidget);
      expect(find.text('+1 -1', findRichText: true), findsOneWidget);
      expect(find.text('+0 -0', findRichText: true), findsNothing);
    });

    testWidgets('renders binary image changes as inline images', (
      tester,
    ) async {
      // A 1x1 transparent PNG.
      final pngBytes = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
      );
      const detailWithImages = MergeRequestDetail(
        title: 'Add feature',
        state: 'opened',
        sourceBranch: 'feature',
        targetBranch: 'main',
        iid: 1,
        webUrl: '',
        diffBaseSha: 'base1',
        diffHeadSha: 'head2',
        changes: [
          MergeRequestChange(
            oldPath: 'icon.png',
            newPath: 'icon.png',
            diff: 'Binary files a/icon.png and b/icon.png differ',
          ),
          MergeRequestChange(
            oldPath: 'logo.png',
            newPath: 'logo.png',
            diff: 'Binary files /dev/null and b/logo.png differ',
            newFile: true,
          ),
        ],
      );

      final calls = <(String, String)>[];
      Future<Uint8List?> loadFile(String path, String ref) async {
        calls.add((path, ref));
        return pngBytes;
      }

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MergeRequestView(
              detail: const AsyncValue.ready(detailWithImages),
              url: '',
              onLoadFile: loadFile,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Changes (2)'));
      await tester.pumpAndSettle();

      // A modified image loads both sides and labels them.
      await tester.tap(find.text('icon.png'));
      await tester.pumpAndSettle();

      expect(find.byType(Image), findsNWidgets(2));
      expect(find.text('Before'), findsOneWidget);
      expect(find.text('After'), findsOneWidget);
      expect(
        find.textContaining(
          'Binary files a/icon.png and b/icon.png differ',
          findRichText: true,
        ),
        findsNothing,
      );
      expect(calls, [('icon.png', 'base1'), ('icon.png', 'head2')]);

      // A new image only loads the head side, and expanding it collapses
      // the previous file.
      await tester.tap(find.text('logo.png'));
      await tester.pumpAndSettle();

      expect(find.byType(Image), findsOneWidget);
      expect(find.text('Before'), findsNothing);
      expect(find.text('After'), findsNothing);
      expect(calls, hasLength(3));
      expect(calls.last, ('logo.png', 'head2'));
    });

    testWidgets('renamed and deleted images load the right sides', (
      tester,
    ) async {
      final pngBytes = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
      );
      const detailWithImages = MergeRequestDetail(
        title: 'Add feature',
        state: 'opened',
        sourceBranch: 'feature',
        targetBranch: 'main',
        iid: 1,
        webUrl: '',
        diffBaseSha: 'base1',
        diffHeadSha: 'head2',
        changes: [
          MergeRequestChange(
            oldPath: 'old.png',
            newPath: 'new.png',
            diff: 'Binary files a/old.png and b/new.png differ',
            renamedFile: true,
          ),
          MergeRequestChange(
            oldPath: 'gone.png',
            newPath: 'gone.png',
            diff: 'Binary files a/gone.png and /dev/null differ',
            deletedFile: true,
          ),
        ],
      );

      final calls = <(String, String)>[];
      Future<Uint8List?> loadFile(String path, String ref) async {
        calls.add((path, ref));
        return pngBytes;
      }

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MergeRequestView(
              detail: const AsyncValue.ready(detailWithImages),
              url: '',
              onLoadFile: loadFile,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Changes (2)'));
      await tester.pumpAndSettle();

      // A renamed image shows old.png at the base sha and new.png at head.
      await tester.tap(find.text('new.png'));
      await tester.pumpAndSettle();

      expect(find.byType(Image), findsNWidgets(2));
      expect(calls, [('old.png', 'base1'), ('new.png', 'head2')]);

      // A deleted image only shows the old side.
      await tester.tap(find.text('gone.png'));
      await tester.pumpAndSettle();

      expect(find.byType(Image), findsOneWidget);
      expect(find.text('Before'), findsNothing);
      expect(find.text('After'), findsNothing);
      expect(calls, hasLength(3));
      expect(calls.last, ('gone.png', 'base1'));
    });

    testWidgets('expands an image whose diff text was elided', (tester) async {
      final pngBytes = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
      );
      const detailWithImages = MergeRequestDetail(
        title: 'Add feature',
        state: 'opened',
        sourceBranch: 'feature',
        targetBranch: 'main',
        iid: 1,
        webUrl: '',
        diffBaseSha: 'base1',
        diffHeadSha: 'head2',
        changes: [
          MergeRequestChange(oldPath: 'big.png', newPath: 'big.png', diff: ''),
        ],
      );

      Future<Uint8List?> loadFile(String path, String ref) async => pngBytes;

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MergeRequestView(
              detail: const AsyncValue.ready(detailWithImages),
              url: '',
              onLoadFile: loadFile,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Changes (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('big.png'));
      await tester.pumpAndSettle();

      expect(find.byType(Image), findsNWidgets(2));
    });

    testWidgets('falls back to the diff text when image loading fails', (
      tester,
    ) async {
      const detailWithImage = MergeRequestDetail(
        title: 'Add feature',
        state: 'opened',
        sourceBranch: 'feature',
        targetBranch: 'main',
        iid: 1,
        webUrl: '',
        diffBaseSha: 'base1',
        diffHeadSha: 'head2',
        changes: [
          MergeRequestChange(
            oldPath: 'icon.png',
            newPath: 'icon.png',
            diff: 'Binary files a/icon.png and b/icon.png differ',
          ),
        ],
      );

      Future<Uint8List?> loadFile(String path, String ref) async => null;

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MergeRequestView(
              detail: const AsyncValue.ready(detailWithImage),
              url: '',
              onLoadFile: loadFile,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Changes (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('icon.png'));
      await tester.pumpAndSettle();

      expect(find.byType(Image), findsNothing);
      expect(
        find.textContaining(
          'Binary files a/icon.png and b/icon.png differ',
          findRichText: true,
        ),
        findsOneWidget,
      );
    });

    testWidgets('keeps the text placeholder without a file loader', (
      tester,
    ) async {
      const detailWithImage = MergeRequestDetail(
        title: 'Add feature',
        state: 'opened',
        sourceBranch: 'feature',
        targetBranch: 'main',
        iid: 1,
        webUrl: '',
        changes: [
          MergeRequestChange(
            oldPath: 'icon.png',
            newPath: 'icon.png',
            diff: 'Binary files a/icon.png and b/icon.png differ',
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: MergeRequestView(
              detail: AsyncValue.ready(detailWithImage),
              url: '',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Changes (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('icon.png'));
      await tester.pumpAndSettle();

      expect(find.byType(Image), findsNothing);
      expect(
        find.textContaining(
          'Binary files a/icon.png and b/icon.png differ',
          findRichText: true,
        ),
        findsOneWidget,
      );
    });

    testWidgets('switches to comments tab', (tester) async {
      await tester.pumpWidget(wrap(const AsyncValue.ready(detail)));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Comments (2)'));
      await tester.pumpAndSettle();

      expect(find.text('Looks good'), findsOneWidget);
      expect(find.text('@reviewer'), findsOneWidget);
    });

    testWidgets('renders pipeline card on overview tab', (tester) async {
      const detailWithPipeline = MergeRequestDetail(
        title: 'Add feature',
        description: '## Summary',
        state: 'opened',
        sourceBranch: 'feature',
        targetBranch: 'main',
        iid: 1,
        webUrl: '',
        pipelines: [
          MergeRequestPipeline(
            status: 'success',
            name: 'test-and-build',
            webUrl: 'https://gitlab.com/group/project/-/pipelines/42',
            refName: 'feature',
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: MergeRequestView(
              detail: AsyncValue.ready(detailWithPipeline),
              url: '',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('test-and-build'), findsOneWidget);
      expect(find.text('success'), findsOneWidget);
      expect(find.byIcon(Icons.open_in_new), findsOneWidget);
    });

    testWidgets('switches to pipelines tab and lists pipelines', (
      tester,
    ) async {
      const detailWithPipeline = MergeRequestDetail(
        title: 'Add feature',
        description: '## Summary',
        state: 'opened',
        sourceBranch: 'feature',
        targetBranch: 'main',
        iid: 1,
        webUrl: '',
        pipelines: [
          MergeRequestPipeline(
            status: 'failed',
            name: 'lint',
            webUrl: 'https://gitlab.com/group/project/-/pipelines/7',
          ),
          MergeRequestPipeline(
            status: 'success',
            name: 'test-and-build',
            webUrl: 'https://gitlab.com/group/project/-/pipelines/42',
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: MergeRequestView(
              detail: AsyncValue.ready(detailWithPipeline),
              url: '',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Pipelines (2)'));
      await tester.pumpAndSettle();

      expect(find.text('lint'), findsOneWidget);
      expect(find.text('test-and-build'), findsOneWidget);
      expect(find.text('failed'), findsOneWidget);
      expect(find.text('success'), findsOneWidget);
    });

    testWidgets('expands a pipeline and shows its jobs', (tester) async {
      const detailWithPipeline = MergeRequestDetail(
        title: 'Add feature',
        description: '## Summary',
        state: 'opened',
        sourceBranch: 'feature',
        targetBranch: 'main',
        iid: 1,
        webUrl: '',
        pipelines: [
          MergeRequestPipeline(
            id: 42,
            status: 'running',
            name: 'test-and-build',
          ),
        ],
      );

      Future<List<MergeRequestPipelineJob>> onLoadJobs(_) async => const [
        MergeRequestPipelineJob(
          id: 1,
          name: 'cargo test',
          status: 'running',
          stage: 'test',
        ),
        MergeRequestPipelineJob(
          id: 2,
          name: 'flutter test',
          status: 'success',
          stage: 'test',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MergeRequestView(
              detail: const AsyncValue.ready(detailWithPipeline),
              url: '',
              onLoadJobs: onLoadJobs,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Pipelines (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('test-and-build'));
      await tester.pumpAndSettle();

      expect(find.text('cargo test'), findsOneWidget);
      expect(find.text('flutter test'), findsOneWidget);
    });

    testWidgets('expands a pipeline and shows empty jobs', (tester) async {
      const detailWithPipeline = MergeRequestDetail(
        title: 'Add feature',
        description: '## Summary',
        state: 'opened',
        sourceBranch: 'feature',
        targetBranch: 'main',
        iid: 1,
        webUrl: '',
        pipelines: [
          MergeRequestPipeline(
            id: 42,
            status: 'success',
            name: 'test-and-build',
          ),
        ],
      );

      Future<List<MergeRequestPipelineJob>> onLoadJobs(_) async => [];

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MergeRequestView(
              detail: const AsyncValue.ready(detailWithPipeline),
              url: '',
              onLoadJobs: onLoadJobs,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Pipelines (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('test-and-build'));
      await tester.pumpAndSettle();

      expect(find.text('No jobs yet.'), findsOneWidget);
    });

    testWidgets('expands a pipeline and surfaces a job loading error', (
      tester,
    ) async {
      const detailWithPipeline = MergeRequestDetail(
        title: 'Add feature',
        description: '## Summary',
        state: 'opened',
        sourceBranch: 'feature',
        targetBranch: 'main',
        iid: 1,
        webUrl: '',
        pipelines: [
          MergeRequestPipeline(
            id: 42,
            status: 'success',
            name: 'test-and-build',
          ),
        ],
      );

      var shouldFail = true;
      Future<List<MergeRequestPipelineJob>> onLoadJobs(_) async {
        if (shouldFail) throw Exception('jobs failed');
        return [];
      }

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MergeRequestView(
              detail: const AsyncValue.ready(detailWithPipeline),
              url: '',
              onLoadJobs: onLoadJobs,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Pipelines (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('test-and-build'));
      await tester.pumpAndSettle();

      expect(find.textContaining('jobs failed'), findsOneWidget);

      shouldFail = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('No jobs yet.'), findsOneWidget);
      expect(find.textContaining('jobs failed'), findsNothing);
    });

    testWidgets('does not expand a pipeline without an id', (tester) async {
      const detailWithPipeline = MergeRequestDetail(
        title: 'Add feature',
        description: '## Summary',
        state: 'opened',
        sourceBranch: 'feature',
        targetBranch: 'main',
        iid: 1,
        webUrl: '',
        pipelines: [
          MergeRequestPipeline(
            id: 0,
            status: 'success',
            name: 'test-and-build',
          ),
        ],
      );

      Future<List<MergeRequestPipelineJob>> onLoadJobs(_) async => [
        const MergeRequestPipelineJob(
          id: 1,
          name: 'cargo test',
          status: 'running',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MergeRequestView(
              detail: const AsyncValue.ready(detailWithPipeline),
              url: '',
              onLoadJobs: onLoadJobs,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Pipelines (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('test-and-build'));
      await tester.pumpAndSettle();

      expect(find.text('cargo test'), findsNothing);
    });

    testWidgets('cancel button invokes callback when cancellation is allowed', (
      tester,
    ) async {
      const detailWithPipeline = MergeRequestDetail(
        title: 'Add feature',
        state: 'opened',
        sourceBranch: 'feature',
        targetBranch: 'main',
        iid: 1,
        webUrl: '',
        pipelines: [
          MergeRequestPipeline(
            id: 42,
            canCancel: true,
            status: 'running',
            name: 'test-and-build',
          ),
        ],
      );
      var canceledId = 0;

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MergeRequestView(
              detail: const AsyncValue.ready(detailWithPipeline),
              url: '',
              onCancelPipeline: (pipeline) async => canceledId = pipeline.id,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Pipelines (1)'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.cancel_outlined), findsOneWidget);
      await tester.tap(find.byIcon(Icons.cancel_outlined));
      await tester.pumpAndSettle();

      expect(canceledId, 42);
    });

    testWidgets('cancel button is hidden without pipeline permission', (
      tester,
    ) async {
      const detailWithPipeline = MergeRequestDetail(
        title: 'Add feature',
        state: 'opened',
        sourceBranch: 'feature',
        targetBranch: 'main',
        iid: 1,
        webUrl: '',
        pipelines: [
          MergeRequestPipeline(
            id: 42,
            status: 'running',
            name: 'test-and-build',
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MergeRequestView(
              detail: const AsyncValue.ready(detailWithPipeline),
              url: '',
              onCancelPipeline: (_) async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Pipelines (1)'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.cancel_outlined), findsNothing);
    });

    testWidgets('cancel failure is shown inline', (tester) async {
      const detailWithPipeline = MergeRequestDetail(
        title: 'Add feature',
        state: 'opened',
        sourceBranch: 'feature',
        targetBranch: 'main',
        iid: 1,
        webUrl: '',
        pipelines: [
          MergeRequestPipeline(
            id: 42,
            canCancel: true,
            status: 'running',
            name: 'test-and-build',
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MergeRequestView(
              detail: const AsyncValue.ready(detailWithPipeline),
              url: '',
              onCancelPipeline: (_) async => throw Exception('cancel failed'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Pipelines (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.cancel_outlined));
      await tester.pumpAndSettle();

      expect(find.textContaining('cancel failed'), findsOneWidget);
    });

    testWidgets('switches to empty pipelines tab', (tester) async {
      await tester.pumpWidget(wrap(const AsyncValue.ready(detail)));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Pipelines (0)'));
      await tester.pumpAndSettle();

      expect(find.text('No pipelines yet.'), findsOneWidget);
    });

    testWidgets('hides action buttons when no callback is given', (
      tester,
    ) async {
      await tester.pumpWidget(wrap(const AsyncValue.ready(detail)));
      await tester.pumpAndSettle();

      expect(find.text('Merge'), findsNothing);
      expect(find.text('Close merge request'), findsNothing);
    });

    testWidgets('renders system comment HTML as markdown', (tester) async {
      await tester.pumpWidget(wrap(const AsyncValue.ready(detail)));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Comments (2)'));
      await tester.pumpAndSettle();

      expect(find.text('added 1 commit'), findsOneWidget);
      expect(find.text('126cdcc5 - refactor: remove token'), findsOneWidget);
      expect(find.text('Compare with previous version'), findsOneWidget);
      expect(find.text('<ul>'), findsNothing);
    });

    testWidgets('calls onJobTap when a job row is tapped', (tester) async {
      MergeRequestPipelineJob? tappedJob;

      const detailWithPipeline = MergeRequestDetail(
        title: 'Add feature',
        description: '## Summary',
        state: 'opened',
        sourceBranch: 'feature',
        targetBranch: 'main',
        iid: 1,
        webUrl: '',
        pipelines: [
          MergeRequestPipeline(
            id: 42,
            status: 'running',
            name: 'test-and-build',
          ),
        ],
      );

      Future<List<MergeRequestPipelineJob>> onLoadJobs(_) async => const [
        MergeRequestPipelineJob(
          id: 1,
          name: 'cargo test',
          status: 'running',
          stage: 'test',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MergeRequestView(
              detail: const AsyncValue.ready(detailWithPipeline),
              url: '',
              onLoadJobs: onLoadJobs,
              onJobTap: (job) => tappedJob = job,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Pipelines (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('test-and-build'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('cargo test'));
      await tester.pump();

      expect(tappedJob, isNotNull);
      expect(tappedJob!.id, 1);
      expect(tappedJob!.name, 'cargo test');
    });

    testWidgets('job row falls back to onLinkTap when onJobTap is null', (
      tester,
    ) async {
      String? openedUrl;

      const detailWithPipeline = MergeRequestDetail(
        title: 'Add feature',
        description: '## Summary',
        state: 'opened',
        sourceBranch: 'feature',
        targetBranch: 'main',
        iid: 1,
        webUrl: '',
        pipelines: [
          MergeRequestPipeline(
            id: 42,
            status: 'running',
            name: 'test-and-build',
          ),
        ],
      );

      Future<List<MergeRequestPipelineJob>> onLoadJobs(_) async => const [
        MergeRequestPipelineJob(
          id: 1,
          name: 'cargo test',
          status: 'running',
          stage: 'test',
          webUrl: 'https://gitlab.com/-/jobs/1',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MergeRequestView(
              detail: const AsyncValue.ready(detailWithPipeline),
              url: '',
              onLoadJobs: onLoadJobs,
              onLinkTap: (url) => openedUrl = url,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Pipelines (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('test-and-build'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('cargo test'));
      await tester.pump();

      expect(openedUrl, 'https://gitlab.com/-/jobs/1');
    });
  });
}
