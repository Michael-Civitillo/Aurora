import AuroraCore
import SwiftUI

/// Short lines about a park's evening, for the banner, the photo frame and the Tonight tab.
enum TonightText {
    /// "Leave by 7:50 PM to make Luminous at 9:00 PM", or when to be there while Aurora
    /// doesn't know the drive.
    static func deadline(_ option: TonightsPick.Option, style: TimeStyle) -> String {
        let clock = { (date: Date) in ClockText.time(date, style: style, in: option.timeZone) }
        let start = option.leaveBy.map { "Leave by \(clock($0))" } ?? "Be there by \(clock(option.arriveBy))"
        if let show = option.show {
            return "\(start) to make \(show.name) at \(clock(show.time))"
        }
        return "\(start) to have two hours before it closes at \(clock(option.closes))"
    }

    /// "22 min average wait", or how busy the day should be while the waits say little.
    static func lines(_ option: TonightsPick.Option) -> String? {
        if let wait = option.averageWait { return "\(wait) min average wait" }
        return option.crowd.map(ParkDayText.crowd)
    }

    /// "Rain likely 6:00 PM to 8:00 PM", or nil without a forecast.
    static func rain(_ option: TonightsPick.Option, style: TimeStyle) -> String? {
        guard let rain = option.rain else { return nil }
        guard let first = rain.first else { return "No rain expected" }
        let clock = { (date: Date) in ClockText.time(date, style: style, in: option.timeZone) }
        return "Rain likely \(clock(first.start)) to \(clock(first.end))"
    }

    /// The lines, the drive, the rain and the closing time, whichever are known.
    static func facts(_ option: TonightsPick.Option, style: TimeStyle, withClosing: Bool = true) -> [String] {
        [
            lines(option),
            option.drive.map { "\(DriveText.duration($0)) drive" },
            rain(option, style: style),
            withClosing ? "Open until \(ClockText.time(option.closes, style: style, in: option.timeZone))" : nil,
        ].compactMap { $0 }
    }

    /// Why a park isn't worth going to tonight: "Open until 6:00 PM".
    static func drawback(_ park: TonightsPick.PassedOver, style: TimeStyle) -> String {
        switch park.drawback {
        case .noHours: "No hours posted today"
        case .closesTooSoon(let closes): "Open until \(ClockText.time(closes, style: style, in: park.timeZone))"
        case .tooFar(let drive): "\(DriveText.duration(drive)) drive"
        case .noDrive: "Too far away to drive"
        }
    }
}

// MARK: Banner

