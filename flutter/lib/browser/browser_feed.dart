import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../terminal/web_socket_factory.dart';

class BrowserTab {
  const BrowserTab({
    required this.id,
    this.url = '',
    this.title = '',
    this.favicon = '',
    this.canGoBack = false,
    this.canGoForward = false,
    this.loading = false,
  });

  final String id;
  final String url;
  final String title;
  final String favicon;
  final bool canGoBack;
  final bool canGoForward;
  final bool loading;

  factory BrowserTab.fromJson(Map<String, dynamic> json) {
    return BrowserTab(
      id: json['id'] is String ? json['id'] as String : '',
      url: json['url'] is String ? json['url'] as String : '',
      title: json['title'] is String ? json['title'] as String : '',
      favicon: json['favicon'] is String ? json['favicon'] as String : '',
      canGoBack: json['can_go_back'] == true,
      canGoForward: json['can_go_forward'] == true,
      loading: json['loading'] == true,
    );
  }

  BrowserTab merge(BrowserTab next) {
    return BrowserTab(
      id: next.id.isNotEmpty ? next.id : id,
      url: next.url.isNotEmpty ? next.url : url,
      title: next.title.isNotEmpty ? next.title : title,
      favicon: next.favicon.isNotEmpty ? next.favicon : favicon,
      canGoBack: next.canGoBack,
      canGoForward: next.canGoForward,
      loading: next.loading,
    );
  }
}

class BrowserFrame {
  const BrowserFrame({
    this.frame,
    this.url = '',
    this.title = '',
    this.activeTabId = '',
    this.tabs = const [],
    this.hasTabList = false,
  });

  final Uint8List? frame;
  final String url;
  final String title;
  final String activeTabId;
  final List<BrowserTab> tabs;
  final bool hasTabList;

  BrowserTab? get activeTab {
    for (final tab in tabs) {
      if (tab.id == activeTabId) return tab;
    }
    return tabs.isEmpty ? null : tabs.first;
  }

  BrowserFrame merge(BrowserFrame next) {
    if (next.hasTabList) {
      return BrowserFrame(
        frame: next.frame ?? frame,
        url: next.url,
        title: next.title,
        activeTabId: next.activeTabId,
        tabs: next.tabs,
        hasTabList: true,
      );
    }
    final mergedTabs = tabs.map((tab) {
      if (tab.id != next.activeTabId) return tab;
      return tab.merge(
        BrowserTab(
          id: tab.id,
          url: next.url,
          title: next.title,
          canGoBack: next.activeTab?.canGoBack ?? tab.canGoBack,
          canGoForward: next.activeTab?.canGoForward ?? tab.canGoForward,
          loading: next.activeTab?.loading ?? tab.loading,
        ),
      );
    }).toList();
    return BrowserFrame(
      frame: next.frame ?? frame,
      url: next.url.isNotEmpty ? next.url : url,
      title: next.title.isNotEmpty ? next.title : title,
      activeTabId: next.activeTabId.isNotEmpty ? next.activeTabId : activeTabId,
      tabs: mergedTabs,
      hasTabList: hasTabList,
    );
  }
}

enum BrowserFeedStatus { connecting, live, idle, closed }

class BrowserFeedClient extends ChangeNotifier {
  BrowserFeedClient({
    required this.uri,
    this.token,
    WebSocketChannel Function(Uri, {String? token})? connector,
  }) : _connector = connector ?? connectTerminalWebSocket {
    _connect();
  }

  final Uri uri;
  final String? token;

  final WebSocketChannel Function(Uri, {String? token}) _connector;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  Timer? _reconnectTimer;
  Timer? _stabilityTimer;
  int _reconnectAttempts = 0;
  bool _disposed = false;

  static const _maxReconnectAttempts = 5;
  static const _stableWindow = Duration(seconds: 10);
  static const _retryDelay = Duration(seconds: 2);

  BrowserFeedStatus _status = BrowserFeedStatus.connecting;
  BrowserFrame _frame = const BrowserFrame();

  BrowserFeedStatus get status => _status;
  BrowserFrame get frame => _frame;

  bool _reconnectScheduled = false;

  void _connect() {
    if (_disposed) return;
    _reconnectScheduled = false;
    _status = BrowserFeedStatus.connecting;
    notifyListeners();
    try {
      _channel = _connector(uri, token: token);
    } catch (_) {
      _scheduleReconnect();
      return;
    }
    _stabilityTimer?.cancel();
    _stabilityTimer = Timer(_stableWindow, () {
      _reconnectAttempts = 0;
    });
    _sub = _channel!.stream.listen(
      _onMessage,
      onDone: _scheduleReconnect,
      onError: (_) => _scheduleReconnect(),
      cancelOnError: false,
    );
  }

