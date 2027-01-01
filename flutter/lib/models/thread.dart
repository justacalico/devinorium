import '../client/equality.dart';

import 'package:path/path.dart' as p;

import 'git.dart';
import 'messages.dart';

class _Unset {
  const _Unset();
}

const Object _unset = _Unset();

class Project {
  final int id;
  final String name;
  final String path;
  final int position;
  final bool pinned;
  final bool isRepo;
  final String gitBranch;
  final String projectType;
  final int? groupId;

  /// Paired node this project lives on; null means this server.
  final String? nodeId;
  final String createdAt;
  final String updatedAt;

  Project({
    required this.id,
    required this.name,
    required this.path,
    this.position = 0,
    this.pinned = false,
    this.isRepo = false,
    this.gitBranch = '',
    this.projectType = 'generic',
    this.groupId,
    this.nodeId,
    required this.createdAt,
    required this.updatedAt,
  });

  factory Project.fromJson(Map<String, dynamic> j) => Project(
    id: (j['id'] as num).toInt(),
    name: j['name'] as String,
    path: j['path'] as String,
    position: (j['position'] as num?)?.toInt() ?? 0,
    pinned: j['pinned'] as bool? ?? false,
    isRepo: j['is_repo'] as bool? ?? false,
    gitBranch: j['branch'] as String? ?? '',
    projectType: j['project_type'] as String? ?? 'generic',
    groupId: (j['group_id'] as num?)?.toInt(),
    nodeId: j['node_id'] as String?,
    createdAt: j['created_at'] as String? ?? '',
    updatedAt: j['updated_at'] as String? ?? '',
  );

  Project copyWith({
    int? id,
    String? name,
    String? path,
    int? position,
    bool? pinned,
    bool? isRepo,
    String? gitBranch,
    String? projectType,
    Object? groupId = _unset,
    Object? nodeId = _unset,
    String? createdAt,
    String? updatedAt,
  }) => Project(
    id: id ?? this.id,
    name: name ?? this.name,
    path: path ?? this.path,
    position: position ?? this.position,
    pinned: pinned ?? this.pinned,
    isRepo: isRepo ?? this.isRepo,
    gitBranch: gitBranch ?? this.gitBranch,
    projectType: projectType ?? this.projectType,
    groupId: groupId is _Unset ? this.groupId : (groupId as int?),
    nodeId: nodeId is _Unset ? this.nodeId : (nodeId as String?),
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! Project) return false;
    return id == other.id &&
        name == other.name &&
        path == other.path &&
        position == other.position &&
        pinned == other.pinned &&
        isRepo == other.isRepo &&
        gitBranch == other.gitBranch &&
        projectType == other.projectType &&
        groupId == other.groupId &&
        nodeId == other.nodeId &&
        createdAt == other.createdAt &&
        updatedAt == other.updatedAt;
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    name,
    path,
    position,
    pinned,
    isRepo,
    gitBranch,
    projectType,
    groupId,
    nodeId,
    createdAt,
    updatedAt,
  ]);
}

LinkedMergeRequestRef? _parseLinkedMr(Object? raw) {
  if (raw is! Map<String, dynamic>) return null;
  try {
    return LinkedMergeRequestRef.fromJson(raw);
  } catch (_) {
    return null;
  }
}

class ThreadOrchestration {
  final String parentThreadId;
  final String relationshipType;
  final String status;
  final String resultDeliveryState;

  const ThreadOrchestration({
    required this.parentThreadId,
    required this.relationshipType,
    required this.status,
    required this.resultDeliveryState,
  });

  factory ThreadOrchestration.fromJson(Map<String, dynamic> j) =>
      ThreadOrchestration(
        parentThreadId: j['parent_thread_id'] as String? ?? '',
        relationshipType: j['relationship_type'] as String? ?? '',
        status: j['status'] as String? ?? '',
        resultDeliveryState: j['result_delivery_state'] as String? ?? '',
      );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ThreadOrchestration) return false;
    return parentThreadId == other.parentThreadId &&
        relationshipType == other.relationshipType &&
        status == other.status &&
        resultDeliveryState == other.resultDeliveryState;
  }

  @override
  int get hashCode => Object.hash(
    parentThreadId,
    relationshipType,
    status,
    resultDeliveryState,
  );
}

