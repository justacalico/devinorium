import 'package:devinorium_frontend/utils/transcript_insertion.dart';
import 'package:flutter_test/flutter_test.dart';

VoiceDraftSnapshot draft(
  String text, {
  int start = 0,
  int end = 0,
  String ownerKey = 'thread',
}) => VoiceDraftSnapshot(
  ownerKey: ownerKey,
  text: text,
  selection: (start: start, end: end),
);

void main() {
  group('resolveTranscriptCommit', () {
    test('inserts English speech at the end with one word boundary', () {
      final captured = draft('Hello', start: 5, end: 5);
      final result = resolveTranscriptCommit(captured, captured, 'world', 'en');

      expect(result, isA<TranscriptCommit>());
      expect((result as TranscriptCommit).text, 'Hello world');
      expect(result.selection.start, 11);
    });

    test('keeps CJK text spaceless', () {
      final captured = draft('你好', start: 2, end: 2);
      final result = resolveTranscriptCommit(captured, captured, '世界', 'zh');

      expect((result as TranscriptCommit).text, '你好世界');
    });

    test('spaces word-separated scripts in automatic language mode', () {
      final captured = draft('مرحبا', start: 5, end: 5);
      final result = resolveTranscriptCommit(
        captured,
        captured,
        'كيف حالك',
        'auto',
      );

      expect((result as TranscriptCommit).text, 'مرحبا كيف حالك');
    });

    test('does not insert a space before punctuation', () {
      final captured = draft('Hello', start: 5, end: 5);
      final result = resolveTranscriptCommit(captured, captured, '.', 'en');

      expect((result as TranscriptCommit).text, 'Hello.');
    });

    test('keeps text inserted at the original caret while recording', () {
      final captured = draft('hello world', start: 6, end: 6);
      final current = draft('hello [cite] world');
      final result = resolveTranscriptCommit(
        captured,
        current,
        'new text',
        'en-US',
      );

      expect((result as TranscriptCommit).text, 'hello [cite] new text world');
      expect(result.selection, (start: 0, end: 0));
    });

    test('keeps text inserted at the start of the original selection', () {
      final captured = draft('hello world', start: 6, end: 11);
      final current = draft('hello [cite]world');
      final result = resolveTranscriptCommit(
        captured,
        current,
        'new text',
        'en-US',
      );

      expect((result as TranscriptCommit).text, 'hello [cite]world new text');
    });

    test('select all at recording start appends instead of replacing', () {
      const text = 'first dictation. second dictation.';
      final captured = draft(text, start: 0, end: text.length);
      final result = resolveTranscriptCommit(
        captured,
        captured,
        'third dictation',
        'en-US',
      );

      expect(result, isA<TranscriptCommit>());
      final commit = result as TranscriptCommit;
      expect(commit.text, contains(text));
      expect(commit.text, contains('third dictation'));
      expect(commit.selection.start, greaterThan(text.length));
    });

    test('keeps a paste selection together for a following paste edit', () {
      final captured = draft('hello world', start: 6, end: 6);
      final current = draft('hello world', start: 2, end: 8);
      final result = resolveTranscriptCommit(
        captured,
        current,
        'new text',
        'en-US',
        pasteEdit: true,
      );

      expect(result, isA<TranscriptCommit>());
      final commit = result as TranscriptCommit;
      expect(commit.selection.start, 2);
      expect(commit.selection.end, greaterThan(commit.selection.start));
      expect(commit.text, contains('new text'));
    });

    test('reports a stale draft when the owner changes', () {
      final captured = draft('hello', ownerKey: 'one');
      final current = draft('hello', ownerKey: 'two');
      final result = resolveTranscriptCommit(captured, current, 'world', 'en');

      expect(result, isA<TranscriptCommitStale>());
    });

    test('reports empty speech separately', () {
      final captured = draft('hello');
      final result = resolveTranscriptCommit(captured, captured, '   ', 'en');

      expect(result, isA<TranscriptCommitEmpty>());
    });

    test('does not split surrogate pairs while rebasing edits', () {
      final captured = draft('hello 😀 world', start: 6, end: 6);
      final current = draft('hello x😀 world');
      final result = resolveTranscriptCommit(
        captured,
        current,
        'new text',
        'en-US',
      );

      expect(result, isA<TranscriptCommit>());
      expect((result as TranscriptCommit).text, contains('😀'));
    });
  });
}
