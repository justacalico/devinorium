part of '../thread_page.dart';

class _MessagesPanel extends StatelessWidget {
  final ThreadDetail? detail;
  final bool loading;
  final List<MessagePart> streamingParts;
  final int streamingDigest;
  final bool streamingThinkingActive;
  final bool sending;
  final bool sendPending;
  final ScrollController controller;
  final bool hasServer;
  final ConnectionStatus connectionStatus;
  final String? serverName;
  const _MessagesPanel({
    required this.detail,
    required this.loading,
    required this.streamingParts,
    required this.streamingDigest,
    required this.streamingThinkingActive,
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
    final hasStreaming = sending && streamingParts.isNotEmpty;
    // selectedProvider tracks the live picker value, so it stays correct when
    // the provider is switched on a thread that has no session yet; the
    // persisted thread.providerId would go stale until the next reload.
    final providerId = context.select<AppState, String>(
      (s) => s.selectedProvider,
    );
    final model = context.select<AppState, String>((s) => s.selectedModel);
    final username = context.select<AppState, String>(
      (s) => s.user?.username ?? '',
    );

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
            return _MessageItem(
              key: const ValueKey('streaming'),
              message: Message(
                role: 'assistant',
                content: '',
                attachments: null,
                parts: streamingParts,
                partsDigest: streamingDigest,
                model: model,
              ),
              threadId: detail!.thread.id,
              providerId: providerId,
              username: username,
              thinkingActive: streamingThinkingActive,
              sending: true,
              highlightCode: false,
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
            providerId: providerId,
            username: username,
            isLastMessage: identical(message, lastMessage),
            sending: sending,
          );
        },
      ),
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
    final now = DateTime.now();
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
