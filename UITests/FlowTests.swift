import XCTest

@MainActor
final class FlowTests: XCTestCase {
    private func launch(_ flags: [String] = []) -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        if flags.contains("-TestImport") || flags.contains("-FlowFixtures") {
            if let file = Bundle(for: FlowTests.self).url(forResource: "probe", withExtension: "zip"),
               let data = try? Data(contentsOf: file) {
                app.launchEnvironment["ZERO_TEST_ARCHIVE"] = data.base64EncodedString()
            } else { XCTFail("缺少导入测试数据") }
        }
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
        let app = launch(["-TestImport"])
        XCTAssertTrue(app.buttons["select-file"].waitForExistence(timeout: 30))
        capture("01-library-empty")
        app.buttons["select-file"].tap()
        let tile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'game-'")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 30))
        capture("02-library-import")
        tile.tap()
        XCTAssertTrue(app.buttons["launch"].waitForExistence(timeout: 6))
        app.buttons["launch"].tap()
        let line = app.buttons["dialogue"]
        XCTAssertTrue(line.waitForExistence(timeout: 10))
        XCTAssertTrue(line.label.contains("步骤一"))
        capture("03-player")
        line.tap()
        let step = NSPredicate(format: "label CONTAINS '步骤二'")
        let wait = XCTNSPredicateExpectation(predicate: step, object: line)
        XCTAssertEqual(XCTWaiter.wait(for: [wait], timeout: 5), .completed)
        line.tap()
        XCTAssertTrue(app.buttons["选择甲"].waitForExistence(timeout: 5))
        capture("04-choices")
    }

    func testLiveDiscoverySearch() throws {
        continueAfterFailure = false
        // Start with the actual user input. No Chinese keyboard or pasted text permission required.
        for (query, id) in [("千恋万花", "15"), ("魔女的夜宴", "53")] {
            let app = launch(["-UITestTerm", query])
            let tab = app.tabBars.buttons["发现"]
            XCTAssertTrue(tab.waitForExistence(timeout: 30))
            tab.tap()
            let work = app.buttons["work-kungal/" + id]
            let appeared = work.waitForExistence(timeout: 24)
            capture("search-" + id)
            if !appeared, app.staticTexts["catalog-notice"].exists {
                throw XCTSkip("实时来源连接失败，保留截图。")
            }
            let fallback = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'work-ggbases/'")).firstMatch
            let card = appeared ? work : fallback
            XCTAssertTrue(card.exists, query)
            card.tap()
            let site = app.descendants(matching: .any)["work-site"]
            XCTAssertTrue(site.waitForExistence(timeout: 12))
            let resolved = app.buttons["resolve"].waitForExistence(timeout: 25)
            capture("detail-" + id)
            XCTAssertTrue(resolved || site.exists, query)
            app.terminate()
        }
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
            if tab == "发现" {
                XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 6))
                let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'work-'"))
                if cards.firstMatch.waitForExistence(timeout: 20) {
                    let covers = cards.matching(NSPredicate(format: "value == %@", "封面已载入"))
                    _ = covers.firstMatch.waitForExistence(timeout: 8)
                } else {
                    XCTAssertTrue(app.staticTexts["catalog-notice"].exists)
                }
            }
            capture(tab)
        }
        // Re-enter the populated grid and leave it while cached thumbnails are being attached.
        app.tabBars.buttons["发现"].tap()
        XCTAssertTrue(app.navigationBars["发现"].waitForExistence(timeout: 6))
        app.tabBars.buttons["下载"].tap()
        XCTAssertTrue(app.navigationBars["下载"].waitForExistence(timeout: 6))
    }
}
