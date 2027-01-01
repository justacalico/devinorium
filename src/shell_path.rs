#[cfg(any(unix, test))]
use std::ffi::OsStr;
#[cfg(target_os = "macos")]
use std::ffi::OsString;
#[cfg(any(unix, test))]
use std::io::{Read, Seek, SeekFrom};
#[cfg(unix)]
use std::os::unix::process::CommandExt;
use std::path::Path;
#[cfg(any(unix, test))]
use std::process::{Command, Stdio};
#[cfg(any(unix, test))]
use std::time::{Duration, Instant};

#[cfg(any(unix, test))]
const PROBE_TIMEOUT: Duration = Duration::from_secs(5);
#[cfg(any(unix, test))]
const MAX_PROBE_OUTPUT: u64 = 1024 * 1024;
#[cfg(any(unix, test))]
const BEGIN_MARKER: &str = "__DEVINORIUM_ENV_BEGIN_9E7E3AEB__";
#[cfg(any(unix, test))]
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

const SHELL_REFRESH_INTERVAL: std::time::Duration = std::time::Duration::from_secs(10);

struct PathRefresh {
    last_shell: Option<std::time::Instant>,
}

static PATH_REFRESH: std::sync::Mutex<PathRefresh> =
    std::sync::Mutex::new(PathRefresh { last_shell: None });

pub fn provider_command(program: &str) -> tokio::process::Command {
    prepare_provider_command(program);
    tokio::process::Command::new(program)
}

pub fn prepare_provider_command(command: &str) {
    let command = command.trim();
    if command.is_empty() || command_has_path(command) {
        return;
    }
    if which::which(command).is_ok() {
        return;
    }
    let mut refresh = PATH_REFRESH.lock().unwrap_or_else(|err| err.into_inner());
    if which::which(command).is_ok() {
        return;
    }
    publish_extra_paths("");
    if which::which(command).is_ok() {
        return;
    }
    let now = std::time::Instant::now();
    if !shell_refresh_due(refresh.last_shell, now, SHELL_REFRESH_INTERVAL) {
        return;
    }
    refresh.last_shell = Some(now);
    publish_extra_paths(&discover_shell_path());
}

fn command_has_path(command: &str) -> bool {
    command.contains('/') || command.contains('\\')
}

fn shell_refresh_due(
    last: Option<std::time::Instant>,
    now: std::time::Instant,
    interval: std::time::Duration,
) -> bool {
    match last {
        None => true,
        Some(last) => now.saturating_duration_since(last) >= interval,
    }
}

fn home_dir() -> Option<String> {
    let key = if cfg!(windows) { "USERPROFILE" } else { "HOME" };
    std::env::var(key).ok().filter(|value| !value.is_empty())
}

fn publish_extra_paths(shell_path: &str) {
    let home = home_dir();
    let fallback = fallback_cli_dirs(home.as_deref());
    let current = std::env::var("PATH").unwrap_or_default();
    let merged = append_missing_paths(&current, shell_path, &fallback);
    if merged != current {
        std::env::set_var("PATH", merged);
        tracing::info!("extended PATH for a provider installed after startup");
    }
}

fn path_sep() -> char {
    if cfg!(windows) {
        ';'
    } else {
        ':'
    }
}

fn append_missing_paths(current: &str, shell_path: &str, fallback: &[String]) -> String {
    let mut extras = Vec::with_capacity(fallback.len() + 1);
    extras.push(shell_path);
    for dir in fallback {
        extras.push(dir.as_str());
    }
    append_missing_sep(current, extras, path_sep())
}

fn append_missing_sep<'a>(
    current: &str,
    extras: impl IntoIterator<Item = &'a str>,
    sep: char,
) -> String {
    let mut entries: Vec<&str> = current
        .split(sep)
        .filter(|entry| !entry.is_empty())
        .collect();
    for extra in extras {
        for entry in extra.split(sep) {
            if !entry.is_empty() && !entries.contains(&entry) {
                entries.push(entry);
            }
        }
    }
    let sep = sep.to_string();
    entries.join(&sep)
}

