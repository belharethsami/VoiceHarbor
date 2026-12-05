import Foundation

/// Sherpa exports attach architecture information to the ONNX ModelProto.
/// Read the top-level metadata before passing an imported graph to the C API:
/// its native model loaders treat missing metadata as a fatal error.
enum SherpaPreflight {
    static func model(architecture: String, folder: URL) throws {
        let graph = try Data(contentsOf: folder.appendingPathComponent("model.onnx"), options: .alwaysMapped)
        var tag: [String: String] = [:]
        var message = ProtobufFields(bytes: graph, bounds: 0..<graph.count)
        while let field = try message.next() {
            guard field.number == 14, let range = field.payload else { continue }
            guard range.count <= 1 << 20 else { throw SherpaModelError("Unsupported model metadata size.") }
            var entry = ProtobufFields(bytes: graph, bounds: range)
            var key = "", value = ""
            while let part = try entry.next() {
                guard let body = part.payload else { continue }
                if part.number == 1 { key = String(decoding: graph[body], as: UTF8.self) }
                if part.number == 2 { value = String(decoding: graph[body], as: UTF8.self) }
            }
            if !key.isEmpty { tag[key] = value }
        }
        let invalid = SherpaModelError("This graph is missing compatible \(architecture) metadata. Choose a sherpa-onnx export for this architecture.")
        guard let rate = Int(tag["sample_rate"] ?? ""), (8000...192000).contains(rate),
              let speakers = Int(tag["n_speakers"] ?? ""), speakers >= 0, speakers <= 100_000 else { throw invalid }
        let numeric = ["version", "pad_id", "bos_id", "eos_id", "speaker_id", "add_blank", "num_emotions", "has_espeak", "use_eos_bos", "blank_id", "has_g2pw", "jieba", "max_token_len", "start_id", "end_id", "add_pad_after_end"]
        for key in numeric {
            if let value = tag[key], (Int32(value) ?? -1) < 0 { throw invalid }
        }
        switch architecture {
        case "vits":
            guard let comment = tag["comment"], !comment.isEmpty, !(tag["language"] ?? "").isEmpty else { throw invalid }
            if comment.lowercased().contains("melo"), (Int(tag["version"] ?? "") ?? 0) < 2 { throw invalid }
        case "matcha":
            guard tag["use_eos_bos"] != nil, tag["pad_id"] != nil else { throw invalid }
        case "kitten", "kokoro":
            guard let dims = tag["style_dim"]?.split(separator: ",") else { throw invalid }
            let shape = dims.compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            guard speakers > 0, shape.count == dims.count, shape.allSatisfy({ $0 > 0 && $0 <= 65536 }) else { throw invalid }
            if architecture == "kitten" {
                guard tag["model_type"] == "kitten-tts", shape.count == 2 else { throw invalid }
                if let priors = tag["speaker_speed_priors"], !priors.isEmpty {
                    let values = priors.split(separator: ",").compactMap { Float($0.trimmingCharacters(in: .whitespaces)) }
                    guard values.count == speakers, values.allSatisfy({ $0.isFinite && $0 > 0 }) else { throw invalid }
                }
            } else {
                guard shape.count == 3, shape[1] == 1 else { throw invalid }
            }
            let size = try folder.appendingPathComponent("voices.bin").resourceValues(forKeys: [.fileSizeKey]).fileSize
            let expected = shape.reduce(4 * speakers, *)
            guard size == expected else { throw SherpaModelError("The speaker table does not match this graph.") }
        default: throw SherpaModelError("Unsupported speech architecture.")
        }
    }

    static func supertonic(folder: URL) throws {
        struct Config: Decodable {
            struct Audio: Decodable { let sample_rate, base_chunk_size: Int32 }
            struct Latent: Decodable { let chunk_compress_factor, latent_dim: Int32 }
            let ae: Audio
            let ttl: Latent
        }
        let config = try JSONDecoder().decode(Config.self, from: Data(contentsOf: folder.appendingPathComponent("tts.json")))
        guard (8000...192000).contains(config.ae.sample_rate), (1...65536).contains(config.ae.base_chunk_size),
              (1...65536).contains(config.ttl.chunk_compress_factor), (1...65536).contains(config.ttl.latent_dim) else {
            throw SherpaModelError("Invalid Supertonic model configuration.")
        }
        let voices = try Data(contentsOf: folder.appendingPathComponent("voice.bin"), options: .alwaysMapped)
        guard voices.count >= 48 else { throw SherpaModelError("Invalid Supertonic voice table.") }
        let dims = voices.withUnsafeBytes { buffer in
            (0..<6).map { Int64(littleEndian: buffer.loadUnaligned(fromByteOffset: $0 * 8, as: Int64.self)) }
        }
        guard dims.allSatisfy({ (1...65536).contains($0) }), dims[0] == dims[3],
              48 + 4 * (dims[0] * dims[1] * dims[2] + dims[3] * dims[4] * dims[5]) == voices.count else {
            throw SherpaModelError("Invalid Supertonic speaker data.")
        }
        let index = try folder.appendingPathComponent("unicode_indexer.bin").resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard index >= 256, index % 4 == 0 else { throw SherpaModelError("Invalid Supertonic character table.") }
    }
}

private struct ProtobufFields {
    let bytes: Data
    let end: Int
    var position: Int

    init(bytes: Data, bounds: Range<Int>) {
        self.bytes = bytes
        position = bounds.lowerBound
        end = bounds.upperBound
    }
    private let invalid = SherpaModelError("Invalid ONNX file structure.")

    private mutating func varint() throws -> UInt64 {
        var result: UInt64 = 0
        for i in 0..<10 {
            guard position < end else { throw invalid }
            let byte = bytes[position]
            position += 1
            if i == 9 && byte > 1 { throw invalid }
            result |= UInt64(byte & 127) << (i * 7)
            if byte < 128 { return result }
        }
        throw invalid
    }

    mutating func next() throws -> (number: UInt64, payload: Range<Int>?)? {
        guard position < end else { return nil }
        let tag = try varint()
        guard tag >> 3 > 0 else { throw invalid }
        let n: UInt64
        switch tag & 7 {
        case 0: _ = try varint(); return (tag >> 3, nil)
        case 1: n = 8
        case 2: n = try varint()
        case 5: n = 4
        default: throw invalid
        }
        guard n <= UInt64(end - position) else { throw invalid }
        let start = position
        position += Int(n)
        return (tag >> 3, tag & 7 == 2 ? start..<position : nil)
    }
}
