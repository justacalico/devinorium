import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'l10n/localized_core_strings.dart';
import 'l10n/l10n.dart';
import 'utils/debug_log.dart';
import 'utils/isolation.dart';
import 'services/pwa_chrome.dart';
import 'services/quit_handler.dart';
import 'services/window_service.dart';
import 'layout/layout_store.dart';
import 'state/app_state.dart';
import 'state/zoom_controller.dart';
import 'theme/theme.dart';
import 'views/app_view.dart';
import 'views/dev_merge_request_dialog.dart';
import 'views/dialogs.dart';
import 'views/sidebar.dart';
import 'widgets/desktop_zoom.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  debugLogSink = debugPrint;
  debugLogEnabled = kDebugMode;
  useLocalizedCoreStrings();
  await initializeWindow();

  final themeProvider = ThemeProvider();
  final zoomController = ZoomController();
  final layoutStore = LayoutStore();
  await Future.wait([
    themeProvider.loadInitial(),
    if (ZoomController.isDesktop) zoomController.load(),
    layoutStore.load(),
    AppFonts.loadBundledCjkFont(),
  ]);

  final appState = AppState();
  appState.bootstrap().catchError((Object e, StackTrace _) {
    debugLogFailure('main.bootstrap', e);
  });
  await installQuitHandler(() async {
    try {
      await layoutStore.flush().timeout(const Duration(seconds: 2));
    } catch (_) {}
    await appState.shutdown();
  });

  runApp(
    DevinoriumApp(
      appState: appState,
      themeProvider: themeProvider,
      zoomController: zoomController,
      layoutStore: layoutStore,
    ),
  );
}

class DevinoriumApp extends StatefulWidget {
  final AppState appState;
  final ThemeProvider themeProvider;
  final ZoomController zoomController;
  final LayoutStore? layoutStore;

  const DevinoriumApp({
    super.key,
    required this.appState,
    required this.themeProvider,
    required this.zoomController,
    this.layoutStore,
  });

  @override
  State<DevinoriumApp> createState() => _DevinoriumAppState();
}

class _DevinoriumAppState extends State<DevinoriumApp>
    with WidgetsBindingObserver {
  AppLifecycleState? _lastLifecycleState;
  late final LayoutStore _layouts;
  var _ownsLayouts = false;

  @override
  void initState() {
    super.initState();
    final provided = widget.layoutStore;
    if (provided == null) {
      _layouts = LayoutStore();
      _ownsLayouts = true;
      unawaited(_layouts.load());
    } else {
      _layouts = provided;
    }
    _updateBrightness();
    widget.themeProvider.addListener(_syncPwaChrome);
    _syncPwaChrome();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    widget.themeProvider.removeListener(_syncPwaChrome);
    WidgetsBinding.instance.removeObserver(this);
    if (_ownsLayouts) _layouts.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final previous = _lastLifecycleState;
    _lastLifecycleState = state;
    if (state == AppLifecycleState.detached) {
      unawaited(_layouts.flush());
    }
    widget.appState.noteLifecycleState(state);
    if (state == AppLifecycleState.resumed &&
        previous != null &&
        previous != AppLifecycleState.resumed) {
      widget.appState.handleAppResumed();
    }
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    // Quit gestures that bypass the window close path (Cmd+Q on macOS) land
    // here instead; still run the orderly cleanup before exiting.
    try {
      await _layouts.flush().timeout(const Duration(seconds: 2));
    } catch (_) {}
    try {
      await widget.appState.shutdown().timeout(const Duration(seconds: 5));
    } catch (_) {}
    return AppExitResponse.exit;
  }

  @override
  void didChangePlatformBrightness() {
    _updateBrightness();
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    widget.appState.handleLocalesChanged(locales);
  }

  void _updateBrightness() {
    final brightness =
        WidgetsBinding.instance.platformDispatcher.platformBrightness;
    widget.themeProvider.setPlatformBrightness(brightness);
  }

  void _syncPwaChrome() {
    final provider = widget.themeProvider;
    final theme = provider.isActiveDark
        ? provider.darkTheme
        : provider.lightTheme;
    syncPwaChrome(
      theme.colorScheme.surface,
      theme.brightness == Brightness.dark,
    );
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AppState>.value(value: widget.appState),
        ChangeNotifierProvider<ThemeProvider>.value(
          value: widget.themeProvider,
        ),
        ChangeNotifierProvider<ZoomController>.value(
          value: widget.zoomController,
        ),
        ChangeNotifierProvider<LayoutStore>.value(value: _layouts),
      ],
      child: Builder(
        builder: (context) {
          final locale = context.select<AppState, Locale>(
            (state) => state.locale,
          );
          final theme = context.watch<ThemeProvider>();
          return MaterialApp(
            onGenerateTitle: (context) => l10n(context).appTitle,
            debugShowCheckedModeBanner: false,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: locale,
            theme: theme.lightTheme,
            darkTheme: theme.darkTheme,
            themeMode: theme.themeMode,
            builder: (context, child) =>
                DesktopZoom(child: child ?? const SizedBox.shrink()),
            home: const DevMergeRequestWrapper(child: RootScaffold()),
          );
        },
      ),
    );
  }
}

class RootScaffold extends StatelessWidget {
  const RootScaffold({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarBrightness: dark ? Brightness.dark : Brightness.light,
        statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
        systemStatusBarContrastEnforced: false,
        systemNavigationBarColor: theme.scaffoldBackgroundColor,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarIconBrightness: dark
            ? Brightness.light
            : Brightness.dark,
        systemNavigationBarContrastEnforced: false,
      ),
      child: ColoredBox(
        color: theme.scaffoldBackgroundColor,
        child: Selector<AppState, AppView>(
          selector: (_, state) => state.view,
          builder: (context, view, _) {
            final Widget body = switch (view) {
              AppView.loading => const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              ),
              AppView.app => const AppShell(),
            };

            return SafeArea(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ThreadPinShortcut(child: body),
                  const _DialogOverlay(),
                  const _GlobalErrorBanner(),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _DialogOverlay extends StatelessWidget {
  const _DialogOverlay();

  @override
  Widget build(BuildContext context) {
    return Selector<AppState, DialogKind>(
      selector: (_, state) => state.dialog,
      builder: (context, dialog, _) {
        if (dialog == DialogKind.none) return const SizedBox.shrink();
        return const DialogLayer();
      },
    );
  }
}

class _GlobalErrorBanner extends StatelessWidget {
  const _GlobalErrorBanner();

  @override
  Widget build(BuildContext context) {
    return Selector<AppState, String>(
      selector: (_, state) => state.globalError,
      builder: (context, globalError, _) {
        if (globalError.isEmpty) return const SizedBox.shrink();
        final state = context.read<AppState>();
        return Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Material(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline,
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      isolationFailureText(l10n(context), globalError) ??
                          globalError,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: state.clearGlobalError,
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
