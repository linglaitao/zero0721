import Foundation
import Observation

enum Chart: String, CaseIterable, Sendable {
    case popular = "view_7d_desc"
    case latest = "resource_updated_desc"
    case rating = "rating_desc"
    case magnet = "magnet"
    case direct = "direct"
    case featured = "featured"

    var label: String {
        switch self {
        case .popular: return "热门"
        case .latest: return "最新"
        case .rating: return "高分"
        case .magnet: return "磁力"
        case .direct: return "直链"
        case .featured: return "精选"
        }
    }
}

struct TitleGroup: Decodable, Sendable {
    let title, ggQuery: String
    let aliases: [String]
    let cover: String?
    let safeCover: String?
    static func key(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive],
                     locale: Locale(identifier: "en_US_POSIX"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
    }
    static func terms(_ input: String) -> [String] {
        let raw = input.precomposedStringWithCompatibilityMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = raw.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count >= 2 }
        let compact = parts.joined()
        var words = [raw, compact] + parts
        if compact.count >= 4, compact.unicodeScalars.prefix(2).allSatisfy({ (0x3400...0x9fff).contains(Int($0.value)) }) {
            words.append(String(compact.prefix(2)))
        }
        var seen = Set<String>()
        return Array(words.filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(3))
    }

    var keys: [String] { ([title] + aliases).map(Self.key).filter { !$0.isEmpty } }
}

struct BrowseQuery: Equatable {
    var input: String
    var chart: Chart
    var tag: String
    var adult: Bool
    var disabled: Set<String>
    var version: Int
    var keyword: String { String(input.trimmingCharacters(in: .whitespacesAndNewlines).prefix(107)) }
    var searching: Bool { !keyword.isEmpty }
}

struct Catalog: Decodable {
    let version: Int
    let sources: [Source]
    let titleGroups: [TitleGroup]?

    func group(for keyword: String) -> TitleGroup? {
        let key = TitleGroup.key(keyword)
        return titleGroups?.first { $0.keys.contains(key) }
    }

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
    private var fetched: [Listing] = []
    private var page = 0
    private var last: BrowseQuery?
    var catalog: Catalog
    var disabled: Set<String> {
        didSet { UserDefaults.standard.set(Array(disabled), forKey: "disabled"); clear() }
    }
    var adult: Bool {
        didSet { UserDefaults.standard.set(adult, forKey: "adult"); clear() }
    }
    var matches = [Match]()
    var failures = [String: String]()
    var busy = false
    var canLoadMore = false
    var notice: String?
    var status = "内置清单"

    init() {
        let local = Bundle.main.url(forResource: "sources", withExtension: "json")
            .flatMap { try? Catalog.parse(Data(contentsOf: $0)) }
        let cached = try? Catalog.parse(Data(contentsOf: Paths.root.appending(path: "catalog.json")))
        catalog = [local, cached].compactMap { $0 }.max(by: { $0.version < $1.version }) ??
            Catalog(version: 0, sources: [], titleGroups: nil)
        adult = UserDefaults.standard.bool(forKey: "adult")
        disabled = Set(UserDefaults.standard.stringArray(forKey: "disabled") ?? [])
        if !UserDefaults.standard.bool(forKey: "directDefaultsV8") {
            disabled.formUnion(catalog.sources.filter { $0.options.defaultOff == true }.map(\.id))
            UserDefaults.standard.set(Array(disabled), forKey: "disabled")
            UserDefaults.standard.set(true, forKey: "directDefaultsV8")
        }
        // The old website placeholder had no toggle. Migrate its default once.
        if !UserDefaults.standard.bool(forKey: "publicFilesV10") {
            disabled.remove("touchgal")
            disabled.formIntersection(Set(catalog.sources.map(\.id)))
            UserDefaults.standard.set(Array(disabled), forKey: "disabled")
            UserDefaults.standard.set(true, forKey: "publicFilesV10")
        }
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
        generation = UUID()
        busy = false
        last = nil
        page = 0
        fetched = []
        canLoadMore = false
        notice = nil
        matches = []
        failures = [:]
    }

