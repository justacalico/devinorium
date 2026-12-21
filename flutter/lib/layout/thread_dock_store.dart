import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'thread_dock_layout.dart';

class ThreadDockStore extends ChangeNotifier {
  ThreadDockStore({this._prefs});

  static const storageKey = 'devinorium_thread_dock_layout';

  SharedPreferences? _prefs;
  Timer? _writeTimer;
  var _loaded = false;
  var _disposed = false;
  var _touched = false;
  var _generation = 0;
  String? _namespace;
  var _layout = ThreadDockLayout.empty();
  String? _draggedThreadId;

  bool get loaded => _loaded;
  String? get namespace => _namespace;
  ThreadDockLayout get layout => _layout;
  String? get draggedThreadId => _draggedThreadId;

  void setDraggedThread(String? threadId) {
    if (_draggedThreadId == threadId) return;
    _draggedThreadId = threadId;
    notifyListeners();
  }

  String get _storageKey =>
      _namespace == null ? storageKey : '${storageKey}_${_namespace!}';

  Future<void> setNamespace(String? namespace) async {
    if (_namespace == namespace || _disposed) return;
    final generation = ++_generation;
    _writeTimer?.cancel();
    _writeTimer = null;
    unawaited(_write());
    _namespace = namespace;
    _loaded = false;
    _touched = false;
    _layout = ThreadDockLayout.empty();
    notifyListeners();
    if (generation == _generation) {
      await load();
    }
  }

  Future<void> load() async {
    if (_loaded || _disposed) return;
    final generation = _generation;
    final key = _storageKey;
    String? raw;
    try {
      final prefs = _prefs ??= await SharedPreferences.getInstance();
      raw = prefs.getString(key);
    } catch (_) {}
    if (_disposed || generation != _generation) return;
    if (!_touched && raw != null && raw.isNotEmpty) {
      try {
        _layout = ThreadDockLayout.fromJson(jsonDecode(raw));
      } catch (_) {}
    }
    _loaded = true;
    notifyListeners();
  }

  void update(ThreadDockLayout layout) {
    if (identical(layout, _layout)) return;
    _layout = layout;
    _touched = true;
    notifyListeners();
    _scheduleWrite();
  }

  void open(String threadId) => update(_layout.open(threadId));

  void activate(String threadId) => update(_layout.activate(threadId));

  void move(String threadId, String leafId, ThreadDockEdge edge) =>
      update(_layout.move(threadId, leafId, edge));

  void close(String threadId) => update(_layout.close(threadId));

  void focusLeaf(String leafId) => update(_layout.focusLeaf(leafId));

  void resizeAt(List<int> path, double ratio) =>
      update(_layout.resizeAt(path, ratio));

  Future<void> flush() {
    _writeTimer?.cancel();
    _writeTimer = null;
    return _write();
  }

  @override
  void dispose() {
    _writeTimer?.cancel();
    _disposed = true;
    unawaited(_write());
    super.dispose();
  }

  void _scheduleWrite() {
    _writeTimer?.cancel();
    _writeTimer = Timer(const Duration(milliseconds: 200), () {
      unawaited(_write());
    });
  }

  Future<void> _write() async {
    final key = _storageKey;
    final encoded = jsonEncode(_layout.toJson());
    try {
      final prefs = _prefs ??= await SharedPreferences.getInstance();
      await prefs.setString(key, encoded);
    } catch (_) {}
  }
}
