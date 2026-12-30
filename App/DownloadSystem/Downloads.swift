import Foundation
import Observation
import UIKit

struct Transfer: Codable, Identifiable {
    enum Phase: String, Codable {
        case running = "下载中", paused = "已暂停", checking = "校验与导入中", done = "已入库", failed = "失败"
    }
    let id: UUID
    let name: String
    let url: URL
    let sha256: String?
    var received: Int64 = 0
    var total: Int64 = 0
    var phase: Phase = .running
    var failure: String?
    var partial: URL { Paths.root.appending(path: id.uuidString + ".resume") }
    var archive: URL { Paths.root.appending(path: id.uuidString + ".zip") }
}

@MainActor
final class WakeDelegate: NSObject, UIApplicationDelegate {
    static var completion: (() -> Void)?
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        WakeDelegate.completion = completionHandler
    }
}

// The session uses OperationQueue.main. Move the ephemeral download before returning to URLSession.
@MainActor @Observable
final class Downloads: NSObject, @preconcurrency URLSessionDownloadDelegate {
    private(set) var jobs = [Transfer]()
    private let library: Library
    @ObservationIgnored private let status = DownloadStatus()
    private let stateFile = Paths.root.appending(path: "transfers.json")
    @ObservationIgnored private var active = [UUID: URLSessionDownloadTask]()
    @ObservationIgnored private var processing = Set<UUID>()
    @ObservationIgnored private var finishedEvents = false
    @ObservationIgnored private lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: "app.zero0721.transfers")
        config.sessionSendsLaunchEvents = true
        config.httpMaximumConnectionsPerHost = 2
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()

    init(library: Library) {
        self.library = library
        super.init()
        do {
            try FileManager.default.createDirectory(at: Paths.root, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: stateFile.path) {
                jobs = try JSONDecoder().decode([Transfer].self, from: Data(contentsOf: stateFile))
            }
        } catch { library.message = error.localizedDescription }
        Task { await reconnect() }
    }

    private func persist() {
        updateActivities()
        do { try JSONEncoder().encode(jobs).write(to: stateFile, options: .atomic) }
        catch { library.message = "下载状态保存失败。\(error.localizedDescription)" }
    }

    private func reconnect() async {
        let tasks = await session.allTasks
        for case let task as URLSessionDownloadTask in tasks {
            guard let id = UUID(uuidString: task.taskDescription ?? ""),
                  jobs.contains(where: { $0.id == id && $0.phase == .running }) else { task.cancel(); continue }
            active[id] = task
        }
        for job in jobs where job.phase == .running || job.phase == .checking {
            if FileManager.default.fileExists(atPath: job.archive.path) {
                process(job)
            } else if active[job.id] == nil {
                fail(job.id, "传输中断，可重试")
            }
        }
        updateActivities()
    }

    func updateActivities() { status.reconcile(jobs) }

    func enqueue(name: String, url: URL, digest: String? = nil) {
        guard url.scheme == "https", url.host != nil, url.user == nil, url.password == nil else {
            library.message = "请使用 HTTPS 直链"
            return
        }
        let job = Transfer(id: UUID(), name: name, url: url, sha256: digest)
        jobs.insert(job, at: 0)
        resume(job)
    }

    func resume(_ job: Transfer) {
        guard active[job.id] == nil, !processing.contains(job.id),
              let index = jobs.firstIndex(where: { $0.id == job.id }) else { return }
        let task: URLSessionDownloadTask
        if let data = try? Data(contentsOf: job.partial), !data.isEmpty {
            task = session.downloadTask(withResumeData: data)
            try? FileManager.default.removeItem(at: job.partial)
        } else {
            task = session.downloadTask(with: job.url)
            jobs[index].received = 0
        }
        jobs[index].phase = .running
        jobs[index].failure = nil
        task.taskDescription = job.id.uuidString
        active[job.id] = task
        persist()
        task.resume()
    }

    func pause(_ job: Transfer) {
        guard let task = active[job.id], let i = jobs.firstIndex(where: { $0.id == job.id }) else { return }
        jobs[i].phase = .paused
        persist()
        task.cancel(byProducingResumeData: { [weak self] data in
            Task { @MainActor in
                guard let self, self.active[job.id] === task else { return }
                if let data { try? data.write(to: job.partial, options: .atomic) }
                self.active[job.id] = nil
                if self.jobs.first(where: { $0.id == job.id })?.phase == .running { self.resume(job) }
            }
        })
    }

    func continueJob(_ job: Transfer) {
        if active[job.id] != nil, let i = jobs.firstIndex(where: { $0.id == job.id }) {
            jobs[i].phase = .running
            persist()
        } else { resume(job) }
    }

    func remove(_ job: Transfer) {
        guard !processing.contains(job.id) else { return }
        status.end(job.id)
        active.removeValue(forKey: job.id)?.cancel()
        try? FileManager.default.removeItem(at: job.partial)
        try? FileManager.default.removeItem(at: job.archive)
        jobs.removeAll { $0.id == job.id }
        persist()
    }

    private func fail(_ id: UUID, _ reason: String) {
        guard let i = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[i].phase = .failed
        jobs[i].failure = reason
        persist()
    }

    private func process(_ job: Transfer) {
        guard let i = jobs.firstIndex(where: { $0.id == job.id }),
              processing.insert(job.id).inserted else { return }
        jobs[i].phase = .checking
        persist()
        Task {
            defer {
                try? FileManager.default.removeItem(at: job.archive)
                processing.remove(job.id)
                finishIfReady()
            }
            do {
                let installed = try await library.install(job.archive, digest: job.sha256, id: job.id)
                if installed.title == job.id.uuidString { installed.title = job.name; library.persist() }
                if let i = jobs.firstIndex(where: { $0.id == job.id }) {
                    jobs[i].phase = .done
                    persist()
                }
            } catch { fail(job.id, error.localizedDescription) }
        }
    }

    func urlSession(_ session: URLSession, downloadTask task: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard let i = jobs.firstIndex(where: { $0.id.uuidString == task.taskDescription }),
              jobs[i].phase == .running else { return }
        if max(totalBytesExpectedToWrite, totalBytesWritten) > Int64(Package.maxBytes) {
            task.cancel()
            active[jobs[i].id] = nil
            fail(jobs[i].id, "文件超过 8 GiB")
            return
        }
        jobs[i].received = totalBytesWritten
        jobs[i].total = totalBytesExpectedToWrite
        status.sync(jobs[i])
    }

    func urlSession(_ session: URLSession, downloadTask task: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        guard let job = jobs.first(where: { $0.id.uuidString == task.taskDescription && $0.phase == .running }) else { return }
        active[job.id] = nil
        guard let response = task.response as? HTTPURLResponse, 200..<300 ~= response.statusCode,
              response.url?.scheme == "https", response.mimeType != "text/html" else {
            fail(job.id, "链接未返回 ZIP，请检查是否需要登录。")
            return
        }
        do {
            try FileManager.default.moveItem(at: location, to: job.archive)
            process(job)
        } catch { fail(job.id, error.localizedDescription) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error = error as NSError?, error.code != NSURLErrorCancelled,
              let job = jobs.first(where: { $0.id.uuidString == task.taskDescription && $0.phase == .running })
        else { return }
        active[job.id] = nil
        if let resume = error.userInfo[NSURLSessionDownloadTaskResumeData] as? Data {
            try? resume.write(to: job.partial, options: .atomic)
        }
        fail(job.id, error.localizedDescription)
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        finishedEvents = true
        finishIfReady()
    }

    private func finishIfReady() {
        guard finishedEvents, processing.isEmpty else { return }
        finishedEvents = false
        let callback = WakeDelegate.completion
        WakeDelegate.completion = nil
        callback?()
    }
}
