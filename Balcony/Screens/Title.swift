import SwiftUI

/// One movie, series or channel.
struct TitleScreen: View {
    let item: MetaItem
    @Environment(AppModel.self) private var app
    @State private var detail: MetaDetail?
    @State private var finder = SourceFinder()
    @State private var light: Color?
    @State private var season: Int?
    @State private var more: [MetaItem] = []
    @State private var expanded = false
    @State private var chosen: Episode?
    @State private var choosingCopy = false
    @State private var trailer: String?
    @State private var fade = 0.0

    private var full: MetaItem { detail?.item ?? item }
    private var hasEpisodes: Bool { item.isSeries || item.isChannel }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(spacing: Space.xl) {
                    top(scroll)
                    if let text = full.summary { summary(text) }
                    if hasEpisodes { episodes } else {
                        VStack(spacing: Space.m) { SectionTitle(text: "Ways to watch"); Ways(item: full, episode: nil, finder: finder) }
                            .padding(.horizontal, Space.edge).id("ways")
                    }
                    people
                    if !more.isEmpty { moreRow }
                }
                .padding(.bottom, Space.xl)
            }
            .scrollIndicators(.hidden)
            .onScrollGeometryChange(for: Double.self) { min(1, max(0, ($0.contentOffset.y + $0.contentInsets.top - 200) / 80)) } action: { _, now in fade = now }
            .overlay(alignment: .top) { TopFade(extra: 64).opacity(fade) }
            .ignoresSafeArea(edges: .top)
        }
        .background { Backdrop(light: app.settings.filmLight ? light : nil) }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            if item.id.hasPrefix("tt"), let u = URL(string: "https://www.imdb.com/title/\(item.id)/") {
                ToolbarItem(placement: .topBarTrailing) { ShareLink(item: u) { Image(systemName: "square.and.arrow.up") }.accessibilityLabel("Share") }
            }
        }
        .task(id: item.id) { await load() }
        .task(id: item.id) {
            guard !hasEpisodes else { return }
            await finder.find(type: item.type, id: item.id, in: app.addons)
            if app.downloads[item.id]?.isDone != true { app.warm.prepare(finder.best(app.settings.quality)) }
        }
        .sheet(item: $chosen) { e in EpisodeSheet(item: full, episode: e, episodes: detail?.episodes ?? []).environment(app) }
        .confirmationDialog("Which copy?", isPresented: $choosingCopy, titleVisibility: .visible) {
            ForEach(finder.toSave.prefix(8)) { s in
                Button([s.qualityLabel, s.bytes.map(MediaText.size), s.addon].compactMap { $0 }.joined(separator: ", ")) { app.save(s, item: full, episode: nil) }
            }
        }
    }

    private func load() async {
        detail = app.addons.known(item)
        let got = await app.addons.detail(item)
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.25)) {
            detail = got
            if season == nil { season = app.library.latest(for: item)?.episode?.season ?? got.seasons.first }
        }
        trailer = await AddonClient.firstWorking(got.trailers)
        if let g = got.item.genres.first, let r = app.addons.browsable.first(where: { $0.type == item.type && $0.genres.contains(g) && $0.preset.isEmpty }),
           let like = try? await app.addons.items(r, genre: g) {
            withAnimation { more = Array(like.filter { $0.id != item.id }.prefix(15)) }
        }
    }

    // MARK: Top

    private func top(_ scroll: ScrollViewProxy) -> some View {
        VStack(spacing: Space.l) {
            VStack(spacing: Space.m) { TitleArt(item: full); Facts(item: full) }.padding(.top, item.square ? 296 : 320)
            mainButton(scroll)
            actions
        }
        .padding(.horizontal, Space.edge)
        .frame(maxWidth: .infinity)
        .background(alignment: .top) { art }
    }

    private var art: some View {
        Color.clear.frame(height: 440)
            .overlay { RemoteImage(url: full.background ?? full.poster, pixels: 1800, onLoad: { light = $0.light }) }
            .clipped()
            .mask { LinearGradient(stops: [.init(color: .black, location: 0.5), .init(color: .black.opacity(0.35), location: 0.76), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
            .overlay(alignment: .top) { LinearGradient(colors: [.black.opacity(0.45), .clear], startPoint: .top, endPoint: .bottom).frame(height: 128) }
            .visualEffect { content, proxy in
                let pull = max(0, proxy.frame(in: .scrollView(axis: .vertical)).minY)
                return content.scaleEffect(1 + pull / 440, anchor: .bottom)
            }
            .accessibilityHidden(true)
    }

    private var nextUp: Episode? {
        if let e = app.library.latest(for: item)?.episode { return e }
        let out = (detail?.episodes ?? []).filter(\.isOut)
        if item.isChannel { return out.first }
        let real = out.filter { $0.season > 0 }.sorted { ($0.season, $0.number) < ($1.season, $1.number) }
        return real.first { !app.library.watched($0.id) } ?? real.first
    }

    private var nextLabel: String {
        guard let e = nextUp else { return "Loading" }
        if item.isChannel { return "Watch latest" }
        let begun = (app.library.place(e.id)?.position ?? 0) > 5
        return (begun ? "Resume " : "Watch ") + e.tag
    }

    @ViewBuilder private func mainButton(_ scroll: ScrollViewProxy) -> some View {
        if hasEpisodes {
            Button { if let e = nextUp { start(e) } } label: {
                Label(nextLabel, systemImage: "play.fill")
            }
            .buttonStyle(MainButton(wide: true)).disabled(nextUp == nil)
        } else if let d = app.downloads[item.id], d.isDone {
            Button { app.play(d) } label: { Label(place ?? "Watch", systemImage: "play.fill") }.buttonStyle(MainButton(wide: true))
        } else if let best = finder.best(app.settings.quality) {
            Button { app.play(best, item: full, episode: nil) } label: { Label(place ?? "Watch", systemImage: "play.fill") }.buttonStyle(MainButton(wide: true))
        } else if finder.waiting > 0 || finder.asked.isEmpty {
            Button {} label: { HStack(spacing: Space.s) { ProgressView().tint(.black); Text("Looking for ways to watch") } }.buttonStyle(MainButton(wide: true)).disabled(true)
        } else {
            Button { withAnimation(.smooth) { scroll.scrollTo("ways", anchor: .center) } } label: { Label("Where to watch", systemImage: "play.tv.fill") }.buttonStyle(MainButton(wide: true))
        }
    }
    private var place: String? { app.library.place(item.id).flatMap { $0.finished || $0.position < 5 ? nil : "Resume, \($0.left)" } }

    private func start(_ e: Episode) {
        if item.isChannel, let id = e.id.split(separator: ":").last { app.clip = YouTubeClip(id: String(id), title: e.title) } else { chosen = e }
    }

    private var actions: some View {
        HStack(alignment: .top, spacing: 0) {
            if !hasEpisodes { downloadAction }
            action(app.library.has(item) ? "checkmark" : "plus", app.library.has(item) ? "Saved" : "Save") { app.toggleSaved(full) }
            if detail?.trailers.isEmpty == false {
                action("film", "Trailer") { if let trailer { app.clip = YouTubeClip(id: trailer, title: "\(item.name) trailer") } else { app.say("This trailer was taken down", "info.circle") } }
                    .opacity(trailer == nil ? 0.45 : 1)
            }
        }
    }
    @ViewBuilder private var downloadAction: some View {
        if let d = app.downloads[item.id] {
            switch d.state {
            case .done: action("checkmark.circle.fill", "On iPhone") { app.tab = .downloads }
            case .paused: action("pause.circle", "Paused") { app.tab = .downloads }
            case .failed: action("exclamationmark.circle", "Stopped") { app.tab = .downloads }
            default:
                Button { app.tab = .downloads } label: {
                    VStack(spacing: Space.s) {
                        Circle().stroke(.white.opacity(0.2), lineWidth: 3)
                            .overlay { Circle().trim(from: 0, to: max(0.02, d.share)).stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90)) }
                            .frame(width: 24, height: 24)
                        Text("\(Int(d.share * 100))%").font(.system(.caption, weight: .medium)).monospacedDigit()
                    }.foregroundStyle(.white.opacity(0.9)).frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Downloading, \(Int(d.share * 100)) percent")
            }
        } else {
            action("arrow.down.to.line", "Download") {
                let copies = finder.toSave
                if copies.isEmpty { app.say(finder.waiting > 0 ? "Still looking, one moment" : "There's no copy of this one to save", "info.circle") }
                else if copies.count == 1 { app.save(copies[0], item: full, episode: nil) }
                else { choosingCopy = true }
            }
            .opacity(finder.toSave.isEmpty ? 0.45 : 1)
        }
    }
    private func action(_ symbol: String, _ label: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: Space.s) {
                Image(systemName: symbol).font(.system(size: 20, weight: .medium)).contentTransition(.symbolEffect(.replace)).frame(height: 24)
                Text(label).font(.system(.caption, weight: .medium))
            }
            .foregroundStyle(.white.opacity(0.9)).frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }

    // MARK: Text

    private func summary(_ text: String) -> some View {
        Text(text).font(.text).lineSpacing(3).foregroundStyle(.white.opacity(0.82))
            .lineLimit(expanded ? nil : 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Space.edge)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.smooth(duration: 0.3)) { expanded.toggle() } }
            .accessibilityHint("Shows the whole text")
    }

    @ViewBuilder private var people: some View {
        if let d = detail, !(d.cast.isEmpty && d.directors.isEmpty && d.country == nil && d.awards == nil) {
            VStack(alignment: .leading, spacing: Space.m) {
                SectionTitle(text: "About")
                VStack(alignment: .leading, spacing: 12) {
                    line("Cast", d.cast.prefix(6).joined(separator: ", "))
                    line(d.directors.count > 1 ? "Directors" : "Director", d.directors.joined(separator: ", "))
                    line("Writers", d.writers.prefix(4).joined(separator: ", "))
                    line("Country", d.country ?? "")
                    line("Awards", d.awards ?? "")
                }
                .padding(Space.m).frame(maxWidth: .infinity, alignment: .leading).panel()
            }
            .padding(.horizontal, Space.edge)
        }
    }
    @ViewBuilder private func line(_ name: String, _ text: String) -> some View {
        if !text.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                Text(name).font(.detail).foregroundStyle(.soft).frame(width: 72, alignment: .leading)
                Text(text).font(.text).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var moreRow: some View {
        VStack(spacing: Space.m) {
            SectionTitle(text: "More like this").padding(.horizontal, Space.edge)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Space.s) { ForEach(more) { PosterCard(item: $0, from: "more" + item.id) } }.scrollTargetLayout()
            }
            .contentMargins(.horizontal, Space.edge, for: .scrollContent).scrollTargetBehavior(.viewAligned).scrollIndicators(.hidden).scrollClipDisabled()
        }
    }

    // MARK: Episodes

    @ViewBuilder private var episodes: some View {
        if let d = detail, !d.episodes.isEmpty {
            let now = season ?? d.seasons.first ?? 1
            let list = item.isChannel ? Array(d.episodes.prefix(60)) : d.episodes.filter { $0.season == now }.sorted { $0.number < $1.number }
            VStack(spacing: Space.m) {
                HStack {
                    if d.seasons.count > 1 {
                        Menu {
                            Picker("Season", selection: Binding { now } set: { season = $0 }) {
                                ForEach(d.seasons, id: \.self) { Text($0 == 0 ? "Specials" : "Season \($0)").tag($0) }
                            }
                        } label: {
                            HStack(spacing: 6) { Text(now == 0 ? "Specials" : "Season \(now)").font(.section); Image(systemName: "chevron.down").font(.system(size: 14, weight: .bold)).foregroundStyle(.faint) }.foregroundStyle(.white)
                        }
                        Spacer()
                    } else { SectionTitle(text: item.isChannel ? "Videos" : "Episodes") }
                }
                LazyVStack(spacing: Space.m) { ForEach(list) { e in EpisodeRow(item: full, episode: e) { start(e) } } }
            }
            .padding(.horizontal, Space.edge)
        } else if detail == nil { ProgressView().tint(.white).padding(Space.xl) }
        else { Text("There are no episodes listed yet.").font(.text).foregroundStyle(.soft).padding(Space.l) }
    }
}

