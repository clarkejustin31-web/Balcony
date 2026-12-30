import Foundation

// MARK: - Reading messy JSON

/// Some add-ons send text with web codes left in it, such as O&apos;Dea.
enum WebText {
    private static let codes = [("&apos;", "'"), ("&#39;", "'"), ("&#x27;", "'"), ("&quot;", "\""), ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " "), ("&amp;", "&")]
    static func plain(_ s: String) -> String {
        guard s.contains("&"), s.contains(";") else { return s }
        return codes.reduce(s) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }
}

/// Add-ons are written by many people: a number can arrive as text, a list as one string.
struct Loose: Decodable {
    let text: String?
    let list: [String]

    init(from decoder: Decoder) throws {
        let box = try decoder.singleValueContainer()
        var found: String?
        var many: [String] = []
        if let s = try? box.decode(String.self) {
            let t = WebText.plain(s).trimmingCharacters(in: .whitespacesAndNewlines)
            found = t.isEmpty ? nil : t
            many = t.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        } else if let n = try? box.decode(Double.self) {
            let t = n == n.rounded() && abs(n) < 1e15 ? String(Int64(n)) : String(n)
            found = t
            many = [t]
        } else if let a = try? box.decode([Loose].self) {
            many = a.compactMap(\.text)
            found = many.first
        }
        text = found
        list = many
    }
}

/// Reads a list and skips the entries that make no sense, instead of losing the whole list.
struct Lossy<Element: Decodable>: Decodable {
    let items: [Element]
    private struct Skip: Decodable { init(from decoder: Decoder) throws {} }

    init(from decoder: Decoder) throws {
        var box = try decoder.unkeyedContainer()
        var out: [Element] = []
        while !box.isAtEnd {
            let at = box.currentIndex
            if (try? box.decodeNil()) == true { continue }
            if let v = try? box.decode(Element.self) { out.append(v) } else { _ = try? box.decode(Skip.self) }
            if box.currentIndex == at { break }
        }
        items = out
    }
}

extension KeyedDecodingContainer {
    func text(_ key: Key) -> String? { (try? decodeIfPresent(Loose.self, forKey: key))?.text }
    func list(_ key: Key) -> [String] { (try? decodeIfPresent(Loose.self, forKey: key))?.list ?? [] }
    func many<T: Decodable>(_ key: Key, _ type: T.Type) -> [T] { (try? decodeIfPresent(Lossy<T>.self, forKey: key))?.items ?? [] }
    func flag(_ key: Key) -> Bool { (try? decodeIfPresent(Bool.self, forKey: key)) ?? false }
}

enum When {
    private static let full: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    private static let plain = ISO8601DateFormatter()
    private static let day: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd"; return f
    }()
    static func date(_ s: String?) -> Date? {
        guard let s else { return nil }
        return full.date(from: s) ?? plain.date(from: s) ?? day.date(from: String(s.prefix(10)))
    }
}

// MARK: - An add-on's description of itself

struct Manifest: Decodable, Hashable {
    let id: String
    let name: String
    let version: String
    let summary: String?
    let logo: String?
    let types: [String]
    let idPrefixes: [String]
    let resources: [Resource]
    let catalogs: [Catalog]
    let configurable: Bool
    let needsSetup: Bool

    struct Resource: Decodable, Hashable {
        let name: String
        let types: [String]?
        let idPrefixes: [String]?
        private enum Keys: String, CodingKey { case name, types, idPrefixes }
        init(from decoder: Decoder) throws {
            if let s = try? decoder.singleValueContainer().decode(String.self) {
                name = s; types = nil; idPrefixes = nil
                return
            }
            let c = try decoder.container(keyedBy: Keys.self)
            name = try c.decode(String.self, forKey: .name)
            types = try? c.decodeIfPresent([String].self, forKey: .types)
            idPrefixes = try? c.decodeIfPresent([String].self, forKey: .idPrefixes)
        }
    }

    struct Extra: Decodable, Hashable {
        let name: String
        let isRequired: Bool
        let options: [String]
        private enum Keys: String, CodingKey { case name, isRequired, options }
        init(name: String, isRequired: Bool = false, options: [String] = []) {
            self.name = name; self.isRequired = isRequired; self.options = options
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            name = try c.decode(String.self, forKey: .name)
            isRequired = c.flag(.isRequired)
            options = c.many(.options, Loose.self).compactMap(\.text)
        }
    }

