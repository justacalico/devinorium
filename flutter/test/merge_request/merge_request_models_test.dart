import 'package:devinorium_frontend/merge_request/merge_request_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MergeRequestPipeline', () {
    test('parses from JSON', () {
      final pipeline = MergeRequestPipeline.fromJson({
        'id': 7,
        'can_cancel': true,
        'status': 'failed',
        'name': 'lint-and-test',
        'web_url': 'https://gitlab.com/group/project/-/pipelines/7',
        'ref_name': 'feature',
        'created_at': '2026-01-01T00:00:00Z',
        'updated_at': '2026-01-02T00:00:00Z',
      });

      expect(pipeline.id, 7);
      expect(pipeline.canCancel, isTrue);
      expect(pipeline.status, 'failed');
      expect(pipeline.name, 'lint-and-test');
      expect(pipeline.webUrl, 'https://gitlab.com/group/project/-/pipelines/7');
      expect(pipeline.refName, 'feature');
      expect(pipeline.createdAt, '2026-01-01T00:00:00Z');
      expect(pipeline.updatedAt, '2026-01-02T00:00:00Z');
      expect(pipeline.isPresent, isTrue);
    });

    test('treats empty status as not present', () {
      final pipeline = MergeRequestPipeline.fromJson({});

      expect(pipeline.status, '');
      expect(pipeline.canCancel, isFalse);
      expect(pipeline.isPresent, isFalse);
    });

    test('treats unfinished statuses as active', () {
      for (final status in ['running', 'PENDING', 'created', 'scheduled']) {
        expect(
          MergeRequestPipeline(status: status).isActive,
          isTrue,
          reason: status,
        );
      }
      for (final status in ['success', 'failed', 'canceled', '']) {
        expect(
          MergeRequestPipeline(status: status).isActive,
          isFalse,
          reason: status,
        );
      }
    });
  });

  group('MergeRequestPipelineJob', () {
    test('parses from JSON', () {
      final job = MergeRequestPipelineJob.fromJson({
        'id': 101,
        'name': 'cargo test',
        'status': 'running',
        'stage': 'test',
        'web_url': 'https://gitlab.com/-/jobs/101',
        'started_at': '2026-01-01T00:00:00Z',
        'finished_at': '2026-01-01T00:01:00Z',
        'duration': 60.5,
      });

      expect(job.id, 101);
      expect(job.name, 'cargo test');
      expect(job.status, 'running');
      expect(job.stage, 'test');
      expect(job.webUrl, 'https://gitlab.com/-/jobs/101');
      expect(job.startedAt, '2026-01-01T00:00:00Z');
      expect(job.finishedAt, '2026-01-01T00:01:00Z');
      expect(job.duration, 60.5);
      expect(job.isPresent, isTrue);
    });

    test('uses defaults for missing fields', () {
      final job = MergeRequestPipelineJob.fromJson({'name': 'build'});

      expect(job.id, 0);
      expect(job.name, 'build');
      expect(job.status, '');
      expect(job.isPresent, isTrue);
    });
  });

  group('MergeRequestDetail', () {
    MergeRequestDetail detail({
      String state = 'opened',
      bool draft = false,
      bool hasConflicts = false,
      bool hasMergePermission = true,
    }) => MergeRequestDetail(
      title: 'MR',
      state: state,
      sourceBranch: 'feature',
      targetBranch: 'main',
      iid: 1,
      webUrl: '',
      draft: draft,
      hasConflicts: hasConflicts,
      hasMergePermission: hasMergePermission,
    );

    test('maps state to flags', () {
      expect(detail().isOpen, isTrue);
      expect(detail(state: 'open').isOpen, isTrue);
      expect(detail().isClosed, isFalse);
      expect(detail(state: 'closed').isClosed, isTrue);
      expect(detail(state: 'merged').isMerged, isTrue);
    });

    test('blocks merging for drafts, conflicts and non-open states', () {
      expect(detail().canMerge, isTrue);
      expect(detail(draft: true).canMerge, isFalse);
      expect(detail(hasConflicts: true).canMerge, isFalse);
      expect(detail(hasMergePermission: false).canMerge, isFalse);
      expect(detail(state: 'closed').canMerge, isFalse);
    });
  });

  group('MergeRequestChange', () {
    test('detects binary image diffs', () {
      const change = MergeRequestChange(
        oldPath: 'icons/app.png',
        newPath: 'icons/app.png',
        diff: 'Binary files a/icons/app.png and b/icons/app.png differ',
      );

      expect(change.isBinary, isTrue);
      expect(change.isBinaryImage, isTrue);
    });

    test('detects a new image file', () {
      const change = MergeRequestChange(
        oldPath: 'icons/app.png',
        newPath: 'icons/app.png',
        diff: 'Binary files /dev/null and b/icons/app.png differ',
        newFile: true,
      );

      expect(change.isBinary, isTrue);
      expect(change.isBinaryImage, isTrue);
    });

    test('text diffs are not binary', () {
      const change = MergeRequestChange(
        oldPath: 'a.txt',
        newPath: 'a.txt',
        diff: '@@ -1 +1 @@\n-old\n+new',
      );

      expect(change.isBinary, isFalse);
      expect(change.isBinaryImage, isFalse);
    });

    test('binary diffs of unsupported extensions are not images', () {
      const change = MergeRequestChange(
        oldPath: 'bundle.zip',
        newPath: 'bundle.zip',
        diff: 'Binary files a/bundle.zip and b/bundle.zip differ',
      );

      expect(change.isBinary, isTrue);
      expect(change.isBinaryImage, isFalse);
    });

    test('image extension matching is case-insensitive', () {
      const change = MergeRequestChange(
        oldPath: 'icons/Logo.PNG',
        newPath: 'icons/Logo.PNG',
        diff: 'Binary files a/icons/Logo.PNG and b/icons/Logo.PNG differ',
      );

      expect(change.isBinaryImage, isTrue);
    });

    test('falls back to the old path when the new path is empty', () {
      const change = MergeRequestChange(
        oldPath: 'icons/gone.png',
        newPath: '',
        diff: 'Binary files a/icons/gone.png and /dev/null differ',
        deletedFile: true,
      );

      expect(change.displayPath, 'icons/gone.png');
      expect(change.isBinaryImage, isTrue);
    });
  });

  group('MergeRequestAction', () {
    test('uses the wire names the backend expects', () {
      expect(MergeRequestAction.close.wire, 'close');
      expect(MergeRequestAction.reopen.wire, 'reopen');
      expect(MergeRequestAction.merge.wire, 'merge');
      expect(
        MergeRequestAction.mergeWhenPipelineSucceeds.wire,
        'merge_when_pipeline_succeeds',
      );
      expect(MergeRequestAction.cancelAutoMerge.wire, 'cancel_auto_merge');
    });
  });
}
