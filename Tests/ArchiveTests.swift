import XCTest
import SwiftData
@testable import Zero0721

final class ArchiveTests: XCTestCase {
    private func fixture(_ name: String, _ ext: String = "7z") throws -> URL {
        try XCTUnwrap(Bundle(for: ArchiveTests.self).url(forResource: name, withExtension: ext))
    }

    @MainActor
    private func library() throws -> Library {
        let container = try ModelContainer(for: Game.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        return Library(container: container)
    }

    @MainActor
    func testSevenZipFileImport() async throws {
        let store = try library()
        let source = try fixture("midnight")
        await store.addFile(source)
        let game = try XCTUnwrap(store.container.mainContext.fetch(FetchDescriptor<Game>()).first, store.message ?? "")
        defer { try? store.remove(game, includingSave: true) }
        XCTAssertEqual(game.engineName, Engine.suika.rawValue)
        XCTAssertEqual(game.title, "零点之后")
        XCTAssertNil(game.problem)
        XCTAssertTrue(FileManager.default.fileExists(atPath: game.resourceRoot.appending(path: "txt/init.txt").path))
        print("ARCHIVE FILE →", game.title, game.engineName, game.entry)
    }

    func testRarAndArchiveDiagnostics() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Package.extract(fixture("basic","rar"), into: root)
        let data = try Data(contentsOf: root.appending(path: "test.bin"))
        XCTAssertEqual(data.count, 1200)
        for name in ["locked", "protected"] {
            XCTAssertThrowsError(try Package.extract(fixture(name), into: root)) { error in
                XCTAssertTrue(error.localizedDescription.contains("密码"), error.localizedDescription)
            }
        }
        XCTAssertThrowsError(try Package.format(root.appending(path: "demo.7z.001"))) { error in
            XCTAssertTrue(error.localizedDescription.contains("分卷"))
        }
        let bad = root.appending(path: "broken.7z")
        try Data(contentsOf: fixture("midnight")).prefix(64).write(to: bad)
        XCTAssertThrowsError(try Package.extract(bad, into: root))
        print("ARCHIVE RAR →", data.count, "bytes; encrypted, split and truncated input rejected")
    }

    @MainActor
    func testExistingSavedArchive() async throws {
        let store = try library()
        let origin = try XCTUnwrap(URL(string: "https://www.shinnku.com/files/shinnku/0/win/test.7z"))
        let file = RemoteFile(origin: origin, name: "test.7z", member: nil)
        var saved = Transfer(id: UUID(), name: file.name, url: origin, sha256: nil, file: file)
        saved.phase = .saved
        let state = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: state); try? FileManager.default.removeItem(at: saved.folder) }
        try FileManager.default.createDirectory(at: saved.folder, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: fixture("midnight"), to: saved.archive)
        try JSONEncoder().encode([saved]).write(to: state)
        let downloads = Downloads(library: store, sessionIdentifier: "app.zero0721.test." + UUID().uuidString, stateFile: state)
        downloads.importSaved(saved)
        try await waitForImport(downloads)
        let game = try XCTUnwrap(store.container.mainContext.fetch(FetchDescriptor<Game>()).first)
        defer { try? store.remove(game, includingSave: true) }
        XCTAssertEqual(game.title, "零点之后")
        XCTAssertFalse(FileManager.default.fileExists(atPath: saved.archive.path))
        print("ARCHIVE LEGACY →", game.title, game.engineName)
    }

    @MainActor
    private func waitForImport(_ downloads: Downloads) async throws {
        for _ in 0..<420 {
            if let job = downloads.jobs.first {
                if job.phase == .done { return }
                if job.phase != .running && job.phase != .checking {
                    throw AppIssue(job.failure ?? job.phase.rawValue)
                }
            }
            try await Task.sleep(for: .milliseconds(250))
        }
        throw AppIssue("等待后台下载和解压超时")
    }

    @MainActor
    func testChineseSevenZipKiriKiriImport() async throws {
        // Real devices only have the C locale, so libarchive must convert the
        // UTF-16 7z names to UTF-8 without relying on setlocale().
        let saved = setlocale(LC_ALL, nil).map { String(cString: $0) }
        setlocale(LC_ALL, "C")
        defer { if let saved { _ = saved.withCString { setlocale(LC_ALL, $0) } } }
        let store = try library()
        let source = try fixture("witch")
        await store.addFile(source)
        let game = try XCTUnwrap(store.container.mainContext.fetch(FetchDescriptor<Game>()).first, store.message ?? "")
        defer { try? store.remove(game, includingSave: true) }
        XCTAssertEqual(game.engineName, Engine.kiri.rawValue, store.message ?? "")
        XCTAssertEqual(game.entry, "魔女的夜宴/data.xp3")
        XCTAssertEqual(game.launchIssue == nil, EngineRuntime.krkr.bundled)
        let data = game.folder.appending(path: "魔女的夜宴/data.xp3")
        XCTAssertEqual(try Data(contentsOf: data).prefix(11),
                       Data([0x58, 0x50, 0x33, 13, 10, 32, 10, 26, 139, 103, 1]))
        XCTAssertTrue(FileManager.default.fileExists(atPath: game.folder.appending(path: "魔女的夜宴/patch.tjs").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: game.folder.appending(path: "魔女的夜宴/说明.txt").path))
        print("ARCHIVE WITCH →", game.title, game.engineName, game.entry, game.launchIssue ?? "ready")
    }

    @MainActor
    func testShinnkuDirectSevenZip() async throws {
        // Public KiriKiri Z release with example startup.tjs files. No binary is launched.
        let store = try library()
        let state = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: state) }
        let downloads = Downloads(library: store, sessionIdentifier: "app.zero0721.test." + UUID().uuidString, stateFile: state)
        let name = "吉里吉里Z Ver1.4.0 リリース.7z"
        let base = try XCTUnwrap(URL(string: "https://www.shinnku.com/files/shinnku/0/tools/"))
        let origin = base.appendingPathComponent(name)
        let file = RemoteFile(origin: origin, name: name, member: nil)
        downloads.enqueue(name: name, url: origin,
                          digest: "a58da24a2e14eac102f0fd8bf66106b22ad238d17a317b8d44b65d68efb574df", file: file)
        defer { if let job = downloads.jobs.first { downloads.remove(job) } }
        try await waitForImport(downloads)
        let game = try XCTUnwrap(store.container.mainContext.fetch(FetchDescriptor<Game>()).first)
        defer { try? store.remove(game, includingSave: true) }
        XCTAssertEqual(game.key, downloads.jobs.first?.id)
        XCTAssertEqual(game.engineName, "KiriKiri")
        XCTAssertEqual(game.launchIssue == nil, EngineRuntime.krkr.bundled)
        XCTAssertTrue(game.entry.hasSuffix("startup.tjs"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: game.folder.appending(path: game.entry).path))
        print("ARCHIVE SHINNKU → SHA-256 OK →", game.title, game.engineName, game.entry)
    }

    func testArtworkMatch() throws {
        let response = #"{"results":[{"title":"Senren * Banka","titles":[{"title":"千恋＊万花"}],"aliases":[],"image":{"url":"https://t.vndb.org/cv/46/80746.jpg","sexual":0,"violence":0}}]}"#
        XCTAssertEqual(try ShinnkuCovers.pick(Data(response.utf8), query: "千恋万花")?.host, "t.vndb.org")
        XCTAssertNotNil(ShinnkuCovers.indexed("龙骑士 Bloody†Saga"))
        XCTAssertEqual(ShinnkuCovers.query("测试（已打补丁）"), "测试")
    }
}
