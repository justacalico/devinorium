import 'dart:async';

import 'package:devinorium_frontend/models/link_metadata.dart';
import 'package:devinorium_frontend/state/app_state.dart';
import 'package:devinorium_frontend/utils/enriched_autolink_syntax.dart';
import 'package:devinorium_frontend/utils/link_favicon.dart';
import 'package:devinorium_frontend/utils/link_metadata_cache.dart';
import 'package:devinorium_frontend/views/thread/external_link_icon.dart';
import 'package:devinorium_frontend/views/thread/link_metadata_refresh.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown/markdown.dart' as markdown;
import 'package:provider/provider.dart';

void main() {
  final cache = LinkMetadataCache.instance;

  tearDown(cache.clear);

  Future<void> seedTitle(String url, String title) async {
    cache.ensure(url, (_) async => LinkMetadata(title: title));
    await pumpEventQueue();
  }

  List<markdown.Node> parse(String source) {
    final document = markdown.Document(
      extensionSet: enrichedLinkExtensionSet(
        cache: cache,
        loader: (_) async => const LinkMetadata(),
      ),
      encodeHtml: false,
    );
    return document.parseInline(source);
  }

  test('bare URL uses the fetched page title after metadata arrives', () async {
    const url = 'https://example.com/docs';
    await seedTitle(url, 'Example documentation');

    final nodes = parse('Read $url');

    final anchor = nodes.whereType<markdown.Element>().firstWhere(
      (element) => element.tag == 'a',
    );
    final icon = anchor.children!.first as markdown.Element;
    expect(icon.tag, 'external_link_icon');
    expect(icon.attributes['href'], url);
    expect(anchor.attributes['href'], url);
    expect(anchor.textContent, 'Example documentation');
  });

  test('explicit markdown links keep their written label', () {
    final nodes = parse('[keep this label](https://example.com/docs)');

    final anchor =
        nodes.singleWhere((node) => node is markdown.Element && node.tag == 'a')
            as markdown.Element;
    final icon = anchor.children!.first as markdown.Element;
    expect(icon.tag, 'external_link_icon');
    expect(anchor.textContent, 'keep this label');
  });

  test('markdown links whose label is the URL use the fetched title', () async {
    const url = 'https://example.com/reference';
    await seedTitle(url, 'Referenced documentation');

    final nodes = parse('[$url]($url)');

    final anchor =
        nodes.singleWhere((node) => node is markdown.Element && node.tag == 'a')
            as markdown.Element;
    expect(anchor.textContent, 'Referenced documentation');
    expect(
      (anchor.children!.first as markdown.Element).tag,
      'external_link_icon',
    );
  });

  test('angle bracket autolinks use the fetched title', () async {
    const url = 'https://example.com/angle';
    await seedTitle(url, 'Angle documentation');

    final nodes = parse('Read <$url>');

    final anchor =
        nodes.singleWhere((node) => node is markdown.Element && node.tag == 'a')
            as markdown.Element;
    expect(anchor.textContent, 'Angle documentation');
    expect(
      (anchor.children!.first as markdown.Element).tag,
      'external_link_icon',
    );
  });

  test('reference links keep their label and gain an icon', () {
    final document = markdown.Document(
      extensionSet: enrichedLinkExtensionSet(
        cache: cache,
        loader: (_) async => const LinkMetadata(),
      ),
      encodeHtml: false,
    );

    final blocks = document.parseLines([
      'Read [the reference][ref].',
      '',
      '[ref]: https://example.com/reference',
    ]);

    final paragraph = blocks.single as markdown.Element;
    final anchor =
        paragraph.children!.singleWhere(
              (node) => node is markdown.Element && node.tag == 'a',
            )
            as markdown.Element;
    expect(anchor.textContent, 'the reference');
    expect(
      (anchor.children!.first as markdown.Element).tag,
      'external_link_icon',
    );
  });

  test('trailing punctuation stays outside the enriched URL', () async {
    const url = 'https://example.com/docs';
    await seedTitle(url, 'Example documentation');

    final nodes = parse('Read $url.');

    final anchor = nodes.whereType<markdown.Element>().firstWhere(
      (element) => element.tag == 'a',
    );
    expect(anchor.attributes['href'], url);
    expect(nodes.last.textContent, '.');
  });

  test('disguised or unsafe titles are not used as labels', () {
    expect(displayTitle('https://login.example.com'), isNull);
    expect(displayTitle('example.com'), isNull);
    expect(displayTitle('one/two'), isNull);
    expect(displayTitle('docs: reference'), isNull);
    expect(displayTitle('hidden\u200djoiner'), isNull);
    expect(displayTitle('normal page title'), 'normal page title');
    expect(displayTitle('version 1.2 notes'), 'version 1.2 notes');
  });

  test('angle autolink destinations preserve existing escapes', () {
    expect(
      normalizeAutolinkDestination('https://example.com/a%20b c'),
      'https://example.com/a%20b%20c',
    );
  });

  test('favicon service matches the public-host rules', () {
    expect(
      faviconUrlForOrigin('https://github.com/pingcap/t3code'),
      'https://t2.gstatic.com/faviconV2?client=SOCIAL&type=FAVICON&fallback_opts=TYPE,SIZE,URL&nfrp=2&url=http%3A%2F%2Fgithub.com&size=32',
    );
    expect(faviconUrlForOrigin('http://localhost:8080'), isNull);
    expect(faviconUrlForOrigin('https://10.0.0.4/internal'), isNull);
    expect(faviconUrlForOrigin('https://example.internal/page'), isNull);
  });

  test('metadata loader is called once for repeated links', () async {
    var calls = 0;
    cache.ensure('https://example.com/a', (_) async {
      calls++;
      return const LinkMetadata(title: 'A');
    });
    cache.ensure('https://example.com/a', (_) async {
      calls++;
      return const LinkMetadata(title: 'A');
    });
    await pumpEventQueue();

    expect(calls, 1);
    expect(cache.peek('https://example.com/a')?.title, 'A');
  });

  testWidgets('seeded bare link renders the page title', (tester) async {
    const url = 'https://seeded.com/docs';
    final seeded = Completer<LinkMetadata>()
      ..complete(const LinkMetadata(title: 'Seeded documentation'));
    cache.ensure(url, (_) => seeded.future);
    await tester.pump();
    expect(cache.peek(url)?.title, 'Seeded documentation');
    final state = AppState.test();
    addTearDown(state.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: ChangeNotifierProvider<AppState>.value(
          value: state,
          child: Scaffold(
            body: MarkdownBody(
              data: 'Read $url',
              extensionSet: enrichedLinkExtensionSet(
                cache: cache,
                loader: (_) async => const LinkMetadata(),
              ),
              builders: {'external_link_icon': ExternalLinkIconBuilder()},
            ),
          ),
        ),
      ),
    );

    expect(find.byType(Image), findsOneWidget);
    expect(find.textContaining('Seeded documentation'), findsWidgets);
  });

  testWidgets(
    'rendered bare link changes to the page title and shows an icon',
    (tester) async {
      const url = 'https://example.com/docs';
      final state = AppState.test();
      addTearDown(state.dispose);

      Widget markdown(Key key) => MarkdownBody(
        key: key,
        data: 'Read $url',
        extensionSet: enrichedLinkExtensionSet(
          cache: cache,
          loader: (_) async =>
              const LinkMetadata(title: 'Example documentation'),
        ),
        builders: {'external_link_icon': ExternalLinkIconBuilder()},
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<AppState>.value(
            value: state,
            child: Scaffold(
              body: LinkMetadataRefresh(cache: cache, builder: markdown),
            ),
          ),
        ),
      );

      expect(find.textContaining(url), findsWidgets);

      await tester.pump();
      await tester.pump();

      expect(find.textContaining('Example documentation'), findsWidgets);
      expect(find.byType(Image), findsOneWidget);
      expect(find.byTooltip(url), findsOneWidget);
    },
  );

  test('mayContainExternalUrl detects likely URLs and skips plain text', () {
    expect(mayContainExternalUrl(''), isFalse);
    expect(mayContainExternalUrl('just plain markdown text'), isFalse);
    expect(mayContainExternalUrl('check https://example.com'), isTrue);
    expect(mayContainExternalUrl('check http://example.com'), isTrue);
    expect(mayContainExternalUrl('visit www.example.com'), isTrue);
    expect(mayContainExternalUrl('VISIT WWW.EXAMPLE.COM'), isTrue);
  });

  testWidgets('LinkMetadataRefresh ignores updates for unrelated URLs', (
    tester,
  ) async {
    const trackedUrl = 'https://tracked.example.com/page';
    const otherUrl = 'https://other.example.com/page';
    var builds = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: LinkMetadataRefresh(
          cache: cache,
          sourceText: 'Read $trackedUrl',
          builder: (key) {
            builds++;
            return Text('build-$builds', key: key);
          },
        ),
      ),
    );
    expect(builds, 1);

    cache.ensure(otherUrl, (_) async => const LinkMetadata(title: 'Other'));
    await tester.pump();
    await tester.pump();
    expect(builds, 1);

    cache.ensure(trackedUrl, (_) async => const LinkMetadata(title: 'Tracked'));
    await tester.pump();
    await tester.pump();
    expect(builds, 2);
  });
}
