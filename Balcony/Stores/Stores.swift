import SwiftUI
import Observation

/// Small files in the app's own folder. Everything stays on this iPhone.
enum Disk {
    static let folder: URL = {
        let u = URL.applicationSupportDirectory.appending(path: "Balcony", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    static func read<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        guard let d = try? Data(contentsOf: folder.appending(path: name)) else { return nil }
        return try? JSONDecoder().decode(type, from: d)
    }
    static func write<T: Encodable>(_ value: T, _ name: String) {
        guard let d = try? JSONEncoder().encode(value) else { return }
        try? d.write(to: folder.appending(path: name), options: .atomic)
    }
    static func remove(_ name: String) { try? FileManager.default.removeItem(at: folder.appending(path: name)) }
}

// MARK: - Settings

@MainActor @Observable
final class SettingsStore {
    enum Quality: Int, CaseIterable, Identifiable {
        case best = 4320, high = 1080, medium = 720, low = 480
        var id: Int { rawValue }
        var label: String {
            switch self { case .best: "Best"; case .high: "1080p"; case .medium: "720p"; case .low: "480p" }
        }
    }

    var quality: Quality { didSet { save("quality", quality.rawValue) } }
    var autoNext: Bool { didSet { save("autoNext", autoNext) } }
    var skip: Int { didSet { save("skip", skip) } }
    var loadAhead: Int { didSet { save("loadAhead", loadAhead) } }
    var subtitlesOn: Bool { didSet { save("subtitlesOn", subtitlesOn) } }
    var subtitleLanguage: String { didSet { save("subtitleLanguage", subtitleLanguage) } }
    var subtitleSize: Double { didSet { save("subtitleSize", subtitleSize) } }
    var subtitleBox: Bool { didSet { save("subtitleBox", subtitleBox) } }
    var wifiOnly: Bool { didSet { save("wifiOnly", wifiOnly) } }
    var atOnce: Int { didSet { save("atOnce", atOnce) } }
    var filmLight: Bool { didSet { save("filmLight", filmLight) } }
    var autoHero: Bool { didSet { save("autoHero", autoHero) } }
    var posterNames: Bool { didSet { save("posterNames", posterNames) } }
    var hiddenRows: [String] { didSet { save("hiddenRows", hiddenRows) } }
    var recentSearches: [String] { didSet { save("recentSearches", recentSearches) } }

    private func save(_ key: String, _ value: Any) { UserDefaults.standard.set(value, forKey: key) }

    init() {
        let d = UserDefaults.standard
        quality = Quality(rawValue: d.object(forKey: "quality") as? Int ?? 4320) ?? .best
        autoNext = d.object(forKey: "autoNext") as? Bool ?? true
        skip = d.object(forKey: "skip") as? Int ?? 10
        loadAhead = d.object(forKey: "loadAhead") as? Int ?? 0
        subtitlesOn = d.object(forKey: "subtitlesOn") as? Bool ?? true
        subtitleLanguage = d.string(forKey: "subtitleLanguage") ?? "eng"
        subtitleSize = d.object(forKey: "subtitleSize") as? Double ?? 20
        subtitleBox = d.object(forKey: "subtitleBox") as? Bool ?? false
        wifiOnly = d.object(forKey: "wifiOnly") as? Bool ?? true
        atOnce = d.object(forKey: "atOnce") as? Int ?? 2
        filmLight = d.object(forKey: "filmLight") as? Bool ?? true
        autoHero = d.object(forKey: "autoHero") as? Bool ?? true
        posterNames = d.object(forKey: "posterNames") as? Bool ?? false
        // Two of the eight lists start switched off so Home stays calm. They can be turned on under Settings > Rows on Home.
        hiddenRows = d.stringArray(forKey: "hiddenRows") ?? ["https://v3-cinemeta.strem.io|series|year", "https://v3-cinemeta.strem.io|series|imdbRating"]
        recentSearches = d.stringArray(forKey: "recentSearches") ?? []
    }

