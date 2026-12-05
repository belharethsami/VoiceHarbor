import CryptoKit
import Foundation

/// Only complete, verified packs are moved into Installed. Partial downloads stay outside it.
actor ModelStore {
    let root: URL
    private let fs = FileManager.default
    private var activeID: String?

    init(root: URL) { self.root = root }

    nonisolated func directory(_ pack: VoicePack) -> URL {
        root.appendingPathComponent("Installed", isDirectory: true).appendingPathComponent(pack.id, isDirectory: true)
    }

    func installed() -> [VoicePack] {
        let dir = root.appendingPathComponent("Installed", isDirectory: true)
        let entries = (try? fs.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return entries.compactMap { entry in
            guard let data = try? Data(contentsOf: entry.appendingPathComponent("installed.json")),
                  let pack = try? VoicePack.decode(data).first, pack.id == entry.lastPathComponent else { return nil }
            return pack
        }
    }

    func partialIDs() -> Set<String> {
        let dir = root.appendingPathComponent("Downloads", isDirectory: true)
        return Set((try? fs.contentsOfDirectory(atPath: dir.path)) ?? [])
    }

    func remove(_ pack: VoicePack) throws {
        try pack.validate()
        guard activeID != pack.id else { throw VoiceError("Cancel the download first.") }
        for url in [directory(pack), staging(pack)] where fs.fileExists(atPath: url.path) {
            try fs.removeItem(at: url)
        }
    }

    private func staging(_ pack: VoicePack) -> URL {
        root.appendingPathComponent("Downloads", isDirectory: true).appendingPathComponent(pack.id, isDirectory: true)
    }

    func install(_ pack: VoicePack, progress: @escaping @Sendable (Double) -> Void) async throws {
        try pack.validate()
        guard activeID == nil else { throw VoiceError("Another pack is downloading.") }
        guard !fs.fileExists(atPath: directory(pack).path) else { return }
        activeID = pack.id
        defer { activeID = nil }
        let stage = staging(pack)
        try fs.createDirectory(at: stage, withIntermediateDirectories: true)
        var resources = URLResourceValues()
        resources.isExcludedFromBackup = true
        var rootURL = root
        try rootURL.setResourceValues(resources)
        // An interrupted install can reuse verified files only for the same manifest.
        let manifestData = try JSONEncoder.sorted.encode(pack)
        let marker = stage.appendingPathComponent(".install-manifest")
        if (try? Data(contentsOf: marker)) != manifestData {
            try fs.removeItem(at: stage)
            try fs.createDirectory(at: stage, withIntermediateDirectories: true)
            try manifestData.write(to: marker, options: .atomic)
        }
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let total = Double(max(pack.totalBytes, 1))
        var completed: Int64 = 0
        for asset in pack.files {
            try Task.checkCancellation()
            let final = stage.appendingPathComponent(asset.path)
            if fs.fileExists(atPath: final.path), try Self.verify(final, asset: asset) {
                completed += asset.bytes
                progress(Double(completed) / total)
                continue
            }
            try fs.createDirectory(at: final.deletingLastPathComponent(), withIntermediateDirectories: true)
            let offset = completed
            let delegate = TransferObserver(limit: asset.bytes) { received in progress(Double(offset + received) / total) }
            try VoicePack.checkNetworkAvailable()
            let (temp, response) = try await session.download(from: asset.url, delegate: delegate)
            defer { try? fs.removeItem(at: temp) }
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let url = http.url, VoicePack.isWebURL(url) else { throw VoiceError("Download failed for \(asset.path).") }
            guard try Self.verify(temp, asset: asset) else { throw VoiceError("Size or checksum mismatch for \(asset.path).") }
            if fs.fileExists(atPath: final.path) { try fs.removeItem(at: final) }
            try fs.moveItem(at: temp, to: final)
            completed += asset.bytes
            progress(Double(completed) / total)
        }
        try Task.checkCancellation()
        if let options = pack.options {
            try JSONEncoder.sorted.encode(options).write(to: stage.appendingPathComponent("voice-options.json"), options: .atomic)
        }
        try manifestData.write(to: stage.appendingPathComponent("installed.json"), options: .atomic)
        let dest = directory(pack)
        try fs.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fs.moveItem(at: stage, to: dest)
        try? fs.removeItem(at: dest.appendingPathComponent(".install-manifest"))
    }

    static func verify(_ url: URL, asset: VoiceAsset) throws -> Bool {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        guard try file.seekToEnd() == UInt64(asset.bytes) else { return false }
        try file.seek(toOffset: 0)
        var digest = SHA256()
        var gitHash = Insecure.SHA1()
        gitHash.update(data: Data("blob \(asset.bytes)\0".utf8))
        while let chunk = try file.read(upToCount: 4 * 1024 * 1024), !chunk.isEmpty {
            try Task.checkCancellation()
            if asset.sha256 != nil { digest.update(data: chunk) } else { gitHash.update(data: chunk) }
        }
        if asset.sha256 == nil { return gitHash.finalize().map { String(format: "%02x", $0) }.joined() == asset.gitBlobSHA1 }
        return digest.finalize().map { String(format: "%02x", $0) }.joined() == asset.sha256
    }
}

private extension JSONEncoder {
    static var sorted: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return encoder
    }
}

private final class TransferObserver: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let limit: Int64
    let report: @Sendable (Int64) -> Void
    init(limit: Int64, report: @escaping @Sendable (Int64) -> Void) { self.limit = limit; self.report = report }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesWritten > limit { downloadTask.cancel() }
        else { report(totalBytesWritten) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(request.url.map(VoicePack.isWebURL) == true ? request : nil)
    }
}
