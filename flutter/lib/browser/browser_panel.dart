import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../state/app_state.dart';
import 'browser_chrome.dart';
import 'browser_session.dart';
import 'browser_store.dart';
import 'browser_viewport.dart';
import 'browser_workspace.dart';

class BrowserPanel extends StatefulWidget {
  const BrowserPanel({
    super.key,
    required this.store,
    this.onClose,
    this.sessionFactory,
    this.webViewFactory,
  });

  final BrowserPanelStore store;
  final VoidCallback? onClose;
  final BrowserSessionClient Function(Uri uri, String? token)? sessionFactory;
  final BrowserWebViewFactory? webViewFactory;

  @override
  State<BrowserPanel> createState() => _BrowserPanelState();
}

class _BrowserPanelState extends State<BrowserPanel> {
  BrowserSessionClient? _session;
  BrowserWorkspaceController? _workspace;
  String? _sessionThreadId;
  int _connectGen = 0;
  bool _connectFailed = false;

  Future<void> _connect(AppState state, String threadId) async {
    final gen = ++_connectGen;
    try {
      final uri = await state.api.browserWebSocketUri(threadId);
      final token = await state.api.terminalToken;
      if (!mounted || gen != _connectGen || _sessionThreadId != threadId) {
        return;
      }
      final factory = widget.sessionFactory ?? widget.store.sessionFactory;
      final session =
          factory?.call(uri, token) ??
          BrowserSessionClient(uri: uri, token: token);
      _session = session;
      _workspace = BrowserWorkspaceController(
        session: session,
        webViewFactory: widget.webViewFactory ?? widget.store.webViewFactory,
      );
      setState(() {});
    } catch (_) {
      if (mounted && gen == _connectGen && _sessionThreadId == threadId) {
        setState(() => _connectFailed = true);
      }
    }
  }

  void _syncSession(AppState state, String? activeThreadId) {
    final threadId = widget.store.open ? activeThreadId : null;
    if (threadId == _sessionThreadId) return;
    _sessionThreadId = threadId;
    _connectGen++;
    _workspace?.dispose();
    _workspace = null;
    _session?.dispose();
    _session = null;
    _connectFailed = false;
    if (threadId != null) {
      _connect(state, threadId);
    }
  }

  @override
  void dispose() {
    _connectGen++;
    _workspace?.dispose();
    _session?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    final activeThreadId = context.select<AppState, String?>(
      (s) => s.activeThreadId,
    );

    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        _syncSession(state, activeThreadId);
        if (!widget.store.open) return const SizedBox.shrink();
        final workspace = _workspace;
        if (workspace == null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                _connectFailed
                    ? l10n(context).browserConnectionFailed
                    : l10n(context).loading,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          );
        }
        return ListenableBuilder(
          listenable: workspace,
          builder: (context, _) {
            final browser = workspace.session.browser;
            final status = workspace.session.status;
            final Widget body;
            if (status == BrowserSessionStatus.closed) {
              body = Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    l10n(context).browserConnectionFailed,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              );
            } else if (!browser.hasSnapshot) {
              body = Center(
                child: Text(
                  l10n(context).loading,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              );
            } else {
              body = BrowserWebViewArea(
                browser: browser,
                entries: workspace.entries,
                onOpenUrl: workspace.openUrl,
              );
            }
            return BrowserChrome(
              workspace: workspace,
              onClose: widget.onClose ?? () => widget.store.setOpen(false),
              child: body,
            );
          },
        );
      },
    );
  }
}
