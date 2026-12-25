use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use anyhow::{anyhow, bail, Context, Result};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use tokio::sync::Mutex;

use crate::db::{self, Db};

use super::catalog::{self, SpeechCatalogModel};
use super::native::NativeSpeechRuntime;
use super::runtime::{
    BatchFinalSpeechStream, BatchSpeechStream, SpeechRuntime, SpeechStreamSession,
    SpeechTranscriptionOptions,
};

const SELECTED_MODEL_KEY: &str = "speech_selected_model";
const SPEECH_SETTINGS_KEY: &str = "speech_settings";
const DEFAULT_DOWNLOAD_BASE: &str = "https://huggingface.co";

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct SpeechSettings {
    #[serde(default = "default_language")]
    pub language: String,
    #[serde(default = "default_remove_fillers")]
    pub remove_fillers: bool,
    #[serde(default)]
    pub custom_vocabulary: Vec<String>,
    #[serde(default)]
    pub llm_cleanup: bool,
}

fn default_language() -> String {
    "auto".to_string()
}

fn default_remove_fillers() -> bool {
    true
}

impl Default for SpeechSettings {
    fn default() -> Self {
        Self {
            language: default_language(),
            remove_fillers: true,
            custom_vocabulary: Vec::new(),
            llm_cleanup: false,
        }
    }
}

#[derive(Debug, Clone, Serialize)]
pub struct SpeechModelView {
    #[serde(flatten)]
    pub catalog: SpeechCatalogModel,
    pub state: String,
    pub selected: bool,
    pub downloaded_bytes: u64,
    pub total_bytes: u64,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub error: Option<String>,
}

#[derive(Debug, Clone, Serialize)]
pub struct SpeechModelsResponse {
    pub models: Vec<SpeechModelView>,
    pub selected_model_id: Option<String>,
}

#[derive(Debug, Clone, Serialize)]
pub struct SpeechStatusResponse {
    pub selected_model_id: Option<String>,
    pub installed: bool,
    pub ready: bool,
    pub model_loaded: bool,
    pub acceleration: Option<String>,
    pub busy: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum DownloadPhase {
    Downloading,
    Verifying,
}

struct DownloadRecord {
    phase: DownloadPhase,
    downloaded: u64,
    abort: Option<tokio::task::AbortHandle>,
}

#[derive(Default)]
struct Downloads {
    active: HashMap<String, DownloadRecord>,
    errors: HashMap<String, String>,
}

#[derive(Clone)]
pub struct SpeechService {
    root: PathBuf,
    db: Db,
    http: reqwest::Client,
    runtime: Arc<dyn SpeechRuntime>,
    downloads: Arc<Mutex<Downloads>>,
    transcription_lock: Arc<Mutex<()>>,
    download_base: String,
}

impl SpeechService {
    pub fn production(config: &crate::config::Config, db: Db, http: reqwest::Client) -> Self {
        let runtime = Arc::new(NativeSpeechRuntime::new());
        runtime.spawn_idle_unloader();
        Self::with_runtime(config, db, http, runtime)
    }

    pub fn with_runtime(
        config: &crate::config::Config,
        db: Db,
        http: reqwest::Client,
        runtime: Arc<dyn SpeechRuntime>,
    ) -> Self {
        Self::with_runtime_and_download_base(
            config,
            db,
            http,
            runtime,
            DEFAULT_DOWNLOAD_BASE.to_string(),
        )
    }

    pub fn with_runtime_and_download_base(
        config: &crate::config::Config,
        db: Db,
        http: reqwest::Client,
        runtime: Arc<dyn SpeechRuntime>,
        download_base: String,
    ) -> Self {
        Self {
            root: storage_root(config),
            db,
            http,
            runtime,
            downloads: Arc::new(Mutex::new(Downloads::default())),
            transcription_lock: Arc::new(Mutex::new(())),
            download_base,
        }
    }

    pub fn root(&self) -> &Path {
        &self.root
    }

    pub fn transcription_lock(&self) -> Arc<Mutex<()>> {
        self.transcription_lock.clone()
    }

    fn model_dir(&self, model: &SpeechCatalogModel) -> PathBuf {
        self.root.join(model.id.replace('/', "__"))
    }

    fn model_path(&self, model: &SpeechCatalogModel) -> PathBuf {
        self.model_dir(model).join(model.filename)
    }

