//
//  TripsAPI.swift
//  wravel
//

import Foundation

/// `TripRead` from the backend.
struct Trip: Codable, Identifiable, Equatable {
    let id: String
    var title: String
    var description: String?
    /// Calendar dates in "yyyy-MM-dd" form (the API's `date` type — no time component),
    /// so they're kept as strings rather than `Date`.
    var startDate: String
    var endDate: String
    var coverImageUrl: String?
    /// The areas (countries/cities) this trip covers, in order. Optional so trips
    /// still decode from a backend that doesn't send the field yet.
    var areas: [Area]?
    /// Ids of `areas` that have no photos yet. The trip is usable as is; the client
    /// asks `POST /areas/refresh-photos` for these and patches the areas in.
    var areasMissingPhotos: [String]?
    var ownerId: String?
    /// Everyone on the trip, owner included, in the order they were added. Optional so
    /// trips still decode from a backend that doesn't send the field yet.
    var members: [TripMember]?
    /// Shared by the trips in one group: a trip and the segments members add before or
    /// after it. Nil for a trip on its own.
    var groupId: String?
    /// The trip this one was added as a segment of; nil for a trip that wasn't, or
    /// once that trip is deleted (the group stays).
    var extendsTripId: String?
    /// In the trip list only: the user's other trips in this one's group, by start date.
    /// The list shows them as one entry, whose `startDate`/`endDate` then span them all.
    var extensions: [Trip]?
    /// The key of the pricing schedule the trip was created under, which it's priced by
    /// for good (see `PricingStore`). Nil from a server that doesn't send it yet.
    var priceSchedule: String?
    let createdAt: Date
    let updatedAt: Date
}

enum TripRole: String, Codable {
    /// Posts group items and manages members.
    case organizer
    /// Adds their own items and RSVPs.
    case member
}

/// `TripMemberRead` — a person on the trip, by email. `user` is nil until someone
/// with that email has an account.
struct TripMember: Codable, Identifiable, Equatable {
    let id: String
    var email: String
    var user: User?
    var role: TripRole
    /// What to call them: their account's name once they have one, else the name an
    /// organizer gave them. Nil when there's neither, or from a server that doesn't
    /// send it yet.
    var displayName: String? = nil

    /// The name to show for them, if there is one.
    var name: String? { displayName ?? user?.displayName }
}

extension Trip {
    /// Parses the API's "yyyy-MM-dd" calendar dates.
    fileprivate static let isoDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    fileprivate static let monthDay = Date.FormatStyle.dateTime.month(.abbreviated).day()
    fileprivate static let monthDayYear = Date.FormatStyle.dateTime.month(.abbreviated).day().year()

    /// The trip's first and last days as midnight in the device zone, or nil if either
    /// date doesn't parse.
    var dateRange: ClosedRange<Date>? {
        guard let start = Self.isoDate.date(from: startDate),
              let end = Self.isoDate.date(from: endDate) else { return nil }
        return start...max(start, end)
    }

    /// Today as a "yyyy-MM-dd" date in the device's time zone, for comparing with trip
    /// dates (which sort correctly as strings).
    static func isoDateString(for date: Date = .now) -> String {
        isoDate.string(from: date)
    }

    /// Splits trips into upcoming (including any in progress), soonest first, and past
    /// (ended before `today`), most recent first.
    static func upcomingAndPast(_ trips: [Trip], today: String = isoDateString()) -> (upcoming: [Trip], past: [Trip]) {
        let upcoming = trips
            .filter { $0.endDate >= today }
            .sorted { ($0.startDate, $0.endDate) < ($1.startDate, $1.endDate) }
        let past = trips
            .filter { $0.endDate < today }
            .sorted { ($0.startDate, $0.endDate) > ($1.startDate, $1.endDate) }
        return (upcoming, past)
    }
}

/// A trip as the server names it: its title and "yyyy-MM-dd" dates. `Trip` and the
/// smaller trip shapes some endpoints send (e.g. the account deletion check).
protocol DatedTrip {
    var title: String { get }
    var startDate: String { get }
    var endDate: String { get }
}

extension Trip: DatedTrip {}

extension DatedTrip {
    /// A human-readable date range, e.g. "Nov 1 – Nov 5, 2026".
    var dateRangeText: String {
        guard let start = Trip.isoDate.date(from: startDate),
              let end = Trip.isoDate.date(from: endDate) else {
            return "\(startDate) – \(endDate)"
        }
        let sameYear = Calendar.current.component(.year, from: start) == Calendar.current.component(.year, from: end)
        let startText = (sameYear ? Trip.monthDay : Trip.monthDayYear).format(start)
        return "\(startText) – \(Trip.monthDayYear.format(end))"
    }
}

