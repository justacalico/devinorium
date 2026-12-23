use std::path::PathBuf;
use std::sync::mpsc as std_mpsc;
use std::sync::Arc;
use std::time::{Duration, Instant};

use anyhow::{anyhow, Result};
use async_trait::async_trait;
use tokio::sync::{oneshot, Mutex};
use transcribe_cpp::{CommitPolicy, Model, RunOptions, StreamOptions, StreamText, TranscriptStyle};

use super::catalog::SpeechCatalogModel;
use super::runtime::{
    SpeechRuntime, SpeechStreamSession, SpeechStreamUpdate, SpeechTranscriptionOptions,
};

const MODEL_IDLE_TIMEOUT: Duration = Duration::from_secs(15 * 60);

struct CachedModel {
    id: String,
    model: Model,
    backend: String,
    last_used: Instant,
}

pub struct NativeSpeechRuntime {
    cache: Mutex<Option<CachedModel>>,
}

impl Default for NativeSpeechRuntime {
    fn default() -> Self {
        Self::new()
    }
}

impl NativeSpeechRuntime {
    pub fn new() -> Self {
        Self {
            cache: Mutex::new(None),
        }
    }

    pub fn spawn_idle_unloader(self: &Arc<Self>) {
        let runtime = Arc::downgrade(self);
        tokio::spawn(async move {
            let mut interval = tokio::time::interval(Duration::from_secs(30));
            loop {
                interval.tick().await;
                let Some(runtime) = runtime.upgrade() else {
                    break;
                };
                runtime.unload_idle().await;
            }
        });
    }

    async fn model_for(&self, model_id: &str, path: PathBuf) -> Result<Model> {
        let mut cache = self.cache.lock().await;
        if let Some(cached) = cache.as_mut() {
            if cached.id == model_id {
                cached.last_used = Instant::now();
                return Ok(cached.model.clone());
            }
        }
        let loaded = tokio::task::spawn_blocking(move || Model::load(path))
            .await
            .map_err(|e| anyhow!("speech model loader failed: {e}"))??;
        let backend = loaded.backend();
        *cache = Some(CachedModel {
            id: model_id.to_string(),
            model: loaded.clone(),
            backend,
            last_used: Instant::now(),
        });
        Ok(loaded)
    }

    async fn unload_idle(&self) {
        let mut cache = self.cache.lock().await;
        let expired = cache
            .as_ref()
            .map(|cached| cached.last_used.elapsed() >= MODEL_IDLE_TIMEOUT)
            .unwrap_or(false);
        if expired {
            *cache = None;
        }
    }
}

fn run_options(options: &SpeechTranscriptionOptions) -> RunOptions {
    let mut run = RunOptions {
        language: options
            .language
            .as_deref()
            .filter(|language| !language.is_empty() && *language != "auto")
            .map(str::to_string),
        vocabulary: options.vocabulary.clone(),
        ..Default::default()
    };
    if options.remove_fillers {
        run.transcript_style = TranscriptStyle::Clean;
    }
    run
}

enum NativeCommand {
    Feed {
        samples: Vec<f32>,
        reply: oneshot::Sender<Result<(transcribe_cpp::StreamUpdate, StreamText)>>,
    },
    Finish {
        reply: oneshot::Sender<Result<String>>,
    },
}

struct NativeStreamHandle {
    commands: std_mpsc::Sender<NativeCommand>,
    finished: bool,
}

#[async_trait]
impl SpeechStreamSession for NativeStreamHandle {
    async fn feed(&mut self, samples: Vec<f32>) -> Result<SpeechStreamUpdate> {
        if self.finished {
            return Err(anyhow!("speech stream is already finished"));
        }
        let (reply, response) = oneshot::channel();
        self.commands
            .send(NativeCommand::Feed { samples, reply })
            .map_err(|_| anyhow!("speech stream worker stopped"))?;
        let (update, text) = response
            .await
            .map_err(|_| anyhow!("speech stream worker stopped"))??;
        Ok(SpeechStreamUpdate {
            revision: update.revision as i64,
            committed: text.committed,
            tentative: text.tentative,
        })
    }

