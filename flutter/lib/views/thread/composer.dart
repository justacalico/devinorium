part of '../thread_page.dart';

typedef _ComposerModel = ({
  String? activeThreadId,
  bool sending,
  bool sendPending,
  bool composerEmpty,
  bool hasStore,
  ComposerMode composerMode,
  List<({String filename, String mime, Uint8List bytes})> attachments,
  List<PathRef> pathRefs,
  List<ThreadReference> threadReferences,
  List<GitReference> gitReferences,
  List<MachineReference> machineReferences,
  List<Machine> machines,
  List<Skill> skills,
  String selectedModel,
  String selectedReasoning,
  String selectedPermission,
  String selectedIsolation,
  String threadIsolation,
  String? lastRunStatus,
  bool isolatedWorkspacesOn,
  String selectedProvider,
  bool providerLocked,
  List<ModelInfo> models,
  List<ProviderInfo> providers,
});

/// The available width for the composer dropdowns below which they switch to
/// compact labels and a horizontally scrolling row.
const _compactDropdownsBreakpoint = 360.0;

const _outerRadius = 28.0;
const _outlineWidth = 2.0;
const _innerRadius = _outerRadius - _outlineWidth;

class _PromptOutline extends StatelessWidget {
  final ComposerMode mode;
  final bool isBypass;
  final bool showOutline;
  final Color modeColor;
  final Widget child;

