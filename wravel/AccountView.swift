//
//  AccountView.swift
//  wravel
//

import SwiftUI

/// The account page, pushed from the drawer: leads to the profile (display name and
/// legal name) and to deleting the account.
struct AccountView: View {
    var body: some View {
        List {
            Section {
                NavigationLink {
                    ProfileView()
                } label: {
                    row("Profile", systemImage: "person.crop.circle", tint: .appForeground)
                }
                .listRowBackground(Color.white.opacity(0.06))
            }

            Section {
                NavigationLink {
                    DeleteAccountView()
                } label: {
                    row("Delete Account", systemImage: "trash", tint: .appError)
                }
                .listRowBackground(Color.white.opacity(0.06))
            }
        }
        .drawerPageStyle(title: "Account")
    }

    private func row(_ title: String, systemImage: String, tint: Color) -> some View {
        HStack {
            Label(title, systemImage: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(tint)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.appForeground.opacity(0.5))
        }
    }
}

/// The profile page, pushed from Account: the display name and legal name, the same
/// fields as sign-up, with a button that saves them. It starts from the signed-in user
/// and follows it while nothing has been edited, so a refresh from the server shows up.
struct ProfileView: View {
    @Environment(AuthStore.self) private var auth

    /// What's in the fields.
    @State private var names = NameDraft()
    /// What the account has, as last loaded or saved: the fields differ from it once edited.
    @State private var saved = NameDraft()
    @FocusState private var focus: NameFields.Field?
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var justSaved = false

    private var isEdited: Bool { names != saved }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                NameFields(names: $names, focus: $focus, lastSubmitLabel: .done) { focus = nil }

                if let errorMessage {
                    AuthErrorBanner(message: errorMessage)
                }

