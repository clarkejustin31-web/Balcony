import SwiftUI
import AVKit
import WebKit

struct PlayerScreen: View {
    let request: PlayRequest
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var model: PlayerModel?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let model { Screen(model: model) { dismiss() } }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear {
            AppDelegate.turn(request.tall ? .portrait : .landscape)
            guard model == nil else { return }
            let m = PlayerModel(request, app: app)
            model = m
            m.start()
        }
        .onDisappear { model?.stop(); AppDelegate.turn(.portrait) }
    }
}

private struct Screen: View {
    @Bindable var model: PlayerModel
    let close: () -> Void
    @Environment(AppModel.self) private var app
    @State private var shown = true
    @State private var hide: Task<Void, Never>?
    @State private var drag: Double?
    @State private var jump: Jump?
    @State private var menuOpen = false
    @State private var slow = false
    private struct Jump: Equatable { let forward: Bool; let id = UUID() }

    var body: some View {
        GeometryReader { g in
            ZStack {
                VideoLayer(model: model, filled: model.filled).ignoresSafeArea()
                    .accessibilityLabel(model.title)
                touch(g.size)
                words(g.size).allowsHitTesting(false)
                if let jump { bounce(jump, g.size).allowsHitTesting(false) }
                if shown || model.problem != nil { controls.transition(.opacity) }
                if model.waiting && model.problem == nil && !shown { ProgressView().controlSize(.large).tint(.white).allowsHitTesting(false) }
            }
        }
        .onAppear { wake() }
        .onChange(of: model.playing) { wake() }
        .onChange(of: model.waiting) { wake() }
        .task(id: model.waiting) {
            slow = false
            guard model.waiting else { return }
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.3)) { slow = true; shown = true } }
        }
    }

    // MARK: Touch

    private func touch(_ size: CGSize) -> some View {
        Color.clear.contentShape(Rectangle()).ignoresSafeArea()
            .gesture(
                SpatialTapGesture(count: 2).onEnded { t in
                    let x = t.location.x / max(1, size.width)
                    if x > 0.35 && x < 0.65 { withAnimation(.smooth(duration: 0.3)) { model.filled.toggle() }; return }
                    let s = Double(app.settings.skip)
                    model.skip(x < 0.5 ? -s : s)
                    withAnimation(.easeOut(duration: 0.15)) { jump = Jump(forward: x >= 0.5) }
                    Task { try? await Task.sleep(for: .seconds(0.6)); withAnimation(.easeOut(duration: 0.25)) { jump = nil } }
                }
                .exclusively(before: TapGesture().onEnded { withAnimation(.easeInOut(duration: 0.2)) { shown.toggle() }; if shown { wake() } })
            )
            .simultaneousGesture(MagnifyGesture().onEnded { v in withAnimation(.smooth(duration: 0.3)) { model.filled = v.magnification > 1 } })
            .accessibilityHidden(true)
    }
    private func wake() {
        hide?.cancel()
        // The controls stay up while the film is still loading.
        guard model.playing, !model.waiting, drag == nil, !menuOpen else { return }
        hide = Task {
            try? await Task.sleep(for: .seconds(3.5))
            if !Task.isCancelled, model.playing, model.problem == nil { withAnimation(.easeInOut(duration: 0.3)) { shown = false } }
        }
    }
    private func bounce(_ j: Jump, _ size: CGSize) -> some View {
        Image(systemName: skipSymbol(j.forward)).font(.system(size: 34, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 80, height: 80).glass(Circle())
            .position(x: size.width * (j.forward ? 0.82 : 0.18), y: size.height / 2)
            .transition(.scale(scale: 0.8).combined(with: .opacity))
    }
    private func skipSymbol(_ forward: Bool) -> String { "\(forward ? "goforward" : "gobackward").\(app.settings.skip)" }

    // MARK: Words on screen

    @ViewBuilder private func words(_ size: CGSize) -> some View {
        if let t = model.line, app.settings.subtitlesOn || model.chosen != nil {
            VStack {
                Spacer()
                Text(t)
                    .font(.system(size: app.settings.subtitleSize * (size.width > size.height ? 1 : 0.85), weight: .semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                    .shadow(color: .black, radius: 1.5).shadow(color: .black.opacity(0.8), radius: 4, y: 1)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background { if app.settings.subtitleBox { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.black.opacity(0.62)) } }
                    .frame(maxWidth: size.width * 0.8)
                    .padding(.bottom, shown ? 56 : 24)      // between the time bar and the buttons
            }
            .animation(.smooth(duration: 0.25), value: shown)
        }
    }

    // MARK: Controls

    private var controls: some View {
        ZStack {
            LinearGradient(stops: [.init(color: .black.opacity(0.62), location: 0), .init(color: .black.opacity(0.12), location: 0.32), .init(color: .black.opacity(0.12), location: 0.6), .init(color: .black.opacity(0.75), location: 1)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea().allowsHitTesting(false)
            if let p = model.problem { trouble(p) } else { middle }
            VStack { top; Spacer(); if model.problem == nil { bottom } }
                .padding(.horizontal, Space.l).padding(.vertical, Space.m)
        }
    }

    private var top: some View {
        HStack(spacing: Space.m) {
            GlassCircle(symbol: "xmark", label: "Close", size: 48, action: close)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.title).font(.system(.headline)).lineLimit(1)
                if let s = model.subtitle { Text(s).font(.detail).foregroundStyle(.soft).lineLimit(1) }
            }
            .foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: Space.half) {
                RouteButton().frame(width: 44, height: 48).accessibilityLabel("AirPlay")
                if AVPictureInPictureController.isPictureInPictureSupported() {
                    Button { model.pip?.startPictureInPicture() } label: { icon("pip.enter") }.accessibilityLabel("Small window")
                }
                captions
                speed
            }
            .buttonStyle(.plain).foregroundStyle(.white).padding(.horizontal, Space.s).frame(height: 48).glass(Capsule())
        }
    }
    private func icon(_ s: String) -> some View { Image(systemName: s).font(.system(size: 18, weight: .medium)).frame(width: 44, height: 48).contentShape(Rectangle()) }

    private var speed: some View {
        MenuButton(text: "\(model.speed.formatted())x", label: "Speed", open: menu) {
            [Float(0.5), 0.75, 1, 1.25, 1.5, 2].map { s in option(s == 1 ? "Normal" : "\(s.formatted())x", model.speed == s) { model.speed = s } }
        }
        .frame(width: 48, height: 48)
    }

    private var captions: some View {
        MenuButton(symbol: model.chosen != nil || model.text != nil ? "captions.bubble.fill" : "captions.bubble", label: "Subtitles and sound", open: menu) {
            var list: [UIMenuElement] = [option("Off", model.chosen == nil && model.text == nil) { Task { await model.pick(nil) }; model.pick(text: nil) }]
            list += model.texts.map { o in option(o.displayName, model.text == o) { model.pick(text: o) } }
            let languages = model.languages
            list += languages.prefix(3).map { versions($0.name, $0.items) }
            if languages.count > 3 { list.append(UIMenu(title: "More languages", children: languages.dropFirst(3).map { versions($0.name, $0.items) })) }
            if list.count == 1 { list = [UIAction(title: "None found", attributes: .disabled) { _ in }] }
            var all: [UIMenuElement] = [UIMenu(title: "Subtitles", options: .displayInline, children: list)]
            if model.chosen != nil {
                all.append(UIMenu(title: String(format: "Timing (%+.1f s)", model.shift), children: [
                    option("Show 0.5 s later", false) { model.shift += 0.5 }, option("Show 0.5 s earlier", false) { model.shift -= 0.5 }, option("Reset", false) { model.shift = 0 }
                ]))
            }
            all.append(UIMenu(title: "Text size", children: [("Small", 16.0), ("Medium", 20), ("Large", 25), ("Extra large", 31)].map { t in option(t.0, app.settings.subtitleSize == t.1) { app.settings.subtitleSize = t.1 } }))
            if model.voices.count > 1 { all.append(UIMenu(title: "Sound", options: .displayInline, children: model.voices.map { o in option(o.displayName, model.voice == o) { model.pick(voice: o) } })) }
            return all
        }
        .frame(width: 44, height: 48)
    }
    private func versions(_ name: String, _ items: [SubtitleItem]) -> UIMenuElement {
        if items.count == 1 { return option(name, model.chosen == items[0]) { Task { await model.pick(items[0]) } } }
        return UIMenu(title: name, image: items.contains { $0 == model.chosen } ? UIImage(systemName: "checkmark") : nil,
                      children: items.prefix(12).enumerated().map { i, s in option("Version \(i + 1)", model.chosen == s) { Task { await model.pick(s) } } })
    }
    private func option(_ t: String, _ on: Bool, _ run: @escaping () -> Void) -> UIAction { UIAction(title: t, state: on ? .on : .off) { _ in run() } }
    private func menu(_ open: Bool) { menuOpen = open; wake() }

    private var middle: some View {
        HStack(spacing: 56) {
            GlassCircle(symbol: skipSymbol(false), label: "Back \(app.settings.skip) seconds", size: 56) { model.skip(-Double(app.settings.skip)); wake() }
            Button { model.toggle(); wake() } label: {
                ZStack {
                    if model.waiting { ProgressView().controlSize(.large).tint(.white) }
                    else { Image(systemName: model.ended ? "arrow.counterclockwise" : model.playing ? "pause.fill" : "play.fill").font(.system(size: 32, weight: .semibold)).contentTransition(.symbolEffect(.replace)) }
                }
                .foregroundStyle(.white).frame(width: 80, height: 80).contentShape(Circle()).glass(Circle(), touch: true)
            }
            .buttonStyle(PressStyle()).accessibilityLabel(model.playing ? "Pause" : "Play")
            GlassCircle(symbol: skipSymbol(true), label: "Forward \(app.settings.skip) seconds", size: 56) { model.skip(Double(app.settings.skip)); wake() }
        }
        .overlay(alignment: .bottom) {
            if slow && model.waiting { Text("Still loading. This server is slow right now.").font(.detail).foregroundStyle(.soft).fixedSize().offset(y: 36).transition(.opacity) }
        }
    }

    private var bottom: some View {
        VStack(alignment: .trailing, spacing: Space.s) {
            if model.next != nil, model.length > 0, model.time > model.length - 45 {
                Button { Task { await model.goNext() } } label: { Label("Next episode", systemImage: "forward.end.fill") }.buttonStyle(MainButton())
            }
            HStack(spacing: 12) {
                Text(Self.clock(drag ?? model.time)).frame(minWidth: 48, alignment: .leading)
                Scrubber(value: drag ?? model.time, length: model.length, loaded: model.loaded, active: drag != nil) { t in
                    if drag == nil { hide?.cancel() }
                    drag = t
                } end: { t in model.seek(t); drag = nil; wake() }
                Text(model.length > 0 ? "-" + Self.clock(max(0, model.length - (drag ?? model.time))) : "").frame(minWidth: 48, alignment: .trailing)
            }
            .font(.system(.footnote, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
        }
    }
    static func clock(_ s: Double) -> String {
        guard s.isFinite else { return "0:00" }
        let t = Int(s)
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }

    private func trouble(_ text: String) -> some View {
        VStack(spacing: Space.m) {
            Text("This didn't play").font(.section)
            Text(text).font(.text).foregroundStyle(.soft).multilineTextAlignment(.center)
            HStack(spacing: Space.s) {
                Button("Try again") { model.again() }.buttonStyle(MainButton())
                Button("Close", action: close).font(.action).foregroundStyle(.white).padding(.horizontal, Space.l).frame(minHeight: 56).glass(Capsule(), touch: true)
            }
        }
        .foregroundStyle(.white).padding(Space.l).frame(maxWidth: 400).glass(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous)).padding(Space.l)
    }
}

/// A menu that tells when it opens and closes. The controls hide by themselves, and that would close the menu with them.
private struct MenuButton: UIViewRepresentable {
    var symbol: String? = nil
    var text: String? = nil
    let label: String
    let open: (Bool) -> Void
    let items: () -> [UIMenuElement]

    final class Control: UIButton {
        var open: ((Bool) -> Void)?
        var items: (() -> [UIMenuElement])?
        var face: String?
        override func contextMenuInteraction(_ i: UIContextMenuInteraction, willDisplayMenuFor c: UIContextMenuConfiguration, animator: (any UIContextMenuInteractionAnimating)?) {
            super.contextMenuInteraction(i, willDisplayMenuFor: c, animator: animator)
            open?(true)
        }
        override func contextMenuInteraction(_ i: UIContextMenuInteraction, willEndFor c: UIContextMenuConfiguration, animator: (any UIContextMenuInteractionAnimating)?) {
            super.contextMenuInteraction(i, willEndFor: c, animator: animator)
            open?(false)
        }
    }
    func makeUIView(context: Context) -> Control {
        let b = Control(type: .system)
        b.tintColor = .white
        b.showsMenuAsPrimaryAction = true
        b.preferredMenuElementOrder = .fixed
        b.titleLabel?.font = .monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
        b.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak b] done in done(b?.items?() ?? []) }])
        return b
    }
    func updateUIView(_ b: Control, context: Context) {
        b.open = open
        b.items = items
        guard b.face != symbol ?? text else { return }
        b.face = symbol ?? text
        b.accessibilityLabel = label
        if let symbol { b.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)), for: .normal) }
        if let text { b.setTitle(text, for: .normal); b.accessibilityValue = text }
    }
}

