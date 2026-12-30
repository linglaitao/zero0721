import Foundation

/// Suika2 stores the current script in C globals. Serialize each turn, restoring
/// the command pointer and variables so a background import cannot steal a session.
private final class ScenarioHost: @unchecked Sendable {
    static let shared = ScenarioHost()
    private let lock = NSLock()
    private var loaded: UUID?

    func step(script: String, id: UUID, state: ScenarioState?, choice: Int) throws -> ScenarioState {
        lock.lock()
        defer { lock.unlock() }
        if loaded != id || state == nil {
            loaded = nil
            guard script.withCString({ s2_open($0) }) else { throw issue() }
            loaded = id
        }
        if let state {
            guard state.variables.count == Int(s2_var_count()),
                  state.variables.withUnsafeBufferPointer({ buffer in
                      guard let ptr = buffer.baseAddress else { return false }
                      return s2_restore(state.index, ptr)
                  }) else { throw AppIssue("Suika2 存档与当前剧本不匹配") }
        }
        guard (-2...7).contains(choice), s2_step(Int32(choice)) else { throw issue() }
        var values = [Int32](repeating: 0, count: Int(s2_var_count()))
        values.withUnsafeMutableBufferPointer { buffer in
            if let ptr = buffer.baseAddress { s2_export(ptr) }
        }
        func asset(_ key: Int32, directory: String, previous: String?) throws -> String {
            let name = String(cString: s2_value(key))
            if name.isEmpty { return previous ?? "" }
            if name == "none" || name == "消去" || name.hasPrefix("#") { return "" }
            _ = try Paths.member(name, in: .temporaryDirectory)
            return directory + "/" + name
        }
        let bg = try asset(3, directory: "bg", previous: state?.frame.bg)
        let actor = try asset(4, directory: "ch", previous: state?.frame.character)
        let options = (0..<Int(s2_count())).map { String(cString: s2_value(Int32(5 + $0))) }
        let frame = Frame(text: String(cString: s2_value(1)), speaker: String(cString: s2_value(2)),
                          bg: bg, choices: options, ended: s2_last(), character: actor)
        return ScenarioState(index: s2_cursor(), variables: values, frame: frame)
    }

    private func issue() -> AppIssue {
        let message = String(cString: s2_value(0))
        return AppIssue("Suika2 · " + (message.isEmpty ? "指令或跳转无效" : message))
    }
}

private struct ScenarioState: Codable {
    let index: Int32
    let variables: [Int32]
    let frame: Frame
}

actor SuikaRuntime: Runtime {
    private var script = ""
    private var state: ScenarioState?
    private let id = UUID()

    func open(_ file: URL) throws -> Frame {
        guard file.lastPathComponent.lowercased() == "init.txt",
              (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 4_194_304 else {
            throw AppIssue("需要 txt/init.txt，入口脚本上限 4 MiB")
        }
        script = try String(contentsOf: file, encoding: .utf8)
        if script.first == "\u{FEFF}" { script.removeFirst() }
        guard !script.utf8.contains(0) else { throw AppIssue("Suika2 需要 UTF-8 文本剧本") }
        state = nil
        return try next(choice: -2)
    }

    func next(choice: Int) throws -> Frame {
        let output = try ScenarioHost.shared.step(script: script, id: id, state: state, choice: choice)
        state = output
        return output.frame
    }

    func save(to file: URL) throws {
        guard let state else { throw AppIssue("尚未打开剧本") }
        try JSONEncoder().encode(state).write(to: file, options: .atomic)
    }

    func load(from file: URL) throws -> Frame {
        let restored = try JSONDecoder().decode(ScenarioState.self, from: Data(contentsOf: file))
        guard restored.variables.count == Int(s2_var_count()) else { throw AppIssue("存档无效") }
        state = restored
        return restored.frame
    }
}
