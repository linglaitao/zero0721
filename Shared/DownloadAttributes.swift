import ActivityKit
import Foundation

struct DownloadAttributes: ActivityAttributes {
    let id: UUID
    let title: String
    struct ContentState: Codable, Hashable {
        let percent: Int?
        let stage: String
        var received: Int64 = 0
        var total: Int64 = 0

        var hasKnownTotal: Bool { total > 0 }
        /// 0...1 when the server announced a length; otherwise nil so the bar renders indeterminate.
        var fraction: Double? {
            if total > 0 { return min(1, max(0, Double(received) / Double(total))) }
            if let percent { return min(1, max(0, Double(percent) / 100)) }
            return nil
        }
        /// Short trailing text: percentage when known, otherwise received size.
        var label: String {
            if total > 0 || percent != nil {
                let value = percent ?? Int((fraction ?? 0) * 100)
                return "\(value)%"
            }
            return received > 0 ? Self.size(received) : "…"
        }
        /// Expanded detail: percent plus transferred bytes.
        var detail: String {
            if total > 0 {
                return "\(label) · \(Self.size(received)) / \(Self.size(total))"
            }
            if received > 0 {
                return "\(Self.size(received)) · 总大小未知"
            }
            return "等待数据…"
        }
        static func size(_ bytes: Int64) -> String {
            let formatter = ByteCountFormatter()
            formatter.countStyle = .file
            formatter.allowedUnits = [.useKB, .useMB, .useGB]
            return formatter.string(fromByteCount: bytes)
        }
    }
}
