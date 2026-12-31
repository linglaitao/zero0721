import Foundation

/// Selection is side-effect free. A library scan must never initialize an interpreter.
enum EngineRuntime: String, Sendable, CaseIterable {
    case ink, suika
    case krkr = "ZeroKiri"
    case renios = "AetherRenpy"
    case yuri = "ZeroONS"

    init?(_ engine: Engine) {
        switch engine {
        case .ink: self = .ink
        case .suika: self = .suika
        case .ons: self = .yuri
        case .renpy: self = .renios
        case .kiri: self = .krkr
        case .windows: return nil
        }
    }

    var title: String {
        switch self {
        case .ink: "Ink"
        case .suika: "Suika2"
        case .krkr: "KiriKiri Z"
        case .renios: "Ren’Py 8.5"
        case .yuri: "OnscripterYuri"
        }
    }

    var isPort: Bool { self != .ink && self != .suika }

    var bundled: Bool {
        guard isPort else { return true }
        guard let frameworks = Bundle.main.privateFrameworksURL else { return false }
        let fm = FileManager.default
        let binary = frameworks.appending(path: rawValue + ".framework/" + rawValue)
        guard fm.fileExists(atPath: binary.path) else { return false }
        if self == .renios {
            return fm.fileExists(atPath: frameworks.appending(path: "MetalANGLE.framework/MetalANGLE").path)
                && fm.fileExists(atPath: Bundle.main.bundleURL.appending(path: "renpy-runtime/renpy.py").path)
                && NSClassFromString("ZRRenpyStage") != nil
        }
        return true
    }

    func root(for entry: String, in folder: URL) throws -> URL {
        let file = try Paths.member(entry, in: folder)
        if self == .krkr && file.pathExtension.lowercased() == "xp3" { return file }
        let directory = file.deletingLastPathComponent()
        if self == .renios {
            // There can be many translated scripts in game/tl/<language>/.
            let parts = entry.split(separator: "/").dropLast()
            if let index = parts.lastIndex(where: { $0.lowercased() == "game" }) {
                return try Paths.member(parts[...index].joined(separator: "/"), in: folder)
            }
        }
        return directory
    }

    func issue(for entry: String, in folder: URL) -> String? {
        guard bundled else { return "已识别游戏格式。当前安装包未包含\(title) 运行库。" }
        guard let path = try? Paths.member(entry, in: folder),
              FileManager.default.fileExists(atPath: path.path) else { return "游戏入口文件已丢失，请重新导入完整本体。" }
        if self == .krkr && path.pathExtension.lowercased() == "xp3" {
            guard path.lastPathComponent.lowercased() == "data.xp3" else {
                return "只找到了 XP3 资源包。请同时导入启动脚本 startup.tjs 或主包 data.xp3。"
            }
            guard let input = try? FileHandle(forReadingFrom: path) else { return "无法打开 data.xp3。" }
            defer { try? input.close() }
            guard (try? input.read(upToCount: 11)) == Data([0x58,0x50,0x33,13,10,32,10,26,139,103,1]) else {
                return "data.xp3 不是标准 XP3 主包，可能已加密或下载不完整。"
            }
        }
        return nil
    }
}

extension Game {
    /// Effective engine: manual override wins over auto-detection.
    var effectiveEngine: Engine? {
        if let engineOverride, let engine = Engine(rawValue: engineOverride) { return engine }
        return Engine(rawValue: engineName)
    }
    var engineRuntime: EngineRuntime? { effectiveEngine.flatMap { EngineRuntime($0) } }
    var launchIssue: String? {
        guard let engineRuntime, engineRuntime.isPort else { return problem }
        // Old builds persisted "识别" for every non-Suika/Ink game. Re-evaluate on upgrades.
        return engineRuntime.issue(for: entry, in: folder)
    }
}
