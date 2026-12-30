import SwiftUI

// MARK: - Discover

struct DiscoverScreen: View {
    @Environment(AppModel.self) private var app
    @State private var type = "movie"
    @State private var picked: String?
    @State private var genre: String?

    private var types: [String] {
        var seen = Set<String>()
        return app.addons.browsable.map(\.type).filter { seen.insert($0).inserted }
    }
    private var lists: [ListRef] { app.addons.browsable.filter { $0.type == type } }
    private var ref: ListRef? { lists.first { $0.id == picked } ?? lists.first }

    var body: some View {
        ScrollView {
            VStack(spacing: Space.m) {
                if types.count > 1 {
                    Picker("Kind", selection: $type) { ForEach(types, id: \.self) { Text(ListRef.plural($0).capitalizedFirst).tag($0) } }
                        .pickerStyle(.segmented).padding(.horizontal, Space.edge)
                }
                if let ref {
                    ScrollView(.horizontal) {
                        HStack(spacing: Space.s) {
                            Menu {
                                Picker("List", selection: Binding { ref.id } set: { picked = $0; genre = nil }) { ForEach(lists) { Text($0.title).tag($0.id) } }
                            } label: { Chip(text: ref.title, symbol: "chevron.down", on: true) }
                            ForEach(ref.genres, id: \.self) { g in
                                let on = (genre ?? ref.preset.last) == g
                                Button { withAnimation(.smooth(duration: 0.2)) { genre = on ? nil : g } } label: { Chip(text: g, on: on) }.buttonStyle(PressStyle())
                                    .accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }
                    }
                    .contentMargins(.horizontal, Space.edge, for: .scrollContent).scrollIndicators(.hidden).scrollClipDisabled()
                    PosterGrid(ref: ref, genre: genre)
                } else {
                    BlankNote(symbol: "puzzlepiece.extension.fill", title: "Nothing to browse", text: "Switch on an add-on that has lists.", action: ("Open Add-ons", { app.open(.addons) }))
                }
            }
            .padding(.vertical, Space.s)
        }
        .scrollIndicators(.hidden)
        .background { Backdrop() }
        .navigationTitle("Discover")
        .toolbarBackground(.hidden, for: .navigationBar)
        .onChange(of: type) { picked = nil; genre = nil }
    }
}

struct Chip: View {
    let text: String
    var symbol: String? = nil
    var on = false
    var body: some View {
        HStack(spacing: 6) {
            Text(text)
            if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .bold)) }
        }
        .font(.system(.footnote, weight: .semibold))
        .foregroundStyle(on ? AnyShapeStyle(Color.ink) : AnyShapeStyle(Color.white))
        .padding(.horizontal, Space.m).frame(minHeight: 40)
        .background { if on { Capsule().fill(.white) } else { Capsule().fill(.white.opacity(0.12)).overlay { Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.7) } } }
        .contentShape(Capsule())
    }
}

extension String { var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }

// MARK: - One list

struct ListScreen: View {
    let ref: ListRef
    @Environment(AppModel.self) private var app
    @State private var shown: ListRef?
    @State private var genre: String?
    private var now: ListRef { shown ?? ref }
    private var family: [ListRef] { app.addons.browsable.filter { $0.base == ref.base && $0.name == ref.name && $0.name != nil && ref.list != "top" } }

    var body: some View {
        ScrollView {
            VStack(spacing: Space.m) {
                if family.count > 1 {
                    Picker("Kind", selection: Binding { now } set: { shown = $0; genre = nil }) { ForEach(family) { Text(ListRef.plural($0.type).capitalizedFirst).tag($0) } }
                        .pickerStyle(.segmented).padding(.horizontal, Space.edge)
                }
                PosterGrid(ref: now, genre: genre)
            }
            .padding(.vertical, Space.s)
        }
        .scrollIndicators(.hidden)
        .background { Backdrop() }
        .navigationTitle(family.count > 1 ? (ref.name ?? ref.title).split(separator: " ").joined(separator: " ") : now.title)
        .navigationBarTitleDisplayMode(.large)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            if !now.genres.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Filter", selection: $genre) {
                            if now.preset.isEmpty { Text("All").tag(String?.none) }
                            ForEach(now.genres, id: \.self) { Text($0).tag(String?.some($0)) }
                        }
                    } label: { Label(genre ?? "Filter", systemImage: "line.3.horizontal.decrease") }
                }
            }
        }
    }
}

// MARK: - Search

