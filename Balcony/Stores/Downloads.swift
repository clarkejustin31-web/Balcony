import SwiftUI
import AVFoundation
import Observation
import UniformTypeIdentifiers

/// One film on this iPhone, or on its way.
struct Download: Codable, Identifiable, Hashable {
    enum State: Codable, Hashable { case waiting, running, paused, done, failed(String) }
    var id: String                 // the movie or episode it belongs to
    var item: MetaItem
    var episode: Episode?
    var link: String
    var headers: [String: String]
    var quality: Int?
    var state: State
    var received: Int64
    var total: Int64
    var file: String
    var added: Date

    var share: Double { total > 0 ? Double(received) / Double(total) : 0 }
    var name: String { episode.map { "\(item.name), \($0.tag)" } ?? item.name }
    var isDone: Bool { state == .done }
    var isBusy: Bool { state == .running || state == .waiting }
}

/// A video the person added: copied into the app, or played from where it is.
struct OwnFile: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var file: String?              // inside the app's folder
    var bookmark: Data?            // or a pointer to a file somewhere else
    var bytes: Int64
    var seconds: Double
    var tall: Bool
    var added: Date
    var item: MetaItem { MetaItem(id: "file:\(id)", type: "file", name: name) }
}

/// Listens to one download session. Runs off the main thread, so it only passes messages along.
/// Every message carries the number of its task, so a late one can't touch a newer download of the same film.
private final class Courier: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    enum News: Sendable {
        case progress(String, Int, Int64, Int64)
        case arrived(String, Int, String)            // the last part is the file waiting in the inbox
        case stopped(String, Int, Data?, Stop)
        case noNetwork(String, Int)
        case allDone
    }
    enum Stop: Sendable { case cancelled, network, other(String) }

    /// Two sessions both count their tasks from one, so each adds its own start.
    let base: Int
    var tell: (@Sendable (News) -> Void)?
    private var last: [Int: Date] = [:]
    private let lock = NSLock()
    init(base: Int) { self.base = base }

    static let inbox: URL = {
        let u = Disk.folder.appending(path: "Inbox", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()

    func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten got: Int64, totalBytesExpectedToWrite all: Int64) {
        guard let id = t.taskDescription else { return }
        lock.lock()
        let now = Date(), due = now.timeIntervalSince(last[t.taskIdentifier] ?? .distantPast) > 0.4
        if due { last[t.taskIdentifier] = now }
        lock.unlock()
        if due { tell?(.progress(id, base + t.taskIdentifier, got, all)) }
    }
    func urlSession(_ s: URLSession, downloadTask t: URLSessionDownloadTask, didFinishDownloadingTo place: URL) {
        guard let id = t.taskDescription else { return }
        let number = base + t.taskIdentifier, code = (t.response as? HTTPURLResponse)?.statusCode ?? 200
        guard (200..<300).contains(code) else { tell?(.stopped(id, number, nil, .other("The server answered with error \(code)."))); return }
        // The system deletes its copy as soon as this method returns, so move it now.
        let name = UUID().uuidString
        do {
            try FileManager.default.moveItem(at: place, to: Self.inbox.appending(path: name))
            tell?(.arrived(id, number, name))
        } catch { tell?(.stopped(id, number, nil, .other("There isn't enough space on this iPhone."))) }
    }
    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let id = task.taskDescription, let error = error as NSError? else { return }
        let resume = error.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        let why: Stop = switch error.code {
        case NSURLErrorCancelled: .cancelled
        case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorDataNotAllowed, NSURLErrorTimedOut, NSURLErrorCannotConnectToHost, NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed: .network
        default: .other("The download stopped.")
        }
        tell?(.stopped(id, base + task.taskIdentifier, resume, why))
    }
    func urlSession(_ s: URLSession, taskIsWaitingForConnectivity t: URLSessionTask) {
        if let id = t.taskDescription { tell?(.noNetwork(id, base + t.taskIdentifier)) }
    }
    func urlSessionDidFinishEvents(forBackgroundURLSession s: URLSession) { tell?(.allDone) }
}

