import SwiftUI
import AVFoundation

enum Stills {
    static func frame(_ url: URL, at second: Double) async -> UIImage? {
        let open = url.startAccessingSecurityScopedResource()
        defer { if open { url.stopAccessingSecurityScopedResource() } }
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: 400, height: 400)
        return (try? await g.image(at: CMTime(seconds: second, preferredTimescale: 600)).image).map { UIImage(cgImage: $0) }
    }
}

// MARK: - Add-ons

struct AddonIcon: View {
    let addon: InstalledAddon
    var size: CGFloat = 40
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
            .fill(LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay { Text(addon.manifest.name.prefix(1).uppercased()).font(.system(size: size * 0.46, weight: .bold)).foregroundStyle(.white) }
            .overlay { RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).strokeBorder(.white.opacity(0.4), lineWidth: 0.7) }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct AddonsScreen: View {
    @Environment(AppModel.self) private var app
    @State private var link = ""
    @State private var shown: InstalledAddon?

    var body: some View {
        List {
            Section {
                AddonFinder(link: $link)
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden)
            } header: { Text("Add by link").foregroundStyle(.soft) } footer: { Text("Paste the link to any add-on's manifest.json. Add-ons are made by other people, so only add ones you trust.").foregroundStyle(.soft) }

            Section {
                ForEach(app.addons.installed) { a in
                    HStack(spacing: Space.m) {
                        Button { shown = a } label: {
                            HStack(spacing: Space.m) {
                                AddonIcon(addon: a)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(a.manifest.name).font(.row).foregroundStyle(.white).lineLimit(1)
                                    Text(a.manifest.gives.joined(separator: ", ")).font(.detail).foregroundStyle(.soft).lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Toggle(a.manifest.name, isOn: Binding { a.enabled } set: { app.addons.set(a, on: $0) }).toggleStyle(PlatinumSwitch(bare: true))
                    }
                    .padding(.vertical, Space.half)
                    .swipeActions { Button("Remove", role: .destructive) { app.addons.remove(a) } }
                }
                .onMove { app.addons.move(from: $0, to: $1) }
                .glassRows()
            } header: { Text("On this iPhone").foregroundStyle(.soft) } footer: { Text("Hold an add-on to move it. The order here is the order on Home.").foregroundStyle(.soft) }

            if !app.addons.missing.isEmpty {
                Section {
                    ForEach(app.addons.missing) { a in
                        HStack(spacing: Space.m) {
                            AddonIcon(addon: a)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(a.manifest.name).font(.row).foregroundStyle(.white)
                                Text(a.manifest.gives.joined(separator: ", ")).font(.detail).foregroundStyle(.soft)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            Button("Add") { withAnimation { app.addons.add(a) } }.font(.system(.subheadline, weight: .semibold)).buttonStyle(.bordered).buttonBorderShape(.capsule)
                        }.padding(.vertical, Space.half)
                    }.glassRows()
                } header: { Text("Came with the app").foregroundStyle(.soft) }
            }
        }
        .platinumList()
        .navigationTitle("Add-ons")
        .sheet(item: $shown) { AddonSheet(addon: $0).environment(app) }
    }
}

/// The link field: checks the link first, shows what was found, then asks.
struct AddonFinder: View {
    @Binding var link: String
    var done: () -> Void = {}
    var showsField = true
    @Environment(AppModel.self) private var app
    @State private var found: InstalledAddon?
    @State private var problem: String?
    @State private var busy = false

    init(link: Binding<String>) { _link = link }
    init(link: String, done: @escaping () -> Void) { _link = .constant(link); self.done = done; showsField = false }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if showsField {
                HStack(spacing: Space.s) {
                    TextField("", text: $link, prompt: Text("Paste an add-on link").foregroundStyle(.white.opacity(0.5)))
                        .font(.body).foregroundStyle(.white)
                        .keyboardType(.URL).textContentType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.go)
                        .onSubmit { check() }
                    if link.isEmpty {
                        PasteButton(payloadType: String.self) { s in Task { @MainActor in if let first = s.first { link = first; check() } } }
                            .labelStyle(.titleOnly).buttonBorderShape(.capsule).tint(Color(white: 0.92))
                    } else {
                        Button { check() } label: {
                            ZStack { if busy { ProgressView().tint(.black) } else { Text("Check") } }
                                .font(.system(.subheadline, weight: .semibold)).foregroundStyle(.ink).frame(minWidth: 72, minHeight: 44).background(.white, in: Capsule()).contentShape(Capsule())
                        }
                        .buttonStyle(PressStyle()).disabled(busy)
                    }
                }
                .padding(.leading, Space.l).padding(.trailing, Space.s).frame(minHeight: 56).glass(Capsule())
            } else if found == nil {
                Button { check() } label: { HStack(spacing: Space.s) { if busy { ProgressView().tint(.black) }; Text(busy ? "Checking" : "Check this add-on") } }.buttonStyle(MainButton(wide: true)).disabled(busy)
            }
            if let problem { Label(problem, systemImage: "exclamationmark.triangle").font(.detail).foregroundStyle(.white).padding(Space.m).frame(maxWidth: .infinity, alignment: .leading).panel(Radius.card) }
            if let a = found {
                VStack(alignment: .leading, spacing: Space.m) {
                    HStack(spacing: Space.m) {
                        AddonIcon(addon: a, size: 48)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.manifest.name).font(.section).foregroundStyle(.white)
                            Text("Version \(a.manifest.version)").font(.detail).foregroundStyle(.soft)
                        }
                    }
                    if let s = a.manifest.summary { Text(s).font(.text).foregroundStyle(.white.opacity(0.82)).lineLimit(5) }
                    Text("Adds: \(a.manifest.gives.joined(separator: ", "))").font(.detail).foregroundStyle(.soft)
                    Button(app.addons.has(a) ? "Update add-on" : "Add to Balcony") {
                        withAnimation { app.addons.add(a); found = nil; if showsField { link = "" } }
                        app.say("\(a.manifest.name) added"); done()
                    }.buttonStyle(MainButton(wide: true))
                }
                .padding(Space.m).panel()
            }
        }
        .onChange(of: link) { found = nil; problem = nil }
    }

    private func check() {
        guard !busy else { return }
        busy = true; problem = nil; found = nil
        let asked = link
        Task {
            do { let a = try await app.addons.look(at: asked); withAnimation { found = a } }
            catch { withAnimation { problem = error.localizedDescription } }
            busy = false
        }
    }
}

