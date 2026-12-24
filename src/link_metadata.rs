use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr};
use std::time::Duration;

use futures::StreamExt;
use once_cell::sync::Lazy;
use regex::Regex;
use serde::Serialize;

const MAX_URL_CHARS: usize = 2048;
const MAX_HTML_BYTES: usize = 256 * 1024;
const MAX_REDIRECTS: usize = 4;
const FETCH_TIMEOUT: Duration = Duration::from_secs(6);

static TITLE_RE: Lazy<Regex> =
    Lazy::new(|| Regex::new(r"(?is)<title(?:\s[^>]*)?>(.*?)</title\s*>").expect("title regex"));

#[derive(Debug, Clone, Serialize)]
pub struct LinkMetadata {
    pub title: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MetadataError {
    InvalidUrl,
    FetchFailed,
}

pub async fn fetch_metadata(raw_url: &str) -> Result<LinkMetadata, MetadataError> {
    let mut url = validate_url(raw_url)?;
    for _ in 0..=MAX_REDIRECTS {
        let addrs = public_addrs(&url).await?;
        let client = pinned_client(&url, &addrs).map_err(|_| MetadataError::FetchFailed)?;
        let response = client
            .get(url.clone())
            .header(reqwest::header::ACCEPT, "text/html,application/xhtml+xml")
            .send()
            .await
            .map_err(|_| MetadataError::FetchFailed)?;
        if response.status().is_redirection() {
            let Some(location) = response
                .headers()
                .get(reqwest::header::LOCATION)
                .and_then(|v| v.to_str().ok())
            else {
                return Err(MetadataError::FetchFailed);
            };
            let next = url.join(location).map_err(|_| MetadataError::FetchFailed)?;
            url = validate_url(next.as_str())?;
            continue;
        }
        if !response.status().is_success() {
            return Err(MetadataError::FetchFailed);
        }
        if let Some(content_type) = response
            .headers()
            .get(reqwest::header::CONTENT_TYPE)
            .and_then(|v| v.to_str().ok())
        {
            let mime = content_type
                .split(';')
                .next()
                .unwrap_or("")
                .trim()
                .to_ascii_lowercase();
            if !mime.is_empty() && mime != "text/html" && mime != "application/xhtml+xml" {
                return Ok(LinkMetadata { title: None });
            }
        }
        let html = read_html_prefix(response).await?;
        return Ok(LinkMetadata {
            title: extract_title(&html),
        });
    }
    Err(MetadataError::FetchFailed)
}

fn validate_url(raw: &str) -> Result<reqwest::Url, MetadataError> {
    if raw.is_empty() || raw.len() > MAX_URL_CHARS || raw.chars().any(char::is_control) {
        return Err(MetadataError::InvalidUrl);
    }
    let url = reqwest::Url::parse(raw).map_err(|_| MetadataError::InvalidUrl)?;
    if url.scheme() != "http" && url.scheme() != "https" {
        return Err(MetadataError::InvalidUrl);
    }
    if !url.username().is_empty() || url.password().is_some() {
        return Err(MetadataError::InvalidUrl);
    }
    let host = url.host_str().ok_or(MetadataError::InvalidUrl)?;
    if host.is_empty() || suspicious_hostname(host) {
        return Err(MetadataError::InvalidUrl);
    }
    if let Ok(ip) = host.parse::<IpAddr>() {
        if !is_public_ip(&ip) {
            return Err(MetadataError::InvalidUrl);
        }
    }
    if url.port_or_known_default().is_none() {
        return Err(MetadataError::InvalidUrl);
    }
    Ok(url)
}

fn suspicious_hostname(host: &str) -> bool {
    let normalized = host
        .trim_start_matches('[')
        .trim_end_matches(']')
        .trim_end_matches('.')
        .to_ascii_lowercase();
    if normalized.is_empty()
        || normalized == "localhost"
        || normalized.ends_with(".localhost")
        || normalized.ends_with(".local")
        || normalized.ends_with(".internal")
        || normalized.ends_with(".intranet")
        || normalized.ends_with(".corp")
        || normalized.ends_with(".lan")
        || normalized.ends_with(".private")
        || normalized.ends_with(".test")
        || normalized.ends_with(".invalid")
        || normalized.ends_with(".onion")
        || normalized == "home.arpa"
        || normalized.ends_with(".home.arpa")
    {
        return true;
    }
    normalized.parse::<IpAddr>().is_err() && !normalized.contains('.') && !normalized.contains(':')
}

fn is_public_ipv4(ip: &Ipv4Addr) -> bool {
    let o = ip.octets();
    if ip.is_private()
        || ip.is_loopback()
        || ip.is_link_local()
        || ip.is_multicast()
        || ip.is_broadcast()
        || ip.is_unspecified()
        || ip.is_documentation()
    {
        return false;
    }
    !(o[0] == 0
        || (o[0] == 100 && (64..=127).contains(&o[1]))
        || (o[0] == 192 && o[1] == 0 && o[2] == 0)
        || (o[0] == 192 && o[1] == 0 && o[2] == 2)
        || (o[0] == 192 && o[1] == 88 && o[2] == 99)
        || (o[0] == 198 && (18..=19).contains(&o[1]))
        || o[0] >= 224)
}

fn ipv4_mapped(ip: &Ipv6Addr) -> Option<Ipv4Addr> {
    let s = ip.segments();
    if s[..5] == [0, 0, 0, 0, 0] && s[5] == 0xffff {
        Some(Ipv4Addr::new(
            (s[6] >> 8) as u8,
            (s[6] & 0xff) as u8,
            (s[7] >> 8) as u8,
            (s[7] & 0xff) as u8,
        ))
    } else {
        None
    }
}

fn is_public_ipv6(ip: &Ipv6Addr) -> bool {
    if let Some(v4) = ipv4_mapped(ip) {
        return is_public_ipv4(&v4);
    }
    if ip.is_loopback() || ip.is_unspecified() || ip.is_multicast() {
        return false;
    }
    let s = ip.segments();
    if (s[0] & 0xfe00) == 0xfc00 || (s[0] & 0xffc0) == 0xfe80 {
        return false;
    }
    if (s[0] & 0xe000) != 0x2000 {
        return false;
    }
    if s[0] == 0x2001 && s[1] == 0x0db8 {
        return false;
    }
    if s[0] == 0x2002 {
        return false;
    }
    true
}

fn is_public_ip(ip: &IpAddr) -> bool {
    match ip {
        IpAddr::V4(v4) => is_public_ipv4(v4),
        IpAddr::V6(v6) => is_public_ipv6(v6),
    }
}

async fn public_addrs(url: &reqwest::Url) -> Result<Vec<SocketAddr>, MetadataError> {
    let host = url.host_str().ok_or(MetadataError::InvalidUrl)?;
    let port = url
        .port_or_known_default()
        .ok_or(MetadataError::InvalidUrl)?;
    let addrs = if let Ok(ip) = host.parse::<IpAddr>() {
        vec![SocketAddr::new(ip, port)]
    } else {
        tokio::net::lookup_host((host, port))
            .await
            .map_err(|_| MetadataError::FetchFailed)?
            .collect()
    };
    let public: Vec<SocketAddr> = addrs
        .into_iter()
        .filter(|addr| is_public_ip(&addr.ip()))
        .collect();
    if public.is_empty() {
        return Err(MetadataError::InvalidUrl);
    }
    Ok(public)
}

fn pinned_client(
    url: &reqwest::Url,
    addrs: &[SocketAddr],
) -> Result<reqwest::Client, reqwest::Error> {
    let builder = reqwest::Client::builder()
        .redirect(reqwest::redirect::Policy::none())
        .connect_timeout(Duration::from_secs(3))
        .timeout(FETCH_TIMEOUT)
        .user_agent(concat!("Devinorium/", env!("CARGO_PKG_VERSION")));
    let host = url.host_str().unwrap_or_default();
    let builder = if host.parse::<IpAddr>().is_ok() {
        builder
    } else {
        builder.resolve_to_addrs(host, addrs)
    };
    builder.build()
}

async fn read_html_prefix(response: reqwest::Response) -> Result<String, MetadataError> {
    let mut bytes = Vec::new();
    let mut stream = response.bytes_stream();
    while let Some(chunk) = stream.next().await {
        let chunk = chunk.map_err(|_| MetadataError::FetchFailed)?;
        bytes.extend_from_slice(&chunk);
        if bytes.len() >= MAX_HTML_BYTES {
            bytes.truncate(MAX_HTML_BYTES);
            break;
        }
        if chunk
            .windows(8)
            .any(|w| w.eq_ignore_ascii_case(b"</title>"))
        {
            break;
        }
    }
    Ok(String::from_utf8_lossy(&bytes).into_owned())
}

fn extract_title(html: &str) -> Option<String> {
    let raw = TITLE_RE.captures(html)?.get(1)?.as_str();
    let decoded = decode_entities(raw);
    let normalized = decoded.split_whitespace().collect::<Vec<_>>().join(" ");
    if normalized.is_empty() {
        return None;
    }
    let mut chars = normalized.chars();
    let mut title: String = chars.by_ref().take(160).collect();
    if chars.next().is_some() {
        title.push('…');
    }
    Some(title)
}

fn decode_entities(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let mut rest = input;
    while let Some(pos) = rest.find('&') {
        out.push_str(&rest[..pos]);
        rest = &rest[pos..];
        let Some(end) = rest[..rest.len().min(16)].find(';') else {
            out.push('&');
            rest = &rest[1..];
            continue;
        };
        let entity = &rest[1..end];
        let decoded = match entity {
            "amp" => Some('&'),
            "lt" => Some('<'),
            "gt" => Some('>'),
            "quot" => Some('"'),
            "apos" | "#39" => Some('\''),
            "nbsp" => Some(' '),
            _ if entity.starts_with("#x") || entity.starts_with("#X") => {
                u32::from_str_radix(&entity[2..], 16)
                    .ok()
                    .and_then(char::from_u32)
            }
            _ if entity.starts_with('#') => {
                entity[1..].parse::<u32>().ok().and_then(char::from_u32)
            }
            _ => None,
        };
        if let Some(ch) = decoded {
            out.push(ch);
            rest = &rest[end + 1..];
        } else {
            out.push('&');
            rest = &rest[1..];
        }
    }
    out.push_str(rest);
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn extracts_and_decodes_title() {
        assert_eq!(
            extract_title("<html><head><title>A &amp; B &#x2713;</title></head></html>"),
            Some("A & B ✓".to_string())
        );
    }

    #[test]
    fn normalizes_title_whitespace() {
        assert_eq!(
            extract_title("<title>\n  Many\t spaced   words\n</title>"),
            Some("Many spaced words".to_string())
        );
    }

    #[test]
    fn rejects_unfetchable_urls() {
        for url in [
            "http://localhost/",
            "http://127.0.0.1/",
            "http://user@example.com/",
            "ftp://example.com/file",
            "https://internal/",
        ] {
            assert_eq!(validate_url(url), Err(MetadataError::InvalidUrl), "{url}");
        }
    }

    #[test]
    fn accepts_public_https_url() {
        assert!(validate_url("https://example.com/docs?q=1").is_ok());
    }

    #[test]
    fn classifies_special_ips() {
        assert!(!is_public_ip(&IpAddr::V4(Ipv4Addr::new(10, 0, 0, 2))));
        assert!(!is_public_ip(&IpAddr::V4(Ipv4Addr::new(100, 80, 0, 2))));
        assert!(!is_public_ip(&IpAddr::V4(Ipv4Addr::new(203, 0, 113, 2))));
        assert!(is_public_ip(&IpAddr::V4(Ipv4Addr::new(8, 8, 8, 8))));
        assert!(!is_public_ip(&IpAddr::V6("fd00::2".parse().unwrap())));
        assert!(!is_public_ip(&IpAddr::V6("2001:db8::1".parse().unwrap())));
        assert!(is_public_ip(&IpAddr::V6(
            "2606:4700:4700::1111".parse().unwrap()
        )));
    }

    #[test]
    fn decodes_numeric_entities() {
        assert_eq!(decode_entities("&lt;&#65;&#x41;&gt;"), "<AA>");
    }
}
