pub const RECIPE_TEXT: &str = include_str!("../../packaging/isolated-workspace/image.yaml");
pub const DISPLAY_SCRIPT: &str =
    include_str!("../../packaging/isolated-workspace/devinorium-display");

#[derive(Clone, Debug)]
pub struct Recipe {
    pub version: u32,
    pub base: String,
    pub fingerprint: String,
}

pub fn recipe() -> Recipe {
    let mut version = 1;
    let mut base = "ubuntu:24.04".to_string();
    let mut fingerprint = String::new();
    for line in RECIPE_TEXT.lines() {
        let line = line.trim();
        if let Some(rest) = line.strip_prefix("version:") {
            version = rest.trim().parse().unwrap_or(1);
        } else if let Some(rest) = line.strip_prefix("base:") {
            base = rest.trim().trim_matches('"').to_string();
        } else if let Some(rest) = line.strip_prefix("fingerprint:") {
            fingerprint = rest.trim().trim_matches('"').to_string();
        }
    }
    Recipe {
        version,
        base,
        fingerprint,
    }
}

pub fn image_alias(version: u32) -> String {
    format!("devinorium-workspace:{version}")
}

pub fn bake_script(recipe: &Recipe) -> String {
    format!(
        r#"set -eu
export DEBIAN_FRONTEND=noninteractive
if [ -f /etc/resolv.conf ] && ! grep -q nameserver /etc/resolv.conf; then
  printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > /etc/resolv.conf
fi
apt-get update
apt-get install -y git curl ca-certificates openssh-client build-essential pkg-config python3 python3-pip python3-venv nodejs npm sudo chromium-browser || apt-get install -y chromium
apt-get install -y cage sway wayvnc xvfb x11vnc dbus-x11 || true
id agent >/dev/null 2>&1 || useradd -m -u {uid} -s /bin/bash agent
printf 'agent ALL=(ALL) NOPASSWD:ALL\n' > /etc/sudoers.d/agent
chmod 440 /etc/sudoers.d/agent
mkdir -p /home/agent /tmp
chmod 1777 /tmp
if mountpoint -q /tmp; then
  umount /tmp || true
fi
printf 'fs.inotify.max_user_watches={watches}\nfs.inotify.max_user_instances=1024\n' > /etc/sysctl.d/99-devinorium.conf
sysctl --system || true
install -d -o agent -g agent /home/agent/.config /home/agent/.codex /home/agent/.cache
printf '%s\n' '{version}' > /etc/devinorium-workspace-version
printf 'export HOME=/home/agent\nexport PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin\n' > /etc/profile.d/devinorium-workspace.sh
cat > /usr/local/bin/chromium-workspace <<'EOF'
#!/bin/sh
exec chromium --no-sandbox --disable-dev-shm-usage --disable-gpu "$@"
EOF
chmod 755 /usr/local/bin/chromium-workspace
if [ ! -e /usr/local/bin/chromium ]; then
  ln -sf /usr/local/bin/chromium-workspace /usr/local/bin/chromium || true
fi
"#,
        uid = 1000,
        watches = 524288,
        version = recipe.version,
    )
}

pub fn base_alias(recipe: &Recipe) -> String {
    if recipe.fingerprint.is_empty() {
        format!("images:{}", recipe.base)
    } else {
        format!("images:{}", recipe.fingerprint)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn recipe_version_is_pinned() {
        let recipe = recipe();
        assert_eq!(recipe.version, 1);
        assert_eq!(recipe.base, "ubuntu:24.04");
        assert!(DISPLAY_SCRIPT.contains("devinorium-display"));
        assert_eq!(image_alias(recipe.version), "devinorium-workspace:1");
    }
}
