//! Shared helpers for hub/satellite federation.
//!
//! A hub pairs with satellites (see [`crate::api::federation`]) and calls
//! their `/api/node/*` surface through [`crate::node_client`]; a satellite
//! is a stateless runner serving that surface (see [`crate::satellite`]).

use std::net::{Ipv4Addr, SocketAddrV4};
use std::time::Duration;

/// A node counts as online while its last successful probe is this fresh.
/// The hub probes lazily when the node list is read, so this only needs to
/// cover the window between list calls.
pub const ONLINE_WINDOW: Duration = Duration::from_secs(30);

/// Header set by a hub on node calls naming the hub user who made the
/// call, so satellite logs can attribute actions. Only meaningful from a
/// trusted hub; the node API never trusts it for authorization.
pub const PROXY_USER_HEADER: &str = "x-devinorium-proxy-user";

/// Normalize and validate a node base URL: it must be a plain http(s)
/// origin with no userinfo, path, query, or fragment, since API paths are
/// appended verbatim. Plaintext http is only accepted for loopback and
/// private-network hosts: a remote http node would expose the node token
/// and all proxied traffic to on-path observers. LAN addresses are the
/// point of the feature, so private ranges stay reachable.
pub fn clean_node_base_url(raw: &str) -> Option<String> {
    let url = raw.trim().trim_end_matches('/');
    if url.len() > 512 {
        return None;
    }
    let parsed = reqwest::Url::parse(url).ok()?;
    let ok_scheme = match parsed.scheme() {
        "https" => true,
        "http" => plaintext_node_host(parsed.host_str()),
        _ => false,
    };
    let bare = parsed.path() == "/" || parsed.path().is_empty();
    if !ok_scheme
        || parsed.host_str().is_none()
        || !bare
        || parsed.query().is_some()
        || parsed.fragment().is_some()
        || !parsed.username().is_empty()
        || parsed.password().is_some()
    {
        return None;
    }
    Some(url.to_string())
}

/// Hosts where plaintext http traffic stays on the local machine or LAN.
fn plaintext_node_host(host: Option<&str>) -> bool {
    let Some(host) = host.map(|h| h.trim_end_matches('.')) else {
        return false;
    };
    let host = host
        .strip_prefix('[')
        .and_then(|h| h.strip_suffix(']'))
        .unwrap_or(host);
    if let Ok(ip) = host.parse::<std::net::IpAddr>() {
        return match ip {
            std::net::IpAddr::V4(ip) => {
                ip.is_loopback()
                    || ip.is_private()
                    || ip.is_link_local()
                    // 100.64/10: CGNAT, which is also the Tailscale range.
                    || (ip.octets()[0] == 100 && ip.octets()[1] & 0xC0 == 0x40)
            }
            std::net::IpAddr::V6(ip) => {
                ip.is_loopback()
                    || ip.is_unique_local()
                    || ip.is_unicast_link_local()
                    || ip
                        .to_ipv4_mapped()
                        .is_some_and(|v4| plaintext_node_host(Some(&v4.to_string())))
            }
        };
    }
    // Anything left with a colon is a v6 literal in some bracketing; IP
    // rules above already decided those.
    !host.contains(':')
        && (host == "localhost"
            || host.ends_with(".localhost")
            || host.ends_with(".local")
            || host.ends_with(".internal")
            || host.ends_with(".lan")
            || host.ends_with(".home.arpa")
            // Tailnet names resolve to 100.64/10, which is WireGuard
            // transport, not plaintext internet.
            || host.ends_with(".ts.net")
            // Single-label names only resolve through local search domains.
            || !host.contains('.'))
}

/// One verified machine answer to an active LAN discovery probe.
#[derive(Debug, Clone)]
pub struct DiscoveredNode {
    pub node_id: String,
    pub name: String,
    pub version: String,
    pub port: u16,
    pub identity_key: String,
    pub address: std::net::IpAddr,
    pub base_url: String,
}

fn discovery_answer(
    answer: crate::node::DiscoveryResponse,
    nonce: &str,
    address: std::net::IpAddr,
) -> Option<DiscoveredNode> {
    if answer.protocol != crate::node::DISCOVERY_PROTOCOL || !answer.satellite {
        return None;
    }
    if answer.node_id.is_empty()
        || answer.node_id.len() > 128
        || answer.name.len() > 128
        || answer.port == 0
    {
        return None;
    }
    let message = crate::node::discovery_signature_message(nonce, &answer.node_id, answer.port);
    if !crate::node::verify_identity_signature(&answer.identity_key, &message, &answer.signature) {
        return None;
    }
    let host = match address {
        std::net::IpAddr::V4(ip) => ip.to_string(),
        std::net::IpAddr::V6(ip) => format!("[{ip}]"),
    };
    let base_url = clean_node_base_url(&format!("http://{host}:{}", answer.port))?;
    Some(DiscoveredNode {
        node_id: answer.node_id,
        name: answer.name,
        version: answer.version,
        port: answer.port,
        identity_key: answer.identity_key,
        address,
        base_url,
    })
}

