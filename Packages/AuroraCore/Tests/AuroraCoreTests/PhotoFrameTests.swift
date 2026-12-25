import Foundation
import Testing
@testable import AuroraCore

/// The same "random" numbers every run, so a shuffle can be checked.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@Suite struct PhotoFrameSettingsTests {
    @Test func chosenAlbumsFollowTheLibrary() {
        var settings = PhotoFrameSettings(sources: [.album(id: "a", name: "Trip"), .onThisDay, .album(id: "b", name: "Old")])
        // With only some photos shared, an album missing from the list may still be there.
        settings.refreshAlbums(["a": "Florida trip"], listsEveryAlbum: false)
        #expect(settings.sources == [.album(id: "a", name: "Florida trip"), .onThisDay, .album(id: "b", name: "Old")])
        settings.refreshAlbums(["a": "Florida trip"], listsEveryAlbum: true)
        #expect(settings.sources == [.album(id: "a", name: "Florida trip"), .onThisDay])
    }

    @Test func aSingleAlbumFromBeforeBecomesASource() throws {
        let old = #"{"albumID":"ABC/L0/040","albumName":"Family","shuffles":false}"#
        let settings = try JSONDecoder().decode(PhotoFrameSettings.self, from: Data(old.utf8))
        #expect(settings.sources == [.album(id: "ABC/L0/040", name: "Family")])
        #expect(!settings.shuffles)
        // The settings added since start as a family would want them.
        #expect(settings.skipsScreenshots)
        #expect(settings.showsWholePhotos)
        #expect(settings.showsCaptions)

        let none = try JSONDecoder().decode(PhotoFrameSettings.self, from: Data(#"{"isEnabled":true}"#.utf8))
        #expect(none.sources.isEmpty)
    }

    @Test func sourcesSurviveASaveAndLoad() throws {
        let settings = PhotoFrameSettings(sources: [.album(id: "a", name: "Trips"), .allPhotos, .onThisDay, .atTheParks])
        let loaded = try JSONDecoder().decode(PhotoFrameSettings.self, from: JSONEncoder().encode(settings))
        #expect(loaded == settings)
        // The single album of earlier versions is not written any more.
        let json = try #require(String(data: JSONEncoder().encode(settings), encoding: .utf8))
        #expect(!json.contains("albumID"))
    }

    @Test func aSourceFromANewerVersionIsLeftOutAndTheRestKept() throws {
        let json = #"{"sources":[{"kind":"album","id":"a","name":"Trips"},{"kind":"memoriesWithGrandma"},{"kind":"onThisDay"},{"kind":"onThisDay"}]}"#
        let settings = try JSONDecoder().decode(PhotoFrameSettings.self, from: Data(json.utf8))
        #expect(settings.sources == [.album(id: "a", name: "Trips"), .onThisDay])
    }

    @Test func choosingASourceTwiceTakesItAway() {
        var settings = PhotoFrameSettings()
        settings.toggle(.album(id: "a", name: "Trips"))
        settings.toggle(.onThisDay)
        #expect(settings.contains(.onThisDay))
        // An album is the same album under a new name.
        #expect(settings.contains(.album(id: "a", name: "Trips 2025")))
        settings.toggle(.album(id: "a", name: "Trips 2025"))
        #expect(settings.sources == [.onThisDay])
    }

    @Test func theSummaryNamesTheFirstFew() {
        var settings = PhotoFrameSettings()
        #expect(settings.summary == "None")
        settings.sources = [.album(id: "a", name: "Family")]
        #expect(settings.summary == "Family")
        settings.sources.append(.onThisDay)
        #expect(settings.summary == "Family and On this day")
        settings.sources.append(.atTheParks)
        #expect(settings.summary == "Family, On this day and At the parks")
        settings.sources.append(.allPhotos)
        #expect(settings.summary == "Family, On this day and 2 more")
    }
}

@Suite struct SlideshowOrderTests {
    @Test func inOrderEverySourceFollowsTheLast() {
        var generator = SeededGenerator(state: 42)
        let slides = SlideshowOrder.slides(sourceSizes: [2, 0, 3], featured: 0, shuffles: false, using: &generator)
        #expect(slides == [
            .photo(source: 0, index: 0), .photo(source: 0, index: 1),
            .photo(source: 2, index: 0), .photo(source: 2, index: 1), .photo(source: 2, index: 2),
        ])
    }

    @Test func inOrderItCarriesOnFromWhereItStopped() {
        var generator = SeededGenerator(state: 42)
        let slides = SlideshowOrder.slides(sourceSizes: [2, 3], featured: 0, shuffles: false, start: (1, 1), using: &generator)
        #expect(slides == [
            .photo(source: 1, index: 1), .photo(source: 1, index: 2),
            .photo(source: 0, index: 0), .photo(source: 0, index: 1), .photo(source: 1, index: 0),
        ])
        // Past the end of a source, the next one starts.
        let next = SlideshowOrder.slides(sourceSizes: [2, 3], featured: 0, shuffles: false, start: (0, 2), using: &generator)
        #expect(next.first == .photo(source: 1, index: 0))
        // Past the end of the last, or a source that is gone, starts at the beginning.
        let wrapped = SlideshowOrder.slides(sourceSizes: [2, 3], featured: 0, shuffles: false, start: (1, 3), using: &generator)
        #expect(wrapped.first == .photo(source: 0, index: 0))
        let gone = SlideshowOrder.slides(sourceSizes: [2, 3], featured: 0, shuffles: false, start: (5, 0), using: &generator)
        #expect(gone.first == .photo(source: 0, index: 0))
    }

    @Test func shufflingShowsEveryPhotoOnce() {
        var generator = SeededGenerator(state: 42)
        let slides = SlideshowOrder.slides(sourceSizes: [40, 25], featured: 5, shuffles: true, using: &generator)
        #expect(slides.count == 70)
        #expect(Set(slides).count == 70)
        let inOrder = SlideshowOrder.slides(sourceSizes: [40, 25], featured: 5, shuffles: false, using: &generator)
        #expect(slides != inOrder)
        // Shuffling ignores where the last slideshow stopped.
        #expect(Set(SlideshowOrder.slides(sourceSizes: [40, 25], featured: 0, shuffles: true, start: (1, 4), using: &generator)).count == 65)
    }

    @Test func featuredPhotosStartTheRoundAndTakeEveryThirdTurn() {
        var generator = SeededGenerator(state: 42)
        let slides = SlideshowOrder.slides(sourceSizes: [6], featured: 3, shuffles: false, using: &generator)
        #expect(slides == [
            .featured(0), .photo(source: 0, index: 0), .photo(source: 0, index: 1),
            .featured(1), .photo(source: 0, index: 2), .photo(source: 0, index: 3),
            .featured(2), .photo(source: 0, index: 4), .photo(source: 0, index: 5),
        ])
        // Shuffled, the featured photos still take the same turns.
        let shuffled = SlideshowOrder.slides(sourceSizes: [6], featured: 3, shuffles: true, using: &generator)
        let turns = shuffled.indices.filter { if case .featured = shuffled[$0] { true } else { false } }
        #expect(turns == [0, 3, 6])
    }

    @Test func featuredPhotosFinishTheRoundWhenTheRestRunOut() {
        var generator = SeededGenerator(state: 42)
        let slides = SlideshowOrder.slides(sourceSizes: [1], featured: 3, shuffles: false, using: &generator)
        #expect(slides == [.featured(0), .photo(source: 0, index: 0), .featured(1), .featured(2)])
        // With only featured photos, they are the whole round.
        #expect(SlideshowOrder.slides(sourceSizes: [], featured: 2, shuffles: false, using: &generator) == [.featured(0), .featured(1)])
        #expect(SlideshowOrder.slides(sourceSizes: [0], featured: 0, shuffles: true, using: &generator).isEmpty)
    }

    @Test func aHugeLibraryIsPlannedWithoutReadingAPhoto() {
        var generator = SeededGenerator(state: 42)
        let slides = SlideshowOrder.slides(sourceSizes: [120_000], featured: 12, shuffles: true, using: &generator)
        #expect(slides.count == 120_012)
    }
}

