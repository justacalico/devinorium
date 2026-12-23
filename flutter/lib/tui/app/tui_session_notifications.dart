part of 'tui_session_controller.dart';

extension TuiSessionNotifications on TuiSessionController {
  void _handleNotification(JsonRpcNotification notification) {
    final params = notification.params;
    switch (notification.method) {
      case 'server/state':
        _replace(server, params);
      case 'thread/state':
        if (asString(params['thread_id']) == activeThreadId) {
          _replace(threadState, params);
          _publishRestoredDraft();
        }
        final thread = asMap(params['thread']);
        if (thread.isNotEmpty) _upsertThread(thread);
        _syncRunningFromThreadState(params);
      case 'thread/messages':
        if (asString(params['thread_id']) == activeThreadId) {
          messages
            ..clear()
            ..addAll(asMapList(params['messages']));
          _replace(messagePaging, {
            'total_messages': params['total_messages'],
            'before_cursor': params['before_cursor'],
            'has_more': params['has_more'] == true,
          });
        }
      case 'thread/streaming':
        if (asString(params['thread_id']) == activeThreadId) {
          _replace(streaming, asMap(params['streaming']));
        }
      case 'thread/error':
        if (asString(params['thread_id']) == activeThreadId) {
          error = asString(params['error']);
        }
      case 'runs/state':
        _handleRunsState(params);
    }
    onChanged();
  }

  void _handleRunsState(Map<String, dynamic> params) {
    final payload = asMap(params['payload']);
    if (params['kind'] == 'runs') {
      runningThreadIds
        ..clear()
        ..addAll((payload['running_ids'] as List? ?? []).whereType<String>());
      return;
    }
    final threadId = asString(payload['thread_id']);
    if (threadId.isEmpty) return;
    if (asString(payload['status']) == 'running') {
      runningThreadIds.add(threadId);
    } else {
      runningThreadIds.remove(threadId);
    }
  }

  void _syncRunningFromThreadState(Map<String, dynamic> state) {
    final threadId = asString(state['thread_id']);
    if (threadId.isEmpty) return;
    if (asString(state['last_run_status']) == 'running' ||
        state['sending'] == true) {
      runningThreadIds.add(threadId);
    } else if (asString(state['last_run_status']).isNotEmpty) {
      runningThreadIds.remove(threadId);
    }
  }
}
