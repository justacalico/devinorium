use std::collections::VecDeque;
use std::process::Stdio;
use std::sync::Arc;
use std::time::Duration;

use anyhow::{anyhow, Result};
use tokio::io::{AsyncBufReadExt, BufReader};
use tokio::sync::Mutex;

#[derive(Debug, Clone, serde::Serialize)]
pub struct MachineSharingStatus {
    pub enabled: bool,
    pub running: bool,
    pub paired: bool,
    pub node_id: String,
    pub url: String,
    pub pairing_code: String,
    pub fallback_pairing_code: String,
    pub health: String,
    pub detail: String,
    pub events: Vec<String>,
}

#[derive(serde::Deserialize)]
struct PersistedSatelliteState {
    node_id: String,
    #[serde(default)]
    tokens: Vec<String>,
    #[serde(default)]
    hubs: std::collections::HashMap<String, String>,
}

fn parse_persisted_satellite_state(body: &[u8]) -> Option<PersistedSatelliteState> {
    serde_json::from_slice(body).ok()
}

async fn persisted_satellite_state() -> Option<PersistedSatelliteState> {
    let home = crate::config::default_home_dir()?;
    let path = crate::satellite::default_state_file(&home);
    let body = tokio::fs::read(path).await.ok()?;
    parse_persisted_satellite_state(&body)
}

#[derive(Default)]
struct Inner {
    child: Option<tokio::process::Child>,
    port: u16,
    pairing_code: String,
    fallback_pairing_code: String,
    detail: String,
    events: VecDeque<String>,
}

#[derive(Clone, Default)]
pub struct MachineSharing {
    inner: Arc<Mutex<Inner>>,
}

impl MachineSharing {
    fn record_inner(inner: &mut Inner, message: impl Into<String>) {
        inner.events.push_back(message.into());
        while inner.events.len() > 50 {
            inner.events.pop_front();
        }
    }

    pub async fn record(&self, message: impl Into<String>) {
        Self::record_inner(&mut *self.inner.lock().await, message);
    }

