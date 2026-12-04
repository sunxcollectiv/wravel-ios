//
//  AuthStore.swift
//  wravel
//

import Foundation
import Observation

/// `UserRead` from the backend. JSON snake_case keys map to these camelCase
/// properties automatically.
struct User: Codable, Equatable {
    let id: String
    var email: String
    var displayName: String
    var avatarUrl: String?
    var createdAt: Date
    /// The legal name, which only the account itself sees. Used to match imported
    /// bookings to this person; empty parts are nil.
    var firstName: String? = nil
    var middleName: String? = nil
    var lastName: String? = nil
}

/// A legal name as on a passport, split the way bookings print it. Every part is
/// optional (some passports have no surname); blank parts become nil.
struct LegalName: Equatable {
    var first: String?
    var middle: String?
    var last: String?

    init(first: String? = nil, middle: String? = nil, last: String? = nil) {
        self.first = Self.clean(first)
        self.middle = Self.clean(middle)
        self.last = Self.clean(last)
    }

    private static func clean(_ part: String?) -> String? {
        guard let trimmed = part?.trimmingCharacters(in: .whitespaces), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}

enum AuthError: LocalizedError {
    case missingFields
    case invalidEmail
    case passwordTooShort
    case missingCode
    case missingDisplayName
    /// The password was right but the email isn't confirmed yet. The server has
    /// emailed a new code to `email`, so the next step is entering it.
    case emailUnverified(email: String)

    var errorDescription: String? {
        switch self {
        case .missingFields: "Please fill in all fields."
        case .invalidEmail: "Please enter a valid email address."
        case .passwordTooShort: "Password must be at least 8 characters."
        case .missingCode: "Enter the 6-digit code from the email."
        case .missingDisplayName: "Enter a display name."
        case .emailUnverified: "Confirm your email to sign in."
        }
    }
}

/// Holds the signed-in user and decides which screen the app shows.
///
/// The auth token lives in the Keychain; the user profile is cached in
/// UserDefaults so the app can show the main screen immediately on launch,
/// then refreshes it from `/me` in the background.
@Observable
final class AuthStore {
    private(set) var currentUser: User?

    var isSignedIn: Bool { currentUser != nil }

    private let api: APIClient
    /// Where the auth token is kept in the Keychain.
    static let tokenKey = "auth.token"
    private let userKey = "auth.currentUser"

    init(api: APIClient = .shared) {
        self.api = api
        if let token = Keychain.string(for: Self.tokenKey),
           let data = UserDefaults.standard.data(forKey: userKey),
           let user = try? JSONDecoder().decode(User.self, from: data) {
            api.token = token
            currentUser = user
        }
    }

    /// Throws `AuthError.emailUnverified` when the account hasn't confirmed its email
    /// yet; the server has sent a new code, so go on to `verifyEmail`.
    func signIn(email: String, password: String) async throws {
        let email = try validate(email: email, password: password)
        do {
            let session = try await api.send(AuthAPI.login(email: email, password: password), as: AuthAPI.Session.self)
            save(session)
        } catch APIError.server(status: 403, _) {
            // Login's only 403: right password, email not verified yet.
            throw AuthError.emailUnverified(email: email)
        }
    }

    /// Creates the account and has the server email a code to confirm the address.
    /// Doesn't sign in: that's `verifyEmail` with the code. Returns the email the
    /// code went to.
    func signUp(name: String, legalName: LegalName, email: String, password: String) async throws -> String {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { throw AuthError.missingFields }
        let email = try validate(email: email, password: password)
        let sent = try await api.send(
            AuthAPI.register(email: email, password: password, displayName: name, legalName: legalName), as: AuthAPI.VerificationSent.self
        )
        return sent.email
    }

    /// Confirms `email` with the code it was sent and the password it was registered
    /// (or just signed in) with, which signs in.
    func verifyEmail(_ email: String, code: String, password: String) async throws {
        let code = code.filter(\.isNumber)
        guard !code.isEmpty else { throw AuthError.missingCode }
        let session = try await api.send(
            AuthAPI.verifyEmail(email: email, code: code, password: password), as: AuthAPI.Session.self
        )
        save(session)
    }

