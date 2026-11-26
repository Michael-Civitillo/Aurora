import AuroraCore
import SwiftUI

extension Color {
    init(_ rgb: RGBColor) {
        self.init(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    init(_ palette: PaletteColor) {
        self.init(palette.rgb)
    }

    fileprivate static func hex(_ value: String) -> Color {
        Color(RGBColor(hex: value) ?? RGBColor(red: 0.5, green: 0.5, blue: 0.5))
    }
}

/// A look for the hub: a sky gradient and the soft lights that drift across it.
///
/// To add a theme, define another static value here and append it to `all`.
struct AuroraTheme: Identifiable, Hashable {
    let id: String
    let name: String
    /// Sky colors from top to bottom.
    let sky: [Color]
    /// Lights that drift slowly across the sky.
    let lights: [Color]
    /// True when the sky is dark, so cards and text switch to their dark appearance.
    let isDark: Bool

    static let aurora = AuroraTheme(
        id: "aurora",
        name: "Northern Lights",
        sky: [.hex("#070B24"), .hex("#16245A"), .hex("#2A1A57")],
        lights: [.hex("#1DD1A1"), .hex("#48DBFB"), .hex("#C56CF0"), .hex("#7D5FFF")],
        isDark: true
    )

    static let sunrise = AuroraTheme(
        id: "sunrise",
        name: "Sunrise",
        sky: [.hex("#FFD3A5"), .hex("#FFAAA6"), .hex("#FD8BB4")],
        lights: [.hex("#FECA57"), .hex("#FF9F43"), .hex("#FF7EB6"), .hex("#FFFFFF")],
        isDark: false
    )

    static let lagoon = AuroraTheme(
        id: "lagoon",
        name: "Lagoon",
        sky: [.hex("#04364A"), .hex("#0A6E7C"), .hex("#0B8A8F")],
        lights: [.hex("#48DBFB"), .hex("#1DD1A1"), .hex("#9BDB4D"), .hex("#2E86DE")],
        isDark: true
    )

    static let candy = AuroraTheme(
        id: "candy",
        name: "Candy",
        sky: [.hex("#E8F6FF"), .hex("#FFE3F1"), .hex("#FFF4D6")],
        lights: [.hex("#FF7EB6"), .hex("#48DBFB"), .hex("#FECA57"), .hex("#C56CF0")],
        isDark: false
    )

    static let all = [aurora, sunrise, lagoon, candy]

    static func named(_ id: String) -> AuroraTheme {
        all.first { $0.id == id } ?? .aurora
    }
}

/// The hub's backdrop: a sky gradient with slow-moving glows.
///
/// It redraws five times a second, which is enough for motion this slow and keeps an
/// always-on iPad cool. With Reduce Motion on, it stays still.
struct AuroraBackground: View {
    let theme: AuroraTheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            sky(at: 0)
        } else {
            TimelineView(.periodic(from: .now, by: 0.2)) { timeline in
                sky(at: timeline.date.timeIntervalSinceReferenceDate)
            }
        }
    }

    private func sky(at time: TimeInterval) -> some View {
        ZStack {
            LinearGradient(colors: theme.sky, startPoint: .top, endPoint: .bottom)
            ForEach(Array(theme.lights.enumerated()), id: \.offset) { index, color in
                glow(color, index: index, time: time)
            }
        }
        .ignoresSafeArea()
    }

    private func glow(_ color: Color, index: Int, time: TimeInterval) -> some View {
        let phase = time / (48 + Double(index) * 13) + Double(index) * 1.7
        let center = UnitPoint(x: 0.5 + 0.42 * cos(phase), y: 0.38 + 0.3 * sin(phase * 1.3))
        return RadialGradient(
            colors: [color.opacity(theme.isDark ? 0.5 : 0.6), color.opacity(0)],
            center: center,
            startRadius: 0,
            endRadius: 560
        )
        .blendMode(theme.isDark ? .screen : .normal)
    }
}

/// Secondary text and icons that stay visible on every surface.
///
/// SwiftUI draws `.secondary` with vibrancy when it sits on a material. A scroll view
/// placed on a material breaks that effect, and the text inside it disappears. This
/// style resolves to a plain color instead, so use `.subdued` wherever you would
/// reach for `.secondary`.
struct SubduedStyle: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color {
        environment.colorScheme == .dark ? Color(white: 1, opacity: 0.62) : Color(white: 0, opacity: 0.56)
    }
}

extension ShapeStyle where Self == SubduedStyle {
    static var subdued: SubduedStyle { SubduedStyle() }
}

extension View {
    /// The frosted, rounded panel every tile and screen section sits on.
    func hubCard(cornerRadius: CGFloat = 28) -> some View {
        self
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(.white.opacity(0.14), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.16), radius: 16, y: 8)
    }
}

extension WaitBand {
    /// The color a wait of this length is shown in.
    var color: Color {
        switch self {
        case .walkOn: Color(PaletteColor.mint)
        case .short: Color(PaletteColor.lime)
        case .moderate: Color(PaletteColor.sunshine)
        case .long: Color(PaletteColor.tangerine)
        case .extreme: Color(PaletteColor.coral)
        }
    }
}