    struct Catalog: Decodable, Hashable {
        let type: String
        let id: String
        let name: String?
        let extra: [Extra]
        private enum Keys: String, CodingKey { case type, id, name, extra, extraSupported, extraRequired, genres }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            type = try c.decode(String.self, forKey: .type)
            id = try c.decode(String.self, forKey: .id)
            name = c.text(.name)
            var found = c.many(.extra, Extra.self)
            if found.isEmpty {   // the older way of writing the same thing
                let must = c.list(.extraRequired)
                found = c.list(.extraSupported).map { n in
                    Extra(name: n, isRequired: must.contains(n), options: n == "genre" ? c.many(.genres, Loose.self).compactMap(\.text) : [])
                }
            }
            extra = found
        }
    }

    private enum Keys: String, CodingKey { case id, name, version, description, logo, types, idPrefixes, resources, catalogs, behaviorHints }
    private struct Hints: Decodable {
        let configurable: Bool?
        let configurationRequired: Bool?
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        id = try c.decode(String.self, forKey: .id)
        name = c.text(.name) ?? id
        version = c.text(.version) ?? "1.0.0"
        summary = c.text(.description)
        logo = c.text(.logo)
        types = c.many(.types, Loose.self).compactMap(\.text)
        idPrefixes = c.many(.idPrefixes, Loose.self).compactMap(\.text)
        resources = c.many(.resources, Resource.self)
        catalogs = c.many(.catalogs, Catalog.self)
        let hints = try? c.decodeIfPresent(Hints.self, forKey: .behaviorHints)
        configurable = hints?.configurable ?? false
        needsSetup = hints?.configurationRequired ?? false
    }

    func provides(_ resource: String, type: String, id: String? = nil) -> Bool {
        resources.contains { r in
            guard r.name == resource, (r.types ?? types).contains(type) else { return false }
            guard let id else { return true }
            let p = r.idPrefixes ?? idPrefixes
            return p.isEmpty || p.contains { id.hasPrefix($0) }
        }
    }

    /// What it adds, in words a person would use.
    var gives: [String] {
        var out: [String] = []
        if !catalogs.isEmpty { out.append("Lists") }
        if resources.contains(where: { $0.name == "meta" }) { out.append("Movie details") }
        if resources.contains(where: { $0.name == "stream" }) { out.append("Ways to watch") }
        if resources.contains(where: { $0.name == "subtitles" }) { out.append("Subtitles") }
        return out
    }
}

// MARK: - Movies, series, episodes

struct MetaItem: Codable, Hashable, Identifiable {
    var id: String
    var type: String
    var name: String
    var poster: String? = nil
    var background: String? = nil
    var logo: String? = nil
    var summary: String? = nil
    var year: String? = nil
    var rating: String? = nil
    var genres: [String] = []
    var runtime: String? = nil
    var square: Bool = false

    var isSeries: Bool { type == "series" }
    var isChannel: Bool { type == "channel" }

    /// "143 min" reads better as "2h 23m".
    var length: String? {
        guard let runtime else { return nil }
        let digits = runtime.prefix { $0.isNumber }
        guard let m = Int(digits), m > 0, !runtime.contains("h") else { return runtime }
        return m < 60 ? "\(m)m" : (m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m")
    }
}

struct Episode: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var season: Int
    var number: Int
    var released: Date? = nil
    var thumbnail: String? = nil
    var summary: String? = nil

    var tag: String { season == 0 ? "Special \(number)" : "S\(season) E\(number)" }
    var isOut: Bool { released.map { $0 <= Date() } ?? true }
}

struct MetaDetail: Hashable {
    var item: MetaItem
    var episodes: [Episode] = []
    var trailers: [String] = []
    var cast: [String] = []
    var directors: [String] = []
    var writers: [String] = []
    var country: String? = nil
    var awards: String? = nil
    var status: String? = nil
    var released: Date? = nil

    var seasons: [Int] {
        let all = Set(episodes.map(\.season))
        return all.filter { $0 > 0 }.sorted() + (all.contains(0) ? [0] : [])
    }
}

/// A movie or series exactly as an add-on sends it.
struct RawMeta: Decodable {
    let detail: MetaDetail

