import Foundation
import VoiceHarborBlue

enum BlueEngine {
    /// Synchronous CPU inference. Call from a worker task.
    static func render(text: String, language: String, directory: URL, voice: String = "noa") throws -> Data {
        guard !text.utf8.contains(0), !language.utf8.contains(0), !voice.utf8.contains(0) else {
            throw BlueError("Text contains an embedded NUL character.")
        }
        var buffer: UnsafeMutablePointer<UInt8>?
        var count = 0
        if let error = vh_blue_render(directory.path, text, language, voice, &buffer, &count) {
            defer { vh_blue_free_error(error) }
            throw BlueError(String(cString: error))
        }
        guard let buffer, count > 44 else {
            vh_blue_free_audio(buffer, count)
            throw BlueError("BlueTTS produced an empty audio file.")
        }
        defer { vh_blue_free_audio(buffer, count) }
        return Data(bytes: buffer, count: count)
    }

    private struct BlueError: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }
}
