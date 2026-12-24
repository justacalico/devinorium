import 'dart:async';
import 'dart:io';

import 'package:nocterm/nocterm.dart';

import 'ask_answer_draft.dart';
import 'composer_attachments.dart';
import 'settings_draft.dart';
import 'tui_clipboard.dart';
import 'tui_commands.dart';
import 'tui_model_picker_controller.dart';
import 'tui_prompt_key_controller.dart';
import 'tui_settings_key_controller.dart';
import 'tui_data.dart';
import 'tui_interaction_types.dart';
import 'tui_session_controller.dart';

class TuiKeyController {
  TuiKeyController({
    required this.session,
    required this.composerController,
    required this.transcriptController,
    required this.usernameController,
    required this.passwordController,
    required this.totpController,
    required this.askTextController,
    required this.attachments,
    required this.onChanged,
    required this.onQuit,
    TuiClipboard? clipboard,
  }) : clipboard = clipboard ?? TuiClipboard();

  final TuiSessionController session;
  final TextEditingController composerController;
  final AutoScrollController transcriptController;
  final TextEditingController usernameController;
  final TextEditingController passwordController;
  final TextEditingController totpController;
  final TextEditingController askTextController;
  final TuiComposerAttachments attachments;
  final TuiClipboard clipboard;
  final void Function() onChanged;
  final void Function() onQuit;

  late final prompts = TuiPromptKeyController(
    askTextController: askTextController,
  );
  late final settings = TuiSettingsKeyController(
    session: session,
    onChanged: onChanged,
    setModalOpen: (open) {
      modal = open ? TuiManualModal.settings : TuiManualModal.none;
    },
  );
  late final modelPicker = TuiModelPickerController(
    session: session,
    onChanged: onChanged,
    setOpen: (open) {
      modal = open ? TuiManualModal.modelPicker : TuiManualModal.none;
    },
  );
  late final commands = TuiCommandRunner(
    session: session,
    openHelp: () => _update(() => modal = TuiManualModal.help),
    openModelPicker: modelPicker.open,
  );

  var focusArea = TuiFocusArea.composer;
  var modal = TuiManualModal.none;
  var threadPickerIndex = 0;
  var loginField = 0;
  int get permissionIndexForPrompt => prompts.permissionIndexForPrompt;
  AskAnswerDraft get askDraft => prompts.askDraft;
  TuiSettingsDraft get settingsDraft => settings.draft;
  bool get settingsLoading => settings.loading;

  Map<String, dynamic> get permission => asMap(session.streaming['permission']);
  Map<String, dynamic> get ask => asMap(session.streaming['ask']);

  bool get running => switch (asString(session.streaming['phase'])) {
    'sending' || 'running' => true,
    _ => false,
  };

  void _update(void Function() update) {
    update();
    onChanged();
  }