class Thread {
  final String id;
  final String title;
  final int? threadGroupId;
  final int projectId;
  final String? devinSessionId;
  final String providerId;
  final String model;
  final String permissionMode;
  final String reasoningEffort;
  final String? permissions;
  final String? branch;
  final String? worktreePath;
  final String worktreeState;
  final String? worktreeDeletedAt;
  final String? worktreeCleanupWarning;
  final String envMode;
  final String isolation;
  final String workspaceState;
  final String? nodeId;
  final bool pinned;
  final String createdAt;
  final String updatedAt;
  final LinkedMergeRequestRef? linkedMr;

  /// Per-thread cap on reply tokens. Null falls back to the model's
  /// advertised output limit.
  final int? maxOutputTokens;

  /// Role of the newest persisted message. Lets the sidebar show a status
  /// tag for threads that have no live run event to go by.
  final String? lastMessageRole;

  /// True while the thread holds unseen output. The sidebar's "done" tag is
  /// only shown for unread threads, so opening one clears the badge until a
  /// new result lands. Defaults to true so older servers without the field
  /// keep the previous always-shown behavior.
  final bool unread;

  /// Public share id while the thread is published at `/shared/<id>` on the
  /// server; null when the transcript is private.
  final String? shareId;

  /// Delegation metadata when another thread created this thread through the
  /// orchestration server.
  final ThreadOrchestration? orchestration;

  Thread({
    required this.id,
    required this.title,
    this.threadGroupId,
    required this.projectId,
    this.devinSessionId,
    this.providerId = 'devin-cli',
    required this.model,
    required this.permissionMode,
    this.reasoningEffort = '',
    this.permissions,
    this.branch,
    this.worktreePath,
    this.worktreeState = 'active',
    this.worktreeDeletedAt,
    this.worktreeCleanupWarning,
    this.envMode = 'local',
    this.isolation = 'host',
    this.workspaceState = 'absent',
    this.nodeId,
    this.pinned = false,
    required this.createdAt,
    required this.updatedAt,
    this.linkedMr,
    this.maxOutputTokens,
    this.lastMessageRole,
    this.unread = true,
    this.shareId,
    this.orchestration,
  });

  factory Thread.fromJson(Map<String, dynamic> j) => Thread(
    id: j['id'] as String,
    title: j['title'] as String,
    threadGroupId: j['thread_group_id'] as int?,
    projectId: (j['project_id'] as num?)?.toInt() ?? 0,
    devinSessionId: j['devin_session_id'] as String?,
    providerId: j['provider_id'] as String? ?? 'devin-cli',
    model: j['model'] as String? ?? '',
    permissionMode: j['permission_mode'] as String? ?? 'normal',
    reasoningEffort: j['reasoning_effort'] as String? ?? '',
    permissions: j['permissions'] as String?,
    branch: j['branch'] as String?,
    worktreePath: j['worktree_path'] as String?,
    worktreeState: j['worktree_state'] as String? ?? 'active',
    worktreeDeletedAt: j['worktree_deleted_at'] as String?,
    worktreeCleanupWarning: j['worktree_cleanup_warning'] as String?,
    envMode: j['env_mode'] as String? ?? 'local',
    isolation: j['isolation'] as String? ?? 'host',
    workspaceState: j['workspace_state'] as String? ?? 'absent',
    nodeId: j['node_id'] as String?,
    pinned: j['pinned'] as bool? ?? false,
    createdAt: j['created_at'] as String? ?? '',
    updatedAt: j['updated_at'] as String? ?? '',
    linkedMr: _parseLinkedMr(j['linked_mr']),
    maxOutputTokens: (j['max_output_tokens'] as num?)?.toInt(),
    lastMessageRole: j['last_message_role'] as String?,
    unread: j['unread'] as bool? ?? true,
    shareId: j['share_id'] as String?,
    orchestration: j['orchestration'] is Map<String, dynamic>
        ? ThreadOrchestration.fromJson(
            j['orchestration'] as Map<String, dynamic>,
          )
        : null,
  );

