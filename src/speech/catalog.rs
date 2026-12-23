use serde::Serialize;

#[derive(Debug, Clone, Serialize, PartialEq, Eq)]
pub struct SpeechCatalogModel {
    pub id: &'static str,
    pub revision: &'static str,
    pub name: &'static str,
    pub description: &'static str,
    pub filename: &'static str,
    pub size: u64,
    pub sha256: &'static str,
    pub license: &'static str,
    pub languages: &'static [&'static str],
    pub recommended: bool,
    pub supports_streaming: bool,
    pub supports_language_detection: bool,
    pub supports_translation: bool,
}

pub const DEFAULT_SPEECH_MODEL_ID: &str = "handy-computer/parakeet-unified-en-0.6b-gguf";
pub const QUICK_START_SPEECH_MODEL_ID: &str = "handy-computer/moonshine-streaming-tiny-gguf";

pub const SPEECH_MODELS: &[SpeechCatalogModel] = &[
    SpeechCatalogModel {
        id: "handy-computer/parakeet-unified-en-0.6b-gguf",
        revision: "7e948f21b7bdbac698d3318db9d350f1096f3b6c",
        name: "Parakeet Unified English 0.6B",
        description: "Best all-around choice for English dictation",
        filename: "parakeet-unified-en-0.6b-Q8_0.gguf",
        size: 731_357_568,
        sha256: "4b50b6dd862bf6e346929aaf4f5eaacec003bfa3f56462d6c874b41ef2f38795",
        license: "NVIDIA Open Model License",
        languages: &["en"],
        recommended: true,
        supports_streaming: true,
        supports_language_detection: false,
        supports_translation: false,
    },
    SpeechCatalogModel {
        id: "handy-computer/cohere-transcribe-2.0-nano-gguf",
        revision: "e964315c3683c5c767418452ccce0819f455ac11",
        name: "Cohere Transcribe 2 Nano",
        description: "Fast, accurate dictation in 14 languages",
        filename: "cohere-transcribe-2.0-nano-Q8_0.gguf",
        size: 527_797_280,
        sha256: "2afb16bce03e75f2c25aefc3dbc0eaba8734a98a6ddb3bba50147d6b6fcbcd89",
        license: "Apache 2.0",
        languages: &[
            "en", "fr", "de", "it", "es", "pt", "el", "nl", "pl", "zh", "ja", "ko", "vi", "ar",
        ],
        recommended: false,
        supports_streaming: false,
        supports_language_detection: true,
        supports_translation: false,
    },
    SpeechCatalogModel {
        id: "handy-computer/moonshine-streaming-tiny-gguf",
        revision: "85ddff612fa3a2cf40b2f745abcfa90ef82f293b",
        name: "Moonshine Streaming Tiny",
        description: "Small and fast English streaming model",
        filename: "moonshine-streaming-tiny-Q8_0.gguf",
        size: 50_462_816,
        sha256: "930e4622ad3a24158b91406c30c977fa6a26b34cb32d6ac3e57cfb23383a869e",
        license: "MIT",
        languages: &["en"],
        recommended: false,
        supports_streaming: true,
        supports_language_detection: false,
        supports_translation: false,
    },
];

pub fn model(id: &str) -> Option<&'static SpeechCatalogModel> {
    SPEECH_MODELS.iter().find(|model| model.id == id)
}

pub fn download_url(model: &SpeechCatalogModel) -> String {
    format!(
        "https://huggingface.co/{}/resolve/{}/{}",
        model.id, model.revision, model.filename
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn catalog_entries_are_consistent() {
        assert!(model(DEFAULT_SPEECH_MODEL_ID).is_some());
        assert!(model(QUICK_START_SPEECH_MODEL_ID).is_some());
        for entry in SPEECH_MODELS {
            assert!(entry.id.starts_with("handy-computer/"));
            assert_eq!(entry.revision.len(), 40);
            assert!(entry.filename.ends_with(".gguf"));
            assert!(entry.size > 0);
            assert_eq!(entry.sha256.len(), 64);
            assert!(!entry.languages.is_empty());
        }
    }

    #[test]
    fn download_url_pins_the_revision() {
        let entry = model(DEFAULT_SPEECH_MODEL_ID).unwrap();
        let url = download_url(entry);
        assert!(url.contains("/resolve/7e948f21b7bdbac698d3318db9d350f1096f3b6c/"));
        assert!(url.ends_with(entry.filename));
    }
}
