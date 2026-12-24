import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/l10n.dart';
import 'browser_feed.dart';
import 'browser_input.dart';
import 'browser_panel.dart';

class InteractiveBrowserViewport extends StatefulWidget {
  const InteractiveBrowserViewport({
    super.key,
    required this.feed,
    required this.frame,
  });

  final BrowserFeedClient feed;
  final BrowserFrame frame;

  @override
  State<InteractiveBrowserViewport> createState() =>
      _InteractiveBrowserViewportState();
}

class _InteractiveBrowserViewportState
    extends State<InteractiveBrowserViewport> {
  final FocusNode _focus = FocusNode();
  String _pressedButton = 'left';
  String? _historyButton;
  int _clickCount = 0;
  Duration _lastDownAt = Duration.zero;
  Offset _lastDownPosition = Offset.zero;
  String _lastDownButton = '';
  Duration? _lastMoveSent;
  int? _touchPointer;
  Offset _touchStart = Offset.zero;
  bool _touchPanning = false;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  (double, double) _position(PointerEvent event) {
    final x = event.localPosition.dx.clamp(0.0, kBrowserViewportWidth);
    final y = event.localPosition.dy.clamp(0.0, kBrowserViewportHeight);
    return (x, y);
  }

  String _button(int buttons) {
    if ((buttons & kSecondaryMouseButton) != 0) return 'right';
    if ((buttons & kMiddleMouseButton) != 0) return 'middle';
    return 'left';
  }

  int _buttonsMask(int buttons) {
    var mask = 0;
    if ((buttons & kPrimaryMouseButton) != 0) mask |= 1;
    if ((buttons & kSecondaryMouseButton) != 0) mask |= 2;
    if ((buttons & kMiddleMouseButton) != 0) mask |= 4;
    return mask;
  }

  void _registerClick(String button, PointerEvent event) {
    final repeated =
        button == _lastDownButton &&
        event.timeStamp - _lastDownAt < const Duration(milliseconds: 500) &&
        (event.position - _lastDownPosition).distance < 8;
    _clickCount = repeated ? _clickCount + 1 : 1;
    _lastDownAt = event.timeStamp;
    _lastDownPosition = event.position;
    _lastDownButton = button;
  }

  void _sendMouse(
    String kind,
    double x,
    double y, {
    required String button,
    required int buttons,
    required int clickCount,
    double deltaX = 0,
    double deltaY = 0,
  }) {
    final modifiers = browserModifiers();
    widget.feed.mouse(
      kind: kind,
      x: x,
      y: y,
      button: button,
      buttons: buttons,
      clickCount: clickCount,
      deltaX: deltaX,
      deltaY: deltaY,
      ctrl: modifiers['ctrl']!,
      shift: modifiers['shift']!,
      alt: modifiers['alt']!,
      meta: modifiers['meta']!,
    );
  }

  void _touchTap(PointerEvent event) {
    final (x, y) = _position(event);
    _registerClick('left', event);
    _sendMouse('move', x, y, button: 'none', buttons: 0, clickCount: 0);
    _sendMouse(
      'down',
      x,
      y,
      button: 'left',
      buttons: 1,
      clickCount: _clickCount,
    );
    _sendMouse('up', x, y, button: 'left', buttons: 0, clickCount: _clickCount);
  }

  bool _touch(PointerEvent event, String kind) {
    if (event.kind != PointerDeviceKind.touch) return false;
    if (kind == 'down') {
      if (_touchPointer != null) return true;
      _touchPointer = event.pointer;
      _touchStart = event.position;
      _touchPanning = false;
      return true;
    }
    if (event.pointer != _touchPointer) return true;
    if (kind == 'move') {
      if (!_touchPanning && (event.position - _touchStart).distance >= 8) {
        _touchPanning = true;
      }
      if (_touchPanning) {
        final (x, y) = _position(event);
        _sendMouse(
          'wheel',
          x,
          y,
          button: 'none',
          buttons: 0,
          clickCount: 0,
          deltaX: -event.localDelta.dx,
          deltaY: -event.localDelta.dy,
        );
      }
      return true;
    }
    if (kind == 'cancel') {
      _touchPointer = null;
      return true;
    }
    if (kind == 'up') {
      _touchPointer = null;
      if (!_touchPanning && (event.position - _touchStart).distance < 8) {
        _touchTap(event);
      }
    }
    return true;
  }

  void _mouse(
    String kind,
    PointerEvent event, {
    double deltaX = 0,
    double deltaY = 0,
  }) {
    if (_touch(event, kind)) return;
    if (kind == 'move') {
      final last = _lastMoveSent;
      if (last != null &&
          event.timeStamp - last < const Duration(milliseconds: 32)) {
        return;
      }
      _lastMoveSent = event.timeStamp;
    }
    final (x, y) = _position(event);
    if (kind == 'cancel') {
      _sendMouse(
        'up',
        x,
        y,
        button: _pressedButton,
        buttons: 0,
        clickCount: _clickCount,
      );
      return;
    }
    if (kind == 'down') {
      _pressedButton = _button(event.buttons);
      _registerClick(_pressedButton, event);
    }
    _sendMouse(
      kind,
      x,
      y,
      button: kind == 'move' || kind == 'wheel' ? 'none' : _pressedButton,
      buttons: _buttonsMask(event.buttons),
      clickCount: kind == 'down' || kind == 'up' ? _clickCount : 0,
      deltaX: deltaX,
      deltaY: deltaY,
    );
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = browserKeyName(event.logicalKey);
    if (key == null) return KeyEventResult.ignored;
    final kind = switch (event) {
      KeyDownEvent() => 'down',
      KeyRepeatEvent() => 'repeat',
      KeyUpEvent() => 'up',
      _ => null,
    };
    if (kind == null) return KeyEventResult.ignored;
    final modifiers = browserModifiers();
    final character = event.character;
    widget.feed.key(
      kind: kind,
      key: key,
      text: kind == 'up' || character == null || character.length != 1
          ? ''
          : character,
      ctrl: modifiers['ctrl']!,
      shift: modifiers['shift']!,
      alt: modifiers['alt']!,
      meta: modifiers['meta']!,
    );
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final frame = widget.frame.frame;
    if (frame == null) {
      return BrowserEmpty(text: l10n(context).browserEmpty);
    }
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: FittedBox(
          fit: BoxFit.contain,
          child: Focus(
            focusNode: _focus,
            onKeyEvent: _onKey,
            child: Listener(
              onPointerDown: (event) {
                _focus.requestFocus();
                if ((event.buttons & kBackMouseButton) != 0) {
                  _historyButton = 'back';
                  return;
                }
                if ((event.buttons & kForwardMouseButton) != 0) {
                  _historyButton = 'forward';
                  return;
                }
                _mouse('down', event);
              },
              onPointerUp: (event) {
                switch (_historyButton) {
                  case 'back':
                    _historyButton = null;
                    widget.feed.back();
                    return;
                  case 'forward':
                    _historyButton = null;
                    widget.feed.forward();
                    return;
                }
                _mouse('up', event);
              },
              onPointerMove: (event) => _mouse('move', event),
              onPointerCancel: (event) => _mouse('cancel', event),
              onPointerHover: (event) => _mouse('move', event),
              onPointerSignal: (event) {
                if (event is PointerScrollEvent) {
                  _mouse(
                    'wheel',
                    event,
                    deltaX: event.scrollDelta.dx,
                    deltaY: event.scrollDelta.dy,
                  );
                }
              },
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: SizedBox(
                  width: kBrowserViewportWidth,
                  height: kBrowserViewportHeight,
                  child: Image.memory(
                    frame,
                    key: const ValueKey('browserFrame'),
                    gaplessPlayback: true,
                    fit: BoxFit.fill,
                    errorBuilder: (context, error, stackTrace) =>
                        BrowserEmpty(text: l10n(context).browserEmpty),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class BrowserEmpty extends StatelessWidget {
  const BrowserEmpty({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      color: theme.colorScheme.surfaceContainerLowest,
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.web_asset_off_outlined,
            size: 28,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 8),
          Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
