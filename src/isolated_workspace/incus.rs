use std::sync::OnceLock;
use std::time::Duration;

use async_trait::async_trait;

use super::exec::{self, mode_flag_from_help, PROJECT};
use super::image::{self, image_alias, recipe};
use super::limits::{
    admit_cpu, admit_disk, admit_ram, memory_limit_label, CPU_CEILING, CPU_FLOOR,
    MEMORY_CEILING_BYTES, MEMORY_FLOOR_BYTES, ROOTFS_QUOTA_BYTES,
};

#[derive(Debug)]
pub struct IncusError {
    pub message: String,
}

impl std::fmt::Display for IncusError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.message)
    }
}

impl std::error::Error for IncusError {}

#[async_trait]
pub trait IncusRun: Send + Sync {
    async fn run(&self, args: &[String]) -> Result<String, IncusError>;
}

pub struct IncusCli {
    bin: String,
}

impl IncusCli {
    pub fn from_env() -> Self {
        let bin = std::env::var("DEVINORIUM_INCUS_BIN").unwrap_or_else(|_| "incus".into());
        Self { bin }
    }
}

#[async_trait]
impl IncusRun for IncusCli {
    async fn run(&self, args: &[String]) -> Result<String, IncusError> {
        let direct = run_cmd(&self.bin, args).await;
        if direct.is_ok() {
            return direct;
        }
        if is_root() {
            return direct;
        }
        let mut sudo_args = vec!["-n".into(), self.bin.clone()];
        sudo_args.extend(args.iter().cloned());
        match run_cmd("sudo", &sudo_args).await {
            Ok(out) => Ok(out),
            Err(_) => direct,
        }
    }
}

async fn run_cmd(program: &str, args: &[String]) -> Result<String, IncusError> {
    let output = tokio::process::Command::new(program)
        .args(args)
        .kill_on_drop(true)
        .output()
        .await
        .map_err(|e| IncusError {
            message: format!("{program} failed to start: {e}"),
        })?;
    let stdout = String::from_utf8_lossy(&output.stdout).to_string();
    let stderr = String::from_utf8_lossy(&output.stderr).to_string();
    if output.status.success() {
        Ok(stdout)
    } else {
        let detail = if stderr.trim().is_empty() {
            stdout.trim()
        } else {
            stderr.trim()
        };
        let detail: String = detail.chars().take(400).collect();
        Err(IncusError {
            message: format!("{program} {}: {detail}", args.join(" ")),
        })
    }
}

fn is_root() -> bool {
    std::process::Command::new("id")
        .arg("-u")
        .output()
        .ok()
        .and_then(|out| String::from_utf8(out.stdout).ok())
        .map(|s| s.trim() == "0")
        .unwrap_or(false)
}

#[derive(Clone, Debug)]
pub struct HostIds {
    pub uid: u32,
    pub gid: u32,
}

pub fn host_ids() -> Result<HostIds, IncusError> {
    let uid = id_value("-u")?;
    let gid = id_value("-g")?;
    Ok(HostIds { uid, gid })
}

fn id_value(flag: &str) -> Result<u32, IncusError> {
    let output = std::process::Command::new("id")
        .arg(flag)
        .output()
        .map_err(|e| IncusError {
            message: format!("id {flag}: {e}"),
        })?;
    let text = String::from_utf8_lossy(&output.stdout);
    text.trim().parse().map_err(|_| IncusError {
        message: format!("id {flag} returned {text:?}"),
    })
}

#[derive(Clone, Debug)]
pub struct Probe {
    pub incus: bool,
    pub version: String,
    pub os: String,
    pub arch: String,
}

pub async fn probe(client: &dyn IncusRun) -> Probe {
    let os = std::env::consts::OS.to_string();
    let arch = std::env::consts::ARCH.to_string();
    if os != "linux" {
        return Probe {
            incus: false,
            version: String::new(),
            os,
            arch,
        };
    }
    match tokio::time::timeout(Duration::from_secs(4), client.run(&["version".into()])).await {
        Ok(Ok(version)) => {
            let info_ok =
                tokio::time::timeout(Duration::from_secs(4), client.run(&["info".into()]))
                    .await
                    .ok()
                    .and_then(|r| r.ok())
                    .is_some();
            Probe {
                incus: info_ok,
                version: version.lines().next().unwrap_or("").trim().to_string(),
                os,
                arch,
            }
        }
        _ => Probe {
            incus: false,
            version: String::new(),
            os,
            arch,
        },
    }
}

