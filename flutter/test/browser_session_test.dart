import 'dart:async';
import 'dart:convert';

import 'package:async/async.dart';
import 'package:devinorium_frontend/browser/browser_session.dart';
import 'package:flutter_test/flutter_test.dart';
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
}

void main() {
  test('decodes browser state and tab metadata', () async {
    final channel = _FakeWebSocketChannel();
    final session = BrowserSessionClient(
      uri: Uri.parse('ws://test/browser'),
      connector: (uri, {token}) => channel,
    );
    addTearDown(session.dispose);

    expect(session.status, BrowserSessionStatus.connecting);

    channel.remoteSink.add(
      jsonEncode({
        'type': 'state',
        'browser': {
          'active_tab_id': 'tab-2',
          'tabs': [
            {
              'id': 'tab-1',
              'url': 'https://example.com/first',
              'title': 'First',
              'favicon': 'https://example.com/favicon.ico',
              'can_go_back': true,
            },
            {
              'id': 'tab-2',
              'url': 'https://example.com/second',
              'title': 'Second',
              'can_go_forward': true,
              'loading': true,
            },
          ],
        },
      }),
    );
    await pumpEventQueue();

    expect(session.status, BrowserSessionStatus.connected);
    expect(session.browser.hasSnapshot, isTrue);
    expect(session.browser.tabs, hasLength(2));
    expect(session.browser.activeTabId, 'tab-2');
    expect(session.browser.activeTab?.title, 'Second');
    expect(session.browser.activeTab?.canGoForward, isTrue);
    expect(session.browser.activeTab?.loading, isTrue);
    expect(
      session.browser.tabs.first.favicon,
      'https://example.com/favicon.ico',
    );
  });

  test('an explicit empty tab list replaces the previous tabs', () async {
    final channel = _FakeWebSocketChannel();
    final session = BrowserSessionClient(
      uri: Uri.parse('ws://test/browser'),
      connector: (uri, {token}) => channel,
    );
    addTearDown(session.dispose);

    channel.remoteSink.add(
      jsonEncode({
        'type': 'state',
        'browser': {
          'active_tab_id': 'tab-1',
          'tabs': [
            {'id': 'tab-1', 'url': 'https://example.com', 'title': 'Example'},
          ],
        },
      }),
    );
    channel.remoteSink.add(
      jsonEncode({
        'type': 'state',
        'browser': {'active_tab_id': null, 'tabs': <Map<String, dynamic>>[]},
      }),
    );
    await pumpEventQueue();

    expect(session.browser.tabs, isEmpty);
    expect(session.browser.activeTab, isNull);
  });

  test('malformed and wrong messages are ignored', () async {
    final channel = _FakeWebSocketChannel();
    final session = BrowserSessionClient(
      uri: Uri.parse('ws://test/browser'),
      connector: (uri, {token}) => channel,
    );
    addTearDown(session.dispose);

    channel.remoteSink.add('not json');
    channel.remoteSink.add(jsonEncode({'type': 'frame', 'data': '!!!'}));
    channel.remoteSink.add([1, 2, 3]);
    await pumpEventQueue();

    expect(session.status, BrowserSessionStatus.connecting);
    expect(session.browser.hasSnapshot, isFalse);
  });

  test('sends tab and metadata commands without page inspection', () async {
    final channel = _FakeWebSocketChannel();
    final session = BrowserSessionClient(
      uri: Uri.parse('ws://test/browser'),
      connector: (uri, {token}) => channel,
    );
    addTearDown(session.dispose);

    session.openTab('https://example.com');
    session.selectTab('tab-1');
    session.closeTab('tab-1');
    session.navigate('tab-1', 'https://example.com/next');
    session.updateMetadata(
      'tab-1',
      title: 'Example',
      canGoBack: true,
      canGoForward: false,
      loading: false,
    );
    await pumpEventQueue();

    final sent = channel.sentSink.sent
        .map((event) => jsonDecode(event as String) as Map<String, dynamic>)
        .toList();
    expect(sent[0]['action'], 'open_tab');
    expect(sent[0]['url'], 'https://example.com');
    expect(sent[1]['action'], 'select_tab');
    expect(sent[2]['action'], 'close_tab');
    expect(sent[3]['action'], 'navigate');
    expect(sent[3]['tab_id'], 'tab-1');
    expect(sent[4]['action'], 'metadata');
    expect(sent[4]['title'], 'Example');
    expect(sent.any((command) => command.containsKey('data')), isFalse);
    expect(sent.any((command) => command['action'] == 'screenshot'), isFalse);
    expect(sent.any((command) => command['action'] == 'snapshot'), isFalse);
  });

  test('socket close reconnects after a delay', () async {
    var connects = 0;
    final channels = <_FakeWebSocketChannel>[];
    final session = BrowserSessionClient(
      uri: Uri.parse('ws://test/browser'),
      connector: (uri, {token}) {
        connects++;
        final c = _FakeWebSocketChannel();
        channels.add(c);
        return c;
      },
    );
    addTearDown(session.dispose);

    expect(connects, 1);
    channels.last.remoteSink.close();
    expect(session.status, isNot(BrowserSessionStatus.closed));

    await Future.delayed(const Duration(seconds: 3));
    expect(connects, 2);
  });
}
