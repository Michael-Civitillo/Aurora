import AuroraCore
import Foundation

/// A terminal window onto the same feeds the app uses. Handy for checking a feed
/// without launching the app, and for trying a change to AuroraCore quickly.
@main
struct AuroraCommand {
    static let usage = """
    aurora: peek at Aurora's live feeds

      aurora waits [park name]      Live waits for the Orlando parks, longest first
      aurora hours                  Today's hours for the Orlando parks
      aurora shows [park name]      Today's parades and fireworks in the Orlando parks
      aurora crowds [park name]     Crowd levels at the Orlando parks for the next two weeks, from Queue-Times.com
      aurora tonight [minutes]      Which Orlando park to go to tonight, as if each were this long a drive (30 minutes)
      aurora destinations [text]    Resorts the wait-time feed covers
      aurora weather [place]        Forecast for Orlando, or for the first place matching the text
      aurora places <text>          Places matching the text
      aurora alerts [place]         Weather service alerts for Orlando or a US place

    Set AURORA_USER_AGENT to change how requests identify themselves.
    """

    static func main() async {
        let arguments = Array(CommandLine.arguments.dropFirst())
        let text = arguments.dropFirst().joined(separator: " ")
        let userAgent = ProcessInfo.processInfo.environment["AURORA_USER_AGENT"] ?? URLSessionHTTPClient.defaultUserAgent
        let http = URLSessionHTTPClient(userAgent: userAgent)
        let parks = ThemeParksWikiClient(http: http)
        let weather = OpenMeteoClient(http: http)

        do {
            switch arguments.first {
            case "waits": try await waits(parkFilter: text, provider: parks)
            case "hours": try await hours(provider: parks)
            case "shows": try await shows(parkFilter: text, provider: parks)
            case "crowds": try await crowds(parkFilter: text, provider: parks, queueTimes: QueueTimesClient(http: URLSessionHTTPClient(userAgent: userAgent, accept: "text/html")))
            case "tonight": try await tonight(driveMinutes: Double(text) ?? 30, provider: parks, weather: weather)
            case "destinations": try await destinations(matching: text, provider: parks)
            case "weather": try await forecast(placeQuery: text, client: weather)
            case "places": try await places(matching: text, client: weather)
            case "alerts": try await alerts(placeQuery: text, search: weather, client: NWSAlertsClient(http: http))
            default: print(usage)
            }
        } catch {
            FileHandle.standardError.write(Data("aurora: \(error.localizedDescription) [\(error)]\n".utf8))
            exit(1)
        }
    }

    static func waits(parkFilter: String, provider: any ParksProvider) async throws {
        let bands = WaitBandThresholds()
        let now = Date()
        for destination in ParkCatalog.orlando {
            let live = try await provider.live(destinationID: destination.id)
            let schedules = (try? await provider.schedules(destinationID: destination.id)) ?? []
            for park in destination.parks where parkFilter.isEmpty || park.name.localizedCaseInsensitiveContains(parkFilter) {
                let pulse = ParkBoard.pulse(for: park.id, in: live.attractions)
                let average = pulse.averageWait.map { "average \($0) min" } ?? "no waits posted"
                print("\n\(park.name)  (\(average), \(pulse.ridesReporting) reporting, \(pulse.ridesDown) down)")
                let schedule = schedules.first { $0.id == park.id }
                let closing = schedule.flatMap { $0.currentOperatingHours(at: now)?.closes }
                for ride in ParkBoard.rows(from: live.attractions, filter: ParkBoardFilter(parkID: park.id)) {
                    var line = "  \(pad(waitText(ride, bands: bands), 12)) \(ride.name)"
                    if let best = RideForecast.suggestion(for: ride, now: now, closing: closing) {
                        let amount = best.waitMinutes == 0 ? "no wait" : "about \(best.waitMinutes) min"
                        line += "   (\(amount) around \(SpokenTime.text(best.time, in: live.timeZone)))"
                    }
                    print(line)
                }
            }
        }
    }

