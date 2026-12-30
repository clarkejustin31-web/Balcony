import SwiftUI
import AVFoundation
import AVKit
import Combine
import MediaPlayer

@MainActor @Observable
final class PlayerModel {
    let player = AVPlayer()
    private(set) var request: PlayRequest
    private(set) var playing = false
    private(set) var waiting = true
    private(set) var time = 0.0
    private(set) var length = 0.0
    private(set) var loaded = 0.0
    private(set) var problem: String?
    private(set) var ended = false
    private(set) var changing = false
    var speed: Float = 1 { didSet { if playing { player.rate = speed }; player.defaultRate = speed } }
    var filled = false

    // Subtitles from add-ons
    private(set) var subtitles: [SubtitleItem] = []
    private(set) var chosen: SubtitleItem?
    private(set) var line: String?
    var shift = 0.0
    @ObservationIgnored private var cues: [Cue] = []

    // Tracks inside the file
    private(set) var texts: [AVMediaSelectionOption] = []
    private(set) var text: AVMediaSelectionOption?
    private(set) var voices: [AVMediaSelectionOption] = []
    private(set) var voice: AVMediaSelectionOption?
    @ObservationIgnored private var textGroup: AVMediaSelectionGroup?
    @ObservationIgnored private var voiceGroup: AVMediaSelectionGroup?

    @ObservationIgnored var pip: AVPictureInPictureController?
    @ObservationIgnored private var bag = Set<AnyCancellable>()
    @ObservationIgnored private var itemBag = Set<AnyCancellable>()
    @ObservationIgnored private var clock: Any?
    @ObservationIgnored private var scoped: URL?
    @ObservationIgnored private var lastNote = 0.0
    @ObservationIgnored private var opening: Task<Void, Never>?
    @ObservationIgnored private let app: AppModel

    init(_ request: PlayRequest, app: AppModel) {
        self.request = request
        self.app = app
    }

    var next: Episode? {
        guard let e = request.episode else { return nil }
        let list = request.episodes.filter { $0.season > 0 }.sorted { ($0.season, $0.number) < ($1.season, $1.number) }
        guard let i = list.firstIndex(where: { $0.id == e.id }), i + 1 < list.count, list[i + 1].isOut else { return nil }
        return list[i + 1]
    }
    var title: String { request.item.name }
    var subtitle: String? { request.episode.map { "\($0.tag), \($0.title)" } ?? request.item.year }

    // MARK: Start and stop

