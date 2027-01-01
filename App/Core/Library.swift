import Foundation
import SwiftData
import Observation

struct AppIssue: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum Paths {
    static var root: URL { URL.applicationSupportDirectory.appending(path: "Zero") }
    static func install(_ id: UUID) -> URL { root.appending(path: id.uuidString) }

    /// Resolve an archive/import relative path inside `directory`.
    /// Harmless packer quirks are normalized instead of rejecting the
    /// whole game: "./" prefixes, "." segments, doubled slashes,
    /// trailing slashes and Windows backslash separators. Traversal
    /// (".."), absolute paths, drive prefixes and NUL stay rejected,
    /// and the standardized result must remain under `directory`.
    static func member(_ path: String, in directory: URL) throws -> URL {
        guard !path.contains("\0"), !path.hasPrefix("/"), !path.hasPrefix("\\") else {
            throw AppIssue("资源路径无效")
        }
        let parts = path.replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/", omittingEmptySubsequences: true)
            .filter { $0 != "." }
        guard !parts.isEmpty, !parts.contains(".."),
              // Reject a Windows drive prefix ("C:...") but allow colons
              // inside ordinary names, which APFS accepts.
              !(parts[0].count >= 2 && parts[0].dropFirst().first == ":") else {
            throw AppIssue("资源路径无效")
        }
        let file = parts.reduce(directory) { $0.appending(path: String($1)) }
            .standardizedFileURL
        guard file.path.hasPrefix(directory.standardizedFileURL.path + "/") else {
            throw AppIssue("资源超出游戏目录")
        }
        return file
    }
}

struct Metadata: Decodable, Sendable {
    var title: String?
    var studio: String?
    var summary: String?
    var category: String?
    var version: String?
    var cover: String?
    var ratio: Double?
}

struct Installation: Sendable {
    let id: UUID
    let metadata: Metadata
    let entry: String
    let engine: Engine
    let problem: String?
}

@Model
final class Game {
    @Attribute(.unique) var key: UUID
    var title: String
    var studio: String
    var synopsis: String
    var category: String
    var version: String
    var coverPath: String
    var ratio: Double
    var engineName: String
    /// Manual engine choice (Engine.rawValue); nil means auto-detected engineName.
    var engineOverride: String?
    var entry: String
    var problem: String?
    var imported: Date
    var lastPlayed: Date?
    var plays = 0
    var playedSeconds: Double = 0
    var favorite = false

    init(_ result: Installation) {
        let meta = result.metadata
        key = result.id
        title = meta.title ?? "未命名"
        studio = meta.studio ?? "本地作品"
        synopsis = meta.summary ?? ""
        version = meta.version ?? "—"
        category = meta.category ?? "未分类"
        coverPath = meta.cover ?? ""
        ratio = min(3, max(0.5, meta.ratio ?? (16.0 / 9)))
        engineName = result.engine.rawValue
        entry = result.entry
        problem = result.problem
        imported = .now
    }

    var folder: URL { Paths.install(key) }
    var resourceRoot: URL {
        guard !entry.isEmpty, let file = try? Paths.member(entry, in: folder) else { return folder }
        let parent = file.deletingLastPathComponent()
        return engineName == Engine.suika.rawValue && file.lastPathComponent != "data01.arc" ? parent.deletingLastPathComponent() : parent
    }
    var cover: URL? { try? Paths.member(coverPath, in: resourceRoot) }
    var status: String { launchIssue == nil ? "已安装" : "仅识别" }
    var saveURL: URL {
        let suffix = engineName == Engine.suika.rawValue ? ".suika" : ".save"
        return Paths.root.appending(path: key.uuidString + suffix)
    }
    var hasSave: Bool {
        if engineName == Engine.suika.rawValue {
            let files = (try? FileManager.default.contentsOfDirectory(atPath: saveURL.path)) ?? []
            return files.contains { $0.hasSuffix(".sav") && $0 != "g000.sav" }
        }
        if engineRuntime != nil {
            let locations = [saveURL, folder.appending(path: "savedata")]
            return locations.contains { location in
                let files = (try? FileManager.default.subpathsOfDirectory(atPath: location.path)) ?? []
                return files.contains { !$0.hasSuffix("/") && FileManager.default.fileExists(atPath: location.appending(path: $0).path) }
            }
        }
        return FileManager.default.fileExists(atPath: saveURL.path)
    }
    var playtime: String {
        let seconds = Int(playedSeconds)
        return seconds > 0 && seconds < 60 ? "已玩 \(seconds) 秒" : "已玩 \(seconds / 3600) 小时 \(seconds / 60 % 60) 分"
    }
}

struct PlayClock {
    private var start: TimeInterval?

