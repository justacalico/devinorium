import 'dart:convert';

import 'package:devinorium_frontend/api/api_client.dart';
import 'package:devinorium_frontend/api/api_service.dart';
import 'package:devinorium_frontend/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(int status, Object body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

ApiService _serviceFor(MockClient mock) =>
    ApiService(client: ApiClient.withClient(mock));

void main() {
  test('WorktreeCleanupSettings round-trips and validates bounds', () {
    const settings = WorktreeCleanupSettings(
      mergeEnabled: false,
      mergeGraceDays: 2,
      idleEnabled: false,
      idleDays: 20,
      diskEnabled: true,
      diskThresholdPercent: 95,
      diskTargetPercent: 75,
    );
    final decoded = WorktreeCleanupSettings.fromJson(settings.toJson());
    expect(decoded, settings);
    expect(settings.validate(), isNull);
    expect(
      settings.copyWith(mergeGraceDays: 31).validate(),
      contains('merge grace'),
    );
    expect(settings.copyWith(idleDays: 0).validate(), contains('idle period'));
    expect(
      settings.copyWith(diskTargetPercent: 95).validate(),
      contains('disk target'),
    );
    expect(
      settings.copyWith(diskTargetPercent: 0).validate(),
      contains('disk target'),
    );
    expect(
      settings.copyWith(diskTargetPercent: 100).validate(),
      contains('disk target'),
    );
  });

  test('Thread parses cleanup state with backwards-compatible defaults', () {
    final thread = Thread.fromJson({
      'id': 't1',
      'title': 'thread',
      'project_id': 1,
      'model': '',
      'permission_mode': 'normal',
      'created_at': '',
      'updated_at': '',
      'worktree_path': '/repo/wt',
      'worktree_state': 'deleted',
      'worktree_deleted_at': '2026-01-01T00:00:00Z',
      'worktree_cleanup_warning': 'dirty',
    });
    expect(thread.worktreeState, 'deleted');
    expect(thread.worktreeDeletedAt, '2026-01-01T00:00:00Z');
    expect(thread.worktreeCleanupWarning, 'dirty');

    final oldServerThread = Thread.fromJson({
      'id': 't2',
      'title': 'thread',
      'project_id': 1,
      'model': '',
      'permission_mode': 'normal',
      'created_at': '',
      'updated_at': '',
    });
    expect(oldServerThread.worktreeState, 'active');
    expect(oldServerThread.worktreeDeletedAt, isNull);
    expect(oldServerThread.worktreeCleanupWarning, isNull);
  });

  test('cleanup settings API sends snake-case JSON', () async {
    final mock = MockClient((req) async {
      expect(req.method, 'PUT');
      expect(req.url.path, '/api/settings/worktree-cleanup');
      final body = jsonDecode(req.body);
      expect(body['merge_enabled'], isFalse);
      expect(body['merge_grace_days'], 3);
      expect(body['idle_enabled'], isTrue);
      expect(body['idle_days'], 14);
      expect(body['disk_threshold_percent'], 95);
      expect(body['disk_target_percent'], 80);
      return _json(200, body);
    });
    final saved = await _serviceFor(mock).setWorktreeCleanupSettings(
      const WorktreeCleanupSettings(
        mergeEnabled: false,
        mergeGraceDays: 3,
        idleDays: 14,
        diskThresholdPercent: 95,
      ),
    );
    expect(saved.mergeGraceDays, 3);
    expect(saved.diskThresholdPercent, 95);
  });

  test(
    'deleteThreadWorktree sends the force query and parses the thread',
    () async {
      final mock = MockClient((req) async {
        expect(req.method, 'DELETE');
        expect(req.url.path, '/api/threads/t1/worktree');
        expect(req.url.queryParameters['force'], 'true');
        return _json(200, {
          'id': 't1',
          'title': 'thread',
          'project_id': 1,
          'model': '',
          'permission_mode': 'normal',
          'created_at': '',
          'updated_at': '',
          'worktree_state': 'deleted',
          'worktree_deleted_at': '2026-01-01T00:00:00Z',
        });
      });
      final thread = await _serviceFor(
        mock,
      ).deleteThreadWorktree('t1', force: true);
      expect(thread.worktreeState, 'deleted');
      expect(thread.worktreeDeletedAt, isNotNull);
    },
  );
}
