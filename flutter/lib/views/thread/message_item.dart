part of '../thread_page.dart';

class _MessageItem extends StatefulWidget {
  final Message message;
  final String threadId;
  final bool thinkingActive;
  final bool isLastMessage;
  final bool sending;
  final bool streaming;
  final bool highlightCode;
  final String? startedAt;
  final bool waitingApproval;
  final bool waitingAnswer;
  const _MessageItem({
    super.key,
    required this.message,
    required this.threadId,
    this.thinkingActive = false,
    this.isLastMessage = false,
    this.sending = false,
    this.streaming = false,
    this.highlightCode = true,
    this.startedAt,
    this.waitingApproval = false,
    this.waitingAnswer = false,
  });

  @override
  State<_MessageItem> createState() => _MessageItemState();
}

class _MessageItemState extends State<_MessageItem> {
  static const _maxPreviewChars = 600;
  static const _maxPreviewLines = 8;
  static const _minChunkChars = 10000;
  static const _maxChunkChars = 100000;
  static final _markdownStyleCache = Expando<MarkdownStyleSheet>(
    'message_markdown_style_sheet',
  );

  late Message _message;
  late Message _previewMessage;
  final _runsProjector = IncrementalMessageRunsProjector();
  final Map<String, ({MessageRun row, bool working, Widget widget})>
  _rowWidgetCache = {};
  List<MessageRun> _rows = [];
  ThemeData? _lastTheme;
  SyntaxHighlighter? _syntaxHighlighter;
  ApiService? _lastApi;
  markdown.ExtensionSet? _linkExtensionSet;
  bool _expanded = false;
  bool _isFull = false;
  bool _loadingMore = false;
  String _error = '';
  bool _isVisible = false;
  ScrollPosition? _scrollPosition;
  bool _visibilityCheckScheduled = false;
  // Bumped whenever didUpdateWidget or _resetToPreview replaces _message. Stale
  // chunk responses see the mismatch and return without touching _loadingMore;
  // the caller that incremented the token is responsible for resetting the flag.
  int _loadToken = 0;

