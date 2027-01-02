import Foundation
import Observation
import UIKit

struct Transfer: Codable, Identifiable {
    enum Phase: String, Codable {
        case running = "下载中", paused = "已暂停", checking = "校验与导入中", done = "已入库", saved = "已下载", failed = "失败"
    }
    let id: UUID
    let name: String
    let url: URL
    let sha256: String?
    var file: RemoteFile? = nil
    var coverURL: String? = nil
    var received: Int64 = 0
    var total: Int64 = 0
    var phase: Phase = .running
    var failure: String?
    var partial: URL { Paths.root.appending(path: id.uuidString + ".resume") }
    // Keep the build-18 on-disk location so previously saved archives can be installed too.
    var namedArchive: String? {
        if let file, RemoteFile.validName(file.name), !file.name.lowercased().hasSuffix(".zip") { return file.name }
        if file == nil && RemoteFile.validName(name) && !name.lowercased().hasSuffix(".zip") { return name }
        return nil
    }
    var exported: Bool { namedArchive != nil }
    var folder: URL { Paths.root.appending(path: "Transfers").appending(path: id.uuidString) }
    var archive: URL {
        if let namedArchive {
            return folder.appendingPathComponent(namedArchive)
        }
        return Paths.root.appending(path: id.uuidString + ".zip")
    }

    func checkHeader(_ data: Data) throws {
        guard let file else { return }
        let name = file.name.lowercased()
        let valid: Bool
        if name.hasSuffix(".7z") || name.hasSuffix(".7z.001") {
            valid = data.starts(with: [0x37,0x7A,0xBC,0xAF,0x27,0x1C])
        } else if name.hasSuffix(".rar") || name.hasSuffix(".rar.001") {
            valid = data.starts(with: [0x52,0x61,0x72,0x21,0x1a,0x07])
        } else if name.hasSuffix(".zip") || name.hasSuffix(".zip.001") {
            valid = data.starts(with: [0x50,0x4b])
        } else {
            valid = !data.isEmpty && data.first != 0x3c
        }
        guard valid else { throw AppIssue("文件格式与所选压缩包不符，请重试或前往原站。") }
    }
}

@MainActor
final class WakeDelegate: NSObject, UIApplicationDelegate {
    static var completion: (() -> Void)?
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        WakeDelegate.completion = completionHandler
    }
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        PlayOrientation.mask
    }
}