struct AddonSheet: View {
    let addon: InstalledAddon
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            VStack(spacing: Space.l) {
                AddonIcon(addon: addon, size: 80)
                VStack(spacing: Space.half) {
                    Text(addon.manifest.name).font(.system(.title2, weight: .bold)).foregroundStyle(.white)
                    Text("Version \(addon.manifest.version)").font(.detail).foregroundStyle(.soft)
                }
                if let s = addon.manifest.summary { Text(s).font(.text).foregroundStyle(.white.opacity(0.82)).multilineTextAlignment(.center) }
                VStack(alignment: .leading, spacing: 12) {
                    row("Adds", addon.manifest.gives.joined(separator: ", "))
                    row("For", addon.manifest.types.map { ListRef.plural($0) }.joined(separator: ", "))
                    if !addon.isFreeFilms { row("From", URL(string: addon.base)?.host() ?? addon.base) }
                }
                .padding(Space.m).frame(maxWidth: .infinity, alignment: .leading).panel()
                VStack(spacing: Space.s) {
                    if addon.manifest.configurable, let u = URL(string: addon.base + "/configure") { Link(destination: u) { Text("Set up on its website").frame(maxWidth: .infinity) }.buttonStyle(MainButton(wide: true)) }
                    Button("Remove add-on", role: .destructive) { app.addons.remove(addon); dismiss() }.font(.action).frame(minHeight: 48)
                }
            }
            .padding(Space.l).padding(.top, Space.m)
        }
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        .presentationBackground { Backdrop(mood: .platinum) }
    }
    private func row(_ n: String, _ t: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) { Text(n).font(.detail).foregroundStyle(.soft).frame(width: 48, alignment: .leading); Text(t).font(.text).foregroundStyle(.white) }.accessibilityElement(children: .combine)
    }
}

