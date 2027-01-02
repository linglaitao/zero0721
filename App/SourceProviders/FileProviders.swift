import Foundation

/// A durable reference to the public detail or share page. Never persist a time-limited URL.
struct RemoteFile: Codable, Equatable, Identifiable, Sendable {
    let origin: URL
    let name: String
    let member: String?
    var id: String { origin.absoluteString + "#" + (member ?? "") }

    static func validName(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.count <= 240 && !name.hasPrefix(".") &&
        !name.contains("/") && !name.contains("\\") &&
        name.rangeOfCharacter(from: .controlCharacters) == nil &&
        name.range(of: #"(?i)\.(?:7z|rar|zip)(?:\.[0-9]{3})?$"#, options: .regularExpression) != nil
    }

    func resolve() async throws -> URL {
        guard Self.validName(name), origin.scheme == "https", origin.user == nil, origin.password == nil,
              origin.port == nil else { throw URLError(.badURL) }
        if origin.host == "www.shinnku.com" {
            guard origin.path.hasPrefix("/files/shinnku/0/"), origin.lastPathComponent == name,
                  let path = URLComponents(url: origin, resolvingAgainstBaseURL: false)?.percentEncodedPath
            else { throw URLError(.badURL) }
            let page = try await Transport.shared.send(origin, source: "shinnku", timeout: 18)
            let address = try Script(["providers"], object: "Parse").call("shinnkuLink", [page.text, path])
            guard let url = URL(string: address), url.scheme == "https",
                  ["zd.shinnku.top", "www.shinnku.com"].contains(url.host ?? ""),
                  url.lastPathComponent == name else { throw AppIssue("真红文件与详情不匹配") }
            return url
        }
        return try await TouchShare(share: origin).download(member: member)
    }
}

struct ShinnkuProvider: GameSourceProvider {
    let source: Source
    func search(keyword: String, adult: Bool) async throws -> [RemoteGame] {
        let term = keyword.replacingOccurrences(of: "＊", with: "").replacingOccurrences(of: "*", with: "")
        return try await request(path: source.options.searchPath ?? "/search", query: [.init(name: "q", value: term)]) {
            try decode("shinnku", [$0.text, term, "1"]).map { value in
                var record = value
                record.textOnly = !adult
                record.cover = ShinnkuCovers.indexed(record.title)
                return record
            }
        }
    }

    func browse(_ chart: Chart, tag: String, page: Int, adult: Bool) async throws -> [RemoteGame] {
        let platform = ["ons", "krkr", "win"].contains(tag) ? tag : "win"
        let folder = (source.options.browsePath ?? "/files/shinnku/0") + "/" + platform
        return try await request(path: folder) {
            try decode("shinnku", [$0.text, "", String(page)]).compactMap { value -> RemoteGame? in
                var game = value
                game.textOnly = !adult
                game.cover = ShinnkuCovers.indexed(game.title)
                // Without the unfiltered list only curated, known-safe titles are listed.
                if !adult && game.cover == nil { return nil }
                return game
            }
        }
    }

    func detail(_ game: RemoteGame) async throws -> RemoteGame {
        var result = game
        guard let first = game.editions?.first else { throw AppIssue("未找到可下载版本") }
        let file = try ticket(first)
        do {
            _ = try await file.resolve()
        } catch {
            try Task.checkCancellation()
            // One broken edition must not hide other platforms.
            guard let alternatives = game.editions, alternatives.count > 1 else { throw error }
            let alternate = try ticket(alternatives[1])
            _ = try await alternate.resolve()
            result.editions?.swapAt(0, 1)
        }
        result.summary = "请选择平台和版本。ZIP、7z、RAR 下载完成后会自动解压并识别游戏。分卷或加密包请先手动解压。请核对游戏引擎和资源版本。iOS 无法直接运行 Windows 程序。"
        return result
    }

    private func ticket(_ edition: Edition) throws -> RemoteFile {
        guard let host = source.hosts.first, edition.id.hasPrefix("/files/shinnku/0/"),
              let url = URL(string: host + edition.id), url.lastPathComponent == edition.title,
              RemoteFile.validName(edition.title) else { throw AppIssue("文件名或路径无效") }
        return RemoteFile(origin: url, name: edition.title, member: nil)
    }

    func resolveDownload(_ game: RemoteGame) async throws -> Destination {
        guard let option = game.editions?.first(where: { $0.id == game.selectedResource }) ?? game.editions?.first
        else { throw AppIssue("请选择下载版本") }
        return .files([try ticket(option)])
    }
}

struct TouchGalProvider: GameSourceProvider {
    let source: Source
    func search(keyword: String, adult: Bool) async throws -> [RemoteGame] {
        let term = keyword.replacingOccurrences(of: "＊", with: "")
        let suggestions = try JSONEncoder().encode([["type": "keyword", "name": term, "mode": "include"]])
        let input: [String: Any] = [
            "queryString": String(decoding: suggestions, as: UTF8.self), "page": 1, "limit": 24,
            "searchOption": ["searchInAlias": true, "searchInTag": false, "searchInIntroduction": false],
            "selectedType": "all", "selectedLanguage": "all", "selectedPlatform": "all",
            "selectedYears": ["all"], "selectedMonths": ["all"], "sortField": "relevance", "sortOrder": "desc"
        ]
        let body = try JSONSerialization.data(withJSONObject: input)
        let response = try await api(source.options.searchPath ?? "/api/search", body: body)
        return try decode("touchGames", [response]).map { value in
            var item = value
            item.textOnly = !adult
            if !adult { item.cover = nil }
            return item
        }
    }