    func remember(_ search: String) {
        let s = search.trimmingCharacters(in: .whitespaces)
        guard s.count > 1 else { return }
        recentSearches = Array(([s] + recentSearches.filter { $0.lowercased() != s.lowercased() }).prefix(8))
    }

    static let languages: [(code: String, name: String)] = [
        ("eng", "English"), ("hin", "Hindi"), ("kan", "Kannada"), ("tam", "Tamil"), ("tel", "Telugu"), ("mal", "Malayalam"), ("ben", "Bangla"),
        ("mar", "Marathi"), ("ara", "Arabic"), ("spa", "Spanish"), ("fre", "French"), ("ger", "German"), ("ita", "Italian"), ("pob", "Portuguese (Brazil)"),
        ("por", "Portuguese"), ("rus", "Russian"), ("tur", "Turkish"), ("kor", "Korean"), ("jpn", "Japanese"), ("chi", "Chinese"), ("ind", "Indonesian")
    ]
    var languageName: String { Self.languages.first { $0.code == subtitleLanguage }?.name ?? subtitleLanguage }
}

// MARK: - Add-ons

struct InstalledAddon: Codable, Identifiable, Hashable {
    let base: String
    let raw: Data
    var enabled: Bool
    let manifest: Manifest

    var id: String { base }
    var isFreeFilms: Bool { base == FreeFilms.base }
    private enum CodingKeys: String, CodingKey { case base, raw, enabled }

    init(base: String, raw: Data, enabled: Bool = true) throws {
        self.base = base; self.raw = raw; self.enabled = enabled
        manifest = try JSONDecoder().decode(Manifest.self, from: raw)
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(base: c.decode(String.self, forKey: .base), raw: c.decode(Data.self, forKey: .raw), enabled: c.decode(Bool.self, forKey: .enabled))
    }
}

/// One list from one add-on, such as "Popular movies".
struct ListRef: Hashable, Identifiable {
    let base: String
    let addon: String
    let type: String
    let list: String
    let name: String?
    let extra: [Manifest.Extra]
    var preset: [String] = []   // name, value, name, value

    var id: String { ([base, type, list] + preset).joined(separator: "|") }
    func takes(_ option: String) -> Bool { extra.contains { $0.name == option } }
    var genres: [String] { extra.first { $0.name == "genre" }?.options ?? [] }
    var needs: [String] { extra.filter(\.isRequired).map(\.name) }

    static func plural(_ type: String) -> String {
        switch type { case "movie": "movies"; case "series": "series"; case "channel": "channels"; case "tv": "TV"; default: type }
    }
    var title: String {
        let words = (name ?? addon).split(separator: " ").joined(separator: " ")
        if list == "year", let y = preset.last { return "New \(Self.plural(type)) of \(y)" }
        if words == "Featured" { return "Highly rated \(Self.plural(type))" }
        let low = words.lowercased()
        return low.contains("movie") || low.contains("film") || low.contains("series") || low.contains("channel") ? words : "\(words) \(Self.plural(type))"
    }
}

@MainActor @Observable
final class AddonStore {
    private(set) var installed: [InstalledAddon] = []
    private var kept: [String: [MetaItem]] = [:]
    private var details: [String: MetaDetail] = [:]

    private struct Seed: Decodable { let base: String; let manifest: Data }

    /// The add-ons that come with the app, in their first order.
    static let included: [InstalledAddon] = {
        guard let u = Bundle.main.url(forResource: "included-addons", withExtension: "json"), let d = try? Data(contentsOf: u),
              let seeds = try? JSONDecoder().decode([Seed].self, from: d) else { return [] }
        return seeds.compactMap { try? InstalledAddon(base: $0.base, raw: $0.manifest) }
    }()

    init() { installed = Disk.read([InstalledAddon].self, "addons.json") ?? Self.included }
    private func save() { Disk.write(installed, "addons.json") }