// MARK: - Profile

struct ProfileScreen: View {
    @Environment(AppModel.self) private var app
    @State private var editing: Profile?
    var body: some View {
        ScrollView {
            VStack(spacing: Space.l) {
                Button { editing = app.library.me } label: {
                    VStack(spacing: Space.m) {
                        Face(profile: app.library.me, size: 104).shadow(color: .white.opacity(0.35), radius: 32)
                        VStack(spacing: Space.half) {
                            Text(app.library.me.name).font(.page).foregroundStyle(.white)
                            Text(app.library.filmsWatched == 1 ? "1 film watched" : "\(app.library.filmsWatched) films watched").font(.detail).foregroundStyle(.soft)
                        }
                    }
                }
                .buttonStyle(PressStyle()).accessibilityHint("Changes your name and picture")
                HStack(alignment: .top, spacing: Space.l) {
                    ForEach(app.library.profiles) { p in
                        let on = p.id == app.library.current
                        Button { withAnimation { app.library.use(p) } } label: {
                            VStack(spacing: Space.s) {
                                Face(profile: p, size: 56).padding(4).overlay { Circle().strokeBorder(.white.opacity(on ? 1 : 0), lineWidth: 2) }
                                Text(p.name).font(.system(.caption, weight: .medium)).lineLimit(1)
                            }.foregroundStyle(.white.opacity(on ? 1 : 0.7)).frame(width: 72)
                        }.buttonStyle(PressStyle()).accessibilityAddTraits(on ? .isSelected : [])
                    }
                    if app.library.profiles.count < 4 {
                        Button { editing = Profile(name: "", face: app.library.profiles.count % Profile.faces.count) } label: {
                            VStack(spacing: Space.s) {
                                Image(systemName: "plus").font(.system(size: 22, weight: .semibold)).frame(width: 56, height: 56).glass(Circle(), touch: true).padding(4)
                                Text("Add").font(.system(.caption, weight: .medium))
                            }.foregroundStyle(.white.opacity(0.8)).frame(width: 72)
                        }.buttonStyle(PressStyle()).accessibilityLabel("Add a profile")
                    }
                }
                group([("puzzlepiece.extension.fill", "Add-ons", "\(app.addons.on.count)", .addons), ("calendar", "Calendar", "", .calendar), ("clock.fill", "History", "", .history)])
                group([("gearshape.fill", "Settings", "", .settings)])
            }
            .padding(.horizontal, Space.edge).padding(.bottom, Space.xl)
        }
        .scrollIndicators(.hidden)
        .background { Backdrop(mood: .platinum) }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .sheet(item: $editing) { ProfileEditor(profile: $0).environment(app) }
    }
    private func group(_ rows: [(String, String, String, Route)]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                if i > 0 { Divider().overlay(Color.white.opacity(0.1)) }
                Button { app.open(r.3) } label: {
                    HStack(spacing: Space.m) {
                        Image(systemName: r.0).font(.system(size: 17, weight: .medium)).frame(width: 24)
                        Text(r.1).font(.body).frame(maxWidth: .infinity, alignment: .leading)
                        Text(r.2).foregroundStyle(.soft)
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(.faint)
                    }.foregroundStyle(.white).frame(minHeight: 56).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }.padding(.horizontal, Space.m).panel()
    }
}

