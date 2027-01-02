import ActivityKit
import UIKit

@MainActor
final class DownloadStatus {
    typealias Live = Activity<DownloadAttributes>
    private var latest: [UUID: DownloadAttributes.ContentState] = [:]
    private var lastUpdate: [UUID: Date] = [:]
    private var handles: [UUID: Live] = [:]
    private var ending = Set<UUID>()

    static func state(_ job: Transfer) -> DownloadAttributes.ContentState {
        let known = job.total > 0
        let percent: Int? = known ? Int(min(100, max(0, Double(job.received) / Double(job.total) * 100))) : nil
        let finished = job.phase == .checking || job.phase == .done
        return .init(percent: finished ? 100 : percent,
                     stage: job.phase.rawValue,
                     received: finished ? max(job.received, job.total) : job.received,
                     total: known ? job.total : 0)
    }

    func reconcile(_ jobs: [Transfer]) {
        for activity in Live.activities where !jobs.contains(where: { $0.id == activity.attributes.id }) {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        jobs.forEach { sync($0) }
    }

    @discardableResult
    func sync(_ job: Transfer) -> Bool {
        let id = job.id
        let existing = handles[id] ?? Live.activities.first { $0.attributes.id == id }
        guard job.phase == .running || job.phase == .checking || job.phase == .paused else {
            end(id)
            return false
        }
        let state = Self.state(job)
        let payload = ActivityContent(state: state, staleDate: Date().addingTimeInterval(300))
        if let existing {
            handles[id] = existing
            guard latest[id] != state else { return true }
            if latest[id]?.stage == state.stage, let last = lastUpdate[id], Date().timeIntervalSince(last) < 1 { return true }
            latest[id] = state
            lastUpdate[id] = Date()
            Task { await existing.update(payload) }
            return true
        }
        guard job.phase == .running, UIApplication.shared.applicationState == .active,
              ActivityAuthorizationInfo().areActivitiesEnabled,
              lastUpdate[id].map({ Date().timeIntervalSince($0) > 10 }) ?? true else { return false }
        lastUpdate[id] = Date()
        do {
            let attributes = DownloadAttributes(id: id, title: String(job.name.prefix(60)))
            let activity = try Live.request(attributes: attributes, content: payload, pushType: nil)
            handles[id] = activity
            latest[id] = state
            print("Live Activity started", activity.id)
            return true
        } catch {
            print("Live Activity unavailable", error.localizedDescription)
            return false
        }
    }

    func end(_ id: UUID) {
        latest[id] = nil
        lastUpdate[id] = nil
        guard let activity = handles.removeValue(forKey: id) ?? Live.activities.first(where: { $0.attributes.id == id }),
              ending.insert(id).inserted else { return }
        Task {
            await activity.end(nil, dismissalPolicy: .immediate)
            ending.remove(id)
        }
    }
}