@MainActor @Observable
final class DownloadStore {
    private(set) var all: [Download] = []
    private(set) var files: [OwnFile] = []
    private(set) var speed: [String: Double] = [:]
    /// Set by the app when iOS wakes it for finished downloads.
    @ObservationIgnored var wakeDone: (() -> Void)?
    @ObservationIgnored private weak var settings: SettingsStore?
    /// Films that are waiting for Wi-Fi or for the internet to come back.
    private(set) var stuck: Set<String> = []

    // Films come in several times faster through a normal session, but that one stops when the app is closed.
    // So a film starts there, moves to the system's own downloader when you leave the app, and moves back when you return.
    private struct Job { let task: URLSessionDownloadTask; let number: Int; let front: Bool }
    @ObservationIgnored private let frontCourier = Courier(base: 0)
    @ObservationIgnored private let backCourier = Courier(base: 1_000_000)
    @ObservationIgnored private var jobs: [String: Job] = [:]
    @ObservationIgnored private var moving: Set<String> = []
    @ObservationIgnored private var finding: Set<String> = []       // looking for their quickest server
    @ObservationIgnored private var tries: [String: Int] = [:]
    @ObservationIgnored private var inFront = true
    @ObservationIgnored private var holding = false
    @ObservationIgnored private var hold = UIBackgroundTaskIdentifier.invalid
    @ObservationIgnored private var lastSeen: [String: (Date, Int64)] = [:]
    @ObservationIgnored private lazy var front: URLSession = {
        let c = URLSessionConfiguration.default
        c.waitsForConnectivity = true
        c.timeoutIntervalForRequest = 60
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.urlCache = nil
        return URLSession(configuration: c, delegate: frontCourier, delegateQueue: nil)
    }()
    @ObservationIgnored private lazy var back: URLSession = {
        let c = URLSessionConfiguration.background(withIdentifier: "com.yezirworks.balcony.downloads")
        c.isDiscretionary = false
        c.sessionSendsLaunchEvents = true
        c.networkServiceType = .video      // the usual kind is held back so far that a film takes hours
        return URLSession(configuration: c, delegate: backCourier, delegateQueue: nil)
    }()

    /// The folder the Files app shows as "Balcony".
    static let folder = URL.documentsDirectory

    init(settings: SettingsStore) {
        self.settings = settings
        all = Disk.read([Download].self, "downloads.json") ?? []
        files = Disk.read([OwnFile].self, "files.json") ?? []
        for c in [frontCourier, backCourier] { c.tell = { [weak self] news in Task { @MainActor in self?.hear(news) } } }
        Task { await pickUp() }
    }
    private func save() { Disk.write(all, "downloads.json"); Disk.write(files, "files.json") }

    /// After a restart: find the downloads the system kept going, and queue the ones it dropped.
    private func pickUp() async {
        for t in await back.allTasks.compactMap({ $0 as? URLSessionDownloadTask }) where t.state == .running || t.state == .suspended {
            if let id = t.taskDescription { jobs[id] = Job(task: t, number: backCourier.base + t.taskIdentifier, front: false) }
        }
        try? await Task.sleep(for: .milliseconds(500))      // what the system has to tell comes first
        for i in all.indices {
            if all[i].isBusy { all[i].state = jobs[all[i].id] == nil ? .waiting : .running }
            if all[i].isDone, !FileManager.default.fileExists(atPath: url(of: all[i]).path) { all[i].state = .failed("The file was deleted.") }
        }
        if inFront { move() }
        next()
    }

    // MARK: In front and behind

    /// A film that is being watched goes first: on a slow server a download would keep it from ever starting.
    func giveWay(_ on: Bool) {
        guard on != holding else { return }
        holding = on
        lastSeen = [:]
        for j in jobs.values where j.front { if on { j.task.suspend() } else { j.task.resume() } }
    }