static MODE_FLAG: OnceLock<Option<String>> = OnceLock::new();

pub async fn exec_mode_flag(client: &dyn IncusRun) -> Option<String> {
    if let Some(cached) = MODE_FLAG.get() {
        return cached.clone();
    }
    let help = client
        .run(&["exec".into(), "--help".into()])
        .await
        .unwrap_or_default();
    let flag = mode_flag_from_help(&help).map(str::to_string);
    let _ = MODE_FLAG.set(flag.clone());
    flag
}

#[derive(Clone, Debug)]
pub struct EnsureRequest {
    pub thread_id: String,
    pub host_path: std::path::PathBuf,
    pub provider_id: String,
    pub provider_bin: std::path::PathBuf,
    pub orch_connect_port: u16,
    pub orchestration_path: String,
}

#[derive(Clone, Debug)]
pub struct Ensured {
    pub launch: exec::IsolatedLaunch,
    pub orch_listen_port: u16,
    pub vnc_port: u16,
}

pub async fn ensure(client: &dyn IncusRun, req: &EnsureRequest) -> Result<Ensured, IncusError> {
    if std::env::consts::OS != "linux" && !cfg!(test) {
        return Err(IncusError {
            message: "this machine cannot run isolated workspaces.".into(),
        });
    }
    let ids = host_ids().unwrap_or(HostIds {
        uid: 1000,
        gid: 1000,
    });
    admit(client).await?;
    ensure_project(client).await?;
    ensure_image(client).await?;
    let name = exec::container_name(&req.thread_id);
    let exists = container_exists(client, &name).await?;
    let (orch_port, vnc_port) = if exists {
        (
            device_port(client, &name, "orchproxy").await?,
            device_port(client, &name, "vncproxy").await?,
        )
    } else {
        let orch_port = free_port()?;
        let vnc_port = free_port()?;
        init_container(client, &name, req, &ids, orch_port, vnc_port).await?;
        (orch_port, vnc_port)
    };
    super::remember_vnc(&req.thread_id, vnc_port);
    let _ = client
        .run(&[
            "start".into(),
            name.clone(),
            "--project".into(),
            PROJECT.into(),
        ])
        .await;
    push_runtime(client, &name, req).await?;
    start_display(client, &name).await?;
    let mode = exec_mode_flag(client).await;
    let env = provider_env(orch_port, &req.orchestration_path);
    let prefix = exec::exec_prefix(&name, exec::CONTAINER_CWD, &env, mode.as_deref());
    let launch = exec::IsolatedLaunch {
        thread_id: req.thread_id.clone(),
        pending: false,
        container: name,
        container_cwd: std::path::PathBuf::from(exec::CONTAINER_CWD),
        container_bin: exec::provider_container_bin(&req.provider_id),
        incus_bin: "incus".into(),
        prefix,
        env,
        sudo: incus_needs_sudo().await,
    };
    Ok(Ensured {
        launch,
        orch_listen_port: orch_port,
        vnc_port,
    })
}

fn provider_env(orch_port: u16, path: &str) -> Vec<(String, String)> {
    let path = if path.starts_with('/') {
        path.to_string()
    } else {
        format!("/{path}")
    };
    vec![
        ("HOME".into(), "/home/agent".into()),
        ("USER".into(), "agent".into()),
        ("SHELL".into(), "/bin/bash".into()),
        ("TERM".into(), "xterm-256color".into()),
        (
            "PATH".into(),
            "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin".into(),
        ),
        (
            "DEVINORIUM_ORCHESTRATION_URL".into(),
            format!("http://127.0.0.1:{orch_port}{path}"),
        ),
        ("XDG_CONFIG_HOME".into(), "/home/agent/.config".into()),
        ("CODEX_HOME".into(), "/home/agent/.codex".into()),
    ]
}

