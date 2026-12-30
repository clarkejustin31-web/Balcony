import SwiftUI

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

extension View {
    @ViewBuilder
    func zoomSource(_ id: String, _ space: Namespace.ID?) -> some View {
        if let space { matchedTransitionSource(id: id, in: space) } else { self }
    }
    /// The look every settings-like list shares.
    func platinumList() -> some View {
        scrollContentBackground(.hidden)
            .listStyle(.insetGrouped)
            .background { Backdrop(mood: .platinum) }
            .toolbarBackground(.hidden, for: .navigationBar)
    }
    func glassRows() -> some View {
        listRowBackground(Color.white.opacity(0.10)).listRowSeparatorTint(.white.opacity(0.12))
    }
}

struct SectionTitle: View {
    let text: String
    var open: (() -> Void)? = nil
    var body: some View {
        Group {
            if let open {
                Button(action: open) {
                    HStack(spacing: Space.half) {
                        Text(text).font(.section)
                        Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).foregroundStyle(.faint)
                    }
                    .frame(minHeight: 24)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows all")
            } else {
                Text(text).font(.section)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Year, length, rating, genres: one quiet line under a title.
struct Facts: View {
    let item: MetaItem
    var genres = 2
    var body: some View {
        HStack(spacing: 12) {
            if let y = item.year { Text(y) }
            if let l = item.length { Text(l) }
            if let r = item.rating {
                HStack(spacing: 3) { Image(systemName: "star.fill").imageScale(.small); Text(r) }
                    .accessibilityElement(children: .ignore).accessibilityLabel("Rated \(r) out of 10")
            }
            if !item.genres.isEmpty { Text(item.genres.prefix(genres).joined(separator: ", ")).lineLimit(1) }
        }
        .font(.system(.footnote, weight: .medium))
        .foregroundStyle(.white.opacity(0.86))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

/// The film's own title art, or its name in large type when there is none.
struct TitleArt: View {
    let item: MetaItem
    var height: CGFloat = 96
    var body: some View {
        RemoteImage(url: item.logo, pixels: 800, fit: .fit) { name }
            .frame(maxWidth: 288, minHeight: 48, maxHeight: height, alignment: .bottom)
            .shadow(color: .black.opacity(0.45), radius: 12, y: 2)
            .accessibilityElement()
            .accessibilityLabel(item.name)
            .accessibilityAddTraits(.isHeader)
    }
    private var name: some View {
        Text(item.name)
            .font(.hero)
            .tracking(-1.2)
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            .lineLimit(2)
            .minimumScaleFactor(0.55)
    }
}

// MARK: - Posters

struct PosterCard: View {
    let item: MetaItem
    let from: String
    var width: CGFloat? = 112
    var rank: Int? = nil
    @Environment(AppModel.self) private var app
    @Environment(\.zoomSpace) private var space

    var body: some View {
        Button { app.open(.title(item, from: from)) } label: {
            VStack(alignment: .leading, spacing: Space.s) {
                art
                if app.settings.posterNames || item.square {
                    Text(item.name).font(.detail).foregroundStyle(.soft).lineLimit(1)
                }
            }
            .frame(width: width)
        }
        .buttonStyle(PressStyle())
        .contextMenu { TitleMenu(item: item) }
        .accessibilityLabel([rank.map { "Number \($0)" }, item.name, item.year].compactMap { $0 }.joined(separator: ", "))
    }

    private var art: some View {
        Color.clear
            .aspectRatio(item.square ? 1 : 2 / 3, contentMode: .fit)
            .overlay {
                RemoteImage(url: item.poster, pixels: 540) {
                    LinearGradient(colors: [Color(white: 0.28), Color(white: 0.1)], startPoint: .top, endPoint: .bottom)
                        .overlay { Text(item.name).font(.detail.weight(.semibold)).multilineTextAlignment(.center).foregroundStyle(.white).padding(Space.s) }
                }
            }
            .overlay(alignment: .topLeading) {
                if let rank {
                    Text("\(rank)")
                        .font(.system(size: 40, weight: .heavy))
                        .tracking(-2)
                        .foregroundStyle(LinearGradient(colors: [.white, .white.opacity(0.55)], startPoint: .top, endPoint: .bottom))
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, Space.m)
                        .background { LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom) }
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if let mark {
                    Image(systemName: mark).font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 24, height: 24).glass(Circle()).padding(6)
                }
            }
            .rim(item.square ? 56 : Radius.card)
            .zoomSource(from + item.id, space)
    }
    private var mark: String? {
        if app.downloads[item.id]?.isDone == true { return "arrow.down" }
        return app.library.watched(item.id) ? "checkmark" : nil
    }
}

struct TitleMenu: View {
    let item: MetaItem
    @Environment(AppModel.self) private var app
    var body: some View {
        let saved = app.library.has(item)
        Button(saved ? "Remove from Library" : "Save to Library", systemImage: saved ? "minus.circle" : "plus.circle") { app.toggleSaved(item) }
        if !item.isSeries && !item.isChannel {
            let seen = app.library.watched(item.id)
            Button(seen ? "Mark as not watched" : "Mark as watched", systemImage: seen ? "eye.slash" : "eye") { app.library.mark(item, nil, watched: !seen) }
        }
        if item.id.hasPrefix("tt"), let u = URL(string: "https://www.imdb.com/title/\(item.id)/") { ShareLink("Share", item: u) }
    }
}

/// A row of posters that fetches its own list when it scrolls into view.
struct PosterRow: View {
    let ref: ListRef
    var ranked = false
    @Environment(AppModel.self) private var app
    @State private var items: [MetaItem] = []
    @State private var problem: String?
    @State private var tries = 0

    var body: some View {
        VStack(spacing: Space.m) {
            SectionTitle(text: ranked ? "Top 10 \(ListRef.plural(ref.type))" : ref.title) { app.open(.list(ref)) }.padding(.horizontal, Space.edge)
            if let problem, items.isEmpty {
                HStack(spacing: Space.m) {
                    Text(problem).font(.detail).foregroundStyle(.soft).frame(maxWidth: .infinity, alignment: .leading)
                    Button("Try again") { self.problem = nil; tries += 1 }.font(.detail.weight(.semibold)).buttonStyle(.bordered).buttonBorderShape(.capsule)
                }
                .padding(Space.m).panel(Radius.card).padding(.horizontal, Space.edge)
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: Space.s) {
                        if items.isEmpty {
                            ForEach(0..<5, id: \.self) { _ in
                                RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(.white.opacity(0.07)).frame(width: 112, height: 168)
                            }
                        }
                        ForEach(Array((ranked ? Array(items.prefix(10)) : items).enumerated()), id: \.element.id) { i, item in
                            PosterCard(item: item, from: ref.id, rank: ranked ? i + 1 : nil)
                        }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, Space.edge, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
            }
        }
        .task(id: "\(ref.id)\(tries)") {
            guard items.isEmpty else { return }
            do { items = try await app.addons.items(ref); if items.isEmpty { problem = "\(ref.addon) has nothing in this list right now." } }
            catch is CancellationError {}
            catch { problem = "\(ref.addon): \(error.localizedDescription)" }
        }
    }
}

struct WideCard: View {
    let w: Watching
    @Environment(AppModel.self) private var app
    @State private var opening = false
    var body: some View {
        Button {
            guard !opening else { return }
            opening = true
            Task { await app.resume(w); opening = false }
        } label: {
            Color.clear
                .frame(width: 256, height: 144)
                .overlay {
                    RemoteImage(url: w.episode?.thumbnail ?? w.item.background ?? w.item.poster, pixels: 800) {
                        LinearGradient(colors: [Color(white: 0.3), Color(white: 0.1)], startPoint: .top, endPoint: .bottom)
                            .overlay { Image(systemName: "film").font(.title).foregroundStyle(.faint) }
                    }
                }
                .overlay(alignment: .bottom) {
                    HStack(spacing: Space.s) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(w.item.name).font(.system(.subheadline, weight: .semibold)).lineLimit(1)
                            Text(w.left).font(.system(.caption)).foregroundStyle(.white.opacity(0.78)).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        ZStack {
                            if opening { ProgressView().controlSize(.small).tint(.white) } else { Image(systemName: "play.fill").font(.system(size: 14)) }
                        }
                        .frame(width: 32, height: 32).background(.white.opacity(0.2), in: Circle())
                    }
                    .foregroundStyle(.white)
                    .padding(.leading, 12).padding(.trailing, Space.s)
                    .frame(height: 48)
                    .glass(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                    .padding(Space.s)
                    .padding(.bottom, 2)
                }
                .overlay(alignment: .bottom) {
                    if w.share > 0 {
                        GeometryReader { g in
                            Rectangle().fill(.white.opacity(0.25)).overlay(alignment: .leading) { Rectangle().fill(.white).frame(width: g.size.width * w.share) }
                        }.frame(height: 4)
                    }
                }
                .rim()
        }
        .buttonStyle(PressStyle())
        .contextMenu {
            if w.item.type != "file" { Button("Open page", systemImage: "info.circle") { app.open(.title(w.item, from: "continue")) } }
            Button("Mark as watched", systemImage: "eye") { app.library.mark(w.item, w.episode, watched: true) }
            Button("Remove from this row", systemImage: "xmark", role: .destructive) { withAnimation { app.library.forget(w) } }
        }
        .accessibilityLabel("\(w.item.name), \(w.left)")
    }
}

// MARK: - Grid that keeps loading

struct PosterGrid: View {
    let ref: ListRef
    var genre: String? = nil
    var search: String? = nil
    @Environment(AppModel.self) private var app
    @State private var items: [MetaItem] = []
    @State private var problem: String?
    @State private var busy = false
    @State private var ended = false
    private var key: String { "\(ref.id)|\(genre ?? "")|\(search ?? "")" }

    static let columns = [GridItem(.adaptive(minimum: 104, maximum: 160), spacing: Space.s, alignment: .top)]

    var body: some View {
        VStack(spacing: Space.l) {
            LazyVGrid(columns: Self.columns, spacing: Space.s) {
                ForEach(items) { item in
                    PosterCard(item: item, from: "grid" + ref.id, width: nil)
                        .onAppear { if item.id == items.suffix(9).first?.id { Task { await more() } } }
                }
                if items.isEmpty && problem == nil && !ended {
                    ForEach(0..<12, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(.white.opacity(0.07)).aspectRatio(2 / 3, contentMode: .fit)
                    }
                }
            }
            if let problem {
                VStack(spacing: Space.m) {
                    Text(problem).font(.text).foregroundStyle(.soft).multilineTextAlignment(.center)
                    Button("Try again") { self.problem = nil; ended = false; Task { await more() } }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                }
                .padding(.vertical, Space.l)
            } else if busy && !items.isEmpty {
                ProgressView().tint(.white)
            } else if ended && items.isEmpty {
                Text("Nothing in this list matches.").font(.text).foregroundStyle(.soft).padding(.vertical, Space.xl)
            }
        }
        .padding(.horizontal, Space.edge)
        .task(id: key) { items = []; ended = false; problem = nil; busy = false; await more() }
    }

    private func more() async {
        guard !busy, !ended else { return }
        if !items.isEmpty && !ref.takes("skip") { ended = true; return }
        busy = true
        defer { busy = false }
        let mine = key
        do {
            let got = try await app.addons.items(ref, genre: genre, skip: items.count, search: search)
            guard mine == key, !Task.isCancelled else { return }
            let have = Set(items.map(\.id)), fresh = got.filter { !have.contains($0.id) }
            items += fresh
            if fresh.isEmpty { ended = true }
        } catch is CancellationError {
        } catch { problem = error.localizedDescription }
    }
}

struct BlankNote: View {
    let symbol: String
    let title: String
    let text: String
    var action: (String, () -> Void)? = nil
    var body: some View {
        VStack(spacing: Space.m) {
            Image(systemName: symbol).font(.system(size: 32, weight: .medium)).foregroundStyle(.white)
                .frame(width: 80, height: 80).glass(Circle())
            VStack(spacing: Space.s) {
                Text(title).font(.section).foregroundStyle(.white)
                Text(text).font(.text).foregroundStyle(.soft).multilineTextAlignment(.center)
            }
            if let action { Button(action.0, action: action.1).buttonStyle(MainButton()).padding(.top, Space.s) }
        }
        .padding(.horizontal, Space.xl)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }
}

struct Face: View {
    let profile: Profile
    var size: CGFloat = 40
    var body: some View {
        Image(systemName: profile.symbol)
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(Color(white: 0.09))
            .frame(width: size, height: size)
            .background {
                Circle().fill(LinearGradient(colors: [Color(white: 0.97), Color(red: 0.58, green: 0.61, blue: 0.65)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay { Circle().strokeBorder(.white.opacity(0.7), lineWidth: 0.8) }
            }
            .accessibilityHidden(true)
    }
}
