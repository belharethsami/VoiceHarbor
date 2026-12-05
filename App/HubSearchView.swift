import SwiftUI

struct HubSearchView: View {
    let onChoose: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var attempt = 0
    @State private var phase: Phase = .loading

    private enum Phase {
        case loading
        case results([HubSearchResult])
        case failed(String)
    }

    private struct Request: Hashable {
        let query: String
        let attempt: Int
    }

    var body: some View {
        let request = Request(query: query.trimmingCharacters(in: .whitespacesAndNewlines), attempt: attempt)
        Group {
            switch phase {
            case .loading:
                ProgressView("Searching Hugging Face…")
            case .failed(let message):
                ContentUnavailableView {
                    Label("Search unavailable", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try again") { attempt += 1 }
                }
            case .results(let models):
                if models.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    List {
                        Section {
                            ForEach(models) { model in
                                Button {
                                    onChoose(model.id)
                                    dismiss()
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(model.id).foregroundStyle(.primary)
                                        HStack {
                                            if let format = model.format { Text(format) }
                                            if let downloads = model.downloads {
                                                Label(downloads.formatted(.number.notation(.compactName)), systemImage: "arrow.down.to.line")
                                                    .accessibilityLabel("\(downloads) downloads")
                                            }
                                        }
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .accessibilityIdentifier("hubResult-\(model.id)")
                            }
                        } header: {
                            Text(request.query.isEmpty ? "Popular speech models" : "Search results")
                        } footer: {
                            Text("Choose a repository to check its model format before downloading.")
                        }
                    }
                }
            }
        }
        .navigationTitle("Hugging Face")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Model name or publisher")
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .task(id: request) {
            phase = .loading
            do {
                if !request.query.isEmpty { try await Task.sleep(for: .milliseconds(300)) }
                let matches = try await HubSearch.models(matching: request.query)
                try Task.checkCancellation()
                phase = .results(matches)
            } catch {
                guard !Task.isCancelled else { return }
                phase = .failed(error.localizedDescription)
            }
        }
    }
}
