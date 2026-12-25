import '../client/equality.dart';

class GitBranch {
  final String name;
  final String refname;
  final bool isCurrent;
  final bool isDefault;
  final bool isRemote;
  final int committerDate;
  final String? symref;
  final int ahead;
  final int behind;

  GitBranch({
    required this.name,
    required this.refname,
    this.isCurrent = false,
    this.isDefault = false,
    this.isRemote = false,
    this.committerDate = 0,
    this.symref,
    this.ahead = 0,
    this.behind = 0,
  });

  factory GitBranch.fromJson(Map<String, dynamic> j) => GitBranch(
    name: j['name'] as String,
    refname: j['refname'] as String,
    isCurrent: j['is_current'] as bool? ?? false,
    isDefault: j['is_default'] as bool? ?? false,
    isRemote: j['is_remote'] as bool? ?? false,
    committerDate: (j['committer_date'] as num?)?.toInt() ?? 0,
    symref: j['symref'] as String?,
    ahead: (j['ahead'] as num?)?.toInt() ?? 0,
    behind: (j['behind'] as num?)?.toInt() ?? 0,
  );
}

class GitRepoInfo {
  final bool isRepo;
  final String branch;
  final String worktreePath;
  final String toplevel;
  final String commonDir;
  final int ahead;
  final int behind;

  GitRepoInfo({
    this.isRepo = false,
    this.branch = '',
    this.worktreePath = '',
    this.toplevel = '',
    this.commonDir = '',
    this.ahead = 0,
    this.behind = 0,
  });

  factory GitRepoInfo.fromJson(Map<String, dynamic> j) => GitRepoInfo(
    isRepo: j['is_repo'] as bool? ?? false,
    branch: j['branch'] as String? ?? '',
    worktreePath: j['worktree_path'] as String? ?? '',
    toplevel: j['toplevel'] as String? ?? '',
    commonDir: j['common_dir'] as String? ?? '',
    ahead: (j['ahead'] as num?)?.toInt() ?? 0,
    behind: (j['behind'] as num?)?.toInt() ?? 0,
  );
}

class GitWorktree {
  final String path;
  final String head;
  final String? branch;
  final bool isMain;

  GitWorktree({
    required this.path,
    required this.head,
    this.branch,
    this.isMain = false,
  });

  factory GitWorktree.fromJson(Map<String, dynamic> j) => GitWorktree(
    path: j['path'] as String,
    head: j['head'] as String,
    branch: j['branch'] as String?,
    isMain: j['is_main'] as bool? ?? false,
  );
}

class GitStatus {
  final int ahead;
  final int behind;
  final int dirtyFiles;
  final int changedFiles;
  final int insertions;
  final int deletions;

  GitStatus({
    this.ahead = 0,
    this.behind = 0,
    this.dirtyFiles = 0,
    this.changedFiles = 0,
    this.insertions = 0,
    this.deletions = 0,
  });

  factory GitStatus.fromJson(Map<String, dynamic> j) => GitStatus(
    ahead: (j['ahead'] as num?)?.toInt() ?? 0,
    behind: (j['behind'] as num?)?.toInt() ?? 0,
    dirtyFiles: (j['dirty_files'] as num?)?.toInt() ?? 0,
    changedFiles: (j['changed_files'] as num?)?.toInt() ?? 0,
    insertions: (j['insertions'] as num?)?.toInt() ?? 0,
    deletions: (j['deletions'] as num?)?.toInt() ?? 0,
  );
}

/// A changed file in the index or the working tree, as reported by
/// `GET /api/projects/:id/git/changes`.
class GitChangeEntry {
  final String path;
  final String status;
  final String? origPath;

  GitChangeEntry({required this.path, required this.status, this.origPath});

  factory GitChangeEntry.fromJson(Map<String, dynamic> j) => GitChangeEntry(
    path: j['path'] as String,
    status: j['status'] as String? ?? 'modified',
    origPath: j['orig_path'] as String?,
  );
}

/// Staged and unstaged changes plus tracking state for a repository.
class GitChanges {
  final String branch;
  final int ahead;
  final int behind;
  final List<GitChangeEntry> staged;
  final List<GitChangeEntry> unstaged;

  GitChanges({
    this.branch = '',
    this.ahead = 0,
    this.behind = 0,
    this.staged = const [],
    this.unstaged = const [],
  });

  bool get isClean => staged.isEmpty && unstaged.isEmpty;