struct FacePicker: View {
    @Binding var face: Int
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: Space.m) {
            ForEach(Profile.faces.indices, id: \.self) { i in
                Button { withAnimation(.spring(duration: 0.25)) { face = i } } label: {
                    Face(profile: Profile(name: "", face: i), size: 56).padding(4).overlay { Circle().strokeBorder(.white.opacity(face == i ? 1 : 0), lineWidth: 2) }
                }.buttonStyle(PressStyle()).accessibilityLabel("Picture \(i + 1)").accessibilityAddTraits(face == i ? .isSelected : [])
            }
        }
    }
}

struct NameField: View {
    @Binding var name: String
    var body: some View {
        TextField("", text: $name, prompt: Text("Your name").foregroundStyle(.white.opacity(0.5)))
            .font(.body).foregroundStyle(.white).textContentType(.givenName).submitLabel(.done).padding(.horizontal, Space.l).frame(minHeight: 56).glass(Capsule()).accessibilityLabel("Your name")
    }
}

struct ProfileEditor: View {
    @State var profile: Profile
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    private var isNew: Bool { !app.library.profiles.contains { $0.id == profile.id } }
    var body: some View {
        ScrollView {
            VStack(spacing: Space.l) {
                Face(profile: profile, size: 96)
                NameField(name: $profile.name)
                FacePicker(face: $profile.face)
                Button(isNew ? "Add profile" : "Save changes") {
                    profile.name = profile.name.trimmingCharacters(in: .whitespaces)
                    app.library.change(profile); if isNew { app.library.use(profile) }
                    dismiss()
                }.buttonStyle(MainButton(wide: true)).disabled(profile.name.trimmingCharacters(in: .whitespaces).isEmpty)
                if !isNew && app.library.profiles.count > 1 { Button("Delete profile", role: .destructive) { app.library.delete(profile); dismiss() }.font(.action).frame(minHeight: 48) }
            }.padding(Space.l).padding(.top, Space.m)
        }
        .presentationDetents([.large]).presentationDragIndicator(.visible).presentationBackground { Backdrop(mood: .platinum) }
    }
}

struct WelcomeScreen: View {
    @Environment(AppModel.self) private var app
    @State private var name = ""
    @State private var face = 0
    var body: some View {
        ScrollView {
            VStack(spacing: Space.xl) {
                VStack(spacing: Space.s) {
                    Text("Balcony").font(.hero).tracking(-1.4).foregroundStyle(.white)
                    Text("Every movie and series in one place, and films you can take offline.").font(.text).foregroundStyle(.soft).multilineTextAlignment(.center)
                }
                Face(profile: Profile(name: name, face: face), size: 104).shadow(color: .white.opacity(0.35), radius: 32)
                NameField(name: $name)
                FacePicker(face: $face)
            }
            .padding(.horizontal, Space.l).padding(.top, 72).padding(.bottom, Space.xl)
        }
        // Always in reach, on a small iPhone and above the keyboard too.
        .safeAreaInset(edge: .bottom) {
            Button("Start") {
                var me = app.library.me
                let n = name.trimmingCharacters(in: .whitespaces)
                me.name = n.isEmpty ? "Me" : n; me.face = face
                app.library.change(me); app.library.welcomed = true
            }
            .buttonStyle(MainButton(wide: true)).padding(.horizontal, Space.l).padding(.vertical, Space.s)
        }
        .scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively).background { Backdrop(mood: .platinum) }
    }
}

// MARK: - Settings

