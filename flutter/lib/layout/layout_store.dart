import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dock_layout.dart';

class SavedLayout {
  const SavedLayout({
    required this.id,
    required this.name,
    required this.workspace,
    required this.layout,
  });

  final String id;
  final String name;
  final DockWorkspace workspace;
  final DockLayout layout;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'workspace': workspace.name,
    'layout': layout.toJson(),
  };

  static SavedLayout? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    final workspace = _workspace(json['workspace']);
    if (id is! String || name is! String || workspace == null) return null;
    final layout = DockLayout.fromJson(json['layout'], workspace);
    if (layout == null) return null;
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    return SavedLayout(
      id: id,
      name: trimmed,
      workspace: workspace,
      layout: layout,
    );
  }
}

class LayoutStore extends ChangeNotifier {
  LayoutStore({this._prefs});

  static const storageKey = 'devinorium_panel_layouts';

  SharedPreferences? _prefs;
  Timer? _writeTimer;
  Future<void>? _writeTail;
  var _loaded = false;
  var _touched = false;
  var _disposed = false;
  var _sessionAdopted = false;
  var _agents = DockLayout.agents();
  var _editor = DockLayout.editor();
  var _saved = <SavedLayout>[];

  bool get loaded => _loaded;

  bool get sessionAdopted => _sessionAdopted;

  void markSessionAdopted() {
    _sessionAdopted = true;
  }

  DockLayout layoutFor(DockWorkspace workspace) =>
      workspace == DockWorkspace.editor ? _editor : _agents;

  List<SavedLayout> savedFor(DockWorkspace workspace) => [
    for (final saved in _saved)
      if (saved.workspace == workspace) saved,
  ];

  Future<void> load() async {
    if (_loaded || _disposed) return;
    String? raw;
    try {
      final prefs = _prefs ??= await SharedPreferences.getInstance();
      raw = prefs.getString(storageKey);
    } catch (_) {
      // Layouts are a local preference. A missing plugin keeps the defaults.
    }
    if (_disposed) return;
    if (!_touched && raw != null && raw.isNotEmpty) _read(raw);
    _loaded = true;
    notifyListeners();
  }

  void update(DockWorkspace workspace, DockLayout layout) {
    final next = layout.sanitize(workspace);
    if (workspace == DockWorkspace.editor) {
      if (identical(next, _editor)) return;
      _editor = next;
    } else {
      if (identical(next, _agents)) return;
      _agents = next;
    }
    _touched = true;
    notifyListeners();
    _scheduleWrite();
  }

  void reset(DockWorkspace workspace) {
    update(workspace, DockLayout.fallback(workspace));
  }

  void saveAs(DockWorkspace workspace, String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final layout = layoutFor(workspace);
    final kept = <SavedLayout>[];
    for (final saved in _saved) {
      final same =
          saved.workspace == workspace &&
          saved.name.toLowerCase() == trimmed.toLowerCase();
      if (!same) kept.add(saved);
    }
    kept.add(
      SavedLayout(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: trimmed,
        workspace: workspace,
        layout: layout,
      ),
    );
    if (kept.length > 20) {
      kept.removeRange(0, kept.length - 20);
    }
    _saved = kept;
    _touched = true;
    notifyListeners();
    _scheduleWrite();
  }

  SavedLayout? loadSaved(String id) {
    for (final saved in _saved) {
      if (saved.id != id) continue;
      update(saved.workspace, saved.layout);
      return saved;
    }
    return null;
  }

  void deleteSaved(String id) {
    final next = [
      for (final saved in _saved)
        if (saved.id != id) saved,
    ];
    if (next.length == _saved.length) return;
    _saved = next;
    _touched = true;
    notifyListeners();
    _scheduleWrite();
  }

  Future<void> flush() {
    _writeTimer?.cancel();
    _writeTimer = null;
    return _write();
  }

  @override
  void dispose() {
    _writeTimer?.cancel();
    _disposed = true;
    unawaited(_write(force: true));
    super.dispose();
  }

  void _scheduleWrite() {
    _writeTimer?.cancel();
    _writeTimer = Timer(const Duration(milliseconds: 200), () {
      unawaited(_write());
    });
  }

  Future<void> _write({bool force = false}) {
    final done = (_writeTail ?? Future<void>.value()).then(
      (_) => _commit(force),
    );
    _writeTail = done;
    return done;
  }

  Future<void> _commit(bool force) async {
    if (_disposed && !force) return;
    try {
      final prefs = _prefs ??= await SharedPreferences.getInstance();
      if (_disposed && !force) return;
      await prefs.setString(storageKey, jsonEncode(_dump()));
    } catch (_) {
      // Best-effort. The in-memory layout still applies for this session.
    }
  }

  Map<String, Object?> _dump() => {
    'v': 2,
    'agents': _agents.toJson(),
    'editor': _editor.toJson(),
    'saved': [for (final saved in _saved) saved.toJson()],
  };

  void _read(String raw) {
    Object? json;
    try {
      json = jsonDecode(raw);
    } catch (_) {
      return;
    }
    if (json is! Map) return;
    final legacyBrowserLayout = json['v'] is! num || (json['v'] as num) < 2;
    final agents = DockLayout.fromJson(json['agents'], DockWorkspace.agents);
    final editor = DockLayout.fromJson(json['editor'], DockWorkspace.editor);
    if (agents != null) {
      _agents = legacyBrowserLayout
          ? _browserOnRight(agents, DockWorkspace.agents)
          : agents;
    }
    if (editor != null) {
      _editor = legacyBrowserLayout
          ? _browserOnRight(editor, DockWorkspace.editor)
          : editor;
    }
    final saved = <SavedLayout>[];
    if (json['saved'] is List) {
      for (final item in json['saved'] as List) {
        final layout = SavedLayout.fromJson(item);
        if (layout == null) continue;
        saved.add(
          legacyBrowserLayout
              ? SavedLayout(
                  id: layout.id,
                  name: layout.name,
                  workspace: layout.workspace,
                  layout: _browserOnRight(layout.layout, layout.workspace),
                )
              : layout,
        );
      }
    }
    _saved = saved;
  }
}

DockLayout _browserOnRight(DockLayout layout, DockWorkspace workspace) {
  final slots = Map<DockPanel, PanelSlot>.of(layout.slots)
    ..remove(DockPanel.browser);
  var next = layout.copy(slots: slots);
  if (!next.contains(DockPanel.browser)) return next;
  next = next.close(DockPanel.browser);
  final cleaned = Map<DockPanel, PanelSlot>.of(next.slots)
    ..remove(DockPanel.browser);
  return next
      .copy(slots: cleaned)
      .ensure(DockPanel.browser, defaultSlot(workspace, DockPanel.browser));
}

DockWorkspace? _workspace(Object? name) {
  if (name == DockWorkspace.editor.name) return DockWorkspace.editor;
  if (name == DockWorkspace.agents.name) return DockWorkspace.agents;
  return null;
}
