import CryptoKit
import XCTest
@testable import VoiceHarbor

final class VoiceLibraryTests: XCTestCase {
    func testCatalogIntegrity() throws {
        for name in ["BlueCatalog", "Catalog"] {
            let url = try XCTUnwrap(Bundle.main.url(forResource: name, withExtension: "json"))
            let packs = try VoicePack.decode(Data(contentsOf: url))
            XCTAssertFalse(packs.isEmpty)
            for pack in packs {
                XCTAssertGreaterThan(pack.totalBytes, 0)
                XCTAssertEqual(pack.files.count, Set(pack.files.map(\.path)).count)
                XCTAssertTrue(pack.files.allSatisfy { $0.sha256 != nil })
            }
        }
    }

    func testRejectsEscapingAndConflictingPaths() throws {
        let base = try XCTUnwrap(Bundle.main.url(forResource: "BlueCatalog", withExtension: "json"))
        var manifest = try XCTUnwrap((JSONSerialization.jsonObject(with: Data(contentsOf: base)) as? [[String:Any]])?.first)
        let files = try XCTUnwrap(manifest["files"] as? [[String:Any]])
        for path in ["../elsewhere", "/absolute", "folder/../../elsewhere", ".install-manifest", "installed.json",
                     "voice-options.json", files[1]["path"] as! String, (files[1]["path"] as! String) + "/nested"] {
            var changed = files
            changed[0]["path"] = path
            manifest["files"] = changed
            XCTAssertThrowsError(try VoicePack.decode(JSONSerialization.data(withJSONObject: manifest)), path)
        }
    }

    func testHubFolderAndModelLinks() throws {
        let folder = try XCTUnwrap(HubSelection(URL(string: "https://huggingface.co/org/voices/tree/v1/en/small")!))
        XCTAssertEqual(folder.repo, "org/voices")
        XCTAssertEqual(folder.revision, "v1")
        XCTAssertEqual(folder.folder, "en/small")
        XCTAssertNil(try HubSelection(URL(string: "https://huggingface.co/org/voices/blob/main/voiceharbor.json")!))
        XCTAssertNil(try HubSelection(URL(string: "https://example.com/voice/manifest.json")!))
        XCTAssertThrowsError(try HubSelection(URL(string: "https://huggingface.co/spaces/org/demo")!))
    }

    func testFileDigestsDetectSameSizeCorruption() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("test".utf8).write(to: url)
        var asset = VoiceAsset(path: "test", url: URL(string: "https://example.com/model")!,
                               sha256: "9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08", bytes: 4)
        XCTAssertTrue(try ModelStore.verify(url, asset: asset))
        asset.sha256 = nil
        asset.gitBlobSHA1 = "30d74d258442c7c65512eafab474568dd706c430"
        XCTAssertTrue(try ModelStore.verify(url, asset: asset))
        try Data("text".utf8).write(to: url)
        XCTAssertFalse(try ModelStore.verify(url, asset: asset))
    }

    func testUnknownFormatFailsAtDiscovery() throws {
        XCTAssertThrowsError(try SherpaLayout.detect(files: ["config.json","model.safetensors"], hint: "example/voice"))
        let layout = try SherpaLayout.detect(files: ["tokens.txt","model.int8.onnx","lexicon.txt"], hint: "example/vits")
        XCTAssertEqual(layout.options["architecture"], "vits")
        XCTAssertEqual(layout.paths["model.int8.onnx"], "model.onnx")
    }
}
