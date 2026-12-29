import 'dart:async';
import 'dart:convert';

import 'package:async/async.dart';
import 'package:devinorium_frontend/browser/browser_session.dart';
import 'package:devinorium_frontend/browser/browser_viewport.dart';
import 'package:devinorium_frontend/browser/browser_workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _Sink extends DelegatingStreamSink<dynamic> implements WebSocketSink {
  _Sink(super.sink);

  final sent = <dynamic>[];

  @override
  void add(dynamic event) {
    sent.add(event);
    super.add(event);
  }

  @override
  Future close([int? closeCode, String? closeReason]) => super.close();
}

class _Channel extends StreamChannelMixin<dynamic> implements WebSocketChannel {
  final controller = StreamChannelController<dynamic>(
    sync: true,
    allowForeignErrors: false,
  );

  @override
  String? get protocol => null;

  @override
  int? get closeCode => null;

  @override
  String? get closeReason => null;

  @override
  Future<void> get ready => Future.value();

  @override
  Stream<dynamic> get stream => controller.foreign.stream;

  @override
  late final WebSocketSink sink = _Sink(controller.foreign.sink);

  StreamSink<dynamic> get remoteSink => controller.local.sink;

  List<Map<String, dynamic>> commands() => (sink as _Sink).sent
      .map((event) => jsonDecode(event as String) as Map<String, dynamic>)
      .toList();
}

class _WebView implements BrowserWebViewController {
  _WebView(this.events);

  final BrowserWebViewEvents events;
  final loads = <String>[];
  String? current;
  var backCount = 0;
  var forwardCount = 0;
  var reloadCount = 0;
  var stopCount = 0;
  var disposeCount = 0;

  @override
  Future<void> loadRequest(String url) async {
    loads.add(url);
    current = url;
  }

  @override
  Future<void> goBack() async {
    backCount++;
  }

  @override
  Future<void> goForward() async {
    forwardCount++;
  }

  @override
  Future<void> reload() async {
    reloadCount++;
  }

  @override
  Future<void> stopLoading() async {
    stopCount++;
  }

  @override
  Future<bool> canGoBack() async => true;

  @override
  Future<bool> canGoForward() async => false;

  @override
  Future<String?> currentUrl() async => current;

