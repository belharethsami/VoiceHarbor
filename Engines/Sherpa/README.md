# Downloadable speech models

The compiled adapter runs on CPU with sherpa-onnx 2.0.3 and ONNX Runtime 1.28.2. Download the checked frameworks with `bash Engines/Sherpa/fetch-runtime.sh ios`. Both the arm64 iPhone and simulator slices are included. Model weights are fetched separately. Each catalog entry includes its license, immutable file references, byte counts and cryptographic hashes.

## Model layouts

Paste a Hugging Face repository or folder containing a supported export. The app identifies the architecture and maps the required data to the engine's local filenames. It can also read packs supplied by manifest.

| Architecture | Compatible export |
| --- | --- |
| Supertonic | Sherpa export with duration predictor, text encoder, vector estimator, vocoder, `tts.json`, `unicode_indexer.bin` and `voice.bin`. Supports quantized graphs named `*.int8.onnx`. |
| Piper | One eSpeak-based Piper `.onnx` and its matching `.onnx.json`. US English voices can use the pinned English lexicon. Other voices require their own matching `lexicon.txt`. The app derives the token table and Sherpa metadata in temporary storage. |
| VITS and MeloTTS | Sherpa VITS graph with model metadata, `tokens.txt` and a matching pronunciation lexicon. |
| Matcha | Sherpa Matcha acoustic model, a compatible vocoder in the selected folder, `tokens.txt` and pronunciation lexicon. |
| Kokoro | Sherpa graph with `voices.bin`, `tokens.txt` and matching lexicons. The catalog includes the English and Chinese lexicons. |
| Kitten | Sherpa graph with `voices.bin`, `tokens.txt` and matching English lexicon. |

Select the folder containing the model files. A model with many subfolders can contain different voices or incompatible exports. Voice tables shared by multiple architectures require an identifying repository/folder name or an explicit manifest. The adapter uses lexicons for word-to-pronunciation lookup, so words missing from a lexicon may be skipped or pronounced differently. The supported languages depend on both the weights and the installed text frontend. The Supertonic 3 catalog entry uses the model's own multilingual text frontend.

## Runtime and model terms

The bundled runtime notices are in `SherpaAcknowledgements.txt`. The model publisher's terms apply to each download. For Supertonic 3 the upstream weights use OpenRAIL-M. The conversion repository's MIT code license covers the code. The Kitten, Kokoro and MeloTTS catalog entries link to their respective model distributions.
