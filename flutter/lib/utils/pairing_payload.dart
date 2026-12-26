class MachinePairingPayload {
  final String url;
  final String code;

  const MachinePairingPayload({required this.url, required this.code});
}

MachinePairingPayload? parseMachinePairingPayload(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  final uri = Uri.tryParse(text);
  if (uri == null || uri.scheme != 'devinorium' || uri.host != 'pair') {
    return null;
  }
  final url = uri.queryParameters['url']?.trim() ?? '';
  final code = uri.queryParameters['code']?.trim() ?? '';
  if (url.isEmpty || code.isEmpty) return null;
  return MachinePairingPayload(url: url, code: code);
}

class MachinePairingScan {
  final String? url;
  final String code;

  const MachinePairingScan({this.url, required this.code});
}

MachinePairingScan? parseMachinePairingScan(String raw) {
  final text = raw.trim();
  final payload = parseMachinePairingPayload(text);
  if (payload != null) {
    return MachinePairingScan(url: payload.url, code: payload.code);
  }
  if (text.length == 6 && int.tryParse(text) != null) {
    return MachinePairingScan(code: text);
  }
  return null;
}

({String host, int port}) parseSshAddress(String raw) {
  final text = raw.trim();
  final ipv4 = RegExp(r'^([^:]+):(\d{1,5})$').firstMatch(text);
  if (ipv4 == null) return (host: text, port: 22);
  final port = int.tryParse(ipv4.group(2)!) ?? 22;
  if (port < 1 || port > 65535) return (host: ipv4.group(1)!, port: 22);
  return (host: ipv4.group(1)!, port: port);
}
