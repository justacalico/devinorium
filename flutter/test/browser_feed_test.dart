import 'dart:async';
import 'dart:convert';

import 'package:async/async.dart';
import 'package:devinorium_frontend/browser/browser_feed.dart';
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
  test('decodes frame messages and tracks live status', () async {
    final channel = _FakeWebSocketChannel();
    final feed = BrowserFeedClient(
      uri: Uri.parse('ws://test/feed'),
      connector: (uri, {token}) => channel,
    );
    addTearDown(feed.dispose);

    expect(feed.status, BrowserFeedStatus.connecting);

    channel.remoteSink.add(
      jsonEncode({
        'type': 'frame',
        'url': 'https://example.com',
        'title': 'Example',
        'data': base64Encode([1, 2, 3]),
      }),
    );
    await pumpEventQueue();

    expect(feed.status, BrowserFeedStatus.live);
    expect(feed.frame.url, 'https://example.com');
    expect(feed.frame.title, 'Example');
    expect(feed.frame.frame, [1, 2, 3]);
  });

  test('metadata-only frame keeps the last image', () async {
    final channel = _FakeWebSocketChannel();
    final feed = BrowserFeedClient(
      uri: Uri.parse('ws://test/feed'),
      connector: (uri, {token}) => channel,
    );
    addTearDown(feed.dispose);

    channel.remoteSink.add(
      jsonEncode({
        'type': 'frame',
        'url': 'https://a.b',
        'title': 'A',
        'data': base64Encode([9]),
      }),
    );
    channel.remoteSink.add(
      jsonEncode({
        'type': 'frame',
        'url': 'https://c.d',
        'title': 'C',
        'data': '',
      }),
    );
    await pumpEventQueue();

    expect(feed.frame.frame, [9]);
    expect(feed.frame.url, 'https://c.d');
    expect(feed.frame.title, 'C');
  });

  test('idle status shows while no frame arrived', () async {
    final channel = _FakeWebSocketChannel();
    final feed = BrowserFeedClient(
      uri: Uri.parse('ws://test/feed'),
      connector: (uri, {token}) => channel,
    );
    addTearDown(feed.dispose);

    channel.remoteSink.add(jsonEncode({'type': 'status', 'state': 'idle'}));
    await pumpEventQueue();

    expect(feed.status, BrowserFeedStatus.idle);
    expect(feed.frame.frame, isNull);
  });

  test('malformed and binary messages are ignored', () async {
    final channel = _FakeWebSocketChannel();
    final feed = BrowserFeedClient(
      uri: Uri.parse('ws://test/feed'),
      connector: (uri, {token}) => channel,
    );
    addTearDown(feed.dispose);

    channel.remoteSink.add('not json');
    channel.remoteSink.add(jsonEncode({'type': 'frame', 'data': '!!!'}));
    channel.remoteSink.add([1, 2, 3]);
    await pumpEventQueue();

    // A frame message with undecodable data still counts as live metadata.
    expect(feed.status, BrowserFeedStatus.live);
    expect(feed.frame.frame, isNull);
  });

  test('parses tab metadata and keeps the active tab selected', () async {
    final channel = _FakeWebSocketChannel();
    final feed = BrowserFeedClient(
      uri: Uri.parse('ws://test/feed'),
      connector: (uri, {token}) => channel,
    );
    addTearDown(feed.dispose);

    channel.remoteSink.add(
      jsonEncode({
        'type': 'frame',
        'url': 'https://example.com/second',
        'title': 'Second',
        'data': base64Encode([1]),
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
      }),
    );
    await pumpEventQueue();

    expect(feed.frame.tabs, hasLength(2));
    expect(feed.frame.activeTabId, 'tab-2');
    expect(feed.frame.activeTab?.title, 'Second');
    expect(feed.frame.activeTab?.canGoForward, isTrue);
    expect(feed.frame.activeTab?.loading, isTrue);
    expect(feed.frame.tabs.first.favicon, 'https://example.com/favicon.ico');
  });

  test('an explicit empty tab list replaces the previous tabs', () async {
    final channel = _FakeWebSocketChannel();
    final feed = BrowserFeedClient(
      uri: Uri.parse('ws://test/feed'),
      connector: (uri, {token}) => channel,
    );
    addTearDown(feed.dispose);

    channel.remoteSink.add(
      jsonEncode({
        'type': 'frame',
        'data': base64Encode([1]),
        'active_tab_id': 'tab-1',
        'tabs': [
          {'id': 'tab-1', 'url': 'https://example.com', 'title': 'Example'},
        ],
      }),
    );
    channel.remoteSink.add(
      jsonEncode({
        'type': 'frame',
        'data': '',
        'active_tab_id': '',
        'tabs': <Map<String, dynamic>>[],
      }),
    );
    await pumpEventQueue();

    expect(feed.frame.hasTabList, isTrue);
    expect(feed.frame.tabs, isEmpty);
    expect(feed.frame.activeTab, isNull);
  });

  test('sends browser controls over the socket', () async {
    final channel = _FakeWebSocketChannel();
    final feed = BrowserFeedClient(
      uri: Uri.parse('ws://test/feed'),
      connector: (uri, {token}) => channel,
    );
    addTearDown(feed.dispose);

    feed.newTab('https://example.com');
    feed.selectTab('tab-1');
    feed.closeTab('tab-2');
    feed.navigate('https://devinorium.example');
    feed.back();
    feed.forward();
    feed.reload();
    feed.stop();
    feed.mouse(kind: 'down', x: 10, y: 20, button: 'left', clickCount: 1);
    feed.key(kind: 'down', key: 'Enter', text: '');
    await pumpEventQueue();

    final sent = channel.sentSink.sent
        .map((event) => jsonDecode(event as String) as Map<String, dynamic>)
        .toList();
    expect(sent, hasLength(10));
    expect(sent[0]['action'], 'new_tab');
    expect(sent[0]['url'], 'https://example.com');
    expect(sent[1]['tab_id'], 'tab-1');
    expect(sent[2]['action'], 'close_tab');
    expect(sent[3]['action'], 'navigate');
    expect(sent[4]['action'], 'back');
    expect(sent[5]['action'], 'forward');
    expect(sent[6]['action'], 'reload');
    expect(sent[7]['action'], 'stop');
    expect(sent[8]['x'], 10);
    expect(sent[8]['y'], 20);
    expect(sent[9]['key'], 'Enter');
  });

  test('socket close reconnects after a delay', () async {
    var connects = 0;
    final channels = <_FakeWebSocketChannel>[];
    final feed = BrowserFeedClient(
      uri: Uri.parse('ws://test/feed'),
      connector: (uri, {token}) {
        connects++;
        final c = _FakeWebSocketChannel();
        channels.add(c);
        return c;
      },
    );
    addTearDown(feed.dispose);

    expect(connects, 1);
    channels.last.remoteSink.close();
    expect(feed.status, isNot(BrowserFeedStatus.closed));

    await Future.delayed(const Duration(seconds: 3));
    expect(connects, 2);
  });
}
