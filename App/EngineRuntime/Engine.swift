import Foundation
import JavaScriptCore

enum Engine: String, Sendable, CaseIterable {
    case ink = "Ink"
    case renpy = "Ren’Py"
    case ons = "ONScripter"
    case suika = "Suika2"
    case kiri = "KiriKiri"
    case windows = "Windows"

    static func detect(_ paths: [String]) -> (Engine, String)? {
        let files = paths.sorted()
        // Prefer an actual entry point over alphabetically earlier patch/resource archives.
        if let main = files.first(where: { ("/" + $0.lowercased()).hasSuffix("/game/script.rpy") ||
            ("/" + $0.lowercased()).hasSuffix("/game/script.rpyc") }) { return (.renpy, main) }
        func first(_ test: (String) -> Bool) -> String? {
            files.first { test($0.lowercased()) }
        }
        if let entry = first({ ("/" + $0).hasSuffix("/data01.arc") }) { return (.suika, entry) }
        if let entry = first({ ("/" + $0).hasSuffix("/txt/init.txt") }) { return (.suika, entry) }
        if let entry = first({ $0.hasSuffix(".ink.json") }) { return (.ink, entry) }
        if let entry = first({ $0.hasSuffix(".rpy") || $0.hasSuffix(".rpyc") || $0.hasSuffix(".rpa") }) {
            return (.renpy, entry)
        }
        if let entry = first({ ["0.txt", "00.txt", "nscript.dat", "nscr_sec.dat"].contains(String($0.split(separator: "/").last ?? "")) }) {
            return (.ons, entry)
        }
        let hasTextDirectory = files.contains { ("/" + $0.lowercased()).contains("/txt/") }
        if let entry = first({ ("/" + $0).hasSuffix("/txt/init.txt") ||
            (("/" + $0).hasSuffix("/conf/config.txt") && hasTextDirectory) }) {
            return (.suika, entry)
        }
        if let entry = first({ ("/" + $0).hasSuffix("/startup.tjs") }) ??
            first({ ("/" + $0).hasSuffix("/data.xp3") }) ?? first({ $0.hasSuffix(".xp3") }) {
            return (.kiri, entry)
        }
        if let entry = first({ name in
            let base = name.split(separator: "/").last.map(String.init) ?? ""
            return name.hasSuffix(".exe") && !["setup", "unins", "install", "patch", "update", "config", "uninstall"].contains(where: { base.hasPrefix($0) })
        }) { return (.windows, entry) }
        return nil
    }

    func runtime() throws -> any Runtime {
        switch self {
        case .suika: throw AppIssue("Suika2 通过原生舞台运行。")
        case .ink: return InkRuntime()
        case .windows: throw AppIssue("包含 Windows 可执行文件，已保存到游戏库。iOS 不能直接运行 EXE。")
        default: throw AppIssue("识别为 \(rawValue) 格式，当前没有匹配的运行核心。")
        }
    }
}

struct Frame: Codable, Equatable, Sendable {
    let text: String
    let speaker: String
    let bg: String
    let choices: [String]
    let ended: Bool
    var character: String? = nil
}

protocol Runtime: Actor {
    func open(_ file: URL) throws -> Frame
    func next(choice: Int) throws -> Frame
    func save(to file: URL) throws
    func load(from file: URL) throws -> Frame
}

// Each context lives inside one actor or is scoped to a single parse call.
final class Script {
    private let context: JSContext
    private let object: JSValue

    init(_ scripts: [String], object: String) throws {
        guard let js = JSContext() else { throw AppIssue("无法初始化脚本环境") }
        for name in scripts {
            guard let url = Bundle.main.url(forResource: name, withExtension: "js") else {
                throw AppIssue("缺少组件 \(name)")
            }
            js.evaluateScript(try String(contentsOf: url, encoding: .utf8))
            if let error = js.exception { throw AppIssue(error.toString() ?? "组件初始化失败") }
        }
        guard let exported = js.objectForKeyedSubscript(object), !exported.isUndefined else {
            throw AppIssue("组件不可用")
        }
        self.context = js
        self.object = exported
    }

    func call(_ name: String, _ args: [Any] = []) throws -> String {
        context.exception = nil
        let result = object.invokeMethod(name, withArguments: args)
        if let error = context.exception { throw AppIssue(error.toString() ?? "脚本错误") }
        guard let result, result.isString, let value = result.toString() else { throw AppIssue("返回格式错误") }
        return value
    }
}

actor InkRuntime: Runtime {
    private var script: Script?

    private func frame(_ raw: String) throws -> Frame {
        try JSONDecoder().decode(Frame.self, from: Data(raw.utf8))
    }

    func open(_ file: URL) throws -> Frame {
        guard (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 16 * 1024 * 1024 else {
            throw AppIssue("Ink 剧本超过 16 MB")
        }
        let engine = try Script(["ink", "player"], object: "Player")
        let result = try frame(engine.call("open", [String(contentsOf: file, encoding: .utf8)]))
        script = engine
        return result
    }

    func next(choice: Int) throws -> Frame {
        guard let script else { throw AppIssue("请先打开游戏") }
        return try frame(script.call("next", [choice]))
    }

    func save(to file: URL) throws {
        guard let script else { throw AppIssue("游戏尚未启动") }
        try Data(script.call("snapshot").utf8).write(to: file, options: .atomic)
    }

    func load(from file: URL) throws -> Frame {
        guard let script else { throw AppIssue("游戏尚未启动") }
        return try frame(script.call("load", [String(contentsOf: file, encoding: .utf8)]))
    }
}
