import SwiftUI

// The whole look in one place: SF Pro, an 8-point grid, graphite and ice for movies, black and platinum for settings.

enum Space {
    static let half: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 16
    static let l: CGFloat = 24
    static let xl: CGFloat = 32
    static let xxl: CGFloat = 40
    /// Distance from the edge of the screen.
    static let edge: CGFloat = 16
}

enum Radius {
    static let card: CGFloat = 16
    static let panel: CGFloat = 24
}

extension ShapeStyle where Self == Color {
    static var ink: Color { Color(red: 0.05, green: 0.06, blue: 0.08) }
    static var soft: Color { Color.white.opacity(0.68) }
    static var faint: Color { Color.white.opacity(0.42) }
    static var hair: Color { Color.white.opacity(0.10) }
    static var ice: Color { Color(red: 0.62, green: 0.78, blue: 0.94) }
}

extension Font {
    // Type scale: 40, 32, 20, 17, 15, 13, 11. All SF Pro, all follow the phone's text size.
    static let hero = Font.system(size: 40, weight: .bold)
    static let page = Font.system(.largeTitle, weight: .bold)
    static let section = Font.system(.title3, weight: .semibold)
    static let action = Font.system(.body, weight: .semibold)
    static let row = Font.system(.callout, weight: .medium)
    static let text = Font.system(.subheadline)
    static let detail = Font.system(.footnote)
    static let tiny = Font.system(.caption2, weight: .medium)
}

// MARK: - Page backgrounds

enum Mood { case film, platinum }

/// The gradient base with its glow. Fixed behind the page while the content moves over it.
struct Backdrop: View {
    var mood: Mood = .film
    /// The colour of the film on screen, mixed into the glow so the page feels lit by it.
    var light: Color? = nil

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                switch mood {
                case .film:
                    LinearGradient(stops: [
                        .init(color: Color(red: 0.125, green: 0.169, blue: 0.22), location: 0),
                        .init(color: Color(red: 0.067, green: 0.086, blue: 0.118), location: 0.4),
                        .init(color: Color(red: 0.027, green: 0.035, blue: 0.047), location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                    glow(light ?? .ice, 0.42, at: UnitPoint(x: 0.5, y: -0.04), radius: h * 0.46)
                    glow(light ?? .ice, 0.16, at: UnitPoint(x: 1.1, y: 0.62), radius: w * 0.9)
                case .platinum:
                    LinearGradient(stops: [
                        .init(color: Color(white: 0.235), location: 0),
                        .init(color: Color(white: 0.095), location: 0.38),
                        .init(color: Color(white: 0.02), location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                    glow(Color(red: 0.91, green: 0.92, blue: 0.935), 0.6, at: UnitPoint(x: 0.66, y: -0.08), radius: h * 0.5)
                    glow(Color(red: 0.75, green: 0.76, blue: 0.79), 0.26, at: UnitPoint(x: -0.06, y: 1.04), radius: w * 1.1)
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0.3), .init(color: .white.opacity(0.10), location: 0.43), .init(color: .clear, location: 0.57)
                    ], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.8), value: light)
        .accessibilityHidden(true)
    }

    private func glow(_ color: Color, _ strength: Double, at point: UnitPoint, radius: CGFloat) -> some View {
        RadialGradient(stops: [
            .init(color: color.opacity(strength), location: 0),
            .init(color: color.opacity(strength * 0.45), location: 0.45),
            .init(color: color.opacity(0), location: 1)
        ], center: point, startRadius: 0, endRadius: radius)
    }
}

/// Keeps the clock readable while pictures and titles scroll under it.
struct TopFade: View {
    var extra: CGFloat = 32
    @Environment(AppModel.self) private var app
    var body: some View {
        Rectangle().fill(.ultraThinMaterial)
            .overlay(Color.ink.opacity(0.4))
            .mask { LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.6), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
            .frame(height: app.topEdge + extra)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: - Glass

extension View {
    /// Apple's Liquid Glass on iOS 26 and later, frosted glass with a lit edge before that.
    @ViewBuilder
    func glass<S: Shape>(_ shape: S, touch: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            // Buttons catch a little more light than panels, so they read as something to press.
            glassEffect(touch ? .regular.tint(.white.opacity(0.10)).interactive() : .regular, in: shape)
        } else {
            background(.ultraThinMaterial, in: shape)
                .overlay {
                    shape.stroke(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.08), .white.opacity(0.22)],
                                                startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8)
                        .allowsHitTesting(false)
                }
        }
    }

    /// A panel that holds rows. Lighter to draw than live glass, so long lists stay smooth.
    func panel(_ radius: CGFloat = Radius.panel) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background {
            shape.fill(LinearGradient(colors: [.white.opacity(0.17), .white.opacity(0.07), .white.opacity(0.11)], startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .overlay {
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.07), .white.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8)
                .allowsHitTesting(false)
        }
    }

    /// The thin lit rim on every poster.
    func rim(_ radius: CGFloat = Radius.card) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return clipShape(shape).overlay { shape.strokeBorder(.white.opacity(0.16), lineWidth: 0.7).allowsHitTesting(false) }
    }

    @ViewBuilder
    func whenOn<V: View>(_ on: Bool, @ViewBuilder _ change: (Self) -> V) -> some View {
        if on { change(self) } else { self }
    }
}

/// The one loud button on a page.
struct MainButton: ButtonStyle {
    var wide = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.action)
            .foregroundStyle(.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, Space.l)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: 56)
            .background {
                Capsule().fill(LinearGradient(colors: [.white, Color(white: 0.84)], startPoint: .top, endPoint: .bottom))
                    .shadow(color: .white.opacity(enabled ? 0.3 : 0), radius: 18, y: 5)
            }
            .opacity(enabled ? 1 : 0.5)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

/// A round glass button with one symbol.
struct GlassCircle: View {
    let symbol: String
    let label: String
    var size: CGFloat = 48
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size, height: size)
                .contentShape(Circle())
                .glass(Circle(), touch: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Platinum when on, dark glass when off.
struct PlatinumSwitch: ToggleStyle {
    /// Without its name, for rows that already show it.
    var bare = false
    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(.spring(duration: 0.28)) { configuration.isOn.toggle() }
        } label: {
            HStack(spacing: Space.m) {
                if !bare { configuration.label.frame(maxWidth: .infinity, alignment: .leading) }
                Capsule()
                    .fill(configuration.isOn
                          ? AnyShapeStyle(LinearGradient(colors: [Color(white: 0.96), Color(white: 0.72)], startPoint: .top, endPoint: .bottom))
                          : AnyShapeStyle(Color.white.opacity(0.16)))
                    .overlay { Capsule().strokeBorder(.white.opacity(configuration.isOn ? 0.6 : 0.2), lineWidth: 0.7) }
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(configuration.isOn ? Color(white: 0.09) : Color(white: 0.82)).padding(3)
                    }
                    .frame(width: 48, height: 28)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: configuration.isOn)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch) }
    }
}

/// A thin bar that shows how far something is.
struct Meter: View {
    var value: Double
    var height: CGFloat = 4
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18))
                Capsule().fill(.white)
                    .frame(width: value > 0 ? max(height, g.size.width * min(1, value)) : 0)
                    .shadow(color: .white.opacity(0.55), radius: 5)
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue("\(Int(min(1, max(0, value)) * 100)) percent")
    }
}