async fn admit(client: &dyn IncusRun) -> Result<(), IncusError> {
    let info = client.run(&["info".into()]).await.unwrap_or_default();
    let (available, total) = parse_meminfo_from_incus(&info)
        .unwrap_or((8 * MEMORY_FLOOR_BYTES, 16 * MEMORY_FLOOR_BYTES));
    let running = count_running(client).await.unwrap_or(0);
    let nproc = std::thread::available_parallelism()
        .map(|n| n.get() as u64)
        .unwrap_or(2);
    if !admit_ram(
        running * MEMORY_FLOOR_BYTES,
        MEMORY_FLOOR_BYTES,
        available,
        total,
    ) || !admit_cpu(running, nproc)
    {
        return Err(IncusError {
            message: "Isolated workspaces are at capacity on this machine.".into(),
        });
    }
    let storage = client
        .run(&[
            "storage".into(),
            "info".into(),
            "default".into(),
            "--project".into(),
            PROJECT.into(),
        ])
        .await
        .unwrap_or_default();
    if let Some((free, total)) = parse_storage(&storage) {
        let quotas = running.saturating_mul(ROOTFS_QUOTA_BYTES);
        if !admit_disk(quotas, ROOTFS_QUOTA_BYTES, free, total) {
            return Err(IncusError {
                message: "Isolated workspaces are at capacity on this machine.".into(),
            });
        }
    }
    Ok(())
}

fn parse_meminfo_from_incus(text: &str) -> Option<(u64, u64)> {
    let mut available = None;
    let mut total = None;
    for line in text.lines() {
        let line = line.trim();
        if let Some(rest) = line.strip_prefix("Memory total:") {
            total = parse_bytes(rest);
        } else if let Some(rest) = line.strip_prefix("Memory available:") {
            available = parse_bytes(rest);
        } else if let Some(rest) = line.strip_prefix("MemTotal:") {
            total = parse_bytes(rest);
        } else if let Some(rest) = line.strip_prefix("MemAvailable:") {
            available = parse_bytes(rest);
        }
    }
    Some((available?, total?))
}

fn parse_storage(text: &str) -> Option<(u64, u64)> {
    let mut free = None;
    let mut total = None;
    for line in text.lines() {
        let lower = line.to_ascii_lowercase();
        if lower.contains("space used") {
            continue;
        }
        if lower.contains("free") || lower.contains("available") {
            free = free.or_else(|| parse_bytes(line));
        }
        if lower.contains("total") || lower.contains("size") {
            total = total.or_else(|| parse_bytes(line));
        }
    }
    Some((free?, total?))
}

fn parse_bytes(text: &str) -> Option<u64> {
    let mut number = String::new();
    let mut unit = String::new();
    for ch in text.chars() {
        if ch.is_ascii_digit() || ch == '.' {
            if unit.is_empty() {
                number.push(ch);
            }
        } else if ch.is_ascii_alphabetic() && !number.is_empty() {
            unit.push(ch.to_ascii_lowercase());
        }
    }
    let value: f64 = number.parse().ok()?;
    let mult = if unit.starts_with("tib") || unit.starts_with("tb") {
        1024.0 * 1024.0 * 1024.0 * 1024.0
    } else if unit.starts_with("gib") || unit.starts_with("gb") {
        1024.0 * 1024.0 * 1024.0
    } else if unit.starts_with("mib") || unit.starts_with("mb") {
        1024.0 * 1024.0
    } else if unit.starts_with("kib") || unit.starts_with("kb") {
        1024.0
    } else if unit.starts_with('b') || unit.is_empty() {
        1.0
    } else {
        return None;
    };
    Some((value * mult) as u64)
}

async fn count_running(client: &dyn IncusRun) -> Result<u64, IncusError> {
    let list = client
        .run(&[
            "list".into(),
            "--project".into(),
            PROJECT.into(),
            "--format".into(),
            "csv".into(),
            "-c".into(),
            "ns".into(),
        ])
        .await?;
    let mut n = 0;
    for line in list.lines() {
        let mut parts = line.split(',');
        let name = parts.next().unwrap_or("");
        let status = parts.next().unwrap_or("");
        if name.starts_with("dws-") && status.eq_ignore_ascii_case("RUNNING") {
            n += 1;
        }
    }
    Ok(n)
}

async fn ensure_project(client: &dyn IncusRun) -> Result<(), IncusError> {
    let list = client
        .run(&[
            "project".into(),
            "list".into(),
            "--format".into(),
            "csv".into(),
        ])
        .await?;
    if !list
        .lines()
        .any(|line| line.split(',').next() == Some(PROJECT))
    {
        client
            .run(&["project".into(), "create".into(), PROJECT.into()])
            .await?;
        client
            .run(&[
                "project".into(),
                "set".into(),
                PROJECT.into(),
                "features.images=true".into(),
            ])
            .await?;
        let _ = client
            .run(&[
                "project".into(),
                "set".into(),
                PROJECT.into(),
                "features.profiles=true".into(),
            ])
            .await;
    }
    Ok(())
}

