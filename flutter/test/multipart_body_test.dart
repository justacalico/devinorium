import 'dart:convert';
import 'dart:typed_data';

import 'package:devinorium_frontend/api/multipart_body.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('encodes fields and image attachments as multipart form data', () async {
    final image = Uint8List.fromList(const [137, 80, 78, 71, 13, 10, 26, 10]);
    final encoded = await encodeMultipartBody(
      fields: const {'prompt': 'describe this'},
      attachments: [
        (filename: 'screen shot.png', mime: 'image/png', bytes: image),
      ],
    );

    expect(
      encoded.contentType,
      startsWith('multipart/form-data; boundary=dart-http-boundary-'),
    );
    final boundary = encoded.contentType.split('boundary=').last;
    final text = latin1.decode(encoded.bytes);

    expect(text, contains('--$boundary\r\n'));
    expect(text, contains('name="prompt"'));
    expect(text, contains('describe this'));
    expect(text, contains('name="file"; filename="screen shot.png"'));
    expect(text, contains('content-type: image/png'));
    expect(
      text.indexOf('content-type: image/png'),
      lessThan(text.indexOf('content-disposition: form-data; name="file"')),
    );
    expect(text, endsWith('--$boundary--\r\n'));

    final marker = latin1.encode('filename="screen shot.png"\r\n\r\n');
    final start = _indexOf(encoded.bytes, marker) + marker.length;
    expect(start, greaterThanOrEqualTo(marker.length));
    expect(encoded.bytes.sublist(start, start + image.length), image);
  });

  test('encodes filenames like browser form data', () async {
    final encoded = await encodeMultipartBody(
      fields: const {},
      attachments: [
        (filename: 'quo"te\nfile.png', mime: 'image/png', bytes: Uint8List(0)),
      ],
    );
    final text = latin1.decode(encoded.bytes);
    expect(text, contains('filename="quo%22te%0D%0Afile.png"'));
  });
}

int _indexOf(List<int> bytes, List<int> pattern) {
  outer:
  for (var i = 0; i <= bytes.length - pattern.length; i++) {
    for (var j = 0; j < pattern.length; j++) {
      if (bytes[i + j] != pattern[j]) continue outer;
    }
    return i;
  }
  return -1;
}
