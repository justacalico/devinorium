import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_all/webview_all.dart';

import '../l10n/l10n.dart';
import 'browser_session.dart';
import 'browser_home.dart';

class BrowserWebViewEvents {
  const BrowserWebViewEvents({
    this.onPageStarted,
    this.onPageFinished,
    this.onTitleChange,
    this.onUrlChange,
  });

  final void Function(String url)? onPageStarted;
  final void Function(String url)? onPageFinished;
  final void Function(String title)? onTitleChange;
  final void Function(String url)? onUrlChange;
}

abstract class BrowserWebViewController {
  Future<void> loadRequest(String url);
  Future<void> goBack();
  Future<void> goForward();
  Future<void> reload();
  Future<void> stopLoading();
  Future<bool> canGoBack();
  Future<bool> canGoForward();
  Future<String?> currentUrl();
  Future<void> dispose();
  Widget build(BuildContext context);
}

typedef BrowserWebViewFactory =
    BrowserWebViewController Function(BrowserWebViewEvents events);

class NativeBrowserWebViewController implements BrowserWebViewController {
  NativeBrowserWebViewController(BrowserWebViewEvents events)
    : _controller = WebViewController() {
    unawaited(
      _controller
          .setJavaScriptMode(JavaScriptMode.unrestricted)
          .catchError((Object _) {}),
    );
    unawaited(
      _controller
          .setPopupPolicy(WebViewPopupWindowPolicy.sameView)
          .catchError((Object _) {}),
    );
    if (!kIsWeb) {
      unawaited(
        _controller
            .setBackgroundColor(const Color(0xffffffff))
            .catchError((Object _) {}),
      );
    }
    unawaited(
      _controller
          .setNavigationDelegate(
            NavigationDelegate(
              onPageStarted: events.onPageStarted,
              onPageFinished: events.onPageFinished,
              onTitleChange: events.onTitleChange,
              onUrlChange: (change) =>
                  events.onUrlChange?.call(change.url ?? ''),
            ),
          )
          .catchError((Object _) {}),
    );
  }

  final WebViewController _controller;

  @override
  Future<void> loadRequest(String url) {
    return _controller.loadRequest(Uri.parse(url)).catchError((Object _) {});
  }

  @override
  Future<void> goBack() => _controller.goBack().catchError((Object _) {});

  @override
  Future<void> goForward() => _controller.goForward().catchError((Object _) {});

  @override
  Future<void> reload() => _controller.reload().catchError((Object _) {});

  @override
  Future<void> stopLoading() =>
      _controller.stopLoading().catchError((Object _) {});

  @override
  Future<bool> canGoBack() =>
      _controller.canGoBack().catchError((Object _) => false);

  @override
  Future<bool> canGoForward() =>
      _controller.canGoForward().catchError((Object _) => false);

  @override
  Future<String?> currentUrl() =>
      _controller.currentUrl().catchError((Object _) => null);

  @override
  Future<void> dispose() =>
      _controller.platform.closeWebViewSession().catchError((Object _) {});

  @override
  Widget build(BuildContext context) => WebViewWidget(controller: _controller);
}

class UnsupportedBrowserWebViewController implements BrowserWebViewController {
  UnsupportedBrowserWebViewController(this.events);

  final BrowserWebViewEvents events;
  String? _url;

  @override
  Future<void> loadRequest(String url) async {
    _url = url;
    events.onPageStarted?.call(url);
    events.onPageFinished?.call(url);
  }

  @override
  Future<void> goBack() async {}

  @override
  Future<void> goForward() async {}

  @override
  Future<void> reload() async {}

  @override
  Future<void> stopLoading() async {}

  @override
  Future<bool> canGoBack() async => false;

  @override
  Future<bool> canGoForward() async => false;

  @override
  Future<String?> currentUrl() async => _url;

  @override
  Future<void> dispose() async {}

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          l10n(context).browserUnavailable,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

BrowserWebViewController defaultBrowserWebViewFactory(
  BrowserWebViewEvents events,
) {
  try {
    return NativeBrowserWebViewController(events);
  } catch (_) {
    return UnsupportedBrowserWebViewController(events);
  }
}

class BrowserWebViewEntry {
  BrowserWebViewEntry({required this.tabId, required this.controller});

  final String tabId;
  final BrowserWebViewController controller;
  String requestedUrl = '';
  String currentUrl = '';
}

class BrowserWebViewArea extends StatelessWidget {
  const BrowserWebViewArea({
    super.key,
    required this.browser,
    required this.entries,
    required this.onOpenUrl,
  });

  final BrowserSessionState browser;
  final Map<String, BrowserWebViewEntry> entries;
  final ValueChanged<String> onOpenUrl;

  @override
  Widget build(BuildContext context) {
    final active = browser.activeTab;
    if (active == null || active.url.isEmpty) {
      return BrowserHome(onOpenUrl: onOpenUrl);
    }
    final visibleEntries = <BrowserWebViewEntry>[];
    for (final tab in browser.tabs) {
      final entry = entries[tab.id];
      if (entry != null) visibleEntries.add(entry);
    }
    final activeIndex = visibleEntries.indexWhere(
      (entry) => entry.tabId == active.id,
    );
    if (activeIndex < 0) return const SizedBox.expand();
    return IndexedStack(
      index: activeIndex,
      children: [
        for (final entry in visibleEntries)
          KeyedSubtree(
            key: ValueKey('browserTabView:${entry.tabId}'),
            child: entry.controller.build(context),
          ),
      ],
    );
  }
}
