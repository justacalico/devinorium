String normalizeHostname(String host) => host
    .toLowerCase()
    .replaceFirst(RegExp(r'^\['), '')
    .replaceFirst(RegExp(r'\]$'), '')
    .replaceFirst(RegExp(r'\.*$'), '');

List<int>? parseIpv4Address(String host) {
  final parts = normalizeHostname(host).split('.').map(int.tryParse).toList();
  if (parts.length != 4 ||
      parts.any((part) => part == null || part < 0 || part > 255)) {
    return null;
  }
  return parts.cast<int>();
}

bool _isPrivateIpv4(List<int> parts) =>
    parts[0] == 0 ||
    parts[0] == 10 ||
    parts[0] == 127 ||
    (parts[0] == 100 && parts[1] >= 64 && parts[1] <= 127) ||
    (parts[0] == 172 && parts[1] >= 16 && parts[1] <= 31) ||
    (parts[0] == 192 && parts[1] == 168) ||
    (parts[0] == 169 && parts[1] == 254) ||
    (parts[0] == 198 && parts[1] >= 18 && parts[1] <= 19);

bool _isSpecialIpv4(List<int> parts) =>
    _isPrivateIpv4(parts) ||
    parts[0] >= 224 ||
    (parts[0] == 192 && parts[1] == 0 && parts[2] == 0) ||
    (parts[0] == 192 && parts[1] == 0 && parts[2] == 2) ||
    (parts[0] == 192 && parts[1] == 88 && parts[2] == 99) ||
    (parts[0] == 198 && parts[1] == 51 && parts[2] == 100) ||
    (parts[0] == 203 && parts[1] == 0 && parts[2] == 113);

bool _isPrivateNetworkHost(String host) {
  final normalized = normalizeHostname(host);
  if (normalized == 'localhost' ||
      normalized.endsWith('.localhost') ||
      normalized.endsWith('.local') ||
      normalized == 'home.arpa' ||
      normalized.endsWith('.home.arpa') ||
      normalized.endsWith('.ts.net') ||
      (!normalized.contains('.') && !normalized.contains(':'))) {
    return true;
  }
  final ipv4 = parseIpv4Address(normalized);
  if (ipv4 != null) return _isPrivateIpv4(ipv4);
  if (!normalized.contains(':')) return false;
  if (normalized == '::' || normalized == '::1') return true;
  final first = int.tryParse(normalized.split(':').first, radix: 16);
  return first != null &&
      ((first & 0xfe00) == 0xfc00 || (first & 0xffc0) == 0xfe80);
}

const _privateTlds = [
  '.alt',
  '.corp',
  '.example',
  '.home',
  '.internal',
  '.intranet',
  '.invalid',
  '.lan',
  '.localdomain',
  '.onion',
  '.private',
  '.test',
];

const _internalLabels = {'corp', 'internal', 'intranet'};

bool isPublicFaviconHost(String host) {
  if (host.endsWith('..')) return false;
  final normalized = normalizeHostname(host);
  if (normalized.isEmpty || _isPrivateNetworkHost(normalized)) return false;
  if (_privateTlds.any(
    (suffix) =>
        normalized == suffix.substring(1) || normalized.endsWith(suffix),
  )) {
    return false;
  }
  if (normalized.split('.').any(_internalLabels.contains)) return false;
  final ipv4 = parseIpv4Address(normalized);
  if (ipv4 != null) return !_isSpecialIpv4(ipv4);
  if (!normalized.contains(':')) return true;
  if (normalized.startsWith('2001:db8:') || normalized.startsWith('2002:')) {
    return false;
  }
  final first = int.tryParse(normalized.split(':').first, radix: 16);
  return first != null && (first & 0xe000) == 0x2000;
}

String? faviconUrlForOrigin(String rawUrl, {int size = 32}) {
  if (rawUrl.isEmpty || rawUrl.length > 4096) return null;
  final url = Uri.tryParse(rawUrl);
  if (url == null ||
      (url.scheme != 'http' && url.scheme != 'https') ||
      url.host.isEmpty ||
      !isPublicFaviconHost(url.host)) {
    return null;
  }
  final host = Uri.encodeComponent('http://${url.host}');
  return 'https://t2.gstatic.com/faviconV2?client=SOCIAL&type=FAVICON&fallback_opts=TYPE,SIZE,URL&nfrp=2&url=$host&size=$size';
}
