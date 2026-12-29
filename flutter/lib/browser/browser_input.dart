String normalizeBrowserAddress(String input) {
  final value = input.trim();
  if (value.isEmpty) return value;
  final looksLocal =
      value == 'localhost' ||
      value.startsWith('localhost:') ||
      value.startsWith('localhost/') ||
      value.startsWith('127.') ||
      value.startsWith('[::1]');
  final scheme = RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:');
  if (!looksLocal && scheme.hasMatch(value)) return value;
  final looksLikeHost =
      !value.contains(RegExp(r'\s')) &&
      (value.contains('.') || value.contains(':') || looksLocal);
  if (looksLikeHost) {
    return '${looksLocal ? 'http' : 'https'}://$value';
  }
  return 'https://www.google.com/search?q=${Uri.encodeComponent(value)}';
}
