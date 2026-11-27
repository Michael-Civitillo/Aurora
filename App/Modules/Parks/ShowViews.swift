import AuroraCore
import SwiftUI

/// A park's parades and fireworks for the day: the regular day first, then anything for
/// a separately ticketed event or after closing time.
struct ShowLineupView: View {
    @Environment(HubModel.self) private var hub
    let lineup: ShowLineup
    let timeZone: TimeZone
    let now: Date
    /// The heading over after-hours shows, such as the park's ticketed event and its hours.
    var afterHoursTitle = "After regular park hours"

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !lineup.hasPostedTimes {
                note("Show times for today aren't posted yet.")
            } else if lineup.isEmpty {
                note("No parades or fireworks are listed today.")
            }
            ForEach(lineup.regular, id: \.self) { show in
                row(show)
            }
            if !lineup.afterHours.isEmpty {
                Text(afterHoursTitle)
                    .font(.headline)
                    .foregroundStyle(.subdued)
                    .padding(.top, lineup.regular.isEmpty ? 0 : 8)
                ForEach(lineup.afterHours, id: \.self) { show in
                    row(show)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A show's name with every time it plays. Shows that have finished for the day fade.
    private func row(_ show: ShowTimes) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(show.name)
                .font(.title3.weight(.semibold))
            Spacer(minLength: 12)
            Text(show.times.map { ClockText.time($0, style: hub.settings.timeStyle, in: timeZone) }.joined(separator: ", "))
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(.subdued)
                .multilineTextAlignment(.trailing)
        }
        .opacity(show.times.allSatisfy { $0 < now } ? 0.45 : 1)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(.subdued)
    }
}

/// Today's parades and fireworks in every park the family follows.
struct ParkShowsOverview: View {
    let store: ParksStore

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            VStack(alignment: .leading, spacing: 20) {
                ForEach(store.followedParks) { park in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(park.name)
                            .font(.title2.weight(.bold))
                        ShowLineupView(
                            lineup: store.lineup(for: park.id, at: timeline.date),
                            timeZone: store.parkTimeZone(park.id),
                            now: timeline.date,
                            afterHoursTitle: store.afterHoursTitle(for: park.id, at: timeline.date)
                        )
                    }
                    if park.id != store.followedParks.last?.id {
                        Divider()
                    }
                }
                Text("Times come from ThemeParks.wiki and cover today only. Disney lists the whole day; Universal posts its times in the morning and drops each one once it has played.")
                    .font(.footnote)
                    .foregroundStyle(.subdued)
            }
        }
    }
}
