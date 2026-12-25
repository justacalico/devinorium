part of '../thread_page.dart';

/// The chat view: a scrollable message list on top, and a fixed composer
/// at the bottom. The composer never scrolls off-screen because it lives
/// outside the messages' scroll view.
class ChatView extends StatefulWidget {
  const ChatView({super.key});

  @override
  State<ChatView> createState() => _ChatViewState();
}

@immutable
class _ChatModel {
  final String? activeThreadId;
  final ThreadDetail? detail;
  final bool loading;
  final int messageCount;
  final bool streamingHasParts;
  final String? pendingAskRequestId;
  final bool sending;
  final bool sendPending;
  final bool thinkingActive;
  final String? startedAt;
  final RateLimitWait? rateLimit;
  final bool hasServer;
  final ConnectionStatus connectionStatus;
  final String? serverName;

  const _ChatModel({
    required this.activeThreadId,
    required this.detail,
    required this.loading,
    required this.messageCount,
    required this.streamingHasParts,
    required this.pendingAskRequestId,
    required this.sending,
    required this.sendPending,
    required this.thinkingActive,
    required this.startedAt,
    required this.rateLimit,
    required this.hasServer,
    required this.connectionStatus,
    required this.serverName,
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! _ChatModel) return false;
    return activeThreadId == other.activeThreadId &&
        detail == other.detail &&
        loading == other.loading &&
        messageCount == other.messageCount &&
        streamingHasParts == other.streamingHasParts &&
        pendingAskRequestId == other.pendingAskRequestId &&
        sending == other.sending &&
        sendPending == other.sendPending &&
        thinkingActive == other.thinkingActive &&
        startedAt == other.startedAt &&
        rateLimit == other.rateLimit &&
        hasServer == other.hasServer &&
        connectionStatus == other.connectionStatus &&
        serverName == other.serverName;
  }

  @override
  int get hashCode => Object.hash(
    activeThreadId,
    detail,
    loading,
    messageCount,
    streamingHasParts,
    pendingAskRequestId,
    sending,
    sendPending,
    thinkingActive,
    startedAt,
    rateLimit,
    hasServer,
    connectionStatus,
    serverName,
  );
}

@immutable
class _PlanOverlayModel {
  final Plan? plan;
  final bool expanded;
  final bool dismissed;

  const _PlanOverlayModel({
    this.plan,
    required this.expanded,
    required this.dismissed,
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! _PlanOverlayModel) return false;
    return plan == other.plan &&
        expanded == other.expanded &&
        dismissed == other.dismissed;
  }

  @override
  int get hashCode => Object.hash(plan, expanded, dismissed);
}

class _ChatViewState extends State<ChatView> {
  static const _loadMoreThreshold = 800.0;
  static const _autoScrollThreshold = 80.0;

