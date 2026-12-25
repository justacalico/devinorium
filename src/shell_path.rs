#[cfg(any(target_os = "macos", test))]
use std::ffi::OsStr;
#[cfg(target_os = "macos")]
use std::ffi::OsString;
#[cfg(any(target_os = "macos", test))]
use std::io::{Read, Seek, SeekFrom};
#[cfg(all(unix, any(target_os = "macos", test)))]
use std::os::unix::process::CommandExt;
#[cfg(any(target_os = "macos", test))]
use std::path::Path;
#[cfg(any(target_os = "macos", test))]
use std::process::{Command, Stdio};
#[cfg(any(target_os = "macos", test))]
use std::time::{Duration, Instant};

#[cfg(any(target_os = "macos", test))]
const PROBE_TIMEOUT: Duration = Duration::from_secs(5);
#[cfg(any(target_os = "macos", test))]
const MAX_PROBE_OUTPUT: u64 = 1024 * 1024;
#[cfg(any(target_os = "macos", test))]
const BEGIN_MARKER: &str = "__DEVINORIUM_ENV_BEGIN_9E7E3AEB__";
#[cfg(any(target_os = "macos", test))]
const END_MARKER: &str = "__DEVINORIUM_ENV_END_9E7E3AEB__";

#[cfg(target_os = "macos")]
pub fn adopt_login_shell_path() {
    let current = std::env::var("PATH").unwrap_or_default();
    if !needs_login_shell_path(&current) {
        return;
    }
    let shell = std::env::var_os("SHELL")
        .filter(|s| !s.is_empty() && Path::new(s).is_absolute())
        .unwrap_or_else(|| OsString::from("/bin/zsh"));
    let shell_path = capture_shell_path(&shell).unwrap_or_default();
    if shell_path.is_empty() {
        tracing::debug!(shell = ?shell, "login shell did not report a PATH");
    }
    let home = std::env::var("HOME").ok();
    let fallback = fallback_cli_dirs(home.as_deref());
    let merged = merge_paths(&shell_path, &current, &fallback);
    if merged != current {
        std::env::set_var("PATH", merged);
        tracing::info!("expanded PATH for provider discovery");
    }
}

#[cfg(not(target_os = "macos"))]
pub fn adopt_login_shell_path() {}

#[cfg(any(target_os = "macos", test))]
fn needs_login_shell_path(path: &str) -> bool {
    path.split(':')
        .filter(|entry| !entry.is_empty())
        .all(|entry| matches!(entry, "/usr/bin" | "/bin" | "/usr/sbin" | "/sbin"))
}

#[cfg(any(target_os = "macos", test))]
fn merge_paths(shell_path: &str, inherited_path: &str, fallback_paths: &[String]) -> String {
    let mut entries = Vec::new();
    for entry in shell_path
        .split(':')
        .chain(inherited_path.split(':'))
        .chain(fallback_paths.iter().map(String::as_str))
    {
        if !entry.is_empty() && !entries.contains(&entry) {
            entries.push(entry);
        }
    }
    entries.join(":")
}

#[cfg(any(target_os = "macos", test))]
fn fallback_cli_dirs(home: Option<&str>) -> Vec<String> {
    [
        Some("/opt/homebrew/bin".to_string()),
        Some("/usr/local/bin".to_string()),
        home.map(|home| format!("{home}/.local/bin")),
    ]
    .into_iter()
    .flatten()
    .filter(|dir| Path::new(dir).is_dir())
    .collect()
}

#[cfg(any(target_os = "macos", test))]
fn capture_shell_path(shell: &OsStr) -> Option<String> {
    let probe = format!(
        "printf '%s\\n' '{BEGIN_MARKER}'; command printenv PATH; printf '%s\\n' '{END_MARKER}'"
    );
    let mut capture = tempfile::tempfile().ok()?;
    let stdout = capture.try_clone().ok()?;
    let mut command = Command::new(shell);
    command
        .args(["-l", "-i", "-c", probe.as_str()])
        .stdin(Stdio::null())
        .stdout(Stdio::from(stdout))
        .stderr(Stdio::null());
    #[cfg(unix)]
    command.process_group(0);
    let mut child = command.spawn().ok()?;
    let deadline = Instant::now() + PROBE_TIMEOUT;
    loop {
        match child.try_wait() {
            Ok(Some(_)) => {
                capture.seek(SeekFrom::Start(0)).ok()?;
                let mut bytes = Vec::new();
                capture
                    .take(MAX_PROBE_OUTPUT + 1)
                    .read_to_end(&mut bytes)
                    .ok()?;
                if bytes.len() as u64 > MAX_PROBE_OUTPUT {
                    return None;
                }
                let output = String::from_utf8_lossy(&bytes);
                return extract_path(&output).map(str::to_string);
            }
            Ok(None) if Instant::now() < deadline => std::thread::sleep(Duration::from_millis(10)),
            Ok(None) => {
                kill_probe(&mut child);
                let _ = child.wait();
                return None;
            }
            Err(_) => return None,
        }
    }
}

