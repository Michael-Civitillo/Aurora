import Foundation
import Testing
@testable import AuroraCore

@Suite struct ReadableColorTests {
    @Test func contrastMatchesTheGuidelines() {
        #expect(abs(RGBColor.black.contrast(with: .white) - 21) < 0.001)
        #expect(RGBColor.white.contrast(with: .white) == 1)
        // A mid gray against white, as published tools give it.
        let gray = RGBColor(hex: "#767676")!
        #expect(abs(gray.contrast(with: .white) - 4.54) < 0.01)
        #expect(gray.contrast(with: .white) == RGBColor.white.contrast(with: gray))
    }

    @Test func mixingBlendsComponentByComponent() {
        let half = RGBColor.black.mixed(with: .white, amount: 0.5)
        #expect(half == RGBColor(red: 0.5, green: 0.5, blue: 0.5))
        #expect(PaletteColor.coral.rgb.mixed(with: .white, amount: 0) == PaletteColor.coral.rgb)
        #expect(PaletteColor.coral.rgb.mixed(with: .white, amount: 3) == .white)
    }

    @Test func lightnessChangesKeepTheHue() {
        let coral = PaletteColor.coral.rgb
        #expect(coral.withLightness(1) == .white)
        #expect(coral.withLightness(0) == .black)
        // Coral is hue 0 with full saturation and lightness 0.71.
        let deep = coral.withLightness(0.25)
        #expect(abs(deep.red - 0.5) < 0.01)
        #expect(abs(deep.green - 0) < 0.01)
        #expect(abs(deep.blue - 0) < 0.01)
        // Every palette color comes back unchanged at its own lightness.
        for color in PaletteColor.allCases {
            let rgb = color.rgb
            let own = (max(rgb.red, rgb.green, rgb.blue) + min(rgb.red, rgb.green, rgb.blue)) / 2
            let same = rgb.withLightness(own)
            #expect(abs(same.red - rgb.red) < 0.002 && abs(same.green - rgb.green) < 0.002 && abs(same.blue - rgb.blue) < 0.002, "\(color)")
        }
        let gray = RGBColor(hex: "#808080")!
        #expect(gray.withLightness(0.2) == RGBColor(red: 0.2, green: 0.2, blue: 0.2))
    }

    @Test func readableColorsReachTheMinimum() {
        let sunshine = PaletteColor.sunshine.rgb
        #expect(sunshine.contrast(with: .white) < 4.5)
        let deeper = sunshine.readable(on: .white, movingToward: .black)
        #expect(deeper.contrast(with: .white) >= 4.5)
        // Colors that already read are left alone.
        #expect(RGBColor.black.readable(on: .white, movingToward: .black) == .black)
    }

    @Test func everyTileColorWashKeepsTextReadable() {
        for color in PaletteColor.allCases {
            let dark = CardSurface.dark.mixed(with: color.rgb, amount: color.darkWashOpacity)
            let light = CardSurface.light.mixed(with: color.rgb, amount: color.lightWashOpacity)
            #expect(CardSurface.darkText.contrast(with: dark) >= 7, "White text on a \(color) tile")
            #expect(CardSurface.lightText.contrast(with: light) >= 7, "Dark text on a \(color) tile")
            #expect(color.darkWashOpacity > 0.2, "A \(color) tile should still look \(color)")
            #expect(color.lightWashOpacity > 0.2, "A \(color) tile should still look \(color)")
        }
        // Bright colors get a lighter wash on dark themes than deep ones do.
        #expect(PaletteColor.sunshine.darkWashOpacity < PaletteColor.grape.darkWashOpacity)
    }

    @Test func everyColorHasReadableInk() {
        for color in PaletteColor.allCases {
            let light = CardSurface.light.mixed(with: color.rgb, amount: color.lightWashOpacity)
            let dark = CardSurface.dark.mixed(with: color.rgb, amount: color.darkWashOpacity)
            #expect(color.inkOnLight.contrast(with: light) >= 4.5, "\(color) text on a light card")
            #expect(color.inkOnDark.contrast(with: dark) >= 4.5, "\(color) text on a dark card")
            // Ink on a plain card reads too.
            #expect(color.inkOnLight.contrast(with: CardSurface.light) >= 4.5)
            #expect(color.inkOnDark.contrast(with: CardSurface.dark) >= 4.5)
        }
        // Ink stays recognizably its color: darker on light cards, lighter on dark ones.
        #expect(PaletteColor.sunshine.inkOnLight.relativeLuminance < PaletteColor.sunshine.rgb.relativeLuminance)
        #expect(PaletteColor.grape.inkOnDark.relativeLuminance > PaletteColor.grape.rgb.relativeLuminance)
    }
}
