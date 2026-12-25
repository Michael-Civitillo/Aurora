import AuroraCore
import SwiftUI

extension WeatherAlert.Kind {
    var symbol: String {
        switch self {
        case .tornado: "tornado"
        case .tropical: "hurricane"
        case .thunderstorm: "cloud.bolt.rain.fill"
        case .flood: "water.waves"
        case .heat: "thermometer.sun.fill"
        case .winter: "snowflake"
        case .wind: "wind"
        case .fire: "flame.fill"
        case .fog: "cloud.fog.fill"
        case .marine: "water.waves"
        case .general: "exclamationmark.triangle.fill"
        }
    }
}

extension WeatherAlert.Severity {
    var color: Color {
        switch self {
        case .extreme: Color(red: 0.86, green: 0.12, blue: 0.2)
        case .severe: Color(PaletteColor.coral)
        case .moderate: Color(PaletteColor.tangerine)
        case .minor, .unknown: Color(PaletteColor.sunshine)
        }
    }

    /// White reads on red; the orange and yellow of lesser warnings need dark text.
    var textColor: Color {
        switch self {
        case .extreme, .severe: .white
        case .moderate, .minor, .unknown: Color.black.opacity(0.85)
        }
    }
}

enum AlertText {
    /// "until 7:45 PM", "until Fri 10 PM", or "from 4 PM", in the place's own time.
    static func timing(of alert: WeatherAlert, now: Date, timeZone: TimeZone, style: TimeStyle) -> String? {
        func when(_ date: Date) -> String {
            let time = ClockText.time(date, style: style, in: timeZone)
            let day = LocalDay(date, in: timeZone)
            guard day != LocalDay(now, in: timeZone) else { return time }
            let weekday = date.formatted(Date.FormatStyle(timeZone: timeZone).weekday(.abbreviated))
            return "\(weekday) \(time)"
        }
        return switch alert.timing(at: now) {
        case .starts(let date): "from \(when(date))"
        case .until(let date): "until \(when(date))"
        case .ongoing: nil
        }
    }
}

/// A warning across the top of the home board. Tapping it opens the weather screen,
/// where the full text and the weather service's advice are.
struct AlertBanner: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.horizontalSizeClass) private var sizeClass
    let store: WeatherStore
    let onTap: () -> Void

    var body: some View {
        // The alert is picked again each minute, so one that has ended comes down on time,
        // even when no refresh gets through.
        TimelineView(.everyMinute) { timeline in
            if let alert = store.bannerAlert(at: timeline.date) {
                button(for: alert, timing: AlertText.timing(of: alert, now: timeline.date, timeZone: timeZone, style: hub.settings.timeStyle))
            }
        }
    }

    private var isCompact: Bool { sizeClass == .compact }

    /// The board's place's own time.
    private var timeZone: TimeZone {
        store.primary?.timeZone ?? .current
    }

    private func button(for alert: WeatherAlert, timing: String?) -> some View {
        // A phone has no room for the warning and when it ends on one line, so there the
        // ending leads the line beneath.
        let title = isCompact ? alert.event : [alert.event, timing].compactMap { $0 }.joined(separator: " ")
        let ending = isCompact ? timing.map { $0.prefix(1).uppercased() + String($0.dropFirst()) } : nil
        let details = [ending, alert.area].compactMap { $0 }
        return Button(action: onTap) {
            HStack(spacing: 16) {
                Image(systemName: alert.kind.symbol)
                    .font(.system(size: 30, weight: .bold))
                    .frame(width: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.title3.weight(.bold))
                        .lineLimit(isCompact ? 2 : 1)
                        .minimumScaleFactor(0.7)
                    ForEach(details, id: \.self) { detail in
                        Text(detail)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                            .opacity(0.95)
                    }
                }
                Spacer(minLength: 8)
                if !isCompact {
                    Text("Details")
                        .font(.headline)
                }
                Image(systemName: "chevron.right")
                    .font(.headline)
            }
            .foregroundStyle(alert.severity.textColor)
            .padding(.horizontal, isCompact ? 16 : 22)
            .noticeCard(
                alert.severity.color.overlay {
                    LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0)], startPoint: .top, endPoint: .bottom)
                },
                glow: alert.severity.color
            )
        }
        .buttonStyle(.plain)
        // The same facts as on screen: what, when and where.
        .accessibilityLabel(["Weather warning: \(alert.event)", timing, alert.area]
            .compactMap { $0 }
            .joined(separator: ", "))
        .accessibilityHint("Opens the weather screen.")
    }
}

/// Every alert for a place, with the weather service's description and advice.
struct AlertList: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.dynamicTypeSize) private var typeSize
    let alerts: [WeatherAlert]
    let timeZone: TimeZone
    let now: Date

    var body: some View {
        if !alerts.isEmpty {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(alerts) { alert in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 12) {
                            Image(systemName: alert.kind.symbol)
                                .font(.title2.weight(.bold))
                                .foregroundStyle(alert.severity.color)
                                .frame(minWidth: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(alert.event)
                                    .font(.title3.weight(.bold))
                                Text([AlertText.timing(of: alert, now: now, timeZone: timeZone, style: hub.settings.timeStyle), alert.area]
                                    .compactMap { $0 }
                                    .joined(separator: "  ·  "))
                                    .font(.subheadline)
                                    .foregroundStyle(.subdued)
                                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                            }
                        }
                        if let instruction = alert.instruction, !instruction.isEmpty {
                            Text(Self.tidy(instruction))
                                .font(.body.weight(.semibold))
                        }
                        if let details = alert.details, !details.isEmpty {
                            Text(Self.tidy(details))
                                .font(.callout)
                                .foregroundStyle(.subdued)
                                // The start of a long description. The largest text says so
                                // little in eight lines that it gets them all.
                                .lineLimit(typeSize.isAccessibilitySize ? nil : 8)
                        }
                    }
                    if alert.id != alerts.last?.id {
                        Divider()
                    }
                }
                Text("Alerts from the US National Weather Service")
                    .font(.footnote)
                    .foregroundStyle(.subdued)
            }
            .adaptivePadding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background((alerts.first?.severity.color ?? .clear).opacity(0.14), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .hubCard()
        }
    }

    /// The service wraps its text at fixed widths; this joins the lines back into paragraphs.
    static func tidy(_ text: String) -> String {
        text.components(separatedBy: "\n\n")
            .map { $0.replacingOccurrences(of: "\n", with: " ") }
            .joined(separator: "\n\n")
    }
}