    var on: [InstalledAddon] { installed.filter(\.enabled) }
    var missing: [InstalledAddon] { Self.included.filter { i in !installed.contains { $0.base == i.base } } }

    // MARK: Adding and changing

    func look(at pasted: String) async throws -> InstalledAddon {
        guard let url = AddonClient.manifestURL(from: pasted) else { throw AddonError.badLink }
        let (manifest, raw) = try await AddonClient.manifest(at: url)
        if manifest.needsSetup { throw AddonError.needsSetup }
        return try InstalledAddon(base: AddonClient.base(of: url), raw: raw)
    }
    func has(_ a: InstalledAddon) -> Bool { installed.contains { $0.base == a.base } }
    func add(_ a: InstalledAddon) {
        if let i = installed.firstIndex(where: { $0.base == a.base }) { installed[i] = a } else { installed.append(a) }
        kept = [:]; save()
    }
    func remove(_ a: InstalledAddon) { installed.removeAll { $0.base == a.base }; kept = [:]; save() }
    func set(_ a: InstalledAddon, on: Bool) {
        guard let i = installed.firstIndex(where: { $0.base == a.base }) else { return }
        installed[i].enabled = on; save()
    }
    func move(from: IndexSet, to: Int) { installed.move(fromOffsets: from, toOffset: to); save() }
    func startAgain() { installed = Self.included; kept = [:]; details = [:]; save() }
    func forgetLists() { kept = [:] }

    // MARK: Lists

    func lists(of a: InstalledAddon) -> [ListRef] {
        a.manifest.catalogs.map { ListRef(base: a.base, addon: a.manifest.name, type: $0.type, list: $0.id, name: $0.name, extra: $0.extra) }
    }
    /// Lists that can be opened without typing anything first.
    var browsable: [ListRef] {
        on.flatMap { lists(of: $0) }.compactMap { r in
            let needs = r.needs
            if needs.isEmpty { return r }
            guard needs == ["genre"], let first = r.genres.first else { return nil }
            var filled = r
            filled.preset = ["genre", first]
            return filled
        }
    }

    func items(_ r: ListRef, genre: String? = nil, skip: Int = 0, search: String? = nil) async throws -> [MetaItem] {
        var extra: [(String, String)] = []
        if let search { extra.append(("search", search)) }
        if let g = genre { extra.append(("genre", g)) } else {
            for i in stride(from: 0, to: r.preset.count - 1, by: 2) { extra.append((r.preset[i], r.preset[i + 1])) }
        }
        if skip > 0 { extra.append(("skip", String(skip))) }
        let key = r.id + extra.map { "\($0.0)=\($0.1)" }.joined()
        if let hit = kept[key] { return hit }
        let got = try await AddonClient.catalog(r.base, type: r.type, id: r.list, extra: extra)
        kept[key] = got
        return got
    }

    // MARK: One title

    func known(_ item: MetaItem) -> MetaDetail? { details[item.id] }

    func detail(_ item: MetaItem) async -> MetaDetail {
        if let hit = details[item.id] { return hit }
        for a in on where a.manifest.provides("meta", type: item.type, id: item.id) {
            guard var d = try? await AddonClient.meta(a.base, type: item.type, id: item.id) else { continue }
            if d.item.poster == nil { d.item.poster = item.poster }
            if d.item.background == nil { d.item.background = item.background }
            details[item.id] = d
            return d
        }
        return MetaDetail(item: item)
    }

    func asks(_ type: String, _ id: String) -> [InstalledAddon] { on.filter { $0.manifest.provides("stream", type: type, id: id) } }

    func subtitles(type: String, id: String) async -> [SubtitleItem] {
        let from = on.filter { $0.manifest.provides("subtitles", type: type, id: id) }.map(\.base)
        return await withTaskGroup(of: [SubtitleItem].self) { group in
            for base in from { group.addTask { (try? await AddonClient.subtitles(base, type: type, id: id)) ?? [] } }
            return await group.reduce(into: []) { $0 += $1 }
        }
    }
}

/// Asks every add-on for ways to watch one title and shows answers as they come in.
@MainActor @Observable
final class SourceFinder {
    private(set) var all: [StreamItem] = []
    private(set) var waiting = 0
    private(set) var asked = ""

