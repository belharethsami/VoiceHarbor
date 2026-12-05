import AVFoundation
import Foundation
import SwiftUI

@MainActor
final class Studio: ObservableObject {
    @Published var catalog: [VoicePack] = []
    @Published var installed: [VoicePack] = []
    @Published var partialIDs: Set<String> = []
    @Published var selectedID = ""
    @Published var language = "he"
    @Published var voice = "noa"
    @Published var text = ""
    @Published var error: String?
    @Published var downloading: String?
    @Published var progress = 0.0
    @Published var working = false
    @Published var importing = false
    @Published var audio: URL?
    @Published var duration = 0.0
    private var player: AVAudioPlayer?
    private var downloadTask: Task<Void,Never>?
    private var lastAudio: URL?
    private let store: ModelStore
    private let customCatalog: URL
    private var custom: [VoicePack] = []
    private var bundled: [VoicePack] = []

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let root = appSupport.appendingPathComponent("VoiceHarbor", isDirectory: true)
        store = ModelStore(root: root)
        customCatalog = root.appendingPathComponent("Catalog.json")
    }

    var selected: VoicePack? { installed.first { $0.id == selectedID } }
    var voices: [String] {
        guard let pack = selected, pack.engine == .blue else { return [] }
        return pack.files.compactMap { file in
            guard file.path.hasPrefix("voices/"), file.path.hasSuffix(".json") else { return nil }
            return URL(fileURLWithPath: file.path).deletingPathExtension().lastPathComponent
        }.sorted()
    }

    func load() async {
        do {
            bundled = try ["BlueCatalog", "Catalog"].flatMap { name -> [VoicePack] in
                guard let url = Bundle.main.url(forResource: name, withExtension: "json") else {
                    throw VoiceError("Missing built-in catalog: \(name).")
                }
                return try VoicePack.decode(Data(contentsOf: url))
            }
            catalog = bundled
            if FileManager.default.fileExists(atPath: customCatalog.path) {
                custom = try VoicePack.decode(Data(contentsOf: customCatalog))
            }
            catalog = bundled + custom
        } catch { self.error = error.localizedDescription }
        await refresh()
    }

    func refresh() async {
        installed = await store.installed().sorted { $0.title < $1.title }
        partialIDs = await store.partialIDs()
        if selected == nil { choose(installed.first) }
    }

    func choose(_ pack: VoicePack?) {
        player?.stop()
        selectedID = pack?.id ?? ""
        language = pack?.languages.first ?? "he"
        if language == "und" { language = "en" }
        voice = voices.contains("noa") ? "noa" : (voices.first ?? "")
        audio = nil
    }

    func add(_ packs: [VoicePack]) throws {
        let ids = Set(catalog.map(\.id))
        let new = packs.filter { !ids.contains($0.id) }
        guard !new.isEmpty else { throw VoiceError("This pack is already in your library.") }
        try FileManager.default.createDirectory(at: customCatalog.deletingLastPathComponent(), withIntermediateDirectories: true)
        let all = custom + new
        try JSONEncoder().encode(all).write(to: customCatalog, options: .atomic)
        custom = all
        catalog = bundled + custom
    }

    func inspect(link: String) async throws {
        importing = true
        defer { importing = false }
        try add(try await RemoteModels.read(link))
    }

    func importFile(_ url: URL) throws {
        let accessible = url.startAccessingSecurityScopedResource()
        defer { if accessible { url.stopAccessingSecurityScopedResource() } }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= 4_000_000 else { throw VoiceError("This manifest is too large.") }
        try add(VoicePack.decode(Data(contentsOf: url)))
    }

    func install(_ pack: VoicePack) {
        guard downloading == nil else { return }
        downloading = pack.id
        progress = 0
        downloadTask = Task {
            defer { downloading = nil; downloadTask = nil }
            do {
                try await store.install(pack) { fraction in
                    Task { @MainActor [weak self] in
                        guard self?.downloading == pack.id else { return }
                        self?.progress = max(self?.progress ?? 0, min(1, fraction))
                    }
                }
                await refresh()
                if !Task.isCancelled { choose(pack) }
            } catch {
                await refresh()
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }

    func cancel() { downloadTask?.cancel() }

    func remove(_ pack: VoicePack) async {
        do { try await store.remove(pack); await refresh() }
        catch { self.error = error.localizedDescription }
    }

    func clearAudio() { player?.stop(); audio = nil }
    func speak() async {
        guard !working, let pack = selected else { return }
        let request = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !request.isEmpty, request.count <= 2000 else { error = "Enter 1 to 2,000 characters."; return }
        clearAudio()
        working = true
        defer { working = false }
        let lang = language, style = voice, folder = store.directory(pack)
        do {
            let data = try await Task.detached(priority: .userInitiated) {
                switch pack.engine {
                case .blue: return try BlueEngine.render(text: request, language: lang, directory: folder, voice: style)
                case .sherpa: return try SherpaEngine.render(text: request, language: lang, directory: folder)
                }
            }.value
            let name = "VoiceHarbor-" + UUID().uuidString + ".wav"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            try data.write(to: url, options: .atomic)
            if let previous = lastAudio { try? FileManager.default.removeItem(at: previous) }
            lastAudio = url
            audio = url
            try play(url)
        } catch { self.error = error.localizedDescription }
    }

    func replay() {
        guard let audio else { return }
        do { try play(audio) } catch { self.error = error.localizedDescription }
    }

    private func play(_ url: URL) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .spokenAudio)
        try session.setActive(true)
        player = try AVAudioPlayer(contentsOf: url)
        duration = player?.duration ?? 0
        guard player?.play() == true else { throw VoiceError("Could not start audio playback. You can still share the WAV.") }
    }
}
