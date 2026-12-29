import 'dart:async';
import 'dart:convert';

import 'package:async/async.dart';
import 'package:devinorium_frontend/browser/browser_session.dart';
import 'package:devinorium_frontend/browser/browser_panel.dart';
import 'package:devinorium_frontend/browser/browser_store.dart';
import 'package:devinorium_frontend/browser/browser_viewport.dart';
import 'package:devinorium_frontend/state/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class _FakeWebSocketSink extends DelegatingStreamSink<dynamic>
    implements WebSocketSink {
  _FakeWebSocketSink(super.sink);

  final sent = <dynamic>[];

  @override
  void add(dynamic event) {
    sent.add(event);
    super.add(event);
  }

  @override
  Future close([int? closeCode, String? closeReason]) => super.close();
}

class _FakeWebSocketChannel extends StreamChannelMixin<dynamic>
    implements WebSocketChannel {
  final _controller = StreamChannelController<dynamic>(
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
  Stream<dynamic> get stream => _controller.foreign.stream;

  @override
  late final WebSocketSink sink = _FakeWebSocketSink(_controller.foreign.sink);

  StreamSink<dynamic> get remoteSink => _controller.local.sink;
  _FakeWebSocketSink get sentSink => sink as _FakeWebSocketSink;

  List<Map<String, dynamic>> commands() => sentSink.sent
      .map((event) => jsonDecode(event as String) as Map<String, dynamic>)
      .toList();
}

class _FakeWebViewController implements BrowserWebViewController {
  _FakeWebViewController(this.events);

  final BrowserWebViewEvents events;
  final loads = <String>[];
  var backCount = 0;
  var forwardCount = 0;
  var reloadCount = 0;
  var stopCount = 0;
  String? current;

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
  Future<void> dispose() async {}

  @override
  Widget build(BuildContext context) =>
      Container(key: const ValueKey('browserNativeView'));
}

String stateMessage({
  String? activeTabId,
  List<Map<String, Object?>>? tabs,
  bool loading = false,
}) {
  return jsonEncode({
    'type': 'state',
    'browser': {
      'active_tab_id': activeTabId,
      'tabs':
          tabs ??
          [
            {
              'id': 'tab-1',
              'url': 'https://example.com/first',
              'title': 'First tab',
              'favicon': 'https://example.com/favicon.ico',
            },
            {
              'id': 'tab-2',
              'url': 'https://example.com/page',
              'title': 'Example',
              'can_go_back': true,
              'can_go_forward': true,
              'loading': loading,
            },
          ],
    },
  });
}

class _Harness {
  final store = BrowserPanelStore();
  final channels = <_FakeWebSocketChannel>[];
  final uris = <Uri>[];
  final webViews = <_FakeWebViewController>[];

  BrowserSessionClient makeSession(Uri uri, String? token) {
    uris.add(uri);
    final channel = _FakeWebSocketChannel();
    channels.add(channel);
    return BrowserSessionClient(
      uri: uri,
      token: token,
      connector: (_, {token}) => channel,
    );
  }

  BrowserWebViewController makeWebView(BrowserWebViewEvents events) {
    final view = _FakeWebViewController(events);
    webViews.add(view);
    return view;
  }
}

Widget _app(AppState state, _Harness h) => MaterialApp(
  home: ChangeNotifierProvider<AppState>.value(
    value: state,
    child: Scaffold(
      body: BrowserPanel(
        store: h.store,
        sessionFactory: h.makeSession,
        webViewFactory: h.makeWebView,
      ),
    ),
  ),
);

Future<_Harness> _openLivePanel(WidgetTester tester) async {
  final state = AppState.test(activeThreadId: 't1');
  final h = _Harness()..store.setOpen(true);
  addTearDown(state.dispose);
  addTearDown(h.store.dispose);
  await tester.pumpWidget(_app(state, h));
  await tester.pumpAndSettle();
  h.channels.single.remoteSink.add(stateMessage(activeTabId: 'tab-2'));
  await tester.pumpAndSettle();
  return h;
}

void main() {
  testWidgets('renders nothing while the store is closed', (tester) async {
    final state = AppState.test(activeThreadId: 't1');
    final h = _Harness();
    addTearDown(state.dispose);
    addTearDown(h.store.dispose);

    await tester.pumpWidget(_app(state, h));
    await tester.pumpAndSettle();

    expect(find.byType(BrowserPanel), findsOneWidget);
    expect(find.byIcon(Icons.public), findsNothing);
    expect(h.channels, isEmpty);
  });

  testWidgets('an open panel connects to the active thread', (tester) async {
    final state = AppState.test(activeThreadId: 't1');
    final h = _Harness()..store.setOpen(true);
    addTearDown(state.dispose);
    addTearDown(h.store.dispose);

    await tester.pumpWidget(_app(state, h));
    await tester.pumpAndSettle();

    expect(h.channels, hasLength(1));
    expect(h.uris.single.path, '/api/threads/t1/browser/ws');
  });

  testWidgets('zero tabs still shows the tab strip and home page', (
    tester,
  ) async {
    final state = AppState.test(activeThreadId: 't1');
    final h = _Harness()..store.setOpen(true);
    addTearDown(state.dispose);
    addTearDown(h.store.dispose);

    await tester.pumpWidget(_app(state, h));
    await tester.pumpAndSettle();
    h.channels.single.remoteSink.add(
      stateMessage(activeTabId: null, tabs: const []),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('browserNewTabButton')), findsOneWidget);
    expect(find.byKey(const ValueKey('browserHomeAddress')), findsOneWidget);
    expect(find.byKey(const ValueKey('browserNativeView')), findsNothing);
  });

  testWidgets('a tab state shows chrome and the native web view', (
    tester,
  ) async {
    final h = await _openLivePanel(tester);

    expect(find.byKey(const ValueKey('browserNativeView')), findsOneWidget);
    expect(find.text('Example'), findsOneWidget);
    expect(find.text('First tab'), findsOneWidget);
    expect(find.byKey(const ValueKey('browserAddressField')), findsOneWidget);
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('browserAddressField')),
    );
    expect(field.controller?.text, 'https://example.com/page');
    expect(h.webViews, hasLength(2));
    expect(h.webViews[0].loads, ['https://example.com/first']);
    expect(h.webViews[1].loads, ['https://example.com/page']);
  });

  testWidgets('tab strip sends select, close, and open tab commands', (
    tester,
  ) async {
    final h = await _openLivePanel(tester);

    await tester.tap(find.byKey(const ValueKey('browserTab-tab-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('browserCloseTab-tab-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('browserNewTabButton')));
    await tester.pumpAndSettle();

    final commands = h.channels.single.commands();
    expect(commands[0]['action'], 'select_tab');
    expect(commands[0]['tab_id'], 'tab-1');
    expect(commands[1]['action'], 'close_tab');
    expect(commands[1]['tab_id'], 'tab-1');
    expect(commands[2]['action'], 'open_tab');
  });

  testWidgets('closing every tab keeps browser chrome available', (
    tester,
  ) async {
    final h = await _openLivePanel(tester);

    h.channels.single.remoteSink.add(
      stateMessage(activeTabId: null, tabs: const []),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('browserNewTabButton')), findsOneWidget);
    expect(find.byKey(const ValueKey('browserNativeView')), findsNothing);
    expect(find.byKey(const ValueKey('browserHomeAddress')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('browserNewTabButton')));
    await tester.pumpAndSettle();
    expect(h.channels.single.commands().last['action'], 'open_tab');
  });

  testWidgets('navigation controls drive the native web view', (tester) async {
    final h = await _openLivePanel(tester);
    final active = h.webViews[1];

    await tester.tap(find.byKey(const ValueKey('browserBackButton')));
    await tester.tap(find.byKey(const ValueKey('browserForwardButton')));
    await tester.tap(find.byKey(const ValueKey('browserReloadButton')));
    await tester.pumpAndSettle();

    expect(active.backCount, 1);
    expect(active.forwardCount, 1);
    expect(active.reloadCount, 1);
    expect(
      h.channels.single.commands().where(
        (command) => ['back', 'forward', 'reload'].contains(command['action']),
      ),
      isEmpty,
    );
  });

  testWidgets('the address bar navigates the active tab through the session', (
    tester,
  ) async {
    final h = await _openLivePanel(tester);

    await tester.enterText(
      find.byKey(const ValueKey('browserAddressField')),
      'devinorium example',
    );
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();

    final navigate = h.channels.single.commands().lastWhere(
      (command) => command['action'] == 'navigate',
    );
    expect(navigate['tab_id'], 'tab-2');
    expect(
      navigate['url'],
      'https://www.google.com/search?q=devinorium%20example',
    );
  });

  testWidgets('the home page opens a tab when no tab exists', (tester) async {
    final state = AppState.test(activeThreadId: 't1');
    final h = _Harness()..store.setOpen(true);
    addTearDown(state.dispose);
    addTearDown(h.store.dispose);
    await tester.pumpWidget(_app(state, h));
    await tester.pumpAndSettle();
    h.channels.single.remoteSink.add(
      stateMessage(activeTabId: null, tabs: const []),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('browserHomeAddress')),
      'example.com',
    );
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();

    final command = h.channels.single.commands().single;
    expect(command['action'], 'open_tab');
    expect(command['url'], 'https://example.com');
  });
}