async fn ensure_image(client: &dyn IncusRun) -> Result<(), IncusError> {
    let recipe = recipe();
    let alias = image_alias(recipe.version);
    let list = client
        .run(&[
            "image".into(),
            "list".into(),
            "--project".into(),
            PROJECT.into(),
            "--format".into(),
            "csv".into(),
        ])
        .await
        .unwrap_or_default();
    if list.contains(&alias) || list.contains("devinorium-workspace") {
        return Ok(());
    }
    let source = image::base_alias(&recipe);
    let temp = format!("dws-bake-{}", recipe.version);
    let _ = destroy_name(client, &temp).await;
    client
        .run(&[
            "init".into(),
            source,
            temp.clone(),
            "--project".into(),
            PROJECT.into(),
        ])
        .await
        .map_err(|_| IncusError {
            message: "workspace image missing".into(),
        })?;
    let _ = client
        .run(&[
            "start".into(),
            temp.clone(),
            "--project".into(),
            PROJECT.into(),
        ])
        .await;
    let script = image::bake_script(&recipe);
    client
        .run(&[
            "exec".into(),
            temp.clone(),
            "--project".into(),
            PROJECT.into(),
            "--".into(),
            "sh".into(),
            "-c".into(),
            script,
        ])
        .await?;
    let script_body = image::DISPLAY_SCRIPT;
    client
        .run(&[
            "exec".into(),
            temp.clone(),
            "--project".into(),
            PROJECT.into(),
            "--".into(),
            "sh".into(),
            "-c".into(),
            format!(
                "cat > /usr/local/bin/devinorium-display <<'EOF'\n{script_body}\nEOF\nchmod 755 /usr/local/bin/devinorium-display"
            ),
        ])
        .await?;
    client
        .run(&[
            "stop".into(),
            temp.clone(),
            "--project".into(),
            PROJECT.into(),
            "--force".into(),
        ])
        .await?;
    client
        .run(&[
            "publish".into(),
            temp.clone(),
            "--project".into(),
            PROJECT.into(),
            format!("--alias={alias}"),
        ])
        .await?;
    let _ = destroy_name(client, &temp).await;
    Ok(())
}

async fn container_exists(client: &dyn IncusRun, name: &str) -> Result<bool, IncusError> {
    let list = client
        .run(&[
            "list".into(),
            name.into(),
            "--project".into(),
            PROJECT.into(),
            "--format".into(),
            "csv".into(),
            "-c".into(),
            "n".into(),
        ])
        .await?;
    Ok(list.lines().any(|line| line.trim() == name))
}

async fn init_container(
    client: &dyn IncusRun,
    name: &str,
    req: &EnsureRequest,
    ids: &HostIds,
    orch_port: u16,
    vnc_port: u16,
) -> Result<(), IncusError> {
    let alias = image_alias(recipe().version);
    client
        .run(&[
            "init".into(),
            alias,
            name.into(),
            "--project".into(),
            PROJECT.into(),
        ])
        .await?;
    let sets = [
        ("limits.cpu", CPU_FLOOR.to_string()),
        ("limits.memory", memory_limit_label(MEMORY_FLOOR_BYTES)),
        ("limits.memory.swap", "false".into()),
        ("security.nesting", "false".into()),
        ("security.privileged", "false".into()),
        ("boot.autostart", "false".into()),
        (
            "raw.idmap",
            format!("uid {} 1000\ngid {} 1000", ids.uid, ids.gid),
        ),
    ];
    for (key, value) in sets {
        client
            .run(&[
                "config".into(),
                "set".into(),
                name.into(),
                key.into(),
                value,
                "--project".into(),
                PROJECT.into(),
            ])
            .await?;
    }
    client
        .run(&[
            "config".into(),
            "device".into(),
            "add".into(),
            name.into(),
            "work".into(),
            "disk".into(),
            format!("source={}", req.host_path.display()),
            "path=/work".into(),
            "--project".into(),
            PROJECT.into(),
        ])
        .await?;
    let _ = client
        .run(&[
            "config".into(),
            "device".into(),
            "set".into(),
            name.into(),
            "root".into(),
            format!("size={}", memory_limit_label(ROOTFS_QUOTA_BYTES)),
            "--project".into(),
            PROJECT.into(),
        ])
        .await;
    let _ = client
        .run(&[
            "config".into(),
            "device".into(),
            "add".into(),
            name.into(),
            "eth0".into(),
            "nic".into(),
            "nictype=bridged".into(),
            "parent=incusbr0".into(),
            "name=eth0".into(),
            "--project".into(),
            PROJECT.into(),
        ])
        .await;
    client
        .run(&[
            "config".into(),
            "device".into(),
            "add".into(),
            name.into(),
            "orchproxy".into(),
            "proxy".into(),
            "bind=instance".into(),
            format!("listen=tcp:127.0.0.1:{orch_port}"),
            format!("connect=tcp:127.0.0.1:{}", req.orch_connect_port),
            "--project".into(),
            PROJECT.into(),
        ])
        .await?;
    client
        .run(&[
            "config".into(),
            "device".into(),
            "add".into(),
            name.into(),
            "vncproxy".into(),
            "proxy".into(),
            "bind=host".into(),
            format!("listen=tcp:127.0.0.1:{vnc_port}"),
            "connect=tcp:127.0.0.1:5900".into(),
            "--project".into(),
            PROJECT.into(),
        ])
        .await?;
    super::remember_vnc(&req.thread_id, vnc_port);
    Ok(())
}