    private enum Keys: String, CodingKey {
        case id, type, name, title, poster, posterShape, background, logo, description, releaseInfo, year, imdbRating
        case genres, genre, runtime, cast, director, writer, country, awards, status, released, videos, trailers, trailerStreams, links
    }
    private struct Clip: Decodable { let ytId: String?; let source: String? }
    private struct Link: Decodable { let name: String?; let category: String? }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        let id = try c.decode(String.self, forKey: .id)
        let type = c.text(.type) ?? "movie"
        guard let name = c.text(.name) ?? c.text(.title) else {
            throw DecodingError.dataCorruptedError(forKey: .name, in: c, debugDescription: "no name")
        }
        let links = c.many(.links, Link.self)
        func linked(_ kinds: String...) -> [String] {
            links.filter { kinds.contains(($0.category ?? "").lowercased()) }.compactMap(\.name)
        }
        var genres = c.many(.genres, Loose.self).compactMap(\.text)
        if genres.isEmpty { genres = c.list(.genre) }
        if genres.isEmpty { genres = linked("genres", "genre") }
        let shape = c.text(.posterShape)
        let item = MetaItem(
            id: id, type: type, name: name,
            poster: c.text(.poster), background: c.text(.background), logo: c.text(.logo),
            summary: c.text(.description), year: c.text(.releaseInfo) ?? c.text(.year),
            rating: c.text(.imdbRating).flatMap { Double($0) != nil ? $0 : nil } ?? linked("imdb").first.flatMap { Double($0) != nil ? $0 : nil },
            genres: genres, runtime: c.text(.runtime), square: shape == "square")

        var d = MetaDetail(item: item)
        d.episodes = c.many(.videos, RawEpisode.self).enumerated().map { $1.episode(at: $0) }
        d.trailers = (c.many(.trailerStreams, Clip.self) + c.many(.trailers, Clip.self)).compactMap { $0.ytId ?? $0.source }
        d.trailers = d.trailers.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        d.cast = c.list(.cast).isEmpty ? linked("cast") : c.list(.cast)
        d.directors = c.list(.director).isEmpty ? linked("directors", "director") : c.list(.director)
        d.writers = c.list(.writer).isEmpty ? linked("writers", "writer") : c.list(.writer)
        d.country = c.text(.country)
        d.awards = c.text(.awards)
        d.status = c.text(.status)
        d.released = When.date(c.text(.released))
        detail = d
    }
}

private struct RawEpisode: Decodable {
    let id: String
    let title: String?
    let season: Int?
    let number: Int?
    let released: Date?
    let thumbnail: String?
    let summary: String?
    private enum Keys: String, CodingKey { case id, title, name, season, episode, number, released, firstAired, publishedAt, thumbnail, thumbnailHigh, overview, description }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        id = try c.decode(String.self, forKey: .id)
        title = c.text(.title) ?? c.text(.name)
        season = c.text(.season).flatMap { Int($0) }
        number = (c.text(.episode) ?? c.text(.number)).flatMap { Int($0) }
        released = When.date(c.text(.released) ?? c.text(.firstAired) ?? c.text(.publishedAt))
        thumbnail = c.text(.thumbnailHigh) ?? c.text(.thumbnail)
        summary = c.text(.overview) ?? c.text(.description)
    }

    func episode(at index: Int) -> Episode {
        let n = number ?? index + 1
        return Episode(id: id, title: title ?? "Episode \(n)", season: season ?? 1, number: n, released: released, thumbnail: thumbnail, summary: summary)
    }
}

// MARK: - Ways to watch

struct SubtitleItem: Codable, Hashable, Identifiable {
    var id: String
    var url: String
    var lang: String

    var language: String {
        let code = lang.lowercased().replacingOccurrences(of: "_", with: "-")
        let fixed = ["pob": "pt-BR", "zht": "zh-Hant", "zhe": "zh", "scc": "sr", "ell": "el"][code] ?? code
        let name = Locale(identifier: "en").localizedString(forIdentifier: fixed) ?? Locale(identifier: "en").localizedString(forLanguageCode: fixed)
        return name ?? lang
    }
}

struct StreamItem: Hashable, Identifiable {
    enum Kind: Hashable {
        case file(URL)        // one video file: can be played and saved
        case live(URL)        // a playlist that is sent in pieces: play only
        case youtube(String)
        case service(URL)     // opens Netflix, Prime Video and so on
    }
    let id: String
    let kind: Kind
    let title: String
    let note: String?
    let quality: Int?
    let bytes: Int64?
    let addon: String
    let headers: [String: String]
    let subtitles: [SubtitleItem]

    var playURL: URL? {
        switch kind {
        case .file(let u), .live(let u): return u
        default: return nil
        }
    }
    var canSave: Bool { if case .file = kind { return true }; return false }

    /// Containers the iPhone's own video engine does not open.
    var mayNotPlay: Bool {
        guard case .file(let u) = kind else { return false }
        return ["mkv", "avi", "wmv", "webm", "flv", "ogv", "mpg", "mpeg"].contains(u.pathExtension.lowercased())
    }
    var qualityLabel: String? {
        guard let quality else { return nil }
        return quality >= 2160 ? "4K" : "\(quality)p"
    }
}