  @override
  void initState() {
    super.initState();
    _previewMessage = widget.message;
    _message = widget.message;
    _isFull = !_message.truncated;
    _rows = _runsProjector.project(_effectiveMessage.allParts);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final theme = Theme.of(context);
    if (!identical(theme, _lastTheme)) {
      _lastTheme = theme;
      _syntaxHighlighter = SyntaxHighlighter(theme);
      _rowWidgetCache.clear();
    }
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _scrollPosition) {
      _scrollPosition?.isScrollingNotifier.removeListener(_onScrollActivity);
      _scrollPosition = position;
      _scrollPosition?.isScrollingNotifier.addListener(_onScrollActivity);
    }
    _maybeScheduleVisibilityCheck();
  }

  @override
  void didUpdateWidget(covariant _MessageItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.highlightCode != widget.highlightCode) {
      _rowWidgetCache.clear();
    }
    final incoming = widget.message;
    final idChanged = incoming.id != _previewMessage.id;
    if (idChanged ||
        incoming.truncated != _previewMessage.truncated ||
        incoming != _previewMessage) {
      _loadToken++;
      _previewMessage = incoming;
      _message = incoming;
      if (idChanged) {
        _expanded = false;
        _rowWidgetCache.clear();
      }
      _isFull = !incoming.truncated;
      _loadingMore = false;
      _error = '';
      _rows = _runsProjector.project(_effectiveMessage.allParts);
      _maybeScheduleVisibilityCheck();
    }
  }

  @override
  void dispose() {
    _scrollPosition?.isScrollingNotifier.removeListener(_onScrollActivity);
    super.dispose();
  }

  bool get _isAssistant => _message.role == 'assistant';

  bool get _working {
    if (widget.thinkingActive) return true;
    final parts = _message.parts;
    if (parts == null) return false;
    return parts.any(
      (p) =>
          p.type == 'tool_call' &&
          p.toolCall != null &&
          p.toolCall!.status != 'completed' &&
          p.toolCall!.status != 'failed',
    );
  }

  bool get _shouldCollapse {
    if (_message.role != 'user' || _expanded) return false;
    final content = _message.content;
    if (content.length <= _maxPreviewChars) {
      var lines = 1;
      for (var i = 0; i < content.length; i++) {
        if (content.codeUnitAt(i) == 0x0A) {
          lines++;
          if (lines > _maxPreviewLines) return true;
        }
      }
      return false;
    }
    var lines = 1;
    var runes = 0;
    for (final _ in content.runes) {
      runes++;
      if (runes > _maxPreviewChars) return true;
    }
    for (var i = 0; i < content.length; i++) {
      if (content.codeUnitAt(i) == 0x0A) {
        lines++;
        if (lines > _maxPreviewLines) return true;
      }
    }
    return false;
  }

  String? get _previewText {
    if (!_shouldCollapse) return null;
    final content = _message.content;
    var charEnd = content.length;
    var runeCount = 0;
    final iterator = RuneIterator(content);
    while (iterator.moveNext()) {
      if (runeCount == _maxPreviewChars) {
        charEnd = iterator.rawIndex;
        break;
      }
      runeCount++;
    }
    var lineEnd = content.length;
    var newlineCount = 0;
    for (var i = 0; i < content.length && i < charEnd; i++) {
      if (content.codeUnitAt(i) == 0x0A) {
        newlineCount++;
        if (newlineCount == _maxPreviewLines) {
          lineEnd = i;
          break;
        }
      }
    }
    final end = lineEnd < charEnd ? lineEnd : charEnd;
    return content.substring(0, end);
  }

  Message get _effectiveMessage {
    final preview = _previewText;
    if (preview != null) {
      return _message.copyWith(content: preview, parts: []);
    }
    return _message;
  }

  int _chunkSize(int total, int loaded) {
    final remaining = total - loaded;
    if (remaining <= _minChunkChars) return _minChunkChars;
    final target = math.max(1, (total / 5).ceil());
    return math.min(_maxChunkChars, math.max(_minChunkChars, target));
  }

  void _onScrollActivity() {
    if (!(_scrollPosition?.isScrollingNotifier.value ?? true)) {
      _maybeScheduleVisibilityCheck();
    }
  }

  void _maybeScheduleVisibilityCheck() {
    if (_scrollPosition?.isScrollingNotifier.value ?? false) return;
    if (_visibilityCheckScheduled) return;
    _visibilityCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibilityCheckScheduled = false;
      if (mounted) _checkVisibility();
    });
  }

  static const _visibilityMargin = 64.0;

  void _checkVisibility() {
    if (!mounted) return;
    if (_scrollPosition?.isScrollingNotifier.value ?? false) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || box.size.isEmpty) return;

    final viewport = RenderAbstractViewport.of(box) as RenderBox?;
    if (viewport == null || viewport.size.isEmpty) return;

    final itemOffset = box.localToGlobal(Offset.zero, ancestor: viewport);
    final itemRect = itemOffset & box.size;
    final viewportRect = Offset.zero & viewport.size;
    final isVisible = itemRect.overlaps(
      viewportRect.inflate(_visibilityMargin),
    );

    final wasVisible = _isVisible;
    _isVisible = isVisible;

    if (!wasVisible && isVisible) {
      if (!_isFull && !_loadingMore && _message.truncated && _isAssistant) {
        _loadMoreChunks();
      }
    } else if (wasVisible && !isVisible) {
      _resetToPreview();
    }
  }

  void _resetToPreview() {
    final needsUpdate = _message != _previewMessage || _loadingMore;
    if (!needsUpdate) return;
    if (!mounted) return;
    _loadToken++;
    setState(() {
      _message = _previewMessage;
      _expanded = false;
      _isFull = !_previewMessage.truncated;
      _error = '';
      _loadingMore = false;
      _rows = _runsProjector.project(_effectiveMessage.allParts);
    });
  }

  Future<void> _loadMoreChunks() async {
    if (_isFull || _loadingMore || !_isVisible) return;

    while (mounted && _isVisible) {
      final state = context.read<AppState>();
      final threadId = context.read<ThreadStore>().threadId;
      final messageId = _message.id;
      final total = _message.totalChars;
      if (messageId == null || total == null) break;

      final offset = _message.content.runes.length;
      if (offset >= total) {
        setState(() {
          _isFull = true;
          _loadingMore = false;
        });
        break;
      }

      final token = _loadToken;
      setState(() => _loadingMore = true);
      try {
        final limit = _chunkSize(total, offset);
        final chunk = await state.api.getMessageChunk(
          threadId,
          messageId,
          offset: offset,
          limit: limit,
        );
        if (!mounted) return;

        if (_loadToken != token) {
          return;
        }

        if (_message.id != messageId) {
          setState(() => _loadingMore = false);
          return;
        }

        final currentLoaded = _message.content.runes.length;
        if (!_isVisible || currentLoaded != offset) {
          setState(() => _loadingMore = false);
          return;
        }

        if (chunk.content.isEmpty) {
          setState(() {
            _loadingMore = false;
            _isFull = true;
          });
          break;
        }

        setState(() {
          _message = _message.copyWith(
            content: _message.content + chunk.content,
            totalChars: chunk.totalChars ?? total,
          );
          _loadingMore = false;
          _error = '';
          _isFull =
              _message.content.runes.length >= (_message.totalChars ?? total);
          _rows = _runsProjector.project(_effectiveMessage.allParts);
        });
      } catch (e) {
        if (!mounted) return;
        if (_loadToken != token) {
          return;
        }
        if (_message.id != messageId) {
          setState(() => _loadingMore = false);
          return;
        }
        setState(() {
          _loadingMore = false;
          _error = '$e';
        });
        return;
      }
    }
  }

  Widget _buildTextContent(BuildContext context, String text, String role) {
    final theme = Theme.of(context);
    final displayText = widget.streaming ? text : stripPlanMarkup(text);
    if (role == 'assistant') {
      final highlighter = _syntaxHighlighter ?? SyntaxHighlighter(theme);
      Widget markdownFor(String value) =>
          _buildMarkdownBody(context, value, highlighter);
      if (widget.streaming) {
        return _StreamingMarkdownBody(
          text: displayText,
          builder: markdownFor,
          cacheKey: highlighter,
        );
      }
      return markdownFor(displayText);
    }
    return Linkify(
      text: displayText,
      onOpen: (link) => context.read<AppState>().openLink(link.url),
      style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
      linkStyle: theme.textTheme.bodyLarge?.copyWith(
        height: 1.5,
        color: theme.colorScheme.primary,
        decoration: TextDecoration.underline,
      ),
    );
  }

  MarkdownStyleSheet _styleSheetFor(ThemeData theme) {
    return _markdownStyleCache[theme] ??= MarkdownStyleSheet.fromTheme(theme)
        .copyWith(
          p: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
          code: theme.textTheme.bodySmall?.copyWith(
            fontFamily: 'monospace',
            backgroundColor: theme.colorScheme.surfaceContainerHigh,
          ),
          codeblockDecoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(8),
          ),
          codeblockPadding: const EdgeInsets.all(12),
          tableHead: theme.textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.bold,
            color: theme.colorScheme.onSurface,
          ),
          tableBody: theme.textTheme.bodyMedium,
          tableBorder: TableBorder(
            horizontalInside: BorderSide(
              color: theme.dividerColor.withAlpha(128),
            ),
          ),
          tableCellsPadding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 4,
          ),
        );
  }

  markdown.ExtensionSet _extensionSetFor(
    LinkMetadataCache cache,
    ApiService api,
  ) {
    if (!identical(_lastApi, api) || _linkExtensionSet == null) {
      _lastApi = api;
      _linkExtensionSet = enrichedLinkExtensionSet(
        cache: cache,
        loader: api.linkMetadata,
      );
    }
    return _linkExtensionSet!;
  }

  Widget _buildMarkdownBody(
    BuildContext context,
    String data,
    SyntaxHighlighter highlighter,
  ) {
    final theme = Theme.of(context);
    final api = context.read<AppState>().api;
    final cache = LinkMetadataCache.instance;
    final extensionSet = _extensionSetFor(cache, api);
    final styleSheet = _styleSheetFor(theme);
    final builders = <String, MarkdownElementBuilder>{
      'pre': _PreBuilder(
        highlighter: highlighter,
        highlight: widget.highlightCode,
      ),
      'external_link_icon': ExternalLinkIconBuilder(),
    };

    Widget buildBody(Key? key) => MarkdownBody(
      key: key,
      data: data,
      selectable: false,
      onTapLink: (txt, href, title) {
        if (href != null) context.read<AppState>().openLink(href);
      },
      extensionSet: extensionSet,
      builders: builders,
      styleSheet: styleSheet,
    );

    if (!mayContainExternalUrl(data)) {
      return buildBody(null);
    }
    return LinkMetadataRefresh(
      cache: cache,
      sourceText: data,
      builder: buildBody,
    );
  }

  Widget _buildRows(BuildContext context, List<MessageRun> rows) {
    final children = <Widget>[];
    final working = _working;
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      children.add(
        _cachedRowWidget(context, row, working && i == rows.length - 1),
      );
    }
    if (_rowWidgetCache.length > rows.length) {
      final liveIds = rows.map((row) => row.id).toSet();
      _rowWidgetCache.removeWhere((id, _) => !liveIds.contains(id));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: children,
    );
  }

  Widget _cachedRowWidget(BuildContext context, MessageRun row, bool working) {
    final cached = _rowWidgetCache[row.id];
    if (cached != null &&
        identical(cached.row, row) &&
        cached.working == working) {
      return cached.widget;
    }
    final widget = switch (row) {
      TextRun(:final text) => KeyedSubtree(
        key: ValueKey(row.id),
        child: _buildTextContent(context, text, _message.role),
      ),
      ThinkingRun(:final text) => _ThinkingBlock(
        key: ValueKey(row.id),
        text: text,
        working: working,
      ),
      ToolRun(:final tool) => _ToolCallItem(key: ValueKey(row.id), tool: tool),
      ToolGroupRun(:final tools) => _ToolGroupRow(
        key: ValueKey(row.id),
        tools: tools,
      ),
    };
    _rowWidgetCache[row.id] = (row: row, working: working, widget: widget);
    return widget;
  }

  Widget _buildAttachment(BuildContext context, Attachment a) {
    if (!a.isImage ||
        a.isPathRef ||
        a.isThreadRef ||
        a.isMachineRef ||
        a.isGitRef) {
      return _attachmentChip(Theme.of(context), a);
    }
    final bytes = a.bytes;
    if (bytes != null && bytes.isNotEmpty) {
      return AttachmentThumb(
        bytes: bytes,
        filename: a.filename,
        onTap: () =>
            showAttachmentPreview(context, bytes: bytes, filename: a.filename),
      );
    }
    final messageId = _message.id;
    final index = a.index;
    if (messageId == null || index == null) {
      return _attachmentChip(Theme.of(context), a);
    }
    return _RemoteAttachmentThumb(
      key: ValueKey('attachment-thumb-$messageId-$index'),
      attachment: a,
      threadId: widget.threadId,
      messageId: messageId,
    );
  }

  bool get _lastRowIsLiveThinking {
    if (!widget.thinkingActive || _rows.isEmpty) return false;
    return _rows.last is ThinkingRun;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final message = _message;
    final l = l10n(context);
    final rows = _rows;
    final showLoading =
        message.role == 'assistant' && message.content.isEmpty && rows.isEmpty;
    final showShowMore = _shouldCollapse;
    final showLoadingMore = _isAssistant && _message.truncated && _loadingMore;
    final showLoadError =
        _isAssistant &&
        _message.truncated &&
        _error.isNotEmpty &&
        !_loadingMore;
    final attachments =
        message.attachments != null && message.attachments!.isNotEmpty
        ? Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final a in message.attachments!)
                _buildAttachment(context, a),
            ],
          )
        : null;

    final body = Column(
      crossAxisAlignment: message.role == 'user'
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        if (message.role == 'system' || message.role == 'error') ...[
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                message.role == 'system'
                    ? Icons.info_outline
                    : Icons.warning_amber_outlined,
                size: 14,
                color: message.role == 'system'
                    ? theme.colorScheme.onSurfaceVariant
                    : theme.colorScheme.error,
              ),
              const SizedBox(width: 6),
              Text(
                message.role == 'system'
                    ? l.messageRoleSystem
                    : l.messageRoleError,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: message.role == 'system'
                      ? theme.colorScheme.onSurfaceVariant
                      : theme.colorScheme.error,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
        ],
        if (rows.isNotEmpty)
          _MessageContextMenu(
            message: _message,
            isLastMessage: widget.isLastMessage,
            sending: widget.sending,
            child: message.role == 'user'
                ? _UserBubble(child: _buildRows(context, rows))
                : _buildRows(context, rows),
          ),
        if (showLoading)
          Text(
            l10n(context).messageLoading,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        if (showShowMore) ...[
          const SizedBox(height: 4),
          TextButton(
            onPressed: () => setState(() {
              _expanded = true;
              _rows = _runsProjector.project(_effectiveMessage.allParts);
            }),
            child: Text(l10n(context).showMore),
          ),
        ],
        if (showLoadingMore) ...[
          const SizedBox(height: 4),
          Text(
            l10n(context).loadingMore,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (showLoadError) ...[
          const SizedBox(height: 4),
          ErrorPrompt(message: _error),
        ],
        if (attachments != null) ...[const SizedBox(height: 8), attachments],
        _MessageActions(
          message: _message,
          isLastMessage: widget.isLastMessage,
          sending: widget.sending,
        ),
        if (widget.streaming && widget.sending && !_lastRowIsLiveThinking) ...[
          const SizedBox(height: 8),
          ElapsedTimeIndicator(
            startedAt: widget.startedAt,
            active: true,
            thinking: widget.thinkingActive,
            activity: resolveLiveActivity(
              thinkingActive: widget.thinkingActive,
              parts: message.parts ?? const [],
              waitingApproval: widget.waitingApproval,
              waitingAnswer: widget.waitingAnswer,
            ),
          ),
        ],
      ],
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (message.role != 'user') return body;
          return Align(
            alignment: Alignment.centerRight,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: constraints.maxWidth * 0.82,
              ),
              child: body,
            ),
          );
        },
      ),
    );
  }
}

