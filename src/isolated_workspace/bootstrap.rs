use super::incus::{self, IncusCli, IncusError, IncusRun, Probe};

pub fn autoinstall_allowed(db_url: &str) -> bool {
    if std::env::var("DEVINORIUM_INCUS_AUTOINSTALL").as_deref() == Ok("0") {
        return false;
    }
    !db_url.contains(":memory:")
}

pub async fn prepare(db_url: &str) -> Result<Probe, IncusError> {
    let client = IncusCli::from_env();
    let probed = incus::probe(&client).await;
    if probed.incus {
        return Ok(probed);
    }
    if std::env::consts::OS != "linux" {
        return Err(IncusError {
            message: "Needs a Linux machine with Incus.".into(),
        });
    }
    if !autoinstall_allowed(db_url) {
        return Err(IncusError {
            message: "Needs a Linux machine with Incus.".into(),
        });
    }
    install_incus().await?;
    ensure_subids().await?;
    let _ = ensure_group().await;
    let _ = start_service().await;
    init_daemon(&client).await?;
    let probed = incus::probe(&client).await;
    if probed.incus {
        Ok(probed)
    } else {
        Err(IncusError {
            message: "Needs a Linux machine with Incus.".into(),
        })
    }
}

async fn install_incus() -> Result<(), IncusError> {
    if which("incus") {
        return Ok(());
    }
    let script = r#"set -eu
if command -v incus >/dev/null 2>&1; then
  exit 0
fi
if command -v dnf >/dev/null 2>&1; then
  dnf install -y incus
elif command -v apt-get >/dev/null 2>&1; then
  apt-get update
  apt-get install -y incus
elif command -v pacman >/dev/null 2>&1; then
  pacman -Sy --noconfirm incus
elif command -v zypper >/dev/null 2>&1; then
  zypper --non-interactive install incus
else
  echo "no package manager" >&2
  exit 1
fi
"#;
    run_root("sh", &["-c".into(), script.into()]).await
}

async fn ensure_subids() -> Result<(), IncusError> {
    let user = current_user();
    let script = format!(
        r#"set -eu
user={user}
grep -q "^$user:" /etc/subuid || printf '%s\n' "$user:100000:65536" >> /etc/subuid
grep -q "^$user:" /etc/subgid || printf '%s\n' "$user:100000:65536" >> /etc/subgid
"#
    );
    run_root("sh", &["-c".into(), script]).await
}

async fn ensure_group() -> Result<(), IncusError> {
    let user = current_user();
    let script = format!(
        r#"set -eu
if getent group incus-admin >/dev/null 2>&1; then
  usermod -aG incus-admin {user}
elif getent group incus >/dev/null 2>&1; then
  usermod -aG incus {user}
fi
"#
    );
    run_root("sh", &["-c".into(), script]).await
}

async fn start_service() -> Result<(), IncusError> {
    run_root(
        "sh",
        &[
            "-c".into(),
            "systemctl enable --now incus || service incus start || true".into(),
        ],
    )
    .await
}

async fn init_daemon(client: &IncusCli) -> Result<(), IncusError> {
    let pools = client
        .run(&[
            "storage".into(),
            "list".into(),
            "--format".into(),
            "csv".into(),
        ])
        .await
        .unwrap_or_default();
    if pools
        .lines()
        .any(|line| line.split(',').next() == Some("default"))
    {
        return Ok(());
    }
    client
        .run(&["admin".into(), "init".into(), "--auto".into()])
        .await
        .map(|_| ())
        .or_else(|err| {
            if err.message.contains("already") {
                Ok(())
            } else {
                Err(err)
            }
        })
}

fn which(bin: &str) -> bool {
    std::process::Command::new("sh")
        .arg("-c")
        .arg(format!("command -v {bin}"))
        .output()
        .map(|out| out.status.success())
        .unwrap_or(false)
}

fn current_user() -> String {
    std::env::var("USER")
        .ok()
        .filter(|s| !s.is_empty())
        .or_else(|| {
            std::process::Command::new("id")
                .arg("-un")
                .output()
                .ok()
                .and_then(|out| String::from_utf8(out.stdout).ok())
                .map(|s| s.trim().to_string())
        })
        .filter(|s| !s.is_empty() && !s.contains(|c: char| c.is_whitespace() || c == '\''))
        .unwrap_or_else(|| "devinorium".into())
}

async fn run_root(program: &str, args: &[String]) -> Result<(), IncusError> {
    let output = if is_root_user() {
        tokio::process::Command::new(program)
            .args(args)
            .output()
            .await
    } else {
        let mut sudo = vec![program.to_string()];
        sudo.extend(args.iter().cloned());
        tokio::process::Command::new("sudo")
            .arg("-n")
            .args(sudo)
            .output()
            .await
    };
    let output = output.map_err(|e| IncusError {
        message: e.to_string(),
    })?;
    if output.status.success() {
        Ok(())
    } else {
        let stderr = String::from_utf8_lossy(&output.stderr);
        Err(IncusError {
            message: format!(
                "Needs a Linux machine with Incus. {}",
                stderr.trim().chars().take(180).collect::<String>()
            ),
        })
    }
}

fn is_root_user() -> bool {
    std::process::Command::new("id")
        .arg("-u")
        .output()
        .ok()
        .and_then(|out| String::from_utf8(out.stdout).ok())
        .map(|s| s.trim() == "0")
        .unwrap_or(false)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn memory_databases_do_not_install_packages() {
        assert!(!autoinstall_allowed("sqlite::memory:"));
        assert!(autoinstall_allowed(
            "sqlite:///var/lib/devinorium/devinorium.db"
        ));
    }
}