#[cfg(all(unix, any(target_os = "macos", test)))]
fn kill_probe(child: &mut std::process::Child) {
    let pid = rustix::process::Pid::from_child(child);
    let _ = rustix::process::kill_process_group(pid, rustix::process::Signal::KILL);
    let _ = child.kill();
}

#[cfg(all(not(unix), any(target_os = "macos", test)))]
fn kill_probe(child: &mut std::process::Child) {
    let _ = child.kill();
}

#[cfg(any(target_os = "macos", test))]
fn extract_path(output: &str) -> Option<&str> {
    let begin_marker = format!("{BEGIN_MARKER}\n");
    let begin = output.find(&begin_marker)? + begin_marker.len();
    let rest = output.get(begin..)?;
    let end = rest.find(END_MARKER)?;
    let path = &rest[..end];
    let path = path.strip_suffix('\n').unwrap_or(path);
    if path.is_empty() {
        None
    } else {
        Some(path)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sparse_launchd_path_needs_shell_environment() {
        assert!(needs_login_shell_path(""));
        assert!(needs_login_shell_path("/usr/bin:/bin:/usr/sbin:/sbin"));
        assert!(needs_login_shell_path("/usr/bin:/bin"));
        assert!(!needs_login_shell_path(
            "/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        ));
    }

    #[test]
    fn shell_path_wins_and_inherited_entries_survive() {
        assert_eq!(
            merge_paths(
                "/opt/homebrew/bin:/usr/bin",
                "/usr/bin:/bin",
                &["/custom/bin".to_string(), "/usr/bin".to_string()],
            ),
            "/opt/homebrew/bin:/usr/bin:/bin:/custom/bin"
        );
    }

    #[test]
    fn extract_path_ignores_shell_startup_noise() {
        let output = format!(
            "noise\n{BEGIN_MARKER}\n/opt/homebrew/bin:/usr/bin\n{END_MARKER}\nmore noise\n"
        );
        assert_eq!(extract_path(&output), Some("/opt/homebrew/bin:/usr/bin"));
    }

    #[test]
    fn extract_path_rejects_missing_or_empty_path() {
        assert_eq!(extract_path("PATH=/usr/bin"), None);
        let empty = format!("{BEGIN_MARKER}\n{END_MARKER}\n");
        assert_eq!(extract_path(&empty), None);
    }

    #[test]
    fn extract_path_ignores_echoed_probe_command() {
        let output = format!(
            "printf '%s\\n' '{BEGIN_MARKER}'; command printenv PATH\n{BEGIN_MARKER}\n/custom/bin:/usr/bin\n{END_MARKER}\n"
        );
        assert_eq!(extract_path(&output), Some("/custom/bin:/usr/bin"));
    }

    #[cfg(unix)]
    #[test]
    fn fallback_dirs_include_existing_local_bin() {
        let dir = tempfile::tempdir().unwrap();
        let home = dir.path().join("home");
        std::fs::create_dir_all(home.join(".local/bin")).unwrap();
        let dirs = fallback_cli_dirs(Some(home.to_str().unwrap()));
        assert!(dirs.contains(&home.join(".local/bin").display().to_string()));
    }

    #[test]
    fn fallback_dirs_skip_missing_home() {
        assert!(!fallback_cli_dirs(None)
            .iter()
            .any(|dir| dir.contains(".local")));
    }

    #[cfg(unix)]
    #[test]
    fn capture_shell_path_runs_posix_shell_probe() {
        let path = capture_shell_path(OsStr::new("/bin/sh"));
        assert!(path.as_deref().is_some_and(|p| !p.is_empty()));
    }

    #[cfg(unix)]
    #[test]
    fn capture_shell_path_reads_marked_env_through_startup_noise() {
        use std::os::unix::fs::PermissionsExt;

        let dir = tempfile::tempdir().unwrap();
        let shell = dir.path().join("fake-shell");
        std::fs::write(
            &shell,
            format!(
                "#!/bin/sh\nprintf 'noise\\n'\nprintf '%s\\n' '{BEGIN_MARKER}'\nprintf '/custom/bin:/usr/bin\\n'\nprintf '%s\\n' '{END_MARKER}'\nprintf 'trailing\\n'\n"
            ),
        )
        .unwrap();
        std::fs::set_permissions(&shell, std::fs::Permissions::from_mode(0o755)).unwrap();
        assert_eq!(
            capture_shell_path(shell.as_os_str()).as_deref(),
            Some("/custom/bin:/usr/bin")
        );
    }
}
