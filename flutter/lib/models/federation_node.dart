/// A satellite machine paired with this server (the hub).
///
/// Projects bound to a node run their agent sessions, files, git, and
/// terminals on that machine; the hub routes those calls with the
/// credential issued at pairing.
class FederationNode {
  final String id;
  final String name;
  final String baseUrl;
  final String version;
  final bool online;
  final bool compatible;
  final String lastSeenAt;

  FederationNode({
    required this.id,
    required this.name,
    this.baseUrl = '',
    this.version = '',
    this.online = false,
    this.compatible = true,
    this.lastSeenAt = '',
  });

  factory FederationNode.fromJson(Map<String, dynamic> j) => FederationNode(
    id: j['id'] as String? ?? '',
    name: j['name'] as String? ?? '',
    baseUrl: j['base_url'] as String? ?? '',
    version: j['version'] as String? ?? '',
    online: j['online'] as bool? ?? false,
    compatible: j['compatible'] as bool? ?? true,
    lastSeenAt: j['last_seen_at'] as String? ?? '',
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is FederationNode &&
          id == other.id &&
          name == other.name &&
          baseUrl == other.baseUrl &&
          version == other.version &&
          online == other.online &&
          compatible == other.compatible &&
          lastSeenAt == other.lastSeenAt);

  @override
  int get hashCode =>
      Object.hash(id, name, baseUrl, version, online, compatible, lastSeenAt);
}

/// Response of `GET /api/federation/nodes`: the hub itself plus the
/// satellites currently registered with it.
class FederationNodesResponse {
  final String selfName;
  final String selfVersion;
  final List<FederationNode> nodes;

  FederationNodesResponse({
    this.selfName = '',
    this.selfVersion = '',
    this.nodes = const [],
  });

  factory FederationNodesResponse.fromJson(Map<String, dynamic> j) {
    final self = j['self'];
    return FederationNodesResponse(
      selfName: self is Map<String, dynamic>
          ? (self['name'] as String? ?? '')
          : '',
      selfVersion: self is Map<String, dynamic>
          ? (self['version'] as String? ?? '')
          : '',
      nodes: [
        for (final n in j['nodes'] as List? ?? const [])
          FederationNode.fromJson(n as Map<String, dynamic>),
      ],
    );
  }
}

/// A machine found by the hub's active LAN scan. Discovery only exposes
/// pairing-neutral identity and connection hints; no credentials cross it.
class DiscoveredMachine {
  final String nodeId;
  final String name;
  final String version;
  final String url;
  final bool paired;

  DiscoveredMachine({
    required this.nodeId,
    required this.name,
    required this.version,
    required this.url,
    this.paired = false,
  });

  factory DiscoveredMachine.fromJson(Map<String, dynamic> j) =>
      DiscoveredMachine(
        nodeId: j['node_id'] as String? ?? '',
        name: j['name'] as String? ?? '',
        version: j['version'] as String? ?? '',
        url: j['url'] as String? ?? '',
        paired: j['paired'] as bool? ?? false,
      );
}