async fn push_runtime(
    client: &dyn IncusRun,
    name: &str,
    req: &EnsureRequest,
) -> Result<(), IncusError> {
    if !req.provider_bin.as_os_str().is_empty() && !is_linux_elf(&req.provider_bin) {
        return Err(IncusError {
            message: "this provider cannot run isolated".into(),
        });
    }
    let dest = exec::provider_container_bin(&req.provider_id);
    if req.provider_bin.is_file() {
        client
            .run(&[
                "file".into(),
                "push".into(),
                req.provider_bin.display().to_string(),
                format!("{name}{dest}"),
                "--project".into(),
                PROJECT.into(),
                "--uid".into(),
                "1000".into(),
                "--gid".into(),
                "1000".into(),
                "--mode".into(),
                "0755".into(),
            ])
            .await?;
    }
    if let Ok(exe) = std::env::current_exe() {
        let _ = client
            .run(&[
                "file".into(),
                "push".into(),
                exe.display().to_string(),
                format!("{name}{}", exec::ORCHESTRATOR_BIN),
                "--project".into(),
                PROJECT.into(),
                "--uid".into(),
                "1000".into(),
                "--gid".into(),
                "1000".into(),
                "--mode".into(),
                "0755".into(),
            ])
            .await;
    }
    Ok(())
}

fn is_linux_elf(path: &std::path::Path) -> bool {
    if !path.is_file() {
        return true;
    }
    let Ok(mut file) = std::fs::File::open(path) else {
        return false;
    };
    use std::io::Read;
    let mut magic = [0u8; 20];
    if file.read(&mut magic).ok().unwrap_or(0) < 20 {
        return false;
    }
    magic[0] == 0x7f && magic[1] == b'E' && magic[2] == b'L' && magic[3] == b'F' && magic[4] == 2
}

async fn start_display(client: &dyn IncusRun, name: &str) -> Result<(), IncusError> {
    let _ = client
        .run(&[
            "exec".into(),
            name.into(),
            "--project".into(),
            PROJECT.into(),
            "--user".into(),
            "agent".into(),
            "--group".into(),
            "agent".into(),
            "--".into(),
            "devinorium-display".into(),
            "ensure".into(),
        ])
        .await;
    Ok(())
}

pub async fn stop(client: &dyn IncusRun, thread_id: &str) -> Result<(), IncusError> {
    let name = exec::container_name(thread_id);
    client
        .run(&[
            "stop".into(),
            name,
            "--project".into(),
            PROJECT.into(),
            "--force".into(),
        ])
        .await
        .or_else(|e| {
            if e.message.contains("not found") || e.message.contains("isn't running") {
                Ok(String::new())
            } else {
                Err(e)
            }
        })?;
    Ok(())
}

pub async fn destroy(client: &dyn IncusRun, thread_id: &str) -> Result<(), IncusError> {
    destroy_name(client, &exec::container_name(thread_id)).await
}