  const _PromptOutline({
    required this.mode,
    required this.isBypass,
    required this.showOutline,
    required this.modeColor,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (!showOutline) return child;

    final theme = Theme.of(context);
    final error = theme.colorScheme.error;
    final shadow = theme.colorScheme.shadow;

    return Container(
      key: const Key('composer_outline'),
      clipBehavior: Clip.antiAlias,
      decoration: _decoration(error, shadow),
      child: Padding(
        padding: const EdgeInsets.all(_outlineWidth),
        child: child,
      ),
    );
  }

  BoxDecoration _decoration(Color error, Color shadow) {
    final borderRadius = BorderRadius.circular(_outerRadius);
    final boxShadow = [
      BoxShadow(
        color: shadow.withValues(alpha: 0.12),
        blurRadius: 2,
        offset: const Offset(0, 1),
      ),
    ];
    if (mode == ComposerMode.code) {
      return BoxDecoration(
        color: error,
        borderRadius: borderRadius,
        boxShadow: boxShadow,
      );
    }
    if (isBypass) {
      return BoxDecoration(
        gradient: LinearGradient(
          colors: [modeColor, error],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: borderRadius,
        boxShadow: boxShadow,
      );
    }
    return BoxDecoration(
      color: modeColor,
      borderRadius: borderRadius,
      boxShadow: boxShadow,
    );
  }
}

class _Composer extends StatefulWidget {
  final TextEditingController controller;
  const _Composer({required this.controller});

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  final _focusNode = FocusNode();
  final _attachmentsScroll = ScrollController();
  int _lastAttachmentCount = 0;
  ComposerMode? _preAskMode;
  bool _promptDrivenAsk = false;
  String? _lastThreadId;
  AppState? _appState;
  bool _wasSending = false;
  VoiceInputController? _voiceController;

  ThreadStore? get _threadStore => context.read<ThreadStore?>();

  ComposerMode _modeFor(AppState state) =>
      _threadStore?.composerMode ?? state.composerMode;

  String _textFor(AppState state) =>
      _threadStore?.composerText ?? state.composerText;

  bool _sendingFor(AppState state) => _threadStore?.sending ?? state.sending;

  bool _sendPendingFor(AppState state) =>
      _threadStore?.sendPending ?? state.sendPending;

  List<GitReference> _gitRefsFor(AppState state) =>
      _threadStore?.gitReferences ?? state.gitReferences;

  List<MachineReference> _machineRefsFor(AppState state) =>
      _threadStore?.machineReferences ?? state.machineReferences;

  // `@` machine picker: the text after the active `@` token, or null when
  // the picker is closed.
  String? _machineQuery;
  int _machineHighlight = 0;
  // The `@` token the user dismissed with Escape, tracked by position and
  // content: extending the same token keeps the picker closed, but a new or
  // retyped token opens it again.
  int? _machineDismissedAt;
  String _machineDismissedQuery = '';

  // `/` skill picker: the text after the leading `/` token, or null when
  // the picker is closed. The trigger only fires at the very start of the
  // input, so the dismissal is tracked by query alone.
  String? _skillQuery;
  int _skillHighlight = 0;
  String? _skillDismissedQuery;

  static const _pasteShortcut = SingleActivator(
    LogicalKeyboardKey.keyV,
    control: true,
  );
  static const _macPasteShortcut = SingleActivator(
    LogicalKeyboardKey.keyV,
    meta: true,
  );
  static const _sendShortcut = SingleActivator(LogicalKeyboardKey.enter);
  static const _cycleModeShortcut = SingleActivator(
    LogicalKeyboardKey.tab,
    shift: true,
  );

  VoiceInputController _voice(AppState state) {
    final existing = _voiceController;
    if (existing != null) return existing;
    final controller = VoiceInputController(
      draftReader: () {
        final value = widget.controller.value;
        final text = value.text;
        var selection = value.selection;
        if (!selection.isValid || selection.start < 0 || selection.end < 0) {
          selection = TextSelection.collapsed(offset: text.length);
        }
        final start = selection.start.clamp(0, text.length);
        final end = selection.end.clamp(start, text.length);
        final threadId = _threadStore?.threadId ?? state.activeThreadId;
        return VoiceDraftSnapshot(
          ownerKey: threadId ?? 'new-thread',
          text: text,
          selection: (start: start, end: end),
        );
      },
      draftCommit: (text, selection) {
        final start = selection.start.clamp(0, text.length);
        final end = selection.end.clamp(start, text.length);
        widget.controller.value = TextEditingValue(
          text: text,
          selection: TextSelection(baseOffset: start, extentOffset: end),
        );
        _updateComposerFromText(text, state);
      },
      createTranscriber: (draft) async {
        final api = state.api;
        final uri = await api.voiceWebSocketUri();
        final token = await api.terminalToken;
        var speechSettings = const SpeechSettings();
        try {
          speechSettings = await api.speechSettings();
        } catch (_) {}
        return VoiceSocketTranscriber.connect(
          uri: uri,
          token: token,
          language: speechSettings.language,
          removeFillers: speechSettings.removeFillers,
          vocabulary: speechSettings.customVocabulary,
          draftText: draft.text,
          draftSelectionStart: draft.selection.start,
          draftSelectionEnd: draft.selection.end,
        );
      },
    );
    _voiceController = controller;
    return controller;
  }

  Future<void> _toggleDictation(AppState state) async {
    final voice = _voice(state);
    switch (voice.state.phase) {
      case VoiceInputPhase.recording:
        unawaited(voice.stop());
        return;
      case VoiceInputPhase.preparing:
      case VoiceInputPhase.transcribing:
      case VoiceInputPhase.postProcessing:
        unawaited(voice.cancel());
        return;
      case VoiceInputPhase.idle:
      case VoiceInputPhase.error:
        break;
    }

    final l = l10n(context);
    try {
      var status = await state.api.speechStatus();
      if (!mounted) return;
      if (!status.ready && state.isOwner) {
        await SpeechModelDownloadDialog.show(context, state.api);
        if (!mounted) return;
        status = await state.api.speechStatus();
      }
      if (!mounted) return;
      if (!status.ready) {
        voice.reportError(
          l.noSpeechModelInstalled,
          code: 'model-missing',
          action: state.isOwner ? 'settings' : null,
        );
        return;
      }
      if (status.busy) {
        voice.reportError(
          l.anotherVoiceRecordingActive,
          code: 'already-recording',
          action: 'retry',
        );
        return;
      }
      unawaited(voice.start());
    } catch (_) {
      voice.reportError(
        l.couldNotTranscribe,
        code: 'unavailable',
        action: 'retry',
      );
    }
  }

  Future<void> _handlePaste() async {
    final state = context.read<AppState>();
    final l = l10n(context);

    final imageBytes = await getClipboardImage();
    if (!mounted) return;
    if (imageBytes != null && imageBytes.isNotEmpty) {
      final result = await readAttachment(
        InMemoryAttachmentSource('pasted-image', imageBytes),
      );
      if (!mounted) return;
      switch (result) {
        case AttachmentSuccess():
          final attachment = result.attachment;
          state.addAttachments([
            (
              filename: _pastedImageName(attachment.mime),
              mime: attachment.mime,
              bytes: attachment.bytes,
            ),
          ], threadStore: _threadStore);
        case AttachmentTooLarge():
          state.setGlobalError(l.dropZoneFileTooLarge(result.filename));
        case AttachmentReadError():
          state.setGlobalError(l.dropZoneReadFileFailed('${result.error}'));
      }
      return;
    }

    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = data?.text;
    if (text == null || text.isEmpty) return;

    final result = await maybeAttachPath(text);
    if (!mounted) return;
    switch (result) {
      case PathAttached():
        state.addAttachments([
          (filename: result.filename, mime: result.mime, bytes: result.bytes),
        ], threadStore: _threadStore);
      case PathTooLarge():
        state.setGlobalError(l.dropZoneFileTooLarge(result.filename));
      case PathFallback():
        _insertText(text);
    }
  }

  static String _pastedImageName(String mime) {
    final ext = switch (mime) {
      'image/png' => 'png',
      'image/jpeg' => 'jpg',
      'image/gif' => 'gif',
      'image/webp' => 'webp',
      'image/bmp' => 'bmp',
      'image/svg+xml' => 'svg',
      _ => 'bin',
    };
    return 'pasted-image.$ext';
  }

  void _insertText(String text) {
    final state = context.read<AppState>();
    final value = widget.controller.value;
    final selection = value.selection;
    late final String newText;
    late final TextSelection newSelection;

    if (selection.isValid) {
      newText = value.text.replaceRange(selection.start, selection.end, text);
      newSelection = TextSelection.collapsed(
        offset: selection.start + text.length,
      );
    } else {
      newText = value.text + text;
      newSelection = TextSelection.collapsed(offset: newText.length);
    }

    widget.controller.value = value.copyWith(
      text: newText,
      selection: newSelection,
    );
    _updateComposerFromText(newText, state);
  }

  void _onTextChanged(String text) {
    final state = context.read<AppState>();
    _updateComposerFromText(text, state);
  }

  void _updateComposerFromText(String text, AppState state) {
    // Write the text before touching the mode: setComposerMode notifies
    // listeners, and the state->controller sync must already see the fresh
    // text or it would push the stale draft back into the field.
    state.setComposerText(text, threadStore: _threadStore);
    _applySlashCommandMode(text, state);
    _updateMachinePicker(text, state);
    _updateSkillPicker(text, state);
  }

  /// Index of the `@` starting the token the caret sits in, or null. The
  /// trigger must start a word (beginning of text or after whitespace) and
  /// whitespace ends the query, so `@x and more` is plain text, not a search.
  static int? _machineTriggerAt(String text, int caret) {
    if (caret <= 0 || caret > text.length) return null;
    final at = text.lastIndexOf('@', caret - 1);
    if (at < 0) return null;
    if (at > 0) {
      final prev = text.codeUnitAt(at - 1);
      // space, tab, newline
      if (prev != 0x20 && prev != 0x09 && prev != 0x0A) return null;
    }
    if (text.substring(at + 1, caret).contains(RegExp(r'\s'))) return null;
    return at;
  }

  void _updateMachinePicker(String text, AppState state) {
    // Machine references mint control grants — owner-only.
    if (!state.isOwner) return;
    final isolation =
        _threadStore?.selectedIsolation ?? state.selectedIsolation;
    final threadIsolation =
        _threadStore?.displayDetail?.thread.isolation ??
        state.activeThreadDetail?.thread.isolation;
    if (isolation == 'isolated' || threadIsolation == 'isolated') {
      if (_machineQuery != null) {
        setState(() => _machineQuery = null);
      }
      return;
    }
    final sel = widget.controller.selection;
    final caret = sel.isValid ? sel.baseOffset : text.length;
    final at = _machineTriggerAt(text, caret);
    String? next;
    if (at != null) {
      final query = text.substring(at + 1, caret);
      final dismissed =
          at == _machineDismissedAt && query.startsWith(_machineDismissedQuery);
      if (!dismissed) next = query;
    }
    if (next == _machineQuery) return;
    final opened = next != null && _machineQuery == null;
    setState(() {
      _machineQuery = next;
      _machineHighlight = 0;
      if (next != null) {
        _machineDismissedAt = null;
        _machineDismissedQuery = '';
      }
    });
    // One load per open; a per-keystroke refresh would spam a server that
    // does not have the endpoint.
    if (opened && state.machines.isEmpty) {
      unawaited(state.loadMachines());
    }
  }

  List<Machine> _filteredMachines(AppState state) {
    final referenced = {for (final r in _machineRefsFor(state)) r.id};
    final q = (_machineQuery ?? '').toLowerCase();
    return [
      for (final m in state.machines)
        if (!referenced.contains(m.id) &&
            (q.isEmpty ||
                m.name.toLowerCase().contains(q) ||
                m.host.toLowerCase().contains(q) ||
                m.sshUser.toLowerCase().contains(q)))
          m,
    ];
  }

  void _acceptMachine(Machine machine) {
    final state = context.read<AppState>();
    if (_machineRefsFor(state).length >= maxMachineReferences) {
      // At the cap the pick silently no-ops in the store; keep the typed
      // token instead of deleting text for a chip that never appears.
      _dismissMachinePicker();
      return;
    }
    final value = widget.controller.value;
    final caret = value.selection.isValid
        ? value.selection.baseOffset
        : value.text.length;
    final at = _machineTriggerAt(value.text, caret);
    if (at == null) {
      // The caret left the `@` token (mouse click, arrow keys); close the
      // picker without touching the text or the reference list.
      setState(() => _machineQuery = null);
      return;
    }
    // Replace the `@query` token with nothing: the picked machine shows
    // up as a chip instead of text, like a Discord mention.
    final newText = value.text.replaceRange(at, caret, '');
    widget.controller.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: at),
    );
    _updateComposerFromText(newText, state);
    state.addMachineReference(
      MachineReference(id: machine.id, name: machine.name, kind: machine.kind),
      threadStore: _threadStore,
    );
    setState(() {
      _machineQuery = null;
      _machineDismissedAt = null;
      _machineDismissedQuery = '';
    });
    _focusNode.requestFocus();
  }