struct SettingsScreen: View {
    @Environment(AppModel.self) private var app
    @State private var pictures = 0
    @State private var asking = false
    var body: some View {
        @Bindable var s = app.settings
        List {
            Group {
            Section {
                choice("Quality", $s.quality) { ForEach(SettingsStore.Quality.allCases) { Text($0.label).tag($0) } }
                choice("Load ahead", $s.loadAhead) { Text("Automatic").tag(0); Text("2 minutes").tag(120); Text("5 minutes").tag(300); Text("10 minutes").tag(600) }
                choice("Skip buttons", $s.skip) { ForEach([10, 15, 30], id: \.self) { Text("\($0) seconds").tag($0) } }
                Toggle("Play next episode by itself", isOn: $s.autoNext)
            } header: { title("Playback") } footer: { note("A longer load ahead keeps the film going when the internet dips.") }
            Section {
                Toggle("Turn on when available", isOn: $s.subtitlesOn)
                choice("Language", $s.subtitleLanguage) { ForEach(SettingsStore.languages, id: \.code) { Text($0.name).tag($0.code) } }
                choice("Size", $s.subtitleSize) { Text("Small").tag(16.0); Text("Medium").tag(20.0); Text("Large").tag(25.0); Text("Extra large").tag(31.0) }
                Toggle("Dark box behind text", isOn: $s.subtitleBox)
            } header: { title("Subtitles") }
            Section {
                Toggle("Only on Wi-Fi", isOn: $s.wifiOnly)
                choice("At the same time", $s.atOnce) { ForEach([1, 2, 3], id: \.self) { Text("\($0)").tag($0) } }
            } header: { title("Downloads") } footer: { note("Saved films are in the Files app under On My iPhone, Balcony.") }
            Section {
                Toggle("Move the banner by itself", isOn: $s.autoHero)
                Toggle("Glow in the film's colour", isOn: $s.filmLight)
                Toggle("Names under posters", isOn: $s.posterNames)
                NavigationLink("Rows on Home", value: Route.rows)
            } header: { title("Look") }
            Section {
                Button { ImageStore.shared.empty(); pictures = 0; app.say("Pictures cleared") } label: { HStack { Text("Clear saved pictures"); Spacer(); Text(MediaText.size(Int64(pictures))).foregroundStyle(.soft) } }
                Button("Bring back the first add-ons") { asking = true }
            } header: { title("Storage") }
            Section {
                line("Version", "\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")")
                line("Movie details", "Cinemeta"); line("Free films", "Internet Archive")
            } header: { title("About") }
            }
            .glassRows()
        }
        .foregroundStyle(.white)
        .toggleStyle(PlatinumSwitch())
        .environment(\.defaultMinListRowHeight, 48)
        .platinumList()
        .navigationTitle("Settings")
        .onAppear { pictures = ImageStore.shared.size() }
        .confirmationDialog("Bring back the first add-ons?", isPresented: $asking, titleVisibility: .visible) {
            Button("Bring back", role: .destructive) { app.addons.startAgain(); app.say("Add-ons are back to the start") }
        } message: { Text("Add-ons you added yourself will be removed. Your library and downloads stay.") }
    }
    private func title(_ t: String) -> some View { Text(t).font(.system(.subheadline, weight: .semibold)).foregroundStyle(.white).textCase(nil) }
    private func note(_ t: String) -> some View { Text(t).foregroundStyle(.soft) }
    private func line(_ a: String, _ b: String) -> some View { HStack { Text(a); Spacer(); Text(b).foregroundStyle(.soft) }.accessibilityElement(children: .combine) }
    private func choice<T: Hashable, C: View>(_ name: String, _ value: Binding<T>, @ViewBuilder _ options: () -> C) -> some View {
        Picker(name, selection: value, content: options).pickerStyle(.menu).tint(.white.opacity(0.7))
    }
}

struct RowsScreen: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        let s = app.settings
        List {
            ForEach(app.addons.on) { a in
                let lists = app.addons.browsable.filter { $0.base == a.base }
                if !lists.isEmpty {
                    Section {
                        ForEach(lists) { r in
                            Toggle(r.title, isOn: Binding { !s.hiddenRows.contains(r.key) } set: { on in s.hiddenRows = on ? s.hiddenRows.filter { $0 != r.key } : s.hiddenRows + [r.key] })
                        }
                    } header: { Text(a.manifest.name).font(.system(.subheadline, weight: .semibold)).foregroundStyle(.white).textCase(nil) }
                    .glassRows()
                }
            }
        }
        .foregroundStyle(.white).toggleStyle(PlatinumSwitch()).platinumList().navigationTitle("Rows on Home")
    }
}
