import Foundation

// A family with an iPad on the wall and phones in their pockets sets Aurora up once: the
// people, the parks, the starred rides and the ride alerts are the same on every device
// signed in to the same iCloud account. The rest, such as the board's layout, stays with
// each device.
//
// Every device keeps a whole copy of what is shared, in which each thing carries the time
// it was last changed and by which device. Two copies are put together one thing at a
// time, the later change winning, so it doesn't matter which device hears from which, in
// what order, or how often: they all end up the same. A removal is kept as a change like
// any other, or a device that hadn't heard of it would bring the thing back.

/// When something shared was last changed, and by which device.
public struct ChangeStamp: Hashable, Codable, Sendable {
    public var at: Date
    /// The device that made the change, to settle two changes at the same moment.
    public var by: String

    public init(at: Date, by: String) {
        self.at = at
        self.by = by
    }

    /// For what was set up on a device before it had anyone to share with. Any change made
    /// since counts for more.
    static let beforeSharing = Date(timeIntervalSince1970: 0)
    /// For someone set up on two devices, who became one person when the devices met. It
    /// counts for more than what was there before, and for less than any real change.
    static let asDevicesMet = Date(timeIntervalSince1970: 1)
}

/// One thing the family's devices share, as it was last changed.
public struct SharedItem<Value: Codable & Hashable & Sendable>: Hashable, Codable, Sendable {
    /// Nil once it has been removed.
    public var value: Value?
    public var changed: ChangeStamp

    public init(_ value: Value?, changed: ChangeStamp) {
        self.value = value
        self.changed = changed
    }

    /// Whether this is the one to keep of two devices' versions. Both devices come to the
    /// same answer, whichever way round they ask.
    func wins(over other: SharedItem) -> Bool {
        if changed.at != other.changed.at { return changed.at > other.changed.at }
        // Two devices that were set up apart keep what either of them had.
        if (value == nil) != (other.value == nil) { return value != nil }
        if changed.by != other.changed.by { return changed.by > other.changed.by }
        return String(describing: value) >= String(describing: other.value)
    }
}

/// Someone in the family, as every device knows them. Their photo and the calendars linked
/// to them belong to each device, and stay there.
public struct SharedPerson: Hashable, Codable, Sendable {
    public var name: String
    public var emoji: String
    public var color: PaletteColor

    public init(name: String, emoji: String, color: PaletteColor) {
        self.name = name
        self.emoji = emoji
        self.color = color
    }

    init(_ member: FamilyMember) {
        self.init(name: member.name, emoji: member.emoji, color: member.color)
    }

    /// The name as it is compared, so "Mom" and "mom " are one person.
    var matchingName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

/// Everything the family's devices share.
public struct SharedSetup: Hashable, Codable, Sendable {
    /// Starred rides, by identifier.
    public private(set) var stars: [String: SharedItem<Bool>] = [:]
    /// Parks, by identifier. The Orlando parks every copy of Aurora starts with count as
    /// followed until a device says otherwise, so they are only listed here once one has.
    public private(set) var parks: [String: SharedItem<FollowedPark>] = [:]
    public private(set) var parkOrder: SharedItem<[String]>?
    /// Parks that are never tonight's pick, by identifier. A family's passes are the same
    /// whichever device they look at.
    public private(set) var leftOutParks: [String: SharedItem<Bool>] = [:]
    /// The family, by identifier.
    public private(set) var people: [String: SharedItem<SharedPerson>] = [:]
    public private(set) var peopleOrder: SharedItem<[String]>?
    /// Ride alerts, by ride. An alert that goes off stays here until its day is over, so
    /// that it goes off on the family's other devices too.
    public private(set) var alerts: [String: SharedItem<WaitAlert>] = [:]

    public init() {}

    enum CodingKeys: String, CodingKey {
        case stars, parks, parkOrder, leftOutParks, people, peopleOrder, alerts
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // One thing that cannot be read is left out, rather than losing them all.
        stars = container.value(.stars, default: [String: Lossy<SharedItem<Bool>>]()).compactMapValues(\.value)
        parks = container.value(.parks, default: [String: Lossy<SharedItem<FollowedPark>>]()).compactMapValues(\.value)
        parkOrder = container.value(.parkOrder, default: nil)
        leftOutParks = container.value(.leftOutParks, default: [String: Lossy<SharedItem<Bool>>]()).compactMapValues(\.value)
        people = container.value(.people, default: [String: Lossy<SharedItem<SharedPerson>>]()).compactMapValues(\.value)
        peopleOrder = container.value(.peopleOrder, default: nil)
        alerts = container.value(.alerts, default: [String: Lossy<SharedItem<WaitAlert>>]()).compactMapValues(\.value)
    }

