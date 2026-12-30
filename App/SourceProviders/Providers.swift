import Foundation

struct Source: Codable, Identifiable, Sendable {
    struct Options: Codable, Sendable {
        var searchPath: String?
        var browsePath: String?
        var resourcePath: String?
        var viewPath: String?
        var magnetPath: String?
        var feed: String?
        var downloadPath: String?
        var nsfw: Bool?
        var defaultOff: Bool?
        var timeout: Double?
    }
    let id, name, kind, auth: String
    let hosts, mirrors: [String]
    let priority: Int
    let status: String
    let options: Options
    var supported: Bool { ["magnet", "jsonfeed", "direct", "ifarchive", "csze"].contains(kind) && auth == "none" }
    var direct: Bool { kind == "direct" || kind == "ifarchive" }
    var magnetic: Bool { kind == "magnet" || kind == "csze" }
}

struct Edition: Codable, Identifiable, Sendable {
    let id, title, info: String
}

struct RemoteGame: Codable, Sendable {
    let id: String
    var title: String
    var summary: String?
    var cover: String?
    var path: String?
    var download: String?
    var original: String?
    var maker: String?
    var year: String?
    var score: String?
    var work: Bool?
    var browseSafe: Bool?
    var editions: [Edition]?
    var selectedResource: String?
    var textOnly: Bool?
    var digest: String?

    var subtitle: String {
        [maker, year].compactMap { $0 }.joined(separator: " · ")
    }
}

struct Listing: Identifiable, Sendable {
    let source: Source
    let game: RemoteGame
    var id: String { source.id + "/" + game.id }
    var siteURL: URL? {
        guard let host = source.hosts.first else { return nil }
        if source.direct { return URL(string: host + (source.options.browsePath ?? "/")) }
        if source.kind == "magnet" {
            return URL(string: host + (source.options.viewPath ?? "/view.so") + "?id=" + game.id)
        }
        return URL(string: host + (game.path ?? "/galgame/" + game.id))
    }
}

struct Match: Identifiable, Sendable {
    let id: String
    var availableSources: [Listing]
    var first: RemoteGame { availableSources[0].game }

    static func merge(_ rows: [Listing], groups: [TitleGroup] = [], term: String = "") -> [Match] {
        var indices = [String: Int]()
        var output = [Match]()
        let keys = groups.flatMap { group in group.keys.map { ($0, group.title) } }
        let target = TitleGroup.key(term)
        for row in rows.sorted(by: { $0.source.priority < $1.source.priority }) {
            let title = row.game.title.replacingOccurrences(
                of: #"^【(游戏|本体|汉化|资源)】\s*"#, with: "", options: .regularExpression
            )
            let base = TitleGroup.key(title)
            let alias = keys.first { row.source.kind == "magnet" ? base.contains($0.0) : base == $0.0 }
            let known = alias.map { TitleGroup.key($0.1) }
            var key = known ?? (base.isEmpty ? row.id : base)
            var record = row.game
            if row.source.kind == "magnet" {
                let related = output.first { match in
                    let original = TitleGroup.key(match.first.original ?? "")
                    return (match.id.count >= 4 && base.contains(match.id)) ||
                        (original.count >= 4 && base.contains(original))
                }
                if known == nil, let related { key = related.id }
                if let alias, record.textOnly != true {
                    let original = record.title
                    record.title = alias.1
                    record.original = original
                    record.cover = groups.first { $0.title == alias.1 }?.cover ?? record.cover
                }
                if record.textOnly == true {
                    // The unclassified index can supplement a known title, never supply unfiltered artwork.
                    guard let safeTitle = alias?.1 ?? related?.first.title else { continue }
                    record.title = safeTitle
                    record.cover = nil
                }
            }
            let listing = Listing(source: row.source, game: record)
            if let index = indices[key] {
                if !output[index].availableSources.contains(where: { $0.id == row.id }) {
                    output[index].availableSources.append(listing)
                }
            } else {
                indices[key] = output.count
                output.append(Match(id: key, availableSources: [listing]))
            }
        }
        guard !target.isEmpty else { return output }
        return output.filter { $0.id == target } + output.filter { $0.id != target }
    }
}

