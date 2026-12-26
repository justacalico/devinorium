use std::time::Duration;

use anyhow::{bail, Context};
use sha2::Digest;

use crate::node::NodeInfo;
use crate::ssh::SshSession;

pub struct PreparedSshMachine {
    pub base_url: String,
    pub pairing_code: String,
    pub info: NodeInfo,
    pub transport: PreparedTransport,
}

pub struct PreparedTransport {
    _session: SshSession,
    _forward: crate::ssh::SshLocalForward,
}

pub struct SshMachineAuth<'a> {
    pub host: &'a str,
    pub port: u16,
    pub user: &'a str,
    pub password: &'a str,
    pub key_pem: &'a str,
    pub fingerprint: &'a str,
}

async fn file_sha256(path: &std::path::Path) -> anyhow::Result<String> {
    use tokio::io::AsyncReadExt;

    let mut file = tokio::fs::File::open(path).await?;
    let mut hasher = sha2::Sha256::new();
    let mut buf = [0_u8; 64 * 1024];
    loop {
        let read = file.read(&mut buf).await?;
        if read == 0 {
            break;
        }
        hasher.update(&buf[..read]);
    }
    Ok(hex::encode(hasher.finalize()))
}

fn remote_platform(system: &str, machine: &str) -> Option<(&'static str, &'static str)> {
    let os = match system.trim() {
        "Linux" => "linux",
        "Darwin" => "macos",
        _ => return None,
    };
    let arch = match machine.trim() {
        "x86_64" | "amd64" => "x86_64",
        "aarch64" | "arm64" => "aarch64",
        _ => return None,
    };
    Some((os, arch))
}

fn platforms_compatible(remote_os: &str, remote_arch: &str) -> bool {
    remote_os == std::env::consts::OS && remote_arch == std::env::consts::ARCH
}

fn first_sha256(text: &str) -> Option<String> {
    let sum = text.split_whitespace().next()?;
    (sum.len() == 64 && sum.chars().all(|c| c.is_ascii_hexdigit())).then(|| sum.to_lowercase())
}

fn satellite_state_port(text: &str) -> Option<u16> {
    let value: serde_json::Value = serde_json::from_str(text).ok()?;
    let port = value.get("port")?.as_u64()?;
    u16::try_from(port).ok().filter(|port| *port != 0)
}

async fn exec_ok(session: &mut SshSession, command: &str) -> anyhow::Result<String> {
    let out = session.exec(command).await?;
    if out.code != Some(0) {
        let detail = String::from_utf8_lossy(&out.stderr).trim().to_string();
        bail!(
            "remote command failed{}",
            if detail.is_empty() {
                String::new()
            } else {
                format!(": {detail}")
            }
        );
    }
    Ok(String::from_utf8_lossy(&out.stdout).to_string())
}

async fn probe_node(client: &reqwest::Client, base_url: &str) -> Option<NodeInfo> {
    NodeClientProbe::new(client.clone(), base_url)
        .info()
        .await
        .ok()
}

struct NodeClientProbe {
    inner: crate::node_client::NodeClient,
}

impl NodeClientProbe {
    fn new(client: reqwest::Client, base_url: &str) -> Self {
        Self {
            inner: crate::node_client::NodeClient::new(client, base_url, ""),
        }
    }

    async fn info(&self) -> anyhow::Result<NodeInfo> {
        self.inner.info().await
    }
}

