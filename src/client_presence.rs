use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;

use tokio::sync::watch;

#[derive(Clone)]
pub struct ClientPresence {
    inner: Arc<Inner>,
}

struct Inner {
    count: AtomicUsize,
    changes: watch::Sender<usize>,
}

pub struct ClientPresenceGuard {
    inner: Arc<Inner>,
}

impl Default for ClientPresence {
    fn default() -> Self {
        Self {
            inner: Arc::new(Inner {
                count: AtomicUsize::new(0),
                changes: watch::channel(0).0,
            }),
        }
    }
}

impl ClientPresence {
    pub fn attach(&self) -> ClientPresenceGuard {
        let count = self.inner.count.fetch_add(1, Ordering::SeqCst) + 1;
        self.inner.changes.send_replace(count);
        ClientPresenceGuard {
            inner: self.inner.clone(),
        }
    }

    pub fn count(&self) -> usize {
        self.inner.count.load(Ordering::SeqCst)
    }

    pub fn subscribe(&self) -> watch::Receiver<usize> {
        self.inner.changes.subscribe()
    }
}

impl Drop for ClientPresenceGuard {
    fn drop(&mut self) {
        let count = self.inner.count.fetch_sub(1, Ordering::SeqCst) - 1;
        self.inner.changes.send_replace(count);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn attach_and_drop_publish_client_count() {
        let presence = ClientPresence::default();
        let mut rx = presence.subscribe();
        assert_eq!(presence.count(), 0);

        let first = presence.attach();
        let second = presence.attach();
        assert_eq!(presence.count(), 2);
        rx.changed().await.unwrap();
        assert_eq!(*rx.borrow(), 2);

        drop(first);
        rx.changed().await.unwrap();
        assert_eq!(presence.count(), 1);
        assert_eq!(*rx.borrow(), 1);

        drop(second);
        rx.changed().await.unwrap();
        assert_eq!(presence.count(), 0);
        assert_eq!(*rx.borrow(), 0);
    }
}
