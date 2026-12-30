import Foundation

struct DirectProvider: GameSourceProvider {
    let source: Source

    private func index() async throws -> [RemoteGame] {
        guard let path = source.options.browsePath else { throw URLError(.badURL) }
        return try await request(path: path) { page in
            let records: [RemoteGame]
            if source.kind == "ifarchive" {
                records = try decode("archive", [page.text])
            } else {
                records = try JSONDecoder().decode([RemoteGame].self, from: Data(page.text.utf8))
            }
            return records.compactMap { record in
                var item = record
                guard let file = record.path, file.hasPrefix("/"), !file.hasPrefix("//"),
                      let url = URL(string: file, relativeTo: page.url)?.absoluteURL,
                      url.scheme == "https", url.host == page.url.host, url.pathExtension.lowercased() == "zip"
                else { return nil }
                item.download = url.absoluteString
                return item
            }
        }
    }

    func browse(_ chart: Chart, tag: String, page: Int, adult: Bool) async throws -> [RemoteGame] {
        guard page == 1 else { return [] }
        let items = try await index()
        return chart == .latest ? items.sorted { ($0.year ?? "") > ($1.year ?? "") } : items
    }

    func search(keyword: String, adult: Bool) async throws -> [RemoteGame] {
        let term = TitleGroup.key(keyword)
        guard !term.isEmpty else { return [] }
        return try await index().filter { TitleGroup.key($0.title + ($0.original ?? "")).contains(term) }
    }

    func detail(_ game: RemoteGame) async throws -> RemoteGame { game }
    func resolveDownload(_ game: RemoteGame) async throws -> Destination {
        guard let file = game.download, let url = URL(string: file),
              url.scheme == "https", url.pathExtension.lowercased() == "zip",
              let host = url.host, (source.hosts + source.mirrors).contains("https://" + host)
        else { throw AppIssue("没有可信的 HTTPS ZIP 地址") }
        return .zip(url)
    }
}

struct CszeProvider: GameSourceProvider {
    let source: Source

    func browse(_ chart: Chart, tag: String, page: Int, adult: Bool) async throws -> [RemoteGame] {
        guard adult else { return [] }
        return try await request(path: source.options.browsePath ?? "/list.php",
                                 query: [.init(name: "BoardID", value: "5"), .init(name: "Page", value: String(page))]) {
            try decode("csze", [$0.text])
        }
    }
    func search(keyword: String, adult: Bool) async throws -> [RemoteGame] {
        let term = TitleGroup.key(keyword)
        return try await browse(.magnet, tag: "", page: 1, adult: adult)
            .filter { TitleGroup.key($0.title).contains(term) }
    }
    private func page(_ game: RemoteGame) async throws -> String {
        try await request(path: source.options.viewPath ?? "/view.php",
                          query: [.init(name: "id", value: game.id)]) { $0.text }
    }
    func detail(_ game: RemoteGame) async throws -> RemoteGame {
        var result = game
        let html = try await page(game)
        let parser = try Script(["providers"], object: "Parse")
        result.summary = try parser.call("detail", [html])
        result.download = try parser.call("magnet", [html])
        return result
    }
    func resolveDownload(_ game: RemoteGame) async throws -> Destination {
        if let value = game.download, value.hasPrefix("magnet:?xt=urn:btih:") { return .magnet(value) }
        guard let url = Listing(source: source, game: game).siteURL else { throw URLError(.badURL) }
        return .web(url)
    }
}
