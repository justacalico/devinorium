import 'package:flutter/widgets.dart';

import '../models/window_drag.dart';

int? pickWindowDragTarget({
  required Offset point,
  required List<Rect> rects,
  required List<bool> accepts,
}) {
  final count = rects.length < accepts.length ? rects.length : accepts.length;
  int? best;
  var bestArea = double.infinity;
  for (var i = 0; i < count; i++) {
    if (!accepts[i] || !rects[i].contains(point)) continue;
    final area = rects[i].width * rects[i].height;
    if (area < bestArea) {
      best = i;
      bestArea = area;
    }
  }
  return best;
}

class WindowDragRegionState {
  bool accepts(WindowDragPayload payload) => false;

  Rect? globalRect() => null;

  void hover(bool next, Offset global) {}

  void deliver(WindowDragPayload payload, Offset global) {}
}

class WindowDragHub extends ChangeNotifier {
  static final instance = WindowDragHub();

  final _regions = <WindowDragRegionState>[];
  WindowDragRegionState? _hot;
  WindowDragPayload? payload;

  void register(WindowDragRegionState region) {
    _regions.add(region);
  }

  void unregister(WindowDragRegionState region) {
    _regions.remove(region);
    if (identical(_hot, region)) _hot = null;
  }

  void enter(WindowDragPayload next) {
    payload = next;
    notifyListeners();
  }

  void move(Offset global) {
    final next = _hit(global, payload);
    if (!identical(next, _hot)) {
      _hot?.hover(false, global);
      _hot = next;
      notifyListeners();
    }
    next?.hover(true, global);
  }

  void leave() {
    final previous = _hot;
    payload = null;
    _hot = null;
    previous?.hover(false, Offset.zero);
    notifyListeners();
  }

  void dropAt(Offset global, WindowDragPayload dropped) {
    final hit = _hit(global, dropped);
    leave();
    hit?.deliver(dropped, global);
  }

  WindowDragRegionState? _hit(Offset global, WindowDragPayload? dropped) {
    if (dropped == null) return null;
    final regions = <WindowDragRegionState>[];
    final rects = <Rect>[];
    final accepts = <bool>[];
    for (final region in _regions) {
      final rect = region.globalRect();
      if (rect == null) continue;
      regions.add(region);
      rects.add(rect);
      accepts.add(region.accepts(dropped));
    }
    final index = pickWindowDragTarget(
      point: global,
      rects: rects,
      accepts: accepts,
    );
    if (index == null) return null;
    return regions[index];
  }
}