    fn part_path(&self, model: &SpeechCatalogModel) -> PathBuf {
        self.model_dir(model)
            .join(format!("{}.part", model.filename))
    }

    fn verified_path(&self, model: &SpeechCatalogModel) -> PathBuf {
        self.model_dir(model)
            .join(format!("{}.verified", model.filename))
    }

    pub async fn settings(&self) -> Result<SpeechSettings> {
        let raw = self.db.get_server_setting(SPEECH_SETTINGS_KEY).await?;
        match raw {
            Some(raw) => Ok(serde_json::from_str(&raw).unwrap_or_default()),
            None => Ok(SpeechSettings::default()),
        }
    }

    pub async fn save_settings(&self, settings: &SpeechSettings) -> Result<SpeechSettings> {
        let mut settings = settings.clone();
        settings.language = settings.language.trim().to_string();
        if settings.language.is_empty() {
            settings.language = default_language();
        }
        settings.custom_vocabulary = settings
            .custom_vocabulary
            .into_iter()
            .map(|word| word.trim().to_string())
            .filter(|word| !word.is_empty())
            .take(100)
            .collect();
        self.db
            .set_server_setting(SPEECH_SETTINGS_KEY, &serde_json::to_string(&settings)?)
            .await?;
        Ok(settings)
    }

    pub async fn selected_model_id(&self) -> Result<Option<String>> {
        Ok(self
            .db
            .get_server_setting(SELECTED_MODEL_KEY)
            .await?
            .filter(|id| catalog::model(id).is_some()))
    }

    fn installed(&self, model: &SpeechCatalogModel) -> bool {
        let path = self.model_path(model);
        let verified = self.verified_path(model);
        match (std::fs::metadata(&path), std::fs::metadata(&verified)) {
            (Ok(file), Ok(_)) => file.len() == model.size,
            _ => false,
        }
    }

    pub async fn models(&self) -> Result<SpeechModelsResponse> {
        let selected = self.selected_model_id().await?;
        let downloads = self.downloads.lock().await;
        let models = catalog::SPEECH_MODELS
            .iter()
            .map(|model| {
                let installed = self.installed(model);
                let active = downloads.active.get(model.id);
                let state = if installed {
                    "installed"
                } else if matches!(active.map(|d| d.phase), Some(DownloadPhase::Verifying)) {
                    "verifying"
                } else if active.is_some() {
                    "downloading"
                } else {
                    "downloadable"
                };
                SpeechModelView {
                    catalog: model.clone(),
                    state: state.to_string(),
                    selected: selected.as_deref() == Some(model.id),
                    downloaded_bytes: active.map(|d| d.downloaded).unwrap_or_else(|| {
                        if installed {
                            model.size
                        } else {
                            std::fs::metadata(self.part_path(model))
                                .map(|meta| meta.len())
                                .unwrap_or(0)
                        }
                    }),
                    total_bytes: model.size,
                    error: downloads.errors.get(model.id).cloned(),
                }
            })
            .collect();
        Ok(SpeechModelsResponse {
            models,
            selected_model_id: selected,
        })
    }

    pub async fn status(&self) -> Result<SpeechStatusResponse> {
        let selected = self.selected_model_id().await?;
        let installed = selected
            .as_deref()
            .and_then(catalog::model)
            .map(|model| self.installed(model))
            .unwrap_or(false);
        let backend = match selected.as_deref() {
            Some(id) => self.runtime.loaded_backend(id).await,
            None => None,
        };
        let busy = self.transcription_lock.try_lock().is_err();
        Ok(SpeechStatusResponse {
            selected_model_id: selected,
            installed,
            ready: installed,
            model_loaded: backend.is_some(),
            acceleration: backend,
            busy,
        })
    }

    pub async fn start_download(&self, model_id: &str) -> Result<SpeechModelsResponse> {
        let model = catalog::model(model_id).ok_or_else(|| anyhow!("unknown speech model"))?;
        if self.installed(model) {
            return self.models().await;
        }
        tokio::fs::create_dir_all(self.model_dir(model))
            .await
            .context("create speech model directory")?;
        {
            let mut downloads = self.downloads.lock().await;
            if downloads.active.contains_key(model.id) {
                drop(downloads);
                return self.models().await;
            }
            downloads.errors.remove(model.id);
            let service = self.clone();
            let model = model.clone();
            let task_model = model.clone();
            let task = tokio::spawn(async move { service.download_model_file(task_model).await });
            downloads.active.insert(
                model.id.to_string(),
                DownloadRecord {
                    phase: DownloadPhase::Downloading,
                    downloaded: std::fs::metadata(self.part_path(&model))
                        .map(|meta| meta.len())
                        .unwrap_or(0),
                    abort: Some(task.abort_handle()),
                },
            );
            drop(task);
        }
        self.models().await
    }

