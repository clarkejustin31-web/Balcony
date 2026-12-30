import Foundation

/// archive.org keeps each film on several servers and sends every request to one of them. From one place the slowest can be
/// twenty times slower than the quickest, so this asks a few for the same small piece and goes on with the one that delivers first.
@MainActor
final class Mirrors {
    static let shared = Mirrors()
    private var won: [URL: (place: URL, when: Date)] = [:]
    private var racing: [URL: Task<URL, Never>] = [:]

    func quickest(_ url: URL, mobile: Bool = true) async -> URL {
        guard url.host() == "archive.org", url.path().hasPrefix("/download/") else { return url }
        if let hit = won[url], hit.when.timeIntervalSinceNow > -3600 { return hit.place }
        if let race = racing[url] { return await race.value }
        let race = Task { await Self.race(url, mobile) }
        racing[url] = race
        let place = await race.value
        racing[url] = nil
        if place != url { won[url] = (place, .now) }
        return place
    }
    /// After a failure the servers are asked again.
    func forget(_ url: URL) { won[url] = nil }

    nonisolated private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 8
        c.httpMaximumConnectionsPerHost = 8
        return URLSession(configuration: c)
    }()
    nonisolated private static func race(_ url: URL, _ mobile: Bool) async -> URL {
        await withTaskGroup(of: URL?.self) { g in
            for _ in 0..<4 {
                g.addTask {
                    var r = URLRequest(url: url)
                    r.allowsCellularAccess = mobile
                    r.setValue("bytes=0-393215", forHTTPHeaderField: "Range")
                    guard let (_, answer) = try? await session.data(for: r), (answer as? HTTPURLResponse)?.statusCode == 206 else { return nil }
                    return answer.url
                }
            }
            g.addTask { try? await Task.sleep(for: .seconds(8)); return url }
            var place = url, left = 4
            while left > 0, let one = await g.next() { if let one { place = one; break }; left -= 1 }
            g.cancelAll()
            return place
        }
    }
}