#[cfg(unix)]
fn discover_shell_path() -> String {
    use std::ffi::OsString;
    use std::path::Path;
    let shell = std::env::var_os("SHELL")
        .filter(|shell| !shell.is_empty() && Path::new(shell).is_absolute())
        .unwrap_or_else(|| {
            if Path::new("/bin/bash").is_file() {
                OsString::from("/bin/bash")
            } else if cfg!(target_os = "macos") {
                OsString::from("/bin/zsh")
            } else {
                OsString::from("/bin/sh")
            }
        });
    capture_shell_path(&shell).unwrap_or_default()
}

#[cfg(windows)]
fn discover_shell_path() -> String {
    let user = registry_path(
        windows_sys::Win32::System::Registry::HKEY_CURRENT_USER,
        "Environment",
    );
    let machine = registry_path(
        windows_sys::Win32::System::Registry::HKEY_LOCAL_MACHINE,
        "SYSTEM\\CurrentControlSet\\Control\\Session Manager\\Environment",
    );
    match (user, machine) {
        (Some(user), Some(machine)) => append_missing_sep(&user, [machine.as_str()], ';'),
        (Some(user), None) => user,
        (None, Some(machine)) => machine,
        (None, None) => String::new(),
    }
}

#[cfg(not(any(unix, windows)))]
fn discover_shell_path() -> String {
    String::new()
}

#[cfg(windows)]
fn registry_path(root: windows_sys::Win32::System::Registry::HKEY, subkey: &str) -> Option<String> {
    use std::os::windows::ffi::OsStrExt;
    use windows_sys::Win32::System::Registry::{
        RegCloseKey, RegOpenKeyExW, RegQueryValueExW, HKEY, KEY_READ, REG_EXPAND_SZ, REG_SZ,
    };

    fn wide(value: &std::ffi::OsStr) -> Vec<u16> {
        value.encode_wide().chain(std::iter::once(0)).collect()
    }

    let subkey = wide(std::ffi::OsStr::new(subkey));
    let mut key: HKEY = 0;
    let opened = unsafe { RegOpenKeyExW(root, subkey.as_ptr(), 0, KEY_READ, &mut key) };
    if opened != 0 {
        return None;
    }
    let name = wide(std::ffi::OsStr::new("Path"));
    let mut kind = 0u32;
    let mut len = 0u32;
    let sized = unsafe {
        RegQueryValueExW(
            key,
            name.as_ptr(),
            std::ptr::null(),
            &mut kind,
            std::ptr::null_mut(),
            &mut len,
        )
    };
    if sized != 0 || len == 0 || (kind != REG_SZ && kind != REG_EXPAND_SZ) {
        unsafe { RegCloseKey(key) };
        return None;
    }
    let mut buf = vec![0u16; (len as usize / 2) + 1];
    let read = unsafe {
        RegQueryValueExW(
            key,
            name.as_ptr(),
            std::ptr::null(),
            &mut kind,
            buf.as_mut_ptr().cast(),
            &mut len,
        )
    };
    unsafe { RegCloseKey(key) };
    if read != 0 {
        return None;
    }
    let end = buf.iter().position(|unit| *unit == 0).unwrap_or(buf.len());
    let raw = String::from_utf16_lossy(&buf[..end]);
    if kind == REG_EXPAND_SZ {
        Some(expand_env(&raw))
    } else {
        Some(raw)
    }
}

#[cfg(windows)]
fn expand_env(raw: &str) -> String {
    use std::os::windows::ffi::{OsStrExt, OsStringExt};
    let src: Vec<u16> = std::ffi::OsStr::new(raw)
        .encode_wide()
        .chain(std::iter::once(0))
        .collect();
    let mut buf = vec![0u16; 32768];
    let written = unsafe {
        windows_sys::Win32::System::Environment::ExpandEnvironmentStringsW(
            src.as_ptr(),
            buf.as_mut_ptr(),
            buf.len() as u32,
        )
    };
    if written == 0 || written as usize > buf.len() {
        return raw.to_string();
    }
    let end = (written as usize).saturating_sub(1);
    std::ffi::OsString::from_wide(&buf[..end])
        .to_string_lossy()
        .into_owned()
}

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

