import Foundation

/// 一起萌 LetMoe: public JSON API (https://www.letmoe.com/api/v1) with S3 direct mirrors.
struct LetmoeProvider: GameSourceProvider {
    let source: Source

    private struct Envelope<T: Decodable>: Decodable {
        let code: Int
        let message: String?
        let data: T?
    }

    private struct Page: Decodable {
        let items: [Row]
        let total: Int?
    }

    private struct Row: Decodable {
        let id: Int
        let title: String
        let game_name: String?
        let game_portrait_hash: String?
        let game_content_limit: String?
        let file_size_text: String?
        let platform: [String]?
        let has_direct_download: Bool?
    }

    private struct Mirror: Decodable {
        let kind: String?
        let url_or_s3_key: String?
    }

    private struct Reveal: Decodable {
        let mirrors: [Mirror]?
    }

    private static let accepted = ["zip", "7z", "rar"]

    private func record(_ row: Row, adult: Bool) -> RemoteGame? {
        if !adult, row.game_content_limit == "nsfw" { return nil }
        let cleaned = (row.game_name?.isEmpty == false ? row.game_name : row.title)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = cleaned.isEmpty ? row.title : cleaned
        guard !title.isEmpty else { return nil }
        var fields: [String: Any] = ["id": String(row.id), "title": title]
        if let hash = row.game_portrait_hash, hash.count >= 4 {
            let prefix = hash.prefix(2)
            let middle = hash.dropFirst(2).prefix(2)
            fields["cover"] = "https://image.kungal.iloveren.link/\(prefix)/\(middle)/\(hash).webp"
        }
        let platform = (row.platform ?? []).joined(separator: "/")
        let maker = ["一起萌 LetMoe", row.file_size_text, platform.isEmpty ? nil : platform]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        fields["maker"] = maker
        if row.has_direct_download == false { fields["textOnly"] = true }
        guard let data = try? JSONSerialization.data(withJSONObject: fields),
              let game = try? JSONDecoder().decode(RemoteGame.self, from: data) else { return nil }
        return game
    }

    private func fetch(path: String, query: [URLQueryItem], adult: Bool) async throws -> [RemoteGame] {
        let envelope: Envelope<Page> = try await request(path: path, query: query) { page in
            guard let data = page.text.data(using: .utf8) else { throw URLError(.cannotParseResponse) }
            return try JSONDecoder().decode(Envelope<Page>.self, from: data)
        }
        guard envelope.code == 0, let page = envelope.data else {
            throw AppIssue("一起萌 · " + (envelope.message ?? "接口返回异常"))
        }
        return page.items.compactMap { record($0, adult: adult) }
    }

    func search(keyword: String, adult: Bool) async throws -> [RemoteGame] {
        let term = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return [] }
        return try await fetch(path: "/api/v1/resources", query: [
            .init(name: "q", value: term),
            .init(name: "provider", value: "direct"),
            .init(name: "page", value: "1"),
            .init(name: "per_page", value: "24")
        ], adult: adult)
    }

    func browse(_ chart: Chart, tag: String, page: Int, adult: Bool) async throws -> [RemoteGame] {
        guard page >= 1, page <= 120 else { return [] }
        return try await fetch(path: "/api/v1/resources", query: [
            .init(name: "provider", value: "direct"),
            .init(name: "page", value: String(page)),
            .init(name: "per_page", value: "24")
        ], adult: adult)
    }

    func detail(_ game: RemoteGame) async throws -> RemoteGame {
        var result = game
        result.summary = "来自一起萌 LetMoe 的公开直链资源。点「获取下载链接」后填入镜像地址，下载完成后自动解压并识别引擎。"
        return result
    }

    func resolveDownload(_ game: RemoteGame) async throws -> Destination {
        guard Int(game.id) != nil else { throw URLError(.badURL) }
        let envelope: Envelope<Reveal> = try await request(path: "/api/v1/resources/\(game.id)/reveal") { page in
            guard let data = page.text.data(using: .utf8) else { throw URLError(.cannotParseResponse) }
            return try JSONDecoder().decode(Envelope<Reveal>.self, from: data)
        }
        guard envelope.code == 0, let mirrors = envelope.data?.mirrors else {
            throw AppIssue("一起萌 · " + (envelope.message ?? "没有可用的直链"))
        }
        for mirror in mirrors {
            guard let raw = mirror.url_or_s3_key, let url = URL(string: raw),
                  url.scheme == "https", let host = url.host, !host.isEmpty,
                  Self.accepted.contains(url.pathExtension.lowercased()) else { continue }
            return .zip(url)
        }
        throw AppIssue("一起萌没有公开的直链文件")
    }
}
