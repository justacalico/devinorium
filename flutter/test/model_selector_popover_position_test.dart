import 'package:devinorium_frontend/generated/l10n/app_localizations.dart';
import 'package:devinorium_frontend/models/models.dart';
import 'package:devinorium_frontend/state/app_state.dart';
import 'package:devinorium_frontend/state/zoom_controller.dart';
import 'package:devinorium_frontend/views/thread_page.dart';
import 'package:devinorium_frontend/widgets/desktop_zoom.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

AppState _makeState({int modelCount = 12}) {
  final models = [
    for (var i = 0; i < modelCount; i++)
      ModelInfo(
        id: 'm$i',
        label: 'Model $i',
        costTier: 'free',
        family: 'test',
      ),
  ];
  final state = AppState.test(
    user: User(
      id: 1,
      username: 'owner',
      role: 'user',
      totpEnabled: false,
      isOwner: true,
      providerId: 'devin-cli',
      providerCommand: 'devin',
    ),
    providers: [ProviderInfo(id: 'devin-cli', name: 'Devin CLI')],
    models: models,
    selectedProvider: 'devin-cli',
    activeThreadId: 't1',
    activeThreadDetail: ThreadDetail(
      thread: Thread(
        id: 't1',
        title: 'Test thread',
        projectId: 1,
        model: 'm0',
        permissionMode: 'normal',
        createdAt: '',
        updatedAt: '',
      ),
      messages: const [],
    ),
  );
  state.setSelectedModel('m0');
  state.setSelectedPermission('normal');
  return state;
}

Widget _buildZoomedApp({
  required AppState state,
  required ZoomController zoom,
  EdgeInsets viewInsets = EdgeInsets.zero,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AppState>.value(value: state),
      ChangeNotifierProvider<ZoomController>.value(value: zoom),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) {
        final mq = MediaQuery.of(context).copyWith(viewInsets: viewInsets);
        return MediaQuery(
          data: mq,
          child: DesktopZoom(child: child ?? const SizedBox.shrink()),
        );
      },
      home: const Scaffold(body: ThreadPage()),
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'model selector popover stays anchored and on screen when desktop zoom is active',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      try {
        tester.view.physicalSize = const Size(1200, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final zoom = ZoomController();
        // Step from 1.0 -> 1.1 -> 1.25 -> 1.5
        zoom
          ..zoomIn()
          ..zoomIn()
          ..zoomIn();
        expect(zoom.factor, 1.5);

        await tester.pumpWidget(
          _buildZoomedApp(state: _makeState(), zoom: zoom),
        );
        await tester.pumpAndSettle();

        final trigger = find.byKey(const Key('model_selector'));
        expect(trigger, findsOneWidget);
        final triggerRect = tester.getRect(trigger);

        await tester.tap(trigger);
        await tester.pumpAndSettle();

        final popover = find.byKey(const Key('model_selector_popover'));
        expect(popover, findsOneWidget);
        final popoverRect = tester.getRect(popover);

        // Must remain completely inside the physical viewport.
        expect(popoverRect.left, greaterThanOrEqualTo(0));
        expect(popoverRect.top, greaterThanOrEqualTo(0));
        expect(popoverRect.right, lessThanOrEqualTo(1200));
        expect(popoverRect.bottom, lessThanOrEqualTo(720));

        // Must open cleanly above the trigger without covering it.
        expect(popoverRect.bottom, lessThanOrEqualTo(triggerRect.top));
        // Left edge must align near the trigger (not shifted right by zoom).
        expect((popoverRect.left - triggerRect.left).abs(), lessThan(20));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'model selector popover stays inside viewport bottom when window shrinks while open',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      try {
        tester.view.physicalSize = const Size(1000, 700);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final zoom = ZoomController();
        await tester.pumpWidget(
          _buildZoomedApp(state: _makeState(), zoom: zoom),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('model_selector')));
        await tester.pumpAndSettle();

        // Shrink the window so the previously captured anchorRect.top is below
        // the new viewport bottom.
        tester.view.physicalSize = const Size(1000, 400);
        await tester.pumpAndSettle();

        final popover = find.byKey(const Key('model_selector_popover'));
        expect(popover, findsOneWidget);
        final popoverRect = tester.getRect(popover);

        expect(popoverRect.top, greaterThanOrEqualTo(0));
        expect(popoverRect.bottom, lessThanOrEqualTo(400));
        expect(popoverRect.bottom, lessThanOrEqualTo(400 - 8 + 0.5));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets(
    'model selector popover stays above bottom viewInsets while open',
    (tester) async {
      tester.view.physicalSize = const Size(800, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final state = _makeState();
      final zoom = ZoomController();
      await tester.pumpWidget(
        _buildZoomedApp(
          state: state,
          zoom: zoom,
          viewInsets: const EdgeInsets.only(bottom: 260),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('model_selector')));
      await tester.pumpAndSettle();

      final popover = find.byKey(const Key('model_selector_popover'));
      expect(popover, findsOneWidget);
      final popoverRect = tester.getRect(popover);

      // Visible bottom is 700 - 260 = 440.
      expect(popoverRect.top, greaterThanOrEqualTo(0));
      expect(popoverRect.bottom, lessThanOrEqualTo(440));
    },
  );
}
