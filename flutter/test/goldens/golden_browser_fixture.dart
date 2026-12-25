part of 'golden_fixture.dart';

class GoldenWebSocketSink extends DelegatingStreamSink<dynamic>
    implements WebSocketSink {
  GoldenWebSocketSink(super.sink);

  @override
  Future close([int? closeCode, String? closeReason]) => super.close();
}

class GoldenWebSocketChannel extends StreamChannelMixin<dynamic>
    implements WebSocketChannel {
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
  late final WebSocketSink sink = GoldenWebSocketSink(controller.foreign.sink);

  StreamSink<dynamic> get remoteSink => controller.local.sink;
}

BrowserFeedClient goldenBrowserFeed(Uri uri, String? token) {
  final channel = GoldenWebSocketChannel();
  final feed = BrowserFeedClient(
    uri: uri,
    token: token,
    connector: (_, {token}) => channel,
  );
  scheduleMicrotask(() {
    channel.remoteSink.add(
      jsonEncode({
        'type': 'frame',
        'url': 'https://devinorium.example/review',
        'title': 'Golden review session',
        'data': base64Encode(goldenImageBytes()),
        'active_tab_id': 'tab-1',
        'tabs': [
          {
            'id': 'tab-1',
            'url': 'https://devinorium.example/review',
            'title': 'Golden review session',
            'can_go_back': true,
          },
        ],
      }),
    );
  });
  return feed;
}

BrowserFeedClient goldenIdleBrowserFeed(Uri uri, String? token) {
  final channel = GoldenWebSocketChannel();
  final feed = BrowserFeedClient(
    uri: uri,
    token: token,
    connector: (_, {token}) => channel,
  );
  scheduleMicrotask(() {
    channel.remoteSink.add(jsonEncode({'type': 'status', 'state': 'idle'}));
  });
  return feed;
}
