use std::collections::HashMap;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{SystemTime, UNIX_EPOCH};

use anyhow::{anyhow, Result};
use async_trait::async_trait;
use serde::{Deserialize, Serialize};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpStream;
use tokio::sync::mpsc;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum TunnelControl {
    Open { id: u64 },
    Opened { id: u64 },
    OpenError { id: u64, error: String },
    Shutdown { id: u64 },
    CloseChannel { id: u64 },
    Ping { at: u64 },
    Pong { at: u64 },
    Revoked,
}

#[derive(Debug)]
pub enum TunnelFrame {
    Control(TunnelControl),
    Data { id: u64, bytes: Vec<u8> },
    Close,
}

#[derive(Debug)]
pub enum ChannelEvent {
    Opened,
    Failed(String),
    Data(Vec<u8>),
    Shutdown,
    Close,
}

pub enum TunnelWireFrame {
    Text(String),
    Binary(Vec<u8>),
    Close,
}

#[async_trait]
pub trait TunnelIo: Send {
    async fn recv(&mut self) -> Result<Option<TunnelWireFrame>>;
    async fn send(&mut self, frame: TunnelWireFrame) -> Result<()>;
}

pub struct AxumTunnelIo {
    socket: axum::extract::ws::WebSocket,
}

impl AxumTunnelIo {
    pub fn new(socket: axum::extract::ws::WebSocket) -> Self {
        Self { socket }
    }
}

#[async_trait]
impl TunnelIo for AxumTunnelIo {
    async fn recv(&mut self) -> Result<Option<TunnelWireFrame>> {
        use axum::extract::ws::Message;
        loop {
            let Some(message) = self.socket.recv().await else {
                return Ok(None);
            };
            match message {
                Ok(Message::Text(text)) => {
                    return Ok(Some(TunnelWireFrame::Text(text.to_string())))
                }
                Ok(Message::Binary(bytes)) => {
                    return Ok(Some(TunnelWireFrame::Binary(bytes.to_vec())))
                }
                Ok(Message::Close(_)) => return Ok(None),
                Ok(Message::Ping(bytes)) => {
                    self.socket
                        .send(Message::Pong(bytes))
                        .await
                        .map_err(|e| anyhow!("websocket pong failed: {e}"))?;
                }
                Ok(Message::Pong(_)) => {}
                Err(e) => return Err(anyhow!("websocket receive failed: {e}")),
            }
        }
    }

    async fn send(&mut self, frame: TunnelWireFrame) -> Result<()> {
        let message = match frame {
            TunnelWireFrame::Text(text) => axum::extract::ws::Message::Text(text.into()),
            TunnelWireFrame::Binary(bytes) => axum::extract::ws::Message::Binary(bytes.into()),
            TunnelWireFrame::Close => axum::extract::ws::Message::Close(None),
        };
        self.socket
            .send(message)
            .await
            .map_err(|e| anyhow!("websocket send failed: {e}"))
    }
}

pub struct TungsteniteTunnelIo {
    socket: tokio_tungstenite::WebSocketStream<
        tokio_tungstenite::MaybeTlsStream<tokio::net::TcpStream>,
    >,
}

impl TungsteniteTunnelIo {
    pub fn new(
        socket: tokio_tungstenite::WebSocketStream<
            tokio_tungstenite::MaybeTlsStream<tokio::net::TcpStream>,
        >,
    ) -> Self {
        Self { socket }
    }
}

#[async_trait]
impl TunnelIo for TungsteniteTunnelIo {
    async fn recv(&mut self) -> Result<Option<TunnelWireFrame>> {
        use futures::StreamExt;
        use tokio_tungstenite::tungstenite::Message;
        loop {
            let Some(message) = self.socket.next().await else {
                return Ok(None);
            };
            match message {
                Ok(Message::Text(text)) => {
                    return Ok(Some(TunnelWireFrame::Text(text.to_string())))
                }
                Ok(Message::Binary(bytes)) => {
                    return Ok(Some(TunnelWireFrame::Binary(bytes.to_vec())))
                }
                Ok(Message::Close(_)) => return Ok(None),
                Ok(Message::Ping(bytes)) => {
                    use futures::SinkExt;
                    self.socket
                        .send(Message::Pong(bytes))
                        .await
                        .map_err(|e| anyhow!("websocket pong failed: {e}"))?;
                }
                Ok(Message::Pong(_)) | Ok(Message::Frame(_)) => {}
                Err(e) => return Err(anyhow!("websocket receive failed: {e}")),
            }
        }
    }

    async fn send(&mut self, frame: TunnelWireFrame) -> Result<()> {
        use futures::SinkExt;
        use tokio_tungstenite::tungstenite::Message;
        let message = match frame {
            TunnelWireFrame::Text(text) => Message::Text(text.into()),
            TunnelWireFrame::Binary(bytes) => Message::Binary(bytes.into()),
            TunnelWireFrame::Close => Message::Close(None),
        };
        self.socket
            .send(message)
            .await
            .map_err(|e| anyhow!("websocket send failed: {e}"))
    }
}