enum Destination: Sendable, Equatable {
    case zip(URL), web(URL), magnet(String), share(URL, String, String)
}

protocol GameSourceProvider: Sendable {
    var source: Source { get }
    func browse(_ chart: Chart, tag: String, page: Int, adult: Bool) async throws -> [RemoteGame]
    func search(keyword: String, adult: Bool) async throws -> [RemoteGame]
    func detail(_ game: RemoteGame) async throws -> RemoteGame
    func resolveDownload(_ game: RemoteGame) async throws -> Destination
}

actor Transport {
    static let shared = Transport()
    private let session: URLSession
    private var slots = [String: ContinuousClock.Instant]()

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 25
        config.httpMaximumConnectionsPerHost = 2
        session = URLSession(configuration: config)
    }

    struct Page: Sendable {
        let text: String
        let url: URL
    }

    func send(_ url: URL, source: String, referer: URL? = nil, post: Bool = false, timeout: Double = 15) async throws -> Page {
        while let slot = slots[source], slot > ContinuousClock.now {
            try await ContinuousClock().sleep(until: slot)
        }
        try Task.checkCancellation()
        slots[source] = ContinuousClock.now.advanced(by: .seconds(1))
        var request = URLRequest(url: url, timeoutInterval: timeout)
        if post {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Accept")
        }
        if let referer {
            guard referer.host == url.host else { throw URLError(.badURL) }
            request.httpMethod = "POST"
            request.setValue(referer.absoluteString, forHTTPHeaderField: "Referer")
            request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        }
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw AppIssue("HTTP \(http.statusCode)" + (http.statusCode == 403 ? " · 站点拒绝访问或要求验证" : ""))
        }
        guard let http = response as? HTTPURLResponse, 200..<300 ~= http.statusCode,
              let final = http.url, final.scheme == "https", data.count <= 4_000_000,
              let text = String(data: data, encoding: .utf8) else {
            throw URLError(.badServerResponse)
        }
        return Page(text: text, url: final)
    }
}

extension GameSourceProvider {
    func browse(_ chart: Chart, tag: String, page: Int, adult: Bool) async throws -> [RemoteGame] { [] }

    func request<T>(path: String, query: [URLQueryItem] = [], post: Bool = false,
                    parse: (Transport.Page) throws -> T) async throws -> T {
        var reason = "响应格式异常"
        let timeout = min(20, max(5, source.options.timeout ?? 10))
        for host in source.hosts + source.mirrors {
            do {
                guard var parts = URLComponents(string: host), path.hasPrefix("/"), !path.hasPrefix("//") else {
                    throw URLError(.badURL)
                }
                parts.path = path
                parts.queryItems = query.isEmpty ? nil : query
                guard let url = parts.url, url.scheme == "https" else { throw URLError(.badURL) }
                return try parse(try await Transport.shared.send(url, source: source.id, post: post, timeout: timeout))
            } catch {
                try Task.checkCancellation()
                reason = Self.reason(error, timeout: timeout)
            }
        }
        throw AppIssue("\(source.name) · \(reason)")
    }

    static func reason(_ error: Error, timeout: Double) -> String {
        if let url = error as? URLError {
            switch url.code {
            case .timedOut: return "连接超时（\(Int(timeout)) 秒）"
            case .notConnectedToInternet: return "网络未连接"
            case .cannotFindHost, .dnsLookupFailed: return "无法解析域名"
            case .cannotConnectToHost: return "无法连接服务器"
            default: return url.localizedDescription
            }
        }
        return error is DecodingError ? "站点数据格式异常" : error.localizedDescription
    }

    func decode(_ method: String, _ arguments: [String]) throws -> [RemoteGame] {
        let result = try Script(["providers"], object: "Parse").call(method, arguments)
        return try JSONDecoder().decode([RemoteGame].self, from: Data(result.utf8))
    }
}

