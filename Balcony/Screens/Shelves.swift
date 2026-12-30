import SwiftUI
import UniformTypeIdentifiers

// MARK: - Library

struct LibraryScreen: View {
    @Environment(AppModel.self) private var app
    @State private var type: String?
    @State private var order = Order.added

    enum Order: String, CaseIterable, Identifiable { case added = "Newest first", name = "A to Z", rating = "Highest rated"; var id: Self { self } }

    private var types: [String] {
        var seen = Set<String>()
        return app.library.saved.map(\.item.type).filter { seen.insert($0).inserted }
    }
    private var items: [MetaItem] {
        let all = app.library.saved.filter { type == nil || $0.item.type == type }
        switch order {
        case .added: return all.map(\.item)
        case .name: return all.map(\.item).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .rating: return all.map(\.item).sorted { (Double($0.rating ?? "") ?? 0) > (Double($1.rating ?? "") ?? 0) }
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Space.l) {
                HStack(spacing: Space.s) {
                    door("calendar", "Calendar", .calendar)
                    door("clock.arrow.circlepath", "History", .history)
                }
                .padding(.horizontal, Space.edge)
                if app.library.saved.isEmpty {
                    BlankNote(symbol: "rectangle.stack.badge.plus", title: "Your library is empty", text: "Tap Save on any movie or series and it waits for you here.", action: ("Find something", { app.tab = .discover }))
                } else {
                    if types.count > 1 {
                        ScrollView(.horizontal) {
                            HStack(spacing: Space.s) {
                                Button { withAnimation { type = nil } } label: { Chip(text: "All", on: type == nil) }.buttonStyle(PressStyle())
                                ForEach(types, id: \.self) { t in Button { withAnimation { type = t } } label: { Chip(text: ListRef.plural(t).capitalizedFirst, on: type == t) }.buttonStyle(PressStyle()) }
                            }
                        }
                        .contentMargins(.horizontal, Space.edge, for: .scrollContent).scrollIndicators(.hidden)
                    }
                    LazyVGrid(columns: PosterGrid.columns, spacing: Space.s) { ForEach(items) { PosterCard(item: $0, from: "library", width: nil) } }.padding(.horizontal, Space.edge)
                }
            }
            .padding(.vertical, Space.s)
        }
        .scrollIndicators(.hidden)
        .background { Backdrop() }
        .navigationTitle("Library")
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            if app.library.saved.count > 1 {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu { Picker("Order", selection: $order) { ForEach(Order.allCases) { Text($0.rawValue).tag($0) } } } label: { Image(systemName: "arrow.up.arrow.down") }.accessibilityLabel("Order")
                }
            }
        }
    }
    private func door(_ symbol: String, _ name: String, _ route: Route) -> some View {
        Button { app.open(route) } label: {
            Label(name, systemImage: symbol).font(.action).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 56).contentShape(Rectangle()).glass(RoundedRectangle(cornerRadius: Radius.card, style: .continuous), touch: true)
        }.buttonStyle(PressStyle())
    }
}

// MARK: - Calendar

struct CalendarScreen: View {
    @Environment(AppModel.self) private var app
    @State private var month = Calendar.current.dateInterval(of: .month, for: Date())!.start
    @State private var day = Calendar.current.startOfDay(for: Date())
    @State private var shows: [Date: [Showing]] = [:]
    @State private var loading = true

    struct Showing: Identifiable, Hashable { let item: MetaItem; let episode: Episode; var id: String { episode.id } }
    private let cal = Calendar.current

    private var series: [MetaItem] {
        var seen = Set<String>()
        return (app.library.saved.map(\.item) + app.library.toContinue.map(\.item)).filter { $0.isSeries && seen.insert($0.id).inserted }
    }
    private var days: [Date?] {
        let count = cal.range(of: .day, in: .month, for: month)?.count ?? 30
        let lead = (cal.component(.weekday, from: month) - cal.firstWeekday + 7) % 7
        return Array(repeating: nil, count: lead) + (0..<count).map { cal.date(byAdding: .day, value: $0, to: month) }
    }
    private var names: [String] { let s = cal.veryShortStandaloneWeekdaySymbols, f = cal.firstWeekday - 1; return Array(s[f...] + s[..<f]) }