  /// A short display name for the thread's active worktree.
  ///
  /// Returns the last segment of [worktreePath] when one is set, otherwise
  /// falls back to [branch] for worktree-mode threads that have not yet been
  /// associated with a path.
  String? get worktreeName {
    final wt = worktreePath;
    if (wt != null && wt.isNotEmpty) {
      final name = _worktreeBasename(wt);
      if (name.isNotEmpty && !_isRootPath(name, wt)) return name;
    }
    final b = branch;
    if (envMode == 'worktree' && b != null && b.isNotEmpty) return b;
    return null;
  }

  Thread copyWith({
    String? title,
    String? updatedAt,
    bool? pinned,
    bool? unread,
    String? envMode,
    String? isolation,
    String? workspaceState,
    LinkedMergeRequestRef? linkedMr,
    Object? linkedMrOrNull = const _Unset(),
    Object? branch = const _Unset(),
    Object? worktreePath = const _Unset(),
    Object? worktreeState = const _Unset(),
    Object? worktreeDeletedAt = const _Unset(),
    Object? worktreeCleanupWarning = const _Unset(),
    Object? nodeId = const _Unset(),
    Object? maxOutputTokens = const _Unset(),
    Object? shareId = const _Unset(),
  }) => Thread(
    id: id,
    title: title ?? this.title,
    threadGroupId: threadGroupId,
    projectId: projectId,
    devinSessionId: devinSessionId,
    providerId: providerId,
    model: model,
    permissionMode: permissionMode,
    reasoningEffort: reasoningEffort,
    permissions: permissions,
    branch: branch is _Unset ? this.branch : (branch as String?),
    worktreePath: worktreePath is _Unset
        ? this.worktreePath
        : (worktreePath as String?),
    worktreeState: worktreeState is _Unset
        ? this.worktreeState
        : (worktreeState as String),
    worktreeDeletedAt: worktreeDeletedAt is _Unset
        ? this.worktreeDeletedAt
        : (worktreeDeletedAt as String?),
    worktreeCleanupWarning: worktreeCleanupWarning is _Unset
        ? this.worktreeCleanupWarning
        : (worktreeCleanupWarning as String?),
    envMode: envMode ?? this.envMode,
    isolation: isolation ?? this.isolation,
    workspaceState: workspaceState ?? this.workspaceState,
    nodeId: nodeId is _Unset ? this.nodeId : (nodeId as String?),
    pinned: pinned ?? this.pinned,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    linkedMr: linkedMrOrNull is _Unset
        ? (linkedMr ?? this.linkedMr)
        : (linkedMrOrNull as LinkedMergeRequestRef?),
    maxOutputTokens: maxOutputTokens is _Unset
        ? this.maxOutputTokens
        : (maxOutputTokens as int?),
    lastMessageRole: lastMessageRole,
    unread: unread ?? this.unread,
    shareId: shareId is _Unset ? this.shareId : (shareId as String?),
    orchestration: orchestration,
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! Thread) return false;
    return id == other.id &&
        title == other.title &&
        threadGroupId == other.threadGroupId &&
        projectId == other.projectId &&
        devinSessionId == other.devinSessionId &&
        providerId == other.providerId &&
        model == other.model &&
        permissionMode == other.permissionMode &&
        reasoningEffort == other.reasoningEffort &&
        permissions == other.permissions &&
        branch == other.branch &&
        worktreePath == other.worktreePath &&
        worktreeState == other.worktreeState &&
        worktreeDeletedAt == other.worktreeDeletedAt &&
        worktreeCleanupWarning == other.worktreeCleanupWarning &&
        envMode == other.envMode &&
        isolation == other.isolation &&
        workspaceState == other.workspaceState &&
        nodeId == other.nodeId &&
        pinned == other.pinned &&
        createdAt == other.createdAt &&
        updatedAt == other.updatedAt &&
        linkedMr == other.linkedMr &&
        maxOutputTokens == other.maxOutputTokens &&
        lastMessageRole == other.lastMessageRole &&
        unread == other.unread &&
        shareId == other.shareId &&
        orchestration == other.orchestration;
  }

  @override
  int get hashCode => Object.hashAll([
    id,
    title,
    threadGroupId,
    projectId,
    devinSessionId,
    providerId,
    model,
    permissionMode,
    reasoningEffort,
    permissions,
    branch,
    worktreePath,
    worktreeState,
    worktreeDeletedAt,
    worktreeCleanupWarning,
    envMode,
    isolation,
    workspaceState,
    nodeId,
    pinned,
    createdAt,
    updatedAt,
    linkedMr,
    maxOutputTokens,
    lastMessageRole,
    unread,
    shareId,
    orchestration,
  ]);
}

