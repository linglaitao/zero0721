import Foundation

struct Source: Codable, Identifiable, Sendable {
    struct Options: Codable, Sendable {
        var searchPath: String?
        var viewPath: String?
        var magnetPath: String?
        var feed: String?
        var downloadPath: String?
        var nsfw: Bool?
    }
    let id, name, kind, auth: String
    let hosts, mirrors: [String]
    let priority: Int
    let status: String
    let options: Options
    var supported: Bool { ["magnet", "jsonfeed"].contains(kind) && auth == "none" }
}

struct RemoteGame: Decodable, Sendable {
    let id: String
    let title: String
    var summary: String?
    var cover: String?
    var path: String?
    var download: String?
}

struct Listing: Identifiable, Sendable {
    let source: Source
    let game: RemoteGame
    var id: String { source.id + "/" + game.id }
}

struct Match: Identifiable, Sendable {
    let id: String
    var availableSources: [Listing]
    var first: RemoteGame { availableSources[0].game }

    static func merge(_ rows: [Listing]) -> [Match] {
        var indices = [String: Int]()
        var output = [Match]()
        for row in rows.sorted(by: { $0.source.priority < $1.source.priority }) {
            let title = row.game.title.replacingOccurrences(
                of: #"^【(游戏|本体|汉化|资源)】\s*"#, with: "", options: .regularExpression
            )
            let base = title.folding(options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive],
                                     locale: Locale(identifier: "en_US_POSIX"))
                .components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
            let key = base.isEmpty ? row.id : base
            if let index = indices[key] {
                if !output[index].availableSources.contains(where: { $0.id == row.id }) {
                    output[index].availableSources.append(row)
                }
            } else {
                indices[key] = output.count
                output.append(Match(id: key, availableSources: [row]))
            }
        }
        return output
    }
}

enum Destination: Sendable, Equatable {
    case zip(URL), web(URL), magnet(String), share(URL, String, String)
}

protocol GameSourceProvider: Sendable {
    var source: Source { get }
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
        config.timeoutIntervalForRequest = 3
        config.timeoutIntervalForResource = 6
        config.httpMaximumConnectionsPerHost = 2
        session = URLSession(configuration: config)
    }

    struct Page: Sendable {
        let text: String
        let url: URL
    }

    func send(_ url: URL, source: String, referer: URL? = nil, post: Bool = false) async throws -> Page {
        let now = ContinuousClock.now
        let slot = max(now, slots[source] ?? now)
        slots[source] = slot.advanced(by: .seconds(1))
        try await ContinuousClock().sleep(until: slot)
        try Task.checkCancellation()
        var request = URLRequest(url: url, timeoutInterval: 3)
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
        guard let http = response as? HTTPURLResponse, 200..<300 ~= http.statusCode,
              let final = http.url, final.scheme == "https", data.count <= 4_000_000,
              let text = String(data: data, encoding: .utf8) else {
            throw URLError(.badServerResponse)
        }
        return Page(text: text, url: final)
    }
}

extension GameSourceProvider {
    func request<T>(path: String, query: [URLQueryItem] = [], post: Bool = false,
                    parse: (Transport.Page) throws -> T) async throws -> T {
        for host in source.hosts + source.mirrors {
            do {
                guard var parts = URLComponents(string: host), path.hasPrefix("/"), !path.hasPrefix("//") else {
                    throw URLError(.badURL)
                }
                parts.path = path
                parts.queryItems = query.isEmpty ? nil : query
                guard let url = parts.url, url.scheme == "https" else { throw URLError(.badURL) }
                return try parse(try await Transport.shared.send(url, source: source.id, post: post))
            } catch { try Task.checkCancellation() }
        }
        throw AppIssue("\(source.name) 暂时不可用，请稍后再试或切换来源。")
    }

    func decode(_ method: String, _ arguments: [String]) throws -> [RemoteGame] {
        let result = try Script(["providers"], object: "Parse").call(method, arguments)
        return try JSONDecoder().decode([RemoteGame].self, from: Data(result.utf8))
    }
}

struct MagnetProvider: GameSourceProvider {
    let source: Source

    func search(keyword: String, adult: Bool) async throws -> [RemoteGame] {
        guard adult || source.options.nsfw != true else { return [] }
        return try await request(path: source.options.searchPath ?? "/search.so",
                                 query: [.init(name: "title", value: keyword), .init(name: "p", value: "0")]) {
            try decode("searchGG", [$0.text])
        }
    }

    func detail(_ game: RemoteGame) async throws -> RemoteGame {
        try await request(path: source.options.viewPath ?? "/view.so", query: [.init(name: "id", value: game.id)]) {
            var result = game
            result.summary = try Script(["providers"], object: "Parse").call("detail", [$0.text])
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
        try await request(path: source.options.feed ?? "/rss/galgame.json",
                          query: adult ? [.init(name: "include_nsfw", value: "1")] : []) {
            try decode("feed", [$0.text, keyword])
        }
    }

    func detail(_ game: RemoteGame) async throws -> RemoteGame {
        try await request(path: game.path ?? "/galgame/\(game.id)") { page in
            let parser = try Script(["providers"], object: "Parse")
            var result = game
            let summary = try parser.call("detail", [page.text])
            if result.summary?.isEmpty != false { result.summary = summary }
            result.path = page.url.absoluteString
            return result
        }
    }

    func resolveDownload(_ game: RemoteGame) async throws -> Destination {
        if let template = source.options.downloadPath {
            let path = template.replacingOccurrences(of: "{id}", with: game.id)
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
        case "discuz": return DiscuzTemplate(source: self)
        default: return ArchiveTemplate(source: self)
        }
    }
}