// The session uses OperationQueue.main. Move the ephemeral download before returning to URLSession.
@MainActor @Observable
final class Downloads: NSObject, @preconcurrency URLSessionDownloadDelegate {
    private(set) var jobs = [Transfer]()
    private let library: Library
    @ObservationIgnored private let status = DownloadStatus()
    private let stateFile: URL
    private let sessionIdentifier: String
    @ObservationIgnored private var active = [UUID: URLSessionDownloadTask]()
    @ObservationIgnored private var resolving = [UUID: Task<Void, Never>]()
    @ObservationIgnored private var processing = Set<UUID>()
    @ObservationIgnored private var finishedEvents = false
    @ObservationIgnored private lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: self.sessionIdentifier)
        config.sessionSendsLaunchEvents = true
        config.httpMaximumConnectionsPerHost = 2
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()

    init(library: Library, sessionIdentifier: String = "app.zero0721.transfers", stateFile: URL? = nil) {
        self.library = library
        self.sessionIdentifier = sessionIdentifier
        self.stateFile = stateFile ?? Paths.root.appending(path: "transfers.json")
        super.init()
        do {
            try FileManager.default.createDirectory(at: Paths.root, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: self.stateFile.path) {
                jobs = try JSONDecoder().decode([Transfer].self, from: Data(contentsOf: self.stateFile))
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
            } else if active[job.id] == nil, resolving[job.id] == nil, !processing.contains(job.id) {
                fail(job.id, "传输中断，可重试")
            }
        }
        updateActivities()
    }

    func updateActivities() { status.reconcile(jobs) }

    func enqueue(name: String, url: URL, digest: String? = nil, file: RemoteFile? = nil, coverURL: String? = nil) {
        guard url.scheme == "https", url.host != nil, url.user == nil, url.password == nil else {
            library.message = "请使用 HTTPS 直链"
            return
        }
        let job = Transfer(id: UUID(), name: name, url: url, sha256: digest, file: file, coverURL: coverURL)
        jobs.insert(job, at: 0)
        resume(job)
    }

    func resume(_ job: Transfer) {
        guard active[job.id] == nil, !processing.contains(job.id),
              let index = jobs.firstIndex(where: { $0.id == job.id }) else { return }
        guard resolving[job.id] == nil else { return }
        if let file = job.file, job.phase == .failed || !FileManager.default.fileExists(atPath: job.partial.path) {
            // Fetch the current server-issued address immediately before transfer, including retries.
            try? FileManager.default.removeItem(at: job.partial)
            jobs[index].phase = .running
            jobs[index].failure = nil
            persist()
            resolving[job.id] = Task {
                do {
                    let link = try await file.resolve()
                    guard !Task.isCancelled else { return }
                    resolving[job.id] = nil
                    start(job, address: link)
                } catch {
                    guard !Task.isCancelled else { return }
                    resolving[job.id] = nil
                    fail(job.id, error.localizedDescription)
                }
            }
            return
        }
        start(job, address: job.url)
    }

    private func start(_ job: Transfer, address: URL) {
        guard let index = jobs.firstIndex(where: { $0.id == job.id }) else { return }
        let task: URLSessionDownloadTask
        if let data = try? Data(contentsOf: job.partial), !data.isEmpty {
            task = session.downloadTask(withResumeData: data)
            try? FileManager.default.removeItem(at: job.partial)
        } else {
            task = session.downloadTask(with: address)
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
        guard let i = jobs.firstIndex(where: { $0.id == job.id }) else { return }
        if let pending = resolving.removeValue(forKey: job.id) {
            pending.cancel()
            jobs[i].phase = .paused
            persist()
            return
        }
        guard let task = active[job.id] else { return }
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
        resolving.removeValue(forKey: job.id)?.cancel()
        status.end(job.id)
        active.removeValue(forKey: job.id)?.cancel()
        try? FileManager.default.removeItem(at: job.partial)
        try? FileManager.default.removeItem(at: job.archive)
        if job.exported { try? FileManager.default.removeItem(at: job.folder) }
        jobs.removeAll { $0.id == job.id }
        persist()
    }

    private func fail(_ id: UUID, _ reason: String) {
        guard let i = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[i].phase = .failed
        jobs[i].failure = reason
        persist()
    }

    func importSaved(_ job: Transfer) {
        guard job.phase == .saved else { return }
        guard FileManager.default.fileExists(atPath: job.archive.path) else {
            fail(job.id, "压缩包已移走，请重新下载。")
            return
        }
        process(job)
    }

    private func process(_ job: Transfer) {
        guard let i = jobs.firstIndex(where: { $0.id == job.id }),
              processing.insert(job.id).inserted else { return }
        jobs[i].failure = nil
        jobs[i].phase = .checking
        persist()
        Task {
            defer {
                processing.remove(job.id)
                finishIfReady()
            }
            do {
                let installed = try await library.install(job.archive, digest: job.sha256, id: job.id)
                if installed.title == job.id.uuidString {
                    installed.title = (job.name as NSString).deletingPathExtension
                    library.persist()
                }
                if !CoverStore.hasLocalCover(installed) {
                    await library.backfillCover(for: installed, remoteURL: job.coverURL)
                }
                try? FileManager.default.removeItem(at: job.archive)
                if job.exported { try? FileManager.default.removeItem(at: job.folder) }
                if let i = jobs.firstIndex(where: { $0.id == job.id }) {
                    jobs[i].phase = .done
                    persist()
                }
            } catch {
                if let i = jobs.firstIndex(where: { $0.id == job.id }) {
                    jobs[i].phase = .saved
                    jobs[i].failure = "未入库，压缩包已保留。\(error.localizedDescription)"
                    persist()
                }
            }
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
            fail(jobs[i].id, "文件超过 16 GiB")
            return
        }
        jobs[i].received = totalBytesWritten
        // Servers that omit Content-Length report -1; keep the last known total
        // so the live activity does not fall back to an unknown-size display.
        if totalBytesExpectedToWrite > 0 { jobs[i].total = totalBytesExpectedToWrite }
        status.sync(jobs[i])
    }

    func urlSession(_ session: URLSession, downloadTask task: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        guard let job = jobs.first(where: { $0.id.uuidString == task.taskDescription && $0.phase == .running }) else { return }
        active[job.id] = nil
        guard let response = task.response as? HTTPURLResponse, 200..<300 ~= response.statusCode,
              response.url?.scheme == "https", response.mimeType != "text/html", response.mimeType != "application/json" else {
            fail(job.id, "链接未返回文件，可能需要验证或重新取址。")
            return
        }
        do {
            // A truncated transfer must be reported as an incomplete
            // download, not fed to the extractor where it would surface
            // as a misleading "damaged archive". expectedContentLength
            // is -1 when the server did not declare a size.
            let expected = task.countOfBytesExpectedToReceive > 0
                ? task.countOfBytesExpectedToReceive
                : response.expectedContentLength
            let actual = (try FileManager.default.attributesOfItem(atPath: location.path)[.size]
                as? NSNumber)?.int64Value ?? -1
            if expected > 0, actual != expected {
                fail(job.id, "下载不完整（应 \(expected) 字节，实得 \(actual) 字节），请重试。")
                return
            }
            if job.file != nil {
                let handle = try FileHandle(forReadingFrom: location)
                defer { try? handle.close() }
                try job.checkHeader(try handle.read(upToCount: 8) ?? Data())
            }
            if job.exported {
                try FileManager.default.createDirectory(at: job.folder, withIntermediateDirectories: true)
            }
            // A retry may find the previous attempt's archive in place.
            try? FileManager.default.removeItem(at: job.archive)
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
