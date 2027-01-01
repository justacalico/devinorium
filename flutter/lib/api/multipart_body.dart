import 'dart:typed_data';

import 'package:http/http.dart' as http;

Future<({Uint8List bytes, String contentType})> encodeMultipartBody({
  required Map<String, String> fields,
  required List<({String filename, String mime, Uint8List bytes})> attachments,
}) async {
  final request = http.MultipartRequest('POST', Uri.parse('http://localhost/'));
  request.fields.addAll(fields);
  for (final attachment in attachments) {
    request.files.add(
      http.MultipartFile.fromBytes(
        'file',
        attachment.bytes,
        filename: attachment.filename,
        contentType: http.MediaType.parse(attachment.mime),
      ),
    );
  }
  final stream = request.finalize();
  return (
    bytes: await stream.toBytes(),
    contentType: request.headers['content-type']!,
  );
}
