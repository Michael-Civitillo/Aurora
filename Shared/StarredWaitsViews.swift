import AuroraCore
import SwiftUI
import WidgetKit

/// What the starred waits widget has to show. The app draws it too, on the page about
/// the widget.
enum StarredWaitsState: Hashable {
    /// The waits, and whether they are too old to go by.
    case waits(StarredWaits, isOld: Bool)
    /// The family hasn't starred a ride.
    case noStars
    /// The app hasn't been opened since the widget came with it.
    case notSetUp
    /// The feed can't be reached, and there is nothing from before.
    case offline

    /// The name widgets of this kind go by, for reloading them.
    static let widgetKind = "StarredWaits"
}

/// Where the widget is, and so how much room it has.
enum StarredWaitsSize: Hashable {
    case small
    case medium
    case large
    /// Under the clock on the Lock Screen.
    case lockScreen
    /// The one line above the clock.
    case inline
}

/// The starred rides with their waits, at any size. `refresh` is the button that asks for
/// new waits, which only works on a widget.
struct StarredWaitsContent<Refresh: View>: View {
    let state: StarredWaitsState
    let size: StarredWaitsSize
    var thresholds = WaitBandThresholds()
    var timeStyle = TimeStyle.system
    @ViewBuilder let refresh: () -> Refresh

    var body: some View {
        switch state {
        case .waits(let waits, let isOld):
            switch size {
            case .small, .medium, .large: board(waits, isOld: isOld)
            case .lockScreen: lockScreen(waits, isOld: isOld)
            case .inline: Text(line(waits))
            }
        case .noStars:
            message("Star your rides", detail: "Tap the star beside a ride in Aurora to see its wait here.")
        case .notSetUp:
            message("Open Aurora once", detail: "Your starred rides show here after that.")
        case .offline:
            message("No waits right now", detail: "They come back when the feed can be reached.")
        }
    }

    // MARK: Home Screen