  void _acceptHighlightedMachine(AppState state) {
    final machines = _filteredMachines(state);
    if (machines.isEmpty) {
      // Enter on an empty result list dismisses the token outright; closing
      // without recording the dismissal would reopen on the next keystroke.
      _dismissMachinePicker();
      return;
    }
    _acceptMachine(machines[_machineHighlight.clamp(0, machines.length - 1)]);
  }

  void _moveMachineHighlight(int delta, AppState state) {
    final count = _filteredMachines(state).length;
    if (count == 0) return;
    setState(() {
      _machineHighlight = (_machineHighlight + delta) % count;
      if (_machineHighlight < 0) _machineHighlight += count;
    });
  }

  void _dismissMachinePicker() {
    final value = widget.controller.value;
    final caret = value.selection.isValid
        ? value.selection.baseOffset
        : value.text.length;
    final at = _machineTriggerAt(value.text, caret);
    setState(() {
      _machineDismissedAt = at;
      _machineDismissedQuery = at != null
          ? value.text.substring(at + 1, caret)
          : '';
      _machineQuery = null;
    });
  }

  /// True while the caret sits inside a `/name` token at the very start of
  /// the input. Slashes mid-text (paths, `a/b`) never trigger, and a second
  /// `/` inside the token (an absolute path like `/usr`) closes it.
  static bool _skillTriggerActive(String text, int caret) {
    if (caret <= 0 || caret > text.length || !text.startsWith('/')) {
      return false;
    }
    return !text.substring(1, caret).contains(RegExp(r'[\s/\\]'));
  }

  void _updateSkillPicker(String text, AppState state) {
    final sel = widget.controller.selection;
    final caret = sel.isValid ? sel.baseOffset : text.length;
    String? next;
    if (_skillTriggerActive(text, caret)) {
      final query = text.substring(1, caret);
      final dismissed =
          _skillDismissedQuery != null &&
          query.startsWith(_skillDismissedQuery!);
      if (!dismissed) next = query;
    }
    if (next == _skillQuery) return;
    final opened = next != null && _skillQuery == null;
    setState(() {
      _skillQuery = next;
      _skillHighlight = 0;
      if (next != null) _skillDismissedQuery = null;
    });
    if (opened) {
      unawaited(state.loadSkills());
    }
  }

  List<Skill> _filteredSkills(AppState state) {
    final q = (_skillQuery ?? '').toLowerCase();
    return [
      for (final s in state.skills)
        if (q.isEmpty ||
            s.name.toLowerCase().contains(q) ||
            s.description.toLowerCase().contains(q))
          s,
    ];
  }

