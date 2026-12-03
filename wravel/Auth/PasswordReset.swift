//
//  PasswordReset.swift
//  wravel
//

import SwiftUI

/// A password reset link from the server's email, which opens the app. It arrives as
/// either
/// - `https://api.wravel.app/reset-password#token=…`, a Universal Link (or the dev
///   server's `http://…/reset-password#token=…`), or
/// - `wravel://reset-password#token=…`, from the page the server shows when the link
///   opened in a browser instead.
///
/// The token is after the `#`, so a browser never sends it to the server.
struct PasswordResetLink: Identifiable, Equatable {
    let token: String

    var id: String { token }

    init?(url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let isResetLink: Bool
        switch components.scheme?.lowercased() {
        case "wravel": isResetLink = components.host == "reset-password"
        case "https", "http": isResetLink = components.path == "/reset-password"
        default: isResetLink = false
        }
        // The fragment reads like a query: "token=…".
        let fragment = URLComponents(string: "?" + (components.fragment ?? ""))
        guard isResetLink,
              let token = fragment?.queryItems?.first(where: { $0.name == "token" })?.value,
              !token.isEmpty
        else { return nil }
        self.token = token
    }
}

/// Choosing a new password from a reset link. Setting it signs in.
struct ResetPasswordView: View {
    let link: PasswordResetLink

    @Environment(AuthStore.self) private var auth
    @Environment(\.dismiss) private var dismiss

    @State private var password = ""
    @State private var isPasswordRevealed = false
    @FocusState private var focus: SignInView.Field?
    @State private var isWorking = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 8) {
                        WravelMark()
                            .frame(width: 56)
                            .padding(.bottom, 12)
                        Text("Choose a new password")
                            .font(.title3.bold())
                        Text("You'll be signed in here, and signed out everywhere else.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }

                    PasswordField(
                        text: $password,
                        isRevealed: $isPasswordRevealed,
                        focus: $focus,
                        contentType: .newPassword
                    )
                    .submitLabel(.go)
                    .onSubmit(submit)

                    if let errorMessage {
                        AuthErrorBanner(message: errorMessage)
                    }

                    Button(action: submit) {
                        Group {
                            if isWorking {
                                ProgressView()
                            } else {
                                Text("Set Password")
                                    .bold()
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.roundedRectangle(radius: appFieldCornerRadius))
                    .disabled(isWorking)
                }
                .padding(24)
                .padding(.top, 24)
                .animation(.steepEase(duration: 0.4), value: errorMessage)
                .tapOutsideDismissesKeyboard()
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(white: 0.05).ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .onAppear { focus = .hiddenPassword }
    }

    private func submit() {
        guard !isWorking else { return }
        focus = nil
        errorMessage = nil
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await auth.resetPassword(token: link.token, newPassword: password)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

#Preview {
    ResetPasswordView(link: PasswordResetLink(url: URL(string: "wravel://reset-password#token=preview")!)!)
        .appTheme()
        .environment(AuthStore())
}
