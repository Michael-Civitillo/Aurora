import AuroraCore
import SwiftUI

/// A park's parades and fireworks for the day: the regular day first, then the shows of
/// a separately ticketed event, such as a holiday party.
struct ShowLineupView: View {
    @Environment(HubModel.self) private var hub
    @Environment(\.horizontalSizeClass) private var sizeClass
    let lineup: ShowLineup
    let timeZone: TimeZone
    let now: Date
    /// The heading over the ticketed event's shows, such as the event and its hours.
    var ticketedTitle = "Separately ticketed event"
    /// False until the park's rides and shows have been fetched, so an empty lineup isn't
    /// taken to mean there are no shows.
    var isLoaded = true
    /// Why the feed couldn't be read, if it couldn't.
    var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !isLoaded {
                note(problem == nil ? "Getting today's show times…" : "Show times can't be loaded right now.")
            } else if !lineup.hasPostedTimes {
                note("Show times for today aren't posted yet.")
            } else if lineup.isEmpty {
                note("No parades or fireworks are listed today.")
            }
            ForEach(lineup.regular, id: \.self) { show in
                row(show)
            }
            if !lineup.ticketed.isEmpty {
                Text(ticketedTitle)
                    .font(.headline)
                    .foregroundStyle(.subdued)
                    .padding(.top, lineup.regular.isEmpty ? 0 : 8)
                ForEach(lineup.ticketed, id: \.self) { show in
                    row(show)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A show's name with every time it plays. Shows that have finished for the day fade.
    private func row(_ show: ShowTimes) -> some View {
        let times = show.times.map { ClockText.time($0, style: hub.settings.timeStyle, in: timeZone) }.joined(separator: ", ")
        return Group {
            // On a phone a long show name and its times don't fit side by side.
            if sizeClass == .compact {
                VStack(alignment: .leading, spacing: 2) {
                    Text(show.name)
                        .font(.headline)
                    Text(times)
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.subdued)
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text(show.name)
                        .font(.title3.weight(.semibold))
                    Spacer(minLength: 12)
                    Text(times)
                        .font(.headline)
                        .monospacedDigit()
                        .foregroundStyle(.subdued)
                        .multilineTextAlignment(.trailing)
                }
            }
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
                            ticketedTitle: store.ticketedTitle(for: park.id, at: timeline.date),
                            isLoaded: store.live[park.destinationID] != nil,
                            problem: store.problem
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