  @override
  Future<void> dispose() async {
    disposeCount++;
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

void _state(
  _Channel channel, {
  String? activeTabId,
  required List<Map<String, Object?>> tabs,
}) {
  channel.remoteSink.add(
    jsonEncode({
      'type': 'state',
      'browser': {'active_tab_id': activeTabId, 'tabs': tabs},
    }),
  );
}

void main() {
  test('creates one native view per tab and loads its url', () async {
    final channel = _Channel();
    final session = BrowserSessionClient(
      uri: Uri.parse('ws://test/browser'),
      connector: (_, {token}) => channel,
    );
    final views = <_WebView>[];
    final workspace = BrowserWorkspaceController(
      session: session,
      webViewFactory: (events) {
        final view = _WebView(events);
        views.add(view);
        return view;
      },
    );
    addTearDown(workspace.dispose);
    addTearDown(session.dispose);

    _state(
      channel,
      activeTabId: 'tab-1',
      tabs: [
        {'id': 'tab-1', 'url': 'https://example.com', 'title': 'Example'},
      ],
    );
    await pumpEventQueue();

    expect(views, hasLength(1));
    expect(views.single.loads, ['https://example.com']);
    expect(workspace.entries.keys, ['tab-1']);
  });

  test('a user navigation inside the webview is not reloaded', () async {
    final channel = _Channel();
    final session = BrowserSessionClient(
      uri: Uri.parse('ws://test/browser'),
      connector: (_, {token}) => channel,
    );
    final views = <_WebView>[];
    final workspace = BrowserWorkspaceController(
      session: session,
      webViewFactory: (events) {
        final view = _WebView(events);
        views.add(view);
        return view;
      },
    );
    addTearDown(workspace.dispose);
    addTearDown(session.dispose);

    _state(
      channel,
      activeTabId: 'tab-1',
      tabs: [
        {'id': 'tab-1', 'url': 'https://example.com', 'title': 'Example'},
      ],
    );
    await pumpEventQueue();
    final view = views.single;
    view.events.onPageStarted?.call('https://example.com/linked');
    await pumpEventQueue();

    var commands = channel.commands();
    final navigate = commands.singleWhere(
      (command) => command['action'] == 'navigate',
    );
    expect(navigate['tab_id'], 'tab-1');
    expect(navigate['url'], 'https://example.com/linked');

    _state(
      channel,
      activeTabId: 'tab-1',
      tabs: [
        {'id': 'tab-1', 'url': 'https://example.com/linked', 'title': 'Linked'},
      ],
    );
    await pumpEventQueue();

    expect(view.loads, ['https://example.com']);
  });

  test('spa url changes update navigation metadata', () async {
    final channel = _Channel();
    final session = BrowserSessionClient(
      uri: Uri.parse('ws://test/browser'),
      connector: (_, {token}) => channel,
    );
    final views = <_WebView>[];
    final workspace = BrowserWorkspaceController(
      session: session,
      webViewFactory: (events) {
        final view = _WebView(events);
        views.add(view);
        return view;
      },
    );
    addTearDown(workspace.dispose);
    addTearDown(session.dispose);

    _state(
      channel,
      activeTabId: 'tab-1',
      tabs: [
        {'id': 'tab-1', 'url': 'https://example.com', 'title': 'Example'},
      ],
    );
    await pumpEventQueue();
    views.single.events.onUrlChange?.call('https://example.com/spa');
    await pumpEventQueue();

    final commands = channel.commands();
    final navigate = commands.singleWhere(
      (command) => command['action'] == 'navigate',
    );
    expect(navigate['url'], 'https://example.com/spa');
    final metadata = commands.singleWhere(
      (command) => command['action'] == 'metadata',
    );
    expect(metadata['can_go_back'], isTrue);
    expect(metadata['can_go_forward'], isFalse);
    expect(metadata.containsKey('loading'), isFalse);
  });

  test('finishing navigation reports only metadata', () async {
    final channel = _Channel();
    final session = BrowserSessionClient(
      uri: Uri.parse('ws://test/browser'),
      connector: (_, {token}) => channel,
    );
    final views = <_WebView>[];
    final workspace = BrowserWorkspaceController(
      session: session,
      webViewFactory: (events) {
        final view = _WebView(events);
        views.add(view);
        return view;
      },
    );
    addTearDown(workspace.dispose);
    addTearDown(session.dispose);

    _state(
      channel,
      activeTabId: 'tab-1',
      tabs: [
        {'id': 'tab-1', 'url': 'https://example.com', 'title': 'Example'},
      ],
    );
    await pumpEventQueue();
    views.single.events.onPageFinished?.call('https://example.com');
    await pumpEventQueue();

    final metadata = channel.commands().lastWhere(
      (command) => command['action'] == 'metadata',
    );
    expect(metadata['tab_id'], 'tab-1');
    expect(metadata['can_go_back'], isTrue);
    expect(metadata['can_go_forward'], isFalse);
    expect(metadata['loading'], isFalse);
    expect(metadata.containsKey('snapshot'), isFalse);
    expect(metadata.containsKey('screenshot'), isFalse);
  });

  test('closed tabs drop their native view entry', () async {
    final channel = _Channel();
    final session = BrowserSessionClient(
      uri: Uri.parse('ws://test/browser'),
      connector: (_, {token}) => channel,
    );
    final views = <_WebView>[];
    final workspace = BrowserWorkspaceController(
      session: session,
      webViewFactory: (events) {
        final view = _WebView(events);
        views.add(view);
        return view;
      },
    );
    addTearDown(workspace.dispose);
    addTearDown(session.dispose);

    _state(
      channel,
      activeTabId: 'tab-1',
      tabs: [
        {'id': 'tab-1', 'url': 'https://example.com', 'title': 'Example'},
      ],
    );
    await pumpEventQueue();
    expect(workspace.entries, hasLength(1));

    _state(channel, activeTabId: null, tabs: const []);
    await pumpEventQueue();

    expect(workspace.entries, isEmpty);
    expect(views.single.disposeCount, 1);
  });
}