    async fn download_model_file(&self, model: SpeechCatalogModel) -> Result<()> {
        let result = self.download_model_file_inner(&model).await;
        let mut downloads = self.downloads.lock().await;
        downloads.active.remove(model.id);
        match &result {
            Ok(()) => {
                downloads.errors.remove(model.id);
            }
            Err(error) => {
                downloads
                    .errors
                    .insert(model.id.to_string(), error.to_string());
            }
        }
        result
    }

    async fn download_model_file_inner(&self, model: &SpeechCatalogModel) -> Result<()> {
        use futures::StreamExt;
        use tokio::io::AsyncWriteExt;

        let part = self.part_path(model);
        let final_path = self.model_path(model);
        let verified_path = self.verified_path(model);
        let mut resume_from = std::fs::metadata(&part).map(|meta| meta.len()).unwrap_or(0);
        if resume_from >= model.size {
            tokio::fs::remove_file(&part).await.ok();
            resume_from = 0;
        }

        let url = format!(
            "{}/{}/resolve/{}/{}",
            self.download_base.trim_end_matches('/'),
            model.id,
            model.revision,
            model.filename
        );
        let mut request = self.http.get(&url);
        if resume_from > 0 {
            request = request.header(reqwest::header::RANGE, format!("bytes={resume_from}-"));
        }
        let response = request.send().await.context("download speech model")?;
        let status = response.status();
        if !status.is_success() {
            bail!("speech model download failed with HTTP {status}");
        }
        let append = resume_from > 0 && status == reqwest::StatusCode::PARTIAL_CONTENT;
        let mut downloaded = if append { resume_from } else { 0 };
        let mut file = if append {
            tokio::fs::OpenOptions::new()
                .append(true)
                .open(&part)
                .await
                .context("open partial speech model")?
        } else {
            tokio::fs::File::create(&part)
                .await
                .context("create partial speech model")?
        };
        {
            let mut downloads = self.downloads.lock().await;
            if let Some(record) = downloads.active.get_mut(model.id) {
                record.downloaded = downloaded;
            }
        }

        let mut stream = response.bytes_stream();
        while let Some(chunk) = stream.next().await {
            let chunk = chunk.context("read speech model download")?;
            file.write_all(&chunk)
                .await
                .context("write speech model download")?;
            downloaded += chunk.len() as u64;
            if downloaded > model.size {
                bail!("speech model download is larger than the catalog size");
            }
            let mut downloads = self.downloads.lock().await;
            if let Some(record) = downloads.active.get_mut(model.id) {
                record.downloaded = downloaded;
            }
        }
        file.flush().await.context("flush speech model download")?;
        drop(file);
        if downloaded != model.size {
            bail!(
                "speech model download is incomplete: got {downloaded} of {} bytes",
                model.size
            );
        }

        {
            let mut downloads = self.downloads.lock().await;
            if let Some(record) = downloads.active.get_mut(model.id) {
                record.phase = DownloadPhase::Verifying;
            }
        }
        let part_for_hash = part.clone();
        let hash = tokio::task::spawn_blocking(move || sha256_file(&part_for_hash))
            .await
            .context("hash speech model")??;
        if hash != model.sha256 {
            tokio::fs::remove_file(&part).await.ok();
            bail!("speech model checksum mismatch");
        }
        if final_path.exists() {
            tokio::fs::remove_file(&final_path).await.ok();
        }
        tokio::fs::rename(&part, &final_path)
            .await
            .context("install speech model")?;
        tokio::fs::write(&verified_path, format!("{hash}\n"))
            .await
            .context("write speech model verification marker")?;

        let runtime = self.runtime.clone();
        let preload_model = model.clone();
        let preload_path = final_path.clone();
        tokio::spawn(async move {
            if let Err(error) = runtime.preload_model(&preload_model, preload_path).await {
                tracing::warn!(error = %error, "speech model prewarm failed");
            }
        });

        let selected_installed = self
            .selected_model_id()
            .await?
            .as_deref()
            .and_then(catalog::model)
            .map(|selected| self.installed(selected))
            .unwrap_or(false);
        if !selected_installed {
            self.db
                .set_server_setting(SELECTED_MODEL_KEY, model.id)
                .await?;
        }
        Ok(())
    }

