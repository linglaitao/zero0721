import XCTest

@MainActor
final class FlowTests: XCTestCase {
    private func launch(_ flags: [String] = [], diskStore: UUID? = nil) -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        if let diskStore { app.launchEnvironment["ZERO_TEST_STORE"] = diskStore.uuidString }
        if flags.contains("-TestImport") || flags.contains("-FlowFixtures") {
            if let file = Bundle(for: FlowTests.self).url(forResource: "probe", withExtension: "zip"),
               let data = try? Data(contentsOf: file) {
                app.launchEnvironment["ZERO_TEST_ARCHIVE"] = data.base64EncodedString()
            } else { XCTFail("缺少导入测试数据") }
        }
        if flags.contains("-TestSuika") {
            if let file = Bundle(for: FlowTests.self).url(forResource: "midnight", withExtension: "zip"),
               let data = try? Data(contentsOf: file) {
                app.launchEnvironment["ZERO_TEST_ARCHIVE"] = data.base64EncodedString()
            } else { XCTFail("缺少 Suika 测试数据") }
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

    private func tapDialButton(_ app: XCUIApplication, _ id: String) {
        let main = app.buttons["edge-fab-main"].firstMatch
        XCTAssertTrue(main.waitForExistence(timeout: 10), "Speed dial main button missing")
        if (main.value as? String) != "已展开" {
            main.tap()
            Thread.sleep(forTimeInterval: 0.8)
        }
        let child = app.buttons[id].firstMatch
        XCTAssertTrue(child.waitForExistence(timeout: 5), "Speed dial item \(id) missing")
        XCTAssertTrue(child.isHittable, "Speed dial item \(id) not hittable")
        child.tap()
        Thread.sleep(forTimeInterval: 0.5)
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

    func testLandscapeGameInfoLayout() throws {
        continueAfterFailure = false
        let app = launch(["-TestImport"])
        XCTAssertTrue(app.buttons["select-file"].waitForExistence(timeout: 30))
        app.buttons["select-file"].tap()
        let tile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'game-'")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 30))
        tile.tap()
        let launchButton = app.buttons["launch"]
        XCTAssertTrue(launchButton.waitForExistence(timeout: 10))
        let marker = app.descendants(matching: .any)["game-info-landscape"]
        XCTAssertFalse(marker.exists, "Portrait detail should use single-column layout")

        defer { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(marker.waitForExistence(timeout: 8), "Landscape detail layout did not activate")
        let title = app.staticTexts["game-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertTrue(launchButton.isHittable, "Launch button must be immediately usable in landscape")
        XCTAssertGreaterThan(title.frame.minX, 150, "Title belongs in the right column beside the cover")
        XCTAssertLessThan(launchButton.frame.midY, app.frame.height * 0.72, "Launch action pushed below landscape fold")
        capture("landscape-game-info")

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(launchButton.waitForExistence(timeout: 8))
        for _ in 0..<12 where marker.exists {
            Thread.sleep(forTimeInterval: 0.25)
        }
        XCTAssertFalse(marker.exists, "Portrait rotation should restore single-column layout")
    }

    func testLiveDiscoverySearch() throws {
        continueAfterFailure = false
        // Start with the actual user input. No Chinese keyboard or pasted text permission required.
        for (query, id) in [("千恋万花", "15"), ("魔女的夜宴", "53")] {
            let app = launch(["-UITestTerm", query])
            let tab = app.tabBars.buttons["发现"]
            XCTAssertTrue(tab.waitForExistence(timeout: 30))
            tab.tap()
            let work = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'work-shinnku/'")).firstMatch
            let appeared = work.waitForExistence(timeout: 38)
            XCTAssertTrue(appeared, query)
            let art = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "封面已载入"), object: work)
            XCTAssertEqual(XCTWaiter.wait(for: [art], timeout: 24), .completed, query)
            capture("search-" + id)
            XCTAssertTrue(work.label.replacingOccurrences(of: "＊", with: "").contains(query))
            work.tap()
            let site = app.descendants(matching: .any)["work-site"]
            XCTAssertTrue(site.waitForExistence(timeout: 12))
            let resolved = app.buttons["file-download"].waitForExistence(timeout: 35)
            capture("detail-" + id)
            XCTAssertTrue(resolved, query)
            app.terminate()
        }
    }

    func testSuikaInstallAndDelete() throws {
        continueAfterFailure = false
        let app = launch(["-TestImport", "-TestSuika"], diskStore: UUID())
        XCTAssertTrue(app.buttons["select-file"].waitForExistence(timeout: 30))
        app.buttons["select-file"].tap()
        let importedTile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'game-'")).firstMatch
        XCTAssertTrue(importedTile.waitForExistence(timeout: 30))
        capture("import-complete")
        importedTile.tap()
        let launchButton = app.buttons["launch"]
        XCTAssertTrue(launchButton.waitForExistence(timeout: 10))
        launchButton.tap()
        let stage = app.descendants(matching: .any)["suika-stage"]
        func expectStage(_ predicate: String) {
            let wait = XCTNSPredicateExpectation(predicate: NSPredicate(format: predicate), object: stage)
            XCTAssertEqual(XCTWaiter.wait(for: [wait], timeout: 22), .completed, predicate)
        }
        XCTAssertTrue(stage.waitForExistence(timeout: 20))
        expectStage("label CONTAINS '天文台' AND value CONTAINS 'PCM'")
        capture("native-night")
        tapDialButton(app, "s2-save")
        expectStage("value CONTAINS 'Saved'")
        defer { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .landscapeLeft
        expectStage("label CONTAINS '天文台'")
        // After rotation the dial must stay inside the landscape safe area and fan leftward.
        let mainDial = app.buttons["edge-fab-main"].firstMatch
        XCTAssertTrue(mainDial.waitForExistence(timeout: 8))
        let frame = mainDial.frame
        XCTAssertLessThanOrEqual(frame.maxX, app.frame.width, "Dial out of landscape bounds")
        XCTAssertGreaterThanOrEqual(frame.minX, 0, "Dial out of landscape bounds left")
        if (mainDial.value as? String) != "已展开" { mainDial.tap() }
        Thread.sleep(forTimeInterval: 0.8)
        let saveChild = app.buttons["s2-save"].firstMatch
        XCTAssertTrue(saveChild.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(mainDial.frame.midX, saveChild.frame.midX, "Right-docked dial must fan children leftward")
        capture("native-landscape-dial")
        mainDial.tap()
        Thread.sleep(forTimeInterval: 0.6)
        capture("native-landscape")
        stage.tap()
        Thread.sleep(forTimeInterval: 0.65)
        capture("native-fade")
        expectStage("label CONTAINS '天亮了' AND value CONTAINS 'dawn.txt'")
        capture("native-dawn")
        tapDialButton(app, "s2-load")
        expectStage("label CONTAINS '天文台' AND value CONTAINS 'Loaded' AND value CONTAINS 'init.txt'")
        capture("native-restored")
        XCUIDevice.shared.orientation = .portrait
        tapDialButton(app, "exit")
        let library = app.tabBars.buttons["游戏库"]
        XCTAssertTrue(library.waitForExistence(timeout: 10))
        library.tap()
        let tile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'game-'")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 12))
        capture("played")
        let played = tile.label
        XCTAssertTrue(played.contains("已玩") && !played.contains("已玩 0 小时 0 分"), played)
        app.terminate()
        app.launch()
        XCTAssertTrue(tile.waitForExistence(timeout: 30))
        XCTAssertEqual(tile.label, played)
        capture("played-relaunch")
        tile.tap()
        let remove = app.buttons["remove-game"]
        XCTAssertTrue(remove.waitForExistence(timeout: 10))
        remove.tap()
        let confirm = app.buttons["同时删除游戏和存档"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        XCTAssertTrue(app.buttons["select-file"].waitForExistence(timeout: 14))
        capture("removed")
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
            if tab == "设置" {
                for mode in ["深色", "浅色", "跟随系统"] {
                    let option = app.segmentedControls.buttons[mode].firstMatch
                    XCTAssertTrue(option.waitForExistence(timeout: 8))
                    option.tap()
                    XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 6))
                    capture("appearance-" + mode)
                }
            }
        }
        // Re-enter the populated grid and leave it while cached thumbnails are being attached.
        app.tabBars.buttons["发现"].tap()
        XCTAssertTrue(app.navigationBars["发现"].waitForExistence(timeout: 6))
        app.tabBars.buttons["下载"].tap()
        XCTAssertTrue(app.navigationBars["下载"].waitForExistence(timeout: 6))
    }
}
