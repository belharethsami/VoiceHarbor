# VoiceHarbor

VoiceHarbor is an open-source iPhone and iPad app for downloading voice models and generating speech offline. Search Hugging Face, paste a public model or folder link, or open a JSON voice-pack manifest. The app shows the download size and links to the model publisher and license. Installed voices work after you quit and reopen the app without a connection.

## Try a voice

1. Open **Library** and download a pack. **BlueTTS v3** includes Hebrew pronunciation and 15 voice presets. **Kitten Nano** is a smaller English download.
2. Tap **Use voice**, enter a sentence, and tap **Generate speech**. Use **Play again** or **Share WAV** to listen or export.
3. To bring another voice, choose **Library → Add model → Browse Hugging Face**. Choose a result, check its format with **Add to library**, and tap **Download**. You can also paste an `owner/repository` identifier or a link to a specific model folder or revision.

Try Hebrew with `בוקר טוב. השמש זורחת והקפה מוכן.` An internet connection is needed to search and download. Speech generation runs on the device. Installed files live in Application Support and are excluded from device backups.

## Model compatibility

VoiceHarbor ships the inference engines in the app. A downloadable pack contains model weights, voice presets, configuration, and pronunciation data. People can publish compatible packs on their own Hugging Face repositories or HTTPS servers. Changing the catalog is optional. A new model architecture needs a compatible engine in an app release.

| Adapter | Compatible layouts | Included examples |
| --- | --- | --- |
| BlueTTS v3 | BlueV3 ONNX release bundle, matching voice JSONs, language frontends | Hebrew, English, German, Spanish, Italian and Russian with the v3.0.1 mobile pack |
| sherpa-onnx | Piper voice/config pairs with a compatible lexicon and supported ONNX exports for VITS, Kitten, Kokoro, Matcha and Supertonic with the auxiliary files their engines need | Kitten Nano English, MeloTTS Mandarin, Kokoro English and Mandarin, Supertonic 3 including Arabic and French |

The Blue mobile pack downloads approximately 549 MB and uses quantized pronunciation and speech models. Its native Hebrew frontend accepts unpointed text. The upstream Python release also supports Yiddish, which uses a separate frontend. VoiceHarbor's Blue adapter currently supports the six languages listed above.

For example, paste [this Piper Lessac folder](https://huggingface.co/rhasspy/piper-voices/tree/main/en/en_US/lessac/medium) to import a US English voice from outside the built-in selection. Other raw Piper languages need a matching pronunciation lexicon. The [adapter guide](Engines/Sherpa/README.md) describes each export layout.

The Hub's search includes architectures beyond the ones in this table. VoiceHarbor inspects the file layout when adding a result. For repositories with several exports, paste the link to the folder containing the desired export. Some matching architectures also require a specific tokenizer, speaker table, or phonemizer. A `.safetensors`, `.gguf`, or `.onnx` extension alone cannot determine how to synthesize speech. A manifest can describe an existing adapter's inputs. It cannot install a new runtime or execute publisher scripts.

### Publish a voice pack

Host a `voiceharbor.json` file at the root of a repository or alongside an export. VoiceHarbor can also import another HTTPS manifest URL or a JSON file in Files. The repository includes working manifests for [BlueTTS](Library/Resources/BlueCatalog.json) and [sherpa-onnx](Engines/Sherpa/Catalog.json).

| Field | Meaning |
| --- | --- |
| `id`, `title` | Unique lowercase slug and display name |
| `engine`, `languages` | Compiled adapter (`blue` or `sherpa`) and supported language codes |
| `sourceURL`, `licenseURL` | Publisher and license information over HTTPS |
| `files` | Each entry provides its relative install `path`, pinned HTTPS `url`, `bytes`, and lowercase `sha256` |
| `options` | Adapter settings, including the sherpa `architecture` and an optional numeric `speaker` |

Use a revision-pinned download URL and retain the model publisher's notices. The installer verifies file sizes and checksums before making a pack available. Hub discovery pins the selected commit and uses Hub LFS SHA-256 or Git blob digests. An interrupted download can reuse files it has already verified. The library's trash button removes a downloaded pack.

## Build on a Mac

Use Xcode with an iOS 17 or newer SDK, an Apple Silicon Mac for simulator builds, XcodeGen, and Rust installed through rustup. From the repository root:

```sh
bash scripts/bootstrap.sh
open VoiceHarbor.xcodeproj
```

Select the **VoiceHarbor** scheme and run it on an iPhone simulator. For a physical iPhone, select your development team under **Signing & Capabilities**, select your connected device, and run from Xcode. The bootstrap script fetches pinned, checksummed native dependencies and compiles the Blue adapter for iPhone and Apple Silicon Simulator. Model weights download separately through the app.

Run the tests with **Product → Test** in Xcode. The [simulator workflow](.github/workflows/ios.yml) exercises model import, installation, synthesis and offline relaunch. It collects WAV files from the app's simulator container and checks their duration and signal levels.

## Privacy and licenses

Text and generated audio stay on the device during synthesis. Searching the Hub sends the search terms to Hugging Face. Downloading contacts the hosts listed in the pack. Sharing a WAV uses the destination you select in the iOS share sheet.

VoiceHarbor's own code is [MIT licensed](LICENSE). Each engine and model has its own terms. The Blue runtime uses [MamboTTS](https://github.com/maxmelichov/MamboTTS) with [third-party notices](Engines/Blue/BlueAcknowledgements.txt). The second adapter uses [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) and [ONNX Runtime](https://github.com/microsoft/onnxruntime). The Blue model and voice licenses are documented in the [publisher's model bundle](https://huggingface.co/notmax123/BlueV3-onnx/blob/e9fbcd90b01e0f265c176ce00533bb14fc329944/LICENSES.md).

The app is distributed as source through this repository. An App Store release is pending.