  factory GitChanges.fromJson(Map<String, dynamic> j) => GitChanges(
    branch: j['branch'] as String? ?? '',
    ahead: (j['ahead'] as num?)?.toInt() ?? 0,
    behind: (j['behind'] as num?)?.toInt() ?? 0,
    staged: (j['staged'] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>()
        .map(GitChangeEntry.fromJson)
        .toList(),
    unstaged: (j['unstaged'] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>()
        .map(GitChangeEntry.fromJson)
        .toList(),
  );
}

/// A commit in `GET /api/projects/:id/git/log` output.
class GitCommit {
  final String sha;
  final String subject;
  final String body;
  final String author;
  final String email;
  final int timestamp;
  final String refs;

  GitCommit({
    this.sha = '',
    this.subject = '',
    this.body = '',
    this.author = '',
    this.email = '',
    this.timestamp = 0,
    this.refs = '',
  });

  String get shortSha => sha.length > 7 ? sha.substring(0, 7) : sha;

  factory GitCommit.fromJson(Map<String, dynamic> j) => GitCommit(
    sha: j['sha'] as String? ?? '',
    subject: j['subject'] as String? ?? '',
    body: j['body'] as String? ?? '',
    author: j['author'] as String? ?? '',
    email: j['email'] as String? ?? '',
    timestamp: (j['timestamp'] as num?)?.toInt() ?? 0,
    refs: j['refs'] as String? ?? '',
  );
}

/// One page of `GET /api/projects/:id/git/log` results.
class GitLogPage {
  final List<GitCommit> commits;
  final bool hasMore;

  GitLogPage({this.commits = const [], this.hasMore = false});

  factory GitLogPage.fromJson(Map<String, dynamic> j) => GitLogPage(
    commits: (j['commits'] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>()
        .map(GitCommit.fromJson)
        .toList(),
    hasMore: j['has_more'] as bool? ?? false,
  );
}

/// The result of `POST /api/projects/:id/git/commit`.
class GitCommitResult {
  final String sha;
  final String subject;

  GitCommitResult({required this.sha, required this.subject});

  factory GitCommitResult.fromJson(Map<String, dynamic> j) => GitCommitResult(
    sha: j['sha'] as String? ?? '',
    subject: j['subject'] as String? ?? '',
  );
}

class GitConnection {
  final String id;
  final String name;
  final bool enabled;
  final bool available;
  final bool authed;
  final String? account;
  final String? host;
  final bool comingSoon;

  const GitConnection({
    required this.id,
    required this.name,
    this.enabled = false,
    this.available = false,
    this.authed = false,
    this.account,
    this.host,
    this.comingSoon = false,
  });

  factory GitConnection.fromJson(Map<String, dynamic> j) => GitConnection(
    id: j['id'] as String,
    name: j['name'] as String,
    enabled: (j['enabled'] as bool?) ?? false,
    available: (j['available'] as bool?) ?? false,
    authed: (j['authed'] as bool?) ?? false,
    account: j['account'] as String?,
    host: j['host'] as String?,
    comingSoon: (j['coming_soon'] as bool?) ?? false,
  );
}

/// A merge request reference stored on a thread record.
///
/// Unlike [MergeRequestLink], this does not include live state; it just keeps
/// enough information to resolve the MR/PR in the host UI or to fetch its
/// current summary on demand.
class LinkedMergeRequestRef {
  /// The git host this reference belongs to: `gitlab` or `github`.
  final String provider;
  final String hostname;
  final String projectPath;
  final int iid;
  final String webUrl;

  const LinkedMergeRequestRef({
    this.provider = 'gitlab',
    required this.hostname,
    required this.projectPath,
    required this.iid,
    required this.webUrl,
  });

  factory LinkedMergeRequestRef.fromJson(Map<String, dynamic> j) =>
      LinkedMergeRequestRef(
        provider: j['provider'] as String? ?? 'gitlab',
        hostname: j['hostname'] as String? ?? '',
        projectPath: j['project_path'] as String? ?? '',
        iid: (j['iid'] as num?)?.toInt() ?? 0,
        webUrl: j['web_url'] as String? ?? '',
      );

  /// Parse a GitLab merge request or GitHub pull request URL into a
  /// reference.
  ///
  /// GitLab URLs carry `/-/merge_requests/` on any host so self-managed
  /// instances work. GitHub URLs carry `/pull/` with exactly `owner/repo`
  /// before it; any host is accepted so GitHub Enterprise servers work too —
  /// the backend still verifies the link against the project's remote.
  static LinkedMergeRequestRef? tryParse(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return null;
    }
    final segs = uri.pathSegments;

    // The last `pull` segment wins so an owner or repo literally named
    // `pull` (github.com/pull/pull/pull/5) still resolves correctly.
    final pullIdx = segs.lastIndexOf('pull');
    if (pullIdx == 2 && segs.length > 3) {
      final iid = int.tryParse(segs[3]);
      if (iid != null && iid > 0) {
        final projectPath = segs.take(2).join('/');
        if (!projectPath.contains(':') &&
            !projectPath.contains('..') &&
            !projectPath.contains('//')) {
          return LinkedMergeRequestRef(
            provider: 'github',
            hostname: (uri.host.isEmpty ? 'github.com' : uri.host)
                .toLowerCase(),
            projectPath: projectPath,
            iid: iid,
            webUrl: url,
          );
        }
      }
    }

    final mrIdx = segs.lastIndexOf('merge_requests');
    if (mrIdx < 2 || segs[mrIdx - 1] != '-') return null;
    if (mrIdx + 1 >= segs.length) return null;
    final iid = int.tryParse(segs[mrIdx + 1]);
    if (iid == null || iid <= 0) return null;
    final projectPath = segs.take(mrIdx - 1).join('/');
    if (projectPath.isEmpty ||
        projectPath.contains(':') ||
        projectPath.contains('..') ||
        projectPath.contains('//')) {
      return null;
    }
    return LinkedMergeRequestRef(
      hostname: (uri.host.isEmpty ? 'gitlab.com' : uri.host).toLowerCase(),
      projectPath: projectPath,
      iid: iid,
      webUrl: url,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! LinkedMergeRequestRef) return false;
    return provider == other.provider &&
        hostname == other.hostname &&
        projectPath == other.projectPath &&
        iid == other.iid &&
        webUrl == other.webUrl;
  }

  @override
  int get hashCode => Object.hash(provider, hostname, projectPath, iid, webUrl);
}

/// A lightweight merge request reference linked to a thread's branch.
///
/// This is the summary returned by the backend's
/// `GET /api/projects/:id/git/merge-request` endpoint, used to surface the
/// open MR for a thread's branch without loading the full diff payload.
class MergeRequestLink {
  /// The git host this reference belongs to: `gitlab` or `github`.
  final String provider;
  final int iid;
  final String title;
  final String state;
  final String sourceBranch;
  final String targetBranch;
  final String webUrl;
  final bool draft;

  const MergeRequestLink({
    this.provider = 'gitlab',
    required this.iid,
    required this.title,
    required this.state,
    required this.sourceBranch,
    required this.targetBranch,
    required this.webUrl,
    this.draft = false,
  });

  /// The host-specific reference marker: `!` for GitLab merge requests,
  /// `#` for GitHub pull requests.
  String get refMarker => provider == 'github' ? '#' : '!';

  bool get isOpen => state == 'opened' || state == 'open';

  factory MergeRequestLink.fromJson(Map<String, dynamic> j) {
    final raw = j['iid'];
    final iid = raw is num
        ? raw.toInt()
        : raw is String
        ? int.tryParse(raw) ?? 0
        : 0;
    return MergeRequestLink(
      provider: j['provider'] as String? ?? 'gitlab',
      iid: iid,
      title: j['title'] as String? ?? '',
      state: j['state'] as String? ?? '',
      sourceBranch: j['source_branch'] as String? ?? '',
      targetBranch: j['target_branch'] as String? ?? '',
      webUrl: j['web_url'] as String? ?? '',
      draft: (j['draft'] as bool?) ?? false,
    );
  }

  factory MergeRequestLink.fromRef(LinkedMergeRequestRef ref) =>
      MergeRequestLink(
        provider: ref.provider,
        iid: ref.iid,
        title: '',
        state: '',
        sourceBranch: '',
        targetBranch: '',
        webUrl: ref.webUrl,
        draft: false,
      );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! MergeRequestLink) return false;
    return provider == other.provider &&
        iid == other.iid &&
        title == other.title &&
        state == other.state &&
        sourceBranch == other.sourceBranch &&
        targetBranch == other.targetBranch &&
        webUrl == other.webUrl &&
        draft == other.draft;
  }