    pub async fn enable(&self, cfg: &crate::config::Config) -> Result<()> {
        {
            let mut inner = self.inner.lock().await;
            if let Some(child) = inner.child.as_mut() {
                if matches!(child.try_wait(), Ok(Some(_))) {
                    inner.child = None;
                    inner.port = 0;
                }
            }
            if inner.child.is_some() {
                return Ok(());
            }
        }
        let exe = std::env::current_exe()?;
        let mut command = tokio::process::Command::new(exe);
        command
            .arg("--satellite")
            .arg("--host")
            .arg("0.0.0.0")
            .arg("--port")
            .arg("0")
            .arg("--node-name")
            .arg(cfg.display_node_name())
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::piped())
            .kill_on_drop(true);
        let mut child = command.spawn()?;
        let stderr = child.stderr.take();
        {
            let mut inner = self.inner.lock().await;
            inner.detail.clear();
            inner.child = Some(child);
            Self::record_inner(&mut inner, "machine sharing process started");
        }
        if let Some(stderr) = stderr {
            let this = self.clone();
            tokio::spawn(async move {
                this.read_process_output(stderr).await;
            });
        }
        self.wait_until_ready().await
    }

    async fn wait_until_ready(&self) -> Result<()> {
        for _ in 0..30 {
            let (port, has_pairing_code, detail, exited) = {
                let inner = self.inner.lock().await;
                (
                    inner.port,
                    !inner.pairing_code.is_empty(),
                    inner.detail.clone(),
                    inner.child.is_none(),
                )
            };
            if port != 0 {
                if has_pairing_code {
                    return Ok(());
                }
                if persisted_satellite_state()
                    .await
                    .is_some_and(|state| !state.tokens.is_empty() || !state.hubs.is_empty())
                {
                    return Ok(());
                }
            }
            if !detail.is_empty() && exited {
                return Err(anyhow!(detail));
            }
            tokio::time::sleep(Duration::from_millis(100)).await;
        }
        Err(anyhow!("machine sharing did not become ready"))
    }

    async fn read_process_output(&self, stderr: tokio::process::ChildStderr) {
        let mut lines = BufReader::new(stderr).lines();
        while let Ok(Some(line)) = lines.next_line().await {
            let mut inner = self.inner.lock().await;
            if line.contains(" listening on ") {
                if let Some((_, port)) = line.rsplit_once(':') {
                    if let Ok(port) = port.trim().parse::<u16>() {
                        inner.port = port;
                    }
                }
            }
            if let Some((prefix, code)) = line.split_once(':') {
                let label = prefix.trim();
                let code = code.split_whitespace().next().unwrap_or_default();
                if matches!(label, "Pairing code" | "New pairing code") && !code.is_empty() {
                    inner.pairing_code = code.to_string();
                } else if matches!(label, "Fallback pairing code" | "New fallback pairing code")
                    && !code.is_empty()
                {
                    inner.fallback_pairing_code = code.to_string();
                }
            }
            if line.contains("pairing code already used") || line.contains("hub paired") {
                inner.pairing_code.clear();
                inner.fallback_pairing_code.clear();
            }
            Self::record_inner(&mut inner, line);
        }
    }

    pub async fn reissue_pairing_code(&self) -> Result<(String, String)> {
        let port = self.inner.lock().await.port;
        if port == 0 {
            return Err(anyhow!("machine sharing is not running"));
        }
        let Some(home) = crate::config::default_home_dir() else {
            return Err(anyhow!("no home directory"));
        };
        let token = tokio::fs::read_to_string(crate::satellite::default_control_token_file(&home))
            .await
            .map_err(|_| anyhow!("machine credential is not available yet"))?;
        let client = reqwest::Client::builder()
            .timeout(Duration::from_secs(5))
            .build()?;
        let resp = client
            .post(format!("http://127.0.0.1:{port}/api/node/pairing/reissue"))
            .header("x-devinorium-machine-control", token.trim())
            .send()
            .await?;
        if !resp.status().is_success() {
            return Err(anyhow!("machine did not issue a pairing code"));
        }
        let body: serde_json::Value = resp.json().await?;
        let short = body["short_code"].as_str().unwrap_or_default().to_string();
        let long = body["long_code"].as_str().unwrap_or_default().to_string();
        if short.is_empty() || long.is_empty() {
            return Err(anyhow!("machine returned an invalid pairing code"));
        }
        let mut inner = self.inner.lock().await;
        inner.pairing_code = short.clone();
        inner.fallback_pairing_code = long.clone();
        Self::record_inner(&mut inner, "new pairing code issued");
        Ok((short, long))
    }

    pub async fn disable(&self) {
        let mut inner = self.inner.lock().await;
        if let Some(mut child) = inner.child.take() {
            let _ = child.kill().await;
        }
        inner.port = 0;
        inner.pairing_code.clear();
        inner.fallback_pairing_code.clear();
        Self::record_inner(&mut inner, "machine sharing stopped");
    }

    pub async fn repair(&self, cfg: &crate::config::Config) -> Result<()> {
        self.disable().await;
        self.enable(cfg).await
    }

    pub async fn status(&self) -> MachineSharingStatus {
        let (running, url, pairing_code, fallback_pairing_code, process_detail, events) = {
            let mut inner = self.inner.lock().await;
            if let Some(child) = inner.child.as_mut() {
                match child.try_wait() {
                    Ok(Some(status)) => {
                        inner.detail = format!("machine sharing exited with {status}");
                        inner.child = None;
                        inner.port = 0;
                    }
                    Ok(None) => {}
                    Err(e) => {
                        inner.detail = format!("machine sharing state unknown: {e}");
                    }
                }
            }
            let running = inner.child.is_some() && inner.port != 0;
            let url = if running {
                primary_lan_url(inner.port).unwrap_or_default()
            } else {
                String::new()
            };
            (
                running,
                url,
                inner.pairing_code.clone(),
                inner.fallback_pairing_code.clone(),
                inner.detail.clone(),
                inner.events.iter().cloned().collect::<Vec<_>>(),
            )
        };
        let persisted = if running {
            persisted_satellite_state().await
        } else {
            None
        };
        let paired = running
            && persisted
                .as_ref()
                .is_some_and(|state| !state.tokens.is_empty() || !state.hubs.is_empty());
        let (health, detail) = if !running {
            (
                "off",
                if process_detail.is_empty() {
                    "machine sharing is off".to_string()
                } else {
                    process_detail
                },
            )
        } else if paired {
            (
                "paired",
                "this computer is paired or ready for outbound recovery".to_string(),
            )
        } else {
            (
                "ready",
                "pair this computer from the hub to finish setup".to_string(),
            )
        };
        MachineSharingStatus {
            enabled: running,
            running,
            paired,
            node_id: persisted
                .as_ref()
                .map(|state| state.node_id.clone())
                .unwrap_or_default(),
            url,
            pairing_code,
            fallback_pairing_code,
            health: health.to_string(),
            detail,
            events,
        }
    }
}

