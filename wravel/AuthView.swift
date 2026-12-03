//
//  AuthView.swift
//  wravel
//
//  Created by Sun Chen on 10/9/26.
//

import SwiftUI

/// Root of the app: shows the main screen when signed in, otherwise sign in / sign up.
struct AuthView: View {
    @Environment(AuthStore.self) private var auth
    /// A password reset link the app was opened with, shown as a sheet.
    @State private var passwordReset: PasswordResetLink?

    var body: some View {
        Group {
            if auth.isSignedIn {
                HomeView()
            } else {
                SignInView()
            }
        }
        .animation(.default, value: auth.isSignedIn)
        .appTheme()
        .task {
            await auth.refreshUser()
        }
        .onOpenURL { url in
            if let link = PasswordResetLink(url: url) { passwordReset = link }
        }
        .sheet(item: $passwordReset) { link in
            ResetPasswordView(link: link)
                .appTheme()
        }
    }
}

#Preview {
    AuthView()
        .environment(AuthStore())
}