/// The time bar. Grows a little while it is held.
struct Scrubber: View {
    let value: Double
    let length: Double
    let loaded: Double
    let active: Bool
    let move: (Double) -> Void
    let end: (Double) -> Void
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, p = length > 0 ? min(1, max(0, value / length)) : 0, l = length > 0 ? min(1, max(0, loaded / length)) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.24)).frame(height: active ? 10 : 6)
                Capsule().fill(.white.opacity(0.34)).frame(width: w * l, height: active ? 10 : 6)
                Capsule().fill(.white).frame(width: max(6, w * p), height: active ? 10 : 6).shadow(color: .white.opacity(0.5), radius: 6)
                Circle().fill(.white).frame(width: active ? 24 : 16, height: active ? 24 : 16).shadow(color: .black.opacity(0.3), radius: 4).offset(x: w * p - (active ? 12 : 8))
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { move(min(1, max(0, $0.location.x / w)) * length) }
                .onEnded { end(min(1, max(0, $0.location.x / w)) * length) })
            .animation(.smooth(duration: 0.18), value: active)
        }
        .frame(height: 44)
        .disabled(length <= 0)
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue("\(Int(value / 60)) of \(Int(length / 60)) minutes")
        .accessibilityAdjustableAction { d in end(min(length, max(0, value + (d == .increment ? 30 : -30)))) }
    }
}

