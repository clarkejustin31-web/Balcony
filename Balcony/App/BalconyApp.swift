import SwiftUI
import AVFoundation

enum AppTab: Hashable { case home, discover, library, downloads, search }

enum Route: Hashable {
    case title(MetaItem, from: String)
    case list(ListRef)
    case genre(ListRef, name: String)
    case addons, settings, rows, profile, calendar, history
}

/// Something to put on the big screen.
struct PlayRequest: Identifiable {
    let id = UUID()
    var item: MetaItem
    var episode: Episode?
    var episodes: [Episode] = []
    var url: URL
    var headers: [String: String] = [:]
    var subtitles: [SubtitleItem] = []
    var tall = false
    var start: Double?
}

struct YouTubeClip: Identifiable, Hashable { let id: String; let title: String }

struct Notice: Equatable { let id = UUID(); let text: String; let symbol: String }

@MainActor @Observable
final class AppModel {
    static let shared = AppModel()
    let settings: SettingsStore
    let addons = AddonStore()
    let library = LibraryStore()
    let downloads: DownloadStore
    let warm = WarmUp()

    var tab: AppTab = .home
    var paths: [AppTab: [Route]] = [:]
    var playing: PlayRequest?
    var clip: YouTubeClip?
    var notice: Notice?
    var pickedLink: URL?          // a video sent to the app from somewhere else
    var topEdge: CGFloat = 59     // the height of the status bar, which changes when the phone is turned

    private init() {
        let s = SettingsStore()
        settings = s
        downloads = DownloadStore(settings: s)
    }

    func path(_ t: AppTab) -> Binding<[Route]> { Binding { self.paths[t] ?? [] } set: { self.paths[t] = $0 } }
    func open(_ r: Route) { paths[tab, default: []].append(r) }

    func say(_ text: String, _ symbol: String = "checkmark") { withAnimation(.spring(duration: 0.35)) { notice = Notice(text: text, symbol: symbol) } }

    // MARK: Watching

    func play(_ s: StreamItem, item: MetaItem, episode: Episode?, episodes: [Episode] = []) {
        switch s.kind {
        case .file(let u), .live(let u):
            playing = PlayRequest(item: item, episode: episode, episodes: episodes, url: u, headers: s.headers, subtitles: s.subtitles, start: spot(episode?.id ?? item.id))
        case .youtube(let id): clip = YouTubeClip(id: id, title: episode?.title ?? item.name)
        case .service(let u): UIApplication.shared.open(u)
        }
    }
    func play(_ d: Download, episodes: [Episode] = []) {
        playing = PlayRequest(item: d.item, episode: d.episode, episodes: episodes, url: downloads.url(of: d), start: spot(d.id))
    }
    func play(_ f: OwnFile) {
        guard let u = downloads.url(of: f) else { say("That file can't be found any more", "exclamationmark.triangle"); return }
        playing = PlayRequest(item: f.item, url: u, tall: f.tall, start: spot(f.item.id))
    }
    func play(link: URL) {
        let name = link.deletingPathExtension().lastPathComponent.removingPercentEncoding ?? "Video"
        playing = PlayRequest(item: MetaItem(id: "link:\(link.absoluteString)", type: "file", name: name.isEmpty ? "Video" : name), url: link)
    }
    private func spot(_ id: String) -> Double? { library.place(id).flatMap { $0.finished || $0.position < 5 ? nil : $0.position } }

    /// Carries on from a "Continue watching" card: the saved copy first, then the best source an add-on has.
    func resume(_ w: Watching) async {
        let episodes = w.item.isSeries ? await addons.detail(w.item).episodes : []
        if let d = downloads[w.id], d.isDone { play(d, episodes: episodes); return }
        if w.item.id.hasPrefix("file:"), let f = downloads.files.first(where: { $0.item.id == w.item.id }) { play(f); return }
        if w.item.id.hasPrefix("link:"), let u = URL(string: String(w.item.id.dropFirst(5))) { play(link: u); return }
        let finder = SourceFinder()
        await finder.find(type: w.item.type, id: w.id, in: addons)
        if let best = finder.best(settings.quality) { play(best, item: w.item, episode: w.episode, episodes: episodes) }
        else { open(.title(w.item, from: "resume")) }
    }

