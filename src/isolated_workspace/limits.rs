pub const CPU_FLOOR: u64 = 1;
pub const CPU_CEILING: u64 = 4;
pub const MEMORY_FLOOR_BYTES: u64 = 1024 * 1024 * 1024;
pub const MEMORY_CEILING_BYTES: u64 = 8 * 1024 * 1024 * 1024;
pub const ROOTFS_QUOTA_BYTES: u64 = 20 * 1024 * 1024 * 1024;
pub const IDLE_FLOOR: std::time::Duration = std::time::Duration::from_secs(10 * 60);
pub const IDLE_STOP: std::time::Duration = std::time::Duration::from_secs(30 * 60);

pub fn admit_ram(running_floors: u64, new_floor: u64, mem_available: u64, mem_total: u64) -> bool {
    let reserve = mem_total / 5;
    if mem_available <= reserve {
        return false;
    }
    running_floors.saturating_add(new_floor) <= mem_available - reserve
}

pub fn admit_cpu(running_floors: u64, nproc: u64) -> bool {
    if nproc <= 1 {
        return false;
    }
    running_floors.saturating_add(CPU_FLOOR) < nproc
}

pub fn admit_disk(existing_quotas: u64, new_quota: u64, pool_free: u64, pool_total: u64) -> bool {
    let reserve = pool_total / 10;
    if pool_free <= reserve {
        return false;
    }
    existing_quotas.saturating_add(new_quota) <= pool_free - reserve
}

pub fn memory_limit_label(bytes: u64) -> String {
    let gib = bytes / (1024 * 1024 * 1024);
    if gib > 0 && bytes.is_multiple_of(1024 * 1024 * 1024) {
        format!("{gib}GiB")
    } else {
        format!("{}MiB", bytes / (1024 * 1024))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ram_refuses_when_reserve_eats_available() {
        let total = 10 * MEMORY_FLOOR_BYTES;
        let available = total / 5;
        assert!(!admit_ram(0, MEMORY_FLOOR_BYTES, available, total));
    }

    #[test]
    fn ram_admits_one_floor_with_headroom() {
        let total = 16 * MEMORY_FLOOR_BYTES;
        let available = 10 * MEMORY_FLOOR_BYTES;
        assert!(admit_ram(0, MEMORY_FLOOR_BYTES, available, total));
        assert!(!admit_ram(
            8 * MEMORY_FLOOR_BYTES,
            MEMORY_FLOOR_BYTES,
            available,
            total
        ));
    }

    #[test]
    fn cpu_keeps_one_core() {
        assert!(!admit_cpu(0, 1));
        assert!(admit_cpu(0, 2));
        assert!(!admit_cpu(1, 2));
    }

    #[test]
    fn disk_keeps_pool_reserve() {
        let total = 100 * ROOTFS_QUOTA_BYTES;
        let free = 30 * ROOTFS_QUOTA_BYTES;
        assert!(admit_disk(0, ROOTFS_QUOTA_BYTES, free, total));
        assert!(!admit_disk(
            25 * ROOTFS_QUOTA_BYTES,
            ROOTFS_QUOTA_BYTES,
            free,
            total
        ));
    }
}
