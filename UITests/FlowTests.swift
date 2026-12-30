import XCTest

@MainActor
final class FlowTests: XCTestCase {
    private func launch(_ flags: [String] = []) -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-UITests", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"] + flags
        app.launch()
        return app
    }

    private func capture(_ name: String) {
        let screen = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screen.name = name
        screen.lifetime = .keepAlways
        add(screen)
    }

    func testImportAndPlay() throws {
        continueAfterFailure = false
        let app = launch()
        XCTAssertTrue(app.buttons["sample"].waitForExistence(timeout: 30))
        capture("01-library-empty")
        app.buttons["sample"].tap()
        let tile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'game-'")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 30))
        capture("02-library-import")
        tile.tap()
        XCTAssertTrue(app.buttons["launch"].waitForExistence(timeout: 6))
        app.buttons["launch"].tap()
        let line = app.buttons["dialogue"]
        XCTAssertTrue(line.waitForExistence(timeout: 10))
        XCTAssertTrue(line.label.contains("渡轮"))
        capture("03-player")
        line.tap()
        let letter = NSPredicate(format: "label CONTAINS '邮戳'")
        let wait = XCTNSPredicateExpectation(predicate: letter, object: line)
        XCTAssertEqual(XCTWaiter.wait(for: [wait], timeout: 5), .completed)
        line.tap()
        XCTAssertTrue(app.buttons["把信递给她"].waitForExistence(timeout: 5))
        capture("04-choices")
    }

    func testRotationAndTabs() {
        continueAfterFailure = false
        let app = launch(["-FlowFixtures"])
        defer { XCUIDevice.shared.orientation = .portrait }
        let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'game-'"))
        XCTAssertTrue(tiles.element(boundBy: 2).waitForExistence(timeout: 25))
        XCUIDevice.shared.orientation = .landscapeLeft
        let center = app.descendants(matching: .any)["center"]
        XCTAssertTrue(center.waitForExistence(timeout: 20))
        let rendered = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "封面已载入"), object: center)
        XCTAssertEqual(XCTWaiter.wait(for: [rendered], timeout: 20), .completed)
        capture("05-cover-flow")
        let label = app.staticTexts["position"]
        XCTAssertTrue(label.waitForExistence(timeout: 5))
        let prior = label.label
        if prior.hasPrefix("3") { center.swipeRight() } else { center.swipeLeft() }
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", prior), object: label)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 15), .completed)
        capture("06-after-swipe")
        let after = label.label
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(tiles.firstMatch.waitForExistence(timeout: 6))
        XCUIDevice.shared.orientation = .landscapeRight
        XCTAssertTrue(label.waitForExistence(timeout: 8))
        XCTAssertEqual(label.label, after)
        XCUIDevice.shared.orientation = .portrait
        for tab in ["发现", "下载", "设置", "游戏库"] {
            let button = app.tabBars.buttons[tab]
            XCTAssertTrue(button.waitForExistence(timeout: 6))
            button.tap()
            XCTAssertTrue(app.navigationBars[tab].waitForExistence(timeout: 6))
            capture(tab)
        }
    }
}
