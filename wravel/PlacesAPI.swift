//
//  PlacesAPI.swift
//  wravel
//

import Foundation

/// `PlaceRead` from the backend — an internal place in our own database. Registered
/// from a Google place id via `POST /places`, which stores it and hands back this
/// record; the backend enriches it (address, coords, …) afterward. The `id` is what
/// trip items reference as `place_id` / `end_place_id`.
///
/// Only the fields the app currently uses are decoded; extra keys (area, google_data,
/// timestamps, …) are ignored, and enriched fields may be null right after creation.
struct Place: Codable, Identifiable, Equatable {
    let id: String
    /// Null right after creation — the backend enriches name/address/coords later.
    let name: String?
    let category: String?
    /// A short code for the place, e.g. an airport's IATA code ("LAX").
    let code: String?
    let address: String?
    let latitude: Double?
    let longitude: Double?
    let timezone: String?
    let photoUrl: String?
    let googlePlaceId: String?
    /// The venue's cover photo, resolved from Google by the backend. Nil when the place
    /// has no usable photo.
    let coverPhoto: CoverPhoto?

    /// The place's IANA timezone, if the backend has resolved one.
    var timeZone: TimeZone? {
        timezone.flatMap(TimeZone.init(identifier:))
    }
}

/// `CoverPhoto` on `PlaceRead`: a Google place photo the backend has already resolved.
///
/// `url` embeds an API key and redirects to a short-lived CDN image, so it's for the
/// current render only: never persist it, rewrite it, or re-host the bytes. A fresh one
/// comes with the next fetch of the place. Google requires showing `attributions`
/// wherever the image appears.
struct CoverPhoto: Codable, Equatable {
    let url: URL
    let attributions: [Attribution]
    /// Advisory only: the server owns refreshing the photo.
    let isStale: Bool?

    /// A photographer credit; link the name to `uri` when present. Google can omit the
    /// name, in which case there's nothing to show for this entry.
    struct Attribution: Codable, Equatable {
        let displayName: String?
        let uri: URL?
    }

    private enum CodingKeys: String, CodingKey { case url, attributions, isStale }

    /// Tolerates a missing `attributions` list as empty.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        url = try c.decode(URL.self, forKey: .url)
        attributions = try c.decodeIfPresent([Attribution].self, forKey: .attributions) ?? []
        isStale = try c.decodeIfPresent(Bool.self, forKey: .isStale)
    }
}

/// Request shapes for places.
///
///     POST /places          PlaceFromGoogle       -> PlaceRead (201)
///     POST /places/refresh  PlacesRefreshRequest  -> PlacesRefreshResponse
///     GET  /places/airports ?q=&limit=            -> [PlaceRead]
///     GET  /places/proximity-search/{trip_id} ?q=&session_token=&date=&item_id=
///                                                  -> [PlacePrediction]
enum PlacesAPI {
    /// `PlaceFromGoogle` — body for `POST /places`. The one thing the client supplies
    /// to register a place is its Google place id; the backend fills in the rest.
    /// `sessionToken` is the search the id was picked from, if any, so Google bills
    /// the search and the pick as one session.
    struct CreateRequest: Encodable {
        let googlePlaceId: String
        let sessionToken: String?
    }

    static func create(googlePlaceId: String, sessionToken: String? = nil) -> Endpoint {
        Endpoint(path: "/places", method: .post, body: CreateRequest(googlePlaceId: googlePlaceId, sessionToken: sessionToken))
    }

    /// `PlacePrediction` — one suggestion from a trip's place search. Pick it by
    /// sending `googlePlaceId` and the search's session token to `POST /places`.
    struct Prediction: Decodable, Equatable {
        let googlePlaceId: String
        let name: String
        let secondaryText: String?
        /// Straight-line metres from where the search was biased, when it was.
        let distanceM: Int?
    }

    /// Google place suggestions for `query`, which the server ranks toward where the
    /// traveller will be on `date` (the day being planned). `itemId` is the item being
    /// edited, which the server leaves out so search isn't drawn to the place it's
    /// replacing. `sessionToken` is one value per search, sent with every keystroke
    /// and then with the pick.
    static func search(
        tripId: String,
        query: String,
        sessionToken: String,
        date: Date? = nil,
        itemId: String? = nil
    ) -> Endpoint {
        var items = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "session_token", value: sessionToken),
        ]
        if let date {
            items.append(URLQueryItem(name: "date", value: searchDay.string(from: date)))
        }
        if let itemId {
            items.append(URLQueryItem(name: "item_id", value: itemId))
        }
        return Endpoint(path: "/places/proximity-search/\(tripId)", query: items)
    }

    /// The day a form's wall clock falls on. Form times are wall clocks on the device
    /// zone's canvas (see `TripItemDraft`), so this reads them in the device zone.
    private static let searchDay: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    /// The most ids `POST /places/refresh` accepts in one request.
    static let refreshBatchLimit = 100

    /// `PlacesRefreshRequest` — the ids an itinerary flagged as stale.
    struct RefreshRequest: Encodable {
        let placeIds: [String]
    }

    /// `PlacesRefreshResponse` — the current state of each requested place the server
    /// knows, keyed by id, after a best-effort refresh from Google.
    struct RefreshResponse: Decodable {
        let places: [String: Place]
    }

    /// Refreshes up to `refreshBatchLimit` places. The server only re-fetches the ones
    /// still due, so repeat calls (or two clients on one trip) don't double-bill.
    static func refresh(placeIds: [String]) -> Endpoint {
        Endpoint(path: "/places/refresh", method: .post, body: RefreshRequest(placeIds: placeIds))
    }

    /// Airports in our own database whose IATA code or name matches `query`, best
    /// matches first (exact code, then code prefix, then name). For the ends of a
    /// flight, so they come from our curated list rather than a broad Google search.
    static func searchAirports(_ query: String, limit: Int = 10) -> Endpoint {
        Endpoint(path: "/places/airports", query: [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "limit", value: String(limit)),
        ])
    }
}