fn encode_frame(frame: TunnelFrame) -> TunnelWireFrame {
    match frame {
        TunnelFrame::Control(control) => TunnelWireFrame::Text(
            serde_json::to_string(&control).unwrap_or_else(|_| "{}".to_string()),
        ),
        TunnelFrame::Data { id, bytes } => {
            let mut out = Vec::with_capacity(bytes.len() + 8);
            out.extend_from_slice(&id.to_be_bytes());
            out.extend_from_slice(&bytes);
            TunnelWireFrame::Binary(out)
        }
        TunnelFrame::Close => TunnelWireFrame::Close,
    }
}

fn decode_frame(frame: TunnelWireFrame) -> Option<TunnelFrame> {
    match frame {
        TunnelWireFrame::Text(text) => serde_json::from_str::<TunnelControl>(&text)
            .ok()
            .map(TunnelFrame::Control),
        TunnelWireFrame::Binary(bytes) => {
            if bytes.len() < 8 {
                return None;
            }
            let id = u64::from_be_bytes(bytes[..8].try_into().ok()?);
            Some(TunnelFrame::Data {
                id,
                bytes: bytes[8..].to_vec(),
            })
        }
        TunnelWireFrame::Close => Some(TunnelFrame::Close),
    }
}

#[derive(Clone)]
pub struct TunnelMux {
    tx: mpsc::Sender<TunnelFrame>,
    channels: Arc<Mutex<HashMap<u64, mpsc::Sender<ChannelEvent>>>>,
    next_id: Arc<AtomicU64>,
    last_activity: Arc<AtomicU64>,
}

impl TunnelMux {
    pub fn new(capacity: usize) -> (Self, mpsc::Receiver<TunnelFrame>) {
        let (tx, rx) = mpsc::channel(capacity);
        (
            Self {
                tx,
                channels: Arc::new(Mutex::new(HashMap::new())),
                next_id: Arc::new(AtomicU64::new(1)),
                last_activity: Arc::new(AtomicU64::new(unix_seconds())),
            },
            rx,
        )
    }

    pub fn allocate_channel_id(&self) -> u64 {
        self.next_id.fetch_add(2, Ordering::Relaxed)
    }

    pub fn register(&self, id: u64) -> mpsc::Receiver<ChannelEvent> {
        let (tx, rx) = mpsc::channel(128);
        self.channels
            .lock()
            .expect("tunnel channels")
            .insert(id, tx);
        rx
    }

    pub fn unregister(&self, id: u64) {
        self.channels.lock().expect("tunnel channels").remove(&id);
    }

    fn channel_sender(&self, id: u64) -> Option<mpsc::Sender<ChannelEvent>> {
        self.channels
            .lock()
            .expect("tunnel channels")
            .get(&id)
            .cloned()
    }

    pub async fn send_control(&self, control: TunnelControl) -> Result<()> {
        self.tx
            .send(TunnelFrame::Control(control))
            .await
            .map_err(|_| anyhow!("tunnel is closed"))
    }

    pub async fn send_data(&self, id: u64, bytes: Vec<u8>) -> Result<()> {
        self.tx
            .send(TunnelFrame::Data { id, bytes })
            .await
            .map_err(|_| anyhow!("tunnel is closed"))
    }

    pub async fn close(&self) {
        let _ = self.tx.send(TunnelFrame::Close).await;
    }

    pub fn last_activity(&self) -> u64 {
        self.last_activity.load(Ordering::Relaxed)
    }

    fn note_activity(&self) {
        self.last_activity.store(unix_seconds(), Ordering::Relaxed);
    }

