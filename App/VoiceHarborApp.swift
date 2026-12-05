import QuickLook
import SwiftUI
import UniformTypeIdentifiers

@main
struct VoiceHarborApp: App {
    @StateObject private var studio = Studio()
    var body: some Scene { WindowGroup { HarborView().environmentObject(studio) } }
}

func languageName(_ code: String) -> String {
    if code == "und" { return "Model default" }
    return Locale.current.localizedString(forIdentifier: code) ?? code
}

struct HarborView: View {
    @EnvironmentObject var studio: Studio
    @State private var tab = 0
    @State private var adding = false
    @State private var pendingRemoval: VoicePack?
    @State private var notice: URL?

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { SpeechView { tab = 1 } }
                .tabItem { Label("Speak", systemImage: "waveform") }.tag(0)
            NavigationStack {
                List {
                    ForEach(studio.catalog) { pack in
                        let ready = studio.installed.contains { $0.id == pack.id }
                        VStack(alignment: .leading, spacing: 9) {
                            Text(pack.title).font(.headline)
                            Text("\(pack.engine.label) · \(pack.sizeLabel)").font(.subheadline).foregroundStyle(.secondary)
                            Text(pack.languages.map(languageName).joined(separator: ", ")).font(.footnote)
                            HStack(spacing: 16) {
                                Link("Source", destination: pack.sourceURL)
                                Link("License", destination: pack.licenseURL)
                            }.font(.footnote)
                            if studio.downloading == pack.id {
                                ProgressView(value: studio.progress)
                                HStack {
                                    Text(studio.progress, format: .percent.precision(.fractionLength(0)))
                                    Spacer()
                                    Button("Cancel") { studio.cancel() }
                                }.font(.footnote)
                            } else if ready {
                                HStack {
                                    Button("Use voice") { studio.choose(pack); tab = 0 }
                                        .buttonStyle(.borderedProminent)
                                        .accessibilityIdentifier("use-" + pack.id)
                                    Spacer()
                                    Button(role: .destructive) { pendingRemoval = pack } label: {
                                        Image(systemName: "trash").accessibilityLabel("Remove downloaded pack")
                                    }.buttonStyle(.borderless)
                                }.disabled(studio.working)
                            } else {
                                HStack {
                                    Button { studio.install(pack) } label: {
                                        Label(studio.partialIDs.contains(pack.id) ? "Resume download" : "Download", systemImage: "arrow.down.circle")
                                    }.accessibilityIdentifier("download-" + pack.id).buttonStyle(.bordered)
                                    if studio.partialIDs.contains(pack.id) {
                                        Spacer()
                                        Button(role: .destructive) { pendingRemoval = pack } label: {
                                            Image(systemName: "trash").accessibilityLabel("Discard partial download")
                                        }
                                    }
                                }.disabled(studio.downloading != nil || studio.working)
                            }
                        }.padding(.vertical, 7).buttonStyle(.borderless)
                    }
                    Section("Open-source licenses") {
                        ForEach(["Blue", "Sherpa"], id: \.self) { engine in
                            if let local = Bundle.main.url(forResource: engine + "Acknowledgements", withExtension: "txt") {
                                Button(engine == "Blue" ? "BlueTTS runtime" : "sherpa-onnx and ONNX Runtime") { notice = local }
                            }
                        }
                    }
                }
                .quickLookPreview($notice)
                .navigationTitle("Voice library")
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button { adding = true } label: { Label("Add model", systemImage: "plus") }
                    }
                }
            }.tabItem { Label("Library", systemImage: "books.vertical") }.tag(1)
        }
        .task { await studio.load() }
        .sheet(isPresented: $adding) { AddModelView() }
        .alert("VoiceHarbor", isPresented: Binding(get: { studio.error != nil }, set: { if !$0 { studio.error = nil } })) {
            Button("OK") { studio.error = nil }
        } message: { Text(studio.error ?? "") }
        .confirmationDialog("Remove this download?", isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }), titleVisibility: .visible) {
            if let pack = pendingRemoval {
                Button("Remove \(pack.title)", role: .destructive) { Task { await studio.remove(pack) } }
            }
        }
    }
}

struct SpeechView: View {
    @EnvironmentObject var studio: Studio
    let browse: () -> Void
    @FocusState private var editing: Bool

