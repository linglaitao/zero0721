import XCTest
import SwiftData
import ActivityKit
@testable import Zero0721

final class IntegrationTests: XCTestCase {
    func testFileSourcesAndExport() throws {
        let html = #"<a href="/files/shinnku/0/win/%E6%B5%8B%E8%AF%95.7z">测试.7z</a>"#
        let parser = try Script(["providers"], object: "Parse")
        let raw = try parser.call("shinnku", [html, "测试", "1"])
        let record = try XCTUnwrap(JSONDecoder().decode([RemoteGame].self, from: Data(raw.utf8)).first)
        let path = try XCTUnwrap(record.path)
        let address = try XCTUnwrap(URL(string: "https://www.shinnku.com" + path))
        let name = try XCTUnwrap(record.editions?.first?.title)
        XCTAssertEqual(address.lastPathComponent, name)
        XCTAssertFalse(RemoteFile.validName("../file.7z"))
        XCTAssertTrue(RemoteFile.validName("游戏.7z.001"))
        let file = RemoteFile(origin: address, name: name, member: nil)
        let task = Transfer(id: UUID(), name: name, url: address, sha256: nil, file: file)
        XCTAssertTrue(task.exported)
        XCTAssertEqual(task.archive.lastPathComponent, "测试.7z")
        XCTAssertThrowsError(try task.checkHeader(Data("<html>".utf8)))
        try task.checkHeader(Data([0x37,0x7a,0xbc,0xaf,0x27,0x1c,0,4]))
        let copy = try JSONDecoder().decode(Transfer.self, from: JSONEncoder().encode(task))
        XCTAssertEqual(copy.file, file)
        XCTAssertThrowsError(try parser.call("touchGames", ["<html></html>"]))
    }

