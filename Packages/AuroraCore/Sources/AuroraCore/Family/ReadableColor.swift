import Foundation

// Aurora draws colored text and tinted cards on themes both light and dark. These
// helpers work out shades that stay readable, so the app never has to guess.

extension RGBColor {
    public static let white = RGBColor(red: 1, green: 1, blue: 1)
    public static let black = RGBColor(red: 0, green: 0, blue: 0)

    /// Relative luminance as the Web Content Accessibility Guidelines define it, from 0
    /// for black to 1 for white.
    public var relativeLuminance: Double {
        func linear(_ component: Double) -> Double {
            component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// How well one color reads on the other, from 1 (not at all) to 21 (black on white).
    /// Text needs 4.5 to read comfortably.
    public func contrast(with other: RGBColor) -> Double {
        let lighter = max(relativeLuminance, other.relativeLuminance)
        let darker = min(relativeLuminance, other.relativeLuminance)
        return (lighter + 0.05) / (darker + 0.05)
    }

    /// Blends toward another color: 0 keeps this color and 1 gives the other.
    public func mixed(with other: RGBColor, amount: Double) -> RGBColor {
        let amount = min(max(amount, 0), 1)
        return RGBColor(
            red: red + (other.red - red) * amount,
            green: green + (other.green - green) * amount,
            blue: blue + (other.blue - blue) * amount
        )
    }

    /// The same hue and saturation at another lightness, from 0 (black) to 1 (white).
    public func withLightness(_ lightness: Double) -> RGBColor {
        let maximum = max(red, green, blue)
        let minimum = min(red, green, blue)
        let currentLightness = (maximum + minimum) / 2
        let delta = maximum - minimum
        let saturation = delta == 0 ? 0 : delta / (1 - abs(2 * currentLightness - 1))
        var hue = 0.0
        if delta > 0 {
            if maximum == red {
                hue = ((green - blue) / delta).truncatingRemainder(dividingBy: 6)
            } else if maximum == green {
                hue = (blue - red) / delta + 2
            } else {
                hue = (red - green) / delta + 4
            }
            hue = (hue < 0 ? hue + 6 : hue) / 6
        }
        let lightness = min(max(lightness, 0), 1)
        let chroma = (1 - abs(2 * lightness - 1)) * min(saturation, 1)
        let section = hue * 6
        let second = chroma * (1 - abs(section.truncatingRemainder(dividingBy: 2) - 1))
        let (r, g, b): (Double, Double, Double) = switch Int(section) % 6 {
        case 0: (chroma, second, 0)
        case 1: (second, chroma, 0)
        case 2: (0, chroma, second)
        case 3: (0, second, chroma)
        case 4: (second, 0, chroma)
        default: (chroma, 0, second)
        }
        let offset = lightness - chroma / 2
        return RGBColor(red: r + offset, green: g + offset, blue: b + offset)
    }

    /// This color, moved toward `target` in small steps until it reads on `background`
    /// with at least the `minimum` contrast. Colors that already read are unchanged.
    public func readable(on background: RGBColor, movingToward target: RGBColor, minimum: Double = 4.5) -> RGBColor {
        var amount = 0.0
        var color = self
        while color.contrast(with: background) < minimum, amount < 1 {
            amount = min(amount + 0.04, 1)
            color = mixed(with: target, amount: amount)
        }
        return color
    }
}

/// The frosted cards Aurora draws on, as plain colors, for working out contrast.
public enum CardSurface {
    /// A card on a dark theme.
    public static let dark = RGBColor(hex: "#2A2A31")!
    /// A card on a light theme.
    public static let light = RGBColor(hex: "#F4F4F7")!

    /// Text on a card: white on dark themes, near-black on light ones.
    public static let darkText = RGBColor.white
    public static let lightText = RGBColor(hex: "#111111")!
}

extension PaletteColor {
    /// How strongly a dark card may be washed with this color while white text on it
    /// keeps a contrast of 7. Bright colors such as sunshine get a lighter wash.
    public var darkWashOpacity: Double {
        Self.washes[self]?.dark ?? Self.darkWash(of: rgb)
    }

    /// The same for a light card and dark text.
    public var lightWashOpacity: Double {
        Self.washes[self]?.light ?? Self.lightWash(of: rgb)
    }

    private struct Wash: Sendable {
        let dark: Double
        let light: Double
    }

    /// Every color's wash strengths, worked out once. Each is a search of up to 50 steps,
    /// and cards ask for them every time they draw.
    private static let washes: [PaletteColor: Wash] = Dictionary(uniqueKeysWithValues: allCases.map {
        ($0, Wash(dark: darkWash(of: $0.rgb), light: lightWash(of: $0.rgb)))
    })

    private static func darkWash(of color: RGBColor) -> Double {
        strongestWash(of: color, on: CardSurface.dark, text: CardSurface.darkText, cap: 0.5)
    }

    private static func lightWash(of color: RGBColor) -> Double {
        strongestWash(of: color, on: CardSurface.light, text: CardSurface.lightText, cap: 0.45)
    }

    /// This color for text and symbols on a light card, deepened until it reads even
    /// where the card's wash of color is strongest.
    public var inkOnLight: RGBColor {
        let background = CardSurface.light.mixed(with: rgb, amount: lightWashOpacity)
        // Deepening along the color's own hue keeps it vivid, where black would muddy it.
        return rgb.readable(on: background, movingToward: rgb.withLightness(0.12))
    }

    /// This color for text and symbols on a dark card, lightened until it reads.
    public var inkOnDark: RGBColor {
        let background = CardSurface.dark.mixed(with: rgb, amount: darkWashOpacity)
        return rgb.readable(on: background, movingToward: rgb.withLightness(0.94))
    }

    private static func strongestWash(of color: RGBColor, on surface: RGBColor, text: RGBColor, cap: Double) -> Double {
        var opacity = cap
        while opacity > 0, text.contrast(with: surface.mixed(with: color, amount: opacity)) < 7 {
            opacity -= 0.01
        }
        return max(opacity, 0)
    }
}
