//
//  AccountAPI.swift
//  wravel
//

import Foundation

/// The signed-in user's account: its profile, whether it can be deleted, and what
/// deleting it does.
enum AccountAPI {
    /// `UserUpdate`: body for `PATCH /users/me`. Every field is sent, so the account ends
    /// up exactly as edited; "" clears a part of the legal name.
    struct ProfileUpdate: Encodable {
        let displayName: String
        let firstName: String
        let middleName: String
        let lastName: String
    }

    /// Saves the display name and legal name; returns the account as it is now.
    static func updateProfile(displayName: String, legalName: LegalName) -> Endpoint {
        Endpoint(
            path: "/users/me",
            method: .patch,
            body: ProfileUpdate(
                displayName: displayName,
                firstName: legalName.first ?? "",
                middleName: legalName.middle ?? "",
                lastName: legalName.last ?? ""
            )
        )
    }

    /// `AccountDeletionEligibility`: what deleting the account would do, for the delete
    /// account page.
    struct DeletionEligibility: Codable, Equatable {
        /// False while any trip is blocking.
        let canDelete: Bool
        /// Forfeited with the account: credits aren't cashed out.
        let creditsBalanceCents: Int
        /// Owned trips that must be handed off, emptied or deleted first.
        let blockingTrips: [BlockingTrip]
        /// Owned trips with nobody else on them, or only guests without an account,
        /// which are deleted with the account.
        let tripsToDelete: [DeletedTrip]
        /// Trips they're on but don't own, which they stay on as a guest without an
        /// account: the email and any name the organizer gave them.
        let tripsAsGuest: [TripRef]
    }

    /// `TripRef`: a trip named in the eligibility check.
    struct TripRef: Codable, Equatable, Identifiable, DatedTrip {
        let id: String
        let title: String
        /// "yyyy-MM-dd", as on `Trip`.
        let startDate: String
        let endDate: String
    }

    /// `BlockingTrip`: an owned trip that stops the account from being deleted, and why.
    struct BlockingTrip: Codable, Equatable, Identifiable, DatedTrip {
        let id: String
        let title: String
        let startDate: String
        let endDate: String
        /// Why it blocks. A string rather than an enum, so a reason added on the server
        /// later still decodes and shows its `message`.
        let reason: String
        /// The same as `reason`, written for a person.
        let message: String
        /// For `registeredMembers`: the others on the trip with an account, who it can
        /// be handed to. Organizers first, then in roster order.
        let registeredMembers: [TripMember]

        /// The reasons this app knows how to show; anything else falls back to `message`.
        enum Reason: String {
            /// Someone else with a Wravel account is on the trip.
            case registeredMembers = "registered_members"
        }

        var knownReason: Reason? { Reason(rawValue: reason) }
    }

    /// `DeletedTrip`: an owned trip that goes with the account.
    struct DeletedTrip: Codable, Equatable, Identifiable, DatedTrip {
        let id: String
        let title: String
        let startDate: String
        let endDate: String
        /// Others on it without an account, who lose the plan with it.
        let guests: [TripMember]
    }

    static let deletionEligibility = Endpoint(path: "/users/me/deletion-eligibility")

    /// `AccountDeletionRequest`: the password, checked again before anything goes.
    struct DeletionRequest: Encodable {
        let password: String
    }

    /// Deletes the account for good. 401 for a wrong password; 409 while a trip still
    /// blocks it (the eligibility check says which).
    static func delete(password: String) -> Endpoint {
        Endpoint(path: "/users/me", method: .delete, body: DeletionRequest(password: password), checksPassword: true)
    }
}
