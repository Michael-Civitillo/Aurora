import AuroraCore
import SwiftUI

extension Color {
    init(_ rgb: RGBColor) {
        self.init(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    init(_ palette: PaletteColor) {
        self.init(palette.rgb)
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
