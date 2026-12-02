//
//  AuthAPI.swift
//  wravel
//

import Foundation

/// Request and response shapes for the backend's auth endpoints.
///
///     POST /auth/login         { email, password }                    -> TokenRead
///                                                                       (403 if the email isn't verified yet; a new code is sent)
///     POST /auth/register      { email, password, display_name, ... } -> VerificationSent (202, a code is emailed)
///     POST /auth/verify-email  { email, code, password }              -> TokenRead
///     POST /auth/resend-code   { email }                              -> 204 (no body)
///     POST /auth/logout                                               -> 204 (no body)
///     GET  /users/me                                                  -> UserRead
enum AuthAPI {
    /// `Credentials` — body for `POST /auth/login`.
    struct LoginRequest: Encodable {
        let email: String
        let password: String
    }

    /// `UserCreate` — body for `POST /auth/register`.
    struct RegisterRequest: Encodable {
        let email: String
        let password: String
        let displayName: String
        let avatarUrl: String?
    }

    /// `EmailVerificationRequest` — body for `POST /auth/verify-email`. The password
    /// is the one registered with: registering an unverified email again replaces it,
    /// so the code alone can't hand the account to whoever registered last.
    struct VerifyEmailRequest: Encodable {
        let email: String
        let code: String
        let password: String
    }

    /// `ResendCodeRequest` — body for `POST /auth/resend-code`.
    struct ResendCodeRequest: Encodable {
        let email: String
    }

    /// `TokenRead` — returned by login and verify-email.
    struct Session: Decodable {
        let token: String
        let expiresAt: Date
        let user: User
    }

    /// `VerificationSent` — returned by register: a code is on its way to `email`.
    struct VerificationSent: Decodable {
        let email: String
        let expiresAt: Date
    }

    static func login(email: String, password: String) -> Endpoint {
        Endpoint(path: "/auth/login", method: .post, body: LoginRequest(email: email, password: password), requiresAuth: false)
    }

    static func register(email: String, password: String, displayName: String, avatarUrl: String? = nil) -> Endpoint {
        Endpoint(
            path: "/auth/register",
            method: .post,
            body: RegisterRequest(email: email, password: password, displayName: displayName, avatarUrl: avatarUrl),
            requiresAuth: false
        )
    }

    static func verifyEmail(email: String, code: String, password: String) -> Endpoint {
        Endpoint(
            path: "/auth/verify-email",
            method: .post,
            body: VerifyEmailRequest(email: email, code: code, password: password),
            requiresAuth: false
        )
    }

    static func resendCode(email: String) -> Endpoint {
        Endpoint(path: "/auth/resend-code", method: .post, body: ResendCodeRequest(email: email), requiresAuth: false)
    }

    static let logout = Endpoint(path: "/auth/logout", method: .post)

    static let me = Endpoint(path: "/users/me")
}
