import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum AddonError: LocalizedError, Equatable {
    case badLink, notAnAddon, offline, slow, server(Int), needsSetup

    var errorDescription: String? {
        switch self {
        case .badLink: return "That isn't a full link. An add-on link starts with https:// and ends with manifest.json."
        case .notAnAddon: return "There's no add-on at this link. Check that it ends with manifest.json."
        case .offline: return "You're offline. Connect to the internet and try again."
        case .slow: return "The add-on took too long to answer. Try again in a moment."
        case .server(let code): return "The add-on's server has a problem (error \(code)). Try again later."
        case .needsSetup: return "This add-on has to be set up on its website first. Do that, then paste the new link here."
        }
    }
}

/// Talks to add-ons. The format is open: a manifest.json that says what the add-on offers, then one JSON file per question.
enum AddonClient {
    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 15
        c.timeoutIntervalForResource = 40
        c.httpMaximumConnectionsPerHost = 6
        #if !canImport(FoundationNetworking)
        c.urlCache = URLCache(memoryCapacity: 24_000_000, diskCapacity: 160_000_000)
        #endif
        c.httpAdditionalHeaders = ["Accept": "application/json", "User-Agent": "Balcony/1.0"]
        return URLSession(configuration: c)
    }()

    // MARK: Links

    /// Accepts what people really paste: spaces, a stremio:// link, or a site address without the file name.
    static func manifestURL(from pasted: String) -> URL? {
        var s = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.lowercased().hasPrefix("stremio://") { s = "https://" + s.dropFirst("stremio://".count) }
        if !s.contains("://") { s = "https://" + s }
        guard var parts = URLComponents(string: s), let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = parts.host, host.contains(".") || host == "localhost" else { return nil }
        parts.fragment = nil
        var path = parts.percentEncodedPath
        if path.hasSuffix("/configure") { path = String(path.dropLast("/configure".count)) }
        if !path.hasSuffix("manifest.json") { path += (path.hasSuffix("/") ? "" : "/") + "manifest.json" }
        parts.percentEncodedPath = path
        return parts.url
    }

    static func base(of manifest: URL) -> String {
        let s = manifest.absoluteString
        guard let r = s.range(of: "/manifest.json", options: .backwards) else { return s }
        return String(s[..<r.lowerBound])
    }

    private static let safe: CharacterSet = {
        var set = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        set.insert(charactersIn: "-_.!~*'()")
        return set
    }()
    static func escape(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: safe) ?? s }

    static func link(_ base: String, _ resource: String, _ type: String, _ id: String, _ extra: [(String, String)] = []) -> URL? {
        var s = "\(base)/\(resource)/\(escape(type))/\(escape(id))"
        if !extra.isEmpty { s += "/" + extra.map { "\(escape($0.0))=\(escape($0.1))" }.joined(separator: "&") }
        return URL(string: s + ".json")
    }

    // MARK: Questions

    static func data(_ url: URL) async throws -> Data {
        do {
            let (data, response) = try await session.data(from: url)
            if let code = (response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(code) { throw AddonError.server(code) }
            return data
        } catch let e as URLError {
            switch e.code {
            case .cancelled: throw CancellationError()
            case .timedOut: throw AddonError.slow
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed: throw AddonError.offline
            default: throw AddonError.notAnAddon
            }
        }
    }

    /// Many listed trailers have been taken down. YouTube says so without a key.
    static func firstWorking(_ trailers: [String]) async -> String? {
        for id in trailers.prefix(5) {
            guard let u = URL(string: "https://www.youtube.com/oembed?format=json&url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3D\(escape(id))") else { continue }
            if (try? await data(u)) != nil { return id }
        }
        return nil
    }

    static func manifest(at url: URL) async throws -> (Manifest, Data) {
        let raw: Data
        do { raw = try await data(url) } catch AddonError.server(400..<500) { throw AddonError.notAnAddon }
        guard let m = try? JSONDecoder().decode(Manifest.self, from: raw), !(m.resources.isEmpty && m.catalogs.isEmpty) else { throw AddonError.notAnAddon }
        return (m, raw)
    }

    private struct Metas: Decodable {
        let metas: [RawMeta]
        private enum Keys: String, CodingKey { case metas }
        init(from d: Decoder) throws { metas = try d.container(keyedBy: Keys.self).many(.metas, RawMeta.self) }
    }
    private struct Meta: Decodable { let meta: RawMeta }
    private struct Streams: Decodable {
        let streams: [RawStream]
        private enum Keys: String, CodingKey { case streams }
        init(from d: Decoder) throws { streams = try d.container(keyedBy: Keys.self).many(.streams, RawStream.self) }
    }
    private struct Subs: Decodable {
        let subtitles: [RawSubtitle]
        private enum Keys: String, CodingKey { case subtitles }
        init(from d: Decoder) throws { subtitles = try d.container(keyedBy: Keys.self).many(.subtitles, RawSubtitle.self) }
    }

    static func catalog(_ base: String, type: String, id: String, extra: [(String, String)] = []) async throws -> [MetaItem] {
        if base == FreeFilms.base { return FreeFilms.catalog(extra) }
        guard let url = link(base, "catalog", type, id, extra) else { throw AddonError.badLink }
        let found = try JSONDecoder().decode(Metas.self, from: try await data(url)).metas.map(\.detail.item)
        var seen = Set<String>()
        return found.filter { seen.insert($0.id).inserted }
    }

    static func meta(_ base: String, type: String, id: String) async throws -> MetaDetail {
        guard let url = link(base, "meta", type, id) else { throw AddonError.badLink }
        return try JSONDecoder().decode(Meta.self, from: try await data(url)).meta.detail
    }

    static func streams(_ base: String, name: String, type: String, id: String) async throws -> [StreamItem] {
        if base == FreeFilms.base { return FreeFilms.streams(id) }
        guard let url = link(base, "stream", type, id) else { throw AddonError.badLink }
        return try JSONDecoder().decode(Streams.self, from: try await data(url)).streams.enumerated().compactMap { $1.item(from: name, at: $0) }
    }

    static func subtitles(_ base: String, type: String, id: String) async throws -> [SubtitleItem] {
        guard let url = link(base, "subtitles", type, id) else { throw AddonError.badLink }
        return try JSONDecoder().decode(Subs.self, from: try await data(url)).subtitles.compactMap(\.item)
    }
}