fn primary_lan_url(port: u16) -> Option<String> {
    let socket = std::net::UdpSocket::bind((std::net::Ipv4Addr::UNSPECIFIED, 0)).ok()?;
    socket
        .connect((std::net::Ipv4Addr::new(192, 0, 2, 1), 80))
        .ok()?;
    let addr = socket.local_addr().ok()?;
    Some(format!("http://{}:{port}", addr.ip()))
}

fn service_executable(executable: &std::path::Path) -> String {
    let raw = executable.display().to_string();
    if raw.chars().any(|c| c.is_whitespace() || c == '"') {
        format!("\"{}\"", raw.replace('\\', "\\\\").replace('"', "\\\""))
    } else {
        raw
    }
}

fn xml_escape(raw: &str) -> String {
    raw.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
}

pub fn satellite_service_unit(executable: &std::path::Path) -> String {
    format!(
        "[Unit]\nDescription=Devinorium machine sharing\nAfter=network-online.target\n\n[Service]\nExecStart={} --satellite --port 0\nRestart=always\nRestartSec=3\n\n[Install]\nWantedBy=default.target\n",
        service_executable(executable)
    )
}

fn linux_service_path() -> Option<std::path::PathBuf> {
    let home = std::env::var_os("HOME")?;
    Some(
        std::env::var_os("XDG_CONFIG_HOME")
            .map(std::path::PathBuf::from)
            .unwrap_or_else(|| std::path::PathBuf::from(home).join(".config"))
            .join("systemd/user/devinorium-satellite.service"),
    )
}

pub async fn startup_enabled() -> bool {
    if cfg!(target_os = "linux") {
        linux_service_path().is_some_and(|p| p.exists())
    } else if cfg!(target_os = "macos") {
        std::env::var_os("HOME")
            .map(|home| {
                std::path::PathBuf::from(home)
                    .join("Library/LaunchAgents/com.devinorium.satellite.plist")
                    .exists()
            })
            .unwrap_or(false)
    } else if cfg!(windows) {
        tokio::process::Command::new("schtasks")
            .args(["/query", "/tn", "DevinoriumSatellite"])
            .output()
            .await
            .map(|o| o.status.success())
            .unwrap_or(false)
    } else {
        false
    }
}

