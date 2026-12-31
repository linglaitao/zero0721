import Foundation

extension Package {
    /// Dispatch by bytes as file providers and old download records can omit the extension.
    static func format(_ file: URL) throws -> String {
        let name = file.lastPathComponent.lowercased()
        if name.range(of: #"\.(?:7z|zip|rar)\.\d{2,}$|\.part\d+\.rar$|\.[rz]\d{2,}$|\.00[1-9]$"#,
                      options: .regularExpression) != nil { throw splitError }
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        let header = try input.read(upToCount: 32) ?? Data()
        if header.starts(with: [0x37,0x7a,0xbc,0xaf,0x27,0x1c]) {
            guard header.count == 32 else { throw invalid }
            let offset = header[12..<20].reversed().reduce(UInt64.zero) { $0 << 8 | UInt64($1) }
            let size = header[20..<28].reversed().reduce(UInt64.zero) { $0 << 8 | UInt64($1) }
            let length = try input.seekToEnd()
            guard offset <= length - 32, size <= length - 32 - offset else {
                throw AppIssue("7z 缺少结尾数据，可能未下完或只选了第一卷。请集齐所有分卷并解压后导入文件夹。")
            }
            return "7z"
        }
        if header.starts(with: [0x52,0x61,0x72,0x21,0x1a,0x07]) {
            if header.count > 11 && header[6] == 0 && header[10] & 1 != 0 { throw splitError }
            return "rar"
        }
        if header.starts(with: [0x50,0x4b]) {
            if header.count > 6 && header[2] == 3 && header[6] & 1 != 0 { throw passwordError }
            return "zip"
        }
        if ["7z","rar","zip"].contains(file.pathExtension.lowercased()) {
            throw AppIssue("文件头与压缩包不符。请检查下载是否完整，或是否保存了网站验证页。")
        }
        throw AppIssue("请选择 ZIP、7z、RAR 或完整游戏文件夹。单独的 EXE、XP3 或脚本通常缺少其他资源。")
    }

    static var splitError: AppIssue {
        AppIssue("这是分卷压缩包。请将所有分卷保存到同一目录，用解压工具从第一卷解压，再导入完整文件夹。")
    }
    static var passwordError: AppIssue {
        AppIssue("这个压缩包需要密码。请使用来源提供的密码在解压工具中解压，再导入完整游戏文件夹。")
    }
    static var invalid: AppIssue { AppIssue("压缩包不完整或校验失败，请检查分卷、文件大小或重新下载。") }

    /// Map a native result code to a user message, appending libarchive's
    /// real error text when there is one so failures stay diagnosable
    /// instead of collapsing into one generic "damaged archive" line.
    private static func validate(_ result: Int32, detail: String = "") throws {
        if result >= 0 { return }
        let suffix = detail.isEmpty ? "" : "（\(detail.prefix(200))）"
        switch result {
        case Int32(ZR_ENCRYPTED): throw passwordError
        case Int32(ZR_SPLIT): throw splitError
        case Int32(ZR_UNSAFE): throw AppIssue("压缩包含链接或特殊文件，已停止解压。请选择普通游戏目录。\(suffix)")
        case Int32(ZR_FILENAME): throw AppIssue("无法读取压缩包内的文件名，请用支持原始编码的工具解压后导入。\(suffix)")
        case Int32(ZR_UNSUPPORTED):
            throw AppIssue("当前不支持这种压缩方法（可能是 ZSTD 编码的 7z），请先用其他工具解压再导入文件夹。\(suffix)")
        default:
            throw AppIssue("压缩包解压失败，请检查分卷、文件大小或重新下载。\(suffix)")
        }
    }

    private static func lastError(_ reader: OpaquePointer) -> String {
        guard let text = zr_last_error(reader) else { return "" }
        return String(cString: text)
    }

    static func checkSpace(_ bytes: UInt64, at root: URL) throws {
        if let values = try? FileManager.default.attributesOfFileSystem(forPath: root.path),
           let free = values[.systemFreeSize] as? NSNumber, free.uint64Value < bytes + 16 * 1024 * 1024 {
            let size = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
            throw AppIssue("设备空间不足。解压还需要约 \(size)，请腾出空间后重试。")
        }
    }

    static func extractNative(_ file: URL, into root: URL) throws {
        var cursor: OpaquePointer?
        let opened = file.path.withCString { zr_open($0, &cursor) }
        try validate(opened, detail: zr_open_error().map { String(cString: $0) } ?? "")
        guard let reader = cursor else { throw invalid }
        defer { zr_close(reader) }
        var entries = 0
        var budget = maxExpandedBytes
        var block = [UInt8](repeating: 0, count: 256 * 1024)
        let fm = FileManager.default
        while true {
            try Task.checkCancellation()
            var name: UnsafePointer<CChar>?
            var size: Int64 = 0
            let result = zr_next(reader, &name, &size)
            try validate(result, detail: lastError(reader))
            if result == 0 { break }
            guard let name, var path = String(validatingUTF8: name), !path.isEmpty, size >= 0 else {
                throw AppIssue("压缩包内文件名不是 UTF-8，无法导入：\(lastError(reader))")
            }
            let folder = result == Int32(ZR_DIRECTORY)
            if folder && path.hasSuffix("/") { path.removeLast() }
            let target = try Paths.member(path, in: root)
            entries += 1
            guard entries <= maxEntries else { throw AppIssue("压缩包内文件超过 50,000 个。") }
            if folder {
                // Repeated directory entries are common in merged packs;
                // creating an existing folder is a no-op, not an error.
                try fm.createDirectory(at: target, withIntermediateDirectories: true)
                continue
            }
            guard UInt64(size) <= budget else { throw AppIssue("解压后超过单个游戏 32 GiB 的限制。") }
            if size > 4_194_304 || entries == 1 { try checkSpace(UInt64(size), at: root) }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Duplicate or case-only-different paths (Data/ vs data/ in
            // Windows-made packs) must not reject the whole archive: the
            // later entry wins, matching what desktop extractors do.
            // The target is already validated to stay inside root.
            if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
            try Data().write(to: target, options: .withoutOverwriting)
            let output = try FileHandle(forWritingTo: target)
            defer { try? output.close() }
            var written: Int64 = 0
            while true {
                try Task.checkCancellation()
                let count = block.withUnsafeMutableBytes { raw in zr_read(reader, raw.baseAddress, raw.count) }
                try validate(count, detail: lastError(reader))
                if count == 0 { break }
                written += Int64(count)
                guard written <= size else {
                    throw AppIssue("解压数据超过包内声明大小，压缩包可能已损坏：\(path.prefix(120))")
                }
                try output.write(contentsOf: Data(block.prefix(Int(count))))
            }
            guard written == size else {
                throw AppIssue("文件解压不完整（应 \(size) 字节，实得 \(written) 字节），压缩包可能未下载完整：\(path.prefix(120))")
            }
            budget -= UInt64(written)
        }
        if entries == 0 { throw AppIssue("压缩包是空的，请确认选择了游戏本体。") }
    }
}