struct EpisodeRow: View {
    let item: MetaItem
    let episode: Episode
    let open: () -> Void
    @Environment(AppModel.self) private var app
    var body: some View {
        let place = app.library.place(episode.id)
        Button(action: open) {
            HStack(alignment: .top, spacing: 12) {
                Color.clear.frame(width: 136, height: 80)
                    .overlay { RemoteImage(url: episode.thumbnail, pixels: 420) { Color(white: 0.16).overlay { Text("\(episode.number)").font(.section).foregroundStyle(.faint) } } }
                    .overlay(alignment: .bottom) { if let place, place.share > 0, !place.finished { Meter(value: place.share).padding(Space.s) } }
                    .overlay(alignment: .topTrailing) { if place?.finished == true { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).frame(width: 24, height: 24).glass(Circle()).padding(6) } }
                    .rim(12)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.isChannel ? episode.title : "\(episode.number). \(episode.title)").font(.system(.subheadline, weight: .semibold)).foregroundStyle(.white).lineLimit(2)
                    if let d = episode.released { Text(episode.isOut ? d.formatted(date: .abbreviated, time: .omitted) : "Out \(d.formatted(date: .abbreviated, time: .omitted))").font(.system(.caption)).foregroundStyle(.soft) }
                    if let s = episode.summary, !item.isChannel { Text(s).font(.system(.caption)).foregroundStyle(.soft).lineLimit(2) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let d = app.downloads[episode.id] { Image(systemName: d.isDone ? "arrow.down.circle.fill" : "arrow.down.circle.dotted").foregroundStyle(.white).accessibilityLabel(d.isDone ? "On iPhone" : "Downloading") }
            }
            .contentShape(Rectangle())
            .opacity(episode.isOut ? 1 : 0.55)
        }
        .buttonStyle(PressStyle())
        .disabled(!episode.isOut)
        .contextMenu {
            let seen = place?.finished == true
            Button(seen ? "Mark as not watched" : "Mark as watched", systemImage: seen ? "eye.slash" : "eye") { app.library.mark(item, episode, watched: !seen) }
        }
    }
}