pub async fn prepare_machine(auth: SshMachineAuth<'_>) -> anyhow::Result<PreparedSshMachine> {
    if auth.fingerprint.trim().is_empty() {
        bail!("ssh host key fingerprint is required");
    }
    let mut session = SshSession::connect(
        auth.host,
        auth.port,
        auth.user,
        auth.password,
        auth.key_pem,
        auth.fingerprint,
    )
    .await?;

    let uname = exec_ok(&mut session, "uname -s; uname -m").await?;
    let mut lines = uname.lines();
    let (remote_os, remote_arch) = remote_platform(
        lines.next().unwrap_or_default(),
        lines.next().unwrap_or_default(),
    )
    .context("this machine can only be installed on Linux or macOS")?;
    if !platforms_compatible(remote_os, remote_arch) {
        bail!(
            "machine architecture does not match this server ({remote_os}/{remote_arch}; need {}/{})",
            std::env::consts::OS,
            std::env::consts::ARCH,
        );
    }

    let exe = std::env::current_exe().context("current executable is unavailable")?;
    let local_hash = file_sha256(&exe)
        .await
        .context("could not read the current executable")?;

    exec_ok(
        &mut session,
        "mkdir -p \"$HOME/.devinorium/bin\" \"$HOME/.devinorium/logs\"",
    )
    .await?;
    let remote_hash = exec_ok(
        &mut session,
        "if [ -f \"$HOME/.devinorium/bin/devinorium\" ]; then if command -v sha256sum >/dev/null 2>&1; then sha256sum \"$HOME/.devinorium/bin/devinorium\"; elif command -v shasum >/dev/null 2>&1; then shasum -a 256 \"$HOME/.devinorium/bin/devinorium\"; fi; fi",
    )
    .await
    .unwrap_or_default();
    if first_sha256(&remote_hash).as_deref() != Some(local_hash.as_str()) {
        let binary = tokio::fs::read(&exe)
            .await
            .context("could not read the current executable")?;
        let install = "cat > \"$HOME/.devinorium/bin/devinorium.tmp\" && chmod 755 \"$HOME/.devinorium/bin/devinorium.tmp\" && mv \"$HOME/.devinorium/bin/devinorium.tmp\" \"$HOME/.devinorium/bin/devinorium\"";
        let uploaded = session.exec_with_input(install, binary).await?;
        if uploaded.code != Some(0) {
            let detail = String::from_utf8_lossy(&uploaded.stderr).trim().to_string();
            bail!("could not install devinorium on the machine: {detail}");
        }
        let stop = "if [ -f \"$HOME/.devinorium/satellite.pid\" ]; then pid=$(cat \"$HOME/.devinorium/satellite.pid\" 2>/dev/null); case \"$pid\" in (*[!0-9]*|\"\") exit 0;; esac; kill \"$pid\" 2>/dev/null || exit 0; for i in 1 2 3 4 5 6 7 8 9 10; do kill -0 \"$pid\" 2>/dev/null || exit 0; sleep 0.1; done; kill -9 \"$pid\" 2>/dev/null || true; fi";
        let _ = session.exec(stop).await?;
    }

    let client = crate::federation::short_http_client();
    let mut forward = None;
    let mut found = None;
    for attempt in 0..40 {
        let state_body = exec_ok(
            &mut session,
            "cat \"$HOME/.devinorium/satellite-state.json\" 2>/dev/null",
        )
        .await
        .unwrap_or_default();
        if let Some(port) = satellite_state_port(&state_body) {
            if forward.is_none() {
                forward = Some(session.local_forward(port)?);
            }
            if let Some(active) = &forward {
                let base_url = format!("http://127.0.0.1:{}", active.local_port());
                if let Some(info) = probe_node(&client, &base_url).await {
                    found = Some((base_url, info));
                    break;
                }
            }
        }
        if attempt == 0 {
            let start = "nohup \"$HOME/.devinorium/bin/devinorium\" --satellite --host 127.0.0.1 --port 0 </dev/null >>\"$HOME/.devinorium/logs/machine-sharing.log\" 2>&1 & echo $! > \"$HOME/.devinorium/satellite.pid\"";
            let started = session.exec(start).await?;
            if started.code.is_some_and(|code| code != 0) {
                let detail = String::from_utf8_lossy(&started.stderr).trim().to_string();
                bail!("could not start machine sharing: {detail}");
            }
        }
        tokio::time::sleep(Duration::from_millis(250)).await;
    }
    let Some((base_url, info)) = found else {
        bail!("machine sharing did not come online");
    };
    let Some(forward) = forward else {
        bail!("machine forwarding did not come online");
    };

    let control_token = exec_ok(
        &mut session,
        "cat \"$HOME/.devinorium/machine-control-token\" 2>/dev/null",
    )
    .await?
    .trim()
    .to_string();
    if control_token.is_empty() {
        bail!("machine credential is not available");
    }

    let pairing = client
        .post(format!("{base_url}/api/node/pairing/reissue"))
        .header("x-devinorium-machine-control", control_token)
        .send()
        .await?;
    if !pairing.status().is_success() {
        bail!("machine did not issue a pairing code");
    }
    let body: serde_json::Value = pairing.json().await?;
    let pairing_code = body["short_code"].as_str().unwrap_or_default().to_string();
    if pairing_code.is_empty() {
        bail!("machine returned an invalid pairing code");
    }
    Ok(PreparedSshMachine {
        base_url,
        pairing_code,
        info,
        transport: PreparedTransport {
            _session: session,
            _forward: forward,
        },
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_remote_platform_names() {
        assert_eq!(
            remote_platform("Linux", "x86_64"),
            Some(("linux", "x86_64"))
        );
        assert_eq!(
            remote_platform("Darwin", "arm64"),
            Some(("macos", "aarch64"))
        );
        assert_eq!(remote_platform("FreeBSD", "amd64"), None);
    }

    #[test]
    fn extracts_sha256sum() {
        assert_eq!(
            first_sha256("9F86D081884C7D659A2FEAA0C55AD015A3BF4F1B2B0B822CD15D6C15B0F00A08  file"),
            Some("9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08".into())
        );
        assert_eq!(first_sha256("not-a-hash file"), None);
    }

    #[test]
    fn reads_persisted_satellite_port() {
        assert_eq!(
            satellite_state_port(r#"{"node_id":"n","port":43291}"#),
            Some(43291)
        );
        assert_eq!(satellite_state_port(r#"{"node_id":"n","port":0}"#), None);
        assert_eq!(satellite_state_port("not json"), None);
    }
}
