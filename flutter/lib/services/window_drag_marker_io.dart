import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/window_drag.dart';
import 'local_server_io.dart';

class WindowDragMarker {
  static const maxAge = Duration(minutes: 2);

  static int Function() now = () => DateTime.now().millisecondsSinceEpoch;

  static String directoryPath({String? directory}) =>
      directory ??
      LocalServerManager.dataDirPath(
        Platform.operatingSystem,
        Platform.environment,
      );

  static File _file({String? directory}) =>
      File(p.join(directoryPath(directory: directory), windowDragFileName));

  static Future<String> write(
    WindowDragPayload payload, {
    String? directory,
  }) async {
    final file = _file(directory: directory);
    final created = !file.parent.existsSync();
    await file.parent.create(recursive: true);
    if (created && Platform.isLinux) {
      try {
        await Process.run('chmod', ['700', file.parent.path]);
      } catch (_) {}
    }
    await file.writeAsString(
      jsonEncode({'at': now(), 'payload': payload.toJson()}),
      flush: true,
    );
    return file.path;
  }

  static WindowDragPayload? readActive({String? directory}) {
    final file = _file(directory: directory);
    if (!file.existsSync()) return null;
    try {
      final raw = jsonDecode(file.readAsStringSync());
      if (raw is! Map) return null;
      final at = raw['at'];
      if (at is! int) return null;
      final age = now() - at;
      if (age < 0 || age > maxAge.inMilliseconds) {
        file.deleteSync();
        return null;
      }
      return WindowDragPayload.decode(raw['payload']);
    } catch (_) {
      return null;
    }
  }

  static Future<void> clear({String? directory}) async {
    final file = _file(directory: directory);
    if (file.existsSync()) {
      await file.delete();
    }
  }
}