class _UserBubble extends StatelessWidget {
  final Widget child;
  const _UserBubble({required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: child,
      ),
    );
  }
}

class _MessageContextMenu extends StatelessWidget {
  final Message message;
  final bool isLastMessage;
  final bool sending;
  final Widget child;

  const _MessageContextMenu({
    required this.message,
    this.isLastMessage = false,
    this.sending = false,
    required this.child,
  });

  static final _mrUrlPattern = RegExp(
    r'https?://[^\s<>"`{}|\\^`\[\]]+?/-/merge_requests/\d+',
    caseSensitive: false,
  );

  LinkedMergeRequestRef? get _firstLink {
    for (final match in _mrUrlPattern.allMatches(message.content)) {
      final ref = LinkedMergeRequestRef.tryParse(match.group(0)!);
      if (ref != null) return ref;
    }
    return null;
  }

  bool _isLinkedToActiveThread(LinkedMergeRequestRef ref, ThreadStore store) {
    final thread = store.displayDetail?.thread;
    final linked = thread?.linkedMr;
    if (linked == null) return false;
    return linked.hostname == ref.hostname &&
        linked.projectPath == ref.projectPath &&
        linked.iid == ref.iid;
  }

  void _show(BuildContext context, Offset position) {
    final ref = _firstLink;
    final canCopy = message.content.isNotEmpty;
    final canEdit = message.role == 'user' && message.id != null && !sending;
    final canRegenerate =
        (message.role == 'assistant' || message.role == 'error') &&
        message.id != null &&
        isLastMessage &&
        !sending;
    if (ref == null && !canCopy && !canEdit && !canRegenerate) return;

    final state = context.read<AppState>();
    final l = l10n(context);
    final renderBox = context.findRenderObject() as RenderBox?;
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (renderBox == null || overlay == null || overlay.size.isEmpty) return;

    final global = renderBox.localToGlobal(position, ancestor: overlay);
    final relative = RelativeRect.fromSize(
      Rect.fromPoints(global, global.translate(2, 2)),
      overlay.size,
    );

    final items = <PopupMenuEntry<void>>[
      if (canCopy)
        PopupMenuItem(
          child: Text(l.copyMessage),
          onTap: () => _copyMessage(
            context,
            message.role == 'assistant'
                ? stripPlanMarkup(message.content)
                : message.content,
          ),
        ),
      if (canEdit)
        PopupMenuItem(
          child: Text(l.editAndResend),
          onTap: () => _editAndResend(context, message),
        ),
      if (canRegenerate)
        PopupMenuItem(
          child: Text(l.regenerate),
          onTap: () => context.read<ThreadStore>().resendMessage(message),
        ),
    ];

    if (ref != null) {
      final isLinked = _isLinkedToActiveThread(
        ref,
        context.read<ThreadStore>(),
      );
      final threadId = context.read<ThreadStore>().threadId;
      items.addAll([
        PopupMenuItem(
          child: Text(l.openLink),
          onTap: () => state.openLink(ref.webUrl),
        ),
        PopupMenuItem(
          child: Text(l.copyLink),
          onTap: () async {
            await Clipboard.setData(ClipboardData(text: ref.webUrl));
          },
        ),
        PopupMenuItem(
          child: Text(isLinked ? l.unlinkFromThread : l.linkToThread),
          onTap: () {
            if (isLinked) {
              state.unlinkThreadLinkedMr(threadId);
            } else {
              state.setThreadLinkedMr(threadId, ref.webUrl);
            }
          },
        ),
      ]);
    }
    if (items.isEmpty) return;

    showMenu(context: context, position: relative, items: items);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTapUp: (details) => _show(context, details.localPosition),
      onLongPressStart: (details) => _show(context, details.localPosition),
      child: child,
    );
  }
}

