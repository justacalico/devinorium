//! The name of the computer this process is running on.
//!
//! An explicit `--node-name` wins. Otherwise the label is the operating
//! system's computer name (a pretty hostname or macOS Computer Name), then
//! the kernel hostname, then the hardware product name. `"node"` is only
//! used when none of those exist.

use std::fs;
use std::path::Path;
use std::sync::OnceLock;

const MAX_LEN: usize = 128;

pub fn resolve(configured: &str) -> String {
    if let Some(name) = clean_machine_name(configured) {
        return name;
    }
    pick_machine_name(
        "",
        pretty_os_name().as_deref(),
        host_os_name().as_deref(),
        product_os_name().as_deref(),
    )
}

pub fn pick_machine_name(
    configured: &str,
    pretty: Option<&str>,
    hostname: Option<&str>,
    product: Option<&str>,
) -> String {
    if let Some(name) = clean_machine_name(configured) {
        return name;
    }
    if let Some(name) = usable_host(pretty) {
        return name;
    }
    if let Some(name) = usable_host(hostname) {
        return name;
    }
    if let Some(raw) = product {
        if let Some(name) = clean_machine_name(raw) {
            if !is_placeholder_product(&name) {
                return name;
            }
        }
    }
    "node".to_string()
}

pub fn pretty_hostname_from_machine_info(text: &str) -> Option<String> {
    for line in text.lines() {
        let line = line.trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let Some(value) = line.strip_prefix("PRETTY_HOSTNAME=") else {
            continue;
        };
        return clean_machine_name(&unescape_machine_info(&unquote(value)));
    }
    None
}

fn usable_host(raw: Option<&str>) -> Option<String> {
    let name = clean_machine_name(raw?)?;
    if is_generic_host(&name) {
        None
    } else {
        Some(name)
    }
}

fn clean_machine_name(raw: &str) -> Option<String> {
    let mut name = String::new();
    for c in raw.trim().chars() {
        if c.is_control() {
            continue;
        }
        name.push(c);
        if name.chars().count() == MAX_LEN {
            break;
        }
    }
    let name = name.trim().to_string();
    if name.is_empty() {
        None
    } else {
        Some(name)
    }
}

fn unquote(value: &str) -> String {
    let value = value.trim();
    let bytes = value.as_bytes();
    if bytes.len() >= 2 {
        let quote = bytes[0];
        if (quote == b'"' || quote == b'\'') && bytes[bytes.len() - 1] == quote {
            return value[1..value.len() - 1].to_string();
        }
    }
    value.to_string()
}

fn unescape_machine_info(value: &str) -> String {
    let mut out = String::with_capacity(value.len());
    let mut chars = value.chars();
    while let Some(c) = chars.next() {
        if c != '\\' {
            out.push(c);
            continue;
        }
        match chars.next() {
            Some('n') => out.push('\n'),
            Some('t') => out.push('\t'),
            Some(other) => out.push(other),
            None => out.push('\\'),
        }
    }
    out
}

fn is_generic_host(name: &str) -> bool {
    let n = name.trim().trim_end_matches('.').to_ascii_lowercase();
    matches!(
        n.as_str(),
        "localhost"
            | "localhost.localdomain"
            | "(none)"
            | "none"
            | "unknown"
            | "ip6-localhost"
            | "ip6-loopback"
    )
}

fn is_placeholder_product(name: &str) -> bool {
    if is_generic_host(name) {
        return true;
    }
    let n = name.trim().to_ascii_lowercase();
    matches!(
        n.as_str(),
        "system product name"
            | "to be filled by o.e.m."
            | "to be filled by o.e.m"
            | "default string"
            | "not specified"
            | "not available"
            | "not applicable"
            | "invalid"
            | "undefined"
            | "oem"
            | "type1productconfigid"
            | "*"
    )
}

fn pretty_os_name() -> Option<String> {
    static CACHED: OnceLock<Option<String>> = OnceLock::new();
    CACHED.get_or_init(read_pretty_os_name).clone()
}

fn read_pretty_os_name() -> Option<String> {
    if let Some(text) = read_limited(Path::new("/etc/machine-info")) {
        if let Some(name) = pretty_hostname_from_machine_info(&text) {
            if usable_host(Some(&name)).is_some() {
                return Some(name);
            }
        }
    }
    macos_computer_name()
}

fn host_os_name() -> Option<String> {
    static CACHED: OnceLock<Option<String>> = OnceLock::new();
    CACHED.get_or_init(read_host_os_name).clone()
}

fn read_host_os_name() -> Option<String> {
    let from_file = read_limited(Path::new("/etc/hostname")).unwrap_or_default();
    for candidate in [
        kernel_hostname(),
        env_name("HOSTNAME"),
        env_name("COMPUTERNAME"),
        (!from_file.is_empty()).then_some(from_file),
    ]
    .into_iter()
    .flatten()
    {
        if let Some(name) = usable_host(Some(&candidate)) {
            return Some(name);
        }
    }
    None
}

