use std::path::PathBuf;
use std::sync::Arc;

use anyhow::Result;
use async_trait::async_trait;
use serde::{Deserialize, Serialize};

use super::catalog::SpeechCatalogModel;

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct SpeechTranscriptionOptions {
    #[serde(default)]
    pub language: Option<String>,
    #[serde(default)]
    pub vocabulary: Vec<String>,
    #[serde(default)]
    pub remove_fillers: bool,
}

#[derive(Debug, Clone, Default, Serialize)]
pub struct SpeechStreamUpdate {
    pub revision: i64,
    pub committed: String,
    pub tentative: String,
}

#[async_trait]
pub trait SpeechStreamSession: Send {
    async fn feed(&mut self, samples: Vec<f32>) -> Result<SpeechStreamUpdate>;
    async fn finish(&mut self) -> Result<String>;
}

#[async_trait]
pub trait SpeechRuntime: Send + Sync {
    async fn start_stream(
        &self,
        model: &SpeechCatalogModel,
        path: PathBuf,
        options: SpeechTranscriptionOptions,
    ) -> Result<Box<dyn SpeechStreamSession>>;
    async fn transcribe_batch(
        &self,
        model: &SpeechCatalogModel,
        path: PathBuf,
        samples: Vec<f32>,
        options: SpeechTranscriptionOptions,
    ) -> Result<String>;
    async fn loaded_backend(&self, model_id: &str) -> Option<String>;
    async fn preload_model(&self, model: &SpeechCatalogModel, path: PathBuf) -> Result<()>;
    async fn unload_model(&self, model_id: &str);
}

pub struct BatchSpeechStream {
    runtime: Arc<dyn SpeechRuntime>,
    model: SpeechCatalogModel,
    path: PathBuf,
    options: SpeechTranscriptionOptions,
    samples: Vec<f32>,
    revision: i64,
}

impl BatchSpeechStream {
    pub fn new(
        runtime: Arc<dyn SpeechRuntime>,
        model: SpeechCatalogModel,
        path: PathBuf,
        options: SpeechTranscriptionOptions,
    ) -> Self {
        Self {
            runtime,
            model,
            path,
            options,
            samples: Vec::new(),
            revision: 0,
        }
    }
}

#[async_trait]
impl SpeechStreamSession for BatchSpeechStream {
    async fn feed(&mut self, mut samples: Vec<f32>) -> Result<SpeechStreamUpdate> {
        self.samples.append(&mut samples);
        self.revision += 1;
        Ok(SpeechStreamUpdate {
            revision: self.revision,
            committed: String::new(),
            tentative: String::new(),
        })
    }

    async fn finish(&mut self) -> Result<String> {
        self.runtime
            .transcribe_batch(
                &self.model,
                self.path.clone(),
                std::mem::take(&mut self.samples),
                self.options.clone(),
            )
            .await
    }
}

pub struct BatchFinalSpeechStream {
    stream: Box<dyn SpeechStreamSession>,
    runtime: Arc<dyn SpeechRuntime>,
    model: SpeechCatalogModel,
    path: PathBuf,
    options: SpeechTranscriptionOptions,
    samples: Vec<f32>,
}

impl BatchFinalSpeechStream {
    pub fn new(
        stream: Box<dyn SpeechStreamSession>,
        runtime: Arc<dyn SpeechRuntime>,
        model: SpeechCatalogModel,
        path: PathBuf,
        options: SpeechTranscriptionOptions,
    ) -> Self {
        Self {
            stream,
            runtime,
            model,
            path,
            options,
            samples: Vec::new(),
        }
    }
}

#[async_trait]
impl SpeechStreamSession for BatchFinalSpeechStream {
    async fn feed(&mut self, samples: Vec<f32>) -> Result<SpeechStreamUpdate> {
        let update = self.stream.feed(samples.clone()).await?;
        self.samples.extend(samples);
        Ok(update)
    }

    async fn finish(&mut self) -> Result<String> {
        let streamed = self.stream.finish().await?;
        if self.samples.is_empty() {
            return Ok(streamed);
        }
        match self
            .runtime
            .transcribe_batch(
                &self.model,
                self.path.clone(),
                std::mem::take(&mut self.samples),
                self.options.clone(),
            )
            .await
        {
            Ok(text) if !text.trim().is_empty() => Ok(text),
            _ => Ok(streamed),
        }
    }
}
