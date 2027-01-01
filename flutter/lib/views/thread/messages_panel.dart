part of '../thread_page.dart';

class _MessagesPanel extends StatelessWidget {
  final ThreadDetail? detail;
  final bool loading;
  final bool streamingHasParts;
  final bool sending;
  final bool sendPending;
  final ScrollController controller;
  final bool hasServer;
  final ConnectionStatus connectionStatus;
  final String? serverName;
  const _MessagesPanel({
    required this.detail,
    required this.loading,
    required this.streamingHasParts,
    required this.sending,
    required this.sendPending,
    required this.controller,
    required this.hasServer,
    required this.connectionStatus,
    required this.serverName,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (detail == null) {
      if (loading) {
        return Center(
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: theme.colorScheme.primary,
          ),
        );
      }
      if (!hasServer) {
        final state = context.read<AppState>();
        return Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(48),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.cloud_off_outlined,
                  size: 48,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 16),
                Text(
                  l10n(context).addServerFromSettingsPrompt,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton.tonal(
                  onPressed: () => state.setPage(MainPage.settings),
                  child: Text(l10n(context).settings),
                ),
              ],
            ),
          ),
        );
      }
      if (connectionStatus == ConnectionStatus.disconnected) {
        final state = context.read<AppState>();
        final name = serverName;
        return Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(48),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.cloud_off_outlined,
                  size: 48,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 16),
                Text(
                  l10n(context).serverUnreachableTitle,
                  style: theme.textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
                if (name != null && name.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    l10n(context).serverUnreachableDetail(name),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton.tonal(
                  onPressed: state.checkConnection,
                  child: Text(l10n(context).retry),
                ),
              ],
            ),
          ),
        );
      }

      return Center(
        child: Padding(
          padding: const EdgeInsets.all(48),
          child: Text(
            l10n(context).selectOrCreateThreadToChat,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final messages = detail!.messages;
    final hasStreaming = sending && streamingHasParts;
    // selectedProvider tracks the live picker value, so it stays correct when
    // the provider is switched on a thread that has no session yet; the
    // persisted thread.providerId would go stale until the next reload.
    final threadStore = context.read<ThreadStore>();
    final model = threadStore.selectedModel;

    if (messages.isEmpty && !hasStreaming && !sendPending) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(48),
          child: Text(
            l10n(context).startConversationHint,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    // Interleave date separators: each marks the start of a new calendar day
    // in chronological order. Messages without a timestamp join whatever day
    // the previous dated message belongs to.
    final items = <Object>[];
    DateTime? lastDay;
    for (final m in messages) {
      final created = m.createdAt?.toLocal();
      if (created != null) {
        final day = DateTime(created.year, created.month, created.day);
        if (day != lastDay) items.add(day);
        lastDay = day;
      }
      items.add(m);
    }
    final lastMessage = messages.isEmpty ? null : messages.last;

    return SelectionArea(
      child: ListView.builder(
        controller: controller,
        reverse: true,
        physics: const ClampingScrollPhysics(),
        padding: const EdgeInsets.symmetric(vertical: 24),
        addAutomaticKeepAlives: false,
        addRepaintBoundaries: true,
        scrollCacheExtent: const ScrollCacheExtent.pixels(200),
        itemCount: items.length + (hasStreaming ? 1 : 0),
        itemBuilder: (context, index) {
          if (hasStreaming && index == 0) {
            return _StreamingMessageTile(
              key: ValueKey('streaming-${detail!.thread.id}'),
              threadId: detail!.thread.id,
              model: model,
            );
          }
          final offset = hasStreaming ? 1 : 0;
          final item = items[items.length - 1 - (index - offset)];
          if (item is DateTime) {
            return _DateSeparator(day: item);
          }
          final message = item as Message;
          return _MessageItem(
            key: ValueKey(
              message.id ??
                  message.clientMessageId ??
                  identityHashCode(message),
            ),
            message: message,
            threadId: detail!.thread.id,
            isLastMessage: identical(message, lastMessage),
            sending: sending,
          );
        },
      ),
    );
  }
}

@immutable
class _StreamingMessageModel {
  final List<MessagePart> parts;
  final int digest;
  final bool thinkingActive;
  final String? startedAt;
  final bool waitingApproval;
  final bool waitingAnswer;

  const _StreamingMessageModel({
    required this.parts,
    required this.digest,
    required this.thinkingActive,
    required this.startedAt,
    required this.waitingApproval,
    required this.waitingAnswer,
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! _StreamingMessageModel) return false;
    return digest == other.digest &&
        thinkingActive == other.thinkingActive &&
        startedAt == other.startedAt &&
        waitingApproval == other.waitingApproval &&
        waitingAnswer == other.waitingAnswer;
  }

  @override
  int get hashCode => Object.hash(
    digest,
    thinkingActive,
    startedAt,
    waitingApproval,
    waitingAnswer,
  );
}

/// The live assistant row subscribes to stream parts on its own. Keeping that
/// subscription out of [_MessagesPanel] means a token does not rebuild the
/// persisted timeline or rescan its date separators.
class _StreamingMessageTile extends StatelessWidget {
  final String threadId;
  final String model;

  const _StreamingMessageTile({
    super.key,
    required this.threadId,
    required this.model,
  });

  @override
  Widget build(BuildContext context) {
    final threadStore = context.read<ThreadStore?>();
    return Selector<AppState, _StreamingMessageModel>(
      selector: (_, state) => _StreamingMessageModel(
        parts: threadStore?.streamingParts ?? state.streamingParts,
        digest: threadStore?.streamingDigest ?? state.streamingDigest,
        thinkingActive:
            threadStore?.streamingThinkingActive ??
            state.streamingThinkingActive,
        startedAt: threadStore?.startedAt ?? state.startedAt,
        waitingApproval:
            (threadStore?.pendingPermissionRequest ??
                state.pendingPermissionRequest) !=
            null,
        waitingAnswer:
            (threadStore?.pendingAskRequest ?? state.pendingAskRequest) !=
            null,
      ),
      shouldRebuild: (prev, next) => prev != next,
      builder: (context, streaming, _) {
        if (streaming.parts.isEmpty) return const SizedBox.shrink();
        return _MessageItem(
          key: const ValueKey('streaming-message'),
          message: Message(
            role: 'assistant',
            content: '',
            attachments: null,
            parts: streaming.parts,
            partsDigest: streaming.digest,
            model: model,
          ),
          threadId: threadId,
          thinkingActive: streaming.thinkingActive,
          sending: true,
          streaming: true,
          highlightCode: false,
          startedAt: streaming.startedAt,
          waitingApproval: streaming.waitingApproval,
          waitingAnswer: streaming.waitingAnswer,
        );
      },
    );
  }
}

/// A day divider between messages from different calendar dates.
class _DateSeparator extends StatelessWidget {
  final DateTime day;
  const _DateSeparator({required this.day});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l = l10n(context);
    final now = clock.now();
    final today = DateTime(now.year, now.month, now.day);
    final label = day == today
        ? l.today
        : day == today.subtract(const Duration(days: 1))
        ? l.yesterday
        : MaterialLocalizations.of(context).formatMediumDate(day);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
      child: Row(
        children: [
          Expanded(child: Divider(color: theme.dividerColor.withAlpha(80))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(child: Divider(color: theme.dividerColor.withAlpha(80))),
        ],
      ),
    );
  }
}
