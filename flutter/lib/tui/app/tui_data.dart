Map<String, dynamic> asMap(Object? value) {
  if (value is Map) return Map<String, dynamic>.from(value);
  return <String, dynamic>{};
}

List<Map<String, dynamic>> asMapList(Object? value) {
  if (value is! List) return [];
  return [
    for (final entry in value)
      if (entry is Map) Map<String, dynamic>.from(entry),
  ];
}

String asString(Object? value, [String fallback = '']) {
  if (value is String) return value;
  return fallback;
}

int asInt(Object? value, [int fallback = 0]) {
  if (value is num) return value.toInt();
  return fallback;
}

String compactTokens(int value) {
  if (value >= 1000000) return '${(value / 1000000).toStringAsFixed(1)}M';
  if (value >= 1000) return '${(value / 1000).toStringAsFixed(1)}K';
  return '$value';
}

String elapsedSince(String? iso) {
  if (iso == null || iso.isEmpty) return '';
  final started = DateTime.tryParse(iso);
  if (started == null) return '';
  var seconds = DateTime.now().toUtc().difference(started.toUtc()).inSeconds;
  if (seconds < 0) seconds = 0;
  final minutes = seconds ~/ 60;
  final hours = minutes ~/ 60;
  if (hours > 0) {
    return '${hours}h${(minutes % 60).toString().padLeft(2, '0')}m';
  }
  if (minutes > 0) {
    return '${minutes}m${(seconds % 60).toString().padLeft(2, '0')}s';
  }
  return '${seconds}s';
}