    static func waitText(_ ride: LiveAttraction, bands: WaitBandThresholds) -> String {
        switch ride.status {
        case .operating:
            guard let wait = ride.standbyWait else { return "open" }
            let marker = switch bands.band(forMinutes: wait) {
            case .walkOn, .short: "🟢"
            case .moderate: "🟡"
            case .long: "🟠"
            case .extreme: "🔴"
            }
            return "\(marker) \(wait) min"
        case .down: return "⚠️ down"
        case .closed: return "closed"
        case .refurbishment: return "refurb"
        case .unknown: return "unknown"
        }
    }

    static func hours(provider: any ParksProvider) async throws {
        let now = Date()
        for destination in ParkCatalog.orlando {
            for schedule in try await provider.schedules(destinationID: destination.id) {
                let today = schedule.parkDay(at: now)
                guard let regular = schedule.currentOperatingHours(at: now) else {
                    print("\(pad(schedule.name, 38)) no hours published for \(today)")
                    continue
                }
                let zone = schedule.timeZone
                var line = "\(pad(schedule.name, 38)) \(clock(regular.opens, zone)) to \(clock(regular.closes, zone))"
                line += schedule.isOpen(at: now) ? "  (open now)" : "  (closed now)"
                for extra in schedule.extras(on: regular.day) {
                    line += "\n\(pad("", 38))   \(extra.label ?? "Event"): \(clock(extra.opens, zone)) to \(clock(extra.closes, zone))"
                }
                print(line)
            }
        }
    }

    static func shows(parkFilter: String, provider: any ParksProvider) async throws {
        let now = Date()
        for destination in ParkCatalog.orlando {
            let live = try await provider.live(destinationID: destination.id)
            let schedules = (try? await provider.schedules(destinationID: destination.id)) ?? []
            for park in destination.parks where parkFilter.isEmpty || park.name.localizedCaseInsensitiveContains(parkFilter) {
                let schedule = schedules.first { $0.id == park.id }
                let zone = schedule?.timeZone ?? live.timeZone
                let day = LocalDay(now, in: zone)
                let events = schedule?.ticketedEvents(on: day) ?? []
                let lineup = ShowSchedule.lineup(
                    in: live.attractions, parkID: park.id, on: day, timeZone: zone, ticketedEvents: events,
                    opens: schedule?.operatingHours(on: day)?.opens, now: now
                )
                print("\n\(park.name)")
                if !lineup.hasPostedTimes {
                    print("  Show times for today aren't posted yet.")
                } else if lineup.isEmpty {
                    print("  No parades or fireworks listed today.")
                }
                let line = { (show: ShowTimes) in
                    "  \(pad(show.times.map { clock($0, zone) }.joined(separator: ", "), 22)) \(show.name)"
                }
                lineup.regular.forEach { print(line($0)) }
                if !lineup.ticketed.isEmpty {
                    let event = events.first.map { "\($0.label ?? "Ticketed event"), \(clock($0.opens, zone)) to \(clock($0.closes, zone))" }
                    print("  \(event ?? "Separately ticketed event"):")
                    lineup.ticketed.forEach { print(line($0)) }
                }
            }
        }
    }

    static func crowds(parkFilter: String, provider: any ParksProvider, queueTimes: QueueTimesClient) async throws {
        for destination in ParkCatalog.orlando {
            let schedules = (try? await provider.schedules(destinationID: destination.id)) ?? []
            for park in destination.parks where parkFilter.isEmpty || park.name.localizedCaseInsensitiveContains(parkFilter) {
                let schedule = schedules.first { $0.id == park.id }
                let zone = schedule?.timeZone ?? TimeZone(identifier: "America/New_York")!
                let today = LocalDay(Date(), in: zone)
                let days = (0..<14).map { today.adding(days: $0) }
                // The Queue-Times pages for the months the two weeks fall in, one page a
                // second apart, as the app reads them.
                var measured: [LocalDay: QueueTimesDay] = [:]
                if let number = QueueTimes.knownParks[park.id] {
                    for month in days.map({ ($0.year, $0.month) }).uniqued() {
                        for item in (try? await queueTimes.calendar(park: number, year: month.0, month: month.1)) ?? [] {
                            measured[item.day] = item
                        }
                        try? await Task.sleep(for: .seconds(1))
                    }
                }
                print("\n\(park.name)")
                for estimate in CrowdForecast.estimates(parkID: park.id, schedule: schedule, days: days, queueTimes: measured) {
                    let source = switch estimate.source {
                    case .queueTimes(let isForecast): isForecast ? "Queue-Times forecast" : "Queue-Times"
                    case .aurora: "Aurora: " + estimate.reasons.joined(separator: "; ")
                    }
                    print("  \(estimate.day)  \(pad(estimate.level.label, 11)) \(pad(String(estimate.score) + "%", 5)) \(source)")
                }
            }
        }
        print("\nCrowd levels from Queue-Times.com: \(QueueTimes.siteURL.absoluteString)")
    }

