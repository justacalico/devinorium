import 'dart:async';
import 'dart:convert';

import 'package:async/async.dart';
import 'package:devinorium_frontend/browser/browser_feed.dart';
import 'package:devinorium_frontend/browser/browser_chrome.dart';
import 'package:devinorium_frontend/browser/browser_panel.dart';
import 'package:devinorium_frontend/browser/browser_store.dart';
import 'package:devinorium_frontend/state/app_state.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

String frameMessage({bool loading = false}) {
  return jsonEncode({
    'type': 'frame',
    'url': 'https://example.com/page',
    'title': 'Example',
    'data': _png,
    'active_tab_id': 'tab-2',
    'tabs': [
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
  });
}

class _Harness {
  final store = BrowserPanelStore();
  final channels = <_FakeWebSocketChannel>[];
  final uris = <Uri>[];

  BrowserFeedClient makeFeed(Uri uri, String? token) {
    uris.add(uri);
    final channel = _FakeWebSocketChannel();
    channels.add(channel);
    return BrowserFeedClient(
      uri: uri,
      token: token,
      connector: (_, {token}) => channel,
    );
  }
}

Widget _app(AppState state, _Harness h) => MaterialApp(
  home: ChangeNotifierProvider<AppState>.value(
    value: state,
    child: Scaffold(
      body: BrowserPanel(store: h.store, feedFactory: h.makeFeed),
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
  h.channels.single.remoteSink.add(frameMessage());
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

  testWidgets('an open panel connects without any web access setting', (
    tester,
  ) async {
    final state = AppState.test(activeThreadId: 't1');
    final h = _Harness()..store.setOpen(true);
    addTearDown(state.dispose);
    addTearDown(h.store.dispose);

    await tester.pumpWidget(_app(state, h));
    await tester.pumpAndSettle();

    expect(h.channels, hasLength(1));
    expect(h.uris.single.path, '/api/threads/t1/browser/ws');
  });

  testWidgets('idle feed shows the empty state, frame shows the browser', (
    tester,
  ) async {
    final state = AppState.test(activeThreadId: 't1');
    final h = _Harness()..store.setOpen(true);
    addTearDown(state.dispose);
    addTearDown(h.store.dispose);

    await tester.pumpWidget(_app(state, h));
    await tester.pumpAndSettle();

    expect(h.channels, hasLength(1));
    expect(
      find.text("The agent's browser shows up here while it browses."),
      findsOneWidget,
    );

    h.channels.single.remoteSink.add(frameMessage());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('browserFrame')), findsOneWidget);
    expect(find.text('Example'), findsOneWidget);
    expect(find.text('First tab'), findsOneWidget);
    expect(find.byKey(const ValueKey('browserAddressField')), findsOneWidget);
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('browserAddressField')),
    );
    expect(field.controller?.text, 'https://example.com/page');
    expect(
      find.text("The agent's browser shows up here while it browses."),
      findsNothing,
    );
  });

  testWidgets('tab strip sends select, close, and new tab commands', (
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
    expect(commands[2]['action'], 'new_tab');
  });

  testWidgets('closing every tab keeps browser chrome available', (
    tester,
  ) async {
    final h = await _openLivePanel(tester);

    h.channels.single.remoteSink.add(
      jsonEncode({
        'type': 'frame',
        'data': '',
        'active_tab_id': '',
        'tabs': <Map<String, dynamic>>[],
      }),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('browserNewTabButton')), findsOneWidget);
    expect(find.byKey(const ValueKey('browserFrame')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('browserNewTabButton')));
    await tester.pumpAndSettle();
    expect(h.channels.single.commands().last['action'], 'new_tab');
  });

  testWidgets('navigation controls send browser commands', (tester) async {
    final h = await _openLivePanel(tester);

    await tester.tap(find.byKey(const ValueKey('browserBackButton')));
    await tester.tap(find.byKey(const ValueKey('browserForwardButton')));
    await tester.tap(find.byKey(const ValueKey('browserReloadButton')));
    await tester.enterText(
      find.byKey(const ValueKey('browserAddressField')),
      'devinorium example',
    );
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();

    final commands = h.channels.single.commands();
    expect(
      commands.map((c) => c['action']),
      containsAllInOrder(['back', 'forward', 'reload', 'navigate']),
    );
    final navigate = commands.lastWhere((c) => c['action'] == 'navigate');
    expect(
      navigate['url'],
      'https://www.google.com/search?q=devinorium%20example',
    );
  });

  testWidgets('loading tabs show a stop action', (tester) async {
    final state = AppState.test(activeThreadId: 't1');
    final h = _Harness()..store.setOpen(true);
    addTearDown(state.dispose);
    addTearDown(h.store.dispose);
    await tester.pumpWidget(_app(state, h));
    await tester.pumpAndSettle();
    h.channels.single.remoteSink.add(frameMessage(loading: true));
    await tester.pump();

    expect(find.byIcon(Icons.close), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('browserReloadButton')));
    await tester.pump();

    expect(h.channels.single.commands().single['action'], 'stop');
  });

  testWidgets('viewport forwards mouse and keyboard input', (tester) async {
    final h = await _openLivePanel(tester);

    await tester.tap(find.byKey(const ValueKey('browserFrame')));
    await tester.pumpAndSettle();
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(
      pointer.hover(
        tester.getCenter(find.byKey(const ValueKey('browserFrame'))),
      ),
    );
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    final commands = h.channels.single.commands();
    final mouseDown = commands.firstWhere(
      (c) => c['action'] == 'mouse' && c['event_type'] == 'down',
    );
    expect(mouseDown['button'], 'left');
    expect(mouseDown['click_count'], 1);
    expect((mouseDown['x'] as num).toDouble(), closeTo(640, 2));
    expect((mouseDown['y'] as num).toDouble(), closeTo(400, 2));
    expect(
      commands.any((c) => c['action'] == 'mouse' && c['event_type'] == 'up'),
      isTrue,
    );
    final wheel = commands.firstWhere(
      (c) => c['action'] == 'mouse' && c['event_type'] == 'wheel',
    );
    expect(wheel['delta_y'], 120);
    final keyDown = commands.firstWhere(
      (c) => c['action'] == 'key' && c['event_type'] == 'down',
    );
    expect(keyDown['key'], 'Enter');
    expect(
      commands.any((c) => c['action'] == 'key' && c['event_type'] == 'up'),
      isTrue,
    );

    final thumb = TestPointer(2, PointerDeviceKind.mouse);
    final frameCenter = tester.getCenter(
      find.byKey(const ValueKey('browserFrame')),
    );
    await tester.sendEventToBinding(
      thumb.down(frameCenter, buttons: kBackMouseButton),
    );
    await tester.sendEventToBinding(thumb.up());
    await tester.sendEventToBinding(
      thumb.down(frameCenter, buttons: kForwardMouseButton),
    );
    await tester.sendEventToBinding(thumb.up());
    await tester.pumpAndSettle();
    final actions = h.channels.single.commands().map((c) => c['action']);
    expect(actions, containsAllInOrder(['back', 'forward']));

    await tester.tap(find.byKey(const ValueKey('browserFrame')));
    await tester.pumpAndSettle();
    final repeatedDown = h.channels.single.commands().lastWhere(
      (c) => c['action'] == 'mouse' && c['event_type'] == 'down',
    );
    expect(repeatedDown['click_count'], 2);
  });

  testWidgets('touch taps click and touch drags scroll', (tester) async {
    final h = await _openLivePanel(tester);
    final center = tester.getCenter(find.byKey(const ValueKey('browserFrame')));

    final tap = TestPointer(3, PointerDeviceKind.touch);
    await tester.sendEventToBinding(
      tap.down(center, timeStamp: const Duration(milliseconds: 1)),
    );
    await tester.sendEventToBinding(
      tap.up(timeStamp: const Duration(milliseconds: 20)),
    );
    await tester.pumpAndSettle();

    var commands = h.channels.single.commands();
    final types = commands
        .where((c) => c['action'] == 'mouse')
        .map((c) => c['event_type'])
        .toList();
    expect(types, ['move', 'down', 'up']);
    expect(commands.last['click_count'], 1);

    final pan = TestPointer(4, PointerDeviceKind.touch);
    await tester.sendEventToBinding(
      pan.down(center, timeStamp: const Duration(milliseconds: 100)),
    );
    await tester.sendEventToBinding(
      pan.move(
        center + const Offset(0, -120),
        timeStamp: const Duration(milliseconds: 140),
      ),
    );
    await tester.sendEventToBinding(
      pan.up(timeStamp: const Duration(milliseconds: 160)),
    );
    await tester.pumpAndSettle();

    commands = h.channels.single.commands();
    final wheel = commands.lastWhere(
      (c) => c['action'] == 'mouse' && c['event_type'] == 'wheel',
    );
    expect((wheel['delta_y'] as num).toDouble(), greaterThan(0));
    expect(
      commands.where(
        (c) => c['action'] == 'mouse' && c['event_type'] == 'down',
      ),
      hasLength(1),
    );
  });

  testWidgets('closing the panel drops the feed and hides the view', (
    tester,
  ) async {
    final state = AppState.test(activeThreadId: 't1');
    final h = _Harness()..store.setOpen(true);
    addTearDown(state.dispose);
    addTearDown(h.store.dispose);

    await tester.pumpWidget(_app(state, h));
    await tester.pumpAndSettle();
    expect(h.channels, hasLength(1));

    await tester.tap(find.byTooltip('Hide browser'));
    await tester.pumpAndSettle();

    expect(h.store.open, isFalse);
    expect(find.byType(BrowserTabStrip), findsNothing);
  });
}