struct EpisodeSheet: View {
    let item: MetaItem
    let episode: Episode
    let episodes: [Episode]
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var finder = SourceFinder()
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                VStack(alignment: .leading, spacing: Space.half) {
                    Text(episode.title).font(.system(.title2, weight: .bold)).foregroundStyle(.white)
                    Text("\(item.name), \(episode.tag)").font(.text).foregroundStyle(.soft)
                }
                if let s = episode.summary { Text(s).font(.text).lineSpacing(3).foregroundStyle(.white.opacity(0.82)) }
                if let d = app.downloads[episode.id], d.isDone {
                    Button { dismiss(); app.play(d, episodes: episodes) } label: { Label("Watch from iPhone", systemImage: "play.fill") }.buttonStyle(MainButton(wide: true))
                }
                Ways(item: item, episode: episode, episodes: episodes, finder: finder) { dismiss() }
            }
            .padding(Space.l)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground { Backdrop(mood: .platinum) }
        .task {
            await finder.find(type: item.type, id: episode.id, in: app.addons)
            if app.downloads[episode.id]?.isDone != true { app.warm.prepare(finder.best(app.settings.quality)) }
        }
    }
}

// MARK: - Ways to watch

struct Ways: View {
    let item: MetaItem
    let episode: Episode?
    var episodes: [Episode] = []
    let finder: SourceFinder
    var leave: () -> Void = {}
    @Environment(AppModel.self) private var app
    @State private var all = false