pub async fn set_startup_enabled(enabled: bool) -> Result<()> {
    let exe = std::env::current_exe()?;
    if cfg!(target_os = "linux") {
        let Some(path) = linux_service_path() else {
            return Err(anyhow!("no home directory"));
        };
        if enabled {
            if let Some(parent) = path.parent() {
                tokio::fs::create_dir_all(parent).await?;
            }
            tokio::fs::write(&path, satellite_service_unit(&exe)).await?;
            run_command("systemctl", &["--user", "daemon-reload"]).await?;
            run_command(
                "systemctl",
                &["--user", "enable", "devinorium-satellite.service"],
            )
            .await?;
        } else {
            let _ = run_command(
                "systemctl",
                &["--user", "disable", "devinorium-satellite.service"],
            )
            .await;
            if path.exists() {
                tokio::fs::remove_file(&path).await?;
            }
            let _ = run_command("systemctl", &["--user", "daemon-reload"]).await;
        }
        return Ok(());
    }
    if cfg!(target_os = "macos") {
        let Some(home) = std::env::var_os("HOME") else {
            return Err(anyhow!("no home directory"));
        };
        let path = std::path::PathBuf::from(home)
            .join("Library/LaunchAgents/com.devinorium.satellite.plist");
        if enabled {
            if let Some(parent) = path.parent() {
                tokio::fs::create_dir_all(parent).await?;
            }
            let plist = format!(
                r#"<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>Label</key><string>com.devinorium.satellite</string>
<key>ProgramArguments</key><array><string>{}</string><string>--satellite</string><string>--port</string><string>0</string></array>
<key>RunAtLoad</key><true/>
<key>KeepAlive</key><true/>
</dict></plist>
"#,
                xml_escape(&exe.display().to_string())
            );
            tokio::fs::write(&path, plist).await?;
            let path_string = path.to_string_lossy().to_string();
            let _ = run_command("launchctl", &["load", &path_string]).await;
        } else {
            let path_string = path.to_string_lossy().to_string();
            let _ = run_command("launchctl", &["unload", &path_string]).await;
            if path.exists() {
                tokio::fs::remove_file(&path).await?;
            }
        }
        return Ok(());
    }
    if cfg!(windows) {
        if enabled {
            let task = format!("\"{}\" --satellite --port 0", exe.display());
            run_command(
                "schtasks",
                &[
                    "/create",
                    "/tn",
                    "DevinoriumSatellite",
                    "/sc",
                    "onlogon",
                    "/tr",
                    &task,
                    "/f",
                ],
            )
            .await?;
        } else {
            let _ = run_command("schtasks", &["/delete", "/tn", "DevinoriumSatellite", "/f"]).await;
        }
        return Ok(());
    }
    Err(anyhow!(
        "startup recovery is not supported on this platform"
    ))
}

async fn run_command(program: &str, args: &[&str]) -> Result<()> {
    let output = tokio::process::Command::new(program)
        .args(args)
        .output()
        .await?;
    if output.status.success() {
        Ok(())
    } else {
        Err(anyhow!(String::from_utf8_lossy(&output.stderr)
            .trim()
            .to_string()))
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn satellite_unit_runs_the_current_binary_in_satellite_mode() {
        let unit = super::satellite_service_unit(std::path::Path::new("/opt/devinorium"));
        assert!(unit.contains("ExecStart=/opt/devinorium --satellite --port 0"));
        assert!(unit.contains("Restart=always"));
        assert!(unit.contains("WantedBy=default.target"));

        let spaced = super::satellite_service_unit(std::path::Path::new("/opt/devinorium app"));
        assert!(spaced.contains("ExecStart=\"/opt/devinorium app\" --satellite --port 0"));
        assert_eq!(
            super::xml_escape("<a&\"b\">"),
            "&lt;a&amp;&quot;b&quot;&gt;"
        );
    }

    #[test]
    fn persisted_satellite_state_reads_pairing_links() {
        let state = super::parse_persisted_satellite_state(
            br#"{"node_id":"node","tokens":["token"],"hubs":{"hash":"http://hub"}}"#,
        )
        .unwrap();
        assert_eq!(state.node_id, "node");
        assert_eq!(state.tokens, vec!["token".to_string()]);
        assert_eq!(state.hubs["hash"], "http://hub");
        assert!(super::parse_persisted_satellite_state(b"not json").is_none());
    }
}
