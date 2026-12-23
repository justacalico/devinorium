part of '../thread_page.dart';

const int _favoriteSearchBoost = 24;
const int _exactModelSearchScore = -1000;

String _normalizedModelSearchText(String value) => removeDiacritics(
  value.trim().toLowerCase(),
).replaceAll('ς', 'σ').replaceAll(RegExp(r'\s+'), ' ');

int? _scoreSubsequenceMatch(String value, String query) {
  if (query.isEmpty) return 0;
  final valueChars = value.split('');
  final queryChars = query.split('');
  var searchFrom = 0;
  var firstMatch = -1;
  var previousMatch = -1;
  var gapPenalty = 0;

  for (final char in queryChars) {
    var match = -1;
    for (var i = searchFrom; i < valueChars.length; i++) {
      if (valueChars[i] == char) {
        match = i;
        break;
      }
    }
    if (match == -1) return null;
    firstMatch = firstMatch == -1 ? match : firstMatch;
    if (previousMatch != -1) gapPenalty += match - previousMatch - 1;
    previousMatch = match;
    searchFrom = match + 1;
  }

  final spanPenalty = previousMatch - firstMatch + 1 - queryChars.length;
  return gapPenalty * 3 + spanPenalty;
}

int? _scoreDirectModelMatch(String field, String token, int fieldBase) {
  if (field.isEmpty || token.isEmpty) return null;
  if (field == token) return fieldBase;
  if (field.startsWith(token)) return fieldBase + 2;
  final includesIndex = field.indexOf(token);
  if (includesIndex == -1) return null;
  for (final marker in const [' ', '-', '_', '/']) {
    var index = includesIndex;
    while (index != -1) {
      final start = index - marker.length;
      if (start >= 0 && field.startsWith(marker, start)) return fieldBase + 4;
      index = field.indexOf(token, index + 1);
    }
  }
  return fieldBase + 6;
}

int? _scoreModelSearch(
  _ModelPickerItem item,
  List<String> tokens,
  String normalizedQuery,
  bool favorite,
) {
  final label = _normalizedModelSearchText(item.model.label);
  final shortLabel = _normalizedModelSearchText(_shortModelLabel(item.model));
  final family = _normalizedModelSearchText(item.model.family);
  final slug = _normalizedModelSearchText(item.model.id);
  if (normalizedQuery == label ||
      normalizedQuery == shortLabel ||
      normalizedQuery == slug) {
    return _exactModelSearchScore;
  }

  final driver = _normalizedModelSearchText(item.provider.driver);
  final provider = _normalizedModelSearchText(item.provider.displayName);
  final combined = _normalizedModelSearchText(
    [
      item.model.label,
      _shortModelLabel(item.model),
      item.model.family,
      item.provider.driver,
      item.provider.displayName,
    ].where((value) => value.isNotEmpty).join(' '),
  );
  final fields = [label, shortLabel, family, driver, provider, combined, slug];
  var score = 0;

  for (final token in tokens) {
    var best = 1 << 30;
    for (var slot = 0; slot < fields.length; slot++) {
      final direct = _scoreDirectModelMatch(fields[slot], token, slot * 10);
      if (direct != null) {
        best = direct;
        break;
      }
    }
    if (best == 1 << 30 && token.length >= 3) {
      for (
        var slot = 0;
        slot < fields.length && slot * 10 + 100 < best;
        slot++
      ) {
        final field = fields[slot];
        if (field.isEmpty) continue;
        final fuzzy = _scoreSubsequenceMatch(field, token);
        if (fuzzy != null) {
          best = math.min(best, slot * 10 + 100 + fuzzy);
        }
      }
    }
    if (best == 1 << 30) return null;
    score += best;
  }

  return favorite ? score - _favoriteSearchBoost : score;
}

List<_ModelPickerItem> _rankModelPickerItems(
  List<_ModelPickerItem> items,
  String query,
  bool Function(_ModelPickerItem item) isFavorite,
) {
  final normalizedQuery = _normalizedModelSearchText(query);
  final tokens = normalizedQuery
      .split(RegExp(r'\s+'))
      .where((token) => token.isNotEmpty)
      .toList();
  if (tokens.isEmpty) return List.of(items);

  final ranked =
      <({int score, int order, bool favorite, _ModelPickerItem item})>[];
  for (var order = 0; order < items.length; order++) {
    final item = items[order];
    final favorite = isFavorite(item);
    final score = _scoreModelSearch(item, tokens, normalizedQuery, favorite);
    if (score != null) {
      ranked.add((score: score, order: order, favorite: favorite, item: item));
    }
  }
  ranked.sort((a, b) {
    final byScore = a.score.compareTo(b.score);
    if (byScore != 0) return byScore;
    final byFavorite = (b.favorite ? 1 : 0).compareTo(a.favorite ? 1 : 0);
    if (byFavorite != 0) return byFavorite;
    return a.order.compareTo(b.order);
  });
  return [for (final result in ranked) result.item];
}
