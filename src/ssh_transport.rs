use std::collections::HashMap;
use std::sync::{Arc, Mutex};

use crate::ssh_provision::PreparedTransport;

struct SshTransport {
    base_url: String,
    _prepared: PreparedTransport,
}

#[derive(Clone, Default)]
pub struct SshTransportRegistry {
    inner: Arc<Mutex<HashMap<String, SshTransport>>>,
}

impl SshTransportRegistry {
    pub fn insert(&self, node_id: String, base_url: String, prepared: PreparedTransport) {
        self.inner.lock().expect("ssh transports").insert(
            node_id,
            SshTransport {
                base_url,
                _prepared: prepared,
            },
        );
    }

    pub fn base_url(&self, node_id: &str) -> Option<String> {
        self.inner
            .lock()
            .expect("ssh transports")
            .get(node_id)
            .map(|transport| transport.base_url.clone())
    }

    pub fn remove(&self, node_id: &str) {
        self.inner.lock().expect("ssh transports").remove(node_id);
    }
}