    var body: some View {
        Group {
            if studio.installed.isEmpty {
                ContentUnavailableView {
                    Label("Choose your first voice", systemImage: "waveform")
                } description: {
                    Text("Download a voice pack to turn text into speech on this device.")
                } actions: {
                    Button("Browse voice library", action: browse).buttonStyle(.borderedProminent)
                }
            } else {
                Form {
                    Section("Voice pack") {
                        Picker("Model", selection: Binding(get: { studio.selectedID }, set: { id in
                            studio.choose(studio.installed.first { $0.id == id })
                        })) {
                            ForEach(studio.installed) { Text($0.title).tag($0.id) }
                        }
                        if let pack = studio.selected {
                            if pack.languages == ["und"] {
                                TextField("Language code", text: $studio.language).autocorrectionDisabled().textInputAutocapitalization(.never)
                            } else {
                                Picker("Language", selection: $studio.language) {
                                    ForEach(pack.languages, id: \.self) { Text(languageName($0)).tag($0) }
                                }
                            }
                            if studio.voices.count > 1 {
                                Picker("Voice", selection: $studio.voice) {
                                    ForEach(studio.voices, id: \.self) { Text($0.capitalized).tag($0) }
                                }
                            }
                        }
                    }.disabled(studio.working)
                    Section("Text to speak") {
                        TextEditor(text: $studio.text).focused($editing).frame(minHeight: 135)
                            .accessibilityLabel("Text to speak").accessibilityIdentifier("speechText")
                            .disabled(studio.working)
                        Button {
                            editing = false
                            Task { await studio.speak() }
                        } label: {
                            if studio.working { HStack { ProgressView(); Text("Generating…") } }
                            else { Label("Generate speech", systemImage: "waveform") }
                        }
                        .accessibilityIdentifier("generateSpeech")
                        .disabled(studio.working || studio.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if let audio = studio.audio {
                        Section("Recording") {
                            Text(String(format: "%.1f seconds", studio.duration)).accessibilityIdentifier("audioDuration")
                            Button { studio.replay() } label: { Label("Play again", systemImage: "play.fill") }.accessibilityIdentifier("playSpeech")
                            ShareLink(item: audio) { Label("Share WAV", systemImage: "square.and.arrow.up") }.accessibilityIdentifier("shareSpeech")
                        }
                    }
                }
                .onChange(of: studio.text) { _, _ in studio.clearAudio() }
                .onChange(of: studio.language) { _, _ in studio.clearAudio() }
                .onChange(of: studio.voice) { _, _ in studio.clearAudio() }
                .scrollDismissesKeyboard(.interactively)
            }
        }.navigationTitle("Speak")
    }
}

struct AddModelView: View {
    @EnvironmentObject var studio: Studio
    @Environment(\.dismiss) private var dismiss
    @State private var link = ""
    @State private var picking = false
    @State private var detail: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("owner/repository or HTTPS URL", text: $link).accessibilityIdentifier("modelLink")
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button {
                        Task {
                            do {
                                try await studio.inspect(link: link)
                                dismiss()
                            } catch { detail = error.localizedDescription }
                        }
                    } label: {
                        if studio.importing { HStack { ProgressView(); Text("Checking model…") } }
                        else { Text("Add to library") }
                    }.disabled(link.isEmpty || studio.importing)
                } header: { Text("Model link") } footer: {
                    Text("Paste a public Hugging Face model or folder, or a voice-pack manifest URL. Compatible packs appear in your library before downloading.")
                }
                Section {
                    NavigationLink {
                        HubSearchView { link = $0; detail = nil }
                    } label: { Label("Browse Hugging Face", systemImage: "magnifyingglass") }
                    Button { picking = true } label: { Label("Open manifest file", systemImage: "doc") }
                    Link("Supported model formats", destination: URL(string:"https://github.com/belharethsami/VoiceHarbor#model-compatibility")!)
                }
                if let detail { Section { Text(detail).foregroundStyle(.red) } }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { result in
                switch result {
                case .success(let url):
                    do {
                        try studio.importFile(url)
                        dismiss()
                    } catch { detail = error.localizedDescription }
                case .failure(let error): detail = error.localizedDescription
                }
            }
            .navigationTitle("Add model")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }
}
