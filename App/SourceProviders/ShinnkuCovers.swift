import Foundation

/// Shinnku lists files without artwork. Look up only visible titles, never local filenames.
actor ShinnkuCovers {
    static let shared = ShinnkuCovers()
    private var hits = [String: URL]()
    private var misses = [String: Date]()

    private static let curated: [String: String] = {
        guard let file = Bundle.main.url(forResource: "CoverIndex", withExtension: "json"),
              let data = try? Data(contentsOf: file),
              let rows = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return rows
    }()

    private static let normalized: [String: String] = curated.reduce(into: [:]) { result, entry in
        let key = TitleGroup.key(query(entry.key))
        if !key.isEmpty, result[key] == nil { result[key] = entry.value }
    }

    /// Curated matches tolerate width/punctuation differences such as 千恋＊万花 vs 千恋万花.
    static func indexed(_ title: String) -> String? {
        if let exact = curated[title] { return exact }
        let cleaned = query(title)
        if let exact = curated[cleaned] { return exact }
        let key = TitleGroup.key(cleaned)
        guard !key.isEmpty else { return nil }
        return normalized[key]
    }

    static func query(_ title: String) -> String {
        let plain = title.precomposedStringWithCompatibilityMapping.replacingOccurrences(
            of: #"\s*(?:\[|\()(?:汉化|官中|心愿屋|乙女|已打|免安装|中文|硬盘版)[^\]\)]*(?:\]|\))\s*$"#,
            with: "", options: .regularExpression)
        return String(plain.trimmingCharacters(in: .whitespacesAndNewlines).prefix(110))
    }

    private struct VN: Decodable {
        struct Title: Decodable { let title: String }
        struct Art: Decodable { let url: URL; let sexual: Double; let violence: Double }
        let title: String
        let titles: [Title]
        let aliases: [String]
        let image: Art?
    }
    private struct Results: Decodable { let results: [VN] }

    static func pick(_ data: Data, query: String) throws -> URL? {
        let results = try JSONDecoder().decode(Results.self, from: data).results
        let key = TitleGroup.key(query)
        let exact = results.first {
            ([$0.title] + $0.aliases + $0.titles.map(\.title)).contains { TitleGroup.key($0) == key }
        }
        // A single alias hit can be a translated title missing from the returned title list.
        let candidate = exact ?? (results.count == 1 && key.count >= 4 ? results.first : nil)
        guard let image = candidate?.image, image.sexual < 1.5, image.violence < 1.5,
              image.url.host == "t.vndb.org", image.url.scheme == "https" else { return nil }
        return image.url
    }

    private struct Subjects: Decodable {
        struct Subject: Decodable {
            struct Images: Decodable { let large: URL? }
            let type: Int
            let name: String
            let name_cn: String?
            let images: Images?
        }
        let list: [Subject]?
    }

    private func bangumi(_ title: String) async throws -> URL? {
        guard var parts = URLComponents(string: "https://api.bgm.tv") else { return nil }
        parts.path = "/search/subject/" + title
        parts.queryItems = [.init(name: "type", value: "4"), .init(name: "responseGroup", value: "small")]
        guard let url = parts.url else { return nil }
        let page = try await Transport.shared.send(url, source: "bangumi-cover", timeout: 8)
        let records = try JSONDecoder().decode(Subjects.self, from: Data(page.text.utf8))
        let target = TitleGroup.key(title)
        let row = records.list?.first {
            $0.type == 4 && [$0.name, $0.name_cn ?? ""].contains { TitleGroup.key($0) == target }
        }
        guard let image = row?.images?.large, image.host == "lain.bgm.tv",
              var address = URLComponents(url: image, resolvingAgainstBaseURL: false) else { return nil }
        address.scheme = "https"
        return address.url
    }

    func find(_ raw: String, excluding: String?) async -> URL? {
        let title = Self.query(raw)
        let key = TitleGroup.key(title)
        guard !key.isEmpty, !Task.isCancelled else { return nil }
        if let result = hits[key], result.absoluteString != excluding { return result }
        if let stamp = misses[key], Date().timeIntervalSince(stamp) < 600 { return nil }
        // Bangumi first: lain.bgm.tv is reachable from the mainland without a proxy,
        // while VNDB covers often fail to load for the same users.
        if let address = try? await bangumi(title), address.absoluteString != excluding {
            hits[key] = address
            return address
        }
        if Task.isCancelled { return nil }
        if let url = URL(string: "https://api.vndb.org/kana/vn"), excluding == nil {
            let input: [String: Any] = ["filters": ["search","=",title],
                "fields": "title,titles.title,aliases,image.url,image.sexual,image.violence", "results": 6]
            if let body = try? JSONSerialization.data(withJSONObject: input),
               let page = try? await Transport.shared.send(url, source: "vndb-cover", post: true, timeout: 8, body: body),
               let address = try? Self.pick(Data(page.text.utf8), query: title) {
                hits[key] = address
                return address
            }
        }
        if !Task.isCancelled { misses[key] = Date() }
        return nil
    }
}
