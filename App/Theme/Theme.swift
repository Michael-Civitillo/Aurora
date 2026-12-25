import AuroraCore
import os
import SwiftUI
import UIKit

extension Color {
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
    /// True while something opaque covers the sky, such as the night clock. It holds
    /// still then instead of redrawing unseen.
    var isPaused = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let reach = Self.reach(in: proxy.size)
            if reduceMotion {
                sky(at: 0, reach: reach)
            } else {
                TimelineView(.animation(minimumInterval: 0.2, paused: isPaused)) { timeline in
                    sky(at: timeline.date.timeIntervalSinceReferenceDate, reach: reach)
                }
            }
        }
        .ignoresSafeArea()
    }

    /// How far each glow reaches. It goes by the size of the sky, so a phone and a sheet have
    /// as much dark between the glows as an iPad does. Glows of an iPad's size would flood
    /// them, and the words that sit right on the sky would be hard to read.
    private static func reach(in size: CGSize) -> CGFloat {
        min(560, 0.557 * (size.width * size.height).squareRoot())
    }

    private func sky(at time: TimeInterval, reach: CGFloat) -> some View {
        ZStack {
            LinearGradient(colors: theme.sky, startPoint: .top, endPoint: .bottom)
            ForEach(Array(theme.lights.enumerated()), id: \.offset) { index, color in
                glow(color, index: index, time: time, reach: reach)
            }
        }
    }

    private func glow(_ color: Color, index: Int, time: TimeInterval, reach: CGFloat) -> some View {
        let phase = time / (48 + Double(index) * 13) + Double(index) * 1.7
        let center = UnitPoint(x: 0.5 + 0.42 * cos(phase), y: 0.38 + 0.3 * sin(phase * 1.3))
        return RadialGradient(
            colors: [color.opacity(theme.isDark ? 0.5 : 0.6), color.opacity(0)],
            center: center,
            startRadius: 0,
            endRadius: reach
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

// MARK: Color that reads

extension UIColor {
    convenience init(_ rgb: RGBColor) {
        self.init(red: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
    }
}

extension PaletteColor {
    /// This color for text and symbols: deepened on light themes and lightened on dark
    /// ones, so it reads on every card, even where a card is washed with color.
    var ink: Color {
        Self.inks[self] ?? Color(rgb)
    }

    private static let inks: [PaletteColor: Color] = Dictionary(uniqueKeysWithValues: allCases.map { color in
        let light = UIColor(color.inkOnLight)
        let dark = UIColor(color.inkOnDark)
        return (color, Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light }))
    })
}

extension Color {
    /// The gold of a starred ride. On a light theme it is deepened to amber, since a bright
    /// yellow star all but disappears on a pale card.
    static let star: Color = {
        let bright = UIColor(PaletteColor.sunshine.rgb)
        let deep = UIColor(red: 0.69, green: 0.42, blue: 0, alpha: 1)
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? bright : deep })
    }()
}

/// Any color as text or a symbol, adjusted the same way as `PaletteColor.ink` until it
/// reads on the cards of the current theme.
struct InkStyle: ShapeStyle {
    let color: Color

    func resolve(in environment: EnvironmentValues) -> Color {
        let isDark = environment.colorScheme == .dark
        let resolved = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: isDark ? .dark : .light))
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return color }
        let key = InkKey(red: red, green: green, blue: blue, isDark: isDark)
        if let kept = Self.inks.withLock({ $0[key] }) { return kept }
        let rgb = RGBColor(red: red, green: green, blue: blue)
        // A card washed with the same color sits a little closer to the text.
        let background = (isDark ? CardSurface.dark : CardSurface.light).mixed(with: rgb, amount: 0.2)
        let target = rgb.withLightness(isDark ? 0.94 : 0.12)
        let ink = Color(rgb.readable(on: background, movingToward: target))
        Self.inks.withLock { $0[key] = ink }
        return ink
    }

    /// Inks already worked out. The app draws text in only a few colors, so each is
    /// worked out once for each theme rather than every time the text draws.
    private static let inks = OSAllocatedUnfairLock(initialState: [InkKey: Color]())
}

/// A color, to the nearest of 256 steps a channel, on a light or dark theme.
private struct InkKey: Hashable, Sendable {
    let red: Int
    let green: Int
    let blue: Int
    let isDark: Bool

    init(red: CGFloat, green: CGFloat, blue: CGFloat, isDark: Bool) {
        self.red = Int((red * 255).rounded())
        self.green = Int((green * 255).rounded())
        self.blue = Int((blue * 255).rounded())
        self.isDark = isDark
    }
}

extension ShapeStyle where Self == InkStyle {
    /// A color as text, in a shade that reads on this theme's cards.
    static func ink(_ color: Color) -> InkStyle { InkStyle(color: color) }
}

// MARK: The accent color

/// A switch in the accent color itself. The tint is that color's ink, for text, which on a
/// dark theme is too pale to set a switch's white knob apart.
struct AccentToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration)
            .tint(Color(PaletteColor.grape))
    }
}

extension View {
    /// A filled button in the accent color itself, which white text reads on.
    func prominentButtonStyle() -> some View {
        buttonStyle(.borderedProminent)
            .tint(Color(PaletteColor.grape))
    }

    /// For a button in the title bar of a screen that sits on the sky. A color can get lost
    /// over the sky's brighter lights, so these are plain white, or black on a light theme.
    func skyBarButton() -> some View {
        tint(Color.primary)
    }
}

