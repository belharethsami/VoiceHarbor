import CryptoKit
import Foundation

struct HubSelection {
    let repo: String
    let revision: String
    let folder: String

    init?(_ url: URL) throws {
        guard url.host?.lowercased() == "huggingface.co" else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        guard parts.count >= 2, !["datasets", "spaces", "api"].contains(parts[0]) else {
            throw VoiceError("Choose a Hugging Face model repository or model folder.")
        }
        if parts.count > 2 && !["tree", "resolve", "blob"].contains(parts[2]) { return nil }
        if parts.count > 3 && parts.last?.lowercased().hasSuffix(".json") == true { return nil }
        guard parts.count == 2 || parts.count >= 4 else { throw VoiceError("Incomplete Hugging Face link.") }
        repo = parts.prefix(2).joined(separator: "/")
        revision = parts.count > 3 ? parts[3] : "main"
        var selection = Array(parts.dropFirst(4))
        if parts.count > 2, parts[2] != "tree", !selection.isEmpty { selection.removeLast() }
        folder = selection.joined(separator: "/")
    }
}

enum RemoteModels {
    struct HubFile: Decodable {
        struct LFS: Decodable { let sha256: String }
        let rfilename: String
        let size: Int64?
        let blobId: String?
        let lfs: LFS?
    }
    struct HubInfo: Decodable {
        let sha: String
        let siblings: [HubFile]
        let tags: [String]?
    }

    static func read(_ input: String) async throws -> [VoicePack] {
        var link = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if !link.contains("://"), link.range(of: #"^[\w.-]+/[\w.-]+$"#, options: .regularExpression) != nil {
            link = "https://huggingface.co/" + link
        }
        guard var url = URL(string: link), VoicePack.isWebURL(url) else {
            throw VoiceError("Enter a Hugging Face model link, owner/repository, or an HTTPS manifest URL.")
        }
        if let selected = try HubSelection(url) { return try await discover(selected) }
        if url.host == "huggingface.co", url.path.contains("/blob/") {
            url = URL(string: url.absoluteString.replacingOccurrences(of: "/blob/", with: "/resolve/")) ?? url
        }
        let data = try await metadata(url, limit: 4_000_000)
        return try VoicePack.decode(data)
    }