    async fn finish(&mut self) -> Result<String> {
        if self.finished {
            return Err(anyhow!("speech stream is already finished"));
        }
        self.finished = true;
        let (reply, response) = oneshot::channel();
        self.commands
            .send(NativeCommand::Finish { reply })
            .map_err(|_| anyhow!("speech stream worker stopped"))?;
        response
            .await
            .map_err(|_| anyhow!("speech stream worker stopped"))?
    }
}

fn start_native_stream(
    model: Model,
    options: SpeechTranscriptionOptions,
) -> Result<Box<dyn SpeechStreamSession>> {
    let (commands, receiver) = std_mpsc::channel::<NativeCommand>();
    let (ready, ready_response) = oneshot::channel::<Result<()>>();
    std::thread::spawn(move || {
        let mut session = match model.session() {
            Ok(session) => session,
            Err(error) => {
                let _ = ready.send(Err(anyhow!(error)));
                return;
            }
        };
        let run = run_options(&options);
        let stream_options = StreamOptions {
            commit_policy: CommitPolicy::Auto,
            ..Default::default()
        };
        let mut stream = match session.stream(&run, &stream_options) {
            Ok(stream) => stream,
            Err(error) => {
                let _ = ready.send(Err(anyhow!(error)));
                return;
            }
        };
        if ready.send(Ok(())).is_err() {
            return;
        }
        while let Ok(command) = receiver.recv() {
            match command {
                NativeCommand::Feed { samples, reply } => {
                    let result = stream.feed(&samples).map(|update| (update, stream.text()));
                    let failed = result.is_err();
                    let _ = reply.send(result.map_err(Into::into));
                    if failed {
                        break;
                    }
                }
                NativeCommand::Finish { reply } => {
                    let result = stream
                        .finalize()
                        .map(|_| stream.text().display())
                        .map_err(Into::into);
                    let _ = reply.send(result);
                    break;
                }
            }
        }
    });
    let handle = NativeStreamHandle {
        commands,
        finished: false,
    };
    match ready_response.blocking_recv() {
        Ok(Ok(())) => Ok(Box::new(handle)),
        Ok(Err(error)) => Err(error),
        Err(_) => Err(anyhow!("speech stream worker stopped")),
    }
}

#[async_trait]
impl SpeechRuntime for NativeSpeechRuntime {
    async fn start_stream(
        &self,
        catalog_model: &SpeechCatalogModel,
        path: PathBuf,
        options: SpeechTranscriptionOptions,
    ) -> Result<Box<dyn SpeechStreamSession>> {
        let model = self.model_for(catalog_model.id, path).await?;
        tokio::task::spawn_blocking(move || start_native_stream(model, options))
            .await
            .map_err(|e| anyhow!("speech stream worker failed: {e}"))?
    }

    async fn transcribe_batch(
        &self,
        catalog_model: &SpeechCatalogModel,
        path: PathBuf,
        samples: Vec<f32>,
        options: SpeechTranscriptionOptions,
    ) -> Result<String> {
        let model = self.model_for(catalog_model.id, path).await?;
        tokio::task::spawn_blocking(move || {
            let mut session = model.session()?;
            session
                .run(&samples, &run_options(&options))
                .map(|transcript| transcript.text)
        })
        .await
        .map_err(|e| anyhow!("speech transcription worker failed: {e}"))?
        .map_err(Into::into)
    }

    async fn loaded_backend(&self, model_id: &str) -> Option<String> {
        let cache = self.cache.lock().await;
        cache
            .as_ref()
            .filter(|cached| cached.id == model_id)
            .map(|cached| cached.backend.clone())
    }

    async fn preload_model(&self, catalog_model: &SpeechCatalogModel, path: PathBuf) -> Result<()> {
        self.model_for(catalog_model.id, path).await.map(|_| ())
    }

    async fn unload_model(&self, model_id: &str) {
        let mut cache = self.cache.lock().await;
        if cache.as_ref().map(|cached| cached.id.as_str()) == Some(model_id) {
            *cache = None;
        }
    }
}
