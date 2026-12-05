import Foundation

enum VoiceEngine: String, Codable {
    case blue, sherpa

    var label: String { self == .blue ? "BlueTTS v3" : "sherpa-onnx" }
}

struct VoiceAsset: Codable, Hashable {
    let path: String
    let url: URL
    var sha256: String?
    var gitBlobSHA1: String? = nil
    let bytes: Int64

    var hasDigest: Bool {
        if let sha256 { return sha256.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil }
        return gitBlobSHA1?.range(of: #"^[a-f0-9]{40}$"#, options: .regularExpression) != nil && bytes <= 32_000_000
    }
}

struct VoicePack: Codable, Identifiable {
    let id: String
    let title: String
    let engine: VoiceEngine
    let languages: [String]
    let sourceURL: URL
    let licenseURL: URL
    let files: [VoiceAsset]
    var options: [String: String]?
    var totalBytes: Int64 { files.reduce(0) { $0 + $1.bytes } }
    var sizeLabel: String { ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file) }

    static func decode(_ data: Data) throws -> [Self] {
        guard data.count <= 4_000_000 else { throw VoiceError("The voice manifest is too large.") }
        let decoder = JSONDecoder()
        let packs: [Self]
        if let list = try? decoder.decode([Self].self, from: data) {
            packs = list
        } else {
            packs = [try decoder.decode(Self.self, from: data)]
        }
        guard !packs.isEmpty, Set(packs.map(\.id)).count == packs.count else {
            throw VoiceError("Each voice pack needs a unique identifier.")
        }
        for pack in packs { try pack.validate() }
        return packs
    }

    func validate() throws {
        guard id.range(of: #"^[a-z0-9][a-z0-9-]{0,79}$"#, options: .regularExpression) != nil,
              !title.isEmpty, title.count < 160, !languages.isEmpty, languages.count <= 128,
              languages.allSatisfy({ !$0.isEmpty && $0.count <= 40 }),
              Self.isWebURL(sourceURL), Self.isWebURL(licenseURL),
              (1...4096).contains(files.count) else { throw VoiceError("Invalid voice pack details.") }
        var paths = Set<String>()
        var total: Int64 = 0
        for file in files {
            let parts = file.path.split(separator: "/", omittingEmptySubsequences: false)
            guard !parts.isEmpty, file.path.count <= 512,
                  parts.allSatisfy({ $0.range(of: #"^[A-Za-z0-9_-][A-Za-z0-9_.+-]*$"#, options: .regularExpression) != nil }),
                  file.path.lowercased() != "voice-options.json",
                  file.path.lowercased() != "installed.json",
                  Self.isWebURL(file.url), file.bytes >= 0, file.bytes <= 12_000_000_000,
                  file.hasDigest,
                  paths.insert(file.path.lowercased()).inserted else {
                throw VoiceError("Invalid file in voice pack: \(file.path.prefix(80)).")
            }
            total += file.bytes
            guard total <= 24_000_000_000 else { throw VoiceError("This pack is too large for the iOS installer.") }
        }
        switch engine {
        case .blue:
            let required: Set<String> = ["onnx/tts.json", "onnx/vocab.json", "onnx/text_encoder.onnx",
                                         "onnx/vocoder.onnx", "onnx/duration_predictor_style.onnx"]
            guard required.isSubset(of: paths),
                  !paths.isDisjoint(with: ["onnx/vector_estimator.onnx","onnx/vector_estimator.int8.onnx"]),
                  files.contains(where: { $0.path.hasPrefix("voices/") && $0.path.hasSuffix(".json") }) else {
                throw VoiceError("The BlueTTS pack needs a v3 engine bundle and a voice preset.")
            }
        case .sherpa:
            let requirements: [String: Set<String>] = [
                "supertonic": ["tts.json","duration.onnx","encoder.onnx","estimator.onnx","vocoder.onnx","unicode_indexer.bin","voice.bin"],
                "piper": ["piper.onnx","piper.onnx.json","lexicon.txt"],
                "vits": ["model.onnx","tokens.txt"], "matcha": ["model.onnx","vocoder.onnx","tokens.txt"],
                "kitten": ["model.onnx","tokens.txt","voices.bin"], "kokoro": ["model.onnx","tokens.txt","voices.bin"]
            ]
            guard let arch = options?["architecture"], let needed = requirements[arch], needed.isSubset(of: paths) else {
                throw VoiceError("The manifest needs a supported architecture and its required model files.")
            }
            if arch != "supertonic" {
                let names = (options?["lexicons"] ?? "lexicon.txt").components(separatedBy: ",")
                let allowed: Set<String> = ["lexicon.txt","lexicon-en.txt","lexicon-zh.txt"]
                guard (1...2).contains(names.count), Set(names).isSubset(of: allowed), Set(names).isSubset(of: paths) else {
                    throw VoiceError("This voice pack needs its matching pronunciation lexicon.")
                }
            }
        }
        for path in paths {
            let components = path.split(separator: "/")
            for i in 1..<components.count where paths.contains(components.prefix(i).joined(separator: "/")) {
                throw VoiceError("A voice pack uses the same path for a file and a folder.")
            }
        }
    }

    static func checkNetworkAvailable() throws {
        #if DEBUG
        if ProcessInfo.processInfo.environment["VOICEHARBOR_TEST_OFFLINE"] == "1" {
            throw VoiceError("Networking is disabled in this test.")
        }
        #endif
    }

    static func isWebURL(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host != nil && url.user == nil && url.password == nil
    }
}

struct VoiceError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