    async fn dispatch(&self, frame: TunnelFrame) -> Result<Option<TunnelRunOutcome>> {
        match frame {
            TunnelFrame::Control(control) => match control {
                TunnelControl::Opened { id } => {
                    if let Some(tx) = self.channel_sender(id) {
                        let _ = tx.send(ChannelEvent::Opened).await;
                    }
                }
                TunnelControl::OpenError { id, error } => {
                    if let Some(tx) = self.channel_sender(id) {
                        let _ = tx.send(ChannelEvent::Failed(error)).await;
                    }
                }
                TunnelControl::Shutdown { id } => {
                    if let Some(tx) = self.channel_sender(id) {
                        let _ = tx.send(ChannelEvent::Shutdown).await;
                    }
                }
                TunnelControl::CloseChannel { id } => {
                    if let Some(tx) = self.channel_sender(id) {
                        let _ = tx.send(ChannelEvent::Close).await;
                    }
                }
                TunnelControl::Ping { at } => {
                    self.send_control(TunnelControl::Pong { at }).await?;
                }
                TunnelControl::Pong { .. } | TunnelControl::Open { .. } => {}
                TunnelControl::Revoked => return Ok(Some(TunnelRunOutcome::Revoked)),
            },
            TunnelFrame::Data { id, bytes } => {
                if let Some(tx) = self.channel_sender(id) {
                    let _ = tx.send(ChannelEvent::Data(bytes)).await;
                }
            }
            TunnelFrame::Close => return Ok(Some(TunnelRunOutcome::Closed)),
        }
        Ok(None)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TunnelRunOutcome {
    Closed,
    Revoked,
}

pub fn unix_seconds() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
}

pub async fn run_tunnel<I, F>(
    mut io: I,
    mux: TunnelMux,
    mut outgoing: mpsc::Receiver<TunnelFrame>,
    mut on_open: F,
) -> Result<TunnelRunOutcome>
where
    I: TunnelIo,
    F: FnMut(u64, TunnelMux),
{
    loop {
        tokio::select! {
            incoming = io.recv() => {
                let Some(frame) = incoming? else {
                    return Ok(TunnelRunOutcome::Closed);
                };
                mux.note_activity();
                let Some(frame) = decode_frame(frame) else {
                    continue;
                };
                if let TunnelFrame::Control(TunnelControl::Open { id }) = &frame {
                    on_open(*id, mux.clone());
                    continue;
                }
                if let Some(outcome) = mux.dispatch(frame).await? {
                    return Ok(outcome);
                }
            }
            outgoing = outgoing.recv() => {
                let Some(frame) = outgoing else {
                    return Ok(TunnelRunOutcome::Closed);
                };
                let closing = matches!(frame, TunnelFrame::Close);
                io.send(encode_frame(frame)).await?;
                if closing {
                    return Ok(TunnelRunOutcome::Closed);
                }
            }
        }
    }
}

pub async fn pipe_tcp_channel(
    stream: TcpStream,
    id: u64,
    mux: TunnelMux,
    mut events: mpsc::Receiver<ChannelEvent>,
) {
    let (mut reader, mut writer) = stream.into_split();
    let mut buf = vec![0u8; 16 * 1024];
    let mut local_open = true;
    let mut remote_open = true;

    loop {
        if !local_open && !remote_open {
            break;
        }
        tokio::select! {
            read = reader.read(&mut buf), if local_open => {
                match read {
                    Ok(0) => {
                        local_open = false;
                        if mux.send_control(TunnelControl::Shutdown { id }).await.is_err() {
                            break;
                        }
                    }
                    Ok(n) => {
                        if mux.send_data(id, buf[..n].to_vec()).await.is_err() {
                            break;
                        }
                    }
                    Err(_) => {
                        let _ = mux.send_control(TunnelControl::CloseChannel { id }).await;
                        break;
                    }
                }
            }
            event = events.recv(), if remote_open => {
                match event {
                    Some(ChannelEvent::Data(bytes)) => {
                        if writer.write_all(&bytes).await.is_err() {
                            let _ = mux.send_control(TunnelControl::CloseChannel { id }).await;
                            break;
                        }
                    }
                    Some(ChannelEvent::Shutdown) => {
                        let _ = writer.shutdown().await;
                        remote_open = false;
                    }
                    Some(ChannelEvent::Opened) => {}
                    Some(ChannelEvent::Failed(_)) | Some(ChannelEvent::Close) | None => {
                        break;
                    }
                }
            }
        }
    }
    mux.unregister(id);
}

pub fn spawn_hub_channel(stream: TcpStream, id: u64, mux: TunnelMux) {
    tokio::spawn(async move {
        let events = mux.register(id);
        if mux.send_control(TunnelControl::Open { id }).await.is_ok() {
            pipe_tcp_channel(stream, id, mux, events).await;
        } else {
            mux.unregister(id);
        }
    });
}

pub fn spawn_satellite_channel(target: std::net::SocketAddr, id: u64, mux: TunnelMux) {
    let events = mux.register(id);
    tokio::spawn(async move {
        match TcpStream::connect(target).await {
            Ok(stream) => {
                if mux
                    .send_control(TunnelControl::Opened { id })
                    .await
                    .is_err()
                {
                    mux.unregister(id);
                    return;
                }
                pipe_tcp_channel(stream, id, mux, events).await;
            }
            Err(e) => {
                let _ = mux
                    .send_control(TunnelControl::OpenError {
                        id,
                        error: e.to_string(),
                    })
                    .await;
                mux.unregister(id);
            }
        }
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn binary_frames_round_trip() {
        let encoded = encode_frame(TunnelFrame::Data {
            id: 42,
            bytes: b"hello".to_vec(),
        });
        let TunnelFrame::Data { id, bytes } = decode_frame(encoded).unwrap() else {
            panic!("expected data frame");
        };
        assert_eq!(id, 42);
        assert_eq!(bytes, b"hello");
    }

    #[test]
    fn control_frames_round_trip() {
        let encoded = encode_frame(TunnelFrame::Control(TunnelControl::Shutdown { id: 7 }));
        let Some(TunnelFrame::Control(TunnelControl::Shutdown { id })) = decode_frame(encoded)
        else {
            panic!("expected shutdown");
        };
        assert_eq!(id, 7);
    }

    #[test]
    fn malformed_binary_frames_are_ignored() {
        assert!(decode_frame(TunnelWireFrame::Binary(vec![1, 2, 3])).is_none());
    }
}
