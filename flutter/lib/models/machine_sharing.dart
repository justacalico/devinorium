import '../client/equality.dart';

class MachineSharingStatus {
  final bool enabled;
  final bool running;
  final bool paired;
  final String nodeId;
  final String url;
  final String pairingCode;
  final String fallbackPairingCode;
  final String health;
  final String detail;
  final List<String> events;

  const MachineSharingStatus({
    this.enabled = false,
    this.running = false,
    this.paired = false,
    this.nodeId = '',
    this.url = '',
    this.pairingCode = '',
    this.fallbackPairingCode = '',
    this.health = 'off',
    this.detail = '',
    this.events = const [],
  });

  factory MachineSharingStatus.fromJson(Map<String, dynamic> j) =>
      MachineSharingStatus(
        enabled: j['enabled'] as bool? ?? false,
        running: j['running'] as bool? ?? false,
        paired: j['paired'] as bool? ?? false,
        nodeId: j['node_id'] as String? ?? '',
        url: j['url'] as String? ?? '',
        pairingCode: j['pairing_code'] as String? ?? '',
        fallbackPairingCode: j['fallback_pairing_code'] as String? ?? '',
        health: j['health'] as String? ?? 'off',
        detail: j['detail'] as String? ?? '',
        events: [
          for (final event in j['events'] as List? ?? const []) '$event',
        ],
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MachineSharingStatus &&
          enabled == other.enabled &&
          running == other.running &&
          paired == other.paired &&
          nodeId == other.nodeId &&
          url == other.url &&
          pairingCode == other.pairingCode &&
          fallbackPairingCode == other.fallbackPairingCode &&
          health == other.health &&
          detail == other.detail &&
          listEquals(events, other.events);

  @override
  int get hashCode => Object.hash(
    enabled,
    running,
    paired,
    nodeId,
    url,
    pairingCode,
    fallbackPairingCode,
    health,
    detail,
    Object.hashAll(events),
  );
}

class MachineSharingStartupStatus {
  final bool enabled;
  final bool supported;

  const MachineSharingStartupStatus({
    this.enabled = false,
    this.supported = false,
  });

  factory MachineSharingStartupStatus.fromJson(Map<String, dynamic> j) =>
      MachineSharingStartupStatus(
        enabled: j['enabled'] as bool? ?? false,
        supported: j['supported'] as bool? ?? false,
      );
}