    static func metadata(_ url: URL, limit: Int) async throws -> Data {
        try VoicePack.checkNetworkAvailable()
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let (stream, response) = try await session.bytes(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let dest = http.url, VoicePack.isWebURL(dest) else {
            throw VoiceError("Could not open the public model or manifest (HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)).")
        }
        guard response.expectedContentLength <= limit else { throw VoiceError("Manifest exceeds its size limit.") }
        var data = Data()
        for try await byte in stream {
            guard data.count < limit else { throw VoiceError("Manifest exceeds its size limit.") }
            data.append(byte)
        }
        return data
    }

    static func discover(_ selection: HubSelection) async throws -> [VoicePack] {
        let base = URL(string: "https://huggingface.co")!
        let endpoint = base.appendingPathComponent("api/models/\(selection.repo)/revision/\(selection.revision)")
            .appending(queryItems: [URLQueryItem(name: "blobs", value: "true")])
        let info = try JSONDecoder().decode(HubInfo.self, from: await metadata(endpoint, limit: 8_000_000))
        let prefix = selection.folder.isEmpty ? "" : selection.folder + "/"
        let entries = info.siblings.filter { $0.rfilename.hasPrefix(prefix) }
        let names = entries.map { String($0.rfilename.dropFirst(prefix.count)) }
        let repo = base.appendingPathComponent(selection.repo)
        let raw = repo.appendingPathComponent("resolve/\(info.sha)")
        if names.contains("voiceharbor.json") {
            let url = raw.appendingPathComponent(prefix + "voiceharbor.json")
            let packs = try VoicePack.decode(try await metadata(url, limit: 4_000_000))
            return packs
        }
        let paths: [String: String]
        let engine: VoiceEngine
        let options: [String: String]
        var languages: [String]
        let estimator = names.contains("onnx/vector_estimator.int8.onnx") ? "onnx/vector_estimator.int8.onnx" : "onnx/vector_estimator.onnx"
        if names.contains(estimator), names.contains("onnx/duration_predictor_style.onnx") {
            engine = .blue
            options = [:]
            let required = ["onnx/text_encoder.onnx", "onnx/duration_predictor_style.onnx", estimator,
                            "onnx/vocoder.onnx", "onnx/tts.json", "onnx/vocab.json"]
            let voiceFiles = names.filter { $0.hasPrefix("voices/") && $0.hasSuffix(".json") && $0.split(separator: "/").count == 2 }
            guard required.allSatisfy(names.contains), !voiceFiles.isEmpty else { throw VoiceError("This BlueTTS pack is missing graphs, configuration, or voice styles.") }
            let frontend = names.filter { $0 == "frontend/renikud/model.onnx" || $0.hasPrefix("frontend/polyg2p_data/") }
            languages = names.contains("frontend/renikud/model.onnx") ? ["he"] : []
            let lexicons = ["en.lex","en-large.g2p","en.g2p","de.lex","it.lex","ru_accents.lex",
                            "ru_homographs.lex","ru_suffix.lex","ru_yo.lex","ru_yo_homographs.lex"]
            if lexicons.allSatisfy({ names.contains("frontend/polyg2p_data/" + $0) }) { languages += ["en","de","es","it","ru"] }
            guard !languages.isEmpty else { throw VoiceError("This repository has no supported pronunciation model.") }
            paths = Dictionary(uniqueKeysWithValues: (required + voiceFiles + frontend).map { ($0, $0) })
        } else {
            engine = .sherpa
            let layout = try SherpaLayout.detect(files: names, hint: selection.repo + "/" + selection.folder)
            paths = layout.paths
            options = layout.options
            let known = Set(Locale.LanguageCode.isoLanguageCodes.map(\.identifier))
            languages = (info.tags ?? []).filter(known.contains)
            if languages.isEmpty { languages = ["und"] }
        }
        var assets = try zip(names, entries).compactMap { name, entry -> VoiceAsset? in
            guard let local = paths[name] else { return nil }
            guard let bytes = entry.size else { throw VoiceError("The Hub did not return a size for \(name).") }
            return VoiceAsset(path: local, url: raw.appendingPathComponent(entry.rfilename), sha256: entry.lfs?.sha256,
                              gitBlobSHA1: entry.lfs == nil ? entry.blobId : nil, bytes: bytes)
        }.sorted { $0.path < $1.path }
        if options["addEnglishLexicon"] == "true" {
            assets.append(VoiceAsset(path: "lexicon.txt",
                url: URL(string: "https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/lexicon-en-us.txt")!,
                sha256: "8b67ae549a465eee78f92ecb74644ad90c3c58ce65f19c68baf85878a10ef73a", bytes: 6_305_773))
        }
        let identity = "\(selection.repo)/\(selection.folder)@\(info.sha)"
        let key = SHA256.hash(data: Data(identity.utf8)).prefix(10).map { String(format:"%02x",$0) }.joined()
        let title = selection.folder.isEmpty ? selection.repo : selection.repo + " / " + selection.folder
        let licensePath = ["LICENSES.md", "LICENSE", "LICENSE.md", "LICENSE.txt", "MODEL_CARD", "README.md"]
            .compactMap { file in [prefix + file, file].first(where: { path in info.siblings.contains { $0.rfilename == path } }) }
            .first
        let license = licensePath.map { repo.appendingPathComponent("blob/\(info.sha)/" + $0) } ?? repo
        let pack = VoicePack(id: "hub-" + key, title: title, engine: engine, languages: languages,
                             sourceURL: repo, licenseURL: license,
                             files: assets, options: options.isEmpty ? nil : options)
        try pack.validate()
        return [pack]
    }
}
