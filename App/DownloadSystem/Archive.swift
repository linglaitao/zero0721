import CryptoKit
import Foundation
import ZIPFoundation

enum Package {
    static let maxBytes: UInt64 = 8 * 1024 * 1024 * 1024
    static let maxEntries = 50_000

    static func verify(_ url: URL, expected: String?) throws {
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        var hash = SHA256()
        var count: UInt64 = 0
        while let part = try input.read(upToCount: 1024 * 1024), !part.isEmpty {
            try Task.checkCancellation()
            count += UInt64(part.count)
            guard count <= maxBytes else { throw AppIssue("压缩包超过 8 GiB") }
            hash.update(data: part)
        }
        let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
        if let expected, digest != expected.lowercased() { throw AppIssue("SHA-256 不匹配，请重新下载") }
    }

    static func extract(_ file: URL, into root: URL) throws {
        let archive = try Archive(url: file, accessMode: .read)
        var seen = Set<String>()
        var budget = maxBytes
        let manager = FileManager.default
        for entry in archive {
            try Task.checkCancellation()
            guard entry.type != .symlink else { throw AppIssue("不支持含符号链接的压缩包") }
            var path = entry.path
            if entry.type == .directory && path.hasSuffix("/") { path.removeLast() }
            let target = try Paths.member(path, in: root)
            guard seen.count < maxEntries, seen.insert(path.lowercased()).inserted,
                  entry.uncompressedSize <= budget else { throw AppIssue("压缩包超出限制或包含重名文件") }
            if entry.type == .directory {
                try manager.createDirectory(at: target, withIntermediateDirectories: true)
                continue
            }
            try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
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
    }
}
