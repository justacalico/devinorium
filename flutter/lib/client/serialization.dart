import '../models/models.dart';
import '../state/streaming_state.dart';

String _cap(String value, [int max = 64 * 1024]) {
  if (value.length <= max) return value;
  return '${value.substring(value.length - max)}\n[truncated]';
}

Map<String, dynamic> projectToJson(Project project) => {
  'id': project.id,
  'name': project.name,
  'path': project.path,
  'position': project.position,
  'pinned': project.pinned,
  'is_repo': project.isRepo,
  'branch': project.gitBranch,
  'project_type': project.projectType,
  'group_id': project.groupId,
  'node_id': project.nodeId,
  'created_at': project.createdAt,
  'updated_at': project.updatedAt,
};

Map<String, dynamic> threadToJson(Thread thread) => {
  'id': thread.id,
  'title': thread.title,
  'thread_group_id': thread.threadGroupId,
  'project_id': thread.projectId,
  'provider_id': thread.providerId,
  'model': thread.model,
  'permission_mode': thread.permissionMode,
  'reasoning_effort': thread.reasoningEffort,
  'branch': thread.branch,
  'worktree_path': thread.worktreePath,
  'worktree_state': thread.worktreeState,
  'worktree_deleted_at': thread.worktreeDeletedAt,
  'worktree_cleanup_warning': thread.worktreeCleanupWarning,
  'env_mode': thread.envMode,
  'isolation': thread.isolation,
  'workspace_state': thread.workspaceState,
  'pinned': thread.pinned,
  'created_at': thread.createdAt,
  'updated_at': thread.updatedAt,
  'last_message_role': thread.lastMessageRole,
  'unread': thread.unread,
  'share_id': thread.shareId,
  'linked_mr': thread.linkedMr == null
      ? null
      : {
          'provider': thread.linkedMr!.provider,
          'hostname': thread.linkedMr!.hostname,
          'project_path': thread.linkedMr!.projectPath,
          'iid': thread.linkedMr!.iid,
          'web_url': thread.linkedMr!.webUrl,
        },
};

Map<String, dynamic> planToJson(Plan plan) => {
  'explanation': plan.explanation,
  'steps': [
    for (final step in plan.steps) {'step': step.step, 'status': step.status},
  ],
};

Map<String, dynamic> attachmentToJson(Attachment attachment) => {
  'filename': attachment.filename,
  'size': attachment.size,
  'mime': attachment.mime,
  'index': attachment.index,
  'kind': attachment.isPathRef
      ? 'path'
      : attachment.isThreadRef
      ? 'thread'
      : attachment.isMachineRef
      ? 'machine'
      : attachment.isGitRef
      ? 'git'
      : 'file',
  'is_dir': attachment.isDir,
  'machine_kind': attachment.machineKind,
  'git_kind': attachment.gitRefKind,
  'provider': attachment.gitRefProvider,
  'iid': attachment.gitRefIid,
  'web_url': attachment.gitRefUrl,
};

Map<String, dynamic> fileDiffToJson(FileDiff diff) => {
  'path': diff.path,
  'old_text': diff.oldText == null ? null : _cap(diff.oldText!),
  'new_text': _cap(diff.newText),
};

Map<String, dynamic> toolCallToJson(ToolCallData tool) => {
  'id': tool.id,
  'title': tool.title,
  'kind': tool.kind,
  'status': tool.status,
  'command': tool.command,
  'output': tool.output == null ? null : _cap(tool.output!),
  'output_delta': tool.outputDelta,
  'output_truncated': tool.outputTruncated,
  'output_preview': tool.outputPreview,
  'changed_files': tool.changedFiles,
  'diffs': [for (final diff in tool.diffs) fileDiffToJson(diff)],
};

Map<String, dynamic> messagePartToJson(MessagePart part) {
  if (part.type == 'tool_call' && part.toolCall != null) {
    return {'type': part.type, ...toolCallToJson(part.toolCall!)};
  }
  return {
    'type': part.type,
    'id': part.id,
    'content': part.content == null ? null : _cap(part.content!),
  };
}

