import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../models/window_drag.dart';
import '../services/window_drag_channel.dart';
import '../services/window_drag_hub.dart';
import '../services/window_drag_marker.dart';

class WindowDragStarter<T extends Object> extends StatefulWidget {
  const WindowDragStarter({
    super.key,
    required this.payload,
    required this.data,
    required this.feedback,
    required this.childWhenDragging,
    required this.child,
    this.affinity,
    this.anchorChild = false,
    this.onDragStarted,
    this.onDragEnd,
  });

  final WindowDragPayload payload;
  final T data;
  final Widget feedback;
  final Widget childWhenDragging;
  final Widget child;
  final Axis? affinity;
  final bool anchorChild;
  final VoidCallback? onDragStarted;
  final VoidCallback? onDragEnd;

  @override
  State<WindowDragStarter<T>> createState() => _WindowDragStarterState<T>();
}

class _QuietDrag extends Drag {}

class _WindowDragStarterState<T extends Object>
    extends State<WindowDragStarter<T>> {
  GestureRecognizer? _recognizer;
  var _dragging = false;

  @override
  void initState() {
    super.initState();
    if (!WindowDragChannel.nativeEnabled) return;
    bool buttons(int pressed) => pressed == kPrimaryButton;
    final recognizer = switch (widget.affinity) {
      Axis.horizontal => HorizontalMultiDragGestureRecognizer(
        allowedButtonsFilter: buttons,
      ),
      Axis.vertical => VerticalMultiDragGestureRecognizer(
        allowedButtonsFilter: buttons,
      ),
      null => ImmediateMultiDragGestureRecognizer(
        allowedButtonsFilter: buttons,
      ),
    };
    recognizer.onStart = _startNative;
    _recognizer = recognizer;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _recognizer?.gestureSettings = MediaQuery.maybeGestureSettingsOf(context);
  }

  @override
  void dispose() {
    if (!_dragging) {
      _recognizer?.dispose();
      _recognizer = null;
    }
    super.dispose();
  }

  Drag? _startNative(Offset position) {
    if (_dragging) return null;
    widget.onDragStarted?.call();
    if (mounted) setState(() => _dragging = true);
    unawaited(_run());
    return _QuietDrag();
  }

  Future<void> _run() async {
    try {
      final path = await WindowDragMarker.write(widget.payload);
      await WindowDragChannel.start(path);
    } catch (_) {
    } finally {
      await WindowDragMarker.clear();
      WindowDragHub.instance.leave();
      widget.onDragEnd?.call();
      _dragging = false;
      if (mounted) {
        setState(() {});
      } else {
        _recognizer?.dispose();
        _recognizer = null;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!WindowDragChannel.nativeEnabled) {
      return Draggable<T>(
        data: widget.data,
        affinity: widget.affinity,
        maxSimultaneousDrags: 1,
        dragAnchorStrategy: widget.anchorChild
            ? childDragAnchorStrategy
            : pointerDragAnchorStrategy,
        onDragStarted: widget.onDragStarted,
        onDragEnd: (_) => widget.onDragEnd?.call(),
        feedback: widget.feedback,
        childWhenDragging: widget.childWhenDragging,
        child: widget.child,
      );
    }
    return Listener(
      behavior: HitTestBehavior.deferToChild,
      onPointerDown: (event) => _recognizer?.addPointer(event),
      child: _dragging ? widget.childWhenDragging : widget.child,
    );
  }
}