    var body: some View {
        let plays = finder.toPlay.sorted { ($0.mayNotPlay ? 0 : 1, $0.quality ?? 0) > ($1.mayNotPlay ? 0 : 1, $1.quality ?? 0) }
        VStack(spacing: Space.s) {
            ForEach(all ? plays : Array(plays.prefix(6))) { SourceRow(s: $0, item: item, episode: episode) { s in leave(); app.play(s, item: item, episode: episode, episodes: episodes) } }
            if plays.count > 6 && !all { Button("Show all \(plays.count)") { withAnimation { all = true } }.buttonStyle(.bordered).buttonBorderShape(.capsule) }
            if !finder.services.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(finder.services.prefix(8).enumerated()), id: \.element.id) { i, s in
                        if i > 0 { Divider().overlay(Color.white.opacity(0.1)) }
                        Button { app.play(s, item: item, episode: episode) } label: {
                            HStack(spacing: Space.m) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(s.title).font(.row).foregroundStyle(.white)
                                    if let n = s.note { Text(n).font(.detail).foregroundStyle(.soft) }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                Image(systemName: "arrow.up.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(.faint)
                            }
                            .frame(minHeight: 56).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityHint("Opens the service")
                    }
                    if let u = justWatch {
                        Divider().overlay(Color.white.opacity(0.1))
                        Link(destination: u) {
                            HStack(spacing: Space.m) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Services in \(country)").font(.row).foregroundStyle(.white)
                                    Text("Look it up on JustWatch").font(.detail).foregroundStyle(.soft)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                Image(systemName: "arrow.up.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(.faint)
                            }
                            .frame(minHeight: 56).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Space.m).panel()
            }
            if finder.waiting > 0 {
                HStack(spacing: 12) { ProgressView().tint(.white); Text("Asking your add-ons").font(.text).foregroundStyle(.soft); Spacer() }.padding(Space.m).panel()
            } else if finder.all.isEmpty && !finder.asked.isEmpty { none }
        }
    }

