import Foundation
import Observation

struct Catalog: Decodable {
    let version: Int
    let sources: [Source]

    static func parse(_ data: Data) throws -> Catalog {
        let result = try JSONDecoder().decode(Catalog.self, from: data)
        guard (1...40).contains(result.sources.count),
              Set(result.sources.map(\.id)).count == result.sources.count,
              result.sources.allSatisfy({ source in
                  (source.status != "alive" || !source.hosts.isEmpty) &&
                  ["alive", "unstable", "dead"].contains(source.status) &&
                  (source.hosts + source.mirrors).allSatisfy {
                      guard let url = URL(string: $0), let host = url.host else { return false }
                      return url.scheme == "https" && url.user == nil && url.password == nil &&
                          url.port == nil && url.path.isEmpty && host.contains(".")
                  }
              }) else { throw AppIssue("来源清单无效") }
        return result
    }
}

@MainActor @Observable
final class Discovery {
    static let repository = "https://github.com/linglaitao/zero0721"
    static let remote = "https://raw.githubusercontent.com/linglaitao/zero0721/main/"
    private let cache = Paths.root.appending(path: "catalog.json")
    private var generation = UUID()
    private var searchTask: Task<Void, Never>?
    var catalog: Catalog
    var disabled: Set<String> {
        didSet { UserDefaults.standard.set(Array(disabled), forKey: "disabled"); clear() }
    }
    var adult: Bool {
        didSet { UserDefaults.standard.set(adult, forKey: "adult"); clear() }
    }
    var matches = [Match]()
    var unstable = Set<String>()
    var busy = false
    var searched = false
    var status = "内置清单"

    init() {
        let local = Bundle.main.url(forResource: "sources", withExtension: "json")
            .flatMap { try? Catalog.parse(Data(contentsOf: $0)) }
        let cached = try? Catalog.parse(Data(contentsOf: Paths.root.appending(path: "catalog.json")))
        catalog = [local, cached].compactMap { $0 }.max(by: { $0.version < $1.version }) ??
            Catalog(version: 0, sources: [])
        disabled = Set(UserDefaults.standard.stringArray(forKey: "disabled") ?? [])
        adult = UserDefaults.standard.bool(forKey: "adult")
        if cached?.version == catalog.version { status = "上次可用清单" }
    }

    func refresh() async {
        guard let url = URL(string: Self.remote + "sources.json") else { return }
        status = "正在更新"
        do {
            let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 6))
            guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 128 * 1024 else {
                throw URLError(.badServerResponse)
            }
            let result = try Catalog.parse(data)
            if result.version > catalog.version {
                try FileManager.default.createDirectory(at: Paths.root, withIntermediateDirectories: true)
                try data.write(to: cache, options: .atomic)
                catalog = result
                clear()
            }
            status = "已是最新"
        } catch { status = "更新失败，继续使用已有清单" }
    }

    func clear() {
        searchTask?.cancel()
        generation = UUID()
        busy = false
        searched = false
        matches = []
        unstable = []
    }

    func search(_ input: String) {
        clear()
        let keyword = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        let current = generation
        let allowAdult = adult
        let active = catalog.sources.filter {
            $0.status == "alive" && $0.supported && !disabled.contains($0.id) &&
                (allowAdult || $0.options.nsfw != true)
        }
        busy = true
        searchTask = Task {
            await withTaskGroup(of: (Source, [RemoteGame]?).self) { group in
                for source in active {
                    group.addTask {
                        let results = try? await source.provider.search(keyword: keyword, adult: allowAdult)
                        return (source, results)
                    }
                }
                var rows = [Listing]()
                for await (source, games) in group {
                    guard generation == current else { return }
                    if let games {
                        rows += games.map { Listing(source: source, game: $0) }
                        matches = Match.merge(rows)
                    } else { unstable.insert(source.id) }
                }
            }
            guard generation == current else { return }
            busy = false
            searched = true
        }
    }
}