/// Filename chip used for non-image attachments and as the fallback while an
/// image blob is still loading or cannot be fetched.
Widget _attachmentChip(ThemeData theme, Attachment a) {
  return Chip(
    avatar: Icon(
      a.isMachineRef
          ? (a.machineKind == 'ssh' ? Icons.terminal : Icons.computer)
          : a.isGitRef
          ? (a.gitRefKind == 'merge_request' ? Icons.merge_type : Icons.adjust)
          : a.isThreadRef
          ? Icons.chat_bubble_outline
          : a.isPathRef
          ? (a.isDir ? Icons.folder_outlined : Icons.insert_drive_file_outlined)
          : Icons.attach_file,
      size: 14,
    ),
    label: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: Text(
        a.isGitRef
            ? '${a.gitRefKind == 'merge_request' && a.gitRefProvider == 'gitlab' ? '!' : '#'}${a.gitRefIid} ${a.filename}'
            : a.filename,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0),
    visualDensity: VisualDensity.compact,
    backgroundColor: theme.colorScheme.surfaceContainerHigh,
  );
}

/// Image attachment tile that pulls the stored blob from the backend. Shows
/// the filename chip until the bytes arrive, and permanently when the request
/// fails (e.g. messages sent before attachments were persisted).
class _RemoteAttachmentThumb extends StatefulWidget {
  final Attachment attachment;
  final String threadId;
  final int messageId;

