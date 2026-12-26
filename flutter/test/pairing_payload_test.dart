import 'package:devinorium_frontend/utils/pairing_payload.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses a machine pairing payload', () {
    final parsed = parseMachinePairingPayload(
      'devinorium://pair?url=${Uri.encodeComponent('http://192.168.1.20:43291')}&code=123456',
    );
    expect(parsed, isNotNull);
    expect(parsed!.url, 'http://192.168.1.20:43291');
    expect(parsed.code, '123456');
  });

  test('rejects ordinary urls and incomplete payloads', () {
    expect(parseMachinePairingPayload('http://192.168.1.20:43291'), isNull);
    expect(parseMachinePairingPayload('devinorium://pair?url=x'), isNull);
    expect(parseMachinePairingPayload(''), isNull);
  });
  test('reads a full pairing payload as a scan', () {
    final scan = parseMachinePairingScan(
      'devinorium://pair?url=http%3A%2F%2Fstation%3A7878&code=123456',
    );
    expect(scan?.url, 'http://station:7878');
    expect(scan?.code, '123456');
  });

  test('accepts a bare six digit scan', () {
    final scan = parseMachinePairingScan('123456');
    expect(scan?.url, isNull);
    expect(scan?.code, '123456');
  });

  test('rejects unrelated qr contents', () {
    expect(parseMachinePairingScan('https://example.com'), isNull);
    expect(parseMachinePairingScan('12345'), isNull);
  });

  test('parses ssh addresses with optional ports', () {
    expect(parseSshAddress('workstation').host, 'workstation');
    expect(parseSshAddress('workstation').port, 22);
    expect(parseSshAddress('192.168.1.20:2222').host, '192.168.1.20');
    expect(parseSshAddress('192.168.1.20:2222').port, 2222);
    expect(parseSshAddress('192.168.1.20:99999').port, 22);
  });
}
