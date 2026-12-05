import Foundation

/// Adapts an ordinary Piper VITS graph to sherpa's metadata/token convention.
/// The verified original stays intact. APFS can clone the graph before the
/// small metadata fields are appended to the ONNX ModelProto.
enum PiperImport {
    private struct Voice: Decodable {
        struct Audio: Decodable { let sample_rate: Int }
        struct Espeak: Decodable { let voice: String }
        let audio: Audio
        let espeak: Espeak
        let num_speakers: Int
        let phoneme_type: String
        let phoneme_id_map: [String: [Int]]
    }

    static func prepare(source: URL, destination: URL, options: [String: String]) throws {
        let root = source.resolvingSymlinksInPath().standardizedFileURL
        func file(_ name: String) throws -> URL {
            let url = root.appendingPathComponent(name).resolvingSymlinksInPath().standardizedFileURL
            guard url.deletingLastPathComponent().path == root.path,
                  try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                throw SherpaModelError("Missing Piper voice component: \(name).")
            }
            return url
        }
        let configURL = try file("piper.onnx.json")
        guard (try configURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 8 * 1024 * 1024 else {
            throw SherpaModelError("Unexpected Piper configuration size.")
        }
        let voice = try JSONDecoder().decode(Voice.self, from: Data(contentsOf: configURL))
        guard voice.phoneme_type == "espeak", (8000...192000).contains(voice.audio.sample_rate),
              (1...100000).contains(voice.num_speakers), !voice.espeak.voice.isEmpty,
              !voice.phoneme_id_map.isEmpty else {
            throw SherpaModelError("This adapter supports eSpeak-based Piper VITS voices with a compatible pronunciation lexicon.")
        }
        if options["addEnglishLexicon"] == "true" && !["en-us", "en"].contains(voice.espeak.voice.lowercased()) {
            throw SherpaModelError("This Piper voice requires a lexicon matching \(voice.espeak.voice).")
        }
        var tokens = ""
        let invalid = SherpaModelError("This Piper voice uses an unsupported phoneme mapping.")
        for symbol in voice.phoneme_id_map.keys.sorted() {
            guard let ids = voice.phoneme_id_map[symbol], ids.count == 1, let id = ids.first, (0...1_000_000).contains(id),
                  !symbol.isEmpty, !symbol.contains("\n"), !symbol.contains("\r") else { throw invalid }
            tokens += "\(symbol) \(id)\n"
        }
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: false)
        let graph = destination.appendingPathComponent("model.onnx")
        try fm.copyItem(at: file("piper.onnx"), to: graph)
        let handle = try FileHandle(forWritingTo: graph)
        defer { try? handle.close() }
        try handle.seekToEnd()
        let metadata = [
            "model_type": "vits", "comment": "piper", "language": voice.espeak.voice,
            "voice": voice.espeak.voice, "has_espeak": "1",
            "sample_rate": String(voice.audio.sample_rate), "n_speakers": String(voice.num_speakers),
        ]
        for key in metadata.keys.sorted() {
            let entry = field(1, Data(key.utf8)) + field(2, Data(metadata[key]!.utf8))
            try handle.write(contentsOf: field(14, entry))
        }
        try tokens.write(to: destination.appendingPathComponent("tokens.txt"), atomically: false, encoding: .utf8)
        try fm.copyItem(at: file("lexicon.txt"), to: destination.appendingPathComponent("lexicon.txt"))
        var updated = options
        updated["architecture"] = "vits"
        try JSONEncoder().encode(updated).write(to: destination.appendingPathComponent("voice-options.json"))
    }

    private static func field(_ number: UInt8, _ payload: Data) -> Data {
        var result = Data([number << 3 | 2])
        var remaining = payload.count
        while remaining >= 128 {
            result.append(UInt8(remaining & 127) | 128)
            remaining >>= 7
        }
        result.append(UInt8(remaining))
        result.append(payload)
        return result
    }
}
