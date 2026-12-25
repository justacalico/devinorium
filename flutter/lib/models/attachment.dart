import 'dart:typed_data';

/// Whether [mime] names an image `Image.memory` can decode inline. Kept to a
/// whitelist: `image/*` also covers svg, heic, avif and friends that the
/// codec cannot rasterize.
bool isImageMime(String mime) => const {
  'image/png',
  'image/x-png',
  'image/apng',
  'image/jpeg',
  'image/jpg',
  'image/pjpeg',
  'image/gif',
  'image/webp',
  'image/bmp',
  'image/x-ms-bmp',
}.contains(mime.split(';').first.trim().toLowerCase());

class Attachment {
  final String filename;
  final int size;
  final String mime;

  /// Position in the message's uploaded-file list, used to fetch the stored
  /// blob from the backend. Null for path/thread refs and for attachments
  /// persisted before blobs existed.
  final int? index;

  /// Bytes held in memory for optimistic (not yet acknowledged) messages.
  /// Not parsed from JSON; excluded from equality because it is transport
  /// data, not identity.
  final Uint8List? bytes;

  /// True when this entry is a reference to a path on the backend machine
  /// (dragged in from the files panel) rather than an uploaded file.
  final bool isPathRef;

  /// True when this entry references another thread (dragged in from the
  /// sidebar) whose history was sent as context.
  final bool isThreadRef;

  /// True when this entry references a machine the run may remote-control
  /// (picked in the composer with `@`).
  final bool isMachineRef;

  final bool isGitRef;

  /// For path refs: whether the referenced path is a directory.
  final bool isDir;

  /// For machine refs: the machine's scope (`vnc` or `ssh`), empty for
  /// anything else.
  final String machineKind;

  final String gitRefKind;
  final String gitRefProvider;
  final int gitRefIid;
  final String gitRefUrl;

  Attachment({
    required this.filename,
    required this.size,
    this.mime = '',
    this.index,
    this.bytes,
    this.isPathRef = false,
    this.isThreadRef = false,
    this.isMachineRef = false,
    this.isGitRef = false,
    this.isDir = false,
    this.machineKind = '',
    this.gitRefKind = '',
    this.gitRefProvider = '',
    this.gitRefIid = 0,
    this.gitRefUrl = '',
  });

  bool get isImage => isImageMime(mime);

  Attachment withBytes(Uint8List data) => Attachment(
    filename: filename,
    size: size,
    mime: mime,
    index: index,
    bytes: data,
    isPathRef: isPathRef,
    isThreadRef: isThreadRef,
    isMachineRef: isMachineRef,
    isGitRef: isGitRef,
    isDir: isDir,
    machineKind: machineKind,
    gitRefKind: gitRefKind,
    gitRefProvider: gitRefProvider,
    gitRefIid: gitRefIid,
    gitRefUrl: gitRefUrl,
  );

  factory Attachment.fromJson(Map<String, dynamic> j) => Attachment(
    filename: j['filename'] as String,
    size: (j['size'] as num).toInt(),
    mime: j['mime'] as String? ?? '',
    index: (j['index'] as num?)?.toInt(),
    isPathRef: j['kind'] == 'path',
    isThreadRef: j['kind'] == 'thread',
    isMachineRef: j['kind'] == 'machine',
    isGitRef: j['kind'] == 'git',
    isDir: j['is_dir'] as bool? ?? false,
    machineKind: j['kind'] == 'machine'
        ? j['machine_kind'] as String? ?? ''
        : '',
    gitRefKind: j['kind'] == 'git' ? j['git_kind'] as String? ?? '' : '',
    gitRefProvider: j['kind'] == 'git' ? j['provider'] as String? ?? '' : '',
    gitRefIid: j['kind'] == 'git' ? (j['iid'] as num?)?.toInt() ?? 0 : 0,
    gitRefUrl: j['kind'] == 'git' ? j['web_url'] as String? ?? '' : '',
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! Attachment) return false;
    return filename == other.filename &&
        size == other.size &&
        mime == other.mime &&
        index == other.index &&
        isPathRef == other.isPathRef &&
        isThreadRef == other.isThreadRef &&
        isMachineRef == other.isMachineRef &&
        isGitRef == other.isGitRef &&
        isDir == other.isDir &&
        machineKind == other.machineKind &&
        gitRefKind == other.gitRefKind &&
        gitRefProvider == other.gitRefProvider &&
        gitRefIid == other.gitRefIid &&
        gitRefUrl == other.gitRefUrl;
  }

  @override
  int get hashCode => Object.hash(
    filename,
    size,
    mime,
    index,
    isPathRef,
    isThreadRef,
    isMachineRef,
    isGitRef,
    isDir,
    machineKind,
    gitRefKind,
    gitRefProvider,
    gitRefIid,
    gitRefUrl,
  );
}