#if DEBUG
extension Trip {
    static let sample = Trip(
        id: "sample",
        title: "Tokyo",
        description: "Autumn trip through Shinjuku",
        startDate: "2026-11-01",
        endDate: "2026-11-05",
        coverImageUrl: nil,
        createdAt: .now,
        updatedAt: .now
    )
}
#endif

/// Request shapes for the trips endpoints.
///
///     GET   /trips             -> [TripRead]
///     POST  /trips  TripCreate -> TripRead (201)
///     PATCH /trips/{id} TripUpdate -> TripRead
///     PATCH /trips/{id}/members/{member_id} TripMemberUpdate -> TripMemberRead
enum TripsAPI {
    /// `TripCreate` — body for `POST /trips`. An optional `timezone` (IANA) seeds every
    /// day of the trip with that zone, so items can be added without picking a zone each
    /// time; it's sent on creation and left nil for edits (PATCH doesn't take it).
    /// The same shape is reused for edits via `update`.
    ///
    /// `areaIds` replaces the trip's whole set of areas. Nil keys are omitted, so on
    /// an edit leave it nil to keep the existing areas untouched.
    ///
    /// `members` lists everyone besides the creator. On an edit it replaces the
    /// roster, matched by email (the owner is always kept); leave it nil to keep the
    /// roster untouched.
    struct CreateRequest: Encodable {
        let title: String
        let description: String?
        let startDate: String
        let endDate: String
        var timezone: String?
        var areaIds: [String]?
        var members: [MemberRequest]?
        /// PATCH only: tell the trip's other members what changed.
        var notifyMembers: Bool?
        /// POST only: the trip to group this one with, making it a segment in that trip's
        /// group.
        var extendsTripId: String?
        /// The charge a quote showed the user for this save. The server refuses the
        /// save (409) if it would now charge something else.
        var expectedPriceCents: Int?

        private enum CodingKeys: String, CodingKey {
            case title, description, startDate, endDate, timezone, areaIds, members, notifyMembers, extendsTripId, expectedPriceCents
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(title, forKey: .title)
            // Always sent, so an edit that empties the description clears it rather
            // than leaving the old one.
            try c.encode(description, forKey: .description)
            try c.encode(startDate, forKey: .startDate)
            try c.encode(endDate, forKey: .endDate)
            try c.encodeIfPresent(timezone, forKey: .timezone)
            try c.encodeIfPresent(areaIds, forKey: .areaIds)
            try c.encodeIfPresent(members, forKey: .members)
            try c.encodeIfPresent(notifyMembers, forKey: .notifyMembers)
            try c.encodeIfPresent(extendsTripId, forKey: .extendsTripId)
            try c.encodeIfPresent(expectedPriceCents, forKey: .expectedPriceCents)
        }
    }

    /// `TripMemberCreate`. A nil `role` lets the server default to `member`. `name` is
    /// what to call someone until they have an account; nil leaves it out, which keeps
    /// the name of someone already on the trip.
    struct MemberRequest: Encodable, Equatable {
        let email: String
        var role: TripRole?
        var name: String?
    }

    /// `TripMemberUpdate` — body for `PATCH /trips/{id}/members/{member_id}`. Only the
    /// name for now; nil clears it.
    struct MemberUpdate: Encodable, Equatable {
        var name: String?

        private enum CodingKeys: String, CodingKey { case name }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            // Always sent: a left-out name is kept, so clearing one needs the null.
            try c.encode(name, forKey: .name)
        }
    }

    static let list = Endpoint(path: "/trips", cachesResponse: true)

    /// One trip with its own dates (the list's span a trip's whole group).
    static func read(id: String) -> Endpoint {
        Endpoint(path: "/trips/\(id)")
    }

    static func create(_ body: CreateRequest) -> Endpoint {
        Endpoint(path: "/trips", method: .post, body: body)
    }

    static func update(id: String, _ body: CreateRequest) -> Endpoint {
        Endpoint(path: "/trips/\(id)", method: .patch, body: body)
    }

    /// What `create(body)` would charge, with the user's balance and any shortfall.
    /// Nothing is saved.
    static func quote(_ body: CreateRequest) -> Endpoint {
        Endpoint(path: "/trips/quote", method: .post, body: body)
    }

    /// What `update(id:body)` would charge (or refund). Organizers only.
    static func quote(id: String, _ body: CreateRequest) -> Endpoint {
        Endpoint(path: "/trips/\(id)/quote", method: .post, body: body)
    }

    /// Organizers only; renames one person on the trip -> `TripMemberRead`.
    static func updateMember(tripId: String, memberId: String, _ body: MemberUpdate) -> Endpoint {
        Endpoint(path: "/trips/\(tripId)/members/\(memberId)", method: .patch, body: body)
    }

    /// Owner only; deletes the trip with everything on it. 204.
    static func delete(id: String) -> Endpoint {
        Endpoint(path: "/trips/\(id)", method: .delete)
    }
}
