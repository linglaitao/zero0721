import CoreGraphics
import SwiftData
import XCTest
@testable import Zero0721

final class CoverAndDialTests: XCTestCase {
    func testSpeedDialSnappingDirectionAndSafeArea() throws {
        let landscapeSafe = CGRect(x: 47, y: 0, width: 780, height: 370)
        XCTAssertEqual(SpeedDialGeometry.side(forReleaseX: 120, width: landscapeSafe.width), .left)
        XCTAssertEqual(SpeedDialGeometry.side(forReleaseX: 700, width: landscapeSafe.width), .right)

        for side in [SpeedDialSide.left, .right] {
            for ratio: CGFloat in [-1, 0, 0.5, 1, 2] {
                let anchor = SpeedDialGeometry.anchor(side: side, yRatio: ratio, in: landscapeSafe)
                if side == .left {
                    XCTAssertEqual(anchor.x, landscapeSafe.minX + SpeedDialGeometry.mainDiameter / 2 + SpeedDialGeometry.edgeMargin, accuracy: 0.5)
                } else {
                    XCTAssertEqual(anchor.x, landscapeSafe.maxX - SpeedDialGeometry.mainDiameter / 2 - SpeedDialGeometry.edgeMargin, accuracy: 0.5)
                }
                let halfMain = SpeedDialGeometry.mainDiameter / 2
                XCTAssertGreaterThanOrEqual(anchor.y, landscapeSafe.minY + halfMain)
                XCTAssertLessThanOrEqual(anchor.y, landscapeSafe.maxY - halfMain)

                let centers = SpeedDialGeometry.childCenters(count: 5, side: side, anchor: anchor, in: landscapeSafe)
                XCTAssertEqual(centers.count, 5)
                for (index, point) in centers.enumerated() {
                    XCTAssertGreaterThanOrEqual(point.x - SpeedDialGeometry.childDiameter / 2, landscapeSafe.minX)
                    XCTAssertLessThanOrEqual(point.x + SpeedDialGeometry.childDiameter / 2, landscapeSafe.maxX)
                    XCTAssertGreaterThanOrEqual(point.y - SpeedDialGeometry.childDiameter / 2, landscapeSafe.minY)
                    XCTAssertLessThanOrEqual(point.y + SpeedDialGeometry.childDiameter / 2, landscapeSafe.maxY)
                    let distance = hypot(Double(point.x - anchor.x), Double(point.y - anchor.y))
                    let minDistance = Double(SpeedDialGeometry.mainDiameter / 2 + SpeedDialGeometry.childDiameter / 2)
                    XCTAssertGreaterThan(distance, minDistance, "child overlaps main button at index \(index)")
                    if index > 0 { XCTAssertLessThanOrEqual(centers[index - 1].y, point.y) }
                }
                let meanOffsetX = centers.map { $0.x - anchor.x }.reduce(0, +) / CGFloat(centers.count)
                if side == .left {
                    XCTAssertGreaterThan(meanOffsetX, 0, "left docked dial must fan inward (right)")
                } else {
                    XCTAssertLessThan(meanOffsetX, 0, "right docked dial must fan inward (left)")
                }
            }
        }
    }

    func testSpeedDialRecomputesAcrossRotation() {
        let landscape = CGRect(x: 47, y: 0, width: 780, height: 370)
        let portrait = CGRect(x: 0, y: 59, width: 390, height: 775)
        let left = SpeedDialGeometry.anchor(side: .left, yRatio: 0.56, in: landscape)
        let rotated = SpeedDialGeometry.anchor(side: .left, yRatio: SpeedDialGeometry.clampedRatio(y: left.y, in: landscape), in: portrait)
        XCTAssertEqual(rotated.x, portrait.minX + SpeedDialGeometry.mainDiameter / 2 + SpeedDialGeometry.edgeMargin, accuracy: 0.5)
        XCTAssertGreaterThan(rotated.y, portrait.minY)
        XCTAssertLessThan(rotated.y, portrait.maxY)
        XCTAssertEqual(SpeedDialGeometry.clampedRatio(y: left.y, in: landscape), 0.56, accuracy: 0.001)
    }

    @MainActor
    func testCoverPersistenceAndRoundTrip() async throws {
        let container = try ModelContainer(for: Game.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let id = UUID()
        let installation = Installation(
            id: id,
            metadata: Metadata(title: "封面测试作品", studio: "测试", summary: "", category: nil, version: nil, cover: nil, ratio: nil),
            entry: "cover.ink.json",
            engine: .ink,
            problem: nil
        )
        let game = Game(installation)
        let context = container.mainContext
        context.insert(game)
        try context.save()
        defer {
            context.delete(game)
            try? context.save()
            try? FileManager.default.removeItem(at: game.folder)
        }
        XCTAssertFalse(CoverStore.hasLocalCover(game))

        var pixels = [UInt8](repeating: 200, count: 16 * 16 * 4)
        let provider = try XCTUnwrap(CGDataProvider(data: Data(pixels) as CFData))
        pixels.removeAll()
        let cg = try XCTUnwrap(CGImage(width: 16, height: 16, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 64,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        try FileManager.default.createDirectory(at: game.resourceRoot, withIntermediateDirectories: true)
        XCTAssertTrue(CoverStore.save(cg, for: game))
        try context.save()

        XCTAssertEqual(game.coverPath, CoverStore.localFileName)
        XCTAssertTrue(CoverStore.hasLocalCover(game))
        let fetched = try XCTUnwrap(context.fetch(FetchDescriptor<Game>()).first)
        XCTAssertEqual(fetched.coverPath, CoverStore.localFileName)
        XCTAssertEqual(fetched.cover?.lastPathComponent, CoverStore.localFileName)
        XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(fetched.cover).path))
    }
}