@Suite struct PhotoFitTests {
    @Test func photosNearTheScreensShapeFillIt() {
        // A 4:3 photo and a 16:9 photo on a sideways iPad
        #expect(!PhotoFit.showsWhole(photoWidth: 4032, photoHeight: 3024, screenWidth: 1366, screenHeight: 1024))
        #expect(!PhotoFit.showsWhole(photoWidth: 1920, photoHeight: 1080, screenWidth: 1366, screenHeight: 1024))
        // An upright photo on an upright iPad
        #expect(!PhotoFit.showsWhole(photoWidth: 3024, photoHeight: 4032, screenWidth: 1024, screenHeight: 1366))
    }

    @Test func photosOfAnotherShapeShowWhole() {
        // An upright phone photo on a sideways iPad would lose almost half of itself.
        #expect(PhotoFit.showsWhole(photoWidth: 3024, photoHeight: 4032, screenWidth: 1366, screenHeight: 1024))
        // A panorama, and a sideways photo on an upright iPad
        #expect(PhotoFit.showsWhole(photoWidth: 12_000, photoHeight: 3000, screenWidth: 1366, screenHeight: 1024))
        #expect(PhotoFit.showsWhole(photoWidth: 4032, photoHeight: 3024, screenWidth: 1024, screenHeight: 1366))
        // A square photo on a sideways iPad keeps under three quarters of itself.
        #expect(PhotoFit.showsWhole(photoWidth: 2000, photoHeight: 2000, screenWidth: 1366, screenHeight: 1024))
    }

