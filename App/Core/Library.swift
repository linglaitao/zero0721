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

    static func member(_ path: String, in directory: URL) throws -> URL {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !path.contains("\\"), !path.contains("\0"), !path.contains(":"),
              !parts.contains(where: { $0 == ".." || $0 == "." || $0.isEmpty }) else {
            throw AppIssue("资源路径无效")
        }
        let file = directory.appending(path: path).standardizedFileURL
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
    var entry: String
    var problem: String?
    var imported: Date
    var lastPlayed: Date?
    var plays = 0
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
        return file.deletingLastPathComponent()
    }
    var cover: URL? { try? Paths.member(coverPath, in: resourceRoot) }
    var status: String { problem == nil ? "已安装" : "仅识别" }
}

@MainActor @Observable
final class Library {
    let container: ModelContainer
    let importer = Importer()
    var message: String?
    var busy = 0
    var selected: UUID?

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
            message = "\(game.title) 已入库。" + (game.problem ?? "可从封面进入游戏。")
        } catch { message = error.localizedDescription }
    }

    func persist() {
        do { try container.mainContext.save() }
        catch { container.mainContext.rollback(); message = error.localizedDescription }
    }
}
