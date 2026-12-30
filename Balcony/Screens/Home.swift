import SwiftUI

struct HomeScreen: View {
    @Environment(AppModel.self) private var app
    @State private var hero: [MetaItem] = []
    @State private var light: Color?
    @State private var failed = false
    @State private var fade = 0.0

    var body: some View {
        ScrollView {
            LazyVStack(spacing: Space.xl) {
                HeroPager(items: hero, failed: failed, light: $light) { await loadHero() }
                if !app.library.toContinue.isEmpty { ContinueRow() }
                ForEach(rows) { row in
                    switch row {
                    case .ranked(let r): PosterRow(ref: r, ranked: true)
                    case .posters(let r): PosterRow(ref: r)
                    case .doors(let name, let refs): DoorRow(name: name, refs: refs)
                    }
                }
                if rows.isEmpty {
                    BlankNote(symbol: "puzzlepiece.extension.fill", title: "No lists yet", text: "Lists of movies come from add-ons. Switch one on to fill this page.", action: ("Open Add-ons", { app.open(.addons) }))
                }
            }
            .padding(.bottom, Space.xl)
        }
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: Double.self) { min(1, max(0, ($0.contentOffset.y + $0.contentInsets.top) / 72)) } action: { _, now in fade = now }
        .overlay(alignment: .top) { TopFade().opacity(fade) }
        .ignoresSafeArea(edges: .top)
        .background { Backdrop(light: app.settings.filmLight ? light : nil) }
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { app.addons.forgetLists(); await loadHero() }
        .task(id: app.addons.on.map(\.base)) { if hero.isEmpty { await loadHero() } }
    }

    // MARK: What goes on the page

    enum Row: Identifiable {
        case ranked(ListRef), posters(ListRef), doors(String, [ListRef])
        var id: String {
            switch self { case .ranked(let r): "top" + r.id; case .posters(let r): r.id; case .doors(let n, _): "doors" + n }
        }
    }
    private var rows: [Row] {
        let hidden = Set(app.settings.hiddenRows)
        var out: [Row] = []
        for a in app.addons.on {
            let lists = app.addons.browsable.filter { $0.base == a.base && !hidden.contains($0.key) }
            if lists.count > 4 && !a.manifest.provides("meta", type: "movie") { out.append(.doors(a.manifest.name, lists)); continue }
            for r in lists { out.append(r.list == "top" && r.type == "movie" ? .ranked(r) : .posters(r)) }
        }
        return out
    }

    private func loadHero() async {
        failed = false
        let lists = app.addons.browsable.filter { $0.list == "top" && ($0.type == "movie" || $0.type == "series") }
        var picks: [[MetaItem]] = []
        for r in lists.prefix(2) {
            if let got = try? await app.addons.items(r) { picks.append(got.filter { $0.background != nil && $0.logo != nil }) }
        }
        if picks.isEmpty { picks = [Array(FreeFilms.all.prefix(6).map(\.meta))]; failed = hero.isEmpty && picks[0].isEmpty }
        // The logo goes on top of the picture, so a picture with the title printed on it would show it twice.
        let twice = await printed((0..<7).flatMap { i in picks.compactMap { i < $0.count ? $0[i] : nil } })
        picks = picks.map { list in list.filter { !twice.contains($0.id) } }
        // Two movies, then a series, and so on.
        var movies = picks[0][...], series = (picks.count > 1 ? picks[1] : [])[...], out: [MetaItem] = []
        while out.count < 6, !(movies.isEmpty && series.isEmpty) {
            if out.count % 3 == 2, let s = series.popFirst() { out.append(s) } else if let m = movies.popFirst() { out.append(m) } else if let s = series.popFirst() { out.append(s) }
        }
        withAnimation(.easeOut(duration: 0.3)) { hero = out }
    }
    /// The films whose picture already has the title printed on it.
    private func printed(_ items: [MetaItem]) async -> Set<String> {
        @MainActor final class Found { var ids: Set<String> = []; var left = 0 }
        let found = Found()
        found.left = items.count
        for m in items {
            Task {
                if let b = m.background, await ImageStore.shared.hasTitle(b) { found.ids.insert(m.id) }
                found.left -= 1
            }
        }
        // On a slow connection the banner doesn't wait for the last ones.
        for _ in 0..<80 where found.left > 0 { try? await Task.sleep(for: .milliseconds(50)) }
        return found.ids
    }
}

