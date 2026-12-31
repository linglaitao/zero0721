import Foundation

actor Importer {
    private let fm = FileManager.default

    func prepare(_ source: URL, digest: String?, id: UUID) async throws -> Installation {
        do { return try await unpack(source, digest: digest, id: id) }
        catch let err as CocoaError {
            switch err.code {
            case .fileWriteOutOfSpace: throw AppIssue("设备空间不足。请为压缩包和解压后的游戏都留出空间，再重试。")
            case .fileReadNoPermission, .fileReadNoSuchFile:
                throw AppIssue("无法读取文件。请先在「文件」中下载到本机，确认能够打开后再导入。")
            default: throw AppIssue("读写游戏文件失败。请检查可用空间和文件权限。\(err.localizedDescription)")
            }
        }
    }

    private func unpack(_ source: URL, digest: String?, id: UUID) async throws -> Installation {
        let work = Paths.root.appending(path: ".stage-" + UUID().uuidString)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        let attributes = try source.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard attributes.isSymbolicLink != true else { throw AppIssue("请选择原文件") }
        if attributes.isDirectory == true {
            try copyFolder(source, into: work)
        } else if source.pathExtension.lowercased() == "json" {
            guard (try source.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 16 * 1024 * 1024 else {
                throw AppIssue("剧本过大")
            }
            try fm.copyItem(at: source, to: Paths.member(source.lastPathComponent, in: work))
        } else {
            try Package.verify(source, expected: digest)
            try Package.extract(source, into: work)
        }
        let paths = try fm.subpathsOfDirectory(atPath: work.path).filter { name in
            guard !name.hasPrefix("__MACOSX/"), let file = try? Paths.member(name, in: work) else { return false }
            return (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
        var detected = Engine.detect(paths)
        if detected == nil {
            for candidate in paths.sorted() where candidate.hasSuffix(".json") {
                let file = try Paths.member(candidate, in: work)
                guard (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 16 * 1024 * 1024 else { continue }
                let handle = try FileHandle(forReadingFrom: file)
                defer { try? handle.close() }
                if let start = try handle.read(upToCount: 200),
                   String(decoding: start, as: UTF8.self).contains("\"inkVersion\"") {
                    detected = (.ink, candidate)
                    break
                }
            }
        }
        // The Ink web exporter wraps compiled data in a single assignment.
        // Accept only a complete JSON object. Never execute a downloaded script.
        if detected == nil {
            for path in paths.sorted() where path.lowercased().hasSuffix(".js") {
                let input = try Paths.member(path, in: work)
                guard (try input.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 16_777_216 else { continue }
                let handle = try FileHandle(forReadingFrom: input)
                defer { try? handle.close() }
                let prefix = String(decoding: try handle.read(upToCount: 120) ?? Data(), as: UTF8.self)
                guard prefix.contains("storyContent"), prefix.contains("inkVersion") else { continue }
                let source = try String(contentsOf: input, encoding: .utf8)
                guard let start = source.range(of: #"^\s*(?:var|let|const)\s+storyContent\s*=\s*"#, options: .regularExpression) else { continue }
                var json = source[start.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                if json.hasSuffix(";") { json.removeLast() }
                let data = Data(json.utf8)
                guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      object["inkVersion"] is Int, object["root"] is [Any] else { continue }
                let name = path + ".ink.json"
                try data.write(to: Paths.member(name, in: work), options: .withoutOverwriting)
                detected = (.ink, name)
                break
            }
        }
        guard let (engine, entry) = detected else {
            if paths.isEmpty { throw AppIssue("所选目录为空，请选择包含游戏本体的文件夹。") }
            if paths.contains(where: { $0.lowercased().hasSuffix(".001") }) { throw Package.splitError }
            if paths.contains(where: { ["rar", "zip", "7z"].contains(($0 as NSString).pathExtension.lowercased()) }) {
                throw AppIssue("里面还有压缩包，请先解开外层，再选择游戏本体的压缩包或文件夹。")
            }
            throw AppIssue("已读取 \(paths.count) 个文件，但未识别到游戏入口。请确认选择了完整本体，单独的补丁、说明文件或存档不能启动。")
        }
        let file = try Paths.member(entry, in: work)
        let parent = file.deletingLastPathComponent()
        let directory = engine == .suika && file.lastPathComponent != "data01.arc" ? parent.deletingLastPathComponent() : parent
        let manifest = directory.appending(path: "game.json")
        var meta = Metadata()
        if fm.fileExists(atPath: manifest.path) {
            guard (try manifest.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 128 * 1024 else {
                throw AppIssue("game.json 超出大小限制")
            }
            let manifestData = try Data(contentsOf: manifest)
            if let decoded = try? JSONDecoder().decode(Metadata.self, from: manifestData) { meta = decoded }
        }
        if meta.title?.isEmpty != false {
            meta.title = source.deletingPathExtension().lastPathComponent
        }
        if meta.cover == nil {
            meta.cover = ["cover.jpg", "cover.png", "cover.webp"].first {
                fm.fileExists(atPath: directory.appending(path: $0).path)
            }
        }
        var problem: String?
        do {
            if engine == .suika {
                // Do not initialize the global engine during a background import.
                if file.lastPathComponent == "data01.arc" {
                    let handle = try FileHandle(forReadingFrom: file)
                    defer { try? handle.close() }
                    let bytes = try handle.read(upToCount: 8) ?? Data()
                    let entries = bytes.reversed().reduce(UInt64.zero) { ($0 << 8) | UInt64($1) }
                    guard bytes.count == 8, entries > 0, entries <= 65536,
                          try handle.seekToEnd() >= 8 + entries * 272 else {
                        throw AppIssue("Suika2 资源包头无效")
                    }
                } else {
                    guard fm.fileExists(atPath: directory.appending(path: "conf/config.txt").path),
                          fm.fileExists(atPath: directory.appending(path: "txt/init.txt").path) else {
                        throw AppIssue("缺少 conf/config.txt 或 txt/init.txt，请导入完整 Suika2 游戏。")
                    }
                }
            } else if let port = EngineRuntime(engine), port.isPort {
                problem = port.issue(for: entry, in: work)
            } else {
                let runtime = try engine.runtime()
                _ = try await runtime.open(file)
            }
        } catch { problem = error.localizedDescription }
        try Task.checkCancellation()
        let destination = Paths.install(id)
        try fm.moveItem(at: work, to: destination)
        return Installation(id: id, metadata: meta, entry: entry, engine: engine, problem: problem)
    }

    private func copyFolder(_ source: URL, into work: URL) throws {
        let keys: [URLResourceKey] = [.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey, .fileSizeKey]
        var readError: Error?
        guard let files = fm.enumerator(at: source, includingPropertiesForKeys: keys, errorHandler: { _, error in
            readError = error
            return false
        }) else { throw AppIssue("无法读取所选文件夹") }
        var remaining = Package.maxExpandedBytes
        var count = 0
        for case let url as URL in files {
            try Task.checkCancellation()
            count += 1
            let values = try url.resourceValues(forKeys: Set(keys))
            guard values.isSymbolicLink != true, count <= Package.maxEntries else { throw AppIssue("文件过多或含有符号链接") }
            if values.isDirectory == true { continue }
            guard values.isRegularFile == true, let size = values.fileSize, size >= 0, UInt64(size) <= remaining else {
                throw AppIssue("文件无效或总大小超过 32 GiB")
            }
            remaining -= UInt64(size)
            let name = url.pathComponents.dropFirst(source.pathComponents.count).joined(separator: "/")
            let target = try Paths.member(name, in: work)
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: url, to: target)
        }
        if let readError { throw readError }
    }
}
