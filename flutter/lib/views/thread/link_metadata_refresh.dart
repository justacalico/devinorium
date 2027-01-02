import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../utils/link_metadata_cache.dart';

class LinkMetadataRefresh extends StatefulWidget {
  final LinkMetadataCache cache;
  final String? sourceText;
  final Widget Function(Key key) builder;

  const LinkMetadataRefresh({
    super.key,
    required this.cache,
    this.sourceText,
    required this.builder,
  });

  @override
  State<LinkMetadataRefresh> createState() => _LinkMetadataRefreshState();
}

class _LinkMetadataRefreshState extends State<LinkMetadataRefresh> {
  int _revision = 0;
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    widget.cache.addListener(_refresh);
  }

  @override
  void dispose() {
    widget.cache.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    final updatedUrl = widget.cache.lastUpdatedUrl;
    final source = widget.sourceText;
    if (updatedUrl != null && source != null && !source.contains(updatedUrl)) {
      return;
    }
    if (_scheduled) return;
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      if (mounted) setState(() => _revision++);
    });
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(ValueKey('link-metadata-$_revision'));
}
