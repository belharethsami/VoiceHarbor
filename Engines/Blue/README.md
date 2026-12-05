# BlueV3 adapter

The app calls `BlueEngine.render(text:language:directory:voice:)` from a worker task.
The result is a mono PCM16 WAV at 44.1 kHz. The Rust bridge loads the selected
voice style, phonemizes the text, releases the pronunciation model, and runs the
duration, text encoder, flow, and vocoder graphs on the CPU. The app and its other
speech engines link one copy of ONNX Runtime. The Blue library references
`OrtGetApiBase` at link time.

## Build

Install Xcode and Rust 1.90 or newer with the `aarch64-apple-ios` and
`aarch64-apple-ios-sim` targets. Run `Engines/Blue/build.sh` from the project.
The script verifies a pinned MamboTTS source archive, applies `mobile.patch`,
builds with the checked-in Cargo lockfile, and writes
`Engines/Blue/build/VoiceHarborBlue.xcframework`. The patch selects the upstream
CPU inference path and excludes the desktop GPU worker. No weights are compiled
into the library.

## Compatible bundles

Use BlueV3 v3.0.1 graphs with style JSON files from the same checkpoint.
The engine opens these paths relative to the installed pack:

- `onnx/{duration_predictor_style.onnx,text_encoder.onnx,vocoder.onnx,tts.json,vocab.json}`
- `onnx/vector_estimator.int8.onnx` or `onnx/vector_estimator.onnx`
- `voices/<voice>.json`
- `frontend/renikud/model.onnx` for Hebrew. The mobile pack uses the publisher's INT8 RenikudPlus model at this path.
- `frontend/polyg2p_data/` for English, German, Spanish, Italian, and Russian. The native front end checks the ten dictionary and pronunciation files declared by upstream.

The native pronunciation adapter supports `he`, `en`, `de`, `es`, `it`, and
`ru`. The Python distribution has an additional Yiddish front end. Support for
that front end would require a separate native adapter.

## Exercise the native engine

After the native framework bootstrap, run
`Engines/Blue/test-offline.sh /absolute/path/to/a/BlueV3-bundle` on an Apple
Silicon Mac. Use the multilingual pack with the Noa and Daniel voices. The test
synthesizes Hebrew and English through the Swift-to-Rust bridge in a process
denied network access, checks the WAV headers and amplitude, and checks that
invalid requests return errors.

[Upstream engine](https://github.com/maxmelichov/MamboTTS/tree/582d8203b4d6abf7bb1924e9af2b3be11df95a11) · [BlueV3 weights and terms](https://huggingface.co/notmax123/BlueV3-onnx) · [Hebrew pronunciation model](https://huggingface.co/notmax123/RenikudPlus)