    // MARK: Putting two copies together

    /// This copy and another, each thing as it was last changed.
    public func merged(with other: SharedSetup) -> SharedSetup {
        var result = self
        result.stars.merge(other.stars, uniquingKeysWith: Self.latest)
        result.parks.merge(other.parks, uniquingKeysWith: Self.latest)
        result.leftOutParks.merge(other.leftOutParks, uniquingKeysWith: Self.latest)
        result.people.merge(other.people, uniquingKeysWith: Self.latest)
        result.alerts.merge(other.alerts, uniquingKeysWith: Self.latest)
        result.parkOrder = Self.together(parkOrder, other.parkOrder)
        result.peopleOrder = Self.together(peopleOrder, other.peopleOrder)
        result.uniteNamesakes(unlessTogetherIn: [peopleOrder, other.peopleOrder].compactMap { $0?.value })
        return result
    }

    private static func latest<Value>(_ first: SharedItem<Value>, _ second: SharedItem<Value>) -> SharedItem<Value> {
        first.wins(over: second) ? first : second
    }

    /// The later of two orders, and after it whatever only the other one mentions, so that
    /// people added on two devices at once come in the same order on both.
    private static func together(_ first: SharedItem<[String]>?, _ second: SharedItem<[String]>?) -> SharedItem<[String]>? {
        guard let first else { return second }
        guard let second else { return first }
        var kept = latest(first, second)
        let other = kept == first ? second : first
        let order = kept.value ?? []
        kept.value = order + (other.value ?? []).filter { !order.contains($0) }
        return kept
    }

    /// Makes one person of someone who was set up on two devices before they shared
    /// anything, going by the name.
    ///
    /// Only people no device has had side by side can be the same person. Two in one of
    /// `families`, the people each copy lists, are two people whatever they are called: a
    /// second Grandma added on the phone, or someone whose name is only half typed.
    private mutating func uniteNamesakes(unlessTogetherIn families: [[String]]) {
        let present = people.filter { $0.value.value.map { !$0.matchingName.isEmpty } ?? false }
        for (_, namesakes) in Dictionary(grouping: present, by: { $0.value.value?.matchingName ?? "" }) where namesakes.count > 1 {
            let ids = Set(namesakes.map(\.key))
            guard !families.contains(where: { ids.intersection($0).count > 1 }) else { continue }
            // The one changed last stays, and of two never changed since, either will do as
            // long as every device picks the same one.
            let ranked = namesakes.sorted { first, second in
                let (one, two) = (first.value.changed.at, second.value.changed.at)
                return one != two ? one > two : first.key < second.key
            }
            let kept = ranked[0]
            for other in ranked.dropFirst() where other.value.changed.at == ChangeStamp.beforeSharing {
                // Who they became stands where the device would, which settles nothing here. A
                // device that looks later finds them by it, whatever they are called by then.
                people[other.key] = SharedItem(nil, changed: ChangeStamp(at: ChangeStamp.asDevicesMet, by: kept.key))
            }
        }
        // They take the place in the family of whoever became them. Someone this copy knows
        // nothing about, as before they have a name, isn't beside anyone yet.
        if let order = peopleOrder?.value {
            var seen = Set<String>()
            let places = order.map { successor(of: $0) ?? $0 }.filter { people[$0] != nil && seen.insert($0).inserted }
            peopleOrder?.value = places
        }
    }

    /// Who someone became when they turned out to be on another device too, by identifier.
    /// Nil for everyone else, and for someone who has been removed since.
    func successor(of id: String) -> String? {
        var seen = Set<String>()
        var current = id
        while let item = people[current], seen.insert(current).inserted {
            if item.value != nil { return current == id ? nil : current }
            guard item.changed.at == ChangeStamp.asDevicesMet else { return nil }
            current = item.changed.by
        }
        return nil
    }

    // MARK: What this device had