    var body: some View {
        ScrollView {
            VStack(spacing: Space.l) {
                VStack(spacing: Space.m) {
                    HStack {
                        GlassCircle(symbol: "chevron.left", label: "Month before", size: 44) { step(-1) }
                        Text(month.formatted(.dateTime.month(.wide).year())).font(.section).foregroundStyle(.white).frame(maxWidth: .infinity)
                        GlassCircle(symbol: "chevron.right", label: "Next month", size: 44) { step(1) }
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: Space.half) {
                        ForEach(Array(names.enumerated()), id: \.offset) { _, n in Text(n).font(.tiny).foregroundStyle(.soft).frame(height: 24) }
                        ForEach(Array(days.enumerated()), id: \.offset) { _, d in if let d { cell(d) } else { Color.clear.frame(height: 44) } }
                    }
                }
                .padding(Space.m).panel()
                agenda
            }
            .padding(.horizontal, Space.edge).padding(.vertical, Space.s)
        }
        .scrollIndicators(.hidden)
        .background { Backdrop(mood: .platinum) }
        .navigationTitle("Calendar")
        .toolbarBackground(.hidden, for: .navigationBar)
        .task { await load() }
    }

    private func step(_ n: Int) { withAnimation(.smooth(duration: 0.25)) { month = cal.date(byAdding: .month, value: n, to: month) ?? month; day = month } }

