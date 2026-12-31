import CryptoKit
import Foundation
import ZIPFoundation

enum Package {
    static let maxBytes: UInt64 = 16 * 1024 * 1024 * 1024
    static let maxExpandedBytes: UInt64 = 32 * 1024 * 1024 * 1024
    static let maxEntries = 50_000

    static func verify(_ url: URL, expected: String?) throws {
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        guard try input.seekToEnd() <= maxBytes else { throw AppIssue("压缩包超过 16 GiB") }
        guard let expected else { return }
        try input.seek(toOffset: 0)
        var hash = SHA256()
        var count: UInt64 = 0
        while let part = try input.read(upToCount: 1024 * 1024), !part.isEmpty {
            try Task.checkCancellation()
            count += UInt64(part.count)
            guard count <= maxBytes else { throw AppIssue("压缩包超过 16 GiB") }
            hash.update(data: part)
        }
        let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
        if digest != expected.lowercased() { throw AppIssue("SHA-256 不匹配，请重新下载") }
    }

    static func extract(_ file: URL, into root: URL) throws {
        if try format(file) != "zip" {
            try extractNative(file, into: root)
            return
        }
        do { try extractZIP(file, into: root) }
        catch let issue as AppIssue { throw issue }
        catch is CancellationError { throw CancellationError() }
        catch let error as CocoaError { throw error }
        catch { throw AppIssue("ZIP 无法解压，请确认没有加密、缺少分卷或下载不完整。") }
    }

    private static func extractZIP(_ file: URL, into root: URL) throws {
        let archive = try Archive(url: file, accessMode: .read)
        var entries = 0
        var budget = maxExpandedBytes
        let manager = FileManager.default
        for entry in archive {
            try Task.checkCancellation()
            guard entry.type != .symlink else { throw AppIssue("不支持含符号链接的压缩包") }
            var path = entry.path
            if entry.type == .directory && path.hasSuffix("/") { path.removeLast() }
            let target = try Paths.member(path, in: root)
            entries += 1
            guard entries <= maxEntries else { throw AppIssue("压缩包内文件超过 50,000 个。") }
            guard entry.uncompressedSize <= budget else { throw AppIssue("解压后超过单个游戏 32 GiB 的限制。") }
            if entry.type == .directory {
                try manager.createDirectory(at: target, withIntermediateDirectories: true)
                continue
            }
            if entry.uncompressedSize > 4_194_304 { try checkSpace(entry.uncompressedSize, at: root) }
            try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Duplicate/case-conflicting entries: later one wins instead
            // of rejecting the whole pack (same policy as 7z/RAR path).
            if manager.fileExists(atPath: target.path) { try manager.removeItem(at: target) }
            guard manager.createFile(atPath: target.path, contents: nil) else { throw AppIssue("无法写入游戏") }
            let output = try FileHandle(forWritingTo: target)
            defer { try? output.close() }
            var actual: UInt64 = 0
            let crc = try archive.extract(entry, bufferSize: 64 * 1024) { chunk in
                try Task.checkCancellation()
                actual += UInt64(chunk.count)
                guard actual <= entry.uncompressedSize else { throw AppIssue("解压长度异常") }
                try output.write(contentsOf: chunk)
            }
            guard crc == entry.checksum, actual == entry.uncompressedSize else { throw AppIssue("ZIP 校验失败") }
            budget -= actual
        }
        if entries == 0 { throw AppIssue("ZIP 为空或已加密，请使用解压工具检查后再导入。") }
    }
}
