import Foundation
import SherpaOnnxC

enum SherpaEngine {
    static func render(text: String, language: String, directory: URL) throws -> Data {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw SherpaModelError("Enter some text to speak.") }
        let options = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: directory.appendingPathComponent("voice-options.json")))
        if options["architecture"] == "piper" {
            let prepared = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            defer { try? FileManager.default.removeItem(at: prepared) }
            try PiperImport.prepare(source: directory, destination: prepared, options: options)
            return try render(text: text, language: language, directory: prepared)
        }
        let strings = SherpaStrings()
        // Keep C strings alive throughout model creation and generation.
        defer { withExtendedLifetime(strings) {} }
        let folder = directory.resolvingSymlinksInPath().standardizedFileURL
        func path(_ name: String) throws -> String {
            let url = folder.appendingPathComponent(name).resolvingSymlinksInPath().standardizedFileURL
            guard url.deletingLastPathComponent().path == folder.path,
                  try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]).isRegularFile == true,
                  (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) > 0 else {
                throw SherpaModelError("Missing model file: \(name).")
            }
            return url.path
        }
        func file(_ name: String) throws -> UnsafePointer<CChar> { strings.copy(try path(name)) }
        var config = SherpaOnnxOfflineTtsConfig()
        config.model.num_threads = 2
        config.model.provider = strings.copy("cpu")
        config.max_num_sentences = 1
        config.silence_scale = 0.2
        guard let architecture = options["architecture"] else { throw SherpaModelError("The pack does not specify a speech architecture.") }
        if architecture == "supertonic" {
            try SherpaPreflight.supertonic(folder: folder)
            config.model.supertonic.duration_predictor = try file("duration.onnx")
            config.model.supertonic.text_encoder = try file("encoder.onnx")
            config.model.supertonic.vector_estimator = try file("estimator.onnx")
            config.model.supertonic.vocoder = try file("vocoder.onnx")
            config.model.supertonic.tts_json = try file("tts.json")
            config.model.supertonic.unicode_indexer = try file("unicode_indexer.bin")
            config.model.supertonic.voice_style = try file("voice.bin")
        } else {
            let model = try file("model.onnx")
            let tokens = try file("tokens.txt")
            let names = (options["lexicons"] ?? "lexicon.txt").components(separatedBy: ",")
            let allowed: Set<String> = ["lexicon.txt", "lexicon-en.txt", "lexicon-zh.txt"]
            guard (1...2).contains(names.count), names.allSatisfy(allowed.contains) else {
                throw SherpaModelError("Invalid pronunciation lexicon selection.")
            }
            let lexicon = strings.copy(try names.map(path).joined(separator: ","))
            try SherpaPreflight.model(architecture: architecture, folder: folder)
            switch architecture {
            case "vits":
                config.model.vits.model = model
                config.model.vits.tokens = tokens
                config.model.vits.lexicon = lexicon
                config.model.vits.noise_scale = 0.667
                config.model.vits.noise_scale_w = 0.8
                config.model.vits.length_scale = 1
            case "kitten":
                config.model.kitten.model = model
                config.model.kitten.tokens = tokens
                config.model.kitten.lexicon = lexicon
                config.model.kitten.voices = try file("voices.bin")
                config.model.kitten.length_scale = 1
            case "kokoro":
                config.model.kokoro.model = model
                config.model.kokoro.tokens = tokens
                config.model.kokoro.lexicon = lexicon
                config.model.kokoro.voices = try file("voices.bin")
                config.model.kokoro.length_scale = 1
            case "matcha":
                config.model.matcha.acoustic_model = model
                config.model.matcha.vocoder = try file("vocoder.onnx")
                config.model.matcha.tokens = tokens
                config.model.matcha.lexicon = lexicon
                config.model.matcha.noise_scale = 0.667
                config.model.matcha.length_scale = 1
            default: throw SherpaModelError("This pack requests an unsupported architecture.")
            }
        }
        guard let engine = SherpaOnnxCreateOfflineTts(&config) else { throw SherpaModelError("The speech engine could not load this model.") }
        defer { SherpaOnnxDestroyOfflineTts(engine) }
        let speaker = Int32(options["speaker"] ?? "0")
        guard let speaker, speaker >= 0, speaker < max(1, SherpaOnnxOfflineTtsNumSpeakers(engine)) else {
            throw SherpaModelError("This voice does not contain that speaker.")
        }
        var generation = SherpaOnnxGenerationConfig()
        generation.speed = 1
        generation.sid = speaker
        generation.silence_scale = 0.2
        generation.num_steps = 8
        let code = String(language.split(separator: "-").first ?? "").lowercased()
        let json = try JSONEncoder().encode(["lang": code])
        generation.extra = strings.copy(String(decoding: json, as: UTF8.self))
        guard let audio = SherpaOnnxOfflineTtsGenerateWithConfig(engine, text, &generation, nil, nil) else {
            throw SherpaModelError("This voice could not generate speech for the input.")
        }
        defer { SherpaOnnxDestroyOfflineTtsGeneratedAudio(audio) }
        guard audio.pointee.n > 0, audio.pointee.sample_rate > 0, let samples = audio.pointee.samples else {
            throw SherpaModelError("The voice returned empty audio. Check the text language.")
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: tmp) }
        guard SherpaOnnxWriteWave(samples, audio.pointee.n, audio.pointee.sample_rate, tmp.path) == 1 else {
            throw SherpaModelError("Could not create the audio file.")
        }
        return try Data(contentsOf: tmp)
    }
}

private final class SherpaStrings {
    private var storage: [UnsafeMutablePointer<CChar>] = []
    func copy(_ value: String) -> UnsafePointer<CChar> {
        let bytes = Array(value.utf8CString)
        let p = UnsafeMutablePointer<CChar>.allocate(capacity: bytes.count)
        p.initialize(from: bytes, count: bytes.count)
        storage.append(p)
        return UnsafePointer(p)
    }
    deinit { storage.forEach { $0.deallocate() } }
}
