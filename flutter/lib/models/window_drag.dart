import 'git.dart';
import 'thread.dart';
import 'thread_drag.dart';

const windowDragFileName = 'window_drag.json';

enum WindowDragKind { thread, path, git }

class WindowDragPayload {
  const WindowDragPayload.thread({
    required this.id,
    required this.title,
    required this.source,
  }) : kind = WindowDragKind.thread,
       path = '',
       isDir = false,
       git = null;

  const WindowDragPayload.path({required this.path, required this.isDir})
    : kind = WindowDragKind.path,
      id = '',
      title = '',
      source = ThreadDragSource.sidebar,
      git = null;

  const WindowDragPayload.git(this.git)
    : kind = WindowDragKind.git,
      id = '',
      title = '',
      source = ThreadDragSource.sidebar,
      path = '',
      isDir = false;

  final WindowDragKind kind;
  final String id;
  final String title;
  final ThreadDragSource source;
  final String path;
  final bool isDir;
  final GitReference? git;

  Map<String, dynamic> toJson() {
    switch (kind) {
      case WindowDragKind.thread:
        return {
          'kind': 'thread',
          'id': id,
          'title': title,
          'source': source.name,
        };
      case WindowDragKind.path:
        return {'kind': 'path', 'path': path, 'is_dir': isDir};
      case WindowDragKind.git:
        return {'kind': 'git', 'git': git!.toJson()};
    }
  }

  static WindowDragPayload? decode(Object? raw) {
    if (raw is! Map) return null;
    final kind = raw['kind'];
    if (kind == 'thread') {
      final id = raw['id'];
      if (id is! String || id.isEmpty) return null;
      final title = raw['title'];
      return WindowDragPayload.thread(
        id: id,
        title: title is String ? title : '',
        source: _source(raw['source']),
      );
    }
    if (kind == 'path') {
      final path = raw['path'];
      if (path is! String || path.isEmpty) return null;
      return WindowDragPayload.path(path: path, isDir: raw['is_dir'] == true);
    }
    if (kind == 'git') {
      final git = _git(raw['git']);
      if (git == null) return null;
      return WindowDragPayload.git(git);
    }
    return null;
  }
}

ThreadDragSource _source(Object? name) {
  for (final source in ThreadDragSource.values) {
    if (source.name == name) return source;
  }
  return ThreadDragSource.sidebar;
}

GitReference? _git(Object? raw) {
  if (raw is! Map) return null;
  final kind = raw['kind'];
  final provider = raw['provider'];
  final hostname = raw['hostname'];
  final projectPath = raw['project_path'];
  final iid = raw['iid'];
  final title = raw['title'];
  final webUrl = raw['web_url'];
  if (kind is! String || kind.isEmpty) return null;
  if (provider is! String || hostname is! String || projectPath is! String) {
    return null;
  }
  if (title is! String || webUrl is! String || iid is! num) return null;
  final labels = <String>[];
  final labelsRaw = raw['labels'];
  if (labelsRaw is List) {
    for (final label in labelsRaw) {
      if (label is String) labels.add(label);
    }
  }
  return GitReference(
    kind: kind,
    provider: provider,
    hostname: hostname,
    projectPath: projectPath,
    iid: iid.toInt(),
    title: title,
    webUrl: webUrl,
    state: raw['state'] is String ? raw['state'] as String : '',
    sourceBranch: raw['source_branch'] is String
        ? raw['source_branch'] as String
        : '',
    targetBranch: raw['target_branch'] is String
        ? raw['target_branch'] as String
        : '',
    draft: raw['draft'] == true,
    labels: labels,
  );
}

Thread threadForWindowDrag(WindowDragPayload payload, List<Thread> known) {
  for (final thread in known) {
    if (thread.id == payload.id) return thread;
  }
  return Thread(
    id: payload.id,
    title: payload.title,
    projectId: 0,
    model: '',
    permissionMode: 'normal',
    createdAt: '',
    updatedAt: '',
  );
}

String dragBaseName(String path) {
  final normalized = path.replaceAll('\\', '/');
  final slash = normalized.lastIndexOf('/');
  return slash == -1 ? normalized : normalized.substring(slash + 1);
}

bool namesWindowDragFile(String path) =>
    dragBaseName(path) == windowDragFileName;

WindowDragPayload? payloadForDesktopDrop({
  required List<String> paths,
  String? rawText,
  WindowDragPayload? hovering,
  WindowDragPayload? Function()? readActive,
}) {
  final named =
      paths.any(namesWindowDragFile) ||
      (rawText != null && rawText.contains(windowDragFileName));
  if (!named) return null;
  return readActive?.call() ?? hovering;
}
