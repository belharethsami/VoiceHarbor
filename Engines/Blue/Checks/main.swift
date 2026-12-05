import Foundation

enum CheckError: Error { case invalidWave, expectedFailure }

func verifyWave(_ data: Data) throws {
    guard data.count > 88_244, data.prefix(4) == Data("RIFF".utf8),
          data[8..<12] == Data("WAVE".utf8),
          data[22] == 1, data[24..<28] == Data([0x44, 0xAC, 0, 0]),
          data[34] == 16, data[36..<40] == Data("data".utf8) else {
        throw CheckError.invalidWave
    }
    let peak = data.withUnsafeBytes { raw in
        stride(from: 44, to: raw.count - 1, by: 2).map {
            abs(Int(raw.loadUnaligned(fromByteOffset: $0, as: Int16.self)))
        }.max() ?? 0
    }
    guard peak > 100 else { throw CheckError.invalidWave }
}

let directory = URL(fileURLWithPath: CommandLine.arguments[1])
let hebrew = "בוקר טוב. השמש זורחת והקפה מוכן."
for (lang, text, voice) in [("he", hebrew, "noa"), ("en", "Good morning. The coffee is ready.", "daniel")] {
    let data = try BlueEngine.render(text: text, language: lang, directory: directory, voice: voice)
    try verifyWave(data)
    print("PASS \(lang) with \(voice): \(data.count) WAV bytes")
}
for (lang, text, voice) in [("he", "", "noa"), ("he", hebrew, "../noa"), ("xx", hebrew, "noa")] {
    do { _ = try BlueEngine.render(text: text, language: lang, directory: directory, voice: voice) }
    catch { print("PASS rejected invalid input"); continue }
    throw CheckError.expectedFailure
}
