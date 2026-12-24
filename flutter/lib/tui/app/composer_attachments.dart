class TuiComposerAttachments {
  final paths = <String>[];

  bool get isEmpty => paths.isEmpty;

  void add(String path) {
    if (!paths.contains(path)) paths.add(path);
  }

  void addAll(Iterable<String> values) {
    for (final path in values) {
      add(path);
    }
  }

  void clear() => paths.clear();

  String get label {
    if (paths.isEmpty) return '';
    final names = paths
        .map((path) => path.split(RegExp(r'[/\\]')).last)
        .join(', ');
    return paths.length == 1
        ? '1 attachment: $names'
        : '${paths.length} attachments: $names';
  }
}
