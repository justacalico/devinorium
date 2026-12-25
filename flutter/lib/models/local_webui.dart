class LocalWebuiStatus {
  final bool enabled;
  final bool running;
  final int port;
  final bool passwordSet;
  final bool totpEnabled;

  const LocalWebuiStatus({
    required this.enabled,
    required this.running,
    required this.port,
    required this.passwordSet,
    required this.totpEnabled,
  });

  factory LocalWebuiStatus.fromJson(Map<String, dynamic> json) {
    return LocalWebuiStatus(
      enabled: json['enabled'] as bool? ?? false,
      running: json['running'] as bool? ?? false,
      port: (json['port'] as num?)?.toInt() ?? 7879,
      passwordSet: json['password_set'] as bool? ?? false,
      totpEnabled: json['totp_enabled'] as bool? ?? false,
    );
  }
}
