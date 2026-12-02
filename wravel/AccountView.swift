//
//  AccountView.swift
//  wravel
//

import SwiftUI

/// The account page, pushed from the drawer. For now it only leads to deleting the
/// account.
struct AccountView: View {
    var body: some View {
        List {
            Section {
                NavigationLink {
                    DeleteAccountView()
                } label: {
                    HStack {
                        Label("Delete Account", systemImage: "trash")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.appError)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.appForeground.opacity(0.5))
                    }
                }
                .listRowBackground(Color.white.opacity(0.06))
            }
        }
        .accountPageStyle(title: "Account")
    }
}

/// Deleting the account. On opening it asks the server whether the account can go,
/// then shows what's in the way (if anything), the trips that go with it, the trips
/// they'd be taken off, and the credits they'd lose, with a delete button that's only
/// active when nothing is in the way.
struct DeleteAccountView: View {
    var api: APIClient = .shared

    @State private var eligibility: AccountAPI.DeletionEligibility?
    @State private var errorMessage: String?
    @State private var isLoading = false

    var body: some View {
        Group {
            if let eligibility {
                DeleteAccountContent(eligibility: eligibility, onDelete: {
                    // TODO: confirm with the password, then DELETE /users/me.
                })
            } else if let errorMessage {
                ContentUnavailableView {
                    Label("Couldn't check your account", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Try Again") { Task { await load() } }
                        .buttonStyle(.borderedProminent)
                        .tint(Color.appBackground)
                }
                .foregroundStyle(Color.appForeground)
            } else {
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.large)
                        .tint(Color.appForeground)
                    Text("Checking your account…")
                        .font(.subheadline)
                        .foregroundStyle(Color.appForeground.opacity(0.7))
                }
            }
        }
        .accountPageStyle(title: "Delete Account")
        // Every time the page opens, so it reflects trips handed off since.
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        if eligibility == nil { errorMessage = nil }
        do {
            eligibility = try await api.send(AccountAPI.deletionEligibility, as: AccountAPI.DeletionEligibility.self)
            errorMessage = nil
        } catch {
            // A failed refresh keeps showing the last answer.
            if eligibility == nil { errorMessage = error.localizedDescription }
        }
    }
}

/// The delete account page for a known eligibility, apart from loading it so the
/// previews can show each state.
struct DeleteAccountContent: View {
    let eligibility: AccountAPI.DeletionEligibility
    var onDelete: () -> Void = {}