fn fallback_cli_dirs(home: Option<&str>) -> Vec<String> {
    let mut candidates = Vec::new();
    #[cfg(windows)]
    {
        if let Some(home) = home {
            candidates.push(format!("{home}\\.local\\bin"));
            candidates.push(format!("{home}\\.cargo\\bin"));
        }
    }
    #[cfg(not(windows))]
    {
        candidates.push("/opt/homebrew/bin".to_string());
        candidates.push("/usr/local/bin".to_string());
        if let Some(home) = home {
            candidates.push(format!("{home}/.local/bin"));
            candidates.push(format!("{home}/.cargo/bin"));
        }
    }
    candidates
        .into_iter()
        .filter(|dir| Path::new(dir).is_dir())
        .collect()
}

#[cfg(any(unix, test))]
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

#[cfg(unix)]
fn kill_probe(child: &mut std::process::Child) {
    let pid = rustix::process::Pid::from_child(child);
    let _ = rustix::process::kill_process_group(pid, rustix::process::Signal::KILL);
    let _ = child.kill();
}

#[cfg(all(not(unix), test))]
fn kill_probe(child: &mut std::process::Child) {
    let _ = child.kill();
}

#[cfg(any(unix, test))]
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

    #[test]
    fn append_missing_keeps_the_process_path_order() {
        assert_eq!(
            append_missing_sep(
                "/usr/bin:/bin",
                ["/opt/new/bin:/usr/bin", "/home/me/.local/bin"],
                ':'
            ),
            "/usr/bin:/bin:/opt/new/bin:/home/me/.local/bin"
        );
        assert_eq!(
            append_missing_sep(r"C:\Windows", [r"C:\Users\me\.local\bin;C:\Windows"], ';'),
            r"C:\Windows;C:\Users\me\.local\bin"
        );
    }

    #[test]
    fn shell_refresh_runs_once_per_interval() {
        let now = std::time::Instant::now();
        assert!(shell_refresh_due(None, now, SHELL_REFRESH_INTERVAL));
        assert!(!shell_refresh_due(Some(now), now, SHELL_REFRESH_INTERVAL));
        std::thread::sleep(std::time::Duration::from_millis(30));
        let later = std::time::Instant::now();
        assert!(shell_refresh_due(
            Some(now),
            later,
            std::time::Duration::from_millis(10)
        ));
        assert!(!shell_refresh_due(Some(now), later, SHELL_REFRESH_INTERVAL));
    }

    #[cfg(unix)]
    #[test]
    fn provider_installed_into_a_new_bin_dir_resolves_without_restart() {
        use std::os::unix::fs::PermissionsExt;

        let dir = tempfile::tempdir().unwrap();
        let home = dir.path().join("home");
        let bin_dir = home.join(".local/bin");
        std::fs::create_dir_all(&bin_dir).unwrap();
        let exe = bin_dir.join("fresh-provider");
        std::fs::write(&exe, "#!/bin/sh\nexit 0\n").unwrap();
        std::fs::set_permissions(&exe, std::fs::Permissions::from_mode(0o755)).unwrap();

        let home = home.to_str().unwrap();
        assert!(!fallback_cli_dirs(None)
            .iter()
            .any(|entry| entry == &format!("{home}/.local/bin")));
        let dirs = fallback_cli_dirs(Some(home));
        let merged = append_missing_paths("/usr/bin:/bin", "", &dirs);
        let found = which::which_in("fresh-provider", Some(merged), dir.path()).unwrap();
        assert_eq!(found, exe);
    }
}
