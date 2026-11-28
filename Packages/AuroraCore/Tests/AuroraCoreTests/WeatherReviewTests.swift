import Foundation
import Testing
@testable import AuroraCore

@Suite struct AlertEndTests {
    /// 7 AM in Orlando on Nov 28.
    private let sevenAMEastern = instant(nov26UTC + 60 * 3600)

    private let json = """
    {"type":"FeatureCollection","features":[
      {"properties":{"id":"flood","event":"Flood Warning","severity":"Severe","status":"Actual","messageType":"Update",
        "onset":"2026-11-27T21:15:00-05:00","ends":null,"expires":"2026-11-28T09:15:00-05:00",
        "parameters":{"NWSheadline":["FLOOD WARNING REMAINS IN EFFECT UNTIL FURTHER NOTICE"],
                      "VTEC":["/O.CON.KMLB.FL.W.0003.000000T0000Z-000000T0000Z/"]}}},
      {"properties":{"id":"hurricane","event":"Hurricane Warning","severity":"Extreme","status":"Actual","messageType":"Update",
        "onset":"2026-11-27T11:00:00-05:00","ends":null,"expires":"2026-11-28T11:00:00-05:00",
        "parameters":{"VTEC":["/O.CON.KMFL.HU.W.1012.000000T0000Z-000000T0000Z/"]}}},
      {"properties":{"id":"statement","event":"Special Weather Statement","severity":"Moderate","status":"Actual","messageType":"Alert",
        "onset":"2026-11-28T05:45:00-05:00","ends":null,"expires":"2026-11-28T06:45:00-05:00",
        "parameters":{"NWSheadline":["LIGHT SNOW WILL IMPACT THE AREA UNTIL 645 AM EST"]}}},
      {"properties":{"id":"wind","event":"Wind Advisory","severity":"Moderate","status":"Actual","messageType":"Alert",
        "onset":"2026-11-28T05:00:00-05:00","ends":"2026-11-28T18:00:00-05:00","expires":"2026-11-28T09:00:00-05:00",
        "parameters":{"VTEC":["/O.NEW.KMLB.WI.Y.0004.000000T0000Z-000000T0000Z/"]}}},
      {"properties":{"id":"odd","event":"Heat Advisory","severity":"Moderate","status":"Actual","messageType":"Alert",
        "onset":"2026-11-28T05:00:00-05:00","ends":null,"expires":"2026-11-28T10:00:00-05:00",
        "parameters":{"VTEC":"not a list"}}}
    ]}
    """

    private func alert(_ id: String) throws -> WeatherAlert {
        try #require(try NWSAlerts.parse(Data(json.utf8)).first { $0.id == id })
    }

    @Test func aHazardUntilFurtherNoticeHasNoEndToShow() throws {
        let flood = try alert("flood")
        #expect(flood.isUntilFurtherNotice)
        #expect(flood.ends == nil)
        #expect(flood.timing(at: sevenAMEastern) == .ongoing)
        #expect(try alert("hurricane").timing(at: sevenAMEastern) == .ongoing)
        // The message still lapses when it is not renewed, as when the hub is offline.
        #expect(flood.isActive(at: sevenAMEastern))
        #expect(!flood.isActive(at: instant(nov26UTC + 62.5 * 3600)))
    }

    @Test func aMessageWithoutCodesEndsWhenItExpires() throws {
        let statement = try alert("statement")
        #expect(!statement.isUntilFurtherNotice)
        #expect(statement.timing(at: instant(nov26UTC + 59 * 3600)) == .until(instant(nov26UTC + 59.75 * 3600)))
    }

    @Test func aGivenEndIsAlwaysShown() throws {
        let wind = try alert("wind")
        #expect(!wind.isUntilFurtherNotice)
        #expect(wind.timing(at: sevenAMEastern) == .until(instant(nov26UTC + 71 * 3600)))
    }

    @Test func oddExtraDetailsKeepTheAlert() throws {
        let heat = try alert("odd")
        #expect(!heat.isUntilFurtherNotice)
        #expect(heat.timing(at: sevenAMEastern) == .until(instant(nov26UTC + 63 * 3600)))
    }

    @Test func recordedAlertsAllHaveAnEnd() throws {
        let alerts = try NWSAlerts.parse(Fixture.data("nws_alerts"))
        #expect(alerts.count == 6)
        #expect(alerts.allSatisfy { !$0.isUntilFurtherNotice })
    }

    @Test func onlyTheEndOfTheCodeCounts() {
        #expect(NWSAlerts.hasNoEnd("/O.CON.KMLB.FL.W.0003.000000T0000Z-000000T0000Z/"))
        #expect(!NWSAlerts.hasNoEnd("/O.CON.KSEW.CF.W.0008.000000T0000Z-261127T0000Z/"))
        #expect(!NWSAlerts.hasNoEnd("/00000.N.ER.000000T0000Z.000000T0000Z.000000T0000Z.OO/"))
    }
}

@Suite struct MapTileEdgeTests {
    @Test func placesPastThePolesGetTheEdgeTile() {
        #expect(MapTiles.tile(latitude: 90.53, longitude: 0, zoom: 7) == TileCoordinate(x: 64, y: 0, z: 7))
        #expect(MapTiles.tile(latitude: 91.7, longitude: -81.4, zoom: 7) == TileCoordinate(x: 35, y: 0, z: 7))
        #expect(MapTiles.tile(latitude: -90.4, longitude: 0, zoom: 7) == TileCoordinate(x: 64, y: 127, z: 7))
        #expect(MapTiles.tile(latitude: -180, longitude: 0, zoom: 2) == TileCoordinate(x: 2, y: 3, z: 2))
    }

    @Test func numbersThatAreNotPlacesStayOnTheMap() {
        #expect(MapTiles.tile(latitude: .nan, longitude: .infinity, zoom: 7) == TileCoordinate(x: 64, y: 64, z: 7))
        #expect(MapTiles.tile(latitude: 28.5, longitude: 1e300, zoom: 7).x == 127)
        #expect(MapTiles.tile(latitude: 28.5, longitude: -1e300, zoom: 7).x == 0)
        #expect(MapTiles.tile(latitude: -.infinity, longitude: .nan, zoom: 3) == TileCoordinate(x: 4, y: 4, z: 3))
    }
}