  const _RemoteAttachmentThumb({
    super.key,
    required this.attachment,
    required this.threadId,
    required this.messageId,
  });

  @override
  State<_RemoteAttachmentThumb> createState() => _RemoteAttachmentThumbState();
}

class _RemoteAttachmentThumbState extends State<_RemoteAttachmentThumb> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final att = await context.read<AppState>().api.getMessageAttachment(
        widget.threadId,
        widget.messageId,
        widget.attachment.index!,
      );
      if (!mounted || att.bytes.isEmpty) return;
      setState(() => _bytes = att.bytes);
    } catch (_) {
      // The chip stays; missing or unreadable blobs are not fatal.
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes == null) {
      return _attachmentChip(Theme.of(context), widget.attachment);
    }
    return AttachmentThumb(
      bytes: bytes,
      filename: widget.attachment.filename,
      onTap: () => showAttachmentPreview(
        context,
        bytes: bytes,
        filename: widget.attachment.filename,
      ),
    );
  }
}

/// Markdown for the live assistant turn. Completed blocks keep their widget
/// identity and input text, so flutter_markdown_plus does not parse them
/// again; only the unfinished tail is rebuilt as tokens arrive.
class _StreamingMarkdownBody extends StatefulWidget {
  final String text;
  final Widget Function(String text) builder;
  final Object? cacheKey;

  const _StreamingMarkdownBody({
    required this.text,
    required this.builder,
    this.cacheKey,
  });

  @override
  State<_StreamingMarkdownBody> createState() => _StreamingMarkdownBodyState();
}

class _StreamingMarkdownBodyState extends State<_StreamingMarkdownBody> {
  final _stripper = PlanMarkupStreamStripper();
  final _splitter = MarkdownStreamSplitter();
  late MarkdownStreamSplit _split;

  @override
  void initState() {
    super.initState();
    _split = _splitter.update(_stripper.update(widget.text));
  }

  @override
  void didUpdateWidget(covariant _StreamingMarkdownBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text != oldWidget.text) {
      _split = _splitter.update(_stripper.update(widget.text));
    }
  }

  @override
  Widget build(BuildContext context) {
    return IncrementalMarkdownBlocks(
      split: _split,
      builder: widget.builder,
      cacheKey: widget.cacheKey,
    );
  }
}
