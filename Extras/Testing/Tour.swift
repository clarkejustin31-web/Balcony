import SwiftUI
import AVFoundation
import CryptoKit

/// Test helper, only added while checking the app on a simulated iPhone. Never part of the delivered project.
@MainActor enum Tour {
    static let env = ProcessInfo.processInfo.environment
    static var on: Bool { env["TOUR"] != nil }
    static let out = env["TOUR_OUT"] ?? "/tmp"
    static var began = Date()
    static var app: AppModel { .shared }
    static weak var model: PlayerModel?

    static func log(_ s: String) {
        let line = String(format: "%6.1f  ", Date().timeIntervalSince(began)) + s + "\n"
        let u = URL(fileURLWithPath: out + "/log.txt")
        if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() } else { try? Data(line.utf8).write(to: u) }
    }
    static func check(_ ok: Bool, _ what: String) { log((ok ? "PASS " : "FAIL ") + what) }
    static func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    static func until(_ s: Double, _ ok: () -> Bool) async -> Bool { for _ in 0..<Int(s * 5) { if ok() { return true }; await wait(0.2) }; return ok() }
    /// A real picture of the simulated screen, taken from outside the app.
    static func snap(_ name: String) async {
        let u = URL(fileURLWithPath: out + "/want")
        try? Data(name.utf8).write(to: u)
        for _ in 0..<60 { await wait(0.1); if !FileManager.default.fileExists(atPath: u.path) { return } }
        log("no picture for \(name)")
    }

    static var windows: [UIWindow] {
        var out: [UIWindow] = []
        for scene in UIApplication.shared.connectedScenes { if let s = scene as? UIWindowScene { out += s.windows } }
        return out
    }
    static func all<T: UIView>(_ t: T.Type, in v: UIView) -> [T] { ((v as? T).map { [$0] } ?? []) + v.subviews.flatMap { all(t, in: $0) } }
    static func onScreen(_ v: UIView) -> Bool {
        guard let w = v.window else { return false }
        var x: UIView? = v; while let y = x { if y.isHidden || y.alpha < 0.01 { return false }; x = y.superview }
        return v.convert(v.bounds, to: w).intersects(w.bounds)
    }
    static func scroll(_ y: CGFloat) async {
        var found: UIScrollView?
        for w in windows {
            for v in all(UIScrollView.self, in: w) {
                let big = v.bounds.width > 300 && v.bounds.height > 380
                let long = v.contentSize.height > v.bounds.height + 20
                if big && long && onScreen(v) { found = v }
            }
        }
        guard let s = found else { log("nothing to scroll"); return }
        let top: CGFloat = -s.adjustedContentInset.top
        let end: CGFloat = s.contentSize.height + s.adjustedContentInset.bottom - s.bounds.height
        s.setContentOffset(CGPoint(x: 0, y: min(end, top + y)), animated: false)
        await wait(0.4)
    }
    static func type(_ s: String) async -> Bool {
        var found: UITextField?
        for w in windows { for v in all(UITextField.self, in: w) where onScreen(v) { found = v } }
        guard let f = found else { log("no text field"); return false }
        f.becomeFirstResponder(); await wait(0.6); f.insertText(s); await wait(0.3); return true
    }
    static func back() async { app.paths[app.tab] = []; await wait(1) }

    static func run() async {
        guard let part = env["TOUR"] else { return }
        began = Date()
        log("== \(part) on iOS \(UIDevice.current.systemVersion), \(Int(UIScreen.main.bounds.width))x\(Int(UIScreen.main.bounds.height))")
        app.settings.autoHero = false
        switch part {
        case "look": await look()
        case "page": await page()
        case "more": await more()
        case "tools": await tools()
        case "play": await play()
        case "save": await save()
        case "short": await short()
        case "speed": await speed()
        case "rates": await rates()
        case "both": await both()
        case "turn": await turn()
        default: break
        }
        app.settings.autoHero = true
        log("done")
        try? Data().write(to: URL(fileURLWithPath: out + "/finished"))
    }

    static func start() async {
        var me = app.library.me; me.name = "Rahul"; app.library.change(me); app.library.welcomed = true
        app.tab = .home; await back()
    }
    static func popular() async -> MetaItem? {
        guard let ref = app.addons.browsable.first(where: { $0.list == "top" && $0.type == "movie" }) else { return nil }
        return try? await app.addons.items(ref).first
    }

    static func look() async {
        check(AddonStore.included.count == 7, "add-ons that come with the app: \(app.addons.installed.map(\.manifest.name))")
        check(FreeFilms.all.count == 122, "free films \(FreeFilms.all.count)")
        app.library.welcomed = false; await wait(1.5); await snap("01-welcome")
        await start(); await wait(8); await snap("02-home")
        await scroll(560); await wait(5); await snap("03-home-rows"); await scroll(1250); await wait(5); await snap("04-home-more"); await scroll(99999); await wait(4); await snap("05-home-end"); await scroll(0)
    }

    static func page() async {
        await start(); await wait(2)
        let night = FreeFilms.film("tt0063350")!.meta
        app.open(.title(night, from: "x")); await wait(7); await snap("06-film"); await scroll(560); await wait(1.5); await snap("07-film-ways"); await scroll(99999); await wait(3); await snap("08-film-end"); await back()
        if let m = await popular() { app.open(.title(m, from: "x")); await wait(7); await snap("09-new-film"); await scroll(520); await wait(1); await snap("10-new-film-ways"); await back() }
        app.open(.title(MetaItem(id: "tt0903747", type: "series", name: "Breaking Bad"), from: "x")); await wait(7); await snap("11-series"); await scroll(560); await wait(4); await snap("12-episodes"); await back()
    }

    static func more() async {
        await start(); await wait(3)
        app.tab = .discover; await wait(6); await snap("13-discover"); await scroll(3000); await wait(5); await snap("14-discover-far")
        app.tab = .library; await wait(1.5); await snap("15-library-empty")
        for id in ["tt0063350", "tt0017925", "tt0015324", "tt0056923", "tt0038057"] { if let f = FreeFilms.film(id) { app.library.toggle(f.meta) } }
        app.library.toggle(MetaItem(id: "tt0903747", type: "series", name: "Breaking Bad", poster: "https://images.metahub.space/poster/small/tt0903747/img"))
        await wait(4); await snap("16-library")
        app.tab = .search; await wait(2.5); await snap("17-search")
        if await type("inception") { await wait(7); await snap("18-search-found") }
        app.tab = .home
    }

    static func tools() async {
        await start(); await wait(2)
        app.open(.addons); await wait(2); await snap("19-addons"); await scroll(99999); await wait(1); await snap("20-addons-end"); await scroll(0)
        if let w = app.addons.installed.first(where: { $0.manifest.name == "WatchHub" }) {
            app.addons.remove(w); check(!app.addons.has(w) && app.addons.missing.count == 1, "add-on removed")
            await scroll(0)
            if await type(" stremio://" + w.base.replacingOccurrences(of: "https://", with: "") + "/manifest.json ") { await wait(1.5); await snap("21-link-typed") }
            do { let a = try await app.addons.look(at: "stremio://" + w.base.replacingOccurrences(of: "https://", with: "") + "/manifest.json"); app.addons.add(a); check(app.addons.has(w), "add-on added back by link: \(a.manifest.name) \(a.manifest.version)") } catch { check(false, "add by link: \(error)") }
        }
        do { _ = try await app.addons.look(at: "https://example.com"); check(false, "a page that is no add-on was accepted") } catch { check(true, "a page that is no add-on: \(error.localizedDescription)") }
        app.addons.startAgain(); check(app.addons.installed.count == 7, "first add-ons brought back"); await back()
        app.open(.settings); await wait(2); await snap("22-settings"); await scroll(700); await wait(1); await snap("23-settings-more"); app.open(.rows); await wait(2); await snap("24-rows"); await back()
        app.open(.profile); await wait(2); await snap("25-profile"); await back()
        app.open(.calendar); await wait(6); await snap("26-calendar"); await back()
        app.open(.history); await wait(1.5); await snap("27-history-empty"); await back()
        app.tab = .downloads; await wait(2); await snap("28-downloads-empty")
        if let r = app.addons.browsable.first(where: { $0.base == FreeFilms.base }) { app.open(.list(r)); await wait(6); await snap("29-free-films"); await back() }
        app.tab = .home
    }

    static func play() async {
        await start(); await wait(2)
        let night = FreeFilms.film("tt0063350")!
        let subs = await app.addons.subtitles(type: "movie", id: night.id)
        check(subs.count > 5, "subtitles found: \(subs.count), in English \(subs.filter { $0.lang == "eng" }.count)")
        app.playing = PlayRequest(item: night.meta, episode: nil, url: night.url!, start: 128)
        let t0 = Date(); _ = await until(40) { (model?.time ?? 0) > 126 && model?.playing == true && model?.waiting == false }
        log("first picture after \(String(format: "%.1f", Date().timeIntervalSince(t0))) s"); await wait(1); await snap("30-player")
        let said = await until(40) { model?.line != nil }; check(said, "a subtitle line is on screen: \(model?.line ?? "")"); await snap("31-subtitle")
        let was = model?.time ?? 0; model?.skip(60); await wait(6); check((model?.time ?? 0) > was + 55, "skipped ahead to \(Int(model?.time ?? -1))")
        log("window \(windows.first?.bounds.size ?? .zero)")
        app.playing = nil; await wait(2.5)
        let at = app.library.place(night.id); check((at?.position ?? 0) > 180, "film played, place kept at \(Int(at?.position ?? -1)) s of \(Int(at?.length ?? -1)) s")
        log("window after \(windows.first?.bounds.size ?? .zero)")
        await scroll(400); await wait(3); await snap("32-continue"); await scroll(0)
        app.play(link: URL(string: "https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_16x9/bipbop_16x9_variant.m3u8")!)
        await wait(10); await snap("33-live"); app.playing = nil; await wait(2)
        app.play(link: URL(string: "https://archive.org/download/nothing-here-at-all/none.mp4")!); await wait(8); await snap("34-broken"); app.playing = nil; await wait(2)
        app.clip = YouTubeClip(id: "aqz-KE-bpKQ", title: "Big Buck Bunny"); await wait(9); await snap("35-youtube"); app.clip = nil; await wait(1.5)
        app.open(.history); await wait(2); await snap("36-history"); await back()
    }

    static func save() async {
        await start()
        let small = FreeFilms.all.min { $0.bytes < $1.bytes }!
        if let old = app.downloads[small.id] { app.downloads.remove(old) }
        app.save(FreeFilms.streams(small.id)[0], item: small.meta, episode: nil); app.tab = .downloads
        _ = await until(25) { (app.downloads[small.id]?.received ?? 0) > 3_000_000 }
        await snap("40-downloading")
        if let d = app.downloads[small.id], d.state == .running {
            app.downloads.pause(d); await wait(2.5); let had = app.downloads[small.id]!.received
            check(app.downloads[small.id]!.state == .paused, "paused at \(had)"); await snap("41-paused")
            app.downloads.resume(app.downloads[small.id]!)
            _ = await until(20) { (app.downloads[small.id]?.received ?? 0) > had + 1_000_000 }
            check((app.downloads[small.id]?.received ?? 0) >= had, "went on from there, now \(app.downloads[small.id]?.received ?? 0)")
        } else { log("state \(String(describing: app.downloads[small.id]?.state))") }
        func got() -> Int64 { app.downloads[small.id]?.received ?? 0 }
        var was = got(); app.downloads.appLeft(); _ = await until(20) { got() > was + 500_000 }
        check(got() > was, "handed to the system at \(was / 1000) KB, now \(got() / 1000) KB, \(String(describing: app.downloads[small.id]?.state))")
        was = got(); app.downloads.appOpened(); let t = Date(); _ = await until(20) { got() > was + 500_000 }
        check(got() > was, "taken back at \(was / 1000) KB, now \(got() / 1000) KB")
        _ = await until(110) { app.downloads[small.id]?.isBusy != true }
        let d = app.downloads[small.id]
        log("rest took \(Int(Date().timeIntervalSince(t))) s")
        check(d?.isDone == true, "saved \(d?.file ?? "") \(d?.total ?? 0) bytes, \(String(describing: d?.state))")
        if let d, d.isDone, let data = try? Data(contentsOf: app.downloads.url(of: d), options: .mappedIfSafe) {
            let sum = Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined(); check(sum == "2e2ad33259b2e50ae38e03cfa42ab577", "every byte is right after three moves")
        }
        await wait(1); await snap("42-saved")
        guard let d, d.isDone else { return }
        app.play(d); await wait(9); await snap("43-offline"); app.playing = nil; await wait(2)
        let p = app.library.place(small.id); check((p?.position ?? 0) > 4, "saved copy played to \(Int(p?.position ?? -1)) s of \(Int(p?.length ?? -1)) s")
        // Your files: a pointer to a video somewhere else, a copy, and one dropped into the folder
        let from = app.downloads.url(of: d)
        do {
            try await app.downloads.add(from, copy: false); try await app.downloads.add(from, copy: true)
            let drop = DownloadStore.folder.appending(path: "Dropped in.mp4"); try? FileManager.default.removeItem(at: drop); try FileManager.default.copyItem(at: from, to: drop)
            await app.downloads.scan()
            check(app.downloads.files.count == 3, "your files: \(app.downloads.files.map { "\($0.name) \($0.file == nil ? "pointer" : "copy") \(Int($0.seconds)) s" })")
        } catch { check(false, "your files: \(error)") }
        await wait(3); await scroll(99999); await wait(1.5); await snap("44-your-files")
        if let f = app.downloads.files.first(where: { $0.file == nil }) { app.play(f); await wait(7); app.playing = nil; await wait(2); check((app.library.place(f.item.id)?.position ?? 0) > 3, "played from where it is") }
        for f in app.downloads.files { app.downloads.remove(f) }
        app.downloads.remove(d); await wait(1)
        let left = (try? FileManager.default.contentsOfDirectory(atPath: DownloadStore.folder.path)) ?? []
        check(app.downloads.all.isEmpty && left.isEmpty, "all removed, left in the folder: \(left)")
        app.tab = .home
    }

    /// How long it takes from the tap to the first moving picture.
    static func speed() async {
        await start(); await wait(2)
        for (id, from, warm) in [("tt0017925", nil, false), ("tt0017925", 900, false), ("tt0056923", nil, true), ("tt0063350", nil, true), ("tt0063350", 900, true)] as [(String, Double?, Bool)] {
            guard let f = FreeFilms.film(id) else { log("no \(id)"); continue }
            if warm { app.warm.prepare(FreeFilms.streams(id)[0]); await wait(9) }
            let t = Date(); var ready = 0.0, moving = 0.0
            app.playing = PlayRequest(item: f.meta, episode: nil, url: f.url!, start: from)
            for _ in 0..<200 {
                await wait(0.1); let now = Date().timeIntervalSince(t)
                if ready == 0, model?.player.currentItem?.status == .readyToPlay { ready = now }
                if let p = model?.player, p.timeControlStatus == .playing, p.currentTime().seconds > max(0, (from ?? 0) - 3) + 0.2 { moving = now; break }
            }
            log("\(warm ? "read ahead" : "cold") \(f.title) \(f.h)p from \(Int(from ?? 0)): index \(String(format: "%.1f", ready)) s, moving \(String(format: "%.1f", moving)) s")
            app.playing = nil; model = nil; await wait(1.2)
        }
    }

    /// The top of Home and of a film page right after the player closes.
    static func turn() async {
        await start(); await wait(6)
        log("top edge \(app.topEdge)"); await snap("50-before")
        app.playing = PlayRequest(item: FreeFilms.film("tt0056923")!.meta, episode: nil, url: FreeFilms.film("tt0056923")!.url!, start: 640); await wait(9)
        log("in the player \(app.topEdge)"); app.playing = nil; await wait(1.2)
        log("after \(app.topEdge)"); await snap("51-after")
        await scroll(500); await wait(1); await snap("52-scrolled"); await scroll(0)
        app.open(.title(FreeFilms.film("tt0056923")!.meta, from: "x")); await wait(5); await snap("53-page")
        app.playing = PlayRequest(item: FreeFilms.film("tt0056923")!.meta, episode: nil, url: FreeFilms.film("tt0056923")!.url!, start: 640); await wait(6); app.playing = nil; await wait(1.2)
        await snap("54-page-after"); await scroll(560); await wait(1); await snap("55-page-scrolled"); await back()
    }

    /// Watching a film while the same film is being saved, and pictures with a printed title.
    static func both() async {
        await start()
        for id in ["tt13918446", "tt1160419", "tt22084616", "tt0099785", "tt7526136"] {
            let t = Date(), r = await ImageStore.shared.hasTitle("https://images.metahub.space/background/medium/\(id)/img")
            log("\(id) title printed on the picture: \(r), \(Int(Date().timeIntervalSince(t) * 1000)) ms")
        }
        let f = FreeFilms.film("tt0056923")!
        if let old = app.downloads[f.id] { app.downloads.remove(old) }
        app.save(FreeFilms.streams(f.id)[0], item: f.meta, episode: nil)
        func got() -> Int64 { app.downloads[f.id]?.received ?? 0 }
        let began = await until(30) { got() > 4_000_000 }
        check(began, "saving, \(got() / 1000) KB so far")
        let t = Date(); app.playing = PlayRequest(item: f.meta, episode: nil, url: f.url!, start: 2234)
        let moving = await until(60) { model?.playing == true && model?.waiting == false && (model?.time ?? 0) > 2235 }
        let was = got()
        check(moving, "the film started \(String(format: "%.1f", Date().timeIntervalSince(t))) s after Watch, download at \(was / 1000) KB")
        await wait(20); let ready = Int((model?.loaded ?? 0) - (model?.time ?? 0)); await snap("45-both")
        check(got() > was, "the download went on by itself to \(got() / 1000) KB, \(ready) s of film ready")
        app.playing = nil; await wait(2); let then = got(); await wait(6)
        check(got() > then, "and after closing the player, \(got() / 1000) KB")
        if let d = app.downloads[f.id] { app.downloads.remove(d) }
    }

    /// Which kind of download session is fast enough for films.
    static func rates() async {
        let u = FreeFilms.film("tt0063350")!.url!
        func run(_ name: String, _ c: URLSessionConfiguration, _ p: Float) async {
            final class Quiet: NSObject, URLSessionDownloadDelegate { func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo l: URL) {} }
            let s = URLSession(configuration: c, delegate: Quiet(), delegateQueue: nil), t = s.downloadTask(with: u); t.priority = p; t.resume()
            await wait(6); let a = t.countOfBytesReceived; await wait(12); let b = t.countOfBytesReceived
            log("\(name): \((b - a) / 12_000) KB/s, first six seconds \(a / 1000) KB"); t.cancel(); s.invalidateAndCancel(); await wait(0.5)
        }
        func back(_ id: String, _ k: URLRequest.NetworkServiceType) -> URLSessionConfiguration { let c = URLSessionConfiguration.background(withIdentifier: id); c.isDiscretionary = false; c.networkServiceType = k; return c }
        await run("background, video", back("v1", .video), 1)
        await run("plain", .default, 0.5)
        await run("background, streaming", back("v2", .avStreaming), 1)
        await run("background", back("v3", .default), 1)
        await run("background, video again", back("v4", .video), 1)
        await run("plain again", .default, 0.5)
    }

    /// The main screens once more, for other phone sizes.
    static func short() async {
        app.library.welcomed = false; await wait(1.5); await snap("01-welcome")
        await start(); await wait(8); await snap("02-home"); await scroll(560); await wait(4); await snap("03-home-rows"); await scroll(0)
        app.open(.title(FreeFilms.film("tt0063350")!.meta, from: "x")); await wait(6); await snap("06-film"); await scroll(560); await wait(1); await snap("07-film-ways"); await back()
        app.tab = .discover; await wait(5); await snap("13-discover"); app.tab = .home
        app.open(.addons); await wait(2); await snap("19-addons"); await back(); app.open(.settings); await wait(2); await snap("22-settings"); await back(); app.open(.profile); await wait(2); await snap("25-profile"); await back()
        app.playing = PlayRequest(item: FreeFilms.film("tt0063350")!.meta, episode: nil, url: FreeFilms.film("tt0063350")!.url!, start: 640); await wait(12); await snap("30-player"); app.playing = nil; await wait(2)
    }
}
