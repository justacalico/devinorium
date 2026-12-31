use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

const LEASE_TTL: Duration = Duration::from_secs(120);

#[derive(Debug)]
struct Lease {
    owner: String,
    acquired_at: Instant,
    touched_at: Instant,
}

impl Lease {
    fn expired(&self) -> bool {
        self.touched_at.elapsed() >= LEASE_TTL
    }
}

#[derive(Clone, Default)]
pub struct ComputerLease {
    inner: Arc<Mutex<Option<Lease>>>,
}

impl ComputerLease {
    pub fn claim(&self, owner: &str) -> Result<(), ()> {
        let mut lease = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        if let Some(current) = lease.as_mut() {
            if current.owner == owner && !current.expired() {
                current.touched_at = Instant::now();
                return Ok(());
            }
            if !current.expired() {
                return Err(());
            }
        }
        let now = Instant::now();
        *lease = Some(Lease {
            owner: owner.to_string(),
            acquired_at: now,
            touched_at: now,
        });
        Ok(())
    }

    pub fn touch(&self, owner: &str) {
        let mut lease = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        if let Some(current) = lease.as_mut() {
            if current.owner == owner {
                current.touched_at = Instant::now();
            }
        }
    }

    pub fn release(&self, owner: &str) -> bool {
        let mut lease = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        if lease.as_ref().is_some_and(|current| current.owner == owner) {
            *lease = None;
            true
        } else {
            false
        }
    }

    pub fn info_for(&self, owner: &str) -> (bool, bool, Option<u64>) {
        let mut lease = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        if lease.as_ref().is_some_and(Lease::expired) {
            *lease = None;
        }
        match lease.as_ref() {
            Some(current) => (
                true,
                current.owner == owner,
                Some(current.acquired_at.elapsed().as_secs()),
            ),
            None => (false, false, None),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn expire(lease: &ComputerLease) {
        let mut guard = lease.inner.lock().unwrap();
        if let Some(current) = guard.as_mut() {
            current.touched_at = Instant::now() - LEASE_TTL - Duration::from_secs(1);
        }
    }

    #[test]
    fn only_one_owner_can_hold_the_desktop() {
        let lease = ComputerLease::default();
        lease.claim("one").unwrap();
        assert!(lease.claim("two").is_err());
        assert!(lease.claim("one").is_ok());
        assert!(!lease.release("two"));
        assert!(lease.release("one"));
        lease.claim("two").unwrap();
    }

    #[test]
    fn expired_ownership_can_be_claimed_by_another_thread() {
        let lease = ComputerLease::default();
        lease.claim("one").unwrap();
        expire(&lease);
        lease.claim("two").unwrap();
        assert!(lease.info_for("two").1);
    }

    #[test]
    fn active_use_renews_ownership() {
        let lease = ComputerLease::default();
        lease.claim("one").unwrap();
        lease.claim("one").unwrap();
        let guard = lease.inner.lock().unwrap();
        let current = guard.as_ref().unwrap();
        assert!(current.acquired_at <= current.touched_at);
    }

    #[test]
    fn touch_renews_only_the_current_owner() {
        let lease = ComputerLease::default();
        lease.claim("one").unwrap();
        lease.touch("two");
        let before = {
            let guard = lease.inner.lock().unwrap();
            guard.as_ref().unwrap().touched_at
        };
        std::thread::sleep(Duration::from_millis(2));
        lease.touch("one");
        let guard = lease.inner.lock().unwrap();
        assert!(guard.as_ref().unwrap().touched_at > before);
    }

    #[test]
    fn info_distinguishes_owner_from_other_thread() {
        let lease = ComputerLease::default();
        lease.claim("one").unwrap();
        assert!(lease.info_for("one").1);
        assert_eq!(
            lease.info_for("two"),
            (true, false, lease.info_for("two").2)
        );
        lease.release("one");
        assert!(!lease.info_for("two").0);
    }
}
