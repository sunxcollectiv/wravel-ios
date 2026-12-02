//
//  ProfileDrawer.swift
//  wravel
//

import SwiftUI

/// The account drawer on the trips screen: who's signed in, their credits, their
/// account, and signing out.
struct ProfileDrawer: View {
    @Environment(AuthStore.self) private var auth
    @Environment(CreditStore.self) private var credits

    /// Called before signing out, so the drawer can close first.
    var onSignOut: () -> Void = {}
    /// Opens one of the drawer's pages; the drawer closes as it does.
    var onOpenPage: (DrawerPage) -> Void = { _ in }

    @State private var confirmingSignOut = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let user = auth.currentUser {
                AvatarView(user: user, size: 64)
                    .padding(.bottom, 16)
                Text(user.displayName)
                    .font(.title3.bold())
                Text(user.email)
                    .font(.subheadline)
                    .foregroundStyle(Color.appForeground.opacity(0.7))
                    .padding(.bottom, 32)
            }

            DrawerPageRow(title: "Credits", systemImage: "creditcard", action: { onOpenPage(.credits) }) {
                if let balance = credits.balanceCents {
                    Text(formatCredits(cents: balance))
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(Color.appForeground.opacity(0.7))
                }
            }
            .padding(.bottom, 24)

            DrawerPageRow(title: "Account", systemImage: "person.crop.circle", action: { onOpenPage(.account) })
                .padding(.bottom, 24)

            Button {
                confirmingSignOut = true
            } label: {
                DrawerLabel(title: "Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
            }
            .foregroundStyle(Color.appForeground)
            // Asked whatever the connection: signing out clears the trips saved for
            // offline, and they can't be brought back without signing in again.
            .confirmationDialog("Sign out?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
                Button("Confirm sign out", role: .destructive) {
                    onSignOut()
                    auth.signOut()
                }
            } message: {
                Text("Your trips saved for offline viewing will be removed from this device. You will not have access to your itineraries or receive trip update notifications until you sign in again")
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(Color.appForeground)
        .background(Color.drawerBackground.ignoresSafeArea())
    }
}

/// A page the drawer opens, pushed over the trips screen.
enum DrawerPage: Hashable {
    case credits
    case account
}

/// A drawer row's title and icon, the icons in one column so the titles line up
/// whatever each symbol's width.
private struct DrawerLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: systemImage)
                .frame(width: 28)
        }
        .font(.body.weight(.semibold))
    }
}

/// A drawer row that opens a page: its label, anything to show beside it (e.g. the
/// balance), and a chevron.
private struct DrawerPageRow<Trailing: View>: View {
    let title: String
    let systemImage: String
    let action: () -> Void
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        Button(action: action) {
            HStack {
                DrawerLabel(title: title, systemImage: systemImage)
                Spacer()
                trailing()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.appForeground.opacity(0.5))
            }
            .contentShape(.rect)
        }
        .foregroundStyle(Color.appForeground)
    }
}

private extension DrawerPageRow where Trailing == EmptyView {
    init(title: String, systemImage: String, action: @escaping () -> Void) {
        self.init(title: title, systemImage: systemImage, action: action) { EmptyView() }
    }
}

/// A circular profile picture: the user's avatar image, or their initials when
/// there's no image (or while it loads).
struct AvatarView: View {
    let user: User
    var size: CGFloat = 32

    var body: some View {
        Group {
            if let urlString = user.avatarUrl, let url = URL(string: urlString) {
                AsyncImage(url: url) { image in
                    image
                        .resizable()
                        .scaledToFill()
                } placeholder: {
                    initials
                }
            } else {
                initials
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .overlay(Circle().strokeBorder(Color.appForeground.opacity(0.25), lineWidth: 1))
    }

    private var initials: some View {
        Text(Self.initials(from: user.displayName))
            .font(.system(size: size * 0.4, weight: .semibold))
            .foregroundStyle(Color.appForeground)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.appBackground)
    }

    /// The first letters of the first and last words of a name, e.g. "Sun Chen" → "SC".
    static func initials(from name: String) -> String {
        let words = name.split(separator: " ")
        let letters = [words.first, words.count > 1 ? words.last : nil].compactMap { $0?.first }
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }
}

#Preview {
    ProfileDrawer()
        .environment(AuthStore())
        .environment(CreditStore())
}