// MARK: Cards

private struct HubTintKey: EnvironmentKey {
    static let defaultValue: PaletteColor? = nil
}

extension EnvironmentValues {
    /// The color of the screen a view is on. Cards on it take on a soft wash of it.
    var hubTint: PaletteColor? {
        get { self[HubTintKey.self] }
        set { self[HubTintKey.self] = newValue }
    }
}

/// A soft glow of color across a card, strongest at its top-left corner. Its strength
/// comes from `PaletteColor.darkWashOpacity` and `lightWashOpacity`, which keep text on
/// it readable, so bright colors such as sunshine wash more lightly than deep ones.
struct TintWash: View {
    let tint: PaletteColor
    /// 1 for a tile on the home board, less for the cards inside a screen.
    var strength: Double = 1
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let peak = (colorScheme == .dark ? tint.darkWashOpacity : tint.lightWashOpacity) * strength
        let color = Color(tint)
        EllipticalGradient(
            stops: [
                .init(color: color.opacity(peak), location: 0),
                .init(color: color.opacity(peak * 0.4), location: 0.55),
                .init(color: color.opacity(peak * 0.18), location: 1),
            ],
            center: .topLeading,
            startRadiusFraction: 0,
            endRadiusFraction: 1.25
        )
    }
}

private struct HubCard: ViewModifier {
    @Environment(\.hubTint) private var screenTint
    @Environment(\.colorScheme) private var colorScheme
    let cornerRadius: CGFloat
    let tint: PaletteColor?
    let strength: Double?

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let isDark = colorScheme == .dark
        let wash = tint ?? screenTint
        content
            .background {
                ZStack {
                    shape.fill(.regularMaterial)
                    if let wash {
                        TintWash(tint: wash, strength: strength ?? (tint == nil ? 0.55 : 1))
                            .clipShape(shape)
                    }
                }
            }
            .overlay {
                // A brighter top edge, as light catches the rim of a pane of glass.
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(isDark ? 0.3 : 0.85), .white.opacity(isDark ? 0.06 : 0.3)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
            }
            // A tile glows softly in its own color; other cards cast a plain shadow.
            .shadow(
                color: tint.map { Color($0).opacity(isDark ? 0.3 : 0.26) } ?? Color.black.opacity(isDark ? 0.22 : 0.12),
                radius: tint == nil ? 16 : 20,
                y: tint == nil ? 8 : 10
            )
    }
}

extension View {
    /// The frosted, rounded panel every tile and screen section sits on. A tint washes it
    /// with color; without one, it takes on the color of the screen it is on, if any.
    func hubCard(cornerRadius: CGFloat = 28, tint: PaletteColor? = nil, strength: Double? = nil) -> some View {
        modifier(HubCard(cornerRadius: cornerRadius, tint: tint, strength: strength))
    }
}

// MARK: Narrow screens

private struct AdaptivePadding: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass
    let regular: CGFloat

    func body(content: Content) -> some View {
        content.padding(sizeClass == .compact ? min(regular, 16) : regular)
    }
}

extension View {
    /// Padding that tightens on a phone: the given amount on an iPad, and at most 16
    /// points where the screen is narrow, so content keeps its room.
    func adaptivePadding(_ regular: CGFloat = 24) -> some View {
        modifier(AdaptivePadding(regular: regular))
    }
}

// MARK: Icons

/// A symbol on a rounded square of color, like the icons in the iPad's Settings app.
/// Light colors such as sunshine get a dark symbol, so it stays clear.
struct IconChip: View {
    let symbol: String
    let color: Color
    let darkSymbol: Bool
    let size: CGFloat

    init(symbol: String, tint: PaletteColor, size: CGFloat = 34) {
        self.symbol = symbol
        color = Color(tint)
        darkSymbol = tint.rgb.prefersDarkText
        self.size = size
    }

    init(symbol: String, color: Color, darkSymbol: Bool = false, size: CGFloat = 34) {
        self.symbol = symbol
        self.color = color
        self.darkSymbol = darkSymbol
        self.size = size
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        Image(systemName: symbol)
            .font(.system(size: size * 0.47, weight: .bold))
            .foregroundStyle(darkSymbol ? Color.black.opacity(0.72) : Color.white)
            .frame(width: size, height: size)
            .background {
                shape
                    .fill(color)
                    .overlay {
                        shape.fill(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0)], startPoint: .top, endPoint: .bottom))
                    }
            }
            .accessibilityHidden(true)
    }
}

/// A heading inside a screen, its symbol in the screen's color.
struct SectionTitle: View {
    @Environment(\.hubTint) private var tint
    let title: String
    let symbol: String

    init(_ title: String, symbol: String) {
        self.title = title
        self.symbol = symbol
    }

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(tint?.ink ?? Color.primary)
        }
        .font(.title3.weight(.bold))
        .accessibilityAddTraits(.isHeader)
    }
}

/// A row title in Settings, with its icon on a chip of color.
struct SettingsLabel: View {
    let title: String
    let chip: IconChip

    init(_ title: String, symbol: String, tint: PaletteColor) {
        self.title = title
        chip = IconChip(symbol: symbol, tint: tint, size: 30)
    }

    init(_ title: String, symbol: String, color: Color) {
        self.title = title
        chip = IconChip(symbol: symbol, color: color, size: 30)
    }

    var body: some View {
        Label {
            Text(title)
        } icon: {
            chip
        }
    }
}