    @Test func unknownSizesFill() {
        #expect(!PhotoFit.showsWhole(photoWidth: 0, photoHeight: 0, screenWidth: 1366, screenHeight: 1024))
        #expect(!PhotoFit.showsWhole(photoWidth: 3024, photoHeight: 4032, screenWidth: 0, screenHeight: 0))
    }
}

@Suite struct RecentPhotosTests {
    @Test func rememberTheLastFewOnly() {
        var recent = RecentPhotos(photoCount: 8)
        #expect(recent.capacity == 4)
        for id in ["a", "b", "c", "d", "e"] {
            recent.insert(id)
        }
        #expect(!recent.contains("a"))
        #expect(recent.contains("b") && recent.contains("e"))
        // Seeing one again doesn't push the others out.
        recent.insert("e")
        #expect(recent.contains("b"))
    }

    @Test func aRoundOfPhotosAllShownLatelyStartsOver() {
        // Two chosen albums that hold the same four photos: eight turns, four to remember.
        var recent = RecentPhotos(photoCount: 8)
        ["a", "b", "c", "d"].forEach { recent.insert($0) }
        let round = SlideshowRound()
        let now = instant(1000)
        let startsOver = round.isFollowed(plannedAt: now, now: now, recent: &recent)
        #expect(startsOver)
        #expect(!recent.contains("a") && !recent.contains("c"))
        // The one on screen isn't the next one too.
        #expect(recent.contains("d"))
        // With that one alone to show there is nothing to follow it, for a while.
        let startsOverAgain = round.isFollowed(plannedAt: now, now: now, recent: &recent)
        #expect(!startsOverAgain)
        #expect(recent.contains("d"))
    }

    @Test func withNothingToShowTheLibraryIsLeftAlone() {
        var recent = RecentPhotos(photoCount: 1)
        let planned = instant(10_000)
        func isFollowed(_ round: SlideshowRound, after seconds: TimeInterval) -> Bool {
            round.isFollowed(plannedAt: planned, now: planned.addingTimeInterval(seconds), recent: &recent)
        }
        // An album of screenshots, which are skipped.
        let empty = SlideshowRound()
        #expect(!isFollowed(empty, after: 0))
        #expect(!isFollowed(empty, after: 599))
        #expect(isFollowed(empty, after: 600))
        #expect(isFollowed(empty, after: -5))   // the clock was moved back

        // Photos that couldn't be loaded are tried again sooner.
        var offline = SlideshowRound()
        offline.missed()
        #expect(!isFollowed(offline, after: 15))
        #expect(isFollowed(offline, after: 60))

        // A round that showed something is followed at once.
        var usual = SlideshowRound()
        usual.missed()
        usual.showed()
        #expect(isFollowed(usual, after: 0))
    }