    /// Adds what this device has that the shared copy has never heard of, as set up before
    /// sharing. Nothing already known changes, so a device whose settings were lost gets
    /// them back rather than emptying everyone else's.
    public mutating func add(unknownFrom settings: HubSettings, waiting: [WaitAlert] = [], by device: String) {
        let stamp = ChangeStamp(at: ChangeStamp.beforeSharing, by: device)
        for alert in waiting where alerts[alert.rideID] == nil {
            alerts[alert.rideID] = SharedItem(alert, changed: ChangeStamp(at: alert.setAt, by: device))
        }
        for ride in settings.parks.favoriteAttractionIDs where stars[ride] == nil {
            stars[ride] = SharedItem(true, changed: stamp)
        }
        for park in settings.parks.tonight.leftOutParkIDs where leftOutParks[park] == nil {
            leftOutParks[park] = SharedItem(true, changed: stamp)
        }
        // Parks nobody has touched say nothing about what the family wants. Once they have
        // been, a park missing from the ones Aurora starts with was left out on purpose.
        if settings.parks.parks != ParksSettings.orlandoParks {
            let followed = Set(settings.parks.parks.map(\.id))
            for park in settings.parks.parks where parks[park.id] == nil {
                parks[park.id] = SharedItem(park, changed: stamp)
            }
            for park in ParksSettings.orlandoParks where !followed.contains(park.id) && parks[park.id] == nil {
                parks[park.id] = SharedItem(nil, changed: stamp)
            }
            if parkOrder == nil {
                parkOrder = SharedItem(settings.parks.parks.map(\.id), changed: stamp)
            }
        }
        let family = settings.family.filter { !SharedPerson($0).matchingName.isEmpty }
        for member in family where people[member.id.uuidString] == nil {
            people[member.id.uuidString] = SharedItem(SharedPerson(member), changed: stamp)
        }
        // Everyone here is listed side by side, which is how other devices know them apart.
        let ids = family.map(\.id.uuidString)
        if let order = peopleOrder {
            let listed = order.value ?? []
            peopleOrder?.value = listed + ids.filter { !listed.contains($0) }
        } else if !ids.isEmpty {
            peopleOrder = SharedItem(ids, changed: stamp)
        }
    }

    // MARK: Changes on this device