    /// Ranks the parks as the app does, with one made-up drive for all of them, since only
    /// Apple Maps knows the real ones.
    static func tonight(driveMinutes: Double, provider: any ParksProvider, weather: OpenMeteoClient) async throws {
        let now = Date()
        var evenings: [ParkEvening] = []
        for destination in ParkCatalog.orlando {
            let live = try await provider.live(destinationID: destination.id)
            let schedules = try await provider.schedules(destinationID: destination.id)
            var forecast: [HourlyWeather]?
            if let first = destination.parks.first, let location = try? await provider.location(ofPark: first.id) {
                forecast = try? await weather.report(for: location.place).hourly
            }
            for park in destination.parks {
                let schedule = schedules.first { $0.id == park.id }
                let zone = schedule?.timeZone ?? live.timeZone
                let hours = schedule?.currentOperatingHours(at: now)
                let day = hours?.day ?? LocalDay(now, in: zone)
                let lineup = ShowSchedule.lineup(
                    in: live.attractions, parkID: park.id, on: day, timeZone: zone,
                    ticketedEvents: schedule?.ticketedEvents(on: day) ?? [], opens: hours?.opens, now: now
                )
                evenings.append(ParkEvening(
                    park: FollowedPark(id: park.id, name: park.name, destinationID: destination.id),
                    hours: hours,
                    averageWait: ParkBoard.pulse(for: park.id, in: live.attractions).averageWait,
                    crowd: CrowdForecast.estimates(parkID: park.id, schedule: schedule, days: [day]).first?.level,
                    drive: driveMinutes * 60,
                    forecast: forecast,
                    shows: lineup.regular,
                    timeZone: zone
                ))
            }
        }
        let pick = TonightsPick.make(from: evenings, at: now, homeTimeZone: evenings.first?.timeZone ?? .current)
        print(SpokenAnswers.tonight(pick) + "\n")
        for option in pick.options {
            let wait = option.averageWait.map { "\($0) min waits" } ?? option.crowd?.label.lowercased() ?? "no waits posted"
            let leave = option.leaveBy.map { "leave by \(clock($0, option.timeZone))" } ?? ""
            let show = option.show.map { ", \($0.name) \(clock($0.time, option.timeZone))" } ?? ""
            print("  \(pad(String(option.score), 5)) \(pad(option.park.name, 36)) \(pad(wait, 16)) \(leave)\(show)")
        }
        for park in pick.passedOver {
            let why = switch park.drawback {
            case .noHours: "no hours posted"
            case .closesTooSoon(let closes): "closes at \(clock(closes, park.timeZone))"
            case .tooFar: "too far"
            case .noDrive: "no drive there"
            }
            print("  \(pad("-", 5)) \(pad(park.park.name, 36)) \(why)")
        }
    }

    static func destinations(matching text: String, provider: any ParksProvider) async throws {
        let all = try await provider.destinations()
        let shown = all.filter { text.isEmpty || $0.name.localizedCaseInsensitiveContains(text) }
        for destination in shown {
            print("\(destination.name)  [\(destination.id)]")
            for park in destination.parks { print("    \(park.name)  [\(park.id)]") }
        }
        print("\n\(shown.count) of \(all.count) destinations")
    }

