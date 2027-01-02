import 'package:flutter/foundation.dart';

import '../models/link_metadata.dart';

typedef LinkMetadataLoader = Future<LinkMetadata> Function(String url);

class LinkMetadataCache extends ChangeNotifier {
  LinkMetadataCache._();

  static final instance = LinkMetadataCache._();

  static const _maxEntries = 500;

  final _values = <String, LinkMetadata>{};
  final _pending = <String>{};
  String? _lastUpdatedUrl;

  /// URL written by the most recent notification, allowing listeners to ignore
  /// updates for links they do not contain.
  String? get lastUpdatedUrl => _lastUpdatedUrl;

  LinkMetadata? peek(String url) => _values[url];

  void ensure(String url, LinkMetadataLoader loader) {
    if (_values.containsKey(url) || _pending.contains(url)) return;
    _pending.add(url);
    try {
      loader(url)
          .then((metadata) {
            _store(url, metadata);
          })
          .catchError((_) {
            _store(url, const LinkMetadata());
          })
          .whenComplete(() {
            _pending.remove(url);
          });
    } catch (_) {
      _pending.remove(url);
      _store(url, const LinkMetadata());
    }
  }

  void _store(String url, LinkMetadata metadata) {
    if (_values.length >= _maxEntries && !_values.containsKey(url)) {
      _values.remove(_values.keys.first);
    }
    _values[url] = metadata;
    _lastUpdatedUrl = url;
    notifyListeners();
  }

  @visibleForTesting
  void clear() {
    _values.clear();
    _pending.clear();
    _lastUpdatedUrl = null;
  }
}