    pub async fn cancel_download(&self, model_id: &str) -> Result<SpeechModelsResponse> {
        catalog::model(model_id).ok_or_else(|| anyhow!("unknown speech model"))?;
        let abort = {
            let mut downloads = self.downloads.lock().await;
            downloads
                .active
                .get_mut(model_id)
                .and_then(|record| record.abort.take())
        };
        if let Some(abort) = abort {
            abort.abort();
        }
        self.downloads.lock().await.active.remove(model_id);
        self.models().await
    }

    pub async fn select_model(&self, model_id: &str) -> Result<SpeechModelsResponse> {
        let model = catalog::model(model_id).ok_or_else(|| anyhow!("unknown speech model"))?;
        if !self.installed(model) {
            bail!("speech model is not installed");
        }
        self.db
            .set_server_setting(SELECTED_MODEL_KEY, model.id)
            .await?;
        self.models().await
    }

    pub async fn delete_model(&self, model_id: &str) -> Result<SpeechModelsResponse> {
        let model = catalog::model(model_id).ok_or_else(|| anyhow!("unknown speech model"))?;
        self.cancel_download(model_id).await?;
        self.runtime.unload_model(model_id).await;
        for path in [
            self.model_path(model),
            self.part_path(model),
            self.verified_path(model),
        ] {
            match tokio::fs::remove_file(&path).await {
                Ok(()) => {}
                Err(error) if error.kind() == std::io::ErrorKind::NotFound => {}
                Err(error) => return Err(error).context("delete speech model"),
            }
        }
        if self.selected_model_id().await?.as_deref() == Some(model_id) {
            self.db.set_server_setting(SELECTED_MODEL_KEY, "").await?;
        }
        self.models().await
    }