/// Choose the discovery answer that may replace a paired machine's address.
/// The node id and identity key must both match, and a same-address answer
/// is not a readdressing event.
pub fn readdress_answer<'a>(
    node_id: &str,
    identity_key: &str,
    base_url: &str,
    answers: &'a [DiscoveredNode],
) -> Option<&'a DiscoveredNode> {
    if identity_key.is_empty() {
        return None;
    }
    answers
        .iter()
        .find(|n| n.node_id == node_id && n.identity_key == identity_key && n.base_url != base_url)
}

/// Probe the LAN for satellites. This uses a small signed UDP exchange
/// rather than mDNS so it works in the same binary on every desktop and
/// server platform without a system service. Invalid signatures and
/// non-satellite answers are ignored.
pub async fn discover_nodes(timeout: Duration) -> Vec<DiscoveredNode> {
    use tokio::net::UdpSocket;

    let Ok(socket) = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0)).await else {
        return Vec::new();
    };
    if socket.set_broadcast(true).is_err() {
        return Vec::new();
    }
    let nonce = uuid::Uuid::new_v4().simple().to_string();
    let probe = crate::node::DiscoveryProbe {
        protocol: crate::node::DISCOVERY_PROTOCOL.to_string(),
        nonce: nonce.clone(),
    };
    let Ok(probe_bytes) = serde_json::to_vec(&probe) else {
        return Vec::new();
    };
    let mut sent = false;
    for target in [
        SocketAddrV4::new(Ipv4Addr::BROADCAST, crate::node::DISCOVERY_PORT),
        SocketAddrV4::new(Ipv4Addr::LOCALHOST, crate::node::DISCOVERY_PORT),
    ] {
        sent |= socket.send_to(&probe_bytes, target).await.is_ok();
    }
    if !sent {
        return Vec::new();
    }

    let mut out: Vec<DiscoveredNode> = Vec::new();
    let mut buf = vec![0u8; 4096];
    let deadline = std::time::Instant::now() + timeout;
    loop {
        let now = std::time::Instant::now();
        if now >= deadline {
            break;
        }
        let wait = deadline.saturating_duration_since(now);
        let received = match tokio::time::timeout(wait, socket.recv_from(&mut buf)).await {
            Ok(Ok(v)) => v,
            _ => break,
        };
        let (len, peer) = received;
        let Ok(answer) = serde_json::from_slice::<crate::node::DiscoveryResponse>(&buf[..len])
        else {
            continue;
        };
        if out.iter().any(|n| n.node_id == answer.node_id) {
            continue;
        }
        if let Some(node) = discovery_answer(answer, &nonce, peer.ip()) {
            out.push(node);
        }
    }
    out
}

/// Scan for machines on the LAN. Kept as one call site so a cache or
/// background listener can replace the active probe without changing the API.
pub async fn discovered_nodes_or_scan() -> Vec<DiscoveredNode> {
    discover_nodes(Duration::from_millis(900)).await
}

/// Build the HTTP client used for node calls. There is deliberately no
/// overall timeout: run streams proxied through the hub stay open
/// indefinitely. The connect timeout is enough to fail dead nodes quickly.
pub fn http_client() -> reqwest::Client {
    reqwest::Client::builder()
        .connect_timeout(Duration::from_secs(10))
        .redirect(reqwest::redirect::Policy::none())
        .build()
        .expect("federation http client")
}

/// Bounded client for regular node calls (files, git, clone, terminal):
/// generous enough for a slow clone or worktree create, but a wedged node
/// cannot hold a hub request handler open forever.
pub fn bounded_http_client() -> reqwest::Client {
    reqwest::Client::builder()
        .connect_timeout(Duration::from_secs(10))
        .timeout(Duration::from_secs(600))
        .redirect(reqwest::redirect::Policy::none())
        .build()
        .expect("federation bounded http client")
}

