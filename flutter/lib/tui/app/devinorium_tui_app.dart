import 'dart:async';

import 'package:nocterm/nocterm.dart';

import '../tui_backend.dart';
import '../widgets/ask_modal.dart';
import '../widgets/composer.dart';
import '../widgets/help_modal.dart';
import '../widgets/login_modal.dart';
import '../widgets/permission_modal.dart';
import '../widgets/settings_picker.dart';
import '../widgets/model_picker.dart';
import '../widgets/status_line.dart';
import '../widgets/thread_picker.dart';
import '../widgets/transcript_view.dart';
import 'ask_answer_draft.dart';
import 'composer_attachments.dart';
import 'settings_draft.dart';
import 'tui_data.dart';
import 'tui_clipboard.dart';
import 'tui_interaction_types.dart';
import 'tui_key_controller.dart';
import 'tui_session_controller.dart';

class DevinoriumTuiApp extends StatefulComponent {
  const DevinoriumTuiApp({
    super.key,
    required this.backend,
    this.serverUrl,
    this.projectTarget,
    this.initialThreadId,
    this.clipboard,
  });

  final TuiBackend backend;
  final TuiClipboard? clipboard;
  final String? serverUrl;
  final String? projectTarget;
  final String? initialThreadId;

  @override
  State<DevinoriumTuiApp> createState() => DevinoriumTuiAppState();
}

class DevinoriumTuiAppState extends State<DevinoriumTuiApp> {
  late final TuiSessionController session = TuiSessionController(
    backend: component.backend,
    serverUrl: component.serverUrl,
    projectTarget: component.projectTarget,
    initialThreadId: component.initialThreadId,
    onChanged: () {
      if (mounted) setState(() {});
    },
    onDraftRestored: (draft) {
      composerController.text = draft;
      composerController.selection = TextSelection.collapsed(
        offset: draft.length,
      );
    },
  );

  late final keys = TuiKeyController(
    session: session,
    composerController: composerController,
    transcriptController: transcriptController,
    usernameController: usernameController,
    passwordController: passwordController,
    totpController: totpController,
    askTextController: askTextController,
    attachments: attachments,
    clipboard: component.clipboard,
    onChanged: () {
      if (mounted) setState(() {});
    },
    onQuit: quit,
  );

  final composerController = TextEditingController();
  final attachments = TuiComposerAttachments();
  final transcriptController = AutoScrollController();
  final usernameController = TextEditingController();
  final passwordController = TextEditingController();
  final totpController = TextEditingController();
  final askTextController = TextEditingController();
  Timer? _elapsedTimer;
  Future<void>? _backendShutdown;

  TuiFocusArea get focusArea => keys.focusArea;
  TuiManualModal get modal => keys.modal;
  int get threadPickerIndex => keys.threadPickerIndex;
  int get loginField => keys.loginField;
  int get permissionIndexForPrompt => keys.permissionIndexForPrompt;
  AskAnswerDraft get askDraft => keys.askDraft;
  TuiSettingsDraft get settingsDraft => keys.settingsDraft;
  bool get settingsLoading => keys.settingsLoading;

  @override
  void initState() {
    super.initState();
    unawaited(session.start());
    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final phase = asString(session.streaming['phase']);
      if ((phase == 'sending' || phase == 'running') && mounted) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _elapsedTimer?.cancel();
    unawaited(shutdownBackend());
    composerController.dispose();
    transcriptController.dispose();
    usernameController.dispose();
    passwordController.dispose();
    totpController.dispose();
    askTextController.dispose();
    keys.modelPicker.dispose();
    super.dispose();
  }

  Future<void> shutdownBackend() {
    return _backendShutdown ??= () async {
      await session.dispose();
      await component.backend.dispose();
    }();
  }

  void quit() {
    unawaited(() async {
      try {
        await shutdownBackend();
      } finally {
        shutdownApp();
      }
    }());
  }

  Map<String, dynamic> get permission => asMap(session.streaming['permission']);
  Map<String, dynamic> get ask => asMap(session.streaming['ask']);

