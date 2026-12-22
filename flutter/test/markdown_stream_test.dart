import 'package:devinorium_frontend/utils/markdown_stream.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('splits completed blocks at blank lines', () {
    final split = splitMarkdownStreamBlocks('one\n\ntwo\n\nthree');
    expect(split.stableBlocks, ['one\n\n', 'two\n\n']);
    expect(split.tail, 'three');
  });

  test('does not split inside a fenced code block', () {
    final split = splitMarkdownStreamBlocks(
      'before\n\n```dart\nfinal x = 1;\n\nfinal y = 2;\n```\n\ntail',
    );
    expect(split.stableBlocks, [
      'before\n\n',
      '```dart\nfinal x = 1;\n\nfinal y = 2;\n```\n\n',
    ]);
    expect(split.tail, 'tail');
  });

  test('incremental updates scan only appended text and preserve blocks', () {
    final splitter = MarkdownStreamSplitter();
    var split = splitter.update('# Title');
    expect(split.stableBlocks, isEmpty);
    expect(split.tail, '# Title');

    split = splitter.update('# Title\n\nfirst para');
    expect(split.stableBlocks, ['# Title\n\n']);
    expect(split.tail, 'first para');

    final stable = split.stableBlocks;
    split = splitter.update('# Title\n\nfirst para\n\nsecond');
    expect(identical(stable, split.stableBlocks), isTrue);
    expect(split.stableBlocks, ['# Title\n\n', 'first para\n\n']);
    expect(split.tail, 'second');
  });

  test('a replacement resets the split state', () {
    final splitter = MarkdownStreamSplitter();
    splitter.update('abcdef\n\nold tail');
    final split = splitter.update('xyz');
    expect(split.stableBlocks, isEmpty);
    expect(split.tail, 'xyz');
  });

  test('tilde fences are honored', () {
    final split = splitMarkdownStreamBlocks('~~~\n\ninside\n~~~\n\ndone\n\n');
    expect(split.stableBlocks, ['~~~\n\ninside\n~~~\n\n', 'done\n\n']);
    expect(split.tail, '');
  });

  testWidgets('stable markdown blocks are built only once', (tester) async {
    final splitter = MarkdownStreamSplitter();
    final built = <String>[];
    Widget builder(String text) {
      built.add(text);
      return Text(text, textDirection: TextDirection.ltr);
    }

    var split = splitter.update('first\n\ntail');
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: IncrementalMarkdownBlocks(split: split, builder: builder),
      ),
    );
    expect(built, ['first\n\n', 'tail']);

    split = splitter.update('first\n\ntail more');
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: IncrementalMarkdownBlocks(split: split, builder: builder),
      ),
    );
    expect(built, ['first\n\n', 'tail', 'tail more']);

    split = splitter.update('first\n\ntail more\n\nsecond');
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: IncrementalMarkdownBlocks(split: split, builder: builder),
      ),
    );
    expect(built, [
      'first\n\n',
      'tail',
      'tail more',
      'tail more\n\n',
      'second',
    ]);
  });

  testWidgets('changing the cache key rebuilds stable blocks', (tester) async {
    final split = splitMarkdownStreamBlocks('first\n\ntail');
    final built = <String>[];
    Widget builder(String text) {
      built.add(text);
      return Text(text, textDirection: TextDirection.ltr);
    }

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: IncrementalMarkdownBlocks(
          split: split,
          builder: builder,
          cacheKey: 1,
        ),
      ),
    );
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: IncrementalMarkdownBlocks(
          split: split,
          builder: builder,
          cacheKey: 2,
        ),
      ),
    );
    expect(built.where((text) => text == 'first\n\n'), hasLength(2));
  });
}