struct MagnetProvider: GameSourceProvider {
    let source: Source

    func search(keyword: String, adult: Bool) async throws -> [RemoteGame] {
        for term in TitleGroup.terms(keyword) {
            let found = try await list(term, page: 0, adult: adult)
            if !found.isEmpty {
                if term == keyword || TitleGroup.key(term) == TitleGroup.key(keyword) { return found }
                let normalized = TitleGroup.key(keyword)
                let exact = found.filter { TitleGroup.key($0.title).contains(normalized) }
                if !exact.isEmpty { return exact }
            }
        }
        return []
    }

    func browse(_ chart: Chart, tag: String, page: Int, adult: Bool) async throws -> [RemoteGame] {
        guard adult, chart == .magnet else { return [] }
        return try await list("", page: page - 1, adult: adult)
    }

    private func list(_ keyword: String, page: Int, adult: Bool) async throws -> [RemoteGame] {
        return try await request(path: source.options.searchPath ?? "/search.so",
                                 query: [.init(name: "title", value: keyword), .init(name: "p", value: String(page))]) {
            try decode("searchGG", [$0.text]).map { value in
                var record = value
                record.textOnly = !adult && source.options.nsfw == true
                return record
            }
        }
    }

    func detail(_ game: RemoteGame) async throws -> RemoteGame {
        try await request(path: source.options.viewPath ?? "/view.so", query: [.init(name: "id", value: game.id)]) {
            var result = game
            let info = try Script(["providers"], object: "Parse").call("detail", [$0.text])
            if game.textOnly != true { result.summary = info }
            return result
        }
    }

    func resolveDownload(_ game: RemoteGame) async throws -> Destination {
        let page = try await request(path: source.options.magnetPath ?? "/magnet.so",
                                     query: [.init(name: "id", value: game.id)]) { $0 }
        let parser = try Script(["providers"], object: "Parse")
        var magnet = try parser.call("magnet", [page.text])
        if magnet.isEmpty {
            let path = try parser.call("magnetPath", [page.text])
            guard path.hasSuffix("&id=" + game.id), let url = URL(string: path, relativeTo: page.url)?.absoluteURL
            else { return .web(page.url) }
            let json = try await Transport.shared.send(url, source: source.id, referer: page.url)
            magnet = try parser.call("magnet", [json.text])
        }
        return magnet.isEmpty ? .web(page.url) : .magnet(magnet)
    }
}

struct FeedProvider: GameSourceProvider {
    let source: Source
    private struct Share: Decodable {
        let url: URL
        let code, password: String
    }

    func search(keyword: String, adult: Bool) async throws -> [RemoteGame] {
        let query = [URLQueryItem(name: "q", value: keyword), .init(name: "limit", value: "30"),
                     .init(name: "include_nsfw", value: String(adult))]
        return try await request(path: source.options.searchPath ?? "/api/v1/search/works", query: query) {
            try decode("works", [$0.text, String(adult)])
        }
    }

    func browse(_ chart: Chart, tag: String, page: Int, adult: Bool) async throws -> [RemoteGame] {
        var query = [URLQueryItem(name: "page", value: String(page)), .init(name: "limit", value: "24"),
                     .init(name: "include_nsfw", value: String(adult)), .init(name: "sort", value: chart.rawValue)]
        if !tag.isEmpty { query.append(.init(name: "tag_ids", value: tag)) }
        do {
            return try await request(path: source.options.browsePath ?? "/api/v1/works", query: query) {
                try decode("works", [$0.text, String(adult)])
            }
        } catch {
            try Task.checkCancellation()
            guard page == 1, tag.isEmpty, chart == .latest else { throw error }
            return try await recent(adult: adult)
        }
    }

    func recent(adult: Bool) async throws -> [RemoteGame] {
        try await request(path: source.options.feed ?? "/rss/galgame.json",
                          query: adult ? [.init(name: "include_nsfw", value: "1")] : []) {
            try decode("feed", [$0.text, ""])
        }
    }

