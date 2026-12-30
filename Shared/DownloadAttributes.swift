import ActivityKit
import Foundation

struct DownloadAttributes: ActivityAttributes {
    let id: UUID
    let title: String
    struct ContentState: Codable, Hashable {
        let percent: Int?
        let stage: String
        var fraction: Double { Double(percent ?? 0) / 100 }
        var label: String { percent.map { String($0) + "%" } ?? "…" }
    }
}