class ThreadWorkspace {
  final String isolation;
  final String workspaceState;
  final bool display;

  const ThreadWorkspace({
    required this.isolation,
    required this.workspaceState,
    required this.display,
  });

  factory ThreadWorkspace.fromJson(Map<String, dynamic> j) => ThreadWorkspace(
    isolation: j['isolation'] as String? ?? 'host',
    workspaceState: j['workspace_state'] as String? ?? 'absent',
    display: j['display'] as bool? ?? false,
  );
}

/// A thread dropped into the composer so its history is sent along as
/// context for the next message.
class ThreadReference {
  final String id;
  final String title;

  const ThreadReference({required this.id, required this.title});

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ThreadReference) return false;
    return id == other.id && title == other.title;
  }

  @override
  int get hashCode => Object.hash(id, title);
}

class ThreadGroup {
  final int id;
  final String name;
  final int position;
  final String createdAt;

  ThreadGroup({
    required this.id,
    required this.name,
    required this.position,
    required this.createdAt,
  });

  factory ThreadGroup.fromJson(Map<String, dynamic> j) => ThreadGroup(
    id: (j['id'] as num).toInt(),
    name: j['name'] as String,
    position: (j['position'] as num).toInt(),
    createdAt: j['created_at'] as String? ?? '',
  );
}

/// A named group of projects shown in the sidebar filter dropdown.
class ProjectGroup {
  final int id;
  final String name;
  final int position;
  final String createdAt;

  ProjectGroup({
    required this.id,
    required this.name,
    required this.position,
    required this.createdAt,
  });

  factory ProjectGroup.fromJson(Map<String, dynamic> j) => ProjectGroup(
    id: (j['id'] as num).toInt(),
    name: j['name'] as String,
    position: (j['position'] as num?)?.toInt() ?? 0,
    createdAt: j['created_at'] as String? ?? '',
  );

  ProjectGroup copyWith({String? name}) => ProjectGroup(
    id: id,
    name: name ?? this.name,
    position: position,
    createdAt: createdAt,
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ProjectGroup) return false;
    return id == other.id &&
        name == other.name &&
        position == other.position &&
        createdAt == other.createdAt;
  }

  @override
  int get hashCode => Object.hash(id, name, position, createdAt);
}

class PlanStep {
  final String step;
  final String status;

  PlanStep({required this.step, this.status = 'pending'});

  factory PlanStep.fromJson(Map<String, dynamic> j) => PlanStep(
    step: j['step'] as String? ?? '',
    status: j['status'] as String? ?? 'pending',
  );

  bool get isPending => status == 'pending';
  bool get isInProgress => status == 'in_progress';
  bool get isCompleted => status == 'completed';

  PlanStep copyWith({String? status}) =>
      PlanStep(step: step, status: status ?? this.status);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! PlanStep) return false;
    return step == other.step && status == other.status;
  }

  @override
  int get hashCode => Object.hash(step, status);
}

class Plan {
  final String? explanation;
  final List<PlanStep> steps;

  Plan({this.explanation, this.steps = const []});

  factory Plan.fromJson(Map<String, dynamic> j) => Plan(
    explanation: j['explanation'] as String?,
    steps: ((j['steps'] as List<dynamic>?) ?? [])
        .map((s) => PlanStep.fromJson(s as Map<String, dynamic>))
        .toList(),
  );