fn product_os_name() -> Option<String> {
    static CACHED: OnceLock<Option<String>> = OnceLock::new();
    CACHED.get_or_init(read_product_os_name).clone()
}

fn read_product_os_name() -> Option<String> {
    let raw = read_limited(Path::new("/sys/class/dmi/id/product_name"))?;
    let name = clean_machine_name(&raw)?;
    if is_placeholder_product(&name) {
        None
    } else {
        Some(name)
    }
}

fn env_name(key: &str) -> Option<String> {
    let value = std::env::var(key).ok()?;
    let value = value.trim();
    if value.is_empty() {
        None
    } else {
        Some(value.to_string())
    }
}

fn read_limited(path: &Path) -> Option<String> {
    let bytes = fs::read(path).ok()?;
    let bytes = if bytes.len() > 4096 {
        &bytes[..4096]
    } else {
        &bytes
    };
    Some(String::from_utf8_lossy(bytes).into_owned())
}

#[cfg(unix)]
fn kernel_hostname() -> Option<String> {
    unsafe extern "C" {
        fn gethostname(buf: *mut i8, len: usize) -> i32;
    }
    let mut buf = [0u8; 256];
    let rc = unsafe { gethostname(buf.as_mut_ptr().cast(), buf.len()) };
    if rc != 0 {
        return None;
    }
    let end = buf.iter().position(|b| *b == 0).unwrap_or(buf.len());
    let name = String::from_utf8_lossy(&buf[..end]);
    let name = name.trim();
    if name.is_empty() {
        None
    } else {
        Some(name.to_string())
    }
}

#[cfg(windows)]
fn kernel_hostname() -> Option<String> {
    unsafe extern "system" {
        fn GetComputerNameExW(kind: u32, buf: *mut u16, size: *mut u32) -> i32;
    }
    const PHYSICAL_DNS_HOSTNAME: u32 = 5;
    let mut buf = [0u16; 256];
    let mut size = buf.len() as u32;
    let ok = unsafe { GetComputerNameExW(PHYSICAL_DNS_HOSTNAME, buf.as_mut_ptr(), &mut size) };
    if ok == 0 {
        return None;
    }
    let len = size as usize;
    if len == 0 || len > buf.len() {
        return None;
    }
    let name = String::from_utf16_lossy(&buf[..len]);
    let name = name.trim();
    if name.is_empty() {
        None
    } else {
        Some(name.to_string())
    }
}

#[cfg(not(any(unix, windows)))]
fn kernel_hostname() -> Option<String> {
    None
}

#[cfg(target_os = "macos")]
fn macos_computer_name() -> Option<String> {
    let output = std::process::Command::new("scutil")
        .args(["--get", "ComputerName"])
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    clean_machine_name(&String::from_utf8_lossy(&output.stdout))
}

#[cfg(not(target_os = "macos"))]
fn macos_computer_name() -> Option<String> {
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn configured_name_wins() {
        assert_eq!(
            pick_machine_name(
                "  HP Laptop 45-24562xvd  ",
                Some("other"),
                Some("host"),
                Some("AMD Desktop")
            ),
            "HP Laptop 45-24562xvd"
        );
    }

    #[test]
    fn pretty_name_beats_a_generic_hostname() {
        assert_eq!(
            pick_machine_name("", Some("AMD Desktop"), Some("localhost"), None),
            "AMD Desktop"
        );
    }

    #[test]
    fn hostname_is_used_when_the_pretty_name_is_missing() {
        assert_eq!(
            pick_machine_name("", None, Some("workstation"), Some("HP Laptop 15")),
            "workstation"
        );
    }

    #[test]
    fn product_name_fills_in_when_the_hostname_is_generic() {
        assert_eq!(
            pick_machine_name(
                "",
                None,
                Some("localhost.localdomain"),
                Some("HP Laptop 45-24562xvd")
            ),
            "HP Laptop 45-24562xvd"
        );
    }

    #[test]
    fn placeholder_product_names_are_ignored() {
        assert_eq!(
            pick_machine_name("", None, Some("(none)"), Some("To Be Filled By O.E.M.")),
            "node"
        );
        assert_eq!(
            pick_machine_name("", None, None, Some("System Product Name")),
            "node"
        );
    }

    #[test]
    fn machine_info_pretty_hostname_unquotes() {
        let text = "# comment\nPRETTY_HOSTNAME=\"HP Laptop 45-24562xvd\"\n";
        assert_eq!(
            pretty_hostname_from_machine_info(text).as_deref(),
            Some("HP Laptop 45-24562xvd")
        );
    }

    #[test]
    fn control_characters_are_stripped() {
        assert_eq!(
            pick_machine_name("AMD\nDesktop", None, None, None),
            "AMDDesktop"
        );
    }
}