    private func api(_ path: String, body: Data? = nil) async throws -> String {
        guard path.hasPrefix("/api/"), let host = source.hosts.first, host == "https://www.touchgal.pro",
              let url = URL(string: host + path), url.host == "www.touchgal.pro" else { throw URLError(.badURL) }
        if let text = try await TouchBrowser.shared.request(path: path, body: body) { return text }
        do {
            let response = try await Transport.shared.send(url, source: source.id, post: body != nil,
                                                           timeout: source.options.timeout ?? 15, body: body)
            guard !response.text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<")
            else { throw AppIssue("请在原站验证") }
            return response.text
        } catch {
            try Task.checkCancellation()
            throw AppIssue("TouchGal · " + Self.reason(error, timeout: 15))
        }
    }

    func detail(_ game: RemoteGame) async throws -> RemoteGame {
        guard Int(game.id) != nil else { throw URLError(.badURL) }
        let body = try await api((source.options.resourcePath ?? "/api/game/resource") + "?gameId=" + game.id)
        let raw = try Script(["providers"], object: "Parse").call("touchResources", [body, game.id])
        var result = game
        result.editions = try JSONDecoder().decode([Edition].self, from: Data(raw.utf8))
        result.work = true
        result.summary = "选择公开资源以读取文件列表。需要登录、提取码或额外验证时请在原站操作。分卷请全部保存至同一文件夹。"
        return result
    }

    func resolveDownload(_ game: RemoteGame) async throws -> Destination {
        guard let share = game.editions?.first(where: { $0.id == game.selectedResource }) ?? game.editions?.first,
              let url = URL(string: share.id) else { throw AppIssue("没有可读取的公开文件") }
        return .files(try await TouchShare(share: url).files())
    }
}

/// Only public, unlocked Cloudreve shares linked by TouchGal are eligible.
private struct TouchShare {
    let share: URL
    let base: String
    let key: String
    init(share: URL) throws {
        guard share.scheme == "https", let host = share.host, ["pan.touchgal.net", "pan.touchgal.pro"].contains(host),
              share.port == nil, share.user == nil, share.password == nil, share.query == nil,
              share.path.range(of: #"^/s/[a-zA-Z0-9_-]+/?$"#, options: .regularExpression) != nil
        else { throw AppIssue("无法识别 TouchGal 公开分享") }
        self.share = share
        base = "https://" + host + "/api/v3/share/"
        key = share.lastPathComponent
    }

    private struct Item: Decodable { let name: String; let type: String? }
    private struct Info: Decodable { let locked: Bool?; let is_dir: Bool; let source: Item? }
    private struct Folder: Decodable { let objects: [Item] }
    private struct Response<T: Decodable>: Decodable { let code: Int; let data: T? }

    private func read<T: Decodable>(_ path: String, member: String? = nil, put: Bool = false) async throws -> T {
        guard var parts = URLComponents(string: base + path) else { throw URLError(.badURL) }
        if let member { parts.queryItems = [.init(name: "path", value: member)] }
        guard let url = parts.url else { throw URLError(.badURL) }
        let page = try await Transport.shared.send(url, source: "touch-share", method: put ? "PUT" : "GET")
        guard let response = try? JSONDecoder().decode(Response<T>.self, from: Data(page.text.utf8)),
              response.code == 0, let data = response.data else { throw AppIssue("分享不可用或需要原站验证") }
        return data
    }

    func files() async throws -> [RemoteFile] {
        let info: Info = try await read("info/" + key)
        guard info.locked != true else { throw AppIssue("请在原站解锁分享") }
        var files: [RemoteFile] = []
        if !info.is_dir, let item = info.source, RemoteFile.validName(item.name) {
            files.append(RemoteFile(origin: share, name: item.name, member: nil))
        } else if info.is_dir {
            var queue = [""]
            for _ in 0..<8 where !queue.isEmpty {
                let folder = queue.removeFirst()
                let encoded = folder.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""
                let list: Folder = try await read("list/" + key + "/" + encoded)
                for entry in list.objects where !entry.name.contains("/") && !entry.name.hasPrefix(".") {
                    let path = folder.isEmpty ? entry.name : folder + "/" + entry.name
                    if entry.type == "dir" { queue.append(path) }
                    else if RemoteFile.validName(entry.name) {
                        files.append(RemoteFile(origin: share, name: entry.name, member: "/" + path))
                    }
                }
            }
        }
        if files.isEmpty { throw AppIssue("没有公开压缩包，请在原站检查") }
        return files
    }

    func download(member: String?) async throws -> URL {
        let address: String = try await read("download/" + key, member: member, put: true)
        guard let url = URL(string: address, relativeTo: share)?.absoluteURL,
              url.scheme == "https", url.host != nil, url.user == nil, url.password == nil,
              url.port == nil else { throw AppIssue("站点返回了无效的下载地址") }
        return url
    }
}