    mutating func transition(active: Bool, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Double {
        let elapsed = start.map { max(0, now - $0) } ?? 0
        start = active ? now : nil
        return elapsed
    }
}

@MainActor @Observable
final class Library {
    let container: ModelContainer
    let importer = Importer()
    var message: String?
    var busy = 0
    var selected: UUID?
    @ObservationIgnored private var fetchingCovers = Set<UUID>()

    init(container: ModelContainer) { self.container = container }

    @discardableResult
    func install(_ source: URL, digest: String? = nil, id: UUID = UUID()) async throws -> Game {
        busy += 1
        defer { busy -= 1 }
        let context = container.mainContext
        let match = FetchDescriptor<Game>(predicate: #Predicate { $0.key == id })
        if let present = try context.fetch(match).first { return present }
        let output = try await importer.prepare(source, digest: digest, id: id)
        let game = Game(output)
        do {
            context.insert(game)
            try context.save()
            selected = game.key
            if !CoverStore.hasLocalCover(game) {
                Task { await self.backfillCovers([game]) }
            }
            return game
        } catch {
            context.rollback()
            try? FileManager.default.removeItem(at: Paths.install(output.id))
            throw error
        }
    }

    func addFile(_ url: URL) async {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let game = try await install(url)
            message = "\(game.title) 已入库。" + (game.launchIssue ?? "可从封面进入游戏。")
        } catch { message = error.localizedDescription }
    }

    func remove(_ game: Game, includingSave: Bool) throws {
        let manager = FileManager.default
        let context = container.mainContext
        let key = game.key
        let targets = includingSave || !game.hasSave ? [game.folder, game.saveURL] : [game.folder]
        let trash = Paths.root.appending(path: ".remove-" + UUID().uuidString)
        try manager.createDirectory(at: trash, withIntermediateDirectories: false)
        var moved = [(URL, URL)]()
        do {
            if !includingSave {
                // ONScripter saves live in <install>/savedata; keep them in saveURL on removal.
                let onsSaves = game.folder.appending(path: "savedata")
                if manager.fileExists(atPath: onsSaves.path) {
                    try manager.createDirectory(at: game.saveURL, withIntermediateDirectories: true)
                    try manager.moveItem(at: onsSaves, to: game.saveURL.appending(path: "savedata"))
                }
            }
            for file in targets where manager.fileExists(atPath: file.path) {
                let temporary = trash.appending(path: file.lastPathComponent)
                try manager.moveItem(at: file, to: temporary)
                moved.append((temporary, file))
            }
            context.delete(game)
            try context.save()
        } catch {
            context.rollback()
            for pair in moved.reversed() { try manager.moveItem(at: pair.0, to: pair.1) }
            try? manager.removeItem(at: trash)
            throw error
        }
        if selected == key { selected = nil }
        try manager.removeItem(at: trash)
    }

    func persist() {
        do { try container.mainContext.save() }
        catch { container.mainContext.rollback(); message = error.localizedDescription }
    }

    /// Fill missing covers from local index, VNDB or Bangumi. Exact title/alias
    /// matching lives in ShinnkuCovers; failures leave the placeholder untouched
    /// and retry on a later pass.
    func backfillCovers(_ games: [Game]? = nil) async {
        let targets: [Game]
        if let games {
            targets = games
        } else {
            targets = (try? container.mainContext.fetch(FetchDescriptor<Game>())) ?? []
        }
        for game in targets {
            if Task.isCancelled { return }
            guard !CoverStore.hasLocalCover(game), !fetchingCovers.contains(game.key) else { continue }
            fetchingCovers.insert(game.key)
            await fetchCover(for: game)
            fetchingCovers.remove(game.key)
        }
    }

    func backfillCover(for game: Game, remoteURL: String?) async {
        if CoverStore.hasLocalCover(game) { return }
        if let remoteURL, let url = URL(string: remoteURL),
           let image = await CoverThumbnails.shared.load(url),
           CoverStore.save(image, for: game) {
            persist()
            return
        }
        await backfillCovers([game])
    }

    private func fetchCover(for game: Game) async {
        let title = game.title
        let cleaned = ShinnkuCovers.query(title)
        var candidates = [ShinnkuCovers.indexed(title), ShinnkuCovers.indexed(cleaned)].compactMap { $0 }.compactMap { URL(string: $0) }
        var lookedUp = false
        while !Task.isCancelled, !candidates.isEmpty {
            let next = candidates.removeFirst()
            if let image = await CoverThumbnails.shared.load(next), !Task.isCancelled {
                if CoverStore.save(image, for: game) { persist() }
                return
            }
            if candidates.isEmpty && !lookedUp {
                lookedUp = true
                if let remote = await ShinnkuCovers.shared.find(title, excluding: next.absoluteString),
                   remote.absoluteString != next.absoluteString {
                    candidates.append(remote)
                }
            }
        }
    }
}