private struct VideoLayer: UIViewRepresentable {
    let model: PlayerModel
    let filled: Bool
    final class Surface: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var video: AVPlayerLayer { layer as! AVPlayerLayer }
    }
    func makeUIView(context: Context) -> Surface {
        let v = Surface()
        v.backgroundColor = .black
        v.video.player = model.player
        if AVPictureInPictureController.isPictureInPictureSupported() {
            model.pip = AVPictureInPictureController(playerLayer: v.video)
            model.pip?.canStartPictureInPictureAutomaticallyFromInline = true
        }
        return v
    }
    func updateUIView(_ v: Surface, context: Context) { v.video.videoGravity = filled ? .resizeAspectFill : .resizeAspect }
}

private struct RouteButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = .white
        v.activeTintColor = .white
        v.prioritizesVideoDevices = true
        return v
    }
    func updateUIView(_ v: AVRoutePickerView, context: Context) {}
}

// MARK: - YouTube, in YouTube's own player

struct YouTubeScreen: View {
    let clip: YouTubeClip
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: Space.l) {
            HStack {
                Text(clip.title).font(.section).foregroundStyle(.white).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                GlassCircle(symbol: "xmark", label: "Close", size: 44) { dismiss() }
            }
            WebClip(id: clip.id).aspectRatio(16 / 9, contentMode: .fit).rim()
            if let u = URL(string: "https://www.youtube.com/watch?v=\(clip.id)") { Link(destination: u) { Label("Open in YouTube", systemImage: "arrow.up.right") }.font(.action).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 56).glass(Capsule(), touch: true) }
            Spacer(minLength: 0)
        }
        .padding(Space.l)
        .presentationDetents([.height(408), .large]).presentationDragIndicator(.visible).presentationBackground { Backdrop(mood: .platinum) }
    }
    private struct WebClip: UIViewRepresentable {
        let id: String
        func makeUIView(context: Context) -> WKWebView {
            let c = WKWebViewConfiguration()
            c.allowsInlineMediaPlayback = true
            c.mediaTypesRequiringUserActionForPlayback = []
            let v = WKWebView(frame: .zero, configuration: c)
            v.isOpaque = false; v.backgroundColor = .black; v.scrollView.isScrollEnabled = false
            let page = """
            <meta name="viewport" content="width=device-width,initial-scale=1"><style>*{margin:0}body{background:#000}iframe{width:100vw;height:100vh;border:0}</style>
            <iframe src="https://www.youtube.com/embed/\(id)?autoplay=1&playsinline=1&rel=0" allow="autoplay; encrypted-media; picture-in-picture; fullscreen" allowfullscreen referrerpolicy="strict-origin-when-cross-origin"></iframe>
            """
            v.loadHTMLString(page, baseURL: URL(string: "https://com.yezirworks.balcony"))
            return v
        }
        func updateUIView(_ v: WKWebView, context: Context) {}
    }
}
