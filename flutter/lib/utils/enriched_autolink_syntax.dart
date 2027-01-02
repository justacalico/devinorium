import 'dart:convert';

import 'package:markdown/markdown.dart' as markdown;

import 'link_metadata_cache.dart';

/// Fast check for whether [text] might contain an external HTTP(S) or `www.`
/// link so markdown blocks without links can skip link-metadata listeners.
bool mayContainExternalUrl(String text) {
  if (text.length < 4) return false;
  return text.contains('://') ||
      text.contains('www.') ||
      text.contains('WWW.') ||
      text.contains('HTTP') ||
      text.contains('Http');
}

markdown.ExtensionSet enrichedLinkExtensionSet({
  required LinkMetadataCache cache,
  required LinkMetadataLoader loader,
}) {
  final base = markdown.ExtensionSet.gitHubFlavored;
  return markdown.ExtensionSet(base.blockSyntaxes, [
    EnrichedLinkSyntax(cache: cache, loader: loader),
    EnrichedBracketAutolinkSyntax(cache: cache, loader: loader),
    EnrichedAutolinkSyntax(cache: cache, loader: loader),
    ...base.inlineSyntaxes.where(
      (syntax) => syntax is! markdown.AutolinkExtensionSyntax,
    ),
  ]);
}

class EnrichedLinkSyntax extends markdown.LinkSyntax {
  final LinkMetadataCache cache;
  final LinkMetadataLoader loader;

  EnrichedLinkSyntax({required this.cache, required this.loader});

  @override
  markdown.Node createNode(
    String destination,
    String? title, {
    required List<markdown.Node> Function() getChildren,
  }) {
    final node = super.createNode(destination, title, getChildren: getChildren);
    if (node is markdown.Element && node.tag == 'a') {
      enrichAnchor(node, cache, loader);
    }
    return node;
  }
}

class EnrichedBracketAutolinkSyntax extends markdown.AutolinkSyntax {
  final LinkMetadataCache cache;
  final LinkMetadataLoader loader;

  EnrichedBracketAutolinkSyntax({required this.cache, required this.loader});

  @override
  bool onMatch(markdown.InlineParser parser, Match match) {
    final url = match[1]!;
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return super.onMatch(parser, match);
    }
    final text = parser.encodeHtml ? escapeAutolinkHtml(url) : url;
    final destination = normalizeAutolinkDestination(url);
    final anchor = markdown.Element.text('a', text);
    anchor.attributes['href'] = parser.encodeHtml
        ? escapeAutolinkHtml(destination)
        : destination;
    enrichAnchor(anchor, cache, loader, replaceUrlLabel: true);
    parser.addNode(anchor);
    return true;
  }
}

class EnrichedAutolinkSyntax extends markdown.AutolinkExtensionSyntax {
  final LinkMetadataCache cache;
  final LinkMetadataLoader loader;

  EnrichedAutolinkSyntax({required this.cache, required this.loader});

  @override
  bool onMatch(markdown.InlineParser parser, Match match) {
    final raw = match.group(0)!;
    final lower = raw.toLowerCase();
    final bareHttp =
        lower.startsWith('http://') || lower.startsWith('https://');
    if (match[2] != null || (!bareHttp && !lower.startsWith('www.'))) {
      return super.onMatch(parser, match);
    }
    final consumeLength = _consumeLength(raw);
    if (consumeLength <= 0) return false;
    final text = raw.substring(0, consumeLength);
    final destination = lower.startsWith('www.') ? 'http://$text' : text;
    final href = Uri.encodeFull(destination);
    final anchor = markdown.Element.text('a', text)..attributes['href'] = href;
    enrichAnchor(anchor, cache, loader, replaceUrlLabel: true);
    parser.addNode(anchor);
    parser.consume(consumeLength);
    return true;
  }

  int _consumeLength(String text) {
    var excludedLength = 0;
    if (text.endsWith(')')) {
      final match = RegExp(r'(\(.*)?(\)+)$').firstMatch(text)!;
      if (match[1] == null) {
        excludedLength = match[2]!.length;
      } else {
        var parenCount = 0;
        for (var i = 0; i < text.length; i++) {
          final char = text.codeUnitAt(i);
          if (char == 40) {
            parenCount++;
          } else if (char == 41) {
            parenCount--;
          }
        }
        if (parenCount < 0) excludedLength = parenCount.abs();
      }
    } else if (text.endsWith(';')) {
      final match = RegExp(r'&[0-9a-z]+;$').firstMatch(text);
      if (match != null) excludedLength = match.group(0)!.length;
    }
    return text.length - excludedLength;
  }
}

String escapeAutolinkHtml(String text) => HtmlEscape(
  HtmlEscapeMode(escapeApos: true, escapeLtGt: true, escapeQuot: true),
).convert(text);

String normalizeAutolinkDestination(String destination) {
  final escaped = RegExp('%[0-9A-Fa-f]{2}');
  return destination.splitMapJoin(
    escaped,
    onMatch: (match) => match.group(0)!,
    onNonMatch: Uri.encodeFull,
  );
}

void enrichAnchor(
  markdown.Element anchor,
  LinkMetadataCache cache,
  LinkMetadataLoader loader, {
  bool replaceUrlLabel = false,
}) {
  final href = anchor.attributes['href'];
  if (href == null || !_isExternalUrl(href)) return;
  cache.ensure(href, loader);
  final children = anchor.children;
  if (children == null) return;
  final title = displayTitle(cache.peek(href)?.title);
  if ((replaceUrlLabel || anchor.textContent.trim() == href) && title != null) {
    children
      ..clear()
      ..add(markdown.Text(title));
  }
  final icon = markdown.Element.empty('external_link_icon')
    ..attributes['href'] = href;
  children.insert(0, icon);
}

bool _isExternalUrl(String href) {
  final uri = Uri.tryParse(href);
  return uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
}

final _disguisedTitle = RegExp(
  r'[/\\:\p{C}\p{Default_Ignorable_Code_Point}]|\S\.\p{L}',
  unicode: true,
);

String? displayTitle(String? raw) {
  var title = raw?.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
  if (title.isEmpty) return null;
  final runes = title.runes.toList();
  if (runes.length > 120) {
    title = '${String.fromCharCodes(runes.take(120))}…';
  }
  if (_disguisedTitle.hasMatch(title)) return null;
  return title;
}