    private func board(_ waits: StarredWaits, isOld: Bool) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Image(systemName: "star.fill")
                    .foregroundStyle(Color(PaletteColor.sunshine))
                    .accessibilityHidden(true)
                Text(size == .small ? "Waits" : "Starred waits")
                    .fontWeight(.bold)
                Spacer(minLength: 4)
                Text(time(waits))
                    .foregroundStyle(isOld ? AnyShapeStyle(Color(PaletteColor.tangerine)) : AnyShapeStyle(Color.white.opacity(0.7)))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                refresh()
            }
            .font(.caption)
            switch size {
            case .medium where waits.rides.count > 3:
                HStack(alignment: .top, spacing: 14) {
                    column(Array(waits.rides.prefix(3)))
                    column(Array(waits.rides.dropFirst(3).prefix(3)))
                }
            case .large:
                column(Array(waits.rides.prefix(7)), showsPark: true)
            default:
                column(Array(waits.rides.prefix(3)), showsPark: size == .medium)
            }
            Spacer(minLength: 0)
        }
        // Old waits fade, so nobody sets off for a short line that was.
        .opacity(isOld ? 0.7 : 1)
        .foregroundStyle(.white)
        .fitsWidget()
    }

    private func column(_ rides: [StarredWaits.Ride], showsPark: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(rides) { ride in
                HStack(spacing: 9) {
                    WaitChip(ride: ride, thresholds: thresholds)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(ride.shortName)
                            .font(.caption.weight(.semibold))
                            .lineLimit(showsPark ? 1 : 2)
                            .minimumScaleFactor(0.85)
                        if showsPark {
                            Text(ParkDayFinder.shortName(ride.parkName))
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.7))
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(height: 29)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(ride.shortName), \(ride.spokenWait)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Lock Screen

    private func lockScreen(_ waits: StarredWaits, isOld: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(waits.rides.prefix(isOld ? 2 : 3)) { ride in
                HStack(spacing: 6) {
                    Text(ride.wait.map(String.init) ?? "–")
                        .fontWeight(.heavy)
                        .monospacedDigit()
                        .frame(minWidth: 26, alignment: .trailing)
                        .widgetAccentable()
                    Text(ride.shortName)
                        .fontWeight(.medium)
                        .lineLimit(1)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(ride.shortName), \(ride.spokenWait)")
            }
            if isOld {
                Text("As of \(time(waits))")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 15))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "25 min Slinky Dog Dash", for the first ride with a wait.
    private func line(_ waits: StarredWaits) -> String {
        guard let ride = waits.rides.first(where: { $0.wait != nil }), let wait = ride.wait else { return "No waits right now" }
        return "\(wait) min \(ride.shortName)"
    }

    // MARK: Nothing to show

    @ViewBuilder
    private func message(_ title: String, detail: String) -> some View {
        if size == .inline {
            Text(title)
        } else {
            VStack(alignment: .leading, spacing: 3) {
                Label(title, systemImage: "star.fill")
                    .font(.headline)
                    .minimumScaleFactor(0.7)
                Text(detail)
                    .font(.caption)
                    .opacity(0.8)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(size == .lockScreen ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.white))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .fitsWidget()
        }
    }

    private func time(_ waits: StarredWaits) -> String {
        ClockText.time(waits.updatedAt, style: timeStyle)
    }
}

private extension View {
    /// A widget's rows stay the size they are, with room for a ride's name on two lines. Any
    /// bigger, and there would be room for only the first few letters.
    func fitsWidget() -> some View {
        dynamicTypeSize(...DynamicTypeSize.large)
    }
}

/// A ride's wait on a block of its color, or a symbol for why there is none. Where iOS
/// draws widgets in one color, a filled block would hide its number, so it is outlined.
private struct WaitChip: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let ride: StarredWaits.Ride
    let thresholds: WaitBandThresholds

    var body: some View {
        let isFilled = renderingMode == .fullColor && (ride.wait != nil || ride.status == .down)
        Group {
            if let wait = ride.wait {
                Text("\(wait)")
                    .font(.system(size: 17, weight: .heavy))
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .bold))
            }
        }
        .foregroundStyle(isFilled ? Color.black.opacity(0.8) : Color.white.opacity(ride.wait == nil ? 0.7 : 1))
        .frame(width: 40, height: 29)
        .background {
            let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
            if isFilled {
                shape.fill(ride.wait.map { thresholds.band(forMinutes: $0).color } ?? Color(PaletteColor.tangerine))
            } else {
                shape.strokeBorder(.white.opacity(0.35), lineWidth: 1)
            }
        }
        .widgetAccentable()
    }

    private var symbol: String {
        switch ride.status {
        case .operating: "checkmark"
        case .down: "exclamationmark.triangle.fill"
        case .refurbishment: "wrench.and.screwdriver.fill"
        case .closed: "moon.zzz.fill"
        case .unknown: "minus"
        }
    }
}

/// The evening sky behind the widget on the Home Screen.
enum StarredWaitsBackground {
    static let sky = LinearGradient(
        colors: ["#070B24", "#16245A", "#2A1A57"].compactMap { RGBColor(hex: $0).map { Color($0) } },
        startPoint: .top,
        endPoint: .bottom
    )
}

extension StarredWaits.Ride {
    /// The name without trademark signs and slashes, which take up room a widget lacks:
    /// "TRON Lightcycle Run".
    var shortName: String {
        SpokenAnswers.spokenName(name)
    }

    /// "25 minute wait", or why there is none, for VoiceOver.
    var spokenWait: String {
        if let wait { return wait == 0 ? "no wait" : "\(wait) minute wait" }
        return switch status {
        case .operating: "open, no wait posted"
        case .down: "temporarily down"
        case .closed: "closed"
        case .refurbishment: "closed for refurbishment"
        case .unknown: "no wait known"
        }
    }
}

extension StarredWaits {
    /// Made-up waits, for choosing the widget and for the demo.
    static func sample(at now: Date = Date()) -> StarredWaits {
        func ride(_ name: String, _ park: String, _ wait: Int?, status: OperatingStatus = .operating) -> Ride {
            Ride(id: name, name: name, parkName: park, status: status, wait: wait)
        }
        return StarredWaits(
            rides: [
                ride("TRON Lightcycle / Run", "Magic Kingdom Park", 85),
                ride("Seven Dwarfs Mine Train", "Magic Kingdom Park", 55),
                ride("Slinky Dog Dash", "Disney's Hollywood Studios", 35),
                ride("Jurassic World VelociCoaster", "Universal Islands of Adventure", 25),
                ride("Mario Kart: Bowser's Challenge", "Universal Epic Universe", 10),
                ride("Test Track", "EPCOT", nil, status: .down),
            ],
            updatedAt: now
        )
    }
}