    pub async fn start_transcription(
        &self,
        requested: SpeechTranscriptionOptions,
    ) -> Result<Box<dyn SpeechStreamSession>> {
        let selected = self
            .selected_model_id()
            .await?
            .ok_or_else(|| anyhow!("no speech model selected"))?;
        let model = catalog::model(&selected).ok_or_else(|| anyhow!("unknown speech model"))?;
        if !self.installed(model) {
            bail!("no speech model is installed");
        }
        let settings = self.settings().await?;
        let mut options = requested;
        if options.language.is_none() && settings.language != "auto" {
            options.language = Some(settings.language.clone());
        }
        options.vocabulary = settings.custom_vocabulary.clone();
        options.remove_fillers = settings.remove_fillers;
        let path = self.model_path(model);
        if !model.supports_streaming {
            return Ok(Box::new(BatchSpeechStream::new(
                self.runtime.clone(),
                model.clone(),
                path,
                options,
            )));
        }
        let stream = self
            .runtime
            .start_stream(model, path.clone(), options.clone())
            .await?;
        if options.vocabulary.is_empty() {
            Ok(stream)
        } else {
            Ok(Box::new(BatchFinalSpeechStream::new(
                stream,
                self.runtime.clone(),
                model.clone(),
                path,
                options,
            )))
        }
    }
}

pub fn download_http_client() -> reqwest::Client {
    reqwest::Client::builder()
        .connect_timeout(std::time::Duration::from_secs(10))
        .read_timeout(std::time::Duration::from_secs(60))
        .build()
        .expect("speech download http client")
}

pub fn storage_root(config: &crate::config::Config) -> PathBuf {
    if let Some(path) = db::db_path_from_url(&config.db_url) {
        if let Some(parent) = path.parent() {
            return parent.join("speech-models");
        }
    }
    config.home_dir.join(".devinorium").join("speech-models")
}

pub fn sha256_file(path: &Path) -> std::io::Result<String> {
    use std::io::Read;

    let mut file = std::fs::File::open(path)?;
    let mut hasher = Sha256::new();
    let mut buffer = [0u8; 1024 * 128];
    loop {
        let read = file.read(&mut buffer)?;
        if read == 0 {
            break;
        }
        hasher.update(&buffer[..read]);
    }
    Ok(hex::encode(hasher.finalize()))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::speech::runtime::{SpeechStreamSession, SpeechStreamUpdate};
    use async_trait::async_trait;
    use axum::extract::State as AxumState;
    use axum::http::{HeaderMap, StatusCode};
    use axum::response::IntoResponse;
    use axum::routing::get;
    use axum::Router;
    use std::sync::atomic::{AtomicUsize, Ordering};
    use std::sync::Mutex as StdMutex;

    struct FakeRuntime {
        stream_count: AtomicUsize,
        batch_count: AtomicUsize,
        preload_count: AtomicUsize,
        options: StdMutex<Vec<SpeechTranscriptionOptions>>,
    }

    impl FakeRuntime {
        fn new() -> Self {
            Self {
                stream_count: AtomicUsize::new(0),
                batch_count: AtomicUsize::new(0),
                preload_count: AtomicUsize::new(0),
                options: StdMutex::new(Vec::new()),
            }
        }

        fn record_options(&self, options: &SpeechTranscriptionOptions) {
            self.options.lock().unwrap().push(options.clone());
        }
    }

    struct FakeStream;

    #[async_trait]
    impl SpeechStreamSession for FakeStream {
        async fn feed(&mut self, _samples: Vec<f32>) -> Result<SpeechStreamUpdate> {
            Ok(SpeechStreamUpdate {
                revision: 1,
                committed: String::new(),
                tentative: "hello".into(),
            })
        }

        async fn finish(&mut self) -> Result<String> {
            Ok("hello".into())
        }
    }

    #[async_trait]
    impl SpeechRuntime for FakeRuntime {
        async fn start_stream(
            &self,
            _model: &SpeechCatalogModel,
            _path: PathBuf,
            options: SpeechTranscriptionOptions,
        ) -> Result<Box<dyn SpeechStreamSession>> {
            self.stream_count.fetch_add(1, Ordering::SeqCst);
            self.record_options(&options);
            Ok(Box::new(FakeStream))
        }

        async fn transcribe_batch(
            &self,
            _model: &SpeechCatalogModel,
            _path: PathBuf,
            _samples: Vec<f32>,
            options: SpeechTranscriptionOptions,
        ) -> Result<String> {
            self.batch_count.fetch_add(1, Ordering::SeqCst);
            self.record_options(&options);
            Ok("batch".into())
        }

        async fn loaded_backend(&self, _model_id: &str) -> Option<String> {
            Some("cpu".into())
        }

        async fn preload_model(&self, _model: &SpeechCatalogModel, _path: PathBuf) -> Result<()> {
            self.preload_count.fetch_add(1, Ordering::SeqCst);
            Ok(())
        }

        async fn unload_model(&self, _model_id: &str) {}
    }

    fn test_config(dir: &Path) -> crate::config::Config {
        let mut config = crate::config::Config::load(&crate::config::RuntimeArgs {
            data_dir: Some(dir.join("server-data")),
            ..crate::config::RuntimeArgs::default()
        })
        .unwrap();
        config.db_url = format!("sqlite:{}?mode=rwc", dir.join("speech.db").display());
        config.home_dir = dir.to_path_buf();
        config
    }

    async fn test_service(dir: &Path, download_base: String) -> (SpeechService, Arc<FakeRuntime>) {
        let config = test_config(dir);
        let db = Db::connect(&config.db_url).await.unwrap();
        let runtime = Arc::new(FakeRuntime::new());
        let service = SpeechService::with_runtime_and_download_base(
            &config,
            db,
            reqwest::Client::new(),
            runtime.clone(),
            download_base,
        );
        (service, runtime)
    }

    fn install_model(service: &SpeechService, model: &SpeechCatalogModel) {
        let dir = service.root().join(model.id.replace('/', "__"));
        std::fs::create_dir_all(&dir).unwrap();
        let file = std::fs::File::create(dir.join(model.filename)).unwrap();
        file.set_len(model.size).unwrap();
        std::fs::write(dir.join(format!("{}.verified", model.filename)), "ok").unwrap();
    }

    async fn download_server(bytes: &'static [u8]) -> (String, Arc<StdMutex<Vec<String>>>) {
        #[derive(Clone)]
        struct DownloadState {
            bytes: &'static [u8],
            ranges: Arc<StdMutex<Vec<String>>>,
        }

        let ranges = Arc::new(StdMutex::new(Vec::new()));
        let server_state = DownloadState {
            bytes,
            ranges: ranges.clone(),
        };
        let app = Router::new()
            .route(
                "/test/model/resolve/rev/model.bin",
                get(
                    |AxumState(state): AxumState<DownloadState>, headers: HeaderMap| async move {
                        let range = headers
                            .get(reqwest::header::RANGE)
                            .and_then(|value| value.to_str().ok())
                            .unwrap_or("")
                            .to_string();
                        state.ranges.lock().unwrap().push(range.clone());
                        if let Some(start) = range
                            .strip_prefix("bytes=")
                            .and_then(|value| value.strip_suffix('-'))
                            .and_then(|value| value.parse::<usize>().ok())
                        {
                            (
                                StatusCode::PARTIAL_CONTENT,
                                state.bytes[start.min(state.bytes.len())..].to_vec(),
                            )
                                .into_response()
                        } else {
                            (StatusCode::OK, state.bytes.to_vec()).into_response()
                        }
                    },
                ),
            )
            .with_state(server_state);
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let port = listener.local_addr().unwrap().port();
        tokio::spawn(async move {
            axum::serve(listener, app.into_make_service())
                .await
                .unwrap();
        });
        (format!("http://127.0.0.1:{port}"), ranges)
    }

    #[tokio::test]
    async fn download_client_follows_model_host_redirects() {
        let app = Router::new()
            .route(
                "/redirect",
                get(|| async { axum::response::Redirect::temporary("/final") }),
            )
            .route("/final", get(|| async { "model" }));
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let port = listener.local_addr().unwrap().port();
        tokio::spawn(async move {
            axum::serve(listener, app.into_make_service())
                .await
                .unwrap();
        });

        let body = download_http_client()
            .get(format!("http://127.0.0.1:{port}/redirect"))
            .send()
            .await
            .unwrap()
            .text()
            .await
            .unwrap();

        assert_eq!(body, "model");
    }

    #[tokio::test]
    async fn download_resumes_partial_file_and_verifies_hash() {
        static BYTES: &[u8] = b"small speech model";
        let hash = {
            use sha2::Digest;
            hex::encode(sha2::Sha256::digest(BYTES))
        };
        let model = SpeechCatalogModel {
            id: "test/model",
            revision: "rev",
            name: "test",
            description: "test",
            filename: "model.bin",
            size: BYTES.len() as u64,
            sha256: Box::leak(hash.into_boxed_str()),
            license: "test",
            languages: &["en"],
            recommended: false,
            supports_streaming: true,
            supports_language_detection: false,
            supports_translation: false,
        };
        let dir = tempfile::tempdir().unwrap();
        let (base, ranges) = download_server(BYTES).await;
        let (service, runtime) = test_service(dir.path(), base).await;
        let model_dir = service.root().join("test__model");
        std::fs::create_dir_all(&model_dir).unwrap();
        std::fs::write(model_dir.join("model.bin.part"), &BYTES[..5]).unwrap();

        service.download_model_file(model.clone()).await.unwrap();

        assert_eq!(std::fs::read(model_dir.join("model.bin")).unwrap(), BYTES);
        assert!(model_dir.join("model.bin.verified").exists());
        assert_eq!(ranges.lock().unwrap().as_slice(), ["bytes=5-"]);
        assert_eq!(
            service
                .db
                .get_server_setting(SELECTED_MODEL_KEY)
                .await
                .unwrap()
                .as_deref(),
            Some(model.id)
        );
        tokio::time::sleep(std::time::Duration::from_millis(20)).await;
        assert!(runtime.preload_count.load(Ordering::SeqCst) >= 1);
    }

    #[tokio::test]
    async fn checksum_mismatch_removes_partial_download() {
        static BYTES: &[u8] = b"bad speech model";
        let model = SpeechCatalogModel {
            id: "test/model",
            revision: "rev",
            name: "test",
            description: "test",
            filename: "model.bin",
            size: BYTES.len() as u64,
            sha256: "0000000000000000000000000000000000000000000000000000000000000000",
            license: "test",
            languages: &["en"],
            recommended: false,
            supports_streaming: true,
            supports_language_detection: false,
            supports_translation: false,
        };
        let dir = tempfile::tempdir().unwrap();
        let (base, _) = download_server(BYTES).await;
        let (service, _) = test_service(dir.path(), base).await;
        std::fs::create_dir_all(service.root().join("test__model")).unwrap();

        let error = service.download_model_file(model).await.unwrap_err();

        assert!(error.to_string().contains("checksum mismatch"));
        assert!(!service.root().join("test__model/model.bin.part").exists());
    }

    #[tokio::test]
    async fn streaming_model_without_vocabulary_finishes_without_a_batch_pass() {
        let dir = tempfile::tempdir().unwrap();
        let (service, runtime) = test_service(dir.path(), "http://unused".into()).await;
        let model = catalog::model(catalog::QUICK_START_SPEECH_MODEL_ID).unwrap();
        install_model(&service, model);
        service.select_model(model.id).await.unwrap();

        let mut stream = service
            .start_transcription(SpeechTranscriptionOptions::default())
            .await
            .unwrap();
        stream.feed(vec![0.0]).await.unwrap();
        let finished = stream.finish().await.unwrap();

        assert_eq!(finished, "hello");
        assert_eq!(runtime.stream_count.load(Ordering::SeqCst), 1);
        assert_eq!(runtime.batch_count.load(Ordering::SeqCst), 0);
    }

    #[tokio::test]
    async fn non_streaming_model_uses_batch_transcription() {
        let dir = tempfile::tempdir().unwrap();
        let (service, runtime) = test_service(dir.path(), "http://unused".into()).await;
        let model = catalog::model("handy-computer/cohere-transcribe-2.0-nano-gguf").unwrap();
        install_model(&service, model);
        service.select_model(model.id).await.unwrap();

        let mut stream = service
            .start_transcription(SpeechTranscriptionOptions::default())
            .await
            .unwrap();
        stream.feed(vec![0.0]).await.unwrap();
        let finished = stream.finish().await.unwrap();

        assert_eq!(finished, "batch");
        assert_eq!(runtime.stream_count.load(Ordering::SeqCst), 0);
        assert_eq!(runtime.batch_count.load(Ordering::SeqCst), 1);
    }

    #[tokio::test]
    async fn custom_vocabulary_streams_partials_and_redecodes_the_final_recording() {
        let dir = tempfile::tempdir().unwrap();
        let (service, runtime) = test_service(dir.path(), "http://unused".into()).await;
        let model = catalog::model(catalog::QUICK_START_SPEECH_MODEL_ID).unwrap();
        install_model(&service, model);
        service.select_model(model.id).await.unwrap();
        service
            .save_settings(&SpeechSettings {
                language: "en".into(),
                remove_fillers: true,
                custom_vocabulary: vec!["Devinorium".into()],
                ..Default::default()
            })
            .await
            .unwrap();

        let mut stream = service
            .start_transcription(SpeechTranscriptionOptions::default())
            .await
            .unwrap();
        let update = stream.feed(vec![0.0]).await.unwrap();
        let finished = stream.finish().await.unwrap();

        assert_eq!(update.tentative, "hello");
        assert_eq!(finished, "batch");
        assert_eq!(runtime.stream_count.load(Ordering::SeqCst), 1);
        assert_eq!(runtime.batch_count.load(Ordering::SeqCst), 1);
        let options = runtime.options.lock().unwrap();
        let options = options.last().unwrap();
        assert_eq!(options.language.as_deref(), Some("en"));
        assert_eq!(options.vocabulary, ["Devinorium"]);
        assert!(options.remove_fillers);
    }

    #[tokio::test]
    async fn settings_are_trimmed_and_persisted() {
        let dir = tempfile::tempdir().unwrap();
        let (service, _) = test_service(dir.path(), "http://unused".into()).await;
        let saved = service
            .save_settings(&SpeechSettings {
                language: "  ".into(),
                remove_fillers: false,
                custom_vocabulary: vec![" Devinorium ".into(), " ".into()],
                llm_cleanup: true,
            })
            .await
            .unwrap();

        assert_eq!(saved.language, "auto");
        assert_eq!(saved.custom_vocabulary, ["Devinorium"]);
        let loaded = service.settings().await.unwrap();
        assert_eq!(loaded, saved);
    }

    #[test]
    fn sha256_file_hashes_bytes() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("sample.bin");
        std::fs::write(&path, b"abc").unwrap();
        assert_eq!(
            sha256_file(&path).unwrap(),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        );
    }

    #[test]
    fn storage_root_follows_database_sibling_data_dir() {
        let dir = tempfile::tempdir().unwrap();
        let mut config = test_config(dir.path());
        config.db_url = "sqlite:data/devinorium.db?mode=rwc".to_string();
        assert_eq!(storage_root(&config), PathBuf::from("data/speech-models"));
    }
}