    var body: some View {
        List {
            Section {
                statusHeader
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            if !eligibility.blockingTrips.isEmpty {
                Section {
                    ForEach(eligibility.blockingTrips) { trip in
                        BlockingTripRow(trip: trip)
                            .accountRow()
                    }
                } header: {
                    sectionHeader("Deal with these trips first")
                } footer: {
                    sectionFooter("Make someone else on the trip its owner, take them off it, or delete the trip, then come back here.")
                }
            }

            Section {
                if eligibility.tripsToDelete.isEmpty {
                    emptyRow("No trips will be deleted")
                } else {
                    ForEach(eligibility.tripsToDelete) { trip in
                        DeletedTripRow(trip: trip)
                            .accountRow()
                    }
                }
            } header: {
                sectionHeader("Trips that will be deleted")
            } footer: {
                if !eligibility.tripsToDelete.isEmpty {
                    sectionFooter("You own these and no one else on them has a Wravel account, so they're deleted with yours, for everyone on them.")
                }
            }

            if !eligibility.tripsToLeave.isEmpty {
                Section {
                    ForEach(eligibility.tripsToLeave) { trip in
                        TripRefRow(title: trip.title, dates: trip.dateRangeText, systemImage: "rectangle.portrait.and.arrow.right")
                            .accountRow()
                    }
                } header: {
                    sectionHeader("Trips you'll be removed from")
                } footer: {
                    sectionFooter("These stay with their owners. Your private items on them are deleted.")
                }
            }

            Section {
                HStack {
                    Label("Credits you'll lose", systemImage: "creditcard")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(formatCredits(cents: eligibility.creditsBalanceCents))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(eligibility.creditsBalanceCents > 0 ? Color.appError : Color.appForeground)
                }
                .accountRow()
            } header: {
                sectionHeader("Credits")
            } footer: {
                if eligibility.creditsBalanceCents > 0 {
                    sectionFooter("Your credit balance can't be cashed out or moved to another account.")
                }
            }

            Section {
                deleteButton
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } footer: {
                sectionFooter("Deleting your account is immediate and can't be undone.")
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
    }

    private var statusHeader: some View {
        let blockingCount = eligibility.blockingTrips.count
        return VStack(spacing: 10) {
            Image(systemName: eligibility.canDelete ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 40))
                .foregroundStyle(eligibility.canDelete ? Color.green : Color.appError)
            Text(eligibility.canDelete ? "Your account can be deleted" : "Your account can't be deleted yet")
                .font(.title3.bold())
                .multilineTextAlignment(.center)
            Text(eligibility.canDelete
                 ? "Review what will be deleted below before you continue."
                 : "Other people with Wravel accounts are on \(blockingCount == 1 ? "a trip" : "\(blockingCount) trips") you own. So they don't lose \(blockingCount == 1 ? "it" : "them"), you'll need to deal with \(blockingCount == 1 ? "it" : "each one") first.")
                .font(.subheadline)
                .foregroundStyle(Color.appForeground.opacity(0.7))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private var deleteButton: some View {
        Button(action: onDelete) {
            Text("Delete Account")
                .font(.body.weight(.semibold))
                .foregroundStyle(eligibility.canDelete ? Color.white : Color.appForeground.opacity(0.4))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    eligibility.canDelete ? Color.appError : Color.white.opacity(0.08),
                    in: .rect(cornerRadius: appFieldCornerRadius)
                )
        }
        .buttonStyle(.plain)
        .disabled(!eligibility.canDelete)
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.appForeground.opacity(0.7))
            .textCase(nil)
    }

    private func sectionFooter(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Color.appForeground.opacity(0.5))
    }

    private func emptyRow(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(Color.appForeground.opacity(0.7))
            .accountRow()
    }
}

/// A trip's title and dates beside an icon.
private struct TripRefRow: View {
    let title: String
    let dates: String
    let systemImage: String
    var tint: Color = .appForeground

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(Color.white.opacity(0.1), in: .circle)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                Text(dates)
                    .font(.caption)
                    .foregroundStyle(Color.appForeground.opacity(0.5))
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A trip stopping the deletion, and why.
private struct BlockingTripRow: View {
    let trip: AccountAPI.BlockingTrip

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TripRefRow(title: trip.title, dates: trip.dateRangeText, systemImage: "lock.fill", tint: .appError)
            switch trip.knownReason {
            case .registeredMembers:
                registeredMembers
            case nil:
                // A reason this version doesn't know: the server's words for it.
                reasonText(trip.message)
            }
        }
        .padding(.vertical, 4)
    }

    private var registeredMembers: some View {
        let count = trip.registeredMembers.count
        return VStack(alignment: .leading, spacing: 8) {
            reasonText(count == 1
                       ? "Someone with a Wravel account is on this trip and could become its owner:"
                       : "\(count) people with Wravel accounts are on this trip and could become its owner:")
            ForEach(trip.registeredMembers) { member in
                MemberLine(member: member)
            }
        }
    }