    @Test func aTinySlideshowStillTurns() {
        #expect(RecentPhotos(photoCount: 1).capacity == 0)
        var recent = RecentPhotos(photoCount: 1)
        recent.insert("a")
        #expect(!recent.contains("a"))
        #expect(RecentPhotos(photoCount: 10_000).capacity == 30)
    }
}

@Suite struct OnThisDayTests {
    private let today = LocalDay(year: 2026, month: 12, day: 12)

    @Test func aBusyDayIsThinnedEvenly() {
        #expect(OnThisDay.picks(from: 0).isEmpty)
        #expect(OnThisDay.picks(from: 5) == [0, 1, 2, 3, 4])
        #expect(OnThisDay.picks(from: 100, most: 4) == [0, 25, 50, 75])
        #expect(OnThisDay.picks(from: 7, most: 3) == [0, 2, 4])
        #expect(OnThisDay.picks(from: 300).count == OnThisDay.mostPerYear)
        #expect(Set(OnThisDay.picks(from: 21)).count == 20)
    }

    @Test func everyEarlierYearNewestFirst() {
        #expect(OnThisDay.days(before: today, backTo: 2023) == [
            LocalDay(year: 2025, month: 12, day: 12),
            LocalDay(year: 2024, month: 12, day: 12),
            LocalDay(year: 2023, month: 12, day: 12),
        ])
        #expect(OnThisDay.days(before: today, backTo: 2026).isEmpty)
        #expect(OnThisDay.days(before: today, backTo: 2030).isEmpty)
        // A photo dated 1904 by mistake doesn't send the search back that far.
        #expect(OnThisDay.days(before: today, backTo: 1904).count == OnThisDay.mostYears)
    }

    @Test func leapDaysComeRoundInLeapYearsOnly() {
        let leapDay = LocalDay(year: 2028, month: 2, day: 29)
        #expect(OnThisDay.days(before: leapDay, backTo: 2016).map(\.year) == [2024, 2020, 2016])
        #expect(OnThisDay.isLeapYear(2000) && !OnThisDay.isLeapYear(1900))
    }

    @Test func spansCoverTheDayWhereTheFamilyLives() throws {
        let spans = OnThisDay.spans(before: today, backTo: 2025, timeZone: newYork)
        let span = try #require(spans.first)
        #expect(spans.count == 1)
        // Midnight to midnight in Orlando, five hours behind UTC in December.
        #expect(span.lowerBound == LocalDay(year: 2025, month: 12, day: 12).start(in: .gmt).addingTimeInterval(5 * 3600))
        #expect(span.upperBound.timeIntervalSince(span.lowerBound) == 86_400)
    }

    @Test func yearsAgoOnlyForThisDay() {
        let fourOClock: TimeInterval = 16 * 3600
        let threeYearsAgo = LocalDay(year: 2023, month: 12, day: 12).start(in: newYork).addingTimeInterval(fourOClock)
        #expect(OnThisDay.yearsAgo(threeYearsAgo, today: today, timeZone: newYork) == 3)
        let dayBefore = threeYearsAgo.addingTimeInterval(-86_400)
        #expect(OnThisDay.yearsAgo(dayBefore, today: today, timeZone: newYork) == nil)
        let thisMorning = today.start(in: newYork).addingTimeInterval(9 * 3600)
        #expect(OnThisDay.yearsAgo(thisMorning, today: today, timeZone: newYork) == nil)
    }
}

@Suite struct PhotoCaptionTests {
    private let today = LocalDay(year: 2026, month: 12, day: 12)

