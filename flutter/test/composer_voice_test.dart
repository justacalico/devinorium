import 'package:devinorium_frontend/api/api_client.dart';
import 'package:devinorium_frontend/api/api_service.dart';
import 'package:devinorium_frontend/models/models.dart';
import 'package:devinorium_frontend/state/app_state.dart';
import 'package:devinorium_frontend/views/thread_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _FakeClient implements BaseApiClient {
  @override
  Future<bool> get isConfigured => Future.value(true);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _VoiceApi extends ApiService {
  _VoiceApi() : super(client: _FakeClient());

  var statusRequests = 0;

  @override
  Future<SpeechStatus> speechStatus() async {
    statusRequests += 1;
    return const SpeechStatus(
      selectedModelId: null,
      installed: false,
      ready: false,
      modelLoaded: false,
      acceleration: null,
      busy: false,
    );
  }

  @override
  Future<SpeechModelsResponse> speechModels() async =>
      const SpeechModelsResponse(
        models: [
          SpeechModel(
            id: 'model',
            revision: 'rev',
            name: 'Test speech model',
            description: 'Fast local dictation',
            filename: 'model.gguf',
            size: 1024,
            sha256: 'abc',
            license: 'MIT',
            languages: ['en'],
            recommended: true,
            supportsStreaming: true,
            supportsLanguageDetection: false,
            supportsTranslation: false,
            state: 'downloadable',
            selected: false,
            downloadedBytes: 0,
            totalBytes: 1024,
          ),
        ],
      );
}

User _user({required bool owner}) => User(
  id: owner ? 1 : 2,
  username: owner ? 'owner' : 'teammate',
  role: owner ? 'owner' : 'user',
  totpEnabled: false,
  isOwner: owner,
  providerId: 'devin-cli',
  providerCommand: 'devin',
);

AppState _state(_VoiceApi api, {required bool owner, bool thread = true}) {
  return AppState.test(
    api: api,
    user: _user(owner: owner),
    activeThreadId: thread ? 't1' : null,
    activeThreadDetail: thread
        ? ThreadDetail(
            thread: Thread(
              id: 't1',
              title: 'Test',
              projectId: 1,
              model: 'm1',
              permissionMode: 'normal',
              createdAt: '',
              updatedAt: '',
            ),
            messages: const [],
          )
        : null,
  );
}

Widget _app(AppState state) => MaterialApp(
  home: ChangeNotifierProvider<AppState>.value(
    value: state,
    child: const ThreadPage(),
  ),
);

void main() {
  testWidgets('composer shows a microphone button for an active thread', (
    tester,
  ) async {
    final state = _state(_VoiceApi(), owner: false);
    addTearDown(state.dispose);
    await tester.pumpWidget(_app(state));
    await tester.pumpAndSettle();

    final button = tester.widget<IconButton>(
      find.byKey(const Key('composer_mic_button')),
    );
    expect(button.onPressed, isNotNull);
    expect(find.byIcon(Icons.mic_none), findsOneWidget);
  });

  testWidgets('microphone button is disabled without an active thread', (
    tester,
  ) async {
    final state = _state(_VoiceApi(), owner: false, thread: false);
    addTearDown(state.dispose);
    await tester.pumpWidget(_app(state));
    await tester.pumpAndSettle();

    final button = tester.widget<IconButton>(
      find.byKey(const Key('composer_mic_button')),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('missing model shows an error pill for a non-owner', (
    tester,
  ) async {
    final api = _VoiceApi();
    final state = _state(api, owner: false);
    addTearDown(state.dispose);
    await tester.pumpWidget(_app(state));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('composer_mic_button')));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(api.statusRequests, 1);
    expect(find.byKey(const Key('voice_error_pill')), findsOneWidget);
    expect(
      find.text('No speech model is installed on the server.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('voice_error_action')), findsNothing);
  });

  testWidgets('first use as owner opens the model download dialog', (
    tester,
  ) async {
    final api = _VoiceApi();
    final state = _state(api, owner: true);
    addTearDown(state.dispose);
    await tester.pumpWidget(_app(state));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('composer_mic_button')));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('speech_model_download_dialog')),
      findsOneWidget,
    );
    expect(find.text('Test speech model'), findsOneWidget);
    expect(find.byKey(const Key('first_run_download_model')), findsOneWidget);
  });
}