  @override
  Component build(BuildContext context) {
    final activePermission = permission;
    final activeAsk = ask;
    Component? modalView;
    if (session.authRequired) {
      modalView = TuiLoginModal(
        serverUrl: asString(
          session.server['server_url'],
          component.serverUrl ?? '',
        ),
        usernameController: usernameController,
        passwordController: passwordController,
        totpController: totpController,
        activeField: loginField,
        error: session.error,
        busy: session.busy,
        onSubmit: keys.submitLoginAction,
      );
    } else if (activePermission.isNotEmpty) {
      modalView = TuiPermissionModal(
        permission: activePermission,
        selectedIndex: permissionIndexForPrompt,
      );
    } else if (activeAsk.isNotEmpty) {
      modalView = TuiAskModal(
        ask: activeAsk,
        questionIndex: askDraft.questionIndex,
        textController: askTextController,
        singleSelection: askDraft.optionIndex,
        multiSelection: askDraft.multiSelection,
        booleanValue: askDraft.booleanValue,
        onSubmit: () => keys.submitAskAnswer(),
      );
    } else {
      modalView = switch (modal) {
        TuiManualModal.threadPicker => TuiThreadPicker(
          threads: session.threads,
          selectedIndex: threadPickerIndex,
          activeThreadId: session.activeThreadId,
        ),
        TuiManualModal.settings => TuiSettingsPicker(
          activeField: settingsDraft.activeField,
          providerLabel: settingsDraft.providerLabel(
            session.providers,
            session.threadState,
          ),
          modelLabel: settingsDraft.modelLabel(
            session.models,
            session.threadState,
          ),
          permissionMode:
              TuiSettingsDraft.permissionModes[settingsDraft.permissionIndex],
          reasoningEffort:
              settingsDraft.reasoningEfforts(session.models)[settingsDraft
                  .reasoningIndex
                  .clamp(
                    0,
                    settingsDraft.reasoningEfforts(session.models).length - 1,
                  )],
          loading: settingsLoading,
        ),
        TuiManualModal.modelPicker => TuiModelPicker(
          providers: session.providers,
          choices: keys.modelPicker.visibleChoices,
          providerIndex: keys.modelPicker.providerIndex,
          modelIndex: keys.modelPicker.modelIndex,
          searchController: keys.modelPicker.searchController,
          currentProvider: asString(session.threadState['provider']),
          currentModel: asString(session.threadState['model']),
          loading: keys.modelPicker.loading,
          onQueryChanged: keys.modelPicker.queryChanged,
          onProviderSelected: keys.modelPicker.selectProvider,
          onChoiceSelected: keys.modelPicker.selectChoice,
          onKeyEvent: keys.modelPicker.handleKey,
        ),
        TuiManualModal.help => const TuiHelpModal(),
        TuiManualModal.none => null,
      };
    }

    return Focusable(
      focused: true,
      onKeyEvent: keys.handleKey,
      child: Stack(
        children: [
          Column(
            children: [
              Expanded(
                child: TuiTranscriptView(
                  messages: session.messages,
                  notices: session.notices,
                  streaming: session.streaming,
                  controller: transcriptController,
                  focused: focusArea == TuiFocusArea.transcript,
                ),
              ),
              if (session.error.isNotEmpty && !session.authRequired)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 1),
                  child: Text(
                    session.error,
                    maxLines: 2,
                    style: TextStyle(color: Colors.red),
                  ),
                ),
              TuiComposer(
                controller: composerController,
                focused:
                    focusArea == TuiFocusArea.composer && modalView == null,
                enabled: session.booted && !session.busy,
                onSubmitted: keys.sendComposer,
                modelLabel: asString(session.threadState['model']),
                attachmentLabel: attachments.label,
                onModelPicker: keys.modelPicker.open,
                onKeyEvent: keys.handleComposerKey,
              ),
              TuiStatusLine(
                server: session.server,
                threadState: session.threadState,
                streaming: session.streaming,
                connectionError: session.booted || session.authRequired
                    ? ''
                    : session.error,
              ),
            ],
          ),
          ?modalView,
        ],
      ),
    );
  }
}