  bool get isEmpty => steps.isEmpty;

  int get progressPercent {
    if (steps.isEmpty) return 0;
    final completed = steps.where((s) => s.isCompleted).length;
    final percent = ((completed / steps.length) * 100).round();
    return percent.clamp(0, 100);
  }

  Plan copyWith({String? explanation, List<PlanStep>? steps}) => Plan(
    explanation: explanation ?? this.explanation,
    steps: steps ?? this.steps,
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! Plan) return false;
    return explanation == other.explanation && listEquals(steps, other.steps);
  }

  @override
  int get hashCode {
    var h = Object.hash(explanation, steps.length);
    for (final s in steps) {
      h = Object.hash(h, s);
    }
    return h;
  }
}

class ThreadDetail {
  final Thread thread;
  List<Message> messages;
  int totalMessages;
  Plan? plan;
  String? beforeCursor;
  bool? hasMore;
  int? turnLimit;
  int? rawCount;

  ThreadDetail({
    required this.thread,
    this.messages = const [],
    this.totalMessages = 0,
    this.plan,
    this.beforeCursor,
    this.hasMore,
    this.turnLimit,
    this.rawCount,
  });

  factory ThreadDetail.fromJson(Map<String, dynamic> j) => ThreadDetail(
    thread: Thread.fromJson(j['thread'] as Map<String, dynamic>),
    messages: ((j['messages'] as List<dynamic>?) ?? [])
        .map((m) => Message.fromJson(m as Map<String, dynamic>))
        .toList(),
    totalMessages:
        (j['total_messages'] as num?)?.toInt() ??
        ((j['messages'] as List<dynamic>?) ?? []).length,
    plan: j['plan'] == null
        ? null
        : Plan.fromJson(j['plan'] as Map<String, dynamic>),
    beforeCursor: j['before_cursor'] as String?,
    hasMore: j['has_more'] as bool?,
    turnLimit: (j['turn_limit'] as num?)?.toInt(),
    rawCount: (j['raw_count'] as num?)?.toInt(),
  );

  ThreadDetail copyWith({
    Thread? thread,
    List<Message>? messages,
    int? totalMessages,
    Plan? plan,
    bool clearPlan = false,
    Object? beforeCursor = _unset,
    Object? hasMore = _unset,
    Object? turnLimit = _unset,
    Object? rawCount = _unset,
  }) => ThreadDetail(
    thread: thread ?? this.thread,
    messages: messages ?? this.messages,
    totalMessages: totalMessages ?? this.totalMessages,
    plan: clearPlan ? null : (plan ?? this.plan),
    beforeCursor: beforeCursor == _unset
        ? this.beforeCursor
        : beforeCursor as String?,
    hasMore: hasMore == _unset ? this.hasMore : hasMore as bool?,
    turnLimit: turnLimit == _unset ? this.turnLimit : turnLimit as int?,
    rawCount: rawCount == _unset ? this.rawCount : rawCount as int?,
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ThreadDetail) return false;
    return thread == other.thread &&
        listEquals(messages, other.messages) &&
        totalMessages == other.totalMessages &&
        plan == other.plan &&
        beforeCursor == other.beforeCursor &&
        hasMore == other.hasMore &&
        turnLimit == other.turnLimit &&
        rawCount == other.rawCount;
  }

  @override
  int get hashCode => Object.hash(
    thread,
    Object.hashAll(messages),
    totalMessages,
    plan,
    beforeCursor,
    hasMore,
    turnLimit,
    rawCount,
  );
}

String _worktreeBasename(String path) {
  if (path.contains('\\')) {
    return p.Context(style: p.Style.windows).basename(path);
  }
  return p.Context(style: p.Style.posix).basename(path);
}

bool _isRootPath(String basename, String path) {
  if (basename.isEmpty) return true;
  if (basename == path) {
    // A path that contains separators but has no trailing filename is a root
    // such as '/' or 'C:\'.
    return path.contains('/') || path.contains('\\');
  }
  return false;
}