    func appOpened() { inFront = true; move() }
    func appLeft() {
        inFront = false
        for id in finding { if let d = self[id], let link = URL(string: d.link) { begin(d, link) } }
        finding = []
        guard jobs.values.contains(where: \.front) else { return }
        // A few seconds to hand the films over before iOS puts the app to sleep.
        if hold == .invalid { hold = UIApplication.shared.beginBackgroundTask(withName: "Keep downloading") { [weak self] in self?.letGo() } }
        move()
    }
    private func letGo() { if hold != .invalid { UIApplication.shared.endBackgroundTask(hold); hold = .invalid } }

    /// Takes every running film to the session that fits, from the byte it had reached.
    private func move() {
        for (id, job) in jobs where job.front != inFront {
            jobs[id] = nil
            moving.insert(id)
            job.task.cancel { data in Task { @MainActor [weak self] in self?.carryOn(id, data) } }
        }
    }
    private func carryOn(_ id: String, _ data: Data?) {
        moving.remove(id)
        if let d = self[id] {
            if d.state == .running, jobs[id] == nil { launch(d, data) }
            else if d.state == .paused, let data { try? data.write(to: resumeFile(id)) }
        }
        if moving.isEmpty { letGo() }
    }
    private func launch(_ d: Download, _ data: Data?) {
        if let data { begin(d, (inFront ? front : back).downloadTask(withResumeData: data)); return }
        guard let link = URL(string: d.link) else { return }
        guard inFront else { begin(d, link); return }
        finding.insert(d.id)
        Task {
            let place = await Mirrors.shared.quickest(link, mobile: !(settings?.wifiOnly ?? true))
            if finding.remove(d.id) != nil { begin(d, place) }
        }
    }
    private func begin(_ d: Download, _ link: URL) {
        var r = URLRequest(url: link)
        r.allowsCellularAccess = !(settings?.wifiOnly ?? true)
        for (k, v) in d.headers { r.setValue(v, forHTTPHeaderField: k) }
        begin(d, (inFront ? front : back).downloadTask(with: r))
    }
    private func begin(_ d: Download, _ t: URLSessionDownloadTask) {
        // It may have been paused or removed while its server was being chosen.
        guard self[d.id]?.state == .running, jobs[d.id] == nil else { t.cancel(); return }
        t.taskDescription = d.id
        t.priority = URLSessionTask.highPriority
        jobs[d.id] = Job(task: t, number: (inFront ? frontCourier : backCourier).base + t.taskIdentifier, front: inFront)
        if !(holding && inFront) { t.resume() }
    }

    // MARK: Looking things up
    func url(of d: Download) -> URL { Self.folder.appending(path: d.file) }
    subscript(id: String) -> Download? { all.first { $0.id == id } }
    var active: [Download] { all.filter { !$0.isDone } }
    var done: [Download] { all.filter(\.isDone) }
    var used: Int64 { done.reduce(0) { $0 + $1.total } + files.filter { $0.file != nil }.reduce(0) { $0 + $1.bytes } }
    var free: Int64 {
        let v = try? Self.folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        let roomy = v?.volumeAvailableCapacityForImportantUsage ?? 0
        return roomy > 0 ? roomy : Int64(v?.volumeAvailableCapacity ?? 0)
    }
    func timeLeft(_ d: Download) -> String? {
        guard let v = speed[d.id], v > 1000, d.total > 0 else { return nil }
        let s = Double(d.total - d.received) / v
        return s < 60 ? "under a minute left" : s < 3600 ? "\(Int(s / 60) + 1) min left" : "\(Int(s / 3600))h \(Int(s.truncatingRemainder(dividingBy: 3600) / 60))m left"
    }

    // MARK: Starting, pausing, stopping
    enum Refusal: LocalizedError {
        case space(Int64), kind
        var errorDescription: String? {
            switch self {
            case .space(let n): "This film needs \(MediaText.size(n)). Free up some space first."
            case .kind: "This one can be streamed but not saved."
            }
        }
    }

