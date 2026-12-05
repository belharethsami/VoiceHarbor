import UIKit
import XCTest

@MainActor
final class VoiceHarborUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    private func launch(offline: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if offline {
            app.launchEnvironment["VOICEHARBOR_TEST_OFFLINE"] = "1"
        }
        app.launch()
        return app
    }

    private func library(_ app: XCUIApplication) {
        let library = app.tabBars.buttons["Library"]
        XCTAssertTrue(library.waitForExistence(timeout: 15))
        library.tap()
    }

    private func usePack(_ id: String, in app: XCUIApplication, downloadIfNeeded: Bool) {
        library(app)
        let use = app.buttons["use-" + id]
        let download = app.buttons["download-" + id]
        for _ in 0..<14 {
            if use.isHittable || download.isHittable { break }
            app.swipeUp()
        }
        if !use.isHittable {
            XCTAssertTrue(downloadIfNeeded, "A completed pack must survive relaunch.")
            XCTAssertTrue(download.isHittable, "Missing built-in pack: \(id)")
            download.tap()
        }
        let ready = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in use.isHittable || app.alerts.firstMatch.exists },
            object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 720), .completed, "Download timed out.")
        XCTAssertFalse(app.alerts.firstMatch.exists, app.alerts.firstMatch.debugDescription)
        XCTAssertTrue(use.isHittable)
        use.tap()
    }

    private func renderEnglish(in app: XCUIApplication, text: String) {
        let editor = app.textViews["speechText"]
        XCTAssertTrue(editor.waitForExistence(timeout: 15))
        editor.tap()
        editor.typeText(text)
        render(in: app)
    }

    private func render(in app: XCUIApplication) {
        let generate = app.buttons["generateSpeech"]
        for _ in 0..<5 {
            if generate.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(generate.isHittable && generate.isEnabled)
        generate.tap()
        let replay = app.buttons["playSpeech"]
        XCTAssertTrue(replay.waitForExistence(timeout: 180), app.debugDescription)
        XCTAssertTrue(replay.isEnabled)
        XCTAssertTrue(app.buttons["shareSpeech"].exists)
        XCTAssertFalse(app.alerts.firstMatch.exists, app.alerts.firstMatch.debugDescription)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Generated speech"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testHuggingFaceModelImportAndInvalidLink() {
        let app = launch()
        library(app)
        let addModel = app.buttons["Add model"]
        XCTAssertTrue(addModel.waitForExistence(timeout: 15))
        addModel.tap()
        let link = app.textFields["modelLink"]
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        link.tap()
        link.typeText("invalid")
        app.buttons["Add to library"].tap()
        let error = app.staticTexts.containing(
            NSPredicate(format: "label CONTAINS[c] %@", "Enter a Hugging Face model link")
        ).firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: 12), app.debugDescription)
        if app.alerts.firstMatch.exists { app.alerts.firstMatch.buttons["OK"].tap() }
        app.buttons["Close"].tap()

        let title = "notmax123/BlueV3-onnx"
        if !app.staticTexts[title].exists {
            addModel.tap()
            let browse = app.buttons["Browse Hugging Face"]
            XCTAssertTrue(browse.waitForExistence(timeout: 10))
            browse.tap()
            let search = app.searchFields.firstMatch
            XCTAssertTrue(search.waitForExistence(timeout: 15))
            search.tap()
            search.typeText("BlueV3-onnx")
            let result = app.buttons["hubResult-" + title]
            XCTAssertTrue(result.waitForExistence(timeout: 60), app.debugDescription)
            result.tap()
            let field = app.textFields["modelLink"]
            XCTAssertTrue(field.waitForExistence(timeout: 10))
            XCTAssertEqual(field.value as? String, title)
            app.buttons["Add to library"].tap()
            let closed = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "exists == false"),
                object: field
            )
            XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 90), .completed, app.debugDescription)
        }
        let imported = app.staticTexts[title]
        for _ in 0..<20 {
            if imported.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(imported.isHittable)
    }

    func testKittenSynthesisAfterOfflineRelaunch() {
        var app = launch()
        usePack("kitten-nano", in: app, downloadIfNeeded: true)
        renderEnglish(in: app, text: "Good morning. Let us walk to the park.")
        app.terminate()

        app = launch(offline: true)
        usePack("kitten-nano", in: app, downloadIfNeeded: false)
        renderEnglish(in: app, text: "The blue boat is waiting by the river.")
    }

    func testBlueHebrewSynthesisAfterOfflineRelaunch() {
        var app = launch()
        usePack("bluev3-mobile", in: app, downloadIfNeeded: true)
        app.terminate()

        app = launch(offline: true)
        usePack("bluev3-mobile", in: app, downloadIfNeeded: false)
        let editor = app.textViews["speechText"]
        XCTAssertTrue(editor.waitForExistence(timeout: 15))
        let hebrew = "בוקר טוב. השמש זורחת והקפה מוכן."
        // A paste works with the simulator's English keyboard and with RTL text.
        UIPasteboard.general.string = hebrew
        editor.tap()
        editor.press(forDuration: 1)
        let paste = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@", "Paste")
        ).firstMatch
        XCTAssertTrue(paste.waitForExistence(timeout: 10), app.debugDescription)
        paste.tap()
        XCTAssertEqual(editor.value as? String, hebrew)
        render(in: app)
    }
}
