import Foundation

struct HubSearchResult: Decodable, Identifiable {
    let id: String
    let downloads: Int?
    let tags: [String]?
    let libraryName: String?

    enum CodingKeys: String, CodingKey {
        case id, downloads, tags
        case libraryName = "library_name"
    }

    var format: String? {
        if tags?.contains("onnx") == true { return "ONNX" }
        return libraryName
    }
}

enum HubSearch {
    static let resultLimit = 40
    static let queryLimit = 160

    static func models(matching input: String) async throws -> [HubSearchResult] {
        let query = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count <= queryLimit else {
            throw VoiceError("Enter a search of up to \(queryLimit) characters.")
        }
        var parameters = [
            URLQueryItem(name: "pipeline_tag", value: "text-to-speech"),
            URLQueryItem(name: "gated", value: "false"),
            URLQueryItem(name: "sort", value: "downloads"),
            URLQueryItem(name: "direction", value: "-1"),
            URLQueryItem(name: "limit", value: String(resultLimit))
        ]
        if !query.isEmpty { parameters.append(URLQueryItem(name: "search", value: query)) }
        let endpoint = URL(string: "https://huggingface.co/api/models")!.appending(queryItems: parameters)
        let data = try await RemoteModels.metadata(endpoint, limit: 1_000_000)
        try Task.checkCancellation()
        let decoded = try JSONDecoder().decode([HubSearchResult].self, from: data)
        return Array(decoded.prefix(resultLimit))
    }
}