extension ListRef { var key: String { [base, type, list].joined(separator: "|") } }

// MARK: - The big banner

struct HeroPager: View {
    let items: [MetaItem]
    let failed: Bool
    @Binding var light: Color?
    let retry: () async -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var at: Int?
    @State private var filled = 0.0
    @State private var opening = false
    @State private var saving = false

    private static let loops = 60, hold = 7.0
    private var start: Int { items.count * Self.loops / 2 }
    private var index: Int { items.isEmpty ? 0 : (at ?? start) % items.count }
    private var item: MetaItem? { items.isEmpty ? nil : items[index] }

    var body: some View {
        ZStack(alignment: .bottom) {
            if items.isEmpty {
                VStack(spacing: Space.m) {
                    if failed {
                        Text("The movie lists didn't load.").font(.text).foregroundStyle(.soft)
                        Button("Try again") { Task { await retry() } }.buttonStyle(MainButton())
                    } else { ProgressView().controlSize(.large).tint(.white) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                pages
                controls
            }
        }
        .containerRelativeFrame(.vertical) { h, _ in min(680, max(520, h * 0.72)) }
        .overlay(alignment: .top) { bar }
        .task(id: at) { await advance() }
        .onChange(of: items.map(\.id)) { at = start }
    }

    private var pages: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(0..<(items.count * Self.loops), id: \.self) { i in
                    page(items[i % items.count], showing: i == (at ?? start)).containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollIndicators(.hidden)
        .scrollPosition(id: $at)
        .onAppear { if at == nil { at = start } }
    }

    private func page(_ item: MetaItem, showing: Bool) -> some View {
        ZStack(alignment: .bottom) {
            Color.clear
                .overlay { RemoteImage(url: item.background, pixels: 1800, onLoad: { if showing { set($0) } }) }
                .clipped()
                .mask { LinearGradient(stops: [.init(color: .black, location: 0.46), .init(color: .black.opacity(0.35), location: 0.68), .init(color: .clear, location: 0.86)], startPoint: .top, endPoint: .bottom) }
                .overlay(alignment: .top) { LinearGradient(stops: [.init(color: .black.opacity(0.7), location: 0), .init(color: .black.opacity(0.45), location: 0.55), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom).frame(height: 176) }
                .visualEffect { content, proxy in
                    let pull = max(0, proxy.frame(in: .scrollView(axis: .vertical)).minY)
                    return content.scaleEffect(1 + pull / 600, anchor: .bottom)
                }
            VStack(spacing: Space.m) { TitleArt(item: item); Facts(item: item) }
                .padding(.horizontal, Space.edge)
                .padding(.bottom, 128)
        }
        .contentShape(Rectangle())
        .onTapGesture { app.open(.title(item, from: "hero")) }
        .onChange(of: showing) { _, now in if now, let img = ImageStore.shared.ready(item.background, pixels: 1800) { set(img) } }
    }
    private func set(_ image: UIImage) { light = image.light }

    @ViewBuilder private var controls: some View {
        if let item {
            VStack(spacing: Space.l) {
                HStack(spacing: Space.s) {
                    Button {
                        if item.isSeries { app.open(.title(item, from: "hero")); return }
                        opening = true
                        Task { await app.watch(item); opening = false }
                    } label: {
                        HStack(spacing: Space.s) {
                            if opening { ProgressView().tint(.black) } else { Image(systemName: "play.fill") }
                            Text("Watch")
                        }.frame(minWidth: 104)
                    }
                    .buttonStyle(MainButton())
                    GlassCircle(symbol: app.library.has(item) ? "checkmark" : "plus", label: app.library.has(item) ? "Remove from Library" : "Save to Library", size: 56) { app.toggleSaved(item) }
                    GlassCircle(symbol: "info", label: "About \(item.name)", size: 56) { app.open(.title(item, from: "hero")) }
                }
                HStack(spacing: 6) {
                    ForEach(items.indices, id: \.self) { i in
                        Capsule().fill(.white.opacity(0.32))
                            .overlay(alignment: .leading) { if i == index { Capsule().fill(.white).frame(width: max(6, 28 * filled)) } }
                            .frame(width: i == index ? 28 : 6, height: 6)
                            .clipShape(Capsule())
                    }
                }
                .animation(.spring(duration: 0.4), value: index)
                .accessibilityHidden(true)
            }
        }
    }

    private var bar: some View {
        HStack(spacing: Space.s) {
            Text("Balcony").font(.system(size: 26, weight: .bold)).tracking(-0.9).foregroundStyle(.white)
                .shadow(color: .black.opacity(0.35), radius: 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            GlassCircle(symbol: "puzzlepiece.extension.fill", label: "Add-ons", size: 44) { app.open(.addons) }
            Button { app.open(.profile) } label: { Face(profile: app.library.me, size: 44) }
                .buttonStyle(PressStyle()).accessibilityLabel("Profile, \(app.library.me.name)")
        }
        .padding(.horizontal, Space.edge)
        .padding(.top, app.topEdge + Space.half)
    }

    private func advance() async {
        filled = 0
        guard app.settings.autoHero, !still, items.count > 1 else { filled = 1; return }
        try? await Task.sleep(for: .milliseconds(60))
        guard !Task.isCancelled else { return }
        withAnimation(.linear(duration: Self.hold)) { filled = 1 }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(Self.hold))
            guard !Task.isCancelled else { return }
            if app.tab == .home, (app.paths[.home] ?? []).isEmpty, app.playing == nil {
                withAnimation(.smooth(duration: 0.7)) { at = (at ?? start) + 1 }
                return
            }
        }
    }
}

// MARK: - Rows

struct ContinueRow: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        VStack(spacing: Space.m) {
            SectionTitle(text: "Continue watching") { app.open(.history) }.padding(.horizontal, Space.edge)
            ScrollView(.horizontal) {
                LazyHStack(spacing: Space.s) { ForEach(app.library.toContinue) { WideCard(w: $0) } }.scrollTargetLayout()
            }
            .contentMargins(.horizontal, Space.edge, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
        .task(id: app.library.toContinue.first?.id) { await app.readAhead(app.library.toContinue.first) }
    }
}

/// An add-on with many lists gets one row of doors instead of filling the page.
struct DoorRow: View {
    let name: String
    let refs: [ListRef]
    private var doors: [ListRef] {
        var seen = Set<String>()
        return refs.filter { seen.insert(($0.name ?? $0.list).split(separator: " ").joined(separator: " ")).inserted }
    }
    var body: some View {
        VStack(spacing: Space.m) {
            SectionTitle(text: name).padding(.horizontal, Space.edge)
            ScrollView(.horizontal) {
                LazyHStack(spacing: Space.s) { ForEach(doors) { Door(ref: $0) } }.scrollTargetLayout()
            }
            .contentMargins(.horizontal, Space.edge, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }
}

struct Door: View {
    let ref: ListRef
    @Environment(AppModel.self) private var app
    @State private var picture: String?
    var body: some View {
        Button { app.open(.list(ref)) } label: {
            Color.clear.frame(width: 168, height: 96)
                .overlay { RemoteImage(url: picture, pixels: 540).overlay(Color.black.opacity(0.45)) }
                .overlay { Text((ref.name ?? ref.addon).split(separator: " ").joined(separator: " ")).font(.section).foregroundStyle(.white).shadow(color: .black.opacity(0.5), radius: 6) }
                .rim()
        }
        .buttonStyle(PressStyle())
        .task {
            guard picture == nil, let first = try? await app.addons.items(ref).prefix(6).randomElement() else { return }
            picture = first.background ?? (first.id.hasPrefix("tt") ? "https://images.metahub.space/background/medium/\(first.id)/img" : first.poster)
        }
    }
}

extension AppModel {
    /// The film you were in the middle of is the one you are most likely to tap next.
    func readAhead(_ w: Watching?) async {
        guard let w, w.item.type != "file", downloads[w.id]?.isDone != true, playing == nil else { return }
        let finder = SourceFinder()
        await finder.find(type: w.item.type, id: w.id, in: addons)
        if !Task.isCancelled, playing == nil { warm.prepare(finder.best(settings.quality)) }
    }

    /// The Watch button on the banner: plays the best copy, or opens the page that shows where to watch.
    func watch(_ item: MetaItem) async {
        if let d = downloads[item.id], d.isDone { play(d); return }
        let finder = SourceFinder()
        await finder.find(type: item.type, id: item.id, in: addons)
        if let best = finder.best(settings.quality) { play(best, item: item, episode: nil) } else { open(.title(item, from: "hero")) }
    }
}