    func testSearchTermsAndDefaults() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "sources", withExtension: "json"))
        let catalog = try Catalog.parse(Data(contentsOf: url))
        let enabled = catalog.sources.filter { $0.supported && $0.options.defaultOff != true }
        XCTAssertTrue(enabled.allSatisfy { $0.direct || $0.magnetic })
        XCTAssertEqual(Set(enabled.map(\.id)), ["shinnku", "letmoe", "touchgal", "ggbases", "csze"])
        XCTAssertTrue(TitleGroup.terms("千恋万花").contains("千恋"))
        XCTAssertEqual(catalog.group(for: "Ｓｅｎｒｅｎ　Ｂａｎｋａ")?.ggQuery, "千恋")
        XCTAssertEqual(catalog.group(for: "魔女 的 夜宴")?.title, "魔女的夜宴")
        XCTAssertEqual(MagnetProvider.reason(URLError(.timedOut), timeout: 15), "连接超时（15 秒）")
    }

    @MainActor
    func testSuikaInstallSaveClockAndRemoval() async throws {
        let container = try ModelContainer(for: Game.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let library = Library(container: container)
        let zip = try XCTUnwrap(Bundle(for: IntegrationTests.self).url(forResource: "midnight", withExtension: "zip"))
        let game = try await library.install(zip)
        XCTAssertNil(game.problem)
        XCTAssertEqual(game.engineName, "Suika2")
        // Native execution, quick save/load and renderer verification run in FlowTests on a real viewport.
        for path in ["txt/init.txt", "txt/dawn.txt", "bg/night.jpg", "bg/dawn.jpg", "conf/config.txt",
                     "font/midnight.ttf", "bgm/air.ogg", "se/contact.ogg"] {
            let url = try Paths.member(path, in: game.resourceRoot)
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        }
        let save = game.saveURL
        try FileManager.default.createDirectory(at: save, withIntermediateDirectories: true)
        try Data("test slot".utf8).write(to: save.appending(path: "q000.sav"))
        XCTAssertTrue(game.hasSave)
        var clock = PlayClock()
        game.playedSeconds += clock.transition(active: true, now: 0)
        game.playedSeconds += clock.transition(active: true, now: 30)
        game.playedSeconds += clock.transition(active: false, now: 60)
        game.playedSeconds += clock.transition(active: false, now: 180)
        game.playedSeconds += clock.transition(active: true, now: 300)
        game.playedSeconds += clock.transition(active: false, now: 3900)
        library.persist()
        let reloaded = ModelContext(container)
        let stored = try XCTUnwrap(reloaded.fetch(FetchDescriptor<Game>()).first)
        XCTAssertEqual(stored.playtime, "已玩 1 小时 1 分")
        let folder = game.folder
        try library.remove(game, includingSave: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: save.path))
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<Game>()), 0)
        let second = try await library.install(zip)
        let kept = second.saveURL
        try FileManager.default.createDirectory(at: kept, withIntermediateDirectories: true)
        try Data("test slot".utf8).write(to: kept.appending(path: "001.sav"))
        defer { try? FileManager.default.removeItem(at: kept) }
        try library.remove(second, includingSave: false)
        XCTAssertTrue(FileManager.default.fileExists(atPath: kept.path))
    }

    @MainActor
    func testIslandLifecycle() async throws {
        let widget = DownloadStatus()
        let url = try XCTUnwrap(URL(string: "https://example.org/test.zip"))
        var job = Transfer(id: UUID(), name: "进度验证", url: url, sha256: nil)
        job.received = 42
        job.total = 100
        XCTAssertEqual(DownloadStatus.state(job).label, "42%")
        let presented = widget.sync(job)
        print("ActivityKit request returned", presented, "enabled", ActivityAuthorizationInfo().areActivitiesEnabled)
        if presented {
            let activity = try XCTUnwrap(Activity<DownloadAttributes>.activities.first { $0.attributes.id == job.id })
            XCTAssertEqual(activity.content.state.percent, 42)
            job.phase = .checking
            widget.sync(job)
            try await Task.sleep(for: .milliseconds(600))
            print("ActivityKit progress", activity.content.state.label)
            job.phase = .done
            widget.sync(job)
            try await Task.sleep(for: .milliseconds(600))
            print("ActivityKit end", String(describing: activity.activityState))
        }
    }

    func testDetection() throws {
        XCTAssertEqual(Engine.detect(["game/script.rpyc"])?.0, .renpy)
        XCTAssertEqual(Engine.detect(["novel/0.txt"])?.0, .ons)
        XCTAssertEqual(Engine.detect(["novel/txt/init.txt"])?.0, .suika)
        XCTAssertEqual(Engine.detect(["novel/data01.arc"])?.0, .suika)
        XCTAssertEqual(Engine.detect(["data.xp3"])?.0, .kiri)
        XCTAssertEqual(EngineRuntime(.kiri), .krkr)
        XCTAssertEqual(EngineRuntime(.renpy), .renios)
        XCTAssertEqual(EngineRuntime(.ons), .yuri)
        XCTAssertNil(EngineRuntime(.windows))
        XCTAssertEqual(Engine.detect(["patch.xp3", "data.xp3", "data/startup.tjs"])?.1, "data/startup.tjs")
        XCTAssertEqual(Engine.detect(["audio.xp3", "data.xp3"])?.1, "data.xp3")
        XCTAssertEqual(Engine.detect(["renpy/common/foo.rpy", "game/script.rpy"])?.1, "game/script.rpy")
        XCTAssertNil(Engine.detect(["readme.txt", "movie.mp4"]))
        for name in ["../file", "/tmp/escape", "img/../../file", "..\\file", "C:/temp"] {
            XCTAssertThrowsError(try Paths.member(name, in: .temporaryDirectory))
        }
        for name in ["a\\b", "a//b", "./data.xp3"] {
            XCTAssertNoThrow(try Paths.member(name, in: .temporaryDirectory))
        }
    }

    func testRuntimeEntryRoots() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let entries: [(EngineRuntime, String, String)] = [
            (.krkr, "title/data/startup.tjs", "title/data"),
            (.krkr, "title/data.xp3", "title/data.xp3"),
            (.renios, "title/Game/tl/japanese/options.rpyc", "title/Game"),
            (.renios, "game/script.rpy", "game"),
            (.yuri, "title/nscript.dat", "title")
        ]
        for (runtime, entry, wanted) in entries {
            XCTAssertEqual(try runtime.root(for: entry, in: folder).path,
                           try Paths.member(wanted, in: folder).path)
            XCTAssertThrowsError(try runtime.root(for: "../" + entry, in: folder))
        }
        XCTAssertEqual(EngineRuntime(.ink), .ink)
        XCTAssertEqual(EngineRuntime(.suika), .suika)
    }

    func testDigestRejectsMismatch() throws {
        let url = try XCTUnwrap(Bundle(for: IntegrationTests.self).url(forResource: "probe", withExtension: "zip"))
        XCTAssertThrowsError(try Package.verify(url, expected: String(repeating: "a", count: 64)))
    }

    @MainActor
    func testInstalledGameBootAndRoundTrip() async throws {
        let container = try ModelContainer(for: Game.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let library = Library(container: container)
        let url = try XCTUnwrap(Bundle(for: IntegrationTests.self).url(forResource: "probe", withExtension: "zip"))
        let game = try await library.install(url, digest: "9e6d4963f0b9b7d925f80d5ad8648172ca75228ab0c2ebeef00f80a94963dc52")
        defer { try? FileManager.default.removeItem(at: game.folder) }
        XCTAssertEqual(try container.mainContext.fetchCount(FetchDescriptor<Game>()), 1)
        XCTAssertNil(game.problem)
        XCTAssertEqual(game.engineName, "Ink")
        let runtime = try Engine.ink.runtime()
        let first = try await runtime.open(Paths.member(game.entry, in: game.folder))
        XCTAssertEqual(first.text, "步骤一")
        XCTAssertTrue(FileManager.default.fileExists(atPath: try Paths.member(first.bg, in: game.resourceRoot).path))
        _ = try await runtime.next(choice: -1)
        let fork = try await runtime.next(choice: -1)
        XCTAssertEqual(fork.choices.count, 2)
        let save = game.folder.appending(path: "test.save")
        try await runtime.save(to: save)
        _ = try await runtime.next(choice: 1)
        let restored = try await runtime.load(from: save)
        XCTAssertEqual(restored, fork)
    }

    func testMergeAndCatalog() throws {
        let data = try Data(contentsOf: XCTUnwrap(Bundle.main.url(forResource: "sources", withExtension: "json")))
        let sources = try Catalog.parse(data).sources
        let a = Listing(source: sources[0], game: RemoteGame(id: "1", title: "Ａ-Light"))
        let b = Listing(source: sources[1], game: RemoteGame(id: "2", title: "a light"))
        let matches = Match.merge([b, a, a])
        XCTAssertEqual(matches.count, 1)
        XCTAssertEqual(matches.first?.availableSources.count, 2)
        XCTAssertEqual(matches.first?.availableSources.first?.source.id, "ggbases")
        XCTAssertThrowsError(try Catalog.parse(Data("{}".utf8)))
    }

    func testBilingualTitlesAndSafeMerge() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "sources", withExtension: "json"))
        let catalog = try Catalog.parse(Data(contentsOf: url))
        let gg = try XCTUnwrap(catalog.sources.first { $0.id == "ggbases" })
        let kun = try XCTUnwrap(catalog.sources.first { $0.id == "kungal" })
        let groups = try XCTUnwrap(catalog.titleGroups)
        XCTAssertEqual(catalog.group(for: "千恋 * 万花")?.ggQuery, "千恋")
        XCTAssertEqual(catalog.group(for: "千恋万花")?.title, "千恋＊万花")
        XCTAssertEqual(catalog.group(for: "Sanoba Witch")?.ggQuery, "サノバウィッチ")
        let other = Listing(source: gg, game: RemoteGame(id: "1", title: "未分级", textOnly: true))
        let alias = Listing(source: gg, game: RemoteGame(id: "2", title: "[VN] サノバウィッチ FHD",
                                                        cover: "https://example.org/hidden", textOnly: true))
        let work = Listing(source: kun, game: RemoteGame(id: "53", title: "魔女的夜宴", work: true))
        let partial = Match.merge([alias, other], groups: groups)
        XCTAssertEqual(partial.count, 1)
        XCTAssertNil(partial.first?.first.cover)
        XCTAssertEqual(partial.first?.first.title, "魔女的夜宴")
        let results = Match.merge([alias, work, other], groups: groups, term: "魔女的夜宴")
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results.first?.availableSources.map(\.id), ["ggbases/2", "kungal/53"])
        XCTAssertEqual(work.siteURL?.path, "/galgame/53")
    }

    func testWorkAndEditionIdentifiers() throws {
        let parser = try Script(["providers"], object: "Parse")
        let raw = #"{"items":[{"id":15,"display_name":"千恋＊万花","is_nsfw":false},{"id":20,"is_nsfw":true,"display_name":"隐藏"}]}"#
        let rows = try parser.call("works", [raw, "false"])
        let works = try JSONDecoder().decode([RemoteGame].self, from: Data(rows.utf8))
        XCTAssertEqual(works.map(\.id), ["15"])
        let resources = #"{"items":[{"id":23,"state":"valid","work":{"id":15}},{"id":32,"state":"valid","work":{"id":53}}]}"#
        let versions = try parser.call("editions", [resources, "15"])
        let editions = try JSONDecoder().decode([Edition].self, from: Data(versions.utf8))
        XCTAssertEqual(editions.map(\.id), ["23"])
    }

    func testParserInJavaScriptCore() throws {
        let parser = try Script(["providers"], object: "Parse")
        let rows = try parser.call("searchGG", [#"<a href="/view.so?id=52">A<b>B</b></a>"#])
        let items = try JSONDecoder().decode([RemoteGame].self, from: Data(rows.utf8))
        XCTAssertEqual(items.first?.title, "AB")
        XCTAssertEqual(try parser.call("link", ["https://example.org/title.zip"]), "https://example.org/title.zip")
    }
}