/// Short-timeout client for node probes and lightweight calls where a dead
/// node must not stall a request: 3s connect, 15s total.
pub fn short_http_client() -> reqwest::Client {
    reqwest::Client::builder()
        .connect_timeout(Duration::from_secs(3))
        .timeout(Duration::from_secs(15))
        .redirect(reqwest::redirect::Policy::none())
        .build()
        .expect("federation short http client")
}

#[cfg(test)]
mod tests {
    use super::{clean_node_base_url, discovery_answer};

    #[test]
    fn discovery_answer_requires_a_valid_identity_signature() {
        let nonce = "nonce";
        let (private, public) = crate::node::generate_identity_keypair().unwrap();
        let signature = crate::node::sign_identity_message(
            &private,
            &crate::node::discovery_signature_message(nonce, "node-1", 7878),
        )
        .unwrap();
        let answer = crate::node::DiscoveryResponse {
            protocol: crate::node::DISCOVERY_PROTOCOL.into(),
            satellite: true,
            node_id: "node-1".into(),
            name: "workstation".into(),
            version: "1.0.0".into(),
            port: 7878,
            identity_key: public,
            signature,
        };
        let peer = std::net::IpAddr::V4(std::net::Ipv4Addr::new(192, 168, 1, 20));
        let node = discovery_answer(answer.clone(), nonce, peer).unwrap();
        assert_eq!(node.base_url, "http://192.168.1.20:7878");
        assert!(discovery_answer(answer.clone(), "other-nonce", peer).is_none());
        let mut tampered = answer.clone();
        tampered.port = 7879;
        assert!(discovery_answer(tampered, nonce, peer).is_none());
        let mut tampered = answer;
        tampered.node_id = "node-2".into();
        assert!(discovery_answer(tampered, nonce, peer).is_none());
    }

    #[test]
    fn readdress_answer_requires_matching_identity_and_a_new_address() {
        let answer = super::DiscoveredNode {
            node_id: "node-1".into(),
            name: "workstation".into(),
            version: "1.0.0".into(),
            port: 7878,
            identity_key: "identity".into(),
            address: std::net::IpAddr::V4(std::net::Ipv4Addr::new(192, 168, 1, 20)),
            base_url: "http://192.168.1.20:7878".into(),
        };
        let answers = [answer];
        assert!(super::readdress_answer(
            "node-1",
            "identity",
            "http://192.168.1.10:7878",
            &answers,
        )
        .is_some());
        assert!(super::readdress_answer(
            "node-1",
            "other-identity",
            "http://192.168.1.10:7878",
            &answers,
        )
        .is_none());
        assert!(super::readdress_answer(
            "node-1",
            "identity",
            "http://192.168.1.20:7878",
            &answers,
        )
        .is_none());
        assert!(
            super::readdress_answer("node-1", "", "http://192.168.1.10:7878", &answers,).is_none()
        );
    }

    #[test]
    fn clean_node_base_url_accepts_plain_origins() {
        assert_eq!(
            clean_node_base_url("http://192.168.1.10:7878").as_deref(),
            Some("http://192.168.1.10:7878")
        );
        assert_eq!(
            clean_node_base_url("https://node.example.com/").as_deref(),
            Some("https://node.example.com")
        );
        assert!(clean_node_base_url(" http://host:1 ").is_some());
        for ok in [
            "http://satellite.local:7878",
            "http://nas.lan",
            "http://box.internal:7878",
            "http://gw.home.arpa",
            "http://100.64.1.2:7878",
            "http://node.tailnet.ts.net",
            "http://dev.localhost:7878",
            "http://localhost.:7878",
            "http://[::ffff:192.168.1.1]:7878",
        ] {
            assert!(clean_node_base_url(ok).is_some(), "{ok}");
        }
    }

    #[test]
    fn clean_node_base_url_rejects_remote_plaintext() {
        // Node tokens and all proxied traffic ride this connection, so
        // cleartext is only acceptable where it cannot leave the LAN.
        for bad in [
            "http://node.example.com",
            "http://203.0.113.9:7878",
            "http://8.8.8.8",
            "http://[2606:4700:4700::1111]",
        ] {
            assert_eq!(clean_node_base_url(bad), None, "{bad}");
        }
        assert_eq!(
            clean_node_base_url("https://node.example.com").as_deref(),
            Some("https://node.example.com")
        );
    }

    #[test]
    fn clean_node_base_url_rejects_non_origin_urls() {
        for bad in [
            "ftp://host",
            "http://",
            "not-a-url",
            "http://host/path",
            "http://host/?q=1",
            "http://host/#frag",
            "http://user@host",
            "http://user:pass@host",
        ] {
            assert_eq!(clean_node_base_url(bad), None, "{bad}");
        }
    }
}