struct RawStream: Decodable {
    let url, ytId, externalUrl, iosUrl, name, title, info: String?
    let hints: Hints?
    let subtitles: [RawSubtitle]

    struct Hints: Decodable {
        let filename: String?
        let videoSize: Int64?
        let headers: [String: String]
        private enum Keys: String, CodingKey { case filename, videoSize, proxyHeaders }
        private struct Proxy: Decodable { let request: [String: String]? }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            filename = c.text(.filename)
            videoSize = c.text(.videoSize).flatMap { Int64($0) }
            headers = (try? c.decodeIfPresent(Proxy.self, forKey: .proxyHeaders))?.request ?? [:]
        }
    }
    private enum Keys: String, CodingKey { case url, ytId, externalUrl, iosUrl, name, title, description, behaviorHints, subtitles }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        url = c.text(.url); ytId = c.text(.ytId); externalUrl = c.text(.externalUrl); iosUrl = c.text(.iosUrl)
        name = c.text(.name); title = c.text(.title); info = c.text(.description)
        hints = try? c.decodeIfPresent(Hints.self, forKey: .behaviorHints)
        subtitles = c.many(.subtitles, RawSubtitle.self)
    }

    func item(from addon: String, at index: Int) -> StreamItem? {
        let kind: StreamItem.Kind
        if let url, let u = URL(string: url), ["http", "https"].contains(u.scheme?.lowercased() ?? "") {
            kind = u.pathExtension.lowercased() == "m3u8" || url.contains(".m3u8") ? .live(u) : .file(u)
        } else if let ytId {
            kind = .youtube(ytId)
        } else if let link = iosUrl ?? externalUrl, let u = URL(string: link), ["http", "https"].contains(u.scheme?.lowercased() ?? "") {
            kind = .service(u)
        } else {
            return nil
        }
        let words = [name, title, info, hints?.filename].compactMap { $0 }.joined(separator: "\n")
        let first = (name ?? title ?? addon).split(whereSeparator: \.isNewline).first.map(String.init) ?? addon
        var second = (title ?? info)?.split(whereSeparator: \.isNewline).first.map(String.init)
        if case .service = kind { second = second.map(MediaText.terms) }
        return StreamItem(
            id: "\(addon)|\(index)|\(url ?? ytId ?? externalUrl ?? "")", kind: kind,
            title: first, note: second == first ? nil : second,
            quality: MediaText.quality(in: words), bytes: hints?.videoSize ?? MediaText.bytes(in: words),
            addon: addon, headers: hints?.headers ?? [:], subtitles: subtitles.compactMap(\.item))
    }
}

struct RawSubtitle: Decodable {
    let id, url, lang: String?
    private enum Keys: String, CodingKey { case id, url, lang }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        id = c.text(.id); url = c.text(.url); lang = c.text(.lang)
    }
    var item: SubtitleItem? {
        guard let url else { return nil }
        return SubtitleItem(id: id ?? url, url: url, lang: lang ?? "en")
    }
}

enum MediaText {
    /// "ADS, Rent, Buy" becomes "Free with ads, rent or buy".
    static func terms(_ s: String) -> String {
        let known = ["ads": "free with ads", "subscription": "with a subscription", "free": "free", "rent": "rent", "buy": "buy"]
        var parts = s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.map { known[$0.lowercased()] ?? $0 }
        if parts.count > 1 { let last = parts.removeLast(); parts[parts.count - 1] += " or " + last }
        let line = parts.joined(separator: ", ")
        return line.prefix(1).uppercased() + line.dropFirst()
    }
    static func quality(in s: String) -> Int? {
        let t = s.lowercased()
        if t.contains("2160p") || t.range(of: #"\b4k\b"#, options: .regularExpression) != nil { return 2160 }
        for q in [1440, 1080, 720, 576, 480, 360] where t.contains("\(q)p") { return q }
        return nil
    }
    static func bytes(in s: String) -> Int64? {
        guard let r = s.range(of: #"\d+([.,]\d+)?\s?(GB|MB)"#, options: [.regularExpression, .caseInsensitive]) else { return nil }
        let hit = s[r].uppercased()
        let n = Double(hit.filter { $0.isNumber || $0 == "." || $0 == "," }.replacingOccurrences(of: ",", with: ".")) ?? 0
        return n > 0 ? Int64(n * (hit.contains("GB") ? 1_000_000_000 : 1_000_000)) : nil
    }
    static func size(_ bytes: Int64) -> String {
        bytes >= 1_000_000_000 ? String(format: "%.1f GB", Double(bytes) / 1e9) : "\(max(1, bytes / 1_000_000)) MB"
    }
}