Map<String, dynamic> messageToJson(Message message) => {
  'id': message.id,
  'role': message.role,
  'content': _cap(message.content),
  'thinking': message.thinking == null ? null : _cap(message.thinking!),
  'attachments': [
    for (final attachment in message.attachments ?? const <Attachment>[])
      attachmentToJson(attachment),
  ],
  'parts': [
    for (final part in message.parts ?? const <MessagePart>[])
      messagePartToJson(part),
  ],
  'model': message.model,
  'client_message_id': message.clientMessageId,
  'created_at': message.createdAt?.toIso8601String(),
  'turn_id': message.turnId,
  'seq': message.seq,
  'truncated': message.truncated,
  'total_chars': message.totalChars,
  'truncated_at': message.truncatedAt,
};

Map<String, dynamic> permissionToJson(PermissionRequest request) => {
  'request_id': request.requestId,
  'scope': request.scope,
  'title': request.title,
  'input': request.input,
  'options': [
    for (final option in request.options)
      {'id': option.id, 'kind': option.kind, 'label': option.label},
  ],
};

Map<String, dynamic> askToJson(AskRequest request) => {
  'request_id': request.requestId,
  'message': request.message,
  'questions': [
    for (final question in request.questions)
      {
        'id': question.id,
        'prompt': question.prompt,
        'description': question.description,
        'field_type': question.fieldType,
        'required': question.required,
        'options': [
          for (final option in question.options)
            {'value': option.value, 'label': option.label},
        ],
      },
  ],
};

Map<String, dynamic> rateLimitToJson(RateLimitWait wait) => {
  'retry_at': wait.retryAt.toIso8601String(),
  'attempt': wait.attempt,
  'max_attempts': wait.maxAttempts,
  'message': wait.message,
};

Map<String, dynamic> usageTotalsToJson(UsageTotals usage) => {
  'records': usage.records,
  'input_tokens': usage.inputTokens,
  'output_tokens': usage.outputTokens,
  'thought_tokens': usage.thoughtTokens,
  'cached_read_tokens': usage.cachedReadTokens,
  'cached_write_tokens': usage.cachedWriteTokens,
  'total_tokens': usage.totalTokens,
  'costs': [
    for (final cost in usage.costs)
      {'currency': cost.currency, 'amount': cost.amount},
  ],
};

Map<String, dynamic> contextUsageToJson(ThreadContextUsage context) => {
  'has_session': context.hasSession,
  'usage': usageTotalsToJson(context.usage),
};

Map<String, dynamic> streamingToJson(StreamingSnapshot snapshot) => {
  'phase': snapshot.phase.name,
  'parts': [for (final part in snapshot.parts) messagePartToJson(part)],
  'thinking_active': snapshot.thinkingActive,
  'last_seq': snapshot.lastSeq,
  'permission': snapshot.pendingPermission == null
      ? null
      : permissionToJson(snapshot.pendingPermission!),
  'ask': snapshot.pendingAsk == null ? null : askToJson(snapshot.pendingAsk!),
  'plan': snapshot.plan == null ? null : planToJson(snapshot.plan!),
  'error': snapshot.error,
  'started_at': snapshot.startedAt,
  'rate_limit': snapshot.rateLimit == null
      ? null
      : rateLimitToJson(snapshot.rateLimit!),
  'digest': snapshot.digest,
};

Map<String, dynamic> messagePageToJson(MessagePage page) => {
  'messages': [for (final message in page.messages) messageToJson(message)],
  'total': page.total,
  'turn_limit': page.turnLimit,
  'raw_count': page.rawCount,
  'before_cursor': page.beforeCursor,
  'has_more': page.hasMore,
};

Map<String, dynamic> modelToJson(ModelInfo model) => {
  'id': model.id,
  'label': model.label,
  'cost_tier': model.costTier,
  'family': model.family,
  'cost_summary': model.costSummary,
  'max_context_tokens': model.maxContextTokens,
  'max_output_tokens': model.maxOutputTokens,
  'default_reasoning_effort': model.defaultReasoningEffort,
  'supported_reasoning_efforts': model.supportedReasoningEfforts,
};

Map<String, dynamic> providerToJson(ProviderInfo provider) => {
  'id': provider.id,
  'name': provider.name,
  'display_name': provider.displayName,
  'enabled': provider.enabled,
  'installed': provider.installed,
  'status': provider.status,
  'version': provider.version,
  'message': provider.message,
  'available': provider.isAvailable,
};