    /// Has the server email a link for choosing a new password. It answers the same
    /// whether or not the email has an account, so this can't tell which do.
    func requestPasswordReset(email: String) async throws {
        let email = email.trimmingCharacters(in: .whitespaces).lowercased()
        guard !email.isEmpty else { throw AuthError.missingFields }
        guard email.contains("@"), email.contains(".") else { throw AuthError.invalidEmail }
        try await api.send(AuthAPI.forgotPassword(email: email))
    }

    /// Sets a new password with the token from a reset link, which signs in as that
    /// account. The server signs out every other device.
    func resetPassword(token: String, newPassword: String) async throws {
        guard !newPassword.isEmpty else { throw AuthError.missingFields }
        guard newPassword.count >= 8 else { throw AuthError.passwordTooShort }
        let session = try await api.send(
            AuthAPI.resetPassword(token: token, password: newPassword), as: AuthAPI.Session.self
        )
        // The link may be for a different account than the one signed in here; that
        // account's saved trips mustn't show for this one.
        if let currentUser, currentUser.id != session.user.id {
            ResponseCache.shared.removeAll()
        }
        save(session)
    }

    /// Asks for a new code. The server sends at most one a minute, and answers the
    /// same whether or not it sent one.
    func resendCode(to email: String) async throws {
        try await api.send(AuthAPI.resendCode(email: email))
    }

    func signOut() {
        // Tell the server to stop pushing here and end the session, but sign out
        // locally regardless of the result. `clear()` drops the shared client's token
        // right away, so these go through a client that keeps it.
        if let token = api.token {
            let client = APIClient()
            client.token = token
            Task {
                await PushNotifications.shared.unregister(using: client)
                try? await client.send(AuthAPI.logout)
            }
        }
        clear()
    }

    /// Deletes the account after the server checks `password`, then signs out here.
    /// The server ends every session and drops the push devices with the account, so
    /// there's nothing to tell it on the way out.
    func deleteAccount(password: String) async throws {
        try await api.send(AccountAPI.delete(password: password))
        clear()
    }

    /// Saves the display name and legal name from the Account page. The display name
    /// can't be blank; blank parts of the legal name are cleared.
    func updateProfile(_ names: NameDraft) async throws {
        let displayName = names.displayName.trimmingCharacters(in: .whitespaces)
        guard !displayName.isEmpty else { throw AuthError.missingDisplayName }
        setUser(try await api.send(
            AccountAPI.updateProfile(displayName: displayName, legalName: names.legalName), as: User.self
        ))
    }

    /// Re-fetches the user so profile changes show up, and signs out if the token is no longer valid.
    func refreshUser() async {
        guard isSignedIn else { return }
        do {
            setUser(try await api.send(AuthAPI.me, as: User.self))
        } catch APIError.unauthorized {
            clear()
        } catch {
            // Offline or server hiccup: keep the cached user.
        }
    }

    private func validate(email: String, password: String) throws -> String {
        let email = email.trimmingCharacters(in: .whitespaces).lowercased()
        guard !email.isEmpty, !password.isEmpty else { throw AuthError.missingFields }
        guard email.contains("@"), email.contains(".") else { throw AuthError.invalidEmail }
        guard password.count >= 8 else { throw AuthError.passwordTooShort }
        return email
    }

    private func save(_ session: AuthAPI.Session) {
        api.token = session.token
        Keychain.set(session.token, for: Self.tokenKey)
        setUser(session.user)
    }

    private func clear() {
        api.token = nil
        Keychain.set(nil, for: Self.tokenKey)
        // Saved trips belong to this user; the next one to sign in starts fresh.
        ResponseCache.shared.removeAll()
        setUser(nil)
    }

    private func setUser(_ user: User?) {
        currentUser = user
        if let user, let data = try? JSONEncoder().encode(user) {
            UserDefaults.standard.set(data, forKey: userKey)
        } else {
            UserDefaults.standard.removeObject(forKey: userKey)
        }
    }
}
