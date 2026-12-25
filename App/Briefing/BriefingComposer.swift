import AuroraCore
import Foundation

/// Gathers the morning briefing from what the tiles already have on screen. Only tiles
/// that are switched on take part, so a family without parks never hears about them.
@MainActor
enum BriefingComposer {
    static func briefing(for hub: HubModel, at now: Date = Date()) -> Briefing {
        let settings = hub.settings
        let enabled = Set(settings.enabledModuleIDs)
        var briefing = Briefing(now: now, timeZone: .current, units: settings.units, countdownUnit: settings.countdowns.unit)

        if enabled.contains("weather"), let weather = hub.module(of: WeatherModule.self)?.store {
            if let report = weather.primary {
                let today = report.today(at: now)
                briefing.weather = Briefing.Weather(
                    placeName: report.place.name,
                    currentC: report.current?.temperatureC,
                    condition: report.current?.condition ?? today?.condition,
                    highC: today?.highC,
                    tip: today.flatMap { WeatherAdvice.tips(for: $0).first?.text }
                )
            }
            if let home = weather.places.first, settings.weather.showsAlerts {
                briefing.alert = weather.activeAlerts(for: home, at: now).first
                briefing.alertTimeZone = weather.primary?.timeZone
            }
        }

        var parkDayTitle: String?
        if enabled.contains("parks"), let parks = hub.module(of: ParksModule.self)?.store {
            if let featured = parks.featuredParkDay {
                briefing.park = hub.planWithDrive(parks.plan(for: featured, at: now), to: featured.parkDay.park.id)
                if !featured.isTomorrow {
                    parkDayTitle = featured.parkDay.eventTitle
                }
            }
            if settings.parks.tonight.showsOnBoard,
               Briefing.mentionsTonight(on: LocalDay(now, in: .current), hasParkDay: parks.featuredParkDay != nil) {
                briefing.tonight = parks.tonight?.best
            }
        }

        // Without calendar access the calendar is left out, rather than called empty.
        if enabled.contains("calendar"), hub.calendarService.access == .granted, let calendar = hub.module(of: CalendarModule.self)?.store {
            let today = calendar.days(from: LocalDay(now, in: .current), count: 1).first?.events ?? []
            // The park day has its own sentence, so its event is not read out twice.
            briefing.events = today.filter { $0.title != parkDayTitle }
        }
        if enabled.contains("meals"), let meals = hub.module(of: MealsModule.self)?.store {
            briefing.dinner = meals.tonight
        }
        if enabled.contains("countdowns"), let countdowns = hub.module(of: CountdownsModule.self)?.store {
            briefing.countdown = countdowns.countdowns.first
        }
        return briefing
    }

    static func text(for hub: HubModel, at now: Date = Date()) -> String {
        SpokenAnswers.briefing(briefing(for: hub, at: now))
    }
}
