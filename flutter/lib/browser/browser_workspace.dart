import 'dart:async';

import 'package:flutter/foundation.dart';

import 'browser_session.dart';
import 'browser_viewport.dart';

class BrowserWorkspaceController extends ChangeNotifier {
  BrowserWorkspaceController({
    required this.session,
    BrowserWebViewFactory? webViewFactory,
  }) : _webViewFactory = webViewFactory ?? defaultBrowserWebViewFactory {
    session.addListener(_syncViews);
    _syncViews();
  }

  final BrowserSessionClient session;
  final BrowserWebViewFactory _webViewFactory;
  final Map<String, BrowserWebViewEntry> entries = {};
  bool _disposed = false;

  void openUrl(String url) {
    final active = session.browser.activeTab;
    if (active == null) {
      session.openTab(url);
    } else {
      session.navigate(active.id, url);
    }
  }

  void openTab([String url = '']) => session.openTab(url);

  void closeTab(String tabId) => session.closeTab(tabId);

  void selectTab(String tabId) => session.selectTab(tabId);

  BrowserWebViewEntry? activeEntry() {
    final active = session.browser.activeTab;
    if (active == null) return null;
    return entries[active.id];
  }

  void goBack() {
    unawaited(activeEntry()?.controller.goBack() ?? Future.value());
  }

  void goForward() {
    unawaited(activeEntry()?.controller.goForward() ?? Future.value());
  }

  void reload() {
    unawaited(activeEntry()?.controller.reload() ?? Future.value());
  }

  void stopLoading() {
    unawaited(activeEntry()?.controller.stopLoading() ?? Future.value());
  }

  void _syncViews() {
    final tabs = session.browser.tabs;
    final ids = tabs.map((tab) => tab.id).toSet();
    for (final id in entries.keys.where((id) => !ids.contains(id)).toList()) {
      final entry = entries.remove(id);
      if (entry != null) _disposeEntry(entry);
    }
    for (final tab in tabs) {
      if (tab.id.isEmpty || tab.url.isEmpty) continue;
      var entry = entries[tab.id];
      if (entry == null) {
        final controller = _webViewFactory(
          BrowserWebViewEvents(
            onPageStarted: (url) => _pageStarted(tab.id, url),
            onPageFinished: (url) => _pageFinished(tab.id, url),
            onTitleChange: (title) => _titleChanged(tab.id, title),
            onUrlChange: (url) => _urlChanged(tab.id, url),
          ),
        );
        entry = BrowserWebViewEntry(tabId: tab.id, controller: controller);
        entries[tab.id] = entry;
      }
      if (entry.currentUrl == tab.url) {
        entry.requestedUrl = tab.url;
      } else if (entry.requestedUrl != tab.url) {
        entry.requestedUrl = tab.url;
        unawaited(entry.controller.loadRequest(tab.url));
      }
    }
    if (!_disposed) notifyListeners();
  }

  BrowserTab? _tab(String tabId) {
    for (final tab in session.browser.tabs) {
      if (tab.id == tabId) return tab;
    }
    return null;
  }

  void _pageStarted(String tabId, String url) {
    if (url.isEmpty) return;
    final entry = entries[tabId];
    if (entry == null) return;
    entry.currentUrl = url;
    if (_tab(tabId)?.url != url) {
      session.navigate(tabId, url);
    }
    session.updateMetadata(tabId, loading: true);
  }

  void _urlChanged(String tabId, String url) {
    unawaited(_syncUrlChange(tabId, url));
  }

  Future<void> _syncUrlChange(String tabId, String url) async {
    if (url.isEmpty) return;
    final entry = entries[tabId];
    if (entry == null) return;
    entry.currentUrl = url;
    if (_tab(tabId)?.url != url) {
      session.navigate(tabId, url);
    }
    final back = await entry.controller.canGoBack();
    final forward = await entry.controller.canGoForward();
    if (!entries.containsKey(tabId)) return;
    session.updateMetadata(tabId, canGoBack: back, canGoForward: forward);
  }

  void _pageFinished(String tabId, String url) {
    unawaited(_finishPage(tabId, url));
  }

  Future<void> _finishPage(String tabId, String url) async {
    final entry = entries[tabId];
    if (entry == null) return;
    final current = await entry.controller.currentUrl() ?? url;
    if (current.isNotEmpty) entry.currentUrl = current;
    final back = await entry.controller.canGoBack();
    final forward = await entry.controller.canGoForward();
    if (!entries.containsKey(tabId)) return;
    if (current.isNotEmpty && _tab(tabId)?.url != current) {
      session.navigate(tabId, current);
    }
    session.updateMetadata(
      tabId,
      canGoBack: back,
      canGoForward: forward,
      loading: false,
    );
  }

  void _titleChanged(String tabId, String title) {
    if (!entries.containsKey(tabId)) return;
    session.updateMetadata(tabId, title: title);
  }

  void _disposeEntry(BrowserWebViewEntry entry) {
    unawaited(entry.controller.dispose().catchError((Object _) {}));
  }

  @override
  void dispose() {
    _disposed = true;
    session.removeListener(_syncViews);
    for (final entry in entries.values) {
      _disposeEntry(entry);
    }
    entries.clear();
    super.dispose();
  }
}