async fn destroy_name(client: &dyn IncusRun, name: &str) -> Result<(), IncusError> {
    client
        .run(&[
            "delete".into(),
            name.into(),
            "--project".into(),
            PROJECT.into(),
            "--force".into(),
        ])
        .await
        .or_else(|e| {
            if e.message.contains("not found") {
                Ok(String::new())
            } else {
                Err(e)
            }
        })?;
    Ok(())
}

pub async fn set_limits(
    client: &dyn IncusRun,
    thread_id: &str,
    cpu: u64,
    memory: u64,
) -> Result<(), IncusError> {
    let name = exec::container_name(thread_id);
    let cpu = cpu.clamp(CPU_FLOOR, CPU_CEILING);
    let memory = memory.clamp(MEMORY_FLOOR_BYTES, MEMORY_CEILING_BYTES);
    client
        .run(&[
            "config".into(),
            "set".into(),
            name.clone(),
            "limits.cpu".into(),
            cpu.to_string(),
            "--project".into(),
            PROJECT.into(),
        ])
        .await?;
    client
        .run(&[
            "config".into(),
            "set".into(),
            name,
            "limits.memory".into(),
            memory_limit_label(memory),
            "--project".into(),
            PROJECT.into(),
        ])
        .await?;
    Ok(())
}

pub async fn list_containers(client: &dyn IncusRun) -> Result<Vec<String>, IncusError> {
    let list = client
        .run(&[
            "list".into(),
            "--project".into(),
            PROJECT.into(),
            "--format".into(),
            "csv".into(),
            "-c".into(),
            "n".into(),
        ])
        .await?;
    Ok(list
        .lines()
        .map(str::trim)
        .filter(|name| name.starts_with("dws-") && !name.starts_with("dws-bake-"))
        .map(str::to_string)
        .collect())
}

pub async fn cached_probe() -> Probe {
    static CACHE: OnceLock<Probe> = OnceLock::new();
    if let Some(probe) = CACHE.get() {
        return probe.clone();
    }
    let probe = probe(&IncusCli::from_env()).await;
    let _ = CACHE.set(probe.clone());
    probe
}

pub async fn incus_needs_sudo() -> bool {
    static SUDO: OnceLock<bool> = OnceLock::new();
    if let Some(needs) = SUDO.get() {
        return *needs;
    }
    let direct = run_cmd("incus", &["version".into()]).await.is_ok();
    let needs = !direct && !is_root();
    let _ = SUDO.set(needs);
    needs
}

async fn device_port(client: &dyn IncusRun, name: &str, device: &str) -> Result<u16, IncusError> {
    let out = client
        .run(&[
            "config".into(),
            "device".into(),
            "get".into(),
            name.into(),
            device.into(),
            "listen".into(),
            "--project".into(),
            PROJECT.into(),
        ])
        .await?;
    out.trim()
        .rsplit(':')
        .next()
        .and_then(|port| port.parse().ok())
        .ok_or_else(|| IncusError {
            message: format!("bad {device} listen port"),
        })
}

pub async fn push_dir(
    client: &dyn IncusRun,
    thread_id: &str,
    host_dir: &std::path::Path,
    container_dir: &str,
) -> Result<(), IncusError> {
    let name = exec::container_name(thread_id);
    let leaf = std::path::Path::new(container_dir)
        .file_name()
        .and_then(|n| n.to_str())
        .unwrap_or("config");
    let parent = std::path::Path::new(container_dir)
        .parent()
        .map(|p| p.to_string_lossy().to_string())
        .unwrap_or_else(|| "/".into());
    let flat = tempfile::tempdir().map_err(|e| IncusError {
        message: e.to_string(),
    })?;
    let staged = flat.path().join(leaf);
    let copied = std::process::Command::new("cp")
        .args([
            "-aL",
            &host_dir.display().to_string(),
            &staged.display().to_string(),
        ])
        .status()
        .map(|status| status.success())
        .unwrap_or(false);
    let source = if copied {
        staged
    } else {
        host_dir.to_path_buf()
    };
    let _ = client
        .run(&[
            "exec".into(),
            name.clone(),
            "--project".into(),
            PROJECT.into(),
            "--user".into(),
            "0".into(),
            "--group".into(),
            "0".into(),
            "--".into(),
            "mkdir".into(),
            "-p".into(),
            parent.clone(),
        ])
        .await;
    client
        .run(&[
            "file".into(),
            "push".into(),
            "-r".into(),
            "-p".into(),
            source.display().to_string(),
            format!("{name}{parent}/"),
            "--project".into(),
            PROJECT.into(),
            "--uid".into(),
            "1000".into(),
            "--gid".into(),
            "1000".into(),
        ])
        .await?;
    Ok(())
}