    static func forecast(placeQuery: String, client: OpenMeteoClient) async throws {
        var place = Place.orlando
        if !placeQuery.isEmpty {
            guard let match = try await client.places(matching: placeQuery, limit: 1).first else {
                print("No place matches \"\(placeQuery)\".")
                return
            }
            place = match
        }
        let report = try await client.report(for: place)
        let zone = report.timeZone
        let now = Date()
        print("\(place.name)\(place.subtitle.isEmpty ? "" : ", " + place.subtitle)")
        if let current = report.current {
            let feels = current.feelsLikeC.map { ", feels like \(WeatherFormat.temperature(celsius: $0, in: .us))" } ?? ""
            print("Now: \(current.condition.emoji(isDay: current.isDay)) \(WeatherFormat.temperature(celsius: current.temperatureC, in: .us)) \(current.condition.label)\(feels)")
        }
        print("\nNext hours")
        for hour in report.upcomingHours(from: now, count: 8) {
            let rain = hour.precipitationChance.map { "  \($0)% rain" } ?? ""
            print("  \(pad(clock(hour.time, zone), 9)) \(hour.condition.emoji(isDay: hour.isDay)) \(WeatherFormat.temperature(celsius: hour.temperatureC, in: .us))\(rain)")
        }
        print("\nNext days")
        for day in report.upcomingDays(from: now, count: 7) {
            let range = "\(WeatherFormat.temperature(celsius: day.lowC, in: .us)) to \(WeatherFormat.temperature(celsius: day.highC, in: .us))"
            print("  \(day.day)  \(day.condition.emoji(isDay: true)) \(pad(range, 12)) \(day.condition.label)")
            for tip in WeatherAdvice.tips(for: day) { print("              \(tip.text)") }
        }
    }

    static func places(matching text: String, client: OpenMeteoClient) async throws {
        let found = try await client.places(matching: text, limit: 8)
        if found.isEmpty { print("No place matches \"\(text)\".") }
        for place in found {
            let label = [place.name, place.subtitle].filter { !$0.isEmpty }.joined(separator: ", ")
            print("\(label)  (\(place.latitude), \(place.longitude))  \(place.timeZoneID ?? "")")
        }
    }

    static func alerts(placeQuery: String, search: OpenMeteoClient, client: NWSAlertsClient) async throws {
        var place = Place.orlando
        if !placeQuery.isEmpty {
            guard let match = try await search.places(matching: placeQuery, limit: 1).first else {
                print("No place matches \"\(placeQuery)\".")
                return
            }
            place = match
        }
        guard NWSAlerts.covers(place) else {
            print("The National Weather Service only covers the United States, so there are no alerts for \(place.name).")
            return
        }
        let now = Date()
        let active = NWSAlerts.active(try await client.alerts(for: place), at: now)
        let zone = place.timeZoneID.flatMap(TimeZone.init(identifier:)) ?? .current
        print("\(place.name): \(active.count) active alert\(active.count == 1 ? "" : "s")")
        if let banner = NWSAlerts.bannerAlert(in: active, at: now) {
            print("Home board banner: \(banner.event)")
        }
        for alert in active {
            let when = switch alert.timing(at: now) {
            case .starts(let date): "from \(clock(date, zone))"
            case .until(let date): "until \(clock(date, zone))"
            case .ongoing: "in effect"
            }
            print("  [\(alert.severity)] \(alert.event), \(when)")
            if let area = alert.area { print("      \(area.prefix(100))") }
        }
    }

    static func clock(_ date: Date, _ zone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: date)
    }

    static func pad(_ text: String, _ width: Int) -> String {
        text.count >= width ? text : text + String(repeating: " ", count: width - text.count)
    }
}

private extension Array where Element == (Int, Int) {
    /// The pairs in order, each once.
    func uniqued() -> [(Int, Int)] {
        var seen: [(Int, Int)] = []
        for pair in self where !seen.contains(where: { $0 == pair }) {
            seen.append(pair)
        }
        return seen
    }
}
