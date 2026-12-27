class WorktreeCleanupSettings {
  final bool mergeEnabled;
  final int mergeGraceDays;
  final bool idleEnabled;
  final int idleDays;
  final bool diskEnabled;
  final int diskThresholdPercent;
  final int diskTargetPercent;

  const WorktreeCleanupSettings({
    this.mergeEnabled = true,
    this.mergeGraceDays = 1,
    this.idleEnabled = true,
    this.idleDays = 10,
    this.diskEnabled = true,
    this.diskThresholdPercent = 90,
    this.diskTargetPercent = 80,
  });

  factory WorktreeCleanupSettings.fromJson(Map<String, dynamic> j) =>
      WorktreeCleanupSettings(
        mergeEnabled: j['merge_enabled'] as bool? ?? true,
        mergeGraceDays: (j['merge_grace_days'] as num?)?.toInt() ?? 1,
        idleEnabled: j['idle_enabled'] as bool? ?? true,
        idleDays: (j['idle_days'] as num?)?.toInt() ?? 10,
        diskEnabled: j['disk_enabled'] as bool? ?? true,
        diskThresholdPercent:
            (j['disk_threshold_percent'] as num?)?.toInt() ?? 90,
        diskTargetPercent: (j['disk_target_percent'] as num?)?.toInt() ?? 80,
      );

  Map<String, dynamic> toJson() => {
    'merge_enabled': mergeEnabled,
    'merge_grace_days': mergeGraceDays,
    'idle_enabled': idleEnabled,
    'idle_days': idleDays,
    'disk_enabled': diskEnabled,
    'disk_threshold_percent': diskThresholdPercent,
    'disk_target_percent': diskTargetPercent,
  };

  String? validate() {
    if (mergeGraceDays < 0 || mergeGraceDays > 30) {
      return 'merge grace period must be between 0 and 30 days';
    }
    if (idleDays < 1 || idleDays > 365) {
      return 'idle period must be between 1 and 365 days';
    }
    if (diskThresholdPercent < 50 || diskThresholdPercent > 99) {
      return 'disk threshold must be between 50 and 99 percent';
    }
    if (diskTargetPercent < 1 || diskTargetPercent > 99) {
      return 'disk target must be between 1 and 99 percent';
    }
    if (diskTargetPercent >= diskThresholdPercent) {
      return 'disk target must be below the disk threshold';
    }
    return null;
  }

  WorktreeCleanupSettings copyWith({
    bool? mergeEnabled,
    int? mergeGraceDays,
    bool? idleEnabled,
    int? idleDays,
    bool? diskEnabled,
    int? diskThresholdPercent,
    int? diskTargetPercent,
  }) => WorktreeCleanupSettings(
    mergeEnabled: mergeEnabled ?? this.mergeEnabled,
    mergeGraceDays: mergeGraceDays ?? this.mergeGraceDays,
    idleEnabled: idleEnabled ?? this.idleEnabled,
    idleDays: idleDays ?? this.idleDays,
    diskEnabled: diskEnabled ?? this.diskEnabled,
    diskThresholdPercent: diskThresholdPercent ?? this.diskThresholdPercent,
    diskTargetPercent: diskTargetPercent ?? this.diskTargetPercent,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WorktreeCleanupSettings &&
          mergeEnabled == other.mergeEnabled &&
          mergeGraceDays == other.mergeGraceDays &&
          idleEnabled == other.idleEnabled &&
          idleDays == other.idleDays &&
          diskEnabled == other.diskEnabled &&
          diskThresholdPercent == other.diskThresholdPercent &&
          diskTargetPercent == other.diskTargetPercent;

  @override
  int get hashCode => Object.hash(
    mergeEnabled,
    mergeGraceDays,
    idleEnabled,
    idleDays,
    diskEnabled,
    diskThresholdPercent,
    diskTargetPercent,
  );
}
