import '../models/window_drag.dart';

class WindowDragMarker {
  static Future<String> write(WindowDragPayload payload, {String? directory}) {
    throw UnsupportedError('window drag');
  }

  static WindowDragPayload? readActive({String? directory}) => null;

  static Future<void> clear({String? directory}) async {}
}