    var toPlay: [StreamItem] { all.filter { $0.playURL != nil } }
    var services: [StreamItem] {
        var seen = Set<String>()
        return all.filter { if case .service = $0.kind { return seen.insert($0.title).inserted }; return false }
    }
    var toSave: [StreamItem] { toPlay.filter(\.canSave) }

    func find(type: String, id: String, in store: AddonStore) async {
        guard asked != id else { return }
        asked = id
        all = []
        if type == "channel", let clip = id.split(separator: ":").last, id.hasPrefix("yt_id:") {
            all = [StreamItem(id: id, kind: .youtube(String(clip)), title: "YouTube", note: nil, quality: nil, bytes: nil, addon: "YouTube", headers: [:], subtitles: [])]
            return
        }
        let from = store.asks(type, id).map { ($0.base, $0.manifest.name) }
        waiting = from.count
        await withTaskGroup(of: [StreamItem].self) { group in
            for (base, name) in from { group.addTask { (try? await AddonClient.streams(base, name: name, type: type, id: id)) ?? [] } }
            for await found in group {
                guard asked == id else { return }
                withAnimation(.easeOut(duration: 0.2)) { all += found }
                waiting = max(0, waiting - 1)
            }
        }
        guard asked == id else { return }
        waiting = 0
        if Task.isCancelled { asked = "" }
    }

    /// The highest quality that stays within the setting; files the phone can surely open come first.
    func best(_ limit: SettingsStore.Quality) -> StreamItem? { Self.best(of: toPlay, limit) }
    static func best(of list: [StreamItem], _ limit: SettingsStore.Quality) -> StreamItem? {
        list.max { a, b in
            func score(_ s: StreamItem) -> Int {
                let q = s.quality ?? 500
                return (s.mayNotPlay ? 0 : 100_000) + (q <= limit.rawValue ? 10_000 + q : 5_000 - q)
            }
            return score(a) < score(b)
        }
    }
}

// MARK: - Profiles, saved titles, progress

struct Profile: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var face: Int = 0
    static let faces = ["sunglasses.fill", "popcorn.fill", "theatermasks.fill", "film.fill", "ticket.fill", "moon.stars.fill", "cat.fill", "dog.fill", "star.fill", "bolt.fill", "flame.fill", "crown.fill"]
    var symbol: String { Self.faces[min(max(0, face), Self.faces.count - 1)] }
}

struct Saved: Codable, Identifiable, Hashable {
    var item: MetaItem
    var added: Date
    var id: String { item.id }
}

struct Watching: Codable, Identifiable, Hashable {
    var id: String            // the movie, or the episode
    var item: MetaItem
    var episode: Episode?
    var position: Double
    var length: Double
    var updated: Date
    var finished: Bool

    var share: Double { length > 0 ? min(1, position / length) : 0 }
    var left: String {
        if position < 1 { return episode.map { "Next up: \($0.tag)" } ?? "Not started" }
        let m = Int(((length - position) / 60).rounded(.up))
        let t = m >= 60 ? "\(m / 60)h \(m % 60)m left" : "\(max(1, m)) min left"
        return episode.map { "\($0.tag), \(t)" } ?? t
    }
}

@MainActor @Observable
final class LibraryStore {
    private(set) var profiles: [Profile]
    private(set) var current: UUID
    private(set) var saved: [Saved] = []
    private(set) var watching: [String: Watching] = [:]
    var welcomed: Bool { didSet { UserDefaults.standard.set(welcomed, forKey: "welcomed") } }

    private struct Shelf: Codable { var saved: [Saved]; var watching: [String: Watching] }
    private var pending: Task<Void, Never>?