  final _scrollController = ScrollController();
  final _composerController = TextEditingController();
  bool _autoScroll = true;
  int _lastMessageCount = 0;
  int _observedStreamingDigest = 0;
  String? _lastThreadId;
  AppState? _appState;
  bool _loadingMore = false;
  bool _jumpingAfterLoad = false;
  ScrollPosition? _scrollPosition;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(() {
      if (!_scrollController.hasClients) return;
      final position = _scrollController.position;
      _autoScroll = position.pixels < _autoScrollThreshold;
      _attachScrollEndListener(position);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = context.read<AppState>();
    if (identical(_appState, state)) return;
    _appState?.removeListener(_onStreamingActivity);
    _appState = state;
    final store = context.read<ThreadStore?>();
    _observedStreamingDigest = store?.streamingDigest ?? state.streamingDigest;
    state.addListener(_onStreamingActivity);
  }

  void _onStreamingActivity() {
    final state = _appState;
    if (state == null) return;
    final store = context.read<ThreadStore?>();
    final digest = store?.streamingDigest ?? state.streamingDigest;
    if (digest == _observedStreamingDigest) return;
    _observedStreamingDigest = digest;
    _maybeScrollToBottom();
  }

  void _attachScrollEndListener(ScrollPosition position) {
    if (_scrollPosition == position) return;
    _scrollPosition?.isScrollingNotifier.removeListener(_onScrollEnd);
    _scrollPosition = position;
    _scrollPosition!.isScrollingNotifier.addListener(_onScrollEnd);
  }

  void _onScrollEnd() {
    if (_scrollPosition == null || _scrollPosition!.isScrollingNotifier.value) {
      return;
    }
    if (_jumpingAfterLoad) {
      _jumpingAfterLoad = false;
      return;
    }
    final position = _scrollPosition!;
    final max = position.maxScrollExtent;
    final pos = position.pixels;
    final distFromTop = max - pos;
    if (distFromTop < _loadMoreThreshold && pos > 0 && !_loadingMore) {
      _loadMore();
    }
  }

  void _loadMore() {
    if (!mounted || !_scrollController.hasClients) return;
    final store = context.read<ThreadStore?>();
    _loadingMore = true;
    final oldMax = _scrollController.position.maxScrollExtent;
    final future = store != null
        ? store.loadMoreMessages()
        : context.read<AppState>().loadMoreMessages();
    future.whenComplete(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) {
          _loadingMore = false;
          return;
        }
        try {
          final newPos = _scrollController.position.pixels;
          final newMax = _scrollController.position.maxScrollExtent;
          final delta = newMax - oldMax;
          // Only adjust if the user is still near the top from before load.
          if (delta > 0 && newPos >= oldMax - _loadMoreThreshold) {
            _jumpingAfterLoad = true;
            _scrollController.jumpTo((newPos + delta).clamp(0, newMax));
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _jumpingAfterLoad = false;
            });
          }
        } finally {
          _loadingMore = false;
        }
      });
    });
  }

  @override
  void dispose() {
    _appState?.removeListener(_onStreamingActivity);
    _scrollPosition?.isScrollingNotifier.removeListener(_onScrollEnd);
    _scrollController.dispose();
    _composerController.dispose();
    super.dispose();
  }

  void _maybeScrollToBottom({bool force = false}) {
    if (!force && !_autoScroll) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.jumpTo(0);
      // Reversed ListView may correct the scroll offset after the initial
      // jump when a new child is laid out. Give the next frame a chance to
      // settle and snap back if it drifted above the auto-scroll threshold.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        if (_autoScroll &&
            _scrollController.position.pixels > _autoScrollThreshold) {
          _scrollController.jumpTo(0);
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final threadStore = context.read<ThreadStore?>();
    return Selector<AppState, _ChatModel>(
      selector: (_, state) {
        final store = threadStore;
        final detail = store == null
            ? state.activeThreadDetail
            : store.displayDetail;
        return _ChatModel(
          activeThreadId: store?.threadId ?? state.activeThreadId,
          detail: detail,
          loading:
              (store?.status ?? ThreadStoreStatus.empty) ==
                  ThreadStoreStatus.loading ||
              (store == null && state.activeThreadLoading),
          messageCount: detail?.messages.length ?? 0,
          streamingHasParts:
              (store?.streamingParts ?? state.streamingParts).isNotEmpty,
          pendingAskRequestId:
              (store == null
                      ? state.pendingAskRequest
                      : store.pendingAskRequest)
                  ?.requestId,
          sending: store?.sending ?? state.sending,
          sendPending: store?.sendPending ?? state.sendPending,
          thinkingActive:
              store?.streamingThinkingActive ?? state.streamingThinkingActive,
          startedAt: store == null ? state.startedAt : store.startedAt,
          rateLimit: store == null ? state.rateLimit : store.rateLimit,
          hasServer: state.activeServerId != null,
          connectionStatus: state.connectionStatus,
          serverName: _serverDisplayName(state),
        );
      },
      shouldRebuild: (prev, next) => prev != next,
      builder: (context, model, child) {
        final msgCount = model.messageCount;
        final newMessage = msgCount != _lastMessageCount;
        if (newMessage) {
          // Keep the view at the bottom while the user is actively sending.
          if (model.sending) _autoScroll = true;
          _maybeScrollToBottom(force: model.sending);
        }
        _lastMessageCount = msgCount;

        // A page that fits inside the viewport gives the user no way to
        // scroll to the top, so earlier history would be unreachable.
        // Keep filling until the list scrolls or hasMore runs out.
        if (model.detail?.hasMore == true && !_loadingMore) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !_scrollController.hasClients || _loadingMore) {
              return;
            }
            if (_scrollController.position.maxScrollExtent <= 0) {
              _loadMore();
            }
          });
        }

        final threadId = model.activeThreadId;
        if (threadId != _lastThreadId) {
          _lastThreadId = threadId;
          _autoScroll = true;
          _maybeScrollToBottom(force: true);
        }

        return Column(
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _MessagesPanel(
                    detail: model.detail,
                    loading: model.loading,
                    streamingHasParts: model.streamingHasParts,
                    sending: model.sending,
                    sendPending: model.sendPending,
                    controller: _scrollController,
                    hasServer: model.hasServer,
                    connectionStatus: model.connectionStatus,
                    serverName: model.serverName,
                  ),
                  // Between send and the first streamed part there is no
                  // streaming row to pin the indicator to; float it at the
                  // bottom so the list extent does not churn while the user
                  // is scrolled up.
                  if ((model.sending || model.sendPending) &&
                      !model.streamingHasParts)
                    Positioned(
                      bottom: 8,
                      left: 24,
                      child: _ThinkingIndicator(),
                    ),
                  Positioned(
                    top: 16,
                    left: 16,
                    right: 16,
                    child: _PlanOverlay(),
                  ),
                ],
              ),
            ),
            if (model.pendingAskRequestId != null)
              AskRequestPanel(key: ValueKey(model.pendingAskRequestId))
            else ...[
              if (model.sending)
                Padding(
                  padding: const EdgeInsets.fromLTRB(32, 0, 24, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ElapsedTimeIndicator(
                          key: ValueKey(model.startedAt),
                          startedAt: model.startedAt,
                          active: model.sending,
                          thinking: model.thinkingActive,
                        ),
                        if (model.rateLimit != null) ...[
                          const SizedBox(width: 8),
                          RateLimitCountdown(
                            key: ValueKey(model.rateLimit!.retryAt),
                            wait: model.rateLimit!,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              TapRegion(
                onTapOutside: (_) => VoiceInputController.cancelActive(),
                child: _PathRefDropTarget(
                  child: _ThreadRefDropTarget(
                    child: _GitRefDropTarget(
                      child: _Composer(controller: _composerController),
                    ),
                  ),
                ),
              ),
              if (!model.loading)
                const SafeArea(
                  top: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(child: BranchToolbar()),
                        ThreadUsageIndicator(),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        );
      },
    );
  }
}

/// What the empty state names the dead server: the profile label (usually
/// its host), falling back to the stored base URL.
String? _serverDisplayName(AppState state) {
  final profile = state.multiServerState.activeProfile;
  if (profile == null) return null;
  return profile.label.isNotEmpty ? profile.label : profile.baseUrl;
}

class _ThinkingIndicator extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.psychology_outlined,
            size: 14,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Text(
            l10n(context).thinking,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
