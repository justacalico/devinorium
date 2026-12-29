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

class GoldenBrowserWebViewController implements BrowserWebViewController {
  GoldenBrowserWebViewController(this.events);

  final BrowserWebViewEvents events;
  String? url;

  @override
  Future<void> loadRequest(String nextUrl) async {
    url = nextUrl;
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
  Future<bool> canGoBack() async => true;

  @override
  Future<bool> canGoForward() async => false;

  @override
  Future<String?> currentUrl() async => url;

  @override
  Future<void> dispose() async {}

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xfff8fbff),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.language, size: 64, color: Color(0xff486581)),
          const SizedBox(height: 16),
          Text(
            url ?? '',
            style: const TextStyle(fontSize: 18, color: Color(0xff243b53)),
          ),
        ],
      ),
    );
  }
}

BrowserWebViewController goldenBrowserWebView(BrowserWebViewEvents events) {
  return GoldenBrowserWebViewController(events);
}

BrowserSessionClient goldenBrowserSession(Uri uri, String? token) {
  final channel = GoldenWebSocketChannel();
  final session = BrowserSessionClient(
    uri: uri,
    token: token,
    connector: (_, {token}) => channel,
  );
  scheduleMicrotask(() {
    channel.remoteSink.add(
      jsonEncode({
        'type': 'state',
        'browser': {
          'active_tab_id': 'tab-1',
          'tabs': [
            {
              'id': 'tab-1',
              'url': 'https://devinorium.example/review',
              'title': 'Golden review session',
              'can_go_back': true,
            },
          ],
        },
      }),
    );
  });
  return session;
}

BrowserSessionClient goldenEmptyBrowserSession(Uri uri, String? token) {
  final channel = GoldenWebSocketChannel();
  final session = BrowserSessionClient(
    uri: uri,
    token: token,
    connector: (_, {token}) => channel,
  );
  scheduleMicrotask(() {
    channel.remoteSink.add(
      jsonEncode({
        'type': 'state',
        'browser': {'active_tab_id': null, 'tabs': <Map<String, dynamic>>[]},
      }),
    );
  });
  return session;
}
