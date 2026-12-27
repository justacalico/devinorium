//! Filesystem capacity probes for local and satellite cleanup decisions.

use std::path::Path;

/// Total and available bytes for the filesystem containing `path`.
/// `available` follows the unprivileged-user count, so a root-reserved
/// block allowance still reads as full for the server process.
pub fn filesystem_usage(path: &Path) -> Option<(u64, u64)> {
    usage(path)
}

#[cfg(unix)]
fn usage(path: &Path) -> Option<(u64, u64)> {
    let stat = rustix::fs::statvfs(path).ok()?;
    let block = if stat.f_frsize > 0 {
        stat.f_frsize
    } else {
        stat.f_bsize
    };
    Some((
        stat.f_blocks.checked_mul(block)?,
        stat.f_bavail.checked_mul(block)?,
    ))
}

#[cfg(windows)]
fn usage(path: &Path) -> Option<(u64, u64)> {
    use std::os::windows::ffi::OsStrExt;
    use windows_sys::Win32::Storage::FileSystem::GetDiskFreeSpaceExW;

    let mut wide: Vec<u16> = path.as_os_str().encode_wide().collect();
    wide.push(0);
    let mut available = 0u64;
    let mut total = 0u64;
    let mut free = 0u64;
    let ok = unsafe { GetDiskFreeSpaceExW(wide.as_ptr(), &mut available, &mut total, &mut free) };
    (ok != 0).then_some((total, available))
}

#[cfg(not(any(unix, windows)))]
fn usage(_path: &Path) -> Option<(u64, u64)> {
    None
}

#[cfg(unix)]
pub fn filesystem_id(path: &Path) -> Option<u64> {
    use std::os::unix::fs::MetadataExt;
    std::fs::metadata(path).ok().map(|m| m.dev())
}

#[cfg(not(unix))]
pub fn filesystem_id(_path: &Path) -> Option<u64> {
    None
}

pub fn usage_percent(total: u64, available: u64) -> u8 {
    if total == 0 || available >= total {
        return 0;
    }
    let used = u128::from(total - available) * 100;
    (used / u128::from(total)).min(100) as u8
}

#[cfg(test)]
mod tests {
    #[test]
    fn usage_percent_handles_full_empty_and_partial() {
        assert_eq!(super::usage_percent(0, 0), 0);
        assert_eq!(super::usage_percent(100, 100), 0);
        assert_eq!(super::usage_percent(100, 20), 80);
        assert_eq!(super::usage_percent(100, 0), 100);
    }

    #[test]
    fn filesystem_usage_reads_an_existing_directory() {
        let tmp = tempfile::tempdir().unwrap();
        let (total, available) = super::filesystem_usage(tmp.path()).unwrap();
        assert!(total > 0);
        assert!(available <= total);
    }
}