    private func reasonText(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Color.appForeground.opacity(0.7))
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A trip that goes with the account, and the guests who lose it.
private struct DeletedTripRow: View {
    let trip: AccountAPI.DeletedTrip

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TripRefRow(title: trip.title, dates: trip.dateRangeText, systemImage: "trash")
            if !trip.guests.isEmpty {
                Text(trip.guests.count == 1
                     ? "1 guest without an account will lose this plan:"
                     : "\(trip.guests.count) guests without an account will lose this plan:")
                    .font(.footnote)
                    .foregroundStyle(Color.appForeground.opacity(0.7))
                ForEach(trip.guests) { guest in
                    MemberLine(member: guest)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// A trip member's name (if they have one), email and role, indented under a trip.
private struct MemberLine: View {
    let member: TripMember

    var body: some View {
        HStack(spacing: 10) {
            if let user = member.user {
                AvatarView(user: user, size: 24)
            } else {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 20))
                    .frame(width: 24, height: 24)
                    .foregroundStyle(Color.appForeground.opacity(0.6))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(member.name ?? member.email)
                    .font(.footnote.weight(.semibold))
                if member.name != nil {
                    Text(member.email)
                        .font(.caption2)
                        .foregroundStyle(Color.appForeground.opacity(0.5))
                }
            }
            Spacer(minLength: 8)
            if member.role == .organizer {
                Text("Organizer")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.1), in: .capsule)
            }
        }
        .padding(.leading, 48)
        .accessibilityElement(children: .combine)
    }
}

private extension View {
    /// A row on the account pages: a faint card over the dark backdrop.
    func accountRow() -> some View {
        listRowBackground(Color.white.opacity(0.06))
            .listRowSeparatorTint(Color.appForeground.opacity(0.12))
    }

    /// The account pages' backdrop and bar, matching the credits page.
    func accountPageStyle(title: String) -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .scrollContentBackground(.hidden)
            .containerBackground(LinearGradient.tripsBackground, for: .navigation)
            .offlinePillAtBottom()
            .foregroundStyle(Color.appForeground)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
    }
}

// MARK: - Previews

private extension AccountAPI.DeletionEligibility {
    static func sample(blocking: Bool) -> Self {
        func member(_ id: String, _ name: String?, _ email: String, account: Bool, role: TripRole = .member) -> TripMember {
            TripMember(
                id: id, email: email,
                user: account ? User(id: "u-\(id)", email: email, displayName: name ?? email, avatarUrl: nil, createdAt: .now) : nil,
                role: role, displayName: name
            )
        }
        return .init(
            canDelete: !blocking,
            creditsBalanceCents: 1250,
            blockingTrips: blocking ? [
                .init(id: "b1", title: "Tokyo 2027", startDate: "2027-03-10", endDate: "2027-03-20",
                      reason: "registered_members", message: "",
                      registeredMembers: [
                        member("m1", "Alex Kim", "alex@example.com", account: true, role: .organizer),
                        member("m2", "Jordan Lee", "jordan@example.com", account: true),
                      ]),
                .init(id: "b2", title: "Lisbon weekend", startDate: "2027-05-01", endDate: "2027-05-03",
                      reason: "some_future_reason", message: "This trip has unpaid changes. Settle them before deleting your account.",
                      registeredMembers: []),
            ] : [],
            tripsToDelete: [
                .init(id: "d1", title: "Solo hike", startDate: "2027-06-01", endDate: "2027-06-04", guests: []),
                .init(id: "d2", title: "Family reunion", startDate: "2027-07-10", endDate: "2027-07-14",
                      guests: [member("g1", "Grandma", "grandma@example.com", account: false)]),
            ],
            tripsToLeave: [.init(id: "l1", title: "Sam's birthday trip", startDate: "2027-02-14", endDate: "2027-02-16")]
        )
    }
}

#Preview("Blocked") {
    NavigationStack {
        DeleteAccountContent(eligibility: .sample(blocking: true))
            .accountPageStyle(title: "Delete Account")
    }
}

#Preview("Can delete") {
    NavigationStack {
        DeleteAccountContent(eligibility: .sample(blocking: false))
            .accountPageStyle(title: "Delete Account")
    }
}