    init() {
        let found = Disk.read([Profile].self, "profiles.json") ?? []
        let list = found.isEmpty ? [Profile(name: "Me")] : found
        profiles = list
        let last = UserDefaults.standard.string(forKey: "profile").flatMap(UUID.init(uuidString:))
        current = list.first { $0.id == last }?.id ?? list[0].id
        welcomed = UserDefaults.standard.bool(forKey: "welcomed")
        load()
    }
    var me: Profile { profiles.first { $0.id == current } ?? profiles[0] }
    private var file: String { "library-\(current.uuidString).json" }
    private func load() {
        let shelf = Disk.read(Shelf.self, file)
        saved = shelf?.saved ?? []
        watching = shelf?.watching ?? [:]
    }
    func saveNow() {
        pending?.cancel(); pending = nil
        Disk.write(Shelf(saved: saved, watching: watching), file)
        Disk.write(profiles, "profiles.json")
        UserDefaults.standard.set(current.uuidString, forKey: "profile")
    }
    private func saveSoon() {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    // MARK: Profiles
    func use(_ p: Profile) { saveNow(); current = p.id; load(); saveNow() }
    func change(_ p: Profile) {
        if let i = profiles.firstIndex(where: { $0.id == p.id }) { profiles[i] = p } else { profiles.append(p) }
        saveNow()
    }
    func delete(_ p: Profile) {
        guard profiles.count > 1 else { return }
        profiles.removeAll { $0.id == p.id }
        Disk.remove("library-\(p.id.uuidString).json")
        if current == p.id { current = profiles[0].id; load() }
        saveNow()
    }

    // MARK: Saved
    func has(_ item: MetaItem) -> Bool { saved.contains { $0.id == item.id } }
    func toggle(_ item: MetaItem) {
        if has(item) { saved.removeAll { $0.id == item.id } } else { saved.insert(Saved(item: item, added: Date()), at: 0) }
        saveSoon()
    }

    // MARK: Progress
    /// One card per title, newest first.
    var toContinue: [Watching] {
        var seen = Set<String>()
        return watching.values.filter { !$0.finished && ($0.position > 30 || ($0.episode != nil && $0.position == 0)) }
            .sorted { $0.updated > $1.updated }.filter { seen.insert($0.item.id).inserted }
    }
    var history: [Watching] { watching.values.filter { $0.position > 0 || $0.finished }.sorted { $0.updated > $1.updated } }
    func watched(_ id: String) -> Bool { watching[id]?.finished ?? false }
    func place(_ id: String) -> Watching? { watching[id] }
    func latest(for item: MetaItem) -> Watching? { watching.values.filter { $0.item.id == item.id && !$0.finished }.max { $0.updated < $1.updated } }

    func note(_ item: MetaItem, _ episode: Episode?, position: Double, length: Double, next: Episode?) {
        guard length > 60, position > 5 else { return }
        let id = episode?.id ?? item.id
        let done = position / length > 0.94
        watching[id] = Watching(id: id, item: item, episode: episode, position: done ? length : position, length: length, updated: Date(), finished: done)
        if done, let next, watching[next.id] == nil, next.isOut {
            watching[next.id] = Watching(id: next.id, item: item, episode: next, position: 0, length: 0, updated: Date(), finished: false)
        }
        saveSoon()
    }
    func mark(_ item: MetaItem, _ episode: Episode?, watched: Bool) {
        let id = episode?.id ?? item.id
        if watched {
            let old = watching[id]
            watching[id] = Watching(id: id, item: item, episode: episode, position: old?.length ?? 0, length: old?.length ?? 0, updated: Date(), finished: true)
        } else { watching[id] = nil }
        saveSoon()
    }
    func forget(_ w: Watching) {
        for (k, v) in watching where v.item.id == w.item.id && !v.finished { watching[k] = nil }
        saveSoon()
    }
    func clearHistory() { watching = [:]; saveNow() }

    var filmsWatched: Int { watching.values.filter { $0.finished && $0.episode == nil }.count }
    var hours: Double { watching.values.reduce(0) { $0 + $1.position } / 3600 }
}