  bool handleKey(KeyboardEvent event) {
    if (session.authRequired) return _handleLoginKey(event);
    if (permission.isNotEmpty) {
      return prompts.handlePermissionKey(
        event,
        permission,
        respond: (optionId) => unawaited(session.respondPermission(optionId)),
        changed: onChanged,
      );
    }
    if (ask.isNotEmpty) {
      return prompts.handleAskKey(
        event,
        ask,
        respond: (answers) => unawaited(session.respondAsk(answers)),
        changed: onChanged,
      );
    }
    if (modal != TuiManualModal.none) return _handleModalKey(event);

    if (event.matches(LogicalKey.keyC, ctrl: true)) {
      if (composerController.text.isNotEmpty || !attachments.isEmpty) {
        composerController.clear();
        attachments.clear();
      } else if (running) {
        unawaited(session.stop());
      } else {
        onQuit();
      }
      onChanged();
      return true;
    }
    if (event.matches(LogicalKey.keyN, ctrl: true)) {
      unawaited(session.createThread());
      return true;
    }
    if (event.matches(LogicalKey.keyO, ctrl: true)) {
      unawaited(session.refreshThreads());
      _update(() {
        modal = TuiManualModal.threadPicker;
        final activeIndex = session.threads.indexWhere(
          (thread) => asString(thread['id']) == session.activeThreadId,
        );
        threadPickerIndex = activeIndex >= 0 ? activeIndex : 0;
      });
      return true;
    }
    if (event.matches(LogicalKey.keyP, ctrl: true)) {
      settings.open();
      return true;
    }
    if (event.logicalKey == LogicalKey.tab) {
      _update(() {
        focusArea = TuiFocusArea
            .values[(focusArea.index + 1) % TuiFocusArea.values.length];
      });
      return true;
    }
    if (event.logicalKey == LogicalKey.escape) {
      _update(() => focusArea = TuiFocusArea.composer);
      return true;
    }
    if (focusArea != TuiFocusArea.composer && event.character == '?') {
      _update(() => modal = TuiManualModal.help);
      return true;
    }
    if (focusArea != TuiFocusArea.composer &&
        event.logicalKey == LogicalKey.keyQ) {
      onQuit();
      return true;
    }
    if (focusArea == TuiFocusArea.transcript) {
      return _handleTranscriptKey(event);
    }
    return false;
  }

  bool handleComposerKey(KeyboardEvent event) {
    if (event.matches(LogicalKey.keyJ, ctrl: true)) return true;
    if (event.logicalKey == LogicalKey.enter &&
        (event.isControlPressed || event.isAltPressed) &&
        !event.isShiftPressed) {
      return true;
    }
    if (event.matches(LogicalKey.keyV, ctrl: true)) {
      unawaited(pasteComposer());
      return true;
    }
    return false;
  }

  Future<void> pasteComposer() async {
    final pasted = await clipboard.read();
    final terminalText = ClipboardManager.paste();
    if (pasted.imageBytes != null) {
      attachments.add(
        await writeTuiPastedImage(
          pasted.imageBytes!,
          mimeType: pasted.imageMimeType ?? 'image/png',
        ),
      );
      onChanged();
      return;
    }

    final pastedText = pasted.text ?? terminalText ?? '';
    final pastedFiles = pasted.files.isNotEmpty
        ? pasted.files
        : extractTuiFilePaths(pastedText);
    final existingFiles = pastedFiles
        .where(
          (path) =>
              FileSystemEntity.typeSync(path) == FileSystemEntityType.file,
        )
        .toList();
    final lines = pastedText
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .length;
    if (existingFiles.isNotEmpty &&
        (pasted.files.isNotEmpty || existingFiles.length == lines)) {
      attachments.addAll(existingFiles);
      onChanged();
      return;
    }

    if (pastedText.isNotEmpty) _insertComposerText(pastedText);
  }

  void _insertComposerText(String pastedText) {
    var text = pastedText.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final controller = composerController;
    final current = controller.text;
    final selection = controller.selection;
    final start = selection.start.clamp(0, current.length);
    final end = selection.end.clamp(0, current.length);
    final next = current.substring(0, start) + text + current.substring(end);
    controller.text = next;
    controller.selection = TextSelection.collapsed(offset: start + text.length);
    onChanged();
  }

  bool _handleTranscriptKey(KeyboardEvent event) {
    if (event.logicalKey == LogicalKey.arrowUp) {
      transcriptController.scrollUp();
      if (transcriptController.atStart) unawaited(session.loadOlderMessages());
      return true;
    }
    if (event.logicalKey == LogicalKey.arrowDown) {
      transcriptController.scrollDown();
      return true;
    }
    if (event.logicalKey == LogicalKey.pageUp) {
      transcriptController.pageUp();
      if (transcriptController.atStart) unawaited(session.loadOlderMessages());
      return true;
    }
    if (event.logicalKey == LogicalKey.pageDown) {
      transcriptController.pageDown();
      return true;
    }
    return false;
  }

