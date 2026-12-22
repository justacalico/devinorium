import 'package:devinorium_frontend/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Message truncation fields', () {
    test('parses turn, seq and truncation fields', () {
      final m = Message.fromJson({
        'id': 1,
        'role': 'assistant',
        'content': 'hello',
        'turn_id': 5,
        'seq': 12,
        'truncated': true,
        'total_chars': 1000,
        'truncated_at': 200,
      });
      expect(m.turnId, 5);
      expect(m.seq, 12);
      expect(m.truncated, isTrue);
      expect(m.totalChars, 1000);
      expect(m.truncatedAt, 200);
    });

    test('parses client_message_id', () {
      final m = Message.fromJson({
        'id': 1,
        'role': 'user',
        'content': 'hello',
        'client_message_id': 'cm-123',
      });
      expect(m.clientMessageId, 'cm-123');
    });

    test('clientMessageId affects equality, hashCode and copyWith', () {
      final a = Message(role: 'user', content: 'hi', clientMessageId: 'cm-1');
      final b = Message(role: 'user', content: 'hi', clientMessageId: 'cm-2');
      expect(a, isNot(b));
      expect(a.copyWith(clientMessageId: 'cm-2'), b);
      expect(a.hashCode, isNot(b.hashCode));
    });

    test('defaults truncated to false and others to null', () {
      final m = Message.fromJson({'role': 'user', 'content': 'hi'});
      expect(m.truncated, isFalse);
      expect(m.turnId, isNull);
      expect(m.seq, isNull);
      expect(m.totalChars, isNull);
      expect(m.truncatedAt, isNull);
    });

    test('copyWith updates truncation fields', () {
      final m = Message(
        role: 'assistant',
        content: 'hi',
        turnId: 1,
        seq: 2,
        truncated: true,
        totalChars: 100,
      );
      final updated = m.copyWith(
        content: 'full',
        truncated: false,
        totalChars: 200,
      );
      expect(updated.content, 'full');
      expect(updated.truncated, isFalse);
      expect(updated.totalChars, 200);
      expect(updated.turnId, 1);
      expect(updated.seq, 2);
    });

    test('equality and hashCode include truncation fields', () {
      final a = Message(
        id: 1,
        role: 'assistant',
        content: 'hi',
        truncated: true,
        totalChars: 100,
      );
      final b = Message(
        id: 1,
        role: 'assistant',
        content: 'hi',
        truncated: true,
        totalChars: 100,
      );
      final c = Message(
        id: 1,
        role: 'assistant',
        content: 'hi',
        truncated: false,
        totalChars: 100,
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a == c, isFalse);
    });

    test('partsDigest matches listDigest and detects list changes', () {
      final parts = [
        MessagePart.text(content: 'a'),
        MessagePart.thinking(content: 'b'),
      ];
      final a = Message(role: 'assistant', content: '', parts: parts);
      expect(a.partsDigest, listDigest(parts));

      final b = Message(
        role: 'assistant',
        content: '',
        parts: [
          ...parts,
          MessagePart.text(content: 'c'),
        ],
      );
      expect(a.partsDigest, isNot(b.partsDigest));
      expect(a, isNot(b));
    });

    test('precomputed partsDigest avoids recomputing the list hash', () {
      final parts = [MessagePart.text(content: 'x' * 1000)];
      final a = Message(role: 'assistant', content: '', parts: parts);
      final b = Message(
        role: 'assistant',
        content: '',
        parts: parts,
        partsDigest: a.partsDigest,
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(b.partsDigest, a.partsDigest);
    });
  });

  group('MessagePage', () {
    test('parses turn-windowed response', () {
      final page = MessagePage.fromJson({
        'messages': [
          {'id': 1, 'role': 'user', 'content': 'hello'},
        ],
        'total': 10,
        'turn_limit': 50,
        'raw_count': 1,
        'before_cursor': 'c1',
        'has_more': true,
      });
      expect(page.messages, hasLength(1));
      expect(page.total, 10);
      expect(page.turnLimit, 50);
      expect(page.rawCount, 1);
      expect(page.beforeCursor, 'c1');
      expect(page.hasMore, isTrue);
    });

    test('defaults missing fields to safe values', () {
      final page = MessagePage.fromJson({'messages': []});
      expect(page.messages, isEmpty);
      expect(page.total, 0);
      expect(page.turnLimit, isNull);
      expect(page.rawCount, isNull);
      expect(page.beforeCursor, isNull);
      expect(page.hasMore, isNull);
    });

    test('copyWith updates page fields', () {
      const page = MessagePage(messages: [], total: 0);
      final updated = page.copyWith(
        messages: [Message(role: 'user', content: 'hi')],
        total: 1,
        beforeCursor: 'c1',
        hasMore: false,
      );
      expect(updated.messages, hasLength(1));
      expect(updated.total, 1);
      expect(updated.beforeCursor, 'c1');
      expect(updated.hasMore, isFalse);
    });

    test('equality and hashCode compare messages and pagination fields', () {
      final a = MessagePage.fromJson({
        'messages': [
          {'id': 1, 'role': 'user', 'content': 'hello'},
        ],
        'total': 1,
        'turn_limit': 50,
      });
      final b = MessagePage.fromJson({
        'messages': [
          {'id': 1, 'role': 'user', 'content': 'hello'},
        ],
        'total': 1,
        'turn_limit': 50,
      });
      final c = MessagePage.fromJson({
        'messages': [
          {'id': 1, 'role': 'user', 'content': 'hello'},
        ],
        'total': 1,
        'turn_limit': 25,
      });
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a == c, isFalse);
    });
  });

  group('Attachment', () {
    test('fromJson parses mime and index', () {
      final a = Attachment.fromJson({
        'filename': 'shot.png',
        'size': 11,
        'mime': 'image/png',
        'index': 0,
      });
      expect(a.filename, 'shot.png');
      expect(a.mime, 'image/png');
      expect(a.index, 0);
      expect(a.isImage, isTrue);
      expect(a.isPathRef, isFalse);
      expect(a.isThreadRef, isFalse);
    });

    test('refs have no index and are not images', () {
      final path = Attachment.fromJson({
        'filename': 'src/main.rs',
        'size': 0,
        'mime': 'application/x-devinorium-path',
        'kind': 'path',
        'is_dir': false,
      });
      expect(path.isPathRef, isTrue);
      expect(path.index, isNull);
      expect(path.isImage, isFalse);
    });

    test('isImageMime excludes svg and non-images', () {
      expect(isImageMime('image/png'), isTrue);
      expect(isImageMime('image/jpeg'), isTrue);
      expect(isImageMime('image/gif'), isTrue);
      expect(isImageMime('image/svg+xml'), isFalse);
      expect(isImageMime('text/plain'), isFalse);
      expect(isImageMime(''), isFalse);
    });

    test('isImageMime accepts aliases and parameters', () {
      expect(isImageMime('IMAGE/PNG'), isTrue);
      expect(isImageMime('image/apng'), isTrue);
      expect(isImageMime('image/x-png'), isTrue);
      expect(isImageMime('image/jpg'), isTrue);
      expect(isImageMime('image/png; charset=binary'), isTrue);
      expect(isImageMime('image/svg+xml; charset=utf-8'), isFalse);
    });
  });

  group('tool output deltas', () {
    test('parses delta wire fields', () {
      final tool = ToolCallData.fromJson({
        'id': 'cmd',
        'title': 'Run',
        'kind': 'execute',
        'status': 'in_progress',
        'output_delta': 'line\n',
        'output_truncated': true,
      });
      expect(tool.outputDelta, 'line\n');
      expect(tool.outputTruncated, isTrue);
    });

    test('mergeToolOutputDelta appends and preserves omitted metadata', () {
      final existing = ToolCallData(
        id: 'cmd',
        title: 'Run',
        kind: 'execute',
        status: 'in_progress',
        command: 'make test',
        output: 'first\n',
        changedFiles: ['a.dart'],
      );
      final update = ToolCallData(
        id: 'cmd',
        title: 'Run',
        kind: 'execute',
        status: 'in_progress',
        outputDelta: 'second\n',
      );
      final merged = mergeToolOutputDelta(existing, update);
      expect(merged.output, 'first\nsecond\n');
      expect(merged.command, 'make test');
      expect(merged.changedFiles, ['a.dart']);
      expect(merged.outputDelta, isNull);
    });

    test('mergeToolOutputDelta keeps only the bounded tail', () {
      final existing = ToolCallData(
        id: 'cmd',
        title: 'Run',
        kind: 'execute',
        status: 'in_progress',
        output: 'a' * (toolOutputTailChars - 1),
      );
      final update = existing.copyWith(outputDelta: 'bc');
      final merged = mergeToolOutputDelta(existing, update);
      expect(merged.output!.length, toolOutputTailChars);
      expect(merged.outputTruncated, isTrue);
      expect(merged.output!.endsWith('bc'), isTrue);
    });

    test('toolOutputTail does not split a surrogate pair', () {
      final tail = toolOutputTail('a😀bc', 3);
      expect(tail, 'bc');
    });
  });
}
