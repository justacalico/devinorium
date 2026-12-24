import 'package:devinorium_frontend/services/window_service_io.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('window_manager');
  const screenChannel = MethodChannel(
    'dev.leanflutter.plugins/screen_retriever',
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  test('hides native window buttons when hiding the title bar', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'isFullScreen' || 'isMaximized' || 'isMinimized' => false,
        'getBounds' => {'x': 0.0, 'y': 0.0, 'width': 1280.0, 'height': 720.0},
        _ => null,
      };
    });
    const display = {
      'id': 'primary',
      'size': {'width': 1920.0, 'height': 1080.0},
      'visiblePosition': {'dx': 0.0, 'dy': 0.0},
      'visibleSize': {'width': 1920.0, 'height': 1080.0},
    };
    messenger.setMockMethodCallHandler(screenChannel, (call) async {
      return switch (call.method) {
        'getPrimaryDisplay' => display,
        'getAllDisplays' => {
          'displays': [display],
        },
        'getCursorScreenPoint' => {'dx': 0.0, 'dy': 0.0},
        _ => null,
      };
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(screenChannel, null);
    });

    await initializeWindow();
    await Future<void>.delayed(Duration.zero);

    final titleBarCalls = calls.where(
      (call) => call.method == 'setTitleBarStyle',
    );
    expect(titleBarCalls, hasLength(1));
    expect(titleBarCalls.single.arguments['titleBarStyle'], 'hidden');
    expect(titleBarCalls.single.arguments['windowButtonVisibility'], isFalse);
  });
}