  void _send(Map<String, Object?> control) {
    if (_disposed) return;
    _channel?.sink.add(jsonEncode({'type': 'command', ...control}));
  }

  void newTab([String url = '']) => _send({'action': 'new_tab', 'url': url});

  void closeTab(String tabId) =>
      _send({'action': 'close_tab', 'tab_id': tabId});

  void selectTab(String tabId) =>
      _send({'action': 'select_tab', 'tab_id': tabId});

  void navigate(String url) => _send({'action': 'navigate', 'url': url});

  void back() => _send({'action': 'back'});

  void forward() => _send({'action': 'forward'});

  void reload() => _send({'action': 'reload'});

  void stop() => _send({'action': 'stop'});

  void mouse({
    required String kind,
    required double x,
    required double y,
    String button = 'none',
    int buttons = 0,
    int clickCount = 0,
    double deltaX = 0,
    double deltaY = 0,
    bool ctrl = false,
    bool shift = false,
    bool alt = false,
    bool meta = false,
  }) {
    _send({
      'action': 'mouse',
      'event_type': kind,
      'x': x,
      'y': y,
      'button': button,
      'buttons': buttons,
      'click_count': clickCount,
      'delta_x': deltaX,
      'delta_y': deltaY,
      'ctrl': ctrl,
      'shift': shift,
      'alt': alt,
      'meta': meta,
    });
  }

  void key({
    required String kind,
    required String key,
    String text = '',
    bool ctrl = false,
    bool shift = false,
    bool alt = false,
    bool meta = false,
  }) {
    _send({
      'action': 'key',
      'event_type': kind,
      'key': key,
      'text': text,
      'ctrl': ctrl,
      'shift': shift,
      'alt': alt,
      'meta': meta,
    });
  }

  void _onMessage(dynamic raw) {
    if (raw is! String) return;
    final Map<String, dynamic> msg;
    try {
      msg = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    switch (msg['type']) {
      case 'frame':
        Uint8List? image;
        final data = msg['data'];
        if (data is String && data.isNotEmpty) {
          try {
            image = base64Decode(data);
          } catch (_) {
            image = null;
          }
        }
        final tabs = <BrowserTab>[];
        final rawTabs = msg['tabs'];
        final hasTabList = rawTabs is List;
        if (rawTabs is List) {
          for (final rawTab in rawTabs) {
            if (rawTab is Map<String, dynamic>) {
              tabs.add(BrowserTab.fromJson(rawTab));
            } else if (rawTab is Map) {
              tabs.add(BrowserTab.fromJson(Map<String, dynamic>.from(rawTab)));
            }
          }
        }
        final activeId = msg['active_tab_id'];
        final tabId = msg['tab_id'];
        final url = msg['url'];
        final title = msg['title'];
        final favicon = msg['favicon'];
        final selectedId = activeId is String && activeId.isNotEmpty
            ? activeId
            : tabId is String
            ? tabId
            : '';
        if (tabs.isEmpty && selectedId.isNotEmpty) {
          tabs.add(
            BrowserTab(
              id: selectedId,
              url: url is String ? url : '',
              title: title is String ? title : '',
              favicon: favicon is String ? favicon : '',
              canGoBack: msg['can_go_back'] == true,
              canGoForward: msg['can_go_forward'] == true,
              loading: msg['loading'] == true,
            ),
          );
        }
        _frame = _frame.merge(
          BrowserFrame(
            frame: image,
            url: url is String ? url : '',
            title: title is String ? title : '',
            activeTabId: selectedId,
            tabs: tabs,
            hasTabList: hasTabList || tabs.isNotEmpty,
          ),
        );
        _status = BrowserFeedStatus.live;
        notifyListeners();
      case 'status':
        if (msg['state'] == 'idle' && _frame.frame == null) {
          _status = BrowserFeedStatus.idle;
          notifyListeners();
        }
    }
  }

  void _scheduleReconnect() {
    if (_disposed || _reconnectScheduled) return;
    _reconnectScheduled = true;
    _stabilityTimer?.cancel();
    _sub?.cancel();
    _sub = null;
    _channel = null;
    if (_reconnectAttempts >= _maxReconnectAttempts) {
      _status = BrowserFeedStatus.closed;
      notifyListeners();
      return;
    }
    _reconnectAttempts++;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(_retryDelay, _connect);
  }

  @override
  void dispose() {
    _disposed = true;
    _reconnectTimer?.cancel();
    _stabilityTimer?.cancel();
    _sub?.cancel();
    _channel?.sink.close();
    super.dispose();
  }
}