    func detail(_ game: RemoteGame) async throws -> RemoteGame {
        if game.work == true {
            var result = game
            let view = (source.options.viewPath ?? "/api/v1/works/{id}").replacingOccurrences(of: "{id}", with: game.id)
            let path = (source.options.resourcePath ?? "/api/v1/works/{id}/resources").replacingOccurrences(of: "{id}", with: game.id)
            result.summary = try? await request(path: view) { page in
                try Script(["providers"], object: "Parse").call("workSummary", [page.text])
            }
            try Task.checkCancellation()
            result.editions = try await request(path: path, query: [.init(name: "state", value: "valid"), .init(name: "limit", value: "50")]) { page in
                let text = try Script(["providers"], object: "Parse").call("editions", [page.text, game.id])
                return try JSONDecoder().decode([Edition].self, from: Data(text.utf8))
            }
            return result
        }
        return try await request(path: game.path ?? "/galgame/\(game.id)") { page in
            let parser = try Script(["providers"], object: "Parse")
            var result = game
            let summary = try parser.call("detail", [page.text])
            if result.summary?.isEmpty != false { result.summary = summary }
            result.path = page.url.path
            return result
        }
    }

    func resolveDownload(_ game: RemoteGame) async throws -> Destination {
        let resourceID = game.work == true ? game.selectedResource ?? game.editions?.first?.id : game.id
        if let template = source.options.downloadPath, let resourceID {
            let path = template.replacingOccurrences(of: "{id}", with: resourceID)
            if let share: Share = try? await request(path: path, post: true, parse: { response in
                let raw = try Script(["providers"], object: "Parse").call("kunDownload", [response.text])
                return try JSONDecoder().decode(Share.self, from: Data(raw.utf8))
            }), share.url.scheme == "https", share.url.host != nil {
                if share.url.pathExtension.lowercased() == "zip", share.password.isEmpty && share.code.isEmpty {
                    return .zip(share.url)
                }
                return .share(share.url, share.code, share.password)
            }
            try Task.checkCancellation()
            if game.work == true, let host = source.hosts.first,
               let url = URL(string: host + "/galgame/resource/" + resourceID) { return .web(url) }
        }
        if let value = game.download, let url = URL(string: value), url.scheme == "https", url.host != nil {
            return url.pathExtension.lowercased() == "zip" ? .zip(url) : .web(url)
        }
        if let path = game.path, let url = URL(string: path), url.scheme == "https" { return .web(url) }
        guard let host = source.hosts.first, let url = URL(string: host + (game.path ?? "/galgame/\(game.id)"))
        else { throw URLError(.badURL) }
        return .web(url)
    }
}

// Registration is deliberately separate from implementation. No automated cookie/login flow.
struct ArchiveTemplate: GameSourceProvider {
    let source: Source
    func search(keyword: String, adult: Bool) async throws -> [RemoteGame] { [] }
    func detail(_ game: RemoteGame) async throws -> RemoteGame { throw URLError(.unsupportedURL) }
    func resolveDownload(_ game: RemoteGame) async throws -> Destination { throw URLError(.unsupportedURL) }
}
struct DiscuzTemplate: GameSourceProvider {
    let source: Source
    func search(keyword: String, adult: Bool) async throws -> [RemoteGame] { [] }
    func detail(_ game: RemoteGame) async throws -> RemoteGame { throw URLError(.userAuthenticationRequired) }
    func resolveDownload(_ game: RemoteGame) async throws -> Destination { throw URLError(.userAuthenticationRequired) }
}

extension Source {
    var provider: any GameSourceProvider {
        switch kind {
        case "magnet": return MagnetProvider(source: self)
        case "jsonfeed": return FeedProvider(source: self)
        case "ifarchive", "direct": return DirectProvider(source: self)
        case "csze": return CszeProvider(source: self)
        case "discuz": return DiscuzTemplate(source: self)
        default: return ArchiveTemplate(source: self)
        }
    }
}