  /// Complete the `/name` token and leave a trailing space ready for the
  /// skill's arguments. Text already typed after the caret (args the user
  /// wrote ahead of picking) is kept.
  void _acceptSkill(Skill skill) {
    final state = context.read<AppState>();
    final value = widget.controller.value;
    final caret = value.selection.isValid
        ? value.selection.baseOffset
        : value.text.length;
    if (!_skillTriggerActive(value.text, caret)) {
      setState(() => _skillQuery = null);
      return;
    }
    // Replace the whole `/query` token (the caret may sit inside it) and
    // leave exactly one space before any already-typed args.
    final ws = value.text.indexOf(RegExp(r'\s'), 1);
    final tokenEnd = ws < 0 ? value.text.length : ws;
    final suffix = value.text.substring(tokenEnd).trimLeft();
    final newText = '/${skill.name} $suffix';
    final caretAfter = newText.length - suffix.length;
    widget.controller.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: caretAfter),
    );
    setState(() {
      _skillQuery = null;
      _skillDismissedQuery = null;
    });
    _updateComposerFromText(newText, state);
    _focusNode.requestFocus();
  }

  void _acceptHighlightedSkill(AppState state) {
    final skills = _filteredSkills(state);
    if (skills.isEmpty) {
      _dismissSkillPicker();
      return;
    }
    _acceptSkill(skills[_skillHighlight.clamp(0, skills.length - 1)]);
  }

  void _moveSkillHighlight(int delta, AppState state) {
    final count = _filteredSkills(state).length;
    if (count == 0) return;
    setState(() {
      _skillHighlight = (_skillHighlight + delta) % count;
      if (_skillHighlight < 0) _skillHighlight += count;
    });
  }

  void _dismissSkillPicker() {
    final value = widget.controller.value;
    final caret = value.selection.isValid
        ? value.selection.baseOffset
        : value.text.length;
    setState(() {
      _skillDismissedQuery = _skillTriggerActive(value.text, caret)
          ? value.text.substring(1, caret)
          : null;
      _skillQuery = null;
    });
  }

  void _applySlashCommandMode(String text, AppState state) {
    final has = hasAskPrefix(text);
    if (has && _modeFor(state) != ComposerMode.ask) {
      _preAskMode = _modeFor(state);
      _promptDrivenAsk = true;
      state.setComposerMode(
        ComposerMode.ask,
        persist: false,
        threadStore: _threadStore,
      );
    } else if (!has &&
        _promptDrivenAsk &&
        _modeFor(state) == ComposerMode.ask &&
        _preAskMode != null) {
      _promptDrivenAsk = false;
      state.setComposerMode(
        _preAskMode!,
        persist: false,
        threadStore: _threadStore,
      );
    }

    if (_modeFor(state) != ComposerMode.ask) {
      _preAskMode = _modeFor(state);
    }
  }

  @override
  void dispose() {
    _appState?.removeListener(_onAppStateChanged);
    widget.controller.removeListener(_onControllerChanged);
    _focusNode.dispose();
    _attachmentsScroll.dispose();
    _voiceController?.dispose();
    super.dispose();
  }

  bool get _isMobile {
    return switch (defaultTargetPlatform) {
      TargetPlatform.linux ||
      TargetPlatform.macOS ||
      TargetPlatform.windows => false,
      _ => true,
    };
  }

  void _submit(AppState state) {
    final store = _threadStore;
    if ((_effectivePrompt(state).isNotEmpty ||
            (store?.attachments ?? state.attachments).isNotEmpty ||
            (store?.pathRefs ?? state.pathRefs).isNotEmpty ||
            (store?.threadReferences ?? state.threadReferences).isNotEmpty ||
            _gitRefsFor(state).isNotEmpty ||
            _machineRefsFor(state).isNotEmpty) &&
        !_sendingFor(state) &&
        !_sendPendingFor(state) &&
        !(_voiceController?.state.busy ?? false)) {
      widget.controller.clear();
      state.sendMessage(threadStore: _threadStore);
    }
  }

  String _effectivePrompt(AppState state) {
    var prompt = _textFor(state).trim();
    if (_modeFor(state) == ComposerMode.ask) {
      prompt = stripAskPrefix(prompt);
    }
    return prompt;
  }

  String _voiceErrorText(AppLocalizations l, VoiceInputState voice) {
    switch (voice.errorCode) {
      case 'microphone-blocked':
        return l.microphonePermissionRequired;
      case 'already-recording':
        return l.anotherVoiceRecordingActive;
      case 'no-speech':
        return l.noSpeechRecognized;
      case 'draft-changed':
        return l.draftChangedWhileDictating;
      case 'transcription-failed':
        return l.couldNotTranscribe;
      default:
        return voice.error ?? l.couldNotTranscribe;
    }
  }

  void _cycleComposerMode(AppState state) {
    state.setComposerMode(_modeFor(state).next, threadStore: _threadStore);
  }

  void _recallLastPrompt(AppState state) {
    final store = _threadStore;
    final messages =
        (store == null ? state.activeThreadDetail : store.displayDetail)
            ?.messages;
    if (messages == null) return;
    for (final m in messages.reversed) {
      if (m.role == 'user' && m.content.isNotEmpty) {
        state.setComposerText(m.content, threadStore: _threadStore);
        return;
      }
    }
  }

  /// Keep the shared text controller in step with the active thread's draft.
  /// Typing already wrote through to state so this is a no-op then; it only
  /// applies text when the draft changed underneath the input — a thread
  /// switch, a draft restored from disk, or a prompt restored after a failed
  /// send.
  void _syncControllerText(AppState state) {
    final text = _textFor(state);
    if (widget.controller.text == text) return;
    widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  /// Re-evaluate the slash-command bookkeeping when the active thread or its
  /// draft changes underneath us. Text edits go through
  /// [_updateComposerFromText] instead; re-deriving the ask bookkeeping on
  /// every notify would read a half-applied mode/text pair.
  void _syncComposerContext(AppState state) {
    final threadId = _threadStore?.threadId ?? state.activeThreadId;
    if (threadId != _lastThreadId) {
      _lastThreadId = threadId;
      _preAskMode = null;
      _promptDrivenAsk = false;
      _wasSending = _sendingFor(state);
      // The `@` and `/` pickers belong to the old thread's text; never
      // carry them across a switch or keys keep getting hijacked.
      _machineQuery = null;
      _machineDismissedAt = null;
      _machineDismissedQuery = '';
      _skillQuery = null;
      _skillDismissedQuery = null;
      _applySlashCommandMode(_textFor(state), state);
      if (_modeFor(state) == ComposerMode.ask &&
          hasAskPrefix(_textFor(state))) {
        _promptDrivenAsk = true;
        _preAskMode = state.defaultComposerMode;
      }
    }
  }

  /// Selection-only changes never fire `onChanged`, so the picker is
  /// recomputed here too: clicking out of an `@` token closes it and moving
  /// the caret into one opens it.
  void _onControllerChanged() {
    final state = _appState;
    if (state == null) return;
    _updateMachinePicker(widget.controller.text, state);
    _updateSkillPicker(widget.controller.text, state);
  }

  void _onAppStateChanged() {
    if (!mounted) return;
    final state = _appState!;
    _syncComposerContext(state);
    _syncControllerText(state);
    if (_wasSending && !_sendingFor(state) && !_isMobile) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusNode.requestFocus();
      });
    }
    _wasSending = _sendingFor(state);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = context.read<AppState>();
    if (_appState == null) {
      _appState = state;
      _wasSending = _sendingFor(state);
      state.addListener(_onAppStateChanged);
      widget.controller.addListener(_onControllerChanged);
    }
    _syncComposerContext(state);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _appState != null) _syncControllerText(_appState!);
    });
  }

  static Color _modeColor(ComposerMode mode, SemanticColors semantic) =>
      switch (mode) {
        ComposerMode.code => Colors.transparent,
        ComposerMode.plan => semantic.warning,
        ComposerMode.ask => semantic.success,
      };

  static Color? _badgeBackground(ComposerMode mode, SemanticColors semantic) =>
      switch (mode) {
        ComposerMode.code => null,
        ComposerMode.plan => semantic.warningContainer,
        ComposerMode.ask => semantic.successContainer,
      };

  static Color? _badgeForeground(ComposerMode mode, SemanticColors semantic) =>
      switch (mode) {
        ComposerMode.code => null,
        ComposerMode.plan => semantic.onWarningContainer,
        ComposerMode.ask => semantic.onSuccessContainer,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = context.read<AppState>();
    final scopedThreadStore = context.watch<ThreadStore?>();
    if (scopedThreadStore?.threadId != _lastThreadId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final appState = _appState;
        if (appState == null) return;
        _syncComposerContext(appState);
        _syncControllerText(appState);
      });
    }

    return Selector<AppState, _ComposerModel>(
      selector: (_, s) {
        final store = scopedThreadStore;
        return (
          activeThreadId: store?.threadId ?? s.activeThreadId,
          sending: store?.sending ?? s.sending,
          sendPending: store?.sendPending ?? s.sendPending,
          composerEmpty: (store?.composerText ?? s.composerText).isEmpty,
          hasStore: store != null || s.hasActiveThreadStore,
          composerMode: store?.composerMode ?? s.composerMode,
          attachments: store?.attachments ?? s.attachments,
          pathRefs: store?.pathRefs ?? s.pathRefs,
          threadReferences: store?.threadReferences ?? s.threadReferences,
          gitReferences: store?.gitReferences ?? s.gitReferences,
          machineReferences: store?.machineReferences ?? s.machineReferences,
          machines: s.machines,
          skills: s.skills,
          selectedModel: store?.selectedModel ?? s.selectedModel,
          selectedReasoning: store?.selectedReasoning ?? s.selectedReasoning,
          selectedPermission: store?.selectedPermission ?? s.selectedPermission,
          selectedIsolation: store?.selectedIsolation ?? s.selectedIsolation,
          threadIsolation:
              (store == null ? s.activeThreadDetail : store.displayDetail)
                  ?.thread
                  .isolation ??
              'host',
          lastRunStatus: store?.lastRunStatus ?? s.lastRunStatus,
          isolatedWorkspacesOn:
              s.user?.supportsIsolatedWorkspaces == true &&
              s.isolatedWorkspacesEnabled,
          selectedProvider: store?.selectedProvider ?? s.selectedProvider,
          providerLocked:
              (store == null ? s.activeThreadDetail : store.displayDetail)
                  ?.thread
                  .devinSessionId !=
              null,
          models: s.models,
          providers: s.providers,
        );
      },
      builder: (context, model, _) {
        final l = l10n(context);
        final isSending = model.sending || model.sendPending;
        final hasActiveThread = model.activeThreadId != null;
        final hasStore = model.hasStore;
        final missingProvider =
            model.providers.isNotEmpty &&
            model.selectedProvider.isNotEmpty &&
            !model.providers.any(
              (provider) => provider.id == model.selectedProvider,
            );
        final interactive = hasStore && !isSending && !missingProvider;
        final mode = model.composerMode;
        final semantic = SemanticColors.of(context);
        final modeColor = _modeColor(mode, semantic);
        final showBadge = mode != ComposerMode.code;

        final isBypass = model.selectedPermission == 'bypass';
        final showOutline = mode != ComposerMode.code || isBypass;
        final cardRadius = showOutline ? _innerRadius : _outerRadius;
        final cardElevation = showOutline ? 0.0 : 1.0;

        // New attachments append at the end of the strip; without jumping
        // there they land offscreen once the row overflows.
        if (model.attachments.length > _lastAttachmentCount) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (_attachmentsScroll.hasClients) {
              _attachmentsScroll.jumpTo(
                _attachmentsScroll.position.maxScrollExtent,
              );
            }
          });
        }
        _lastAttachmentCount = model.attachments.length;

        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                _PromptOutline(
                  mode: mode,
                  isBypass: isBypass,
                  showOutline: showOutline,
                  modeColor: modeColor,
                  child: Material(
                    color: theme.colorScheme.surfaceContainer,
                    elevation: cardElevation,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(cardRadius),
                      side: BorderSide.none,
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_machineQuery != null)
                            _MachinePicker(
                              key: const Key('machine_picker'),
                              machines: _filteredMachines(state),
                              highlight: _machineHighlight,
                              noneConfigured: model.machines.isEmpty,
                              onPick: _acceptMachine,
                            ),
                          if (_skillQuery != null)
                            _SkillPicker(
                              key: const Key('skill_picker'),
                              skills: _filteredSkills(state),
                              highlight: _skillHighlight,
                              noneFound: model.skills.isEmpty,
                              onPick: _acceptSkill,
                            ),
                          if (model.gitReferences.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (
                                    var i = 0;
                                    i < model.gitReferences.length;
                                    i++
                                  )
                                    Chip(
                                      key: Key(
                                        'git_ref_${model.gitReferences[i].kind}_${model.gitReferences[i].iid}',
                                      ),
                                      avatar: Icon(
                                        model.gitReferences[i].kind ==
                                                'merge_request'
                                            ? Icons.merge_type
                                            : Icons.adjust,
                                        size: 14,
                                      ),
                                      label: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 280,
                                        ),
                                        child: Text(
                                          model.gitReferences[i].displayLabel,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 0,
                                      ),
                                      visualDensity: VisualDensity.compact,
                                      backgroundColor: theme
                                          .colorScheme
                                          .surfaceContainerHigh,
                                      onDeleted: () => state.removeGitReference(
                                        i,
                                        threadStore: _threadStore,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          if (model.machineReferences.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (
                                    var i = 0;
                                    i < model.machineReferences.length;
                                    i++
                                  )
                                    Chip(
                                      key: Key(
                                        'machine_ref_${model.machineReferences[i].id}',
                                      ),
                                      avatar: Icon(
                                        model.machineReferences[i].kind ==
                                                Machine.kindSsh
                                            ? Icons.terminal
                                            : Icons.computer,
                                        size: 14,
                                      ),
                                      label: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 280,
                                        ),
                                        child: Text(
                                          model.machineReferences[i].name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 0,
                                      ),
                                      visualDensity: VisualDensity.compact,
                                      backgroundColor: theme
                                          .colorScheme
                                          .surfaceContainerHigh,
                                      onDeleted: () =>
                                          state.removeMachineReference(
                                            i,
                                            threadStore: _threadStore,
                                          ),
                                    ),
                                ],
                              ),
                            ),
                          if (model.threadReferences.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (
                                    var i = 0;
                                    i < model.threadReferences.length;
                                    i++
                                  )
                                    Chip(
                                      key: Key(
                                        'thread_ref_${model.threadReferences[i].id}',
                                      ),
                                      avatar: const Icon(
                                        Icons.chat_bubble_outline,
                                        size: 14,
                                      ),
                                      label: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 280,
                                        ),
                                        child: Text(
                                          model.threadReferences[i].title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 0,
                                      ),
                                      visualDensity: VisualDensity.compact,
                                      backgroundColor: theme
                                          .colorScheme
                                          .surfaceContainerHigh,
                                      onDeleted: () =>
                                          state.removeThreadReference(
                                            i,
                                            threadStore: _threadStore,
                                          ),
                                    ),
                                ],
                              ),
                            ),
                          if (model.pathRefs.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (
                                    var i = 0;
                                    i < model.pathRefs.length;
                                    i++
                                  )
                                    Chip(
                                      avatar: Icon(
                                        model.pathRefs[i].isDir
                                            ? Icons.folder_outlined
                                            : Icons.insert_drive_file_outlined,
                                        size: 14,
                                      ),
                                      label: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 280,
                                        ),
                                        child: Text(
                                          model.pathRefs[i].path,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 0,
                                      ),
                                      visualDensity: VisualDensity.compact,
                                      backgroundColor: theme
                                          .colorScheme
                                          .surfaceContainerHigh,
                                      onDeleted: () => state.removePathRef(
                                        i,
                                        threadStore: _threadStore,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          if (model.attachments.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: SingleChildScrollView(
                                key: const Key('composer_attachments'),
                                controller: _attachmentsScroll,
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    for (
                                      var i = 0;
                                      i < model.attachments.length;
                                      i++
                                    ) ...[
                                      if (i > 0) const SizedBox(width: 6),
                                      if (isImageMime(
                                            model.attachments[i].mime,
                                          ) &&
                                          model.attachments[i].bytes.isNotEmpty)
                                        AttachmentThumb(
                                          key: Key('composer_attachment_$i'),
                                          bytes: model.attachments[i].bytes,
                                          filename:
                                              model.attachments[i].filename,
                                          onDelete: () =>
                                              state.removeAttachment(
                                                i,
                                                threadStore: _threadStore,
                                              ),
                                          onTap: () => showAttachmentPreview(
                                            context,
                                            bytes: model.attachments[i].bytes,
                                            filename:
                                                model.attachments[i].filename,
                                          ),
                                        )
                                      else
                                        Chip(
                                          avatar: const Icon(
                                            Icons.attach_file,
                                            size: 14,
                                          ),
                                          label: ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              maxWidth: 280,
                                            ),
                                            child: Text(
                                              model.attachments[i].filename,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4,
                                            vertical: 0,
                                          ),
                                          visualDensity: VisualDensity.compact,
                                          backgroundColor: theme
                                              .colorScheme
                                              .surfaceContainerHigh,
                                          onDeleted: () =>
                                              state.removeAttachment(
                                                i,
                                                threadStore: _threadStore,
                                              ),
                                        ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          if ((model.threadIsolation == 'isolated' ||
                                  model.selectedIsolation == 'isolated') &&
                              model.activeThreadId != null)
                            _IsolatedWorkspaceDisplay(
                              threadId: model.activeThreadId!,
                            ),
                          _ComposerVoiceFeedback(
                            voice: _voice(state),
                            failureMessage: (current) =>
                                _voiceErrorText(l, current),
                            onAction: (action) {
                              if (action == 'settings') {
                                final speechIndex = settingsTopicOrder(
                                  state.isOwner,
                                ).indexOf(SettingsTopic.extensions);
                                if (speechIndex >= 0) {
                                  state.setSettingsTopicIndex(speechIndex);
                                }
                                state.setPage(MainPage.settings);
                              } else {
                                unawaited(_toggleDictation(state));
                              }
                            },
                          ),
                          CallbackShortcuts(
                            bindings: {
                              _pasteShortcut: () {
                                _handlePaste();
                              },
                              _macPasteShortcut: () {
                                _handlePaste();
                              },
                              _sendShortcut: () {
                                if (_machineQuery != null) {
                                  _acceptHighlightedMachine(state);
                                } else if (_skillQuery != null) {
                                  _acceptHighlightedSkill(state);
                                } else {
                                  _submit(state);
                                }
                              },
                              _cycleModeShortcut: () =>
                                  _cycleComposerMode(state),
                              if (model.composerEmpty &&
                                  _machineQuery == null &&
                                  _skillQuery == null)
                                const SingleActivator(
                                  LogicalKeyboardKey.arrowUp,
                                ): () =>
                                    _recallLastPrompt(state),
                              // The `@` and `/` pickers own navigation and
                              // dismiss keys while open; otherwise the
                              // field keeps its normal caret behavior.
                              if (_machineQuery != null) ...{
                                const SingleActivator(
                                  LogicalKeyboardKey.arrowDown,
                                ): () =>
                                    _moveMachineHighlight(1, state),
                                const SingleActivator(
                                  LogicalKeyboardKey.arrowUp,
                                ): () =>
                                    _moveMachineHighlight(-1, state),
                                const SingleActivator(
                                  LogicalKeyboardKey.tab,
                                ): () =>
                                    _acceptHighlightedMachine(state),
                                const SingleActivator(
                                  LogicalKeyboardKey.escape,
                                ): _dismissMachinePicker,
                              },
                              if (_skillQuery != null) ...{
                                const SingleActivator(
                                  LogicalKeyboardKey.arrowDown,
                                ): () =>
                                    _moveSkillHighlight(1, state),
                                const SingleActivator(
                                  LogicalKeyboardKey.arrowUp,
                                ): () =>
                                    _moveSkillHighlight(-1, state),
                                const SingleActivator(
                                  LogicalKeyboardKey.tab,
                                ): () =>
                                    _acceptHighlightedSkill(state),
                                const SingleActivator(
                                  LogicalKeyboardKey.escape,
                                ): _dismissSkillPicker,
                              },
                              if (_machineQuery == null && _skillQuery == null)
                                const SingleActivator(
                                  LogicalKeyboardKey.escape,
                                ): () {
                                  final voice = _voiceController;
                                  if (voice != null &&
                                      (voice.state.busy ||
                                          voice.state.phase ==
                                              VoiceInputPhase.error)) {
                                    unawaited(voice.cancel());
                                  }
                                },
                            },
                            child: TextField(
                              key: const Key('composer_input'),
                              controller: widget.controller,
                              focusNode: _focusNode,
                              minLines: 1,
                              maxLines: 6,
                              enabled:
                                  hasActiveThread &&
                                  !isSending &&
                                  !missingProvider,
                              decoration: InputDecoration(
                                border: InputBorder.none,
                                isCollapsed: true,
                                hintText: l10n(context).composerHint,
                              ),
                              style: theme.textTheme.bodyLarge,
                              onChanged: _onTextChanged,
                              contextMenuBuilder: (context, editableTextState) {
                                final items = editableTextState
                                    .contextMenuButtonItems
                                    .map((item) {
                                      if (item.type ==
                                          ContextMenuButtonType.paste) {
                                        return ContextMenuButtonItem(
                                          type: item.type,
                                          label: item.label,
                                          onPressed: _handlePaste,
                                        );
                                      }
                                      return item;
                                    })
                                    .toList();
                                return AdaptiveTextSelectionToolbar.buttonItems(
                                  buttonItems: items,
                                  anchors: editableTextState.contextMenuAnchors,
                                );
                              },
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              IconButton(
                                tooltip: l.attachFiles,
                                icon: const Icon(Icons.attach_file, size: 20),
                                onPressed: interactive
                                    ? () async {
                                        final dz = DropZone.of(context);
                                        if (dz == null) return;
                                        final files = await dz.pick(
                                          multiple: true,
                                        );
                                        if (files.isNotEmpty) {
                                          state.addAttachments(
                                            files,
                                            threadStore: _threadStore,
                                          );
                                        }
                                      }
                                    : null,
                              ),
                              Expanded(
                                child: LayoutBuilder(
                                  key: const Key('composer_dropdowns'),
                                  builder: (context, constraints) {
                                    final compact =
                                        constraints.maxWidth <
                                        _compactDropdownsBreakpoint;
                                    final dropdowns = [
                                      _ModelSelector(
                                        compact: compact,
                                        // Once a provider session exists it
                                        // cannot be resumed by another
                                        // provider, so the picker locks.
                                        providerLocked: model.providerLocked,
                                        enabled: hasStore && !isSending,
                                      ),
                                      _ReasoningDropdown(
                                        models: model.models,
                                        selectedModel: model.selectedModel,
                                        value: model.selectedReasoning,
                                        compact: compact,
                                        enabled: interactive,
                                        onChanged: (effort) {
                                          state.setSelectedReasoning(
                                            effort,
                                            threadStore: _threadStore,
                                          );
                                          state.saveThreadSettings(
                                            threadStore: _threadStore,
                                          );
                                        },
                                      ),
                                      _PermissionDropdown(
                                        value: model.selectedPermission,
                                        compact: compact,
                                        enabled: interactive,
                                        onChanged: (mode) {
                                          state.setSelectedPermission(
                                            mode,
                                            threadStore: _threadStore,
                                          );
                                          state.saveThreadSettings(
                                            threadStore: _threadStore,
                                          );
                                        },
                                      ),
                                      if (model.isolatedWorkspacesOn ||
                                          model.selectedIsolation ==
                                              'isolated' ||
                                          model.threadIsolation == 'isolated')
                                        _IsolationDropdown(
                                          value: model.selectedIsolation,
                                          compact: compact,
                                          enabled:
                                              interactive &&
                                              model.lastRunStatus != 'running',
                                          onChanged: (mode) {
                                            state.setSelectedIsolation(
                                              mode,
                                              threadStore: _threadStore,
                                            );
                                            state.saveThreadSettings(
                                              threadStore: _threadStore,
                                            );
                                          },
                                        ),
                                      _ModeDropdown(
                                        value: model.composerMode,
                                        compact: compact,
                                        enabled: interactive,
                                        onChanged: (mode) =>
                                            state.setComposerMode(
                                              mode,
                                              threadStore: _threadStore,
                                            ),
                                      ),
                                    ];

                                    if (compact) {
                                      return SingleChildScrollView(
                                        scrollDirection: Axis.horizontal,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.center,
                                          children: [
                                            for (
                                              var i = 0;
                                              i < dropdowns.length;
                                              i++
                                            ) ...[
                                              if (i > 0)
                                                const SizedBox(width: 8),
                                              dropdowns[i],
                                            ],
                                          ],
                                        ),
                                      );
                                    }

                                    return Wrap(
                                      spacing: 8,
                                      runSpacing: 0,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: dropdowns,
                                    );
                                  },
                                ),
                              ),
                              _ComposerMicButton(
                                voice: _voice(state),
                                enabled: interactive,
                                onPressed: () =>
                                    unawaited(_toggleDictation(state)),
                              ),
                              ListenableBuilder(
                                listenable: _voice(state),
                                builder: (context, _) {
                                  final voiceBusy = _voice(state).state.busy;
                                  return IconButton.filled(
                                    style: isSending
                                        ? IconButton.styleFrom(
                                            backgroundColor:
                                                theme.colorScheme.error,
                                            foregroundColor:
                                                theme.colorScheme.onError,
                                          )
                                        : null,
                                    tooltip: isSending
                                        ? l10n(context).stopGenerating
                                        : l10n(context).send,
                                    icon: isSending
                                        ? const Icon(Icons.stop, size: 18)
                                        : const Icon(Icons.send, size: 18),
                                    onPressed:
                                        hasStore &&
                                            (isSending || !missingProvider)
                                        ? () {
                                            if (isSending) {
                                              state.stopThread(
                                                threadStore: _threadStore,
                                              );
                                            } else if (!voiceBusy &&
                                                (_effectivePrompt(
                                                      state,
                                                    ).isNotEmpty ||
                                                    model
                                                        .attachments
                                                        .isNotEmpty ||
                                                    model.pathRefs.isNotEmpty ||
                                                    model
                                                        .threadReferences
                                                        .isNotEmpty ||
                                                    model
                                                        .gitReferences
                                                        .isNotEmpty ||
                                                    model
                                                        .machineReferences
                                                        .isNotEmpty)) {
                                              widget.controller.clear();
                                              state.sendMessage(
                                                threadStore: _threadStore,
                                              );
                                            }
                                          }
                                        : null,
                                  );
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (showBadge)
                  Positioned(
                    top: -10,
                    left: 20,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: _badgeBackground(mode, semantic),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: modeColor),
                      ),
                      child: Text(
                        mode.label(l10n(context)),
                        style: TextStyle(
                          color: _badgeForeground(mode, semantic),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Mention-style picker shown while the caret sits in an `@` token. Rows
/// list each machine's name and `host:port`; picking one removes the token
/// and adds a machine reference chip.
class _MachinePicker extends StatelessWidget {
  final List<Machine> machines;
  final int highlight;
  final bool noneConfigured;
  final ValueChanged<Machine> onPick;

  const _MachinePicker({
    super.key,
    required this.machines,
    required this.highlight,
    required this.noneConfigured,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        constraints: const BoxConstraints(maxHeight: 232),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Row(
                children: [
                  Icon(
                    Icons.computer,
                    size: 14,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    l.machinePickerHint,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (machines.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                child: Text(
                  noneConfigured ? l.machinesEmpty : l.machinePickerEmpty,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: machines.length,
                  itemExtent: 40,
                  itemBuilder: (context, i) {
                    final m = machines[i];
                    final active = i == highlight;
                    return InkWell(
                      key: Key('machine_option_${m.id}'),
                      onTap: () => onPick(m),
                      child: Container(
                        color: active
                            ? theme.colorScheme.primaryContainer
                            : null,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Row(
                          children: [
                            Icon(
                              m.isSsh ? Icons.terminal : Icons.computer,
                              size: 14,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                m.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              m.endpoint,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _GitRefDropTarget extends StatelessWidget {
  final Widget child;

  const _GitRefDropTarget({required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = context.read<AppState>();
    final threadStore = context.read<ThreadStore?>();
    return WindowDragRegion(
      accepts: (payload) {
        if (payload.kind != WindowDragKind.git) return false;
        final sending = threadStore?.sending ?? state.sending;
        final sendPending = threadStore?.sendPending ?? state.sendPending;
        return !sending && !sendPending && payload.git != null;
      },
      onAccept: (payload, _) {
        final sending = threadStore?.sending ?? state.sending;
        final sendPending = threadStore?.sendPending ?? state.sendPending;
        final git = payload.git;
        if (sending || sendPending || git == null) return;
        state.addGitReference(git, threadStore: threadStore);
      },
      child: DragTarget<GitReference>(
        onWillAcceptWithDetails: (_) {
          final sending = threadStore?.sending ?? state.sending;
          final sendPending = threadStore?.sendPending ?? state.sendPending;
          return !sending && !sendPending;
        },
        onAcceptWithDetails: (details) {
          final sending = threadStore?.sending ?? state.sending;
          final sendPending = threadStore?.sendPending ?? state.sendPending;
          if (sending || sendPending) return;
          state.addGitReference(details.data, threadStore: threadStore);
        },
        builder: (context, candidateData, rejectedData) {
          final hot =
              candidateData.isNotEmpty || WindowDragRegion.hotOf(context);
          return Stack(
            children: [
              child,
              if (hot)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(_outerRadius),
                        border: Border.all(
                          color: theme.colorScheme.primary,
                          width: 2,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Drop target around the composer for threads dragged out of the sidebar.
/// Dropping a thread adds it as a reference chip; its recent history is sent
/// along as context for the next message.
class _ThreadRefDropTarget extends StatelessWidget {
  final Widget child;

  const _ThreadRefDropTarget({required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = context.read<AppState>();
    final threadStore = context.read<ThreadStore?>();
    return WindowDragRegion(
      accepts: (payload) {
        if (payload.kind != WindowDragKind.thread ||
            payload.source != ThreadDragSource.sidebar) {
          return false;
        }
        final sending = threadStore?.sending ?? state.sending;
        final sendPending = threadStore?.sendPending ?? state.sendPending;
        final activeThreadId = threadStore?.threadId ?? state.activeThreadId;
        return !sending && !sendPending && payload.id != activeThreadId;
      },
      onAccept: (payload, _) {
        final sending = threadStore?.sending ?? state.sending;
        final sendPending = threadStore?.sendPending ?? state.sendPending;
        if (sending || sendPending) return;
        state.addThreadReference(
          ThreadReference(id: payload.id, title: payload.title),
          threadStore: threadStore,
        );
      },
      child: DragTarget<Object>(
        onWillAcceptWithDetails: (details) {
          final thread = threadFromDragData(details.data);
          final sending = threadStore?.sending ?? state.sending;
          final sendPending = threadStore?.sendPending ?? state.sendPending;
          final activeThreadId = threadStore?.threadId ?? state.activeThreadId;
          return thread != null &&
              threadDragSource(details.data) == ThreadDragSource.sidebar &&
              !sending &&
              !sendPending &&
              thread.id != activeThreadId;
        },
        onAcceptWithDetails: (details) {
          final sending = threadStore?.sending ?? state.sending;
          final sendPending = threadStore?.sendPending ?? state.sendPending;
          if (sending || sendPending) {
            return;
          }
          final thread = threadFromDragData(details.data);
          if (thread == null) return;
          state.addThreadReference(
            ThreadReference(id: thread.id, title: thread.title),
            threadStore: threadStore,
          );
        },
        builder: (context, candidateData, rejectedData) {
          final hot =
              candidateData.isNotEmpty || WindowDragRegion.hotOf(context);
          return Stack(
            children: [
              child,
              if (hot)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(_outerRadius),
                        border: Border.all(
                          color: theme.colorScheme.primary,
                          width: 2,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Drop target around the composer for nodes dragged out of the files panel.
/// Dropping a file or folder adds it as a prompt reference (a path the agent
/// reads on the backend machine); nothing is uploaded.
class _PathRefDropTarget extends StatelessWidget {
  final Widget child;

  const _PathRefDropTarget({required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = context.read<AppState>();
    final threadStore = context.read<ThreadStore?>();
    return WindowDragRegion(
      accepts: (payload) {
        if (payload.kind != WindowDragKind.path) return false;
        final sending = threadStore?.sending ?? state.sending;
        final sendPending = threadStore?.sendPending ?? state.sendPending;
        return !sending && !sendPending;
      },
      onAccept: (payload, _) {
        final sending = threadStore?.sending ?? state.sending;
        final sendPending = threadStore?.sendPending ?? state.sendPending;
        if (sending || sendPending) return;
        state.addPathRef(
          payload.path,
          isDir: payload.isDir,
          threadStore: threadStore,
        );
      },
      child: DragTarget<FileTreeNode>(
        onWillAcceptWithDetails: (_) {
          final sending = threadStore?.sending ?? state.sending;
          final sendPending = threadStore?.sendPending ?? state.sendPending;
          return !sending && !sendPending;
        },
        onAcceptWithDetails: (details) {
          final sending = threadStore?.sending ?? state.sending;
          final sendPending = threadStore?.sendPending ?? state.sendPending;
          if (sending || sendPending) {
            return;
          }
          final node = details.data;
          state.addPathRef(
            node.fullPathString,
            isDir: node.entry.isDir,
            threadStore: threadStore,
          );
        },
        builder: (context, candidateData, rejectedData) {
          final hot =
              candidateData.isNotEmpty || WindowDragRegion.hotOf(context);
          return Stack(
            children: [
              child,
              if (hot)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(_outerRadius),
                        border: Border.all(
                          color: theme.colorScheme.primary,
                          width: 2,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
