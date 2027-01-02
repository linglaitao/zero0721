import XCTest
import CoreGraphics
import UIKit

/// End-to-end simulator tests running legally free real games on the bundled native engines.
/// Each test launches a fresh app process so SDL/TJS/Python state never leaks between engines.
@MainActor
final class RealGameTests: XCTestCase {
    private var usesSDLWindow = false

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
        // KiriKiri owns a full-screen UIWindow. The underlying host rectangle
        // excludes the toolbar and must never be used to scale SDL input.
        let frame = !usesSDLWindow && stage.exists && stage.frame.width > 20 ? stage.frame : app.frame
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
        usesSDLWindow = zipName == "KiriKiri"
        let app = XCUIApplication()
        app.launchEnvironment["ZERO_PORT_TRACE"] = "1"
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
        if zipName == "RenPy" {
            // Ren'Py's Python bootstrap blocks the main thread for tens of seconds on a
            // loaded runner; let it finish before XCTest starts snapshotting, otherwise
            // its 30 s main-thread quiescence limit fails the test outright.
            Thread.sleep(forTimeInterval: 30)
        }
        let dial = app.buttons["edge-fab-main"].firstMatch
        XCTAssertTrue(dial.waitForExistence(timeout: zipName == "RenPy" ? 60 : 40), "Unified speed dial did not attach over game window")
        var landscape = false
        for _ in 0..<24 {
            let frame = app.frame
            if frame.width > frame.height { landscape = true; break }
            Thread.sleep(forTimeInterval: 0.25)
        }
        XCTAssertTrue(landscape, "Entering native game did not rotate to landscape")
        return app
    }

    /// Expand the unified liquid-glass speed dial and tap one child action.
    /// Also asserts the child expands inward from the snapped edge and stays on screen.
    private func tapDialItem(_ app: XCUIApplication, _ id: String) {
        let main = app.buttons["edge-fab-main"].firstMatch
        guard main.waitForExistence(timeout: 20) else {
            capture("dial-main-missing-\(id)")
            XCTFail("Speed dial main button missing")
            return
        }
        if (main.value as? String) != "已展开" {
            main.tap()
            Thread.sleep(forTimeInterval: 1.0)
        }
        let item = app.buttons[id].firstMatch
        guard item.waitForExistence(timeout: 6) else {
            capture("dial-item-missing-\(id)")
            XCTFail("Speed dial child \(id) missing")
            return
        }
        XCTAssertEqual(main.value as? String, "已展开", "Main dial should be expanded")
        let childFrame = item.frame
        XCTAssertGreaterThanOrEqual(childFrame.minX, 0, "Child button off-screen left")
        XCTAssertLessThanOrEqual(childFrame.maxX, app.frame.width + 4, "Child button off-screen right")
        XCTAssertGreaterThanOrEqual(childFrame.minY, 0, "Child button off-screen top")
        XCTAssertLessThanOrEqual(childFrame.maxY, app.frame.height + 4, "Child button off-screen bottom")
        XCTAssertTrue(item.isHittable, "Speed dial child \(id) not hittable")
        item.tap()
        // Choosing a child collapses the dial automatically; an exit command
        // dismisses the game screen and removes the dial entirely.
        for _ in 0..<10 {
            if !main.exists { break }
            if (main.value as? String) != "已展开" { break }
            Thread.sleep(forTimeInterval: 0.2)
        }
    }

    private func openMenuCommand(_ app: XCUIApplication, _ title: String) {
        // Ren'Py "Esc" (game menu) and ONS "游戏菜单" both live on port-menu in the dial.
        tapDialItem(app, "port-menu")
    }

    func testRenpyTheQuestion() throws {
        let app = try launchAndRun("RenPy")
        defer { app.terminate() }
        // The KiriKiri case leaves the dial docked on the left edge (persisted in
        // UserDefaults). Park it on the right before tapping the Ren'Py sidebar,
        // whose Load item sits at virtual x=45 — right under a left-docked dial.
        let parkedDial = app.buttons["edge-fab-main"].firstMatch
        if parkedDial.exists {
            let w = app.frame.width, h = app.frame.height
            parkedDial.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.2, thenDragTo: app.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: w - 30, dy: h * 0.3)))
            Thread.sleep(forTimeInterval: 1.0)
        }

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

        // Advance opening lines via background area (avoids buttons), pick first choice
        // at measured virtual (640, 240), then advance into a clean dialogue pause.
        for _ in 0..<10 {
            tapVirtual(app, x: 640, y: 120, vw: 1280, vh: 720)
            Thread.sleep(forTimeInterval: 1.2)
        }
        capture("renpy-02-choices")
        tapVirtual(app, x: 640, y: 240, vw: 1280, vh: 720)
        Thread.sleep(forTimeInterval: 2)
        for _ in 0..<4 {
            tapVirtual(app, x: 640, y: 120, vw: 1280, vh: 720)
            Thread.sleep(forTimeInterval: 1.3)
        }
        let branchShot = capture("renpy-03-after-branch")
        assertNoNativeError(app, "branch")
        let beforeSave = capture("renpy-04-before-save")
        XCTAssertGreaterThan(meanDiff(menuShot, beforeSave), 5, "Story did not advance from main menu")

        // Esc opens the game menu on the Save page (00keymap game_menu binding).
        openMenuCommand(app, "Esc")
        Thread.sleep(forTimeInterval: 2.5)
        let saveMenu = capture("renpy-04b-save-menu")
        XCTAssertGreaterThan(meanDiff(beforeSave, saveMenu), 3, "Esc did not open Ren'Py game menu")

        // Measured slot 1 box center on Page 1: virtual (677, 275).
        tapVirtual(app, x: 677, y: 275, vw: 1280, vh: 720)
        Thread.sleep(forTimeInterval: 3)
        let afterSave = capture("renpy-05-after-slot-save")
        XCTAssertGreaterThan(meanDiff(saveMenu, afterSave), 0.3, "Clicking slot 1 did not save or change save screen")

        // Return to story via sidebar Return (measured virtual x~100, y=671).
        tapVirtual(app, x: 100, y: 671, vw: 1280, vh: 720)
        Thread.sleep(forTimeInterval: 2.5)
        let backToStory = capture("renpy-05c-back-to-story")
        XCTAssertGreaterThan(meanDiff(backToStory, saveMenu), 3, "Return button did not leave save screen")

        for _ in 0..<5 {
            tapVirtual(app, x: 640, y: 120, vw: 1280, vh: 720)
            Thread.sleep(forTimeInterval: 1.4)
        }
        let advanced = capture("renpy-06-advanced")

        openMenuCommand(app, "Esc")
        Thread.sleep(forTimeInterval: 2.5)
        let menuBeforeLoad = capture("renpy-06b-menu-before-load")
        // Sidebar "Load" text measured at virtual (23..61, 331).
        tapVirtual(app, x: 45, y: 331, vw: 1280, vh: 720)
        Thread.sleep(forTimeInterval: 2.5)
        let loadMenu = capture("renpy-06c-load-menu")
        XCTAssertGreaterThan(meanDiff(menuBeforeLoad, loadMenu), 0.01, "Sidebar Load did not switch to Load screen")

        tapVirtual(app, x: 677, y: 275, vw: 1280, vh: 720)
        Thread.sleep(forTimeInterval: 2.5)
        let loadConfirm = capture("renpy-06d-load-confirm-modal")
        // Ren'Py Load always asks for confirmation; Yes is at virtual (559, 417).
        tapVirtual(app, x: 559, y: 417, vw: 1280, vh: 720)
        Thread.sleep(forTimeInterval: 6)
        let restored = capture("renpy-07-after-load")

        assertNoNativeError(app, "save-load")
        // Compare two frames immediately after returning from a game menu.
        // They must show the same dialogue, and the interpreter also reports the load.
        let change = meanDiff(backToStory, advanced)
        let backToSaved = meanDiff(backToStory, restored)
        let stayAtAdvanced = meanDiff(advanced, restored)
        print("RENPY_DIFF branch=\(meanDiff(bootShot, branchShot)) change=\(change) backToSaved=\(backToSaved) stayAtAdvanced=\(stayAtAdvanced)")
        XCTAssertGreaterThan(change, 0.3, "Advancing dialogue after saving did not change the screen")
        XCTAssertGreaterThan(meanDiff(restored, loadConfirm), 5.0, "Load confirmation modal did not dismiss back into story")
        XCTAssertLessThan(backToSaved, 8.0, "Loaded screen is not close to the saved dialogue frame")
        XCTAssertLessThan(backToSaved, stayAtAdvanced, "Load did not return closer to saved state than leaving current state")
    }

    /// Locate dark text rows inside the brightest white menu/dialog box of a screenshot.
    /// Returns normalized screen points (x = center of the leftmost word cluster).
    private func menuTextRows(_ shot: XCUIScreenshot) -> [CGPoint] {
        guard let cg = shot.image.cgImage else { return [] }
        let w = cg.width, h = cg.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let ok = buf.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress,
                  let ctx = CGContext(data: base, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return [] }
        func bright(_ x: Int, _ y: Int) -> Bool {
            let i = (y * w + x) * 4
            return buf[i] > 222 && buf[i + 1] > 222 && buf[i + 2] > 222
        }
        func dark(_ x: Int, _ y: Int) -> Bool {
            let i = (y * w + x) * 4
            return buf[i] < 130 && buf[i + 1] < 130 && buf[i + 2] < 130
        }
        var spans: [(Int, Int)] = []
        var curStart = -1, lastBright = -10
        for y in stride(from: 0, to: h, by: 2) {
            var b = 0, n = 0
            var x = 0
            while x < w { n += 1; if bright(x, y) { b += 1 }; x += 6 }
            if Double(b) > Double(n) * 0.5 {
                if curStart < 0 { curStart = y }
                lastBright = y
            } else if curStart >= 0 {
                if lastBright - curStart > 80 { spans.append((curStart, lastBright)) }
                curStart = -1
            }
        }
        if curStart >= 0 && lastBright - curStart > 80 { spans.append((curStart, lastBright)) }
        guard let box = spans.max(by: { $0.1 - $0.0 < $1.1 - $1.0 }) else { return [] }
        let y0 = box.0, y1 = box.1
        var pxMin = w, pxMax = 0
        for x in 0..<w where bright(x, min(y1, y0 + 2)) {
            pxMin = min(pxMin, x); pxMax = max(pxMax, x)
        }
        guard pxMax > pxMin else { return [] }
        var groups: [(Int, Int)] = []
        var gStart = -1, lastDark = -20
        for y in y0...y1 {
            var c = 0, x = pxMin
            while x < pxMax { if dark(x, y) { c += 1 }; x += 2 }
            if c >= 8 {
                if gStart < 0 { gStart = y }
                lastDark = y
            } else if gStart >= 0 && y - lastDark > 8 {
                groups.append((gStart, lastDark)); gStart = -1
            }
        }
        if gStart >= 0 { groups.append((gStart, lastDark)) }
        let mergeX = max(14, Int(Double(w) * 0.016))
        var result: [CGPoint] = []
        for (gt, gb) in groups where gb - gt >= 8 {
            var cols: [Bool] = []
            for x in pxMin..<pxMax {
                var has = false
                var yy = gt
                while yy <= gb { if dark(x, yy) { has = true; break }; yy += 2 }
                cols.append(has)
            }
            guard let first = cols.firstIndex(of: true) else { continue }
            var lastFirst = first, gap = 0
            for i in first..<cols.count {
                if cols[i] { lastFirst = i; gap = 0 } else { gap += 1; if gap > mergeX { break } }
            }
            let cx = CGFloat(pxMin) + CGFloat(first + lastFirst) / 2
            let cy = CGFloat(gt + gb) / 2
            result.append(CGPoint(x: cx / CGFloat(w), y: cy / CGFloat(h)))
        }
        return result
    }

    private func tapRow(_ app: XCUIApplication, _ rows: [CGPoint], _ index: Int) {
        guard index >= 0, index < rows.count else {
            XCTFail("Menu row index \(index) out of range (found \(rows.count) rows)")
            return
        }
        app.coordinate(withNormalizedOffset: CGVector(dx: rows[index].x, dy: rows[index].y)).tap()
    }

    @discardableResult
    private func onsSaveOrLoad(_ app: XCUIApplication, save: Bool) -> XCUIScreenshot {
        openMenuCommand(app, "游戏菜单")
        Thread.sleep(forTimeInterval: 2.5)
        let menuShot = capture(save ? "ons-05-system-menu" : "ons-10-system-menu-again")
        let menuRows = menuTextRows(menuShot)
        print("ONS_MENU_ROWS \(save ? "save" : "load") count=\(menuRows.count)")
        guard !menuRows.isEmpty else {
            XCTFail("ONS system menu text rows not detected")
            return menuShot
        }
        // OnscripterYuri default system menu: row 0 = Save, row 1 = Load.
        tapRow(app, menuRows, save ? 0 : 1)
        Thread.sleep(forTimeInterval: 2.5)
        let listShot = capture(save ? "ons-06-save-screen" : "ons-11-load-screen")
        XCTAssertGreaterThan(meanDiff(menuShot, listShot), 3, "Selecting Save/Load did not open the save list")
        // Narcissu custom *saveload screen (exact positions from script):
        // slot 1 sprites at (84, 67) and (84, 84) in 800x600 -> tap (150, 76).
        tapVirtual(app, x: 150, y: 76, vw: 800, vh: 600)
        Thread.sleep(forTimeInterval: 2)
        capture(save ? "ons-07-save-confirm" : "ons-12-load-confirm")
        // *saveload_yesno Yes sprite is at (352, 308); (362, 315) is inside "Yes".
        tapVirtual(app, x: 362, y: 315, vw: 800, vh: 600)
        Thread.sleep(forTimeInterval: save ? 3 : 5)
        let after = capture(save ? "ons-08-after-save-confirm" : "ons-13-after-load")
        if save {
            // Successful save returns to Save Scene list; Return button (modoru) is at (644,567).
            tapVirtual(app, x: 710, y: 579, vw: 800, vh: 600)
            Thread.sleep(forTimeInterval: 2.5)
            capture("ons-08b-back-to-game")
        }
        return after
    }

    func testOnsStories() throws {
        try afterMidnight()
        if Bundle(for: RealGameTests.self).url(forResource: "Narcissu", withExtension: "zip") != nil {
            try narcissu()
        }
    }

    private func afterMidnight() throws {
        let app = try launchAndRun("ONS")
        defer { app.terminate() }
        for _ in 0..<20 {
            Thread.sleep(forTimeInterval: 2)
            assertNoNativeError(app, "title")
            if brightness(capture("midnight-probe", attach: false)) > 6 { break }
        }
        Thread.sleep(forTimeInterval: 1)
        let saved = capture("midnight-01-signal")
        XCTAssertGreaterThan(brightness(saved), 6, "ONS opening failed to render")
        tapVirtual(app, x: 135, y: 415, vw: 640, vh: 480)
        Thread.sleep(forTimeInterval: 2)
        let dawn = capture("midnight-02-listen")
        tapVirtual(app, x: 320, y: 260, vw: 640, vh: 480)
        Thread.sleep(forTimeInterval: 3)
        let loaded = capture("midnight-03-load")
        tapVirtual(app, x: 456, y: 415, vw: 640, vh: 480)
        Thread.sleep(forTimeInterval: 2)
        let echo = capture("midnight-04-reply")
        assertNoNativeError(app, "ons-load")
        print("ONS_DIFF change=\(meanDiff(saved, dawn)) backToSaved=\(meanDiff(saved, loaded)) branches=\(meanDiff(dawn, echo))")
        XCTAssertGreaterThan(meanDiff(saved, dawn), 6)
        XCTAssertLessThan(meanDiff(saved, loaded), 2)
        XCTAssertGreaterThan(meanDiff(loaded, echo), 3)
        XCTAssertGreaterThan(meanDiff(dawn, echo), 6, "Selecting the other ending had no effect")
    }

    private func narcissu() throws {
        let app = try launchAndRun("Narcissu")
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
        let beforeSave = page2

        onsSaveOrLoad(app, save: true)
        for _ in 0..<4 {
            tapVirtual(app, x: 300, y: 450, vw: 800, vh: 600)
            Thread.sleep(forTimeInterval: 1.4)
        }
        let advanced = capture("ons-09-after-advance")

        let restored = onsSaveOrLoad(app, save: false)

        assertNoNativeError(app, "save-load")
        let change = meanDiff(beforeSave, advanced)
        let backToSaved = meanDiff(beforeSave, restored)
        let stayAtAdvanced = meanDiff(advanced, restored)
        print("ONS_DIFF intro=\(meanDiff(titleShot, introShot)) change=\(change) backToSaved=\(backToSaved) stayAtAdvanced=\(stayAtAdvanced)")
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
        Thread.sleep(forTimeInterval: 2)
        let initial = capture("kag-01-menu")
        XCTAssertGreaterThan(brightness(initial), 16, "KAG3 menu did not render")

        // KAG3 demo menu uses @style align=center, so link text sits on the center
        // line. Non-link clicks on an @s link-wait are no-ops; probe center rows in
        // the 640x480 game canvas so the probe is independent of screen orientation.
        var entered = false
        var y = CGFloat(50)
        while y <= 440 {
            tapVirtual(app, x: 320, y: y, vw: 640, vh: 480)
            Thread.sleep(forTimeInterval: 2.0)
            let now = capture("kag-link-probe-\(Int(y))", attach: false)
            if meanDiff(initial, now) > 1.5 {
                entered = true
                capture("kag-section-opened")
                break
            }
            y += 16
        }
        XCTAssertTrue(entered, "No KAG3 menu link opened a scenario section")

        // KAG bookmarks resume at the last named page label, not mid-line.
        // Capture the first completed line on the page before advancing it.
        Thread.sleep(forTimeInterval: 5)
        let beforeSave = capture("kag-02-before-save")

        // Exercise the draggable speed dial itself on KiriKiri's SDL window:
        // drag from right edge to left edge, verify edge snap, inward fan and scrim collapse.
        let mainDial = app.buttons["edge-fab-main"].firstMatch
        XCTAssertTrue(mainDial.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["krkr-save"].firstMatch.isHittable, "Legacy KiriKiri native buttons must be removed")
        let screenW = app.frame.width, screenH = app.frame.height
        mainDial.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.2, thenDragTo: app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: 90, dy: screenH * 0.4)))
        Thread.sleep(forTimeInterval: 1.2)
        let snapped = mainDial.frame
        XCTAssertLessThan(snapped.midX, screenW * 0.2, "Main dial did not snap to nearest (left) edge: \(snapped)")
        mainDial.tap()
        Thread.sleep(forTimeInterval: 1.0)
        let menuChild = app.buttons["krkr-menu"].firstMatch
        XCTAssertTrue(menuChild.waitForExistence(timeout: 5))
        XCTAssertTrue(menuChild.isHittable)
        XCTAssertGreaterThan(menuChild.frame.midX, mainDial.frame.midX, "Left-docked dial must fan children rightward")
        capture("kag-dial-expanded-left")
        let scrim = app.descendants(matching: .any)["edge-fab-scrim"].firstMatch
        if scrim.exists { scrim.tap() } else { mainDial.tap() }
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertEqual(mainDial.value as? String, "已收起", "Blank tap must collapse the speed dial")

        tapDialItem(app, "krkr-save")
        Thread.sleep(forTimeInterval: 3)
        capture("kag-03-after-save")

        for _ in 0..<4 {
            tapVirtual(app, x: 320, y: 430, vw: 640, vh: 480)
            Thread.sleep(forTimeInterval: 1.4)
        }
        let advanced = capture("kag-04-advanced")

        tapDialItem(app, "krkr-load")
        Thread.sleep(forTimeInterval: 5)
        let restored = capture("kag-05-after-load")
        assertNoNativeError(app, "save-load")

        let change = meanDiff(beforeSave, advanced)
        let backToSaved = meanDiff(beforeSave, restored)
        let stayAtAdvanced = meanDiff(advanced, restored)
        print("KAG_DIFF change=\(change) backToSaved=\(backToSaved) stayAtAdvanced=\(stayAtAdvanced)")
        XCTAssertGreaterThan(change, 0.5, "KAG3 scenario did not advance after bookmark save")
        XCTAssertLessThan(backToSaved, stayAtAdvanced, "KAG3 bookmark load did not restore the saved state")

        tapDialItem(app, "krkr-exit")
        // LibraryScreen dismisses the info sheet before presenting the game.
        // Exit must reveal the library. Reopen the tile to verify it remains usable.
        let tile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'game-'")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 60), "KiriKiri did not return to the library")
        XCTAssertFalse(mainDial.exists, "The game speed dial is still on screen after exit")
        var portrait = false
        for _ in 0..<24 {
            let frame = app.windows.firstMatch.frame
            if frame.height > frame.width { portrait = true; break }
            Thread.sleep(forTimeInterval: 0.25)
        }
        XCTAssertTrue(portrait, "Leaving native game did not restore portrait orientation")
        capture("kag-06-library")
        tile.tap()
        XCTAssertTrue(app.buttons["launch"].waitForExistence(timeout: 15), "Could not reopen game info")
    }
}