  @override
  int get hashCode => Object.hash(
    provider,
    iid,
    title,
    state,
    sourceBranch,
    targetBranch,
    webUrl,
    draft,
  );
}

/// The git host a repository's remote points at, as returned by
/// `GET /api/projects/:id/git/remote`. `provider` is `gitlab` or `github`;
/// the field lets the panel gate host-specific sections and grow later.
class GitRemoteInfo {
  final String provider;
  final String hostname;
  final String projectPath;
  final String webUrl;

  const GitRemoteInfo({
    required this.provider,
    required this.hostname,
    required this.projectPath,
    required this.webUrl,
  });

  factory GitRemoteInfo.fromJson(Map<String, dynamic> j) => GitRemoteInfo(
    provider: j['provider'] as String? ?? '',
    hostname: j['hostname'] as String? ?? '',
    projectPath: j['project_path'] as String? ?? '',
    webUrl: j['web_url'] as String? ?? '',
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! GitRemoteInfo) return false;
    return provider == other.provider &&
        hostname == other.hostname &&
        projectPath == other.projectPath &&
        webUrl == other.webUrl;
  }

  @override
  int get hashCode => Object.hash(provider, hostname, projectPath, webUrl);
}

/// An open issue in the repo's GitLab project, as returned by
/// `GET /api/projects/:id/git/issues`.
class GitIssueSummary {
  final int iid;
  final String title;
  final String state;
  final String webUrl;
  final List<String> labels;

