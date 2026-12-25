part of '../sidebar.dart';

class ThreadPinShortcut extends StatefulWidget {
  const ThreadPinShortcut({super.key, required this.child});

  final Widget child;

  @override
  State<ThreadPinShortcut> createState() => _ThreadPinShortcutState();
}

class _ThreadPinShortcutState extends State<ThreadPinShortcut> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKeyEvent);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKeyEvent);
    super.dispose();
  }

  bool _onKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (!mounted) return false;

    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;

    final keyboard = HardwareKeyboard.instance;
    final platform = Theme.of(context).platform;
    final isApple =
        platform == TargetPlatform.macOS || platform == TargetPlatform.iOS;
    final shortcut =
        event.logicalKey == LogicalKeyboardKey.keyP &&
        keyboard.isShiftPressed &&
        !keyboard.isAltPressed &&
        (isApple
            ? keyboard.isMetaPressed && !keyboard.isControlPressed
            : keyboard.isControlPressed && !keyboard.isMetaPressed);
    if (!shortcut) return false;

    final appState = context.read<AppState>();
    if (appState.page == MainPage.settings ||
        appState.appMode != AppMode.agents ||
        appState.dialog != DialogKind.none) {
      return false;
    }
    final thread = _pinShortcutThread(appState);
    if (thread == null) return false;
    unawaited(appState.pinThread(thread.id, !thread.pinned));
    return true;
  }

  Thread? _pinShortcutThread(AppState state) {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext != null) {
      final tile = focusContext.findAncestorWidgetOfExactType<_ThreadTile>();
      if (tile != null) return tile.thread;
    }

    final activeId = state.activeThreadId;
    if (activeId == null) return null;
    for (final thread in state.threads) {
      if (thread.id == activeId) return thread;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
