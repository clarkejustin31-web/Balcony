import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
func say(_ ok: Bool, _ what: String) { print(ok ? "PASS" : "FAIL", what) }
let sem = DispatchSemaphore(value: 0)
Task {
  do {
    for (a, b) in [("stremio://v3-cinemeta.strem.io/manifest.json","https://v3-cinemeta.strem.io/manifest.json"),(" https://x.example.com/abc/ ","https://x.example.com/abc/manifest.json"),("watchhub.strem.io","https://watchhub.strem.io/manifest.json"),("http://192.168.1.9:7000/manifest.json","http://192.168.1.9:7000/manifest.json"),("https://a.b/configure","https://a.b/manifest.json")] {
      say(AddonClient.manifestURL(from: a)?.absoluteString == b, "link \(a)")
    }
    say(AddonClient.manifestURL(from: "hello there") == nil && AddonClient.manifestURL(from: "") == nil, "rejects text that is no link")
    var ms: [String: Manifest] = [:]
    for l in ["https://v3-cinemeta.strem.io","https://watchhub.strem.io","https://opensubtitles-v3.strem.io","https://caching.stremio.net/publicdomainmovies.now.sh","https://v3-channels.strem.io","https://7a82163c306e-stremio-netflix-catalog-addon.baby-beamup.club"] {
      let (m, _) = try await AddonClient.manifest(at: AddonClient.manifestURL(from: l)!)
      ms[l] = m; say(!m.gives.isEmpty, "manifest \(m.name) \(m.version): \(m.gives.joined(separator: ", ")) | lists \(m.catalogs.count)")
    }
    let C = "https://v3-cinemeta.strem.io"
    let top = try await AddonClient.catalog(C, type: "movie", id: "top")
    say(top.count > 30 && top.allSatisfy { $0.poster != nil }, "popular movies \(top.count), first \(top[0].name) \(top[0].year ?? "") \(top[0].length ?? "") \(top[0].genres)")
    let p2 = try await AddonClient.catalog(C, type: "movie", id: "top", extra: [("skip", "\(top.count)")]); say(!p2.isEmpty && p2[0].id != top[0].id, "next page \(p2.count)")
    let g = try await AddonClient.catalog(C, type: "movie", id: "top", extra: [("genre", "Sci-Fi"), ("skip", "49")]); say(g.allSatisfy { $0.genres.contains("Sci-Fi") }, "genre + skip \(g.count)")
    let new = try await AddonClient.catalog(C, type: "movie", id: "year", extra: [("genre", "2026")]); say(new.count > 10, "new 2026 \(new.count)")
    let s = try await AddonClient.catalog(C, type: "movie", id: "top", extra: [("search", "night of the living dead")]); say(s.contains { $0.id == "tt0063350" }, "search \(s.count)")
    let bb = try await AddonClient.meta(C, type: "series", id: "tt0903747"); say(bb.seasons.first == 1 && bb.episodes.count > 60, "series seasons \(bb.seasons) episodes \(bb.episodes.count) trailers \(bb.trailers.count) cast \(bb.cast.prefix(2)) \(bb.episodes.first { $0.season == 1 }!.tag)")
    let wh = try await AddonClient.streams("https://watchhub.strem.io", name: "WatchHub", type: "movie", id: "tt1375666"); say(wh.allSatisfy { if case .service = $0.kind { return true }; return false } && !wh.isEmpty, "services \(wh.map { $0.title + " / " + ($0.note ?? "") })")
    let subs = try await AddonClient.subtitles("https://opensubtitles-v3.strem.io", type: "movie", id: "tt0063350"); let langs = Set(subs.map(\.language)); say(subs.count > 20, "subtitles \(subs.count) in \(langs.count) languages: \(langs.sorted().prefix(12))")
    let en = subs.first { $0.lang == "eng" }!; let cues = SubtitleParser.parse(try await AddonClient.data(URL(string: en.url)!)); say(cues.count > 200, "cues \(cues.count): \(cues[3])"); say(cues.text(at: cues[10].start + 0.1)?.contains(cues[10].text) == true && cues.text(at: 0) == nil, "cue lookup")
    let pd = try await AddonClient.streams("https://caching.stremio.net/publicdomainmovies.now.sh", name: "PD", type: "movie", id: "tt0012349"); say(pd.isEmpty, "torrent-only answers give nothing to play")
    let ch = try await AddonClient.catalog("https://v3-channels.strem.io", type: "channel", id: "top"); let cd = try await AddonClient.meta("https://v3-channels.strem.io", type: "channel", id: ch[0].id); say(ch[0].square && !cd.episodes.isEmpty, "channel \(ch[0].name) videos \(cd.episodes.count) \(cd.episodes[0].id)")
    for l in ["https://example.com/manifest.json", "https://no-such-host-balcony.example/manifest.json"] { do { _ = try await AddonClient.manifest(at: URL(string: l)!); say(false, l) } catch { say(true, "\(l) -> \((error as? AddonError)?.errorDescription ?? "\(error)")") } }
    let vtt = "WEBVTT\n\n1\n00:01.000 --> 00:03.500 line:0\n<i>Hello</i> &amp; you\n\n00:01:04.000 --> 00:01:05.000\n{\\an8}Up\nthere\n"; let v = SubtitleParser.parse(vtt); say(v.count == 2 && v[0].text == "Hello & you" && v[1].start == 64 && v[1].text == "Up\nthere", "vtt \(v)")
    let films = try JSONDecoder().decode([FreeFilm].self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))); say(films.allSatisfy { $0.url != nil }, "free films \(films.count) \(films[1].url!)")
  } catch { print("FAIL threw", error) }
  sem.signal()
}
sem.wait()