    /// Notes what the family changed on this device: only what differs between the two
    /// settings, so that nothing is taken for a change that wasn't one.
    ///
    /// - Returns: Whether anything shared changed.
    @discardableResult
    public mutating func note(from old: HubSettings, to new: HubSettings, by device: String, at now: Date) -> Bool {
        let before = self
        func mark(_ items: inout [String: SharedItem<Bool>], from old: Set<String>, to new: Set<String>) {
            for id in new.symmetricDifference(old) {
                items[id] = Self.change(items[id], to: new.contains(id) ? true : nil, by: device, at: now)
            }
        }
        mark(&stars, from: old.parks.favoriteAttractionIDs, to: new.parks.favoriteAttractionIDs)
        mark(&leftOutParks, from: old.parks.tonight.leftOutParkIDs, to: new.parks.tonight.leftOutParkIDs)

        let oldParks = Dictionary(old.parks.parks.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        let newParks = Dictionary(new.parks.parks.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        for (id, park) in newParks where oldParks[id] != park {
            parks[id] = Self.change(parks[id], to: park, by: device, at: now)
        }
        for id in oldParks.keys where newParks[id] == nil {
            parks[id] = Self.change(parks[id], to: nil, by: device, at: now)
        }
        if old.parks.parks.map(\.id) != new.parks.parks.map(\.id) {
            parkOrder = Self.change(parkOrder, to: new.parks.parks.map(\.id), by: device, at: now)
        }

        let oldPeople = Dictionary(old.family.map { ($0.id.uuidString, SharedPerson($0)) }, uniquingKeysWith: { $1 })
        let newPeople = Dictionary(new.family.map { ($0.id.uuidString, SharedPerson($0)) }, uniquingKeysWith: { $1 })
        for (id, person) in newPeople where oldPeople[id] != person {
            // Someone just added has no name yet, and is shared once they do. Someone whose
            // name is being typed again is still the same person.
            guard !person.matchingName.isEmpty || people[id] != nil else { continue }
            people[id] = Self.change(people[id], to: person, by: device, at: now)
        }
        for id in oldPeople.keys where newPeople[id] == nil && people[id] != nil {
            people[id] = Self.change(people[id], to: nil, by: device, at: now)
        }
        if old.family.map(\.id) != new.family.map(\.id) {
            peopleOrder = Self.change(peopleOrder, to: new.family.map(\.id.uuidString), by: device, at: now)
        }
        return self != before
    }

    /// Notes an alert set on this device, in place of any the ride had.
    public mutating func note(alert: WaitAlert, by device: String, at now: Date) {
        alerts[alert.rideID] = Self.change(alerts[alert.rideID], to: alert, by: device, at: now)
    }

    /// Notes an alert the family stopped on this device.
    public mutating func noteStopped(rideID: String, by device: String, at now: Date) {
        guard alerts[rideID]?.value != nil else { return }
        alerts[rideID] = Self.change(alerts[rideID], to: nil, by: device, at: now)
    }

    /// A change is always later than what it changes, even where another device's clock ran
    /// ahead, or a change made here would lose to the one it replaced.
    private static func change<Value>(_ item: SharedItem<Value>?, to value: Value?, by device: String, at now: Date) -> SharedItem<Value> {
        let previous = item?.changed.at ?? ChangeStamp.beforeSharing
        // Whole milliseconds, which come back from JSON exactly as they were.
        let moment = Date(timeIntervalSince1970: (now.timeIntervalSince1970 * 1000).rounded() / 1000)
        return SharedItem(value, changed: ChangeStamp(at: max(moment, previous.addingTimeInterval(0.001)), by: device))
    }

    /// Forgets alerts a day after they lapse. Every device drops the same ones, so none
    /// brings back what another let go.
    public mutating func tidy(at now: Date) {
        alerts = alerts.filter { _, item in
            let lapsed = item.value?.expires ?? item.changed.at.addingTimeInterval(86_400)
            return now < lapsed.addingTimeInterval(86_400)
        }
    }

    // MARK: Taking it up

    /// The parks the family follows, in their order.
    public var followedParks: [FollowedPark] {
        var followed = Dictionary(ParksSettings.orlandoParks.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        for (id, item) in parks {
            followed[id] = item.value
        }
        let order = parkOrder?.value ?? ParksSettings.orlandoParks.map(\.id)
        return Self.sorted(Array(followed.keys), by: order + ParksSettings.orlandoParks.map(\.id)).compactMap { followed[$0] }
    }

    /// The alerts still waiting for someone to stop them, or for their day to end.
    public func liveAlerts(at now: Date) -> [WaitAlert] {
        alerts.values.compactMap(\.value)
            .filter { now < $0.expires }
            .sorted { ($0.setAt, $0.rideID) < ($1.setAt, $1.rideID) }
    }

    /// This device's settings with everything the family shares brought up to date, and
    /// everything else as it was. People keep the photo and calendars they have here.
    public func applied(to settings: HubSettings) -> HubSettings {
        var result = settings
        result.parks.favoriteAttractionIDs = Set(stars.filter { $0.value.value == true }.keys)
        result.parks.tonight.leftOutParkIDs = Set(leftOutParks.filter { $0.value.value == true }.keys)
        if !parks.isEmpty || parkOrder != nil {
            result.parks.parks = followedParks
        }

        // Someone who turned out to be on another device too goes by the identifier both now
        // use, and what this device knows about them moves along.
        var family = settings.family
        for index in family.indices {
            let former = family[index]
            guard let id = successor(of: former.id.uuidString).flatMap(UUID.init(uuidString:)) else { continue }
            if let other = family.firstIndex(where: { $0.id == id }) {
                // Both are here, as when it was a third device that found them to be one.
                family[other].calendarIDs.formUnion(former.calendarIDs)
                family[other].photoID = family[other].photoID ?? former.photoID
            } else {
                family[index].id = id
            }
            // So does their health note. Where both had one the two are joined, or a sitter would
            // never see what the other one said.
            if var note = result.emergency.healthNote(for: former.id) {
                result.emergency.healthNotes.removeAll { $0.memberID == former.id }
                note.memberID = id
                result.emergency.setHealthNote(result.emergency.healthNote(for: id)?.joined(with: note) ?? note)
            }
        }
        let here = Dictionary(family.map { ($0.id.uuidString, $0) }, uniquingKeysWith: { first, _ in first })
        let shared = people.filter { $0.value.value != nil }
        let ids = Self.sorted(Array(shared.keys), by: peopleOrder?.value ?? [])
        result.family = ids.compactMap { key in
            guard let id = UUID(uuidString: key), let person = shared[key]?.value else { return nil }
            var member = here[key] ?? FamilyMember(id: id, name: person.name, emoji: person.emoji, color: person.color)
            member.name = person.name
            member.emoji = person.emoji
            member.color = person.color
            return member
        }
        // Someone being added here, who isn't shared until they have a name.
        result.family += family.filter { people[$0.id.uuidString] == nil }
        return result
    }

    /// Identifiers in a given order, and any it doesn't mention after them, by identifier,
    /// so that every device puts them the same way.
    private static func sorted(_ ids: [String], by order: [String]) -> [String] {
        let places = Dictionary(order.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
        return ids.sorted { (places[$0] ?? .max, $0) < (places[$1] ?? .max, $1) }
    }
}
