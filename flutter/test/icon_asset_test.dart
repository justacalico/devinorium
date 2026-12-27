import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('app icon asset is bundled at launcher source size', () async {
    final data = await rootBundle.load('assets/icon.png');
    expect(data.lengthInBytes, greaterThan(0));

    final bytes = ByteData.sublistView(data);
    expect(bytes.getUint32(16), 1024);
    expect(bytes.getUint32(20), 1024);
  });

  test('terra crystal vector source is used consistently', () {
    final source = File('../icon.svg').readAsStringSync();
    expect(source, contains('#0F766E'));
    expect(source, contains('#022C2B'));
    expect(
      source,
      contains('M256 102L382 176V330L256 410L130 330V176L256 102Z'),
    );
    expect(source, contains('M256 162L320 250L256 350L192 250L256 162Z'));

    for (final path in [
      '../landing/assets/icon.svg',
      '../packaging/linux/devinorium.svg',
    ]) {
      expect(File(path).readAsStringSync(), source, reason: path);
    }
  });
}
