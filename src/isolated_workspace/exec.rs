use std::path::PathBuf;

pub const CONTAINER_CWD: &str = "/work";
pub const AGENT_USER: &str = "agent";
pub const PROVIDER_DIR: &str = "/usr/local/lib/devinorium/providers";
pub const ORCHESTRATOR_BIN: &str = "/usr/local/lib/devinorium/orchestrator-mcp";
pub const PROJECT: &str = "devinorium";

#[derive(Clone, Debug)]
pub struct IsolatedLaunch {
    pub thread_id: String,
    pub pending: bool,
    pub container: String,
    pub container_cwd: PathBuf,
    pub container_bin: String,
    pub incus_bin: String,
    pub prefix: Vec<String>,
    pub env: Vec<(String, String)>,
    pub sudo: bool,
}

impl IsolatedLaunch {
    pub fn pending(thread_id: impl Into<String>) -> Self {
        let thread_id = thread_id.into();
        Self {
            container: container_name(&thread_id),
            thread_id,
            pending: true,
            container_cwd: PathBuf::from(CONTAINER_CWD),
            container_bin: String::new(),
            incus_bin: "incus".into(),
            prefix: Vec::new(),
            env: Vec::new(),
            sudo: false,
        }
    }

    pub fn argv(&self, provider_args: &[String]) -> (String, Vec<String>) {
        let mut args = Vec::new();
        let program = if self.sudo {
            args.push("-n".into());
            args.push(self.incus_bin.clone());
            "sudo".to_string()
        } else {
            self.incus_bin.clone()
        };
        args.extend(self.prefix.iter().cloned());
        args.push(self.container_bin.clone());
        args.extend(provider_args.iter().cloned());
        (program, args)
    }
}

pub fn container_name(thread_id: &str) -> String {
    let mut name = String::from("dws-");
    for ch in thread_id.chars() {
        if ch.is_ascii_alphanumeric() || ch == '-' {
            name.push(ch.to_ascii_lowercase());
        } else {
            name.push('-');
        }
    }
    name
}

pub fn exec_prefix(
    container: &str,
    cwd: &str,
    env: &[(String, String)],
    mode_flag: Option<&str>,
) -> Vec<String> {
    let mut args = vec![
        "exec".into(),
        "--project".into(),
        PROJECT.into(),
        "--user".into(),
        AGENT_USER.into(),
        "--group".into(),
        AGENT_USER.into(),
        "--cwd".into(),
        cwd.into(),
    ];
    if let Some(flag) = mode_flag {
        if !flag.is_empty() {
            args.push(flag.into());
        }
    }
    for (key, value) in env {
        args.push("--env".into());
        args.push(format!("{key}={value}"));
    }
    args.push(container.into());
    args.push("--".into());
    args
}

pub fn provider_container_bin(provider_id: &str) -> String {
    let mut safe = String::new();
    for ch in provider_id.chars() {
        if ch.is_ascii_alphanumeric() || matches!(ch, '-' | '_' | '.') {
            safe.push(ch);
        } else {
            safe.push('_');
        }
    }
    if safe.is_empty() {
        safe.push_str("provider");
    }
    format!("{PROVIDER_DIR}/{safe}")
}

pub fn mode_flag_from_help(help: &str) -> Option<&'static str> {
    if help.contains("--mode") {
        Some("--mode=non-interactive")
    } else {
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn argv_uses_in_container_bin_and_agent() {
        let env = vec![("HOME".into(), "/home/agent".into())];
        let prefix = exec_prefix(
            "dws-abc",
            CONTAINER_CWD,
            &env,
            Some("--mode=non-interactive"),
        );
        let launch = IsolatedLaunch {
            thread_id: "abc".into(),
            pending: false,
            container: "dws-abc".into(),
            container_cwd: PathBuf::from(CONTAINER_CWD),
            container_bin: provider_container_bin("opencode"),
            incus_bin: "incus".into(),
            prefix,
            env,
            sudo: false,
        };
        let (program, args) = launch.argv(&["--port".into(), "0".into()]);
        assert_eq!(program, "incus");
        assert!(args.windows(2).any(|w| w == ["--user", "agent"]));
        assert!(args.windows(2).any(|w| w == ["--group", "agent"]));
        assert!(args.windows(2).any(|w| w == ["--cwd", "/work"]));
        assert!(args.iter().any(|a| a == "--mode=non-interactive"));
        assert!(args.iter().any(|a| a == "--"));
        let bin_at = args.iter().position(|a| a == "--").unwrap() + 1;
        assert_eq!(args[bin_at], "/usr/local/lib/devinorium/providers/opencode");
        assert_eq!(&args[bin_at + 1..], ["--port", "0"]);
    }

    #[test]
    fn container_name_keeps_incus_charset() {
        assert_eq!(container_name("ABC_def"), "dws-abc-def");
    }

    #[test]
    fn help_selects_mode_flag() {
        assert_eq!(
            mode_flag_from_help("exec --mode=MODE"),
            Some("--mode=non-interactive")
        );
        assert_eq!(mode_flag_from_help("exec --force-interactive"), None);
    }
}