    private func taken(_ year: Int, _ month: Int, _ day: Int) -> Date {
        LocalDay(year: year, month: month, day: day).start(in: newYork).addingTimeInterval(14 * 3600)
    }

    @Test func saysWhenAndWhere() {
        #expect(PhotoCaption.text(taken: taken(2024, 3, 9), park: "EPCOT", today: today, timeZone: newYork) == "EPCOT · March 2024")
        #expect(PhotoCaption.text(taken: taken(2024, 3, 9), park: nil, today: today, timeZone: newYork) == "March 2024")
        #expect(PhotoCaption.text(taken: nil, park: "Magic Kingdom", today: today, timeZone: newYork) == "Magic Kingdom")
        #expect(PhotoCaption.text(taken: nil, park: nil, today: today, timeZone: newYork) == nil)
    }

    @Test func thisDayInEarlierYearsCountsTheYears() {
        #expect(PhotoCaption.text(taken: taken(2023, 12, 12), park: "Magic Kingdom", today: today, timeZone: newYork) == "Magic Kingdom · 3 years ago today")
        #expect(PhotoCaption.text(taken: taken(2025, 12, 12), park: nil, today: today, timeZone: newYork) == "1 year ago today")
        #expect(PhotoCaption.text(taken: taken(2026, 12, 12), park: nil, today: today, timeZone: newYork) == "Today")
    }
}

@Suite struct ParkFinderTests {
    private let magicKingdom = ParkLocation(id: "mk", name: "Magic Kingdom Park", latitude: 28.4160036778, longitude: -81.5811902834, timeZoneID: "America/New_York")
    private let epcot = ParkLocation(id: "epcot", name: "EPCOT", latitude: 28.3762301397, longitude: -81.5494047655, timeZoneID: "America/New_York")
    private let studios = ParkLocation(id: "usf", name: "Universal Studios Florida", latitude: 28.477986, longitude: -81.468386, timeZoneID: "America/New_York")
    private let islands = ParkLocation(id: "ioa", name: "Universal Islands of Adventure", latitude: 28.471778, longitude: -81.470832, timeZoneID: "America/New_York")

    @Test func photosAcrossAParkCountAsTakenThere() {
        let finder = ParkFinder(parks: [magicKingdom, epcot])
        // Cinderella Castle and Haunted Mansion, from a point at Magic Kingdom's gate
        #expect(finder.park(latitude: 28.4195, longitude: -81.5812)?.id == "mk")
        #expect(finder.park(latitude: 28.4209, longitude: -81.5830)?.id == "mk")
        // The American Adventure, across World Showcase from EPCOT's gate
        #expect(finder.park(latitude: 28.3679, longitude: -81.5494)?.id == "epcot")
    }

    @Test func photosElsewhereCountForNoPark() {
        let finder = ParkFinder(parks: [magicKingdom, epcot])
        // Downtown Orlando, and the other side of the world
        #expect(finder.park(latitude: 28.5384, longitude: -81.3789) == nil)
        #expect(finder.park(latitude: -28.4160, longitude: 98.4188) == nil)
        #expect(ParkFinder(parks: []).park(latitude: 28.4160, longitude: -81.5812) == nil)
        #expect(ParkFinder(parks: []).isEmpty)
    }

    @Test func theNearerOfTwoNeighborsWins() {
        let finder = ParkFinder(parks: [studios, islands])
        // Diagon Alley, and Hogsmeade, with the parks a short walk apart
        #expect(finder.park(latitude: 28.4795, longitude: -81.4700)?.id == "usf")
        #expect(finder.park(latitude: 28.4721, longitude: -81.4732)?.id == "ioa")
    }

    @Test func parksOnTheDateLineStillMatch() {
        let east = ParkLocation(id: "east", name: "East", latitude: -16.5, longitude: 179.999, timeZoneID: nil)
        #expect(ParkFinder(parks: [east]).park(latitude: -16.5, longitude: -179.999)?.id == "east")
    }
}