/// Tonight's pick across the top of the home board. Tapping it compares the parks, and
/// it can be put away until tomorrow.
struct TonightBanner: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.horizontalSizeClass) private var sizeClass
    let option: TonightsPick.Option
    let onTap: () -> Void
    let onPutAway: () -> Void

    var body: some View {
        let isCompact = sizeClass == .compact
        HStack(spacing: 4) {
            Button(action: onTap) {
                HStack(spacing: 16) {
                    Image(systemName: "moon.stars.fill")
                        .font(.system(size: 28, weight: .bold))
                        .frame(width: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.title3.weight(.bold))
                            .lineLimit(isCompact ? 2 : 1)
                            .minimumScaleFactor(0.8)
                        // When to leave comes first. An iPad has room for it at the end of the
                        // banner, in large type; on a phone it gets a line of its own.
                        if isCompact {
                            Text(TonightText.deadline(option, style: style))
                                .font(.subheadline.weight(.bold))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        let shown = facts(isCompact: isCompact)
                        if !shown.isEmpty {
                            Group {
                                if isCompact {
                                    Text(FactLine.text(shown))
                                        .font(.footnote.weight(.medium))
                                        .lineLimit(3)
                                } else {
                                    FactsThatFit(facts: shown)
                                        .font(.subheadline.weight(.medium))
                                }
                            }
                            .opacity(0.95)
                        }
                    }
                    Spacer(minLength: 8)
                    // Large enough to read from across the room.
                    if !isCompact {
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(option.leaveBy == nil ? "Be there by" : "Leave by")
                                .font(.subheadline.weight(.semibold))
                                .opacity(0.95)
                            Text(ClockText.time(option.leaveBy ?? option.arriveBy, style: style, in: option.timeZone))
                                .font(.title2.weight(.heavy))
                                .monospacedDigit()
                        }
                        .fixedSize()
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title). \(TonightText.deadline(option, style: style)). \(TonightText.facts(option, style: style).joined(separator: ". ")).")
            .accessibilityHint("Compares the parks for tonight.")
            Button(action: onPutAway) {
                Image(systemName: "xmark")
                    .font(.headline.weight(.bold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Put tonight's pick away until tomorrow")
        }
        .foregroundStyle(.white)
        .padding(.leading, isCompact ? 16 : 22)
        .padding(.trailing, 10)
        .noticeCard(
            LinearGradient(colors: [Color(PaletteColor.ocean), Color(PaletteColor.grape)], startPoint: .leading, endPoint: .trailing),
            glow: Color(PaletteColor.ocean)
        )
    }

    private var style: TimeStyle {
        hub.settings.timeStyle
    }

    private var title: String {
        "Tonight's pick: \(ParkDayFinder.shortName(option.park.name))"
    }

    /// How the evening looks there. On an iPad the time to leave stands by itself, so the
    /// line starts with the show it is for. A phone has less room, and leaves the closing
    /// time to the Tonight tab.
    private func facts(isCompact: Bool) -> [String] {
        var facts = TonightText.facts(option, style: style, withClosing: !isCompact)
        if !isCompact, let show = option.show {
            facts.insert("\(show.name) \(ClockText.time(show.time, style: style, in: option.timeZone))", at: 0)
        }
        return facts
    }
}

// MARK: Tonight tab

/// The pick in full: why this park, when to leave, how the others compare, and the parks
/// that aren't worth it tonight.
struct TonightView: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.stacksForText) private var isStacked
    let pick: TonightsPick
    /// Opens a park's own tab.
    let onOpenPark: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if let best = pick.best {
                hero(best)
                let others = Array(pick.options.dropFirst())
                if !others.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 14) {
                        SectionTitle("How the others compare", symbol: "list.number")
                        ForEach(Array(others.enumerated()), id: \.element.id) { index, option in
                            row(option, place: index + 2)
                        }
                    }
                }
            } else {
                ContentUnavailableView(
                    "Too late for tonight",
                    systemImage: "moon.zzz.fill",
                    description: Text("None of your parks has enough of the evening left to be worth the drive.")
                )
            }
            if !pick.passedOver.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle("Not tonight", symbol: "moon.zzz.fill")
                    ForEach(pick.passedOver) { park in
                        let name = Text(ParkDayFinder.shortName(park.park.name))
                            .font(.headline)
                        let drawback = Text(TonightText.drawback(park, style: style))
                            .font(.subheadline)
                            .foregroundStyle(.subdued)
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                name
                                Spacer(minLength: 8)
                                drawback
                            }
                            // Larger text takes a line for each.
                            VStack(alignment: .leading, spacing: 2) {
                                name
                                drawback
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            Text("Aurora compares the evening each park would give you: the time there, less the time in line, in the rain and driving home, with more for a night show and your starred rides. It allows 45 minutes to park and walk in. Choose the parks it picks from in Settings, under Parks.")
                .font(.footnote)
                .foregroundStyle(.subdued)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tonight")
    }

    private var style: TimeStyle {
        hub.settings.timeStyle
    }

    private func hero(_ option: TonightsPick.Option) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Tonight's pick")
                    .font(.headline)
                    .foregroundStyle(.subdued)
                Text(ParkDayFinder.shortName(option.park.name))
                    .font(.largeTitle.weight(.heavy))
            }
            Label(TonightText.deadline(option, style: style), systemImage: option.leaveBy == nil ? "clock.fill" : "car.fill")
                .font(.title3.weight(.semibold))
                .foregroundStyle(PaletteColor.mint.ink)
            FlowLayout(spacing: 10) {
                ForEach(pills(option), id: \.text) { Pill(text: $0.text, symbol: $0.symbol, color: $0.color) }
            }
            if let reason = pick.reason {
                Text("Of your parks tonight, it has \(reason).")
                    .font(.headline)
            }
            Button {
                onOpenPark(option.park.id)
            } label: {
                Label("See the rides", systemImage: "ticket.fill")
                    .font(.headline)
            }
            .prominentButtonStyle()
            .padding(.top, 4)
        }
    }

    private struct PillContent {
        let text: String
        let symbol: String
        let color: Color
    }

    private func pills(_ option: TonightsPick.Option) -> [PillContent] {
        let closes = ClockText.time(option.closes, style: style, in: option.timeZone)
        var pills = [PillContent(text: "Open until \(closes)", symbol: "clock.fill", color: Color(PaletteColor.mint))]
        if let wait = option.averageWait {
            let band = hub.settings.parks.thresholds.band(forMinutes: wait)
            pills.append(PillContent(text: "\(wait) min average wait", symbol: "person.3.fill", color: band.color))
        }
        if let crowd = option.crowd {
            pills.append(PillContent(text: ParkDayText.crowd(crowd), symbol: crowd.symbol, color: crowd.color))
        }
        if let drive = option.drive {
            pills.append(PillContent(text: "\(DriveText.duration(drive)) drive now", symbol: "car.fill", color: Color(PaletteColor.sky)))
        }
        if let rain = TonightText.rain(option, style: style) {
            let isDry = option.rain?.isEmpty ?? true
            pills.append(PillContent(text: rain, symbol: isDry ? "sun.max.fill" : "cloud.rain.fill", color: Color(isDry ? PaletteColor.sunshine : .ocean)))
        }
        return pills
    }

    /// One of the other parks: its place, how the evening looks there, and when to leave.
    private func row(_ option: TonightsPick.Option, place: Int) -> some View {
        Button {
            onOpenPark(option.park.id)
        } label: {
            HStack(alignment: .top, spacing: 14) {
                Text("\(place)")
                    .font(.headline.weight(.heavy))
                    .monospacedDigit()
                    .capsTextSize()
                    .frame(width: 34, height: 34)
                    .background(Color(PaletteColor.grape).opacity(0.2), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text(ParkDayFinder.shortName(option.park.name))
                        .font(sizeClass == .compact ? .headline : .title3.weight(.semibold))
                    Text(FactLine.text(TonightText.facts(option, style: style), isStacked: isStacked))
                        .font(.subheadline)
                        .foregroundStyle(.subdued)
                    Text(TonightText.deadline(option, style: style))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(PaletteColor.mint.ink)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows the park's rides.")
    }
}

// MARK: Settings

/// Whether tonight's pick shows on the board, and the parks it is made from.
struct TonightSettingsSection: View {
    @Environment(HubModel.self) private var hub
    let store: ParksStore

    var body: some View {
        Section {
            Toggle("Show on the home board", isOn: hub.binding(\.parks.tonight.showsOnBoard))
            NavigationLink {
                TonightParksView(store: store)
            } label: {
                LabeledContent("Parks to pick from", value: chosen)
            }
            .disabled(hub.settings.parks.parks.isEmpty)
        } header: {
            Text("Tonight's pick")
        } footer: {
            Text("From 2 PM, the board says which park makes the best evening and when to leave, from the waits, the drive, the rain, the closing times and the night's shows. It keeps quiet on a park day, and once it is too late to go.")
        }
    }

    private var chosen: String {
        let all = hub.settings.parks.parks.count
        let picked = hub.settings.parks.parksForTonight.count
        return picked == all ? "All" : "\(picked) of \(all)"
    }
}

/// The followed parks, each with a switch for whether it can be tonight's pick.
struct TonightParksView: View {
    @Environment(HubModel.self) private var hub
    let store: ParksStore

    var body: some View {
        Form {
            Section {
                ForEach(hub.settings.parks.parks) { park in
                    Toggle(park.name, isOn: canBePicked(park))
                }
            } footer: {
                Text("Switch off the parks you have no tickets or passes for. You still follow them everywhere else.\(hub.deviceSync.isOn ? " Your other devices leave out the same parks." : "")")
            }
        }
        .navigationTitle("Parks to pick from")
    }

    private func canBePicked(_ park: FollowedPark) -> Binding<Bool> {
        Binding(
            get: { !hub.settings.parks.tonight.leftOutParkIDs.contains(park.id) },
            set: { isPicked in
                hub.noteTouch()
                hub.update { settings in
                    if isPicked {
                        settings.parks.tonight.leftOutParkIDs.remove(park.id)
                    } else {
                        settings.parks.tonight.leftOutParkIDs.insert(park.id)
                    }
                }
                store.updateTonight()
            }
        )
    }
}
