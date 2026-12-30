import Foundation

/// Full films that are free to share: public domain or Creative Commons, hosted by the Internet Archive.
/// The list ships with the app. Each file was opened and checked before it went in.
struct FreeFilm: Decodable, Hashable {
    let id: String
    let title: String
    let year: Int
    let item: String
    let file: String
    let h: Int
    let bytes: Int64
    let minutes: Int
    let rights: String
    let genres: [String]
    let rating: String?

    var url: URL? {
        let name = file.split(separator: "/", omittingEmptySubsequences: false).map { AddonClient.escape(String($0)) }.joined(separator: "/")
        return URL(string: "https://archive.org/download/\(AddonClient.escape(item))/\(name)")
    }
    var meta: MetaItem {
        MetaItem(id: id, type: "movie", name: title,
                 poster: "https://images.metahub.space/poster/medium/\(id)/img",
                 background: "https://images.metahub.space/background/medium/\(id)/img",
                 logo: "https://images.metahub.space/logo/medium/\(id)/img",
                 year: String(year), rating: rating, genres: genres, runtime: "\(minutes) min")
    }
}

enum FreeFilms {
    static let base = "balcony://free-films"

    static let all: [FreeFilm] = {
        guard let url = Bundle.main.url(forResource: "free-films", withExtension: "json"), let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([FreeFilm].self, from: data)) ?? []
    }()
    private static let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

    static func film(_ id: String) -> FreeFilm? { byID[id] }

    static func catalog(_ extra: [(String, String)]) -> [MetaItem] {
        var films = all
        for (name, value) in extra {
            switch name {
            case "genre": films = films.filter { $0.genres.contains(value) }
            case "search":
                let q = value.lowercased()
                films = films.filter { $0.title.lowercased().contains(q) }
            case "skip": films = Array(films.dropFirst(Int(value) ?? 0))
            default: break
            }
        }
        return films.map(\.meta)
    }

    static func streams(_ id: String) -> [StreamItem] {
        guard let f = byID[id], let url = f.url else { return [] }
        let q = f.h >= 900 ? 1080 : f.h >= 690 ? 720 : f.h >= 460 ? 480 : 360
        return [StreamItem(id: "free|\(id)", kind: .file(url), title: "Free film", note: "\(f.rights), from the Internet Archive",
                           quality: q, bytes: f.bytes, addon: "Free films", headers: [:], subtitles: [])]
    }
}
