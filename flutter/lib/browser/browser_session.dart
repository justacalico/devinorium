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
}

class BrowserSessionState {
  const BrowserSessionState({
    this.activeTabId = '',
    this.tabs = const [],
    this.hasSnapshot = false,
  });

  final String activeTabId;
  final List<BrowserTab> tabs;
  final bool hasSnapshot;

  BrowserTab? get activeTab {
    for (final tab in tabs) {
      if (tab.id == activeTabId) return tab;
    }
    return tabs.isEmpty ? null : tabs.first;
  }

  factory BrowserSessionState.fromJson(Map<String, dynamic> json) {
    final tabs = <BrowserTab>[];
    final rawTabs = json['tabs'];
    if (rawTabs is List) {
      for (final rawTab in rawTabs) {
        if (rawTab is Map) {
          tabs.add(BrowserTab.fromJson(Map<String, dynamic>.from(rawTab)));
        }
      }
    }
    return BrowserSessionState(
      activeTabId: json['active_tab_id'] is String
          ? json['active_tab_id'] as String
          : '',
      tabs: tabs,
      hasSnapshot: true,
    );
  }
}

enum BrowserSessionStatus { connecting, connected, closed }

class BrowserSessionClient extends ChangeNotifier {
  BrowserSessionClient({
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
  bool _reconnectScheduled = false;

  static const _maxReconnectAttempts = 5;
  static const _stableWindow = Duration(seconds: 10);
  static const _retryDelay = Duration(seconds: 2);

  BrowserSessionStatus _status = BrowserSessionStatus.connecting;
  BrowserSessionState _browser = const BrowserSessionState();

  BrowserSessionStatus get status => _status;
  BrowserSessionState get browser => _browser;

  void _connect() {
    if (_disposed) return;
    _reconnectScheduled = false;
    _status = BrowserSessionStatus.connecting;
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

  void _send(Map<String, Object?> command) {
    if (_disposed) return;
    _channel?.sink.add(jsonEncode(command));
  }

  void openTab([String url = '']) {
    _send({'action': 'open_tab', if (url.isNotEmpty) 'url': url});
  }

  void closeTab([String? tabId]) {
    _send({
      'action': 'close_tab',
      if (tabId != null && tabId.isNotEmpty) 'tab_id': tabId,
    });
  }

  void selectTab(String tabId) {
    if (tabId.isEmpty) return;
    _send({'action': 'select_tab', 'tab_id': tabId});
  }

  void navigate(String tabId, String url) {
    if (tabId.isEmpty || url.isEmpty) return;
    _send({'action': 'navigate', 'tab_id': tabId, 'url': url});
  }

  void updateMetadata(
    String tabId, {
    String? title,
    String? favicon,
    bool? canGoBack,
    bool? canGoForward,
    bool? loading,
  }) {
    if (tabId.isEmpty) return;
    _send({
      'action': 'metadata',
      'tab_id': tabId,
      'title': ?title,
      'favicon': ?favicon,
      'can_go_back': ?canGoBack,
      'can_go_forward': ?canGoForward,
      'loading': ?loading,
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
    if (msg['type'] != 'state') return;
    final rawBrowser = msg['browser'];
    if (rawBrowser is! Map) return;
    _browser = BrowserSessionState.fromJson(
      Map<String, dynamic>.from(rawBrowser),
    );
    _status = BrowserSessionStatus.connected;
    notifyListeners();
  }

  void _scheduleReconnect() {
    if (_disposed || _reconnectScheduled) return;
    _reconnectScheduled = true;
    _stabilityTimer?.cancel();
    _sub?.cancel();
    _sub = null;
    _channel = null;
    if (_reconnectAttempts >= _maxReconnectAttempts) {
      _status = BrowserSessionStatus.closed;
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