    func start() {
        try? AVAudioSession.sharedInstance().setActive(true)
        clock = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] t in
            MainActor.assumeIsolated { self?.tick(t.seconds) }
        }
        player.publisher(for: \.timeControlStatus).receive(on: DispatchQueue.main).sink { [weak self] s in
            guard let self else { return }
            playing = s != .paused
            waiting = problem == nil && (s == .waitingToPlayAtSpecifiedRate || player.currentItem == nil)
            share()
            describe()
        }.store(in: &bag)
        NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification).receive(on: DispatchQueue.main).sink { [weak self] n in
            if (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue { self?.player.pause() }
        }.store(in: &bag)
        remote()
        open()
    }

    private func open() {
        itemBag = []
        problem = nil; ended = false; waiting = true; time = request.start ?? 0; length = 0; loaded = 0
        line = nil; cues = []; chosen = nil; texts = []; voices = []; text = nil; voice = nil
        scoped?.stopAccessingSecurityScopedResource(); scoped = nil
        if request.url.isFileURL, request.url.startAccessingSecurityScopedResource() { scoped = request.url }

        opening?.cancel()
        if let asset = app.warm.ready(request.url) { begin(asset); return }
        if player.currentItem != nil { player.replaceCurrentItem(with: nil) }
        share()
        opening = Task { [weak self, app, request] in
            let asset = await app.warm.open(request.url, request.headers)
            if !Task.isCancelled { self?.begin(asset) }
        }
    }
    private func begin(_ asset: AVURLAsset) {
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = Double(app.settings.loadAhead)
        item.publisher(for: \.status).receive(on: DispatchQueue.main).sink { [weak self, weak item] s in
            guard let self, let item else { return }
            if s == .readyToPlay { ready(item) }
            if s == .failed { fail(item.error) }
        }.store(in: &itemBag)
        item.publisher(for: \.loadedTimeRanges).receive(on: DispatchQueue.main).sink { [weak self] ranges in
            guard let self else { return }
            let now = CMTime(seconds: time, preferredTimescale: 600)
            if let r = ranges.map(\.timeRangeValue).first(where: { $0.containsTime(now) }) { loaded = r.end.seconds }
            share()
        }.store(in: &itemBag)
        NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: item).receive(on: DispatchQueue.main).sink { [weak self] _ in self?.finish() }.store(in: &itemBag)
        NotificationCenter.default.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification, object: item).receive(on: DispatchQueue.main).sink { [weak self] n in
            self?.fail(n.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)
        }.store(in: &itemBag)
        player.replaceCurrentItem(with: item)
        if let s = request.start, s > 5 { player.seek(to: CMTime(seconds: max(0, s - 3), preferredTimescale: 600)) }
        player.play()
        share()
        Task { await tracks(asset, item) }
        Task { await findSubtitles() }
    }

    /// Downloads wait while this film is loading, and go on once enough of it has come in.
    private func share() {
        let live = length <= 0, ahead = loaded - time
        if request.url.isFileURL || problem != nil || ended { app.downloads.giveWay(false) }
        else if waiting || ahead < (live ? 2 : 12) { app.downloads.giveWay(true) }
        else if ahead > (live ? 5 : 30) || loaded > length - 5 { app.downloads.giveWay(false) }
    }
    private func ready(_ item: AVPlayerItem) {
        let d = item.duration.seconds
        length = d.isFinite ? d : 0
        describe()
    }
    private func fail(_ error: Error?) {
        waiting = false
        app.warm.drop()
        let e = error as NSError?
        let under = e?.userInfo[NSUnderlyingErrorKey] as? NSError
        if e?.domain == NSURLErrorDomain || under?.domain == NSURLErrorDomain {
            let code = e?.domain == NSURLErrorDomain ? e!.code : under!.code
            problem = code == NSURLErrorNotConnectedToInternet ? "You're offline. Connect to the internet, or watch something from Downloads." : "The server stopped answering. Try again, or pick another way to watch."
        } else {
            problem = "The iPhone can't open this video. Its file type isn't supported, or the link has expired."
        }
        share()
    }
    func again() { request.start = time > 5 ? time : request.start; open() }

    func stop() {
        note()
        if let clock { player.removeTimeObserver(clock) }
        clock = nil
        opening?.cancel()
        bag = []; itemBag = []
        player.pause()
        player.replaceCurrentItem(with: nil)
        app.downloads.giveWay(false)
        scoped?.stopAccessingSecurityScopedResource()
        let c = MPRemoteCommandCenter.shared()
        [c.playCommand, c.pauseCommand, c.togglePlayPauseCommand, c.skipForwardCommand, c.skipBackwardCommand, c.changePlaybackPositionCommand].forEach { $0.removeTarget(nil) }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func tick(_ t: Double) {
        guard t.isFinite, !changing else { return }
        time = t
        if waiting && player.timeControlStatus == .playing { waiting = false }
        if chosen != nil { let now = cues.text(at: t - shift); if now != line { line = now } }
        if abs(t - lastNote) > 10 { lastNote = t; note() }
    }
    private func note() { app.library.note(request.item, request.episode, position: time, length: length, next: next) }
    private func finish() {
        time = length; ended = true; note()
        if app.settings.autoNext && next != nil { Task { await goNext() } }
    }

    // MARK: Controls

    func toggle() {
        if ended { seek(0); ended = false; player.play(); return }
        if playing { player.pause() } else { player.playImmediately(atRate: speed) }
    }
    func skip(_ s: Double) { seek(min(max(0, time + s), max(0, length - 1))) }
    func seek(_ t: Double) {
        time = t; ended = false; changing = true
        player.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: CMTime(value: 1, timescale: 2), toleranceAfter: CMTime(value: 1, timescale: 2)) { [weak self] _ in
            Task { @MainActor in self?.changing = false; self?.describe() }
        }
    }

    func goNext() async {
        guard let e = next else { return }
        note()
        if let d = app.downloads[e.id], d.isDone { swap(e, app.downloads.url(of: d), [:], []); return }
        waiting = true
        let finder = SourceFinder()
        await finder.find(type: request.item.type, id: e.id, in: app.addons)
        if let s = finder.best(app.settings.quality), let u = s.playURL { swap(e, u, s.headers, s.subtitles) }
        else { waiting = false; app.say("No source for \(e.tag) yet", "info.circle"); app.playing = nil }
    }
    private func swap(_ e: Episode, _ u: URL, _ h: [String: String], _ s: [SubtitleItem]) {
        request.episode = e; request.url = u; request.headers = h; request.subtitles = s; request.start = nil
        open()
    }

    // MARK: Subtitles and sound

    private func findSubtitles() async {
        let id = request.episode?.id ?? request.item.id
        subtitles = request.subtitles
        if request.item.type != "file" { subtitles += await app.addons.subtitles(type: request.item.type, id: id) }
        guard app.settings.subtitlesOn, chosen == nil, text == nil else { return }
        if let first = subtitles.first(where: { same($0.lang, app.settings.subtitleLanguage) }) { await pick(first) }
    }
    private func same(_ a: String, _ b: String) -> Bool {
        func short(_ s: String) -> String { Locale.Language(identifier: s.lowercased()).languageCode?.identifier(.alpha3) ?? s.lowercased() }
        return a.lowercased() == b.lowercased() || short(a) == short(b)
    }
    /// Languages with their versions, the chosen language first.
    var languages: [(name: String, items: [SubtitleItem])] {
        Dictionary(grouping: subtitles, by: \.language).map { (name: $0.key, items: $0.value) }.sorted { a, b in
            let pa = same(a.items[0].lang, app.settings.subtitleLanguage), pb = same(b.items[0].lang, app.settings.subtitleLanguage)
            return pa != pb ? pa : a.name < b.name
        }
    }
    func pick(_ s: SubtitleItem?) async {
        cues = []; line = nil; chosen = s; shift = 0
        if s != nil, let g = textGroup { player.currentItem?.select(nil, in: g); text = nil }
        guard let s, let u = URL(string: s.url), let data = try? await AddonClient.data(u), chosen == s else { return }
        cues = SubtitleParser.parse(data)
        if cues.isEmpty { chosen = nil; app.say("That subtitle file is empty", "captions.bubble") }
    }
    func pick(text o: AVMediaSelectionOption?) {
        guard let g = textGroup else { return }
        cues = []; line = nil; chosen = nil
        player.currentItem?.select(o, in: g); text = o
    }
    func pick(voice o: AVMediaSelectionOption) {
        guard let g = voiceGroup else { return }
        player.currentItem?.select(o, in: g); voice = o
    }
    private func tracks(_ asset: AVURLAsset, _ item: AVPlayerItem) async {
        if let g = try? await asset.loadMediaSelectionGroup(for: .legible) {
            textGroup = g; texts = g.options.filter { !$0.hasMediaCharacteristic(.containsOnlyForcedSubtitles) }; text = item.currentMediaSelection.selectedMediaOption(in: g)
        }
        if let g = try? await asset.loadMediaSelectionGroup(for: .audible) {
            voiceGroup = g; voices = g.options; voice = item.currentMediaSelection.selectedMediaOption(in: g)
        }
    }

    // MARK: Lock screen

    private func remote() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.player.play() }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.player.pause() }; return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.toggle() }; return .success }
        let s = Double(app.settings.skip)
        c.skipForwardCommand.preferredIntervals = [NSNumber(value: s)]
        c.skipBackwardCommand.preferredIntervals = [NSNumber(value: s)]
        c.skipForwardCommand.addTarget { [weak self] _ in Task { @MainActor in self?.skip(s) }; return .success }
        c.skipBackwardCommand.addTarget { [weak self] _ in Task { @MainActor in self?.skip(-s) }; return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            guard let e = e as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let t = e.positionTime
            Task { @MainActor in self?.seek(t) }
            return .success
        }
        Task { [weak self] in
            guard let self, let p = request.item.poster, let img = await ImageStore.shared.load(p, pixels: 600) else { return }
            cover = Self.artwork(img)
            describe()
        }
    }
    @ObservationIgnored private var cover: MPMediaItemArtwork?
    /// The system asks for the picture from its own thread.
    nonisolated private static func artwork(_ image: UIImage) -> MPMediaItemArtwork { MPMediaItemArtwork(boundsSize: image.size) { _ in image } }
    private func describe() {
        var i: [String: Any] = [MPMediaItemPropertyTitle: request.episode?.title ?? title, MPNowPlayingInfoPropertyElapsedPlaybackTime: time,
                                MPNowPlayingInfoPropertyPlaybackRate: playing ? Double(speed) : 0, MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue]
        if request.episode != nil { i[MPMediaItemPropertyArtist] = title }
        if length > 0 { i[MPMediaItemPropertyPlaybackDuration] = length }
        if let cover { i[MPMediaItemPropertyArtwork] = cover }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = i
    }
}