  bool _handleModalKey(KeyboardEvent event) {
    if (event.logicalKey == LogicalKey.escape) {
      _update(() => modal = TuiManualModal.none);
      return true;
    }
    switch (modal) {
      case TuiManualModal.threadPicker:
        return _handleThreadPickerKey(event);
      case TuiManualModal.settings:
        return settings.handleKey(event);
      case TuiManualModal.modelPicker:
        return modelPicker.handleKey(event);
      case TuiManualModal.help:
        if (event.logicalKey == LogicalKey.arrowUp ||
            event.logicalKey == LogicalKey.arrowDown ||
            event.logicalKey == LogicalKey.pageUp ||
            event.logicalKey == LogicalKey.pageDown ||
            event.logicalKey == LogicalKey.home ||
            event.logicalKey == LogicalKey.end) {
          return false;
        }
        if (event.logicalKey == LogicalKey.enter ||
            event.character == '?' ||
            event.logicalKey == LogicalKey.keyQ) {
          _update(() => modal = TuiManualModal.none);
        }
        return true;
      case TuiManualModal.none:
        return false;
    }
  }

  bool _handleThreadPickerKey(KeyboardEvent event) {
    if (event.logicalKey == LogicalKey.arrowUp) {
      _update(() {
        threadPickerIndex = threadPickerIndex <= 0 ? 0 : threadPickerIndex - 1;
      });
      return true;
    }
    if (event.logicalKey == LogicalKey.arrowDown) {
      _update(() {
        threadPickerIndex = session.threads.isEmpty
            ? 0
            : (threadPickerIndex + 1).clamp(0, session.threads.length - 1);
      });
      return true;
    }
    if (event.logicalKey == LogicalKey.enter && session.threads.isNotEmpty) {
      final index = threadPickerIndex.clamp(0, session.threads.length - 1);
      unawaited(session.openThread(asString(session.threads[index]['id'])));
      _update(() {
        modal = TuiManualModal.none;
        focusArea = TuiFocusArea.composer;
      });
      return true;
    }
    return true;
  }

  void submitAskAnswer() {
    prompts.submitAskAnswer(
      ask,
      (answers) => unawaited(session.respondAsk(answers)),
    );
  }

  bool _handleLoginKey(KeyboardEvent event) {
    if (event.logicalKey == LogicalKey.tab ||
        event.logicalKey == LogicalKey.arrowDown) {
      _update(() => loginField = (loginField + 1) % 3);
      return true;
    }
    if (event.logicalKey == LogicalKey.arrowUp) {
      _update(() => loginField = (loginField + 2) % 3);
      return true;
    }
    if (event.logicalKey == LogicalKey.enter) {
      if (loginField < 2) {
        _update(() => loginField += 1);
      } else {
        submitLogin();
      }
      return true;
    }
    if (event.logicalKey == LogicalKey.escape ||
        event.matches(LogicalKey.keyC, ctrl: true)) {
      onQuit();
      return true;
    }
    return false;
  }

  void submitLoginAction(String action) {
    if (action == 'next' && loginField < 2) {
      _update(() => loginField += 1);
      return;
    }
    submitLogin();
  }

  void submitLogin() {
    unawaited(
      session
          .login(
            username: usernameController.text,
            password: passwordController.text,
            totp: totpController.text,
          )
          .then((success) {
            if (success) passwordController.clear();
          })
          .catchError((_) {}),
    );
  }

  void sendComposer(String value) {
    final prompt = value.trim();
    if (prompt.isEmpty) return;
    if (prompt.startsWith('/')) {
      composerController.clear();
      unawaited(commands.execute(prompt));
      return;
    }
    if (session.activeThreadId == null) {
      session.notice('No thread is open. Use /project open or /thread new.');
      return;
    }
    composerController.clear();
    final files = List<String>.of(attachments.paths);
    unawaited(
      session.send(prompt, files: files).then((sent) {
        if (sent) attachments.clear();
        onChanged();
      }),
    );
  }
}