    func save(_ s: StreamItem, item: MetaItem, episode: Episode?) {
        do { try downloads.start(s, item: item, episode: episode); say("Downloading \(episode?.tag ?? item.name)", "arrow.down.circle.fill") }
        catch { say(error.localizedDescription, "exclamationmark.triangle") }
    }
    func toggleSaved(_ item: MetaItem) {
        library.toggle(item)
        say(library.has(item) ? "Saved to Library" : "Removed from Library", library.has(item) ? "checkmark" : "minus")
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// The player turns the phone sideways; everything else stays upright.
    static var turns: UIInterfaceOrientationMask = .portrait

    func application(_ app: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask { Self.turns }
    func application(_ app: UIApplication, handleEventsForBackgroundURLSession id: String, completionHandler: @escaping () -> Void) {
        AppModel.shared.downloads.wakeDone = completionHandler
    }
    func application(_ app: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        return true
    }

    @MainActor static func turn(_ mask: UIInterfaceOrientationMask) {
        turns = mask
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        scene.windows.forEach { w in
            var c = w.rootViewController
            while let top = c { top.setNeedsUpdateOfSupportedInterfaceOrientations(); c = top.presentedViewController }
        }
    }
}

@main
struct BalconyApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var phase
    @State private var app = AppModel.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .preferredColorScheme(.dark)
                .tint(.white)
                .onOpenURL { app.pickedLink = $0 }
        }
        .onChange(of: phase) { _, now in
            if now != .active { app.library.saveNow() }
            if now == .active { app.downloads.appOpened() }
            if now == .background { app.downloads.appLeft() }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        ZStack {
            if app.library.welcomed { tabs.transition(.opacity) } else { WelcomeScreen().transition(.opacity) }
        }
        .animation(.easeInOut(duration: 0.4), value: app.library.welcomed)
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { app.topEdge = $0 }
        .overlay(alignment: .top) { NoticeView() }
        .fullScreenCover(item: $app.playing) { PlayerScreen(request: $0).environment(app) }
        .sheet(item: $app.clip) { YouTubeScreen(clip: $0) }
        .confirmationDialog("Add this video?", isPresented: Binding { self.app.pickedLink != nil } set: { if !$0 { self.app.pickedLink = nil } }, titleVisibility: .visible, presenting: app.pickedLink) { link in
            Button("Play now") { app.play(link: link) }
            Button("Copy to iPhone") { bring(link, copy: true) }
        }
    }

    private func bring(_ link: URL, copy: Bool) {
        Task {
            do { try await app.downloads.add(link, copy: copy); app.say("Added to Your files") }
            catch { app.say(error.localizedDescription, "exclamationmark.triangle") }
        }
    }

    private var tabs: some View {
        @Bindable var app = app
        return TabView(selection: $app.tab) {
            Tab("Home", systemImage: "house.fill", value: AppTab.home) { Stack(tab: .home) { HomeScreen() } }
            Tab("Discover", systemImage: "square.grid.2x2.fill", value: AppTab.discover) { Stack(tab: .discover) { DiscoverScreen() } }
            Tab("Library", systemImage: "rectangle.stack.fill", value: AppTab.library) { Stack(tab: .library) { LibraryScreen() } }
            Tab("Downloads", systemImage: "arrow.down.circle.fill", value: AppTab.downloads) { Stack(tab: .downloads) { DownloadsScreen() } }
                .badge(app.downloads.active.count)
            Tab(value: AppTab.search, role: .search) { Stack(tab: .search) { SearchScreen() } }
        }
        .modifier(ShrinkingTabs())
    }
}

private struct ShrinkingTabs: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) { content.tabBarMinimizeBehavior(.onScrollDown) } else { content }
    }
}

/// A tab with its own trail of pages. Posters grow into their movie page.
struct Stack<Content: View>: View {
    let tab: AppTab
    @ViewBuilder var content: () -> Content
    @Environment(AppModel.self) private var app
    @Namespace private var space
    /// Opened from something other than a poster, so there is nothing to grow out of.
    private static var plain: Set<String> { ["hero", "resume", "calendar", "ticket", "continue"] }

    var body: some View {
        NavigationStack(path: app.path(tab)) {
            content()
                .environment(\.zoomSpace, space)
                .navigationDestination(for: Route.self) { r in
                    Group {
                        switch r {
                        case .title(let item, let from):
                            if Self.plain.contains(from) { TitleScreen(item: item) }
                            else { TitleScreen(item: item).navigationTransition(.zoom(sourceID: from + item.id, in: space)) }
                        case .list(let ref): ListScreen(ref: ref)
                        case .addons: AddonsScreen()
                        case .settings: SettingsScreen()
                        case .rows: RowsScreen()
                        case .genre(let ref, let name): GenreScreen(ref: ref, genre: name)
                        case .profile: ProfileScreen()
                        case .calendar: CalendarScreen()
                        case .history: HistoryScreen()
                        }
                    }
                    .environment(\.zoomSpace, space)
                }
        }
    }
}

private struct ZoomKey: EnvironmentKey { static let defaultValue: Namespace.ID? = nil }
extension EnvironmentValues {
    var zoomSpace: Namespace.ID? {
        get { self[ZoomKey.self] }
        set { self[ZoomKey.self] = newValue }
    }
}

/// A short glass message that comes and goes by itself.
struct NoticeView: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        ZStack {
            if let n = app.notice {
                Label(n.text, systemImage: n.symbol)
                    .font(.row)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, Space.l)
                    .padding(.vertical, 12)
                    .glass(Capsule())
                    .padding(.horizontal, Space.edge)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: n.id) {
                        AccessibilityNotification.Announcement(n.text).post()
                        try? await Task.sleep(for: .seconds(2.6))
                        if !Task.isCancelled { withAnimation(.spring(duration: 0.35)) { app.notice = nil } }
                    }
            }
        }
        .padding(.top, Space.s)
        .allowsHitTesting(false)
    }
}