                saveButton
                    .padding(.top, 8)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .tapOutsideDismissesKeyboard()
        }
        .scrollDismissesKeyboard(.interactively)
        .drawerPageStyle(title: "Profile")
        .onAppear { load(auth.currentUser) }
        .onChange(of: auth.currentUser) { _, user in
            if !isEdited { load(user) }
        }
        .onChange(of: names) {
            // Typing, not the reload after a save, clears the last result.
            guard isEdited else { return }
            justSaved = false
            errorMessage = nil
        }
        .animation(.snappy(duration: 0.2), value: errorMessage)
    }

    private var saveButton: some View {
        Button(action: save) {
            Group {
                if isSaving {
                    ProgressView()
                } else if justSaved && !isEdited {
                    Label("Saved", systemImage: "checkmark")
                        .bold()
                } else {
                    Text("Save").bold()
                }
            }
            .frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: appFieldCornerRadius))
        .disabled(!isEdited || isSaving)
    }

    private func load(_ user: User?) {
        guard let user else { return }
        names = NameDraft(user)
        saved = names
    }

    private func save() {
        guard isEdited, !isSaving else { return }
        focus = nil
        errorMessage = nil
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await auth.updateProfile(names)
                // Show it as the server has it now (trimmed, blanks cleared).
                if let user = auth.currentUser { load(user) }
                justSaved = true
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

/// Deleting the account. On opening it asks the server whether the account can go,
/// then shows what's in the way (if anything), the trips that go with it, the trips
/// they'd stay on as a guest, and the credits they'd lose, with a delete button that's only
/// active when nothing is in the way. It asks for the password before deleting.
struct DeleteAccountView: View {
    var api: APIClient = .shared

    @State private var eligibility: AccountAPI.DeletionEligibility?
    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var confirming = false

    var body: some View {
        Group {
            if let eligibility {
                DeleteAccountContent(eligibility: eligibility, onDelete: {
                    withAnimation(.snappy(duration: 0.2)) { confirming = true }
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
        .drawerPageStyle(title: "Delete Account", dimmed: confirming)
        .overlay { confirmPopup }
        .offlinePillNearBottom(isActive: confirming)
        // Every time the page opens, so it reflects trips handed off since.
        .task { await load() }
        .refreshable { await load() }
    }

    private func closeConfirm() {
        withAnimation(.snappy(duration: 0.2)) { confirming = false }
    }

    /// The password popup over a dimmed page; tapping outside closes it.
    @ViewBuilder
    private var confirmPopup: some View {
        if confirming {
            DimmedPopup(onClose: closeConfirm) {
                DeleteAccountPopup(onClose: closeConfirm, onBlocked: {
                    // A trip was added or changed since the check: show what's in the way now.
                    closeConfirm()
                    Task { await load() }
                })
            }
        }
    }

    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        if eligibility == nil { errorMessage = nil }
        do {
            eligibility = try await api.send(AccountAPI.deletionEligibility, as: AccountAPI.DeletionEligibility.self)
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
                        TripMembersRow(blocking: trip)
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
                        TripMembersRow(deleted: trip)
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

            if !eligibility.tripsAsGuest.isEmpty {
                Section {
                    ForEach(eligibility.tripsAsGuest) { trip in
                        TripRefRow(trip: trip, systemImage: "person.crop.circle.badge.questionmark")
                            .accountRow()
                    }
                } header: {
                    sectionHeader("Trips you'll stay on as a guest")
                } footer: {
                    sectionFooter("You stay on these under your email, without an account, so the group can keep planning around you. Private items only you could see are deleted. Sign up again with the same email to rejoin them.")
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
    }

    @ViewBuilder
    private var statusHeader: some View {
        if eligibility.canDelete {
            status(
                systemImage: "checkmark.circle.fill", tint: .green,
                title: "Your account can be deleted",
                detail: "Review what will be deleted below before you continue."
            )
        } else {
            let count = eligibility.blockingTrips.count
            status(
                systemImage: "exclamationmark.triangle.fill", tint: .appError,
                title: "Your account can't be deleted yet",
                detail: count == 1
                    ? "Other people with Wravel accounts are on a trip you own. So they don't lose it, you'll need to deal with it first."
                    : "Other people with Wravel accounts are on \(count) trips you own. So they don't lose them, you'll need to deal with each one first."
            )
        }
    }

    private func status(systemImage: String, tint: Color, title: String, detail: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 40))
                .foregroundStyle(tint)
            Text(title)
                .font(.title3.bold())
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(Color.appForeground.opacity(0.7))
        }
        .multilineTextAlignment(.center)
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
        Text(text).drawerSectionHeader()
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

/// Asks for the password, then deletes the account. On success the app signs out,
/// which takes the user back to sign in, so there's nothing to close.
struct DeleteAccountPopup: View {
    @Environment(AuthStore.self) private var auth

    let onClose: () -> Void
    /// Called when the server refuses because a trip still blocks the deletion.
    let onBlocked: () -> Void

    @State private var password = ""
    @State private var isDeleting = false
    @State private var errorMessage: String?
    @FocusState private var passwordFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Delete Account", systemImage: "trash.fill")
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .tracking(1)
                .foregroundStyle(Color.appError)

            Text("Delete your account for good?")
                .font(.headline)

            Text("Your account, the trips listed on this page and your credits are deleted right away. This can't be undone.")
                .font(.subheadline)
                .foregroundStyle(Color.appForeground.opacity(0.7))
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 6) {
                Text("Enter your password to confirm")
                    .formLabel()
                SecureField("Password", text: $password, prompt: appFieldPrompt("Password"))
                    .textContentType(.password)
                    .focused($passwordFocused)
                    .submitLabel(.done)
                    .onSubmit(delete)
                    .appField()
                    .disabled(isDeleting)
                    .onChange(of: password) {
                        // Once they start retyping; clearing the field after a wrong
                        // guess keeps the message.
                        if !password.isEmpty { errorMessage = nil }
                    }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(Color.appError)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button(action: delete) {
                ZStack {
                    Text("Delete Account")
                        .opacity(isDeleting ? 0 : 1)
                    if isDeleting {
                        ProgressView().tint(.white)
                    }
                }
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color.appError.opacity(canDelete || isDeleting ? 1 : 0.4), in: .rect(cornerRadius: appFieldCornerRadius))
            }
            .buttonStyle(.plain)
            .disabled(!canDelete)
            .requiresConnection()
            .padding(.top, 4)
        }
        .popupCard(onClose: onClose)
        .onAppear { passwordFocused = true }
    }

    private var canDelete: Bool { !password.isEmpty && !isDeleting }

    private func delete() {
        guard canDelete else { return }
        isDeleting = true
        errorMessage = nil
        Task {
            do {
                try await auth.deleteAccount(password: password)
                // Signed out: the app leaves for sign in.
            } catch APIError.server(status: 409, _) {
                isDeleting = false
                onBlocked()
            } catch APIError.server(status: 401, _) {
                // Enabled again before focusing, or the field can't take focus.
                isDeleting = false
                password = ""
                errorMessage = "That password isn't right. Try again."
                // Next pass: submitting from the keyboard has just ended the focus.
                Task { @MainActor in passwordFocused = true }
            } catch {
                isDeleting = false
                errorMessage = error.localizedDescription
            }
        }
    }
}

/// A trip's title and dates beside an icon.
private struct TripRefRow: View {
    let trip: any DatedTrip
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
                Text(trip.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                Text(trip.dateRangeText)
                    .font(.caption)
                    .foregroundStyle(Color.appForeground.opacity(0.5))
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A trip with a note under it and the people it's about: why it blocks the deletion
/// and who could take it, or the guests who lose it.
private struct TripMembersRow: View {
    let trip: any DatedTrip
    let systemImage: String
    var tint: Color = .appForeground
    let note: String?
    var members: [TripMember] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TripRefRow(trip: trip, systemImage: systemImage, tint: tint)
            if let note {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(Color.appForeground.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(members) { member in
                HStack {
                    MemberIdentity(member: member, currentUserId: nil)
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
        .padding(.vertical, 4)
    }
}

private extension TripMembersRow {
    /// A trip stopping the deletion, and why.
    init(blocking trip: AccountAPI.BlockingTrip) {
        self.trip = trip
        systemImage = "lock.fill"
        tint = .appError
        switch trip.knownReason {
        case .registeredMembers:
            let count = trip.registeredMembers.count
            note = count == 1
                ? "Someone with a Wravel account is on this trip and could become its owner:"
                : "\(count) people with Wravel accounts are on this trip and could become its owner:"
            members = trip.registeredMembers
        case nil:
            // A reason this version doesn't know: the server's words for it.
            note = trip.message
        }
    }

    /// A trip that goes with the account, and the guests who lose it.
    init(deleted trip: AccountAPI.DeletedTrip) {
        self.trip = trip
        systemImage = "trash"
        let count = trip.guests.count
        note = switch count {
        case 0: nil
        case 1: "1 guest without an account will lose this plan:"
        default: "\(count) guests without an account will lose this plan:"
        }
        members = trip.guests
    }
}

private extension View {
    /// A row on the account pages: a faint card over the dark backdrop.
    func accountRow() -> some View {
        listRowBackground(Color.white.opacity(0.06))
            .listRowSeparatorTint(Color.appForeground.opacity(0.12))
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
            tripsAsGuest: [.init(id: "l1", title: "Sam's birthday trip", startDate: "2027-02-14", endDate: "2027-02-16")]
        )
    }
}

#Preview("Blocked") {
    NavigationStack {
        DeleteAccountContent(eligibility: .sample(blocking: true))
            .drawerPageStyle(title: "Delete Account")
    }
}

#Preview("Confirm") {
    DimmedPopup(onClose: {}) {
        DeleteAccountPopup(onClose: {}, onBlocked: {})
    }
    .environment(AuthStore())
}

#Preview("Can delete") {
    NavigationStack {
        DeleteAccountContent(eligibility: .sample(blocking: false))
            .drawerPageStyle(title: "Delete Account")
    }
}