pub async fn remember_vnc_port(client: &dyn IncusRun, thread_id: &str) {
    let name = exec::container_name(thread_id);
    if let Ok(port) = device_port(client, &name, "vncproxy").await {
        super::remember_vnc(thread_id, port);
    }
}

pub async fn restore_display(client: &dyn IncusRun, thread_id: &str) {
    let name = exec::container_name(thread_id);
    let _ = start_display(client, &name).await;
}

fn free_port() -> Result<u16, IncusError> {
    let listener = std::net::TcpListener::bind("127.0.0.1:0").map_err(|e| IncusError {
        message: format!("no free port: {e}"),
    })?;
    let port = listener
        .local_addr()
        .map_err(|e| IncusError {
            message: e.to_string(),
        })?
        .port();
    Ok(port)
}

pub async fn kill_agent_processes(
    client: &dyn IncusRun,
    thread_id: &str,
) -> Result<(), IncusError> {
    let name = exec::container_name(thread_id);
    let _ = client
        .run(&[
            "exec".into(),
            name,
            "--project".into(),
            PROJECT.into(),
            "--user".into(),
            "agent".into(),
            "--group".into(),
            "agent".into(),
            "--".into(),
            "pkill".into(),
            "-u".into(),
            "agent".into(),
        ])
        .await;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Mutex;

    struct Mock {
        calls: Mutex<Vec<Vec<String>>>,
    }

    #[async_trait]
    impl IncusRun for Mock {
        async fn run(&self, args: &[String]) -> Result<String, IncusError> {
            self.calls.lock().unwrap().push(args.to_vec());
            let joined = args.join(" ");
            if joined.starts_with("version") {
                return Ok("6.0.0\n".into());
            }
            if joined == "info" {
                return Ok("Memory total: 16GiB\nMemory available: 10GiB\n".into());
            }
            if joined.starts_with("exec --help") {
                return Ok("--mode=MODE\n".into());
            }
            if joined.contains("project list") {
                return Ok("devinorium,\n".into());
            }
            if joined.contains("image list") {
                return Ok("devinorium-workspace:1,\n".into());
            }
            if joined.contains("storage info") {
                return Ok("total: 100GiB\nfree: 80GiB\n".into());
            }
            if args.first().map(String::as_str) == Some("list") {
                return Ok(String::new());
            }
            Ok(String::new())
        }
    }

    #[tokio::test]
    async fn ensure_maps_agent_uid_and_proxies() {
        let mock = Mock {
            calls: Mutex::new(Vec::new()),
        };
        let req = EnsureRequest {
            thread_id: "thread-1".into(),
            host_path: std::path::PathBuf::from("/tmp/work"),
            provider_id: "opencode".into(),
            provider_bin: std::path::PathBuf::new(),
            orch_connect_port: 8787,
            orchestration_path: "/api/internal/orchestration/call".into(),
        };
        let ensured = ensure(&mock, &req).await.unwrap();
        assert!(ensured.orch_listen_port > 0);
        assert!(ensured.vnc_port > 0);
        assert_ne!(ensured.orch_listen_port, ensured.vnc_port);
        assert!(!ensured.launch.pending);
        assert_eq!(ensured.launch.container, "dws-thread-1");
        assert!(ensured
            .launch
            .prefix
            .iter()
            .any(|a| a == "--mode=non-interactive"));
        let calls = mock.calls.lock().unwrap();
        let flat = calls
            .iter()
            .map(|c| c.join(" "))
            .collect::<Vec<_>>()
            .join("\n");
        assert!(flat.contains("raw.idmap"));
        assert!(flat.contains("uid "));
        assert!(flat.contains("bind=instance"));
        assert!(flat.contains("bind=host"));
        assert!(flat.contains("connect=tcp:127.0.0.1:8787"));
        assert!(flat.contains("connect=tcp:127.0.0.1:5900"));
        assert!(!flat.contains("shift=true"));
    }

    #[test]
    fn parse_bytes_reads_incus_units() {
        assert_eq!(
            parse_bytes("Memory total: 16GiB").unwrap(),
            16 * 1024 * 1024 * 1024
        );
    }
}
