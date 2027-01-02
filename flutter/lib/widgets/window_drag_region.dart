import 'package:flutter/widgets.dart';

import '../models/window_drag.dart';
import '../services/window_drag_hub.dart';

class WindowDragRegion extends StatefulWidget {
  const WindowDragRegion({
    super.key,
    this.hub,
    required this.accepts,
    required this.onAccept,
    this.onHover,
    this.onLeave,
    required this.child,
  });

  final WindowDragHub? hub;
  final bool Function(WindowDragPayload payload) accepts;
  final void Function(WindowDragPayload payload, Offset global) onAccept;
  final void Function(Offset global)? onHover;
  final VoidCallback? onLeave;
  final Widget child;

  static bool hotOf(BuildContext context) {
    final state = context.findAncestorStateOfType<_WindowDragRegionState>();
    return state?.hot ?? false;
  }

  @override
  State<WindowDragRegion> createState() => _WindowDragRegionState();
}

class _WindowDragRegionState extends State<WindowDragRegion>
    implements WindowDragRegionState {
  WindowDragHub get _hub => widget.hub ?? WindowDragHub.instance;
  bool hot = false;

  @override
  void initState() {
    super.initState();
    _hub.register(this);
  }

  @override
  void dispose() {
    _hub.unregister(this);
    super.dispose();
  }

  @override
  bool accepts(WindowDragPayload payload) => widget.accepts(payload);

  @override
  Rect? globalRect() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  void hover(bool next, Offset global) {
    if (!mounted) return;
    final was = hot;
    hot = next;
    if (next) {
      widget.onHover?.call(global);
    } else if (was) {
      widget.onLeave?.call();
    }
    if (was != next) setState(() {});
  }

  @override
  void deliver(WindowDragPayload payload, Offset global) {
    if (!mounted || !widget.accepts(payload)) return;
    widget.onAccept(payload, global);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