    func load(_ query: BrowseQuery, next: Bool = false, force: Bool = false) async {
        guard !Task.isCancelled else { return }
        if next {
            guard query == last, canLoadMore, !busy else { return }
        } else if !force, last == query, !matches.isEmpty, !busy { return }
        let previous = last == query ? fetched : []
        if !next { clear() }
        generation = UUID()
        let current = generation
        last = query
        let requested = next ? page + 1 : 1
        let group = catalog.group(for: query.keyword)
        let term = group?.title ?? query.keyword
        let groups = catalog.titleGroups ?? []
        let active = catalog.sources.filter {
            guard $0.status == "alive", $0.supported, !query.disabled.contains($0.id) else { return false }
            if query.searching {
                if ["touchgal", "shinnku"].contains($0.kind) { return query.adult || group != nil }
                return $0.kind != "csze" || query.adult
            }
            let files = ($0.kind == "direct" && ["", "direct"].contains(query.tag)) ||
                (($0.kind == "shinnku" || $0.kind == "letmoe") && query.tag != "direct")
            switch query.chart {
            case .magnet: return $0.magnetic && query.adult
            case .direct, .featured: return files
            case .latest where query.disabled.contains("kungal"): return files
            default: return $0.kind == "jsonfeed"
            }
        }
        guard !active.isEmpty else {
            notice = "未启用可用来源，请在设置中检查来源开关。"
            return
        }
        notice = nil
        busy = true
        defer {
            if generation == current {
                busy = false
                if Task.isCancelled { last = nil }
            }
        }
        let safeCache = !query.searching && !query.adult && active.count == 1 && active.first?.kind == "jsonfeed"
        let disk = URL.cachesDirectory.appending(path: "safe-works-\(query.version)-\(query.chart.rawValue)-\(query.tag).json")
        if !next && !query.searching {
            if !previous.isEmpty {
                matches = Match.merge(previous)
            } else if safeCache, let cached = try? JSONDecoder().decode([RemoteGame].self, from: Data(contentsOf: disk)) {
                matches = Match.merge(cached.map { Listing(source: active[0], game: $0) })
            }
        }
        if query.searching && !force {
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
        }
        guard generation == current, !Task.isCancelled else { return }
        var more = false
        await withTaskGroup(of: (Source, [RemoteGame], String?).self) { tasks in
            for source in active {
                tasks.addTask {
                    do {
                        if query.searching {
                            let keyword = source.magnetic ? group?.ggQuery ?? query.keyword : term
                            var items = try await source.provider.search(keyword: keyword, adult: query.adult)
                            if items.isEmpty, source.kind == "magnet", group != nil, keyword != term {
                                items = try await source.provider.search(keyword: term, adult: query.adult)
                            }
                            return (source, items, nil)
                        }
                        if source.kind == "shinnku", !query.adult {
                            // Text-only mode lists curated titles straight from the public
                            // folders; the provider keeps only entries with a curated cover.
                            var rows = try await source.provider.browse(query.chart, tag: query.tag,
                                                                        page: requested, adult: false)
                            if rows.isEmpty, requested == 1 {
                                for known in groups.prefix(4) {
                                    let results = try await source.provider.search(keyword: known.title, adult: false)
                                    rows += results.filter { known.keys.contains(TitleGroup.key($0.title)) }
                                }
                            }
                            return (source, rows, nil)
                        }
                        let items = try await source.provider.browse(query.chart, tag: query.tag,
                                                                    page: requested, adult: query.adult)
                        return (source, items, nil)
                    } catch { return (source, [], error.localizedDescription) }
                }
            }
            for await (source, games, error) in tasks {
                guard generation == current, !Task.isCancelled else { tasks.cancelAll(); return }
                failures[source.id] = error
                notice = failures.isEmpty ? nil : failures.values.sorted().joined(separator: "\n")
                if error != nil { continue }
                let existing = Set(fetched.map(\.id))
                // The API's cover_sfw may still be marked suggestive. Do not auto-promote those covers.
                let visible = games.compactMap { game -> RemoteGame? in
                    guard !source.direct && !query.searching && !query.adult else { return game }
                    if game.work == true { return game.browseSafe == true ? game : nil }
                    var fallback = game
                    fallback.cover = nil
                    return fallback
                }
                let additions = visible.map { Listing(source: source, game: $0) }.filter { !existing.contains($0.id) }
                fetched += additions
                matches = Match.merge(fetched, groups: groups, term: term)
                if !query.searching {
                    page = requested
                    more = more || (!games.isEmpty && (visible.isEmpty || !additions.isEmpty) &&
                        (source.magnetic || games.count >= 24))
                    canLoadMore = more
                    if safeCache && requested == 1, let data = try? JSONEncoder().encode(visible) {
                        try? data.write(to: disk, options: .atomic)
                    }
                }
            }
        }
        guard generation == current, !Task.isCancelled else { return }
    }
}
