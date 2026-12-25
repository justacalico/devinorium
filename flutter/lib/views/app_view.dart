import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../layout/dock_layout.dart';
import '../layout/layout_sync.dart';
import '../layout/thread_dock_store.dart';
import '../layout/thread_dock_workspace.dart';
import '../layout/workspace_dock.dart';
import '../state/app_state.dart';
import '../terminal/terminal_panel.dart';
import 'auth_panel.dart';
import 'drop_zone.dart';
import 'editor/editor_page.dart';
import 'settings_page.dart';
import 'sidebar.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final _mainKey = GlobalKey();
  final _chatKey = GlobalKey();
  final _threadDockStore = ThreadDockStore();
  bool _wasSidePanelOpen = false;
  bool _wasSidebarOpen = false;
  double _edgeDragDx = 0;
  double _panelDragDx = 0;

  static const double _overlayWidth = 300;

  @override
  void initState() {
    super.initState();
    unawaited(_threadDockStore.load());
  }

  @override
  void dispose() {
    _threadDockStore.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<ThreadDockStore>.value(
      value: _threadDockStore,
      child: Selector<AppState, ({bool sidePanelOpen, bool sidebarOpen, bool editor, bool authRequired})>(
        selector: (_, state) => (
          sidePanelOpen:
              state.filesPanelOpen ||
              state.gitPanelOpen ||
              state.reviewPanelOpen,
          sidebarOpen: state.sidebarOpen,
          editor: state.appMode == AppMode.editor,
          authRequired: state.authRequired,
        ),
        builder: (context, model, _) {
          if (model.authRequired) {
            return const Scaffold(body: AuthPanel());
          }
          final isNarrow = MediaQuery.of(context).size.width < 768;
          final state = context.read<AppState>();

          if (isNarrow) {
            // A stable key lets Flutter reparent this subtree (and preserve all
            // stateful descendants such as text controllers) when the layout
            // switches between narrow and wide, instead of rebuilding it.
            final main = DropZone(
              key: _mainKey,
              child: _MainArea(chatKey: _chatKey),
            );
            // Side panels live inside the unified sidebar, so opening one on a
            // narrow screen opens the sidebar overlay instead of a second panel.
            if (model.sidePanelOpen && !_wasSidePanelOpen) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                state.openSidebar();
              });
            }
            _wasSidePanelOpen = model.sidePanelOpen;

            if (_wasSidebarOpen && !model.sidebarOpen && model.sidePanelOpen) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (state.filesPanelOpen) state.closeFilesPanel();
                if (state.gitPanelOpen) state.closeGitPanel();
                if (state.reviewPanelOpen) state.closeReviewPanel();
              });
            }
            if (model.sidebarOpen && !_wasSidebarOpen) {
              // The slide-over covers whatever had focus; drop it so the soft
              // keyboard doesn't stay up over the sidebar on phones.
              FocusManager.instance.primaryFocus?.unfocus();
            }
            _wasSidebarOpen = model.sidebarOpen;

            final overlayWidth = math.min(
              _overlayWidth,
              MediaQuery.of(context).size.width * 0.85,
            );

            // The sidebar is a slide-over inside the body rather than a
            // Scaffold drawer: a drawer unmounts its subtree when it closes,
            // which would cancel drags started in it. Here the panel stays
            // mounted while sliding off-screen, so a thread dragged out of the
            // sidebar survives long enough to reach the composer drop target.
            return PanelLayoutSync(
              child: Scaffold(
                body: PopScope(
                  canPop: !model.sidebarOpen,
                  onPopInvokedWithResult: (didPop, _) {
                    if (!didPop) state.closeSidebar();
                  },
                  child: Stack(
                    children: [
                      main,
                      if (model.sidebarOpen)
                        Positioned.fill(
                          key: const ValueKey('sidebar-scrim'),
                          child: GestureDetector(
                            onTap: state.closeSidebar,
                            child: const ColoredBox(color: Colors.black38),
                          ),
                        ),
                      // Keys keep the panel element (and the whole Sidebar
                      // subtree, including in-progress Draggables) alive when the
                      // scrim and edge strip appear and disappear around it.
                      AnimatedPositioned(
                        key: const ValueKey('sidebar-panel'),
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        left: model.sidebarOpen ? 0 : -overlayWidth - 24,
                        top: 0,
                        bottom: 0,
                        width: overlayWidth,
                        child: GestureDetector(
                          onHorizontalDragStart: (_) => _panelDragDx = 0,
                          onHorizontalDragUpdate: (details) {
                            _panelDragDx += details.delta.dx;
                            if (_panelDragDx < -60) {
                              _panelDragDx = 0;
                              state.closeSidebar();
                            }
                          },
                          onHorizontalDragEnd: (_) => _panelDragDx = 0,
                          onHorizontalDragCancel: () => _panelDragDx = 0,
                          child: const Material(
                            elevation: 16,
                            child: Sidebar(),
                          ),
                        ),
                      ),
                      if (!model.sidebarOpen)
                        Positioned(
                          key: const ValueKey('sidebar-edge'),
                          left: 0,
                          top: 0,
                          bottom: 0,
                          width: 24,
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onHorizontalDragStart: (_) => _edgeDragDx = 0,
                            onHorizontalDragUpdate: (details) {
                              _edgeDragDx += details.delta.dx;
                              if (_edgeDragDx > 60) {
                                _edgeDragDx = 0;
                                state.openSidebar();
                              }
                            },
                            onHorizontalDragEnd: (_) => _edgeDragDx = 0,
                            onHorizontalDragCancel: () => _edgeDragDx = 0,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          }

          _wasSidePanelOpen = model.sidePanelOpen;
          _wasSidebarOpen = model.sidebarOpen;
          if (model.sidebarOpen) {
            // The overlay flag only means something on narrow screens; clear it
            // so coming back to a narrow layout doesn't reopen it unexpectedly.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              state.closeSidebar();
            });
          }

          return PanelLayoutSync(
            child: Scaffold(
              body: DropZone(
                key: _mainKey,
                child: WorkspaceDock(
                  workspace: model.editor
                      ? DockWorkspace.editor
                      : DockWorkspace.agents,
                  chatKey: _chatKey,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _MainArea extends StatelessWidget {
  const _MainArea({required this.chatKey});

  final GlobalKey chatKey;

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    return Selector<
      AppState,
      ({AppMode appMode, MainPage page, bool localServer})
    >(
      selector: (_, state) => (
        appMode: state.appMode,
        page: state.page,
        // The bundled "This device" server is the machine the app runs on, so
        // a "remote" terminal there is just a slower local one — hide it.
        localServer: state.multiServerState.activeProfile?.isLocal ?? false,
      ),
      builder: (context, model, _) {
        final page = model.appMode == AppMode.editor
            ? const EditorPage()
            : switch (model.page) {
                MainPage.threads => KeyedSubtree(
                  key: chatKey,
                  child: const ThreadDockWorkspace(),
                ),
                MainPage.settings => const SettingsPage(),
              };
        return Column(
          children: [
            Expanded(child: page),
            TerminalPanel(
              store: state.terminalStore,
              allowRemote: !model.localServer,
            ),
          ],
        );
      },
    );
  }
}