    private func cell(_ d: Date) -> some View {
        let on = cal.isDate(d, inSameDayAs: day), today = cal.isDateInToday(d), dotted = !(shows[d] ?? []).isEmpty
        return Button { withAnimation(.smooth(duration: 0.2)) { day = d } } label: {
            Text("\(cal.component(.day, from: d))").font(.system(.subheadline, weight: today || on ? .bold : .medium)).monospacedDigit()
                .frame(width: 44, height: 44)
                .overlay(alignment: .bottom) { Circle().frame(width: 5, height: 5).opacity(dotted ? 1 : 0).padding(.bottom, 5) }
                .foregroundStyle(on ? AnyShapeStyle(Color.ink) : AnyShapeStyle(Color.white.opacity(today ? 1 : 0.8)))
            .background { if on { Circle().fill(.white) } else if today { Circle().strokeBorder(.white.opacity(0.5), lineWidth: 1) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(d.formatted(date: .long, time: .omitted) + (dotted ? ", new episodes" : ""))
    }

    @ViewBuilder private var agenda: some View {
        let list = shows[day] ?? []
        VStack(spacing: Space.m) {
            SectionTitle(text: cal.isDateInToday(day) ? "Today" : day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
            if series.isEmpty {
                note("Save a series to your library and its new episodes show up here.")
            } else if loading { ProgressView().tint(.white).padding(Space.l) }
            else if list.isEmpty { note("No new episodes on this day.") }
            else {
                ForEach(list) { s in
                    Button { app.open(.title(s.item, from: "calendar")) } label: {
                        HStack(spacing: 12) {
                            RemoteImage(url: s.item.poster, pixels: 240).frame(width: 48, height: 72).rim(10)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(s.item.name).font(.row).foregroundStyle(.white)
                                Text("\(s.episode.tag), \(s.episode.title)").font(.detail).foregroundStyle(.soft).lineLimit(2)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }.padding(Space.s).panel(Radius.card)
                    }.buttonStyle(PressStyle())
                }
            }
        }
    }
    private func note(_ t: String) -> some View { Text(t).font(.text).foregroundStyle(.soft).padding(Space.m).frame(maxWidth: .infinity, alignment: .leading).panel(Radius.card) }

    private func load() async {
        var out: [Date: [Showing]] = [:]
        for item in series.prefix(40) {
            let d = await app.addons.detail(item)
            for e in d.episodes { if let r = e.released { out[cal.startOfDay(for: r), default: []].append(Showing(item: d.item, episode: e)) } }
            shows = out
        }
        loading = false
    }
}

// MARK: - History

struct HistoryScreen: View {
    @Environment(AppModel.self) private var app
    @State private var asking = false
    var body: some View {
        List {
            ForEach(app.library.history) { w in
                Button { Task { await app.resume(w) } } label: {
                    HStack(spacing: 12) {
                        RemoteImage(url: w.item.poster, pixels: 240) { Color(white: 0.16).overlay { Image(systemName: "film").foregroundStyle(.faint) } }.frame(width: 48, height: 72).rim(10)
                        VStack(alignment: .leading, spacing: Space.half) {
                            Text(w.item.name).font(.row).foregroundStyle(.white).lineLimit(1)
                            HStack {
                                Text(w.finished ? [w.episode?.tag, "Watched"].compactMap { $0 }.joined(separator: ", ") : w.left).font(.detail).foregroundStyle(.soft).lineLimit(1)
                                Spacer(minLength: Space.s)
                                Text(w.updated.formatted(.relative(presentation: .named))).font(.system(.caption)).foregroundStyle(.faint).lineLimit(1)
                            }
                            if !w.finished { Meter(value: w.share).padding(.top, 2) }
                        }
                    }
                }
                .swipeActions { Button("Remove", role: .destructive) { app.library.mark(w.item, w.episode, watched: false) } }
            }
            .glassRows()
        }
        .overlay { if app.library.history.isEmpty { BlankNote(symbol: "clock", title: "Nothing watched yet", text: "Everything you play shows up here, with your place in it.") } }
        .platinumList()
        .navigationTitle("History")
        .toolbar { if !app.library.history.isEmpty { ToolbarItem(placement: .topBarTrailing) { Button("Clear") { asking = true } } } }
        .confirmationDialog("Clear your history?", isPresented: $asking, titleVisibility: .visible) {
            Button("Clear history", role: .destructive) { app.library.clearHistory() }
        } message: { Text("This also empties Continue watching. Saved titles and downloads stay.") }
    }
}

// MARK: - Downloads

/// A cinema ticket: notched where the stub tears off.
struct TicketShape: InsettableShape {
    var stub: CGFloat = 64
    var notch: CGFloat = 8
    var radius: CGFloat = 16
    var inset: CGFloat = 0
    func inset(by amount: CGFloat) -> TicketShape { var t = self; t.inset += amount; return t }
    func path(in full: CGRect) -> Path {
        let r = full.insetBy(dx: inset, dy: inset), x = full.maxX - stub, n = notch + inset * 0.6, c = max(0, radius - inset)
        var p = Path()
        p.move(to: CGPoint(x: r.minX + c, y: r.minY))
        p.addLine(to: CGPoint(x: x - n, y: r.minY))
        p.addArc(center: CGPoint(x: x, y: r.minY), radius: n, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
        p.addLine(to: CGPoint(x: r.maxX - c, y: r.minY))
        p.addArc(center: CGPoint(x: r.maxX - c, y: r.minY + c), radius: c, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - c))
        p.addArc(center: CGPoint(x: r.maxX - c, y: r.maxY - c), radius: c, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: x + n, y: r.maxY))
        p.addArc(center: CGPoint(x: x, y: r.maxY), radius: n, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: true)
        p.addLine(to: CGPoint(x: r.minX + c, y: r.maxY))
        p.addArc(center: CGPoint(x: r.minX + c, y: r.maxY - c), radius: c, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + c))
        p.addArc(center: CGPoint(x: r.minX + c, y: r.minY + c), radius: c, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        p.closeSubpath()
        return p
    }
}

struct Ticket: View {
    let d: Download
    @Environment(AppModel.self) private var app
    var body: some View {
        HStack(spacing: 0) {
            // The picture and the name open the film's page, the stub plays it.
            Button { if d.item.type != "file" { app.open(.title(d.item, from: "ticket")) } } label: {
                HStack(spacing: 0) {
                    RemoteImage(url: d.item.poster, pixels: 340) { Color(white: 0.18).overlay { Image(systemName: "film").font(.title2).foregroundStyle(.faint) } }
                        .frame(width: 75, height: 112).clipped()
                    VStack(alignment: .leading, spacing: 3) {
                        Text(d.name).font(.system(.callout, weight: .semibold)).foregroundStyle(.white).lineLimit(2)
                        Text([d.quality.map { $0 >= 2160 ? "4K" : "\($0)p" }, d.total > 0 ? MediaText.size(d.total) : nil].compactMap { $0 }.joined(separator: ", ")).font(.detail).foregroundStyle(.soft)
                        if !d.isDone { Meter(value: d.share).padding(.vertical, Space.half) }
                        Text(status).font(.system(.caption)).foregroundStyle(.soft).lineLimit(2).monospacedDigit()
                    }
                    .padding(.horizontal, 12).frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button(action: act) {
                Image(systemName: symbol).font(.system(size: 22, weight: .semibold)).foregroundStyle(.white).contentTransition(.symbolEffect(.replace))
                    .frame(width: 64, height: 112).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(label)
        }
        .frame(height: 112)
        .background { TicketShape().fill(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.09), .white.opacity(0.14)], startPoint: .topLeading, endPoint: .bottomTrailing)) }
        .clipShape(TicketShape())
        .overlay { TicketShape().strokeBorder(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.08), .white.opacity(0.22)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8).allowsHitTesting(false) }
        .overlay(alignment: .trailing) {
            Line().stroke(style: StrokeStyle(lineWidth: 1.2, dash: [3, 4])).foregroundStyle(.white.opacity(0.28)).frame(width: 1, height: 84).padding(.trailing, 64).allowsHitTesting(false)
        }
        .contentShape(.contextMenuPreview, TicketShape())
        .contextMenu {
            if d.isDone { ShareLink("Save or send the file", item: app.downloads.url(of: d)) }
            if d.item.type != "file" { Button("Open page", systemImage: "info.circle") { app.open(.title(d.item, from: "ticket")) } }
            Button(d.isDone ? "Delete from iPhone" : "Cancel download", systemImage: "trash", role: .destructive) { withAnimation { app.downloads.remove(d) } }
        }
    }
    private struct Line: Shape { func path(in r: CGRect) -> Path { Path { $0.move(to: CGPoint(x: r.midX, y: r.minY)); $0.addLine(to: CGPoint(x: r.midX, y: r.maxY)) } } }

    private var status: String {
        let part = d.total > 0 ? "\(Int(d.share * 100))%" : MediaText.size(d.received)
        switch d.state {
        case .waiting: return "Waiting for its turn"
        case .running where app.downloads.stuck.contains(d.id): return app.settings.wifiOnly ? "Waiting for Wi-Fi" : "Waiting for the internet"
        case .running: return d.received == 0 ? "Starting" : [part, app.downloads.timeLeft(d)].compactMap { $0 }.joined(separator: ", ")
        case .paused: return "Paused at \(part)"
        case .failed(let why): return why + " Tap to try again."
        case .done:
            if app.library.watched(d.id) { return "Watched" }
            return app.library.place(d.id).flatMap { $0.position > 5 ? $0.left : nil } ?? "Ready to watch offline"
        }
    }
    private var symbol: String { switch d.state { case .done: "play.fill"; case .running, .waiting: "pause.fill"; case .paused: "arrow.down"; case .failed: "arrow.clockwise" } }
    private var label: String { switch d.state { case .done: "Play"; case .running, .waiting: "Pause"; case .paused: "Resume download"; case .failed: "Try again" } }
    private func act() {
        switch d.state {
        case .done:
            let known = d.item.isSeries ? app.addons.known(d.item)?.episodes ?? [] : []
            app.play(d, episodes: known)
        case .running, .waiting: app.downloads.pause(d)
        case .paused, .failed: app.downloads.resume(d)
        }
    }
}

struct DownloadsScreen: View {
    @Environment(AppModel.self) private var app
    @State private var picking = false
    @State private var picked: [URL] = []
    @State private var asking = false
    @State private var adding = false

    var body: some View {
        let store = app.downloads
        ScrollView {
            VStack(spacing: Space.l) {
                VStack(spacing: Space.s) {
                    Meter(value: Double(store.used) / Double(max(1, store.used + store.free)), height: 6)
                    HStack {
                        Text(store.used > 0 ? "\(MediaText.size(store.used)) of movies" : "No movies saved")
                        Spacer()
                        Text("\(MediaText.size(store.free)) free").foregroundStyle(.soft)
                    }
                    .font(.detail).foregroundStyle(.white)
                }
                if store.all.isEmpty {
                    BlankNote(symbol: "arrow.down.to.line", title: "Watch without internet", text: "Tap Download on a movie page. Every film under Free films can be saved.", action: ("See free films", { openFree() }))
                } else {
                    LazyVStack(spacing: Space.s) { ForEach(store.active + store.done) { Ticket(d: $0) } }
                }
                files
            }
            .padding(.horizontal, Space.edge).padding(.vertical, Space.s)
        }
        .scrollIndicators(.hidden)
        .background { Backdrop(mood: .platinum) }
        .navigationTitle("Downloads")
        .toolbarBackground(.hidden, for: .navigationBar)
        .task { await store.scan() }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.movie, .video, .mpeg4Movie, .quickTimeMovie], allowsMultipleSelection: true) { r in
            if case .success(let urls) = r, !urls.isEmpty { picked = urls; asking = true }
        }
        .confirmationDialog(picked.count == 1 ? "Add “\(picked.first?.deletingPathExtension().lastPathComponent ?? "")”" : "Add \(picked.count) videos", isPresented: $asking, titleVisibility: .visible) {
            Button("Play from where it is") { bring(copy: false) }
            Button("Copy to iPhone") { bring(copy: true) }
        } message: { Text("Playing from where it is takes no space, but the drive or Mac has to be connected. A copy works offline.") }
    }