struct SearchScreen: View {
    @Environment(AppModel.self) private var app
    @State private var text = ""
    @State private var asked = ""
    @State private var groups: [(ref: ListRef, items: [MetaItem])] = []
    @State private var busy = false
    @State private var failed: String?
    private var link: URL? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard t.hasPrefix("http://") || t.hasPrefix("https://") || t.hasPrefix("stremio://") else { return nil }
        return URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Space.xl) {
                if let link { LinkPanel(link: link, text: text) { text = "" } }
                else if asked.isEmpty { idle }
                else if groups.isEmpty && busy { ProgressView().controlSize(.large).tint(.white).padding(.top, 96) }
                else if groups.isEmpty { BlankNote(symbol: "magnifyingglass", title: "No match for “\(asked)”", text: failed ?? "Check the spelling, or try the original title.") }
                else { results }
            }
            .padding(.vertical, Space.m)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .background { Backdrop() }
        .navigationTitle("Search")
        .toolbarBackground(.hidden, for: .navigationBar)
        .searchable(text: $text, prompt: "Movies, series or a link")
        .autocorrectionDisabled()
        .onSubmit(of: .search) { app.settings.remember(text) }
        .task(id: text) {
            let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard link == nil, q.count > 1 else { asked = ""; groups = []; busy = false; return }
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled { await search(q) }
        }
    }

    private func search(_ q: String) async {
        busy = true; asked = q; failed = nil
        var found: [(ListRef, [MetaItem])] = [], errors = 0
        let refs = app.addons.on.flatMap { app.addons.lists(of: $0) }.filter { $0.takes("search") }
        await withTaskGroup(of: (Int, [MetaItem]?).self) { group in
            for (i, r) in refs.enumerated() { group.addTask { (i, try? await AddonClient.catalog(r.base, type: r.type, id: r.list, extra: [("search", q)])) } }
            var got: [Int: [MetaItem]] = [:]
            for await (i, items) in group {
                guard !Task.isCancelled, asked == q else { return }
                if let items { if !items.isEmpty { got[i] = items } } else { errors += 1 }
                found = got.keys.sorted().map { (refs[$0], got[$0]!) }
                withAnimation(.easeOut(duration: 0.2)) { groups = found.map { (ref: $0.0, items: $0.1) } }
            }
        }
        guard asked == q, !Task.isCancelled else { return }
        busy = false
        if found.isEmpty { groups = []; if errors > 0 && errors == refs.count { failed = "The add-ons didn't answer. Check your connection and try again." } }
    }

    private var results: some View {
        ForEach(groups, id: \.ref.id) { g in
            VStack(spacing: Space.m) {
                SectionTitle(text: g.ref.name == nil || g.ref.name == "Popular" ? ListRef.plural(g.ref.type).capitalizedFirst : g.ref.title).padding(.horizontal, Space.edge)
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: Space.s) { ForEach(g.items) { PosterCard(item: $0, from: "find" + g.ref.id) } }.scrollTargetLayout()
                }
                .contentMargins(.horizontal, Space.edge, for: .scrollContent).scrollTargetBehavior(.viewAligned).scrollIndicators(.hidden).scrollClipDisabled()
            }
        }
        .simultaneousGesture(TapGesture().onEnded { app.settings.remember(asked) })
    }

    @ViewBuilder private var idle: some View {
        if !app.settings.recentSearches.isEmpty {
            VStack(spacing: Space.s) {
                HStack {
                    SectionTitle(text: "Recent")
                    Button("Clear") { withAnimation { app.settings.recentSearches = [] } }.font(.text).foregroundStyle(.soft)
                }
                VStack(spacing: 0) {
                    ForEach(Array(app.settings.recentSearches.enumerated()), id: \.element) { i, s in
                        if i > 0 { Divider().overlay(Color.white.opacity(0.1)) }
                        Button { text = s } label: {
                            HStack(spacing: Space.m) { Image(systemName: "clock").foregroundStyle(.soft); Text(s).foregroundStyle(.white); Spacer() }
                                .font(.row).frame(minHeight: 48).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Space.m).panel()
            }
            .padding(.horizontal, Space.edge)
        }
        if let ref = app.addons.browsable.first(where: { $0.type == "movie" && $0.genres.count > 5 && $0.preset.isEmpty }) {
            VStack(spacing: Space.m) {
                SectionTitle(text: "Browse")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.s), GridItem(.flexible())], spacing: Space.s) {
                    ForEach(ref.genres, id: \.self) { g in
                        Button { app.open(.genre(ref, name: g)) } label: {
                            Text(g).font(.system(.headline)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 64, alignment: .leading).padding(.horizontal, Space.m).panel(Radius.card)
                                .contentShape(Rectangle())
                        }.buttonStyle(PressStyle())
                    }
                }
            }
            .padding(.horizontal, Space.edge)
        }
    }
}

struct GenreScreen: View {
    let ref: ListRef
    let genre: String
    var body: some View {
        ScrollView { PosterGrid(ref: ref, genre: genre).padding(.vertical, Space.s) }
            .scrollIndicators(.hidden).background { Backdrop() }.navigationTitle(genre).toolbarBackground(.hidden, for: .navigationBar)
    }
}

/// What to do with a link typed into search: an add-on to add, or a video to play or save.
private struct LinkPanel: View {
    let link: URL
    let text: String
    let done: () -> Void
    @Environment(AppModel.self) private var app
    var body: some View {
        let isAddon = text.lowercased().contains("manifest.json") || text.lowercased().hasPrefix("stremio://")
        VStack(alignment: .leading, spacing: Space.m) {
            Text(isAddon ? "This is an add-on link" : "This is a video link").font(.section).foregroundStyle(.white)
            Text(link.absoluteString).font(.detail).foregroundStyle(.soft).lineLimit(3)
            if isAddon { AddonFinder(link: text, done: done) } else {
                HStack(spacing: Space.s) {
                    Button { app.play(link: link) } label: { Label("Play", systemImage: "play.fill") }.buttonStyle(MainButton(wide: true))
                    GlassCircle(symbol: "arrow.down.to.line", label: "Download", size: 56) {
                        let name = link.deletingPathExtension().lastPathComponent.removingPercentEncoding ?? "Video"
                        let s = StreamItem(id: link.absoluteString, kind: .file(link), title: name, note: nil, quality: MediaText.quality(in: name), bytes: nil, addon: "Link", headers: [:], subtitles: [])
                        app.save(s, item: MetaItem(id: "link:\(link.absoluteString)", type: "file", name: name.isEmpty ? "Video" : name), episode: nil)
                    }
                }
            }
        }
        .padding(Space.m).frame(maxWidth: .infinity, alignment: .leading).panel().padding(.horizontal, Space.edge)
    }
}
