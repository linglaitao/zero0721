import XCTest
import CoreGraphics
import UIKit

/// End-to-end simulator tests running legally free real games on the bundled native engines.
/// Each test launches a fresh app process so SDL/TJS/Python state never leaks between engines.
@MainActor
final class RealGameTests: XCTestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        executionTimeAllowance = 900
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func rgbBuffer(_ shot: XCUIScreenshot, width: Int = 64, height: Int = 36) -> [UInt8] {
        guard let cg = shot.image.cgImage else { return [] }
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        buffer.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress,
                  let context = CGContext(data: base, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: space, bitmapInfo: info) else { return }
            context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return buffer
    }

    private func meanDiff(_ a: XCUIScreenshot, _ b: XCUIScreenshot) -> Double {
        let ba = rgbBuffer(a), bb = rgbBuffer(b)
        guard ba.count == bb.count, !ba.isEmpty else { return 0 }
        var sum = 0.0, count = 0.0
        for i in stride(from: 0, to: ba.count, by: 4) {
            sum += Double(abs(Int(ba[i]) - Int(bb[i])))
            sum += Double(abs(Int(ba[i + 1]) - Int(bb[i + 1])))
            sum += Double(abs(Int(ba[i + 2]) - Int(bb[i + 2])))
            count += 3
        }
        return sum / max(1, count)
    }

    private func brightness(_ shot: XCUIScreenshot) -> Double {
        let b = rgbBuffer(shot)
        guard !b.isEmpty else { return 0 }
        var sum = 0.0, count = 0.0
        for i in stride(from: 0, to: b.count, by: 4) {
            sum += Double(b[i]) + Double(b[i + 1]) + Double(b[i + 2])
            count += 3
        }
        return sum / max(1, count)
    }

    @discardableResult
    private func capture(_ name: String, attach: Bool = true) -> XCUIScreenshot {
        let shot = XCUIScreen.main.screenshot()
        if attach {
            let attachment = XCTAttachment(screenshot: shot)
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        return shot
    }

    private func tapScreen(_ app: XCUIApplication, _ dx: CGFloat, _ dy: CGFloat) {
        app.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: dy)).tap()
    }

    /// Map a point in virtual canvas pixels (letterboxed aspect-fit) to a screen tap.
    private func tapVirtual(_ app: XCUIApplication, x: CGFloat, y: CGFloat, vw: CGFloat, vh: CGFloat) {
        let stage = app.descendants(matching: .any)["native-game"].firstMatch
        let frame = stage.exists && stage.frame.width > 20 ? stage.frame : app.frame
        let scale = min(frame.width / vw, frame.height / vh)
        let originX = frame.minX + (frame.width - vw * scale) / 2
        let originY = frame.minY + (frame.height - vh * scale) / 2
        let point = CGPoint(x: originX + x * scale, y: originY + y * scale)
        let local = CGPoint(x: point.x - app.frame.minX, y: point.y - app.frame.minY)
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: local.x, dy: local.y)).tap()
    }

    private func assertNoNativeError(_ app: XCUIApplication, _ context: String) {
        let error = app.descendants(matching: .any)["native-error"].firstMatch
        if error.exists {
            capture("native-error-\(context)")
            XCTFail("Native engine reported error at \(context): \(error.label)")
        }
    }

    private func launchAndRun(_ zipName: String) throws -> XCUIApplication {
        guard let url = Bundle(for: RealGameTests.self).url(forResource: zipName, withExtension: "zip") else {
            throw NSError(domain: "RealGameTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing resource \(zipName).zip"])
        }
        let app = XCUIApplication()
        app.launchEnvironment["ZERO_TEST_STORE"] = UUID().uuidString
        app.launchEnvironment["ZERO_TEST_ARCHIVE_PATH"] = url.path
        app.launchArguments = ["-UITests", "-TestImport", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()

        let select = app.buttons["select-file"]
        guard select.waitForExistence(timeout: 45) else {
            capture("no-select-file-\(zipName)")
            XCTFail("select-file button not found")
            return app
        }
        select.tap()

        let tile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'game-'")).firstMatch
        var imported = false
        for _ in 0..<120 {
            if tile.exists { imported = true; break }
            let alert = app.alerts.firstMatch
            if alert.exists {
                capture("import-alert-\(zipName)")
                let texts = alert.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
                XCTFail("Import alert for \(zipName): \(texts)")
                return app
            }
            Thread.sleep(forTimeInterval: 1.0)
        }
        guard imported else {
            capture("import-timeout-\(zipName)")
            XCTFail("Timed out importing \(zipName).zip")
            return app
        }
        capture("imported-\(zipName)")
        tile.tap()

        let launch = app.buttons["launch"]
        guard launch.waitForExistence(timeout: 25) else {
            capture("launch-issue-\(zipName)")
            XCTFail("Game \(zipName) imported without launch button (launchIssue non-nil)")
            return app
        }
        launch.tap()

        let run = app.buttons["native-run"]
        guard run.waitForExistence(timeout: 15) else {
            capture("native-run-missing-\(zipName)")
            XCTFail("native-run button missing for \(zipName)")
            return app
        }
        run.tap()
        XCTAssertTrue(app.descendants(matching: .any)["native-game"].firstMatch.waitForExistence(timeout: 15))
        return app
    }

    private func openMenuCommand(_ app: XCUIApplication, _ title: String) {
        let menu = app.buttons["port-menu"].firstMatch.exists ? app.buttons["port-menu"].firstMatch : app.buttons["游戏操作"].firstMatch
        if menu.waitForExistence(timeout: 8) {
            menu.tap()
        } else {
            let fallback = app.buttons.matching(NSPredicate(format: "identifier == 'ellipsis' OR label == 'ellipsis'")).firstMatch
            if fallback.exists { fallback.tap() } else {
                XCTFail("Port operation menu button not found")
                return
            }
        }
        Thread.sleep(forTimeInterval: 0.6)
        let candidates = [app.menuItems[title].firstMatch, app.buttons[title].firstMatch, app.staticTexts[title].firstMatch]
        if let entry = candidates.first(where: { $0.exists }) {
            entry.tap()
        } else {
            capture("menu-item-missing-\(title)")
            XCTFail("Port menu item not found: \(title)")
        }
    }

    func testRenpyTheQuestion() throws {
        let app = try launchAndRun("RenPy")
        defer { app.terminate() }

        // Ren'Py 8.5 Python bootstrap on simulator can take tens of seconds.
        var bootShot = capture("renpy-00-early")
        for _ in 0..<18 {
            Thread.sleep(forTimeInterval: 3)
            assertNoNativeError(app, "boot")
            bootShot = capture("renpy-boot-probe", attach: false)
            if brightness(bootShot) > 14 { break }
        }
        let menuShot = capture("renpy-01-main-menu")
        XCTAssertGreaterThan(brightness(menuShot), 14, "Ren'Py main menu never rendered a visible frame")

        // Main menu navigation vbox: first item is "Start" (x ~ 40..190, y ~ 225..280 of 1280x720).
        var entered = false
        for y in [CGFloat(246), CGFloat(268), CGFloat(228)] {
            tapVirtual(app, x: 120, y: y, vw: 1280, vh: 720)
            Thread.sleep(forTimeInterval: 4)
            let now = capture("renpy-start-probe-\(Int(y))", attach: false)
            if meanDiff(menuShot, now) > 4 { entered = true; break }
        }
        XCTAssertTrue(entered, "Clicking Ren'Py main menu Start produced no visible change")

        // Advance the opening lecture/university lines toward the first choice menu.
        for _ in 0..<7 {
            tapVirtual(app, x: 640, y: 360, vw: 1280, vh: 720)
            Thread.sleep(forTimeInterval: 1.2)
        }
        capture("renpy-02-before-choice")
        tapVirtual(app, x: 640, y: 330, vw: 1280, vh: 720)
        Thread.sleep(forTimeInterval: 3)
        tapVirtual(app, x: 640, y: 360, vw: 1280, vh: 720)
        Thread.sleep(forTimeInterval: 2)
        let branchShot = capture("renpy-03-after-branch")
        assertNoNativeError(app, "branch")

        // quick_menu overlay has 8 buttons centered at bottom; Q.Save (6th) ~765, Q.Load (7th) ~903, y ~695.
        tapVirtual(app, x: 640, y: 360, vw: 1280, vh: 720)
        Thread.sleep(forTimeInterval: 1.5)
        let beforeSave = capture("renpy-04-before-save")

        tapVirtual(app, x: 765, y: 695, vw: 1280, vh: 720)
        Thread.sleep(forTimeInterval: 2.5)
        capture("renpy-05-after-qsave")

        for _ in 0..<4 {
            tapVirtual(app, x: 640, y: 360, vw: 1280, vh: 720)
            Thread.sleep(forTimeInterval: 1.4)
        }
        let advanced = capture("renpy-06-advanced")

        tapVirtual(app, x: 903, y: 695, vw: 1280, vh: 720)
        Thread.sleep(forTimeInterval: 5)
        let restored = capture("renpy-07-after-qload")

        assertNoNativeError(app, "save-load")
        let change = meanDiff(beforeSave, advanced)
        let backToSaved = meanDiff(beforeSave, restored)
        let stayAtAdvanced = meanDiff(advanced, restored)
        print("RENDPY_DIFF branch=\(meanDiff(bootShot, branchShot)) change=\(change) backToSaved=\(backToSaved) stayAtAdvanced=\(stayAtAdvanced)")
        XCTAssertGreaterThan(change, 0.6, "Advancing dialogue after Q.Save did not change the screen")
        XCTAssertLessThan(backToSaved, stayAtAdvanced, "Q.Load did not return closer to saved state than leaving current state")
    }

    func testOnsNarcissu() throws {
        let app = try launchAndRun("ONS")
        defer { app.terminate() }

        var title = capture("ons-00-early")
        for _ in 0..<20 {
            Thread.sleep(forTimeInterval: 3)
            assertNoNativeError(app, "title")
            title = capture("ons-title-probe", attach: false)
            if brightness(title) > 18 { break }
        }
        let titleShot = capture("ons-01-title")
        XCTAssertGreaterThan(brightness(titleShot), 18, "Narcissu title screen did not render")

        // Title buttons at mode800: btn 2 (start without voice) rect 594,396 size 149x14 -> center (668,403).
        tapVirtual(app, x: 668, y: 403, vw: 800, vh: 600)
        Thread.sleep(forTimeInterval: 5)
        let introShot = capture("ons-02-intro")
        XCTAssertGreaterThan(meanDiff(titleShot, introShot), 3, "Clicking Narcissu Start did not leave title screen")

        for _ in 0..<12 {
            tapVirtual(app, x: 300, y: 450, vw: 800, vh: 600)
            Thread.sleep(forTimeInterval: 1.4)
        }
        let dialogueShot = capture("ons-03-dialogue")
        assertNoNativeError(app, "dialogue")

        for _ in 0..<2 {
            tapVirtual(app, x: 300, y: 450, vw: 800, vh: 600)
            Thread.sleep(forTimeInterval: 1.5)
        }
        let page2 = capture("ons-04-dialogue-more")
        let advanceDiff = meanDiff(dialogueShot, page2)
        print("ONS_DIFF intro=\(meanDiff(titleShot, introShot)) advance=\(advanceDiff)")

        // Open system rmenu via right click, then choose item 3 (Save) and slot 1.
        let beforeSave = page2
        openMenuCommand(app, "游戏菜单")
        Thread.sleep(forTimeInterval: 2.5)
        capture("ons-05-system-menu")
        tapVirtual(app, x: 402, y: 289, vw: 800, vh: 600)
        Thread.sleep(forTimeInterval: 2.5)
        capture("ons-06-save-screen")
        tapVirtual(app, x: 300, y: 129, vw: 800, vh: 600)
        Thread.sleep(forTimeInterval: 2)
        capture("ons-07-save-confirm")
        tapVirtual(app, x: 338, y: 319, vw: 800, vh: 600)
        Thread.sleep(forTimeInterval: 3)
        capture("ons-08-after-save-confirm")

        for _ in 0..<4 {
            tapVirtual(app, x: 300, y: 450, vw: 800, vh: 600)
            Thread.sleep(forTimeInterval: 1.4)
        }
        let advanced = capture("ons-09-after-advance")

        openMenuCommand(app, "游戏菜单")
        Thread.sleep(forTimeInterval: 2.5)
        capture("ons-10-system-menu-again")
        tapVirtual(app, x: 402, y: 309, vw: 800, vh: 600)
        Thread.sleep(forTimeInterval: 2.5)
        capture("ons-11-load-screen")
        tapVirtual(app, x: 300, y: 129, vw: 800, vh: 600)
        Thread.sleep(forTimeInterval: 2)
        capture("ons-12-load-confirm")
        tapVirtual(app, x: 338, y: 319, vw: 800, vh: 600)
        Thread.sleep(forTimeInterval: 5)
        let restored = capture("ons-13-after-load")

        assertNoNativeError(app, "save-load")
        let change = meanDiff(beforeSave, advanced)
        let backToSaved = meanDiff(beforeSave, restored)
        let stayAtAdvanced = meanDiff(advanced, restored)
        print("ONS_DIFF_SAVE change=\(change) backToSaved=\(backToSaved) stayAtAdvanced=\(stayAtAdvanced)")
        XCTAssertGreaterThan(change, 0.5, "Narcissu screen did not advance after saving")
        XCTAssertLessThan(backToSaved, stayAtAdvanced, "ONS load did not restore closer to the saved screen")
    }

    func testKiriKiriKAG3() throws {
        let app = try launchAndRun("KiriKiri")
        defer { app.terminate() }

        var menuShot = capture("kag-00-early")
        for _ in 0..<20 {
            Thread.sleep(forTimeInterval: 3)
            assertNoNativeError(app, "startup")
            menuShot = capture("kag-menu-probe", attach: false)
            if brightness(menuShot) > 16 { break }
        }
        let initial = capture("kag-01-menu")
        XCTAssertGreaterThan(brightness(initial), 16, "KAG3 menu did not render")

        // Menu links are rendered in the center column on the message layer. Clicking non-link
        // text on an @s link-wait screen is a no-op, so probe link rows until a section opens.
        var entered = false
        let xs: [CGFloat] = [0.5, 0.38]
        let ys: [CGFloat] = [0.22, 0.29, 0.36, 0.43, 0.50, 0.57, 0.64]
        for x in xs {
            for y in ys {
                tapScreen(app, x, y)
                Thread.sleep(forTimeInterval: 2.5)
                let now = capture("kag-link-probe-\(Int(x * 100))-\(Int(y * 100))", attach: false)
                if meanDiff(initial, now) > 5 { entered = true; break }
            }
            if entered { break }
        }
        XCTAssertTrue(entered, "No KAG3 menu link opened a scenario section")

        for _ in 0..<4 {
            tapScreen(app, 0.5, 0.85)
            Thread.sleep(forTimeInterval: 1.4)
        }
        let beforeSave = capture("kag-02-before-save")

        let saveButton = app.buttons["krkr-save"]
        XCTAssertTrue(saveButton.waitForExistence(timeout: 15), "KiriKiri save control not attached")
        saveButton.tap()
        Thread.sleep(forTimeInterval: 3)
        capture("kag-03-after-save")

        for _ in 0..<4 {
            tapScreen(app, 0.5, 0.85)
            Thread.sleep(forTimeInterval: 1.4)
        }
        let advanced = capture("kag-04-advanced")

        let loadButton = app.buttons["krkr-load"]
        XCTAssertTrue(loadButton.waitForExistence(timeout: 10))
        loadButton.tap()
        Thread.sleep(forTimeInterval: 5)
        let restored = capture("kag-05-after-load")
        assertNoNativeError(app, "save-load")

        let change = meanDiff(beforeSave, advanced)
        let backToSaved = meanDiff(beforeSave, restored)
        let stayAtAdvanced = meanDiff(advanced, restored)
        print("KAG_DIFF change=\(change) backToSaved=\(backToSaved) stayAtAdvanced=\(stayAtAdvanced)")
        XCTAssertGreaterThan(change, 0.5, "KAG3 scenario did not advance after bookmark save")
        XCTAssertLessThan(backToSaved, stayAtAdvanced, "KAG3 bookmark load did not restore the saved state")

        let exitButton = app.buttons["krkr-exit"]
        XCTAssertTrue(exitButton.waitForExistence(timeout: 10))
        exitButton.tap()
        XCTAssertTrue(app.buttons["launch"].waitForExistence(timeout: 20), "krkr-exit did not dismiss back to game info")
    }
}