  const GitIssueSummary({
    required this.iid,
    required this.title,
    required this.state,
    required this.webUrl,
    this.labels = const [],
  });

  factory GitIssueSummary.fromJson(Map<String, dynamic> j) {
    final raw = j['iid'];
    final iid = raw is num
        ? raw.toInt()
        : raw is String
        ? int.tryParse(raw) ?? 0
        : 0;
    return GitIssueSummary(
      iid: iid,
      title: j['title'] as String? ?? '',
      state: j['state'] as String? ?? '',
      webUrl: j['web_url'] as String? ?? '',
      labels: (j['labels'] as List<dynamic>? ?? [])
          .whereType<String>()
          .toList(),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! GitIssueSummary) return false;
    return iid == other.iid &&
        title == other.title &&
        state == other.state &&
        webUrl == other.webUrl &&
        listEquals(labels, other.labels);
  }

  @override
  int get hashCode =>
      Object.hash(iid, title, state, webUrl, Object.hashAll(labels));
}

class GitReference {
  final String kind;
  final String provider;
  final String hostname;
  final String projectPath;
  final int iid;
  final String title;
  final String webUrl;
  final String state;
  final String sourceBranch;
  final String targetBranch;
  final bool draft;
  final List<String> labels;

  const GitReference({
    required this.kind,
    required this.provider,
    required this.hostname,
    required this.projectPath,
    required this.iid,
    required this.title,
    required this.webUrl,
    this.state = '',
    this.sourceBranch = '',
    this.targetBranch = '',
    this.draft = false,
    this.labels = const [],
  });

  factory GitReference.fromMergeRequest(
    MergeRequestLink mr,
    GitRemoteInfo remote,
  ) => GitReference(
    kind: 'merge_request',
    provider: remote.provider,
    hostname: remote.hostname,
    projectPath: remote.projectPath,
    iid: mr.iid,
    title: mr.title,
    webUrl: mr.webUrl,
    state: mr.state,
    sourceBranch: mr.sourceBranch,
    targetBranch: mr.targetBranch,
    draft: mr.draft,
  );

  factory GitReference.fromIssue(GitIssueSummary issue, GitRemoteInfo remote) =>
      GitReference(
        kind: 'issue',
        provider: remote.provider,
        hostname: remote.hostname,
        projectPath: remote.projectPath,
        iid: issue.iid,
        title: issue.title,
        webUrl: issue.webUrl,
        state: issue.state,
        labels: issue.labels,
      );

  String get marker =>
      kind == 'merge_request' && provider == 'gitlab' ? '!' : '#';

  String get displayLabel => '$marker$iid $title';

  String get key => '$provider/$hostname/$projectPath/$kind/$iid'.toLowerCase();

  Map<String, dynamic> toJson() => {
    'kind': kind,
    'provider': provider,
    'hostname': hostname,
    'project_path': projectPath,
    'iid': iid,
    'title': title,
    'web_url': webUrl,
    'state': state,
    'source_branch': sourceBranch,
    'target_branch': targetBranch,
    'draft': draft,
    'labels': labels,
  };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! GitReference) return false;
    return kind == other.kind &&
        provider == other.provider &&
        hostname == other.hostname &&
        projectPath == other.projectPath &&
        iid == other.iid &&
        title == other.title &&
        webUrl == other.webUrl &&
        state == other.state &&
        sourceBranch == other.sourceBranch &&
        targetBranch == other.targetBranch &&
        draft == other.draft &&
        listEquals(labels, other.labels);
  }

  @override
  int get hashCode => Object.hash(
    kind,
    provider,
    hostname,
    projectPath,
    iid,
    title,
    webUrl,
    state,
    sourceBranch,
    targetBranch,
    draft,
    Object.hashAll(labels),
  );
}