    private var none: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("None of your add-ons has this one yet.").font(.row).foregroundStyle(.white)
            Text("JustWatch lists the streaming services that show it where you live.").font(.detail).foregroundStyle(.soft)
            if let u = justWatch { Link(destination: u) { Label("Look it up on JustWatch", systemImage: "arrow.up.right") }.font(.system(.subheadline, weight: .semibold)).buttonStyle(.bordered).buttonBorderShape(.capsule) }
        }
        .padding(Space.m).frame(maxWidth: .infinity, alignment: .leading).panel()
    }
    private var country: String {
        let code = Locale.current.region?.identifier ?? "US"
        return Locale.current.localizedString(forRegionCode: code) ?? code
    }
    private var justWatch: URL? {
        let place = (Locale.current.region?.identifier ?? "US").lowercased()
        return URL(string: "https://www.justwatch.com/\(place)/search?q=\(AddonClient.escape(item.name))")
    }
}

struct SourceRow: View {
    let s: StreamItem
    let item: MetaItem
    let episode: Episode?
    let play: (StreamItem) -> Void
    @Environment(AppModel.self) private var app
    var body: some View {
        let id = episode?.id ?? item.id
        HStack(spacing: 12) {
            Button { play(s) } label: {
                HStack(spacing: Space.m) {
                    Text(s.qualityLabel ?? "Video").font(.system(.footnote, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 56, height: 40).background(.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.title).font(.row).foregroundStyle(.white).lineLimit(1)
                        Text([s.bytes.map(MediaText.size), s.note ?? s.addon].compactMap { $0 }.joined(separator: ", ")).font(.detail).foregroundStyle(.soft).lineLimit(2)
                        if s.mayNotPlay { Text("This file type may not open on iPhone").font(.system(.caption)).foregroundStyle(.soft) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if s.canSave && app.downloads[id] == nil {
                GlassCircle(symbol: "arrow.down.to.line", label: "Download", size: 44) { app.save(s, item: item, episode: episode) }
            }
        }
        .padding(Space.m)
        .panel()
    }
}