    private func openFree() {
        if let r = app.addons.browsable.first(where: { $0.base == FreeFilms.base }) { app.open(.list(r)) } else { app.open(.addons) }
    }
    private func bring(copy: Bool) {
        let list = picked
        adding = true
        Task {
            for u in list { do { try await app.downloads.add(u, copy: copy) } catch { app.say(error.localizedDescription, "exclamationmark.triangle") } }
            adding = false
        }
    }

    private var files: some View {
        VStack(spacing: Space.m) {
            SectionTitle(text: "Your files")
            ForEach(app.downloads.files) { f in FileRow(f: f) }
            Button { picking = true } label: {
                HStack(spacing: Space.s) {
                    if adding { ProgressView().tint(.white) } else { Image(systemName: "plus") }
                    Text(adding ? "Adding" : "Add a video from Files")
                }
                .font(.action).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 56).contentShape(Capsule()).glass(Capsule(), touch: true)
            }
            .buttonStyle(PressStyle()).disabled(adding)
        }
    }
}

struct FileRow: View {
    let f: OwnFile
    @Environment(AppModel.self) private var app
    @State private var still: UIImage?
    var body: some View {
        Button { app.play(f) } label: {
            HStack(spacing: 12) {
                Color(white: 0.16).frame(width: 96, height: 56)
                    .overlay { if let still { Image(uiImage: still).resizable().scaledToFill() } }
                    .overlay { Image(systemName: "play.fill").font(.system(size: 14)).foregroundStyle(.white).shadow(radius: 4) }
                    .rim(12)
                VStack(alignment: .leading, spacing: 2) {
                    Text(f.name).font(.row).foregroundStyle(.white).lineLimit(1)
                    Text([length, f.bytes > 0 ? MediaText.size(f.bytes) : nil, f.file == nil ? "Not copied" : nil].compactMap { $0 }.joined(separator: ", ")).font(.detail).foregroundStyle(.soft)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .contextMenu { Button(f.file == nil ? "Remove from list" : "Delete from iPhone", systemImage: "trash", role: .destructive) { withAnimation { app.downloads.remove(f) } } }
        .task(id: f.id) {
            guard still == nil, let u = app.downloads.url(of: f) else { return }
            still = await Stills.frame(u, at: min(12, f.seconds / 3))
        }
    }
    private var length: String? { f.seconds < 1 ? nil : f.seconds < 60 ? "\(Int(f.seconds)) sec" : f.seconds < 3600 ? "\(Int(f.seconds / 60)) min" : "\(Int(f.seconds / 3600))h \(Int(f.seconds.truncatingRemainder(dividingBy: 3600) / 60))m" }
}