    func start(_ s: StreamItem, item: MetaItem, episode: Episode?) throws {
        guard case .file(let link) = s.kind else { throw Refusal.kind }
        if let b = s.bytes, b + 300_000_000 > free { throw Refusal.space(b) }
        let id = episode?.id ?? item.id
        if let old = self[id] { if old.isBusy || old.isDone { return }; remove(old) }
        let end = link.pathExtension.lowercased()
        let kind = ["mp4", "m4v", "mov", "mkv", "avi", "webm"].contains(end) ? end : "mp4"
        var plain = item.name
        if let episode { plain += " \(episode.tag)" } else if let year = item.year { plain += " (\(year.prefix(4)))" }
        let d = Download(id: id, item: item, episode: episode, link: link.absoluteString, headers: s.headers, quality: s.quality, state: .waiting,
                         received: 0, total: s.bytes ?? 0, file: freeName(plain, kind), added: Date())
        all.insert(d, at: 0)
        save(); next()
    }

    private func freeName(_ name: String, _ kind: String) -> String {
        let safe = name.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>\n")).joined(separator: " ").split(separator: " ").joined(separator: " ")
        var out = "\(safe).\(kind)", n = 2
        while FileManager.default.fileExists(atPath: Self.folder.appending(path: out).path) || all.contains(where: { $0.file == out }) { out = "\(safe) \(n).\(kind)"; n += 1 }
        return out
    }
    private func resumeFile(_ id: String) -> URL { Courier.inbox.appending(path: "resume-" + AddonClient.escape(id)) }

    /// Fills the free places, oldest first.
    private func next() {
        var room = (settings?.atOnce ?? 2) - all.filter { $0.state == .running }.count
        for d in all.reversed() where d.state == .waiting && room > 0 {
            guard let i = all.firstIndex(where: { $0.id == d.id }) else { continue }
            let data = try? Data(contentsOf: resumeFile(d.id))
            if data != nil { try? FileManager.default.removeItem(at: resumeFile(d.id)) }
            all[i].state = .running
            launch(all[i], data)
            room -= 1
        }
        save()
    }

    func pause(_ d: Download) {
        guard let i = all.firstIndex(where: { $0.id == d.id }) else { return }
        all[i].state = .paused
        quiet(d.id)
        let place = resumeFile(d.id)
        jobs.removeValue(forKey: d.id)?.task.cancel { data in if let data { try? data.write(to: place) } }
        save(); next()
    }
    func resume(_ d: Download) {
        guard let i = all.firstIndex(where: { $0.id == d.id }) else { return }
        all[i].state = .waiting
        tries[d.id] = nil
        next()
    }
    func remove(_ d: Download) {
        jobs.removeValue(forKey: d.id)?.task.cancel()
        try? FileManager.default.removeItem(at: url(of: d))
        try? FileManager.default.removeItem(at: resumeFile(d.id))
        all.removeAll { $0.id == d.id }
        quiet(d.id)
        save(); next()
    }
    private func quiet(_ id: String) { speed[id] = nil; lastSeen[id] = nil; stuck.remove(id) }

    private func hear(_ news: Courier.News) {
        switch news {
        case .progress(let id, let number, let got, let total):
            guard jobs[id]?.number == number, let i = all.firstIndex(where: { $0.id == id }), all[i].state == .running else { return }
            all[i].received = got
            if total > 0 { all[i].total = total }
            stuck.remove(id); tries[id] = nil
            let now = Date()
            if let (when, had) = lastSeen[id], now.timeIntervalSince(when) > 0.2, got >= had {
                let v = Double(got - had) / now.timeIntervalSince(when)
                speed[id] = speed[id].map { $0 * 0.8 + v * 0.2 } ?? v
            }
            lastSeen[id] = (now, got)
        case .noNetwork(let id, let number):
            if jobs[id]?.number == number { quiet(id); stuck.insert(id) }
        case .arrived(let id, _, let name):
            let from = Courier.inbox.appending(path: name)
            jobs.removeValue(forKey: id)?.task.cancel(); quiet(id)
            guard let i = all.firstIndex(where: { $0.id == id }), !all[i].isDone else { try? FileManager.default.removeItem(at: from); return }
            var to = url(of: all[i])
            do {
                try? FileManager.default.removeItem(at: to)
                try FileManager.default.moveItem(at: from, to: to)
                var v = URLResourceValues(); v.isExcludedFromBackup = true
                try? to.setResourceValues(v)
                let size = (try? to.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? Int(all[i].total)
                all[i].total = Int64(size); all[i].received = Int64(size); all[i].state = .done
            } catch { all[i].state = .failed("The film couldn't be saved.") }
            save(); next()
        case .stopped(let id, let number, let data, let why):
            guard jobs[id] == nil || jobs[id]?.number == number, !moving.contains(id), let i = all.firstIndex(where: { $0.id == id }) else { return }
            jobs[id] = nil; quiet(id)
            if let data { try? data.write(to: resumeFile(id)) }
            guard all[i].state == .running else { return }
            switch why {
            case .other(let text): all[i].state = .failed(text)
            case .cancelled: all[i].state = .waiting          // stopped by the system: goes on from the same place
            case .network:
                tries[id, default: 0] += 1
                if tries[id]! > 5 { all[i].state = .failed("The connection was lost.") } else { all[i].state = .waiting }
            }
            save()
            Task { try? await Task.sleep(for: .seconds(Double(min(20, (tries[id] ?? 0) * 3)))); next() }
        case .allDone:
            wakeDone?(); wakeDone = nil
        }
    }

    // MARK: Your files

    /// Copies a video into the app, or remembers where it is so it can play from a drive or a Mac without taking space.
    func add(_ from: URL, copy: Bool) async throws {
        let open = from.startAccessingSecurityScopedResource()
        defer { if open { from.stopAccessingSecurityScopedResource() } }
        let name = from.deletingPathExtension().lastPathComponent
        let bytes = Int64((try? from.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
        var kept: String?
        var mark: Data?
        if copy {
            if bytes + 300_000_000 > free { throw Refusal.space(bytes) }
            let to = freeName(name, from.pathExtension.lowercased())
            let target = Self.folder.appending(path: to)
            try await Task.detached { try FileManager.default.copyItem(at: from, to: target) }.value
            kept = to
        } else {
            mark = try from.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        }
        let look = await Self.measure(kept.map { Self.folder.appending(path: $0) } ?? from)
        files.insert(OwnFile(id: UUID().uuidString, name: name, file: kept, bookmark: mark, bytes: bytes, seconds: look.0, tall: look.1, added: Date()), at: 0)
        save()
    }
    private static func measure(_ u: URL) async -> (Double, Bool) {
        let a = AVURLAsset(url: u)
        let d = (try? await a.load(.duration).seconds) ?? 0
        guard let t = try? await a.loadTracks(withMediaType: .video).first, let (size, turn) = try? await t.load(.naturalSize, .preferredTransform) else { return (d.isFinite ? d : 0, false) }
        let s = size.applying(turn)
        return (d.isFinite ? d : 0, abs(s.height) > abs(s.width))
    }
    /// Videos dropped into the Balcony folder from the Files app or a Mac show up by themselves.
    func scan() async {
        let known = Set(all.map(\.file) + files.compactMap(\.file))
        let found = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        for u in found where ["mp4", "m4v", "mov"].contains(u.pathExtension.lowercased()) && !known.contains(u.lastPathComponent) {
            let look = await Self.measure(u)
            guard !files.contains(where: { $0.file == u.lastPathComponent }) else { continue }
            let bytes = Int64((try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
            files.insert(OwnFile(id: UUID().uuidString, name: u.deletingPathExtension().lastPathComponent, file: u.lastPathComponent, bookmark: nil, bytes: bytes, seconds: look.0, tall: look.1, added: Date()), at: 0)
        }
        files.removeAll { f in f.file.map { !FileManager.default.fileExists(atPath: Self.folder.appending(path: $0).path) } ?? false }
        save()
    }
    func url(of f: OwnFile) -> URL? {
        if let file = f.file { return Self.folder.appending(path: file) }
        var old = false
        return f.bookmark.flatMap { try? URL(resolvingBookmarkData: $0, bookmarkDataIsStale: &old) }
    }
    func remove(_ f: OwnFile) {
        if let file = f.file { try? FileManager.default.removeItem(at: Self.folder.appending(path: file)) }
        files.removeAll { $0.id == f.id }
        save()
    }
}
