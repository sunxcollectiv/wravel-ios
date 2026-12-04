//
//  SignInView.swift
//  wravel
//

import SwiftUI

struct SignInView: View {
    enum Mode {
        case signIn, signUp, forgotPassword
    }

    /// The fields Return steps through; the password is a different field revealed.
    enum Field { case name, firstName, middleName, lastName, email, hiddenPassword, revealedPassword, code }

    /// How long the server waits before it will send another code.
    private static let resendInterval: TimeInterval = 60

    @Environment(AuthStore.self) private var auth

    @State private var mode: Mode = .signIn
    @State private var name = ""
    @State private var firstName = ""
    @State private var middleName = ""
    @State private var lastName = ""
    @State private var email = ""
    @State private var password = ""
    @State private var isPasswordRevealed = false
    @FocusState private var focus: Field?
    @State private var isWorking = false
    @State private var errorMessage: String?
    /// Set once a code has been emailed: the screen asks for it instead of the form.
    @State private var verifyingEmail: String?
    @State private var code = ""
    @State private var codeSentAt = Date.distantPast
    @State private var notice: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                header

                if let verifyingEmail {
                    verification(for: verifyingEmail)
                } else if mode == .forgotPassword {
                    forgotPassword
                } else {
                    form
                }
            }
            .padding(24)
            .padding(.top, 60)
            .animation(.steepEase(duration: 0.4), value: errorMessage)
            .animation(.steepEase(duration: 0.4), value: verifyingEmail)
            .animation(.steepEase(duration: 0.4), value: notice)
            .tapOutsideDismissesKeyboard()
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color(white: 0.05).ignoresSafeArea())
    }

    @ViewBuilder
    private var form: some View {
        VStack(spacing: 12) {
            if mode == .signUp {
                TextField("Display name", text: $name, prompt: appFieldPrompt("Display name"))
                    .textContentType(.name)
                    .textInputAutocapitalization(.words)
                    .focused($focus, equals: .name)
                    .submitLabel(.next)
                    .onSubmit { focus = .firstName }
                    .fieldStyle()
                    .edgesStartTyping { focus = .name }

                legalNameFields
            }
            TextField("Email", text: $email, prompt: appFieldPrompt("Email"))
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focus, equals: .email)
                .submitLabel(.next)
                .onSubmit { focus = isPasswordRevealed ? .revealedPassword : .hiddenPassword }
                .fieldStyle()
                .edgesStartTyping { focus = .email }
            PasswordField(
                text: $password,
                isRevealed: $isPasswordRevealed,
                focus: $focus,
                contentType: mode == .signIn ? .password : .newPassword
            )
            .submitLabel(.go)
            .onSubmit(submit)

            if mode == .signIn {
                Button("Forgot password?") { switchMode(to: .forgotPassword) }
                    .font(.footnote)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    // Leave at once and come back only once the fields have settled,
                    // so it never sits still while they slide past it.
                    .transition(.asymmetric(
                        insertion: .opacity.animation(.easeIn(duration: 0.2).delay(0.25)),
                        removal: .opacity.animation(.easeOut(duration: 0.1))
                    ))
            }
        }

        errorBanner

        Button(action: submit) {
            Group {
                if isWorking {
                    ProgressView()
                } else {
                    CrossfadeText(["Sign In", "Create Account"], showing: mode == .signIn ? 0 : 1)
                        .bold()
                }
            }
            .frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: appFieldCornerRadius))
        .disabled(isWorking)

        Button {
            switchMode(to: mode == .signIn ? .signUp : .signIn)
        } label: {
            CrossfadeText(
                ["Don't have an account? Sign up", "Already have an account? Sign in"],
                showing: mode == .signIn ? 0 : 1
            )
        }
        .font(.footnote)
    }

    /// First, middle and last name as on a passport, which is how bookings print them.
    /// Kept apart from the display name above, in a box of their own: they're only for
    /// matching forwarded bookings to this account.
    private var legalNameFields: some View {
        SplitColumns(leadingFraction: 0.4, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Legal name (recommended)")
                    .font(.footnote.weight(.semibold))
                Text("We use this to match forwarded bookings correctly to the right user.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, 2)

            VStack(spacing: 12) {
                TextField("First name", text: $firstName, prompt: appFieldPrompt("First"))
                    .textContentType(.givenName)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .firstName)
                    .submitLabel(.next)
                    .onSubmit { focus = .middleName }
                    .appField()
                    .edgesStartTyping { focus = .firstName }
                TextField("Middle name", text: $middleName, prompt: appFieldPrompt("Middle"))
                    .textContentType(.middleName)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .middleName)
                    .submitLabel(.next)
                    .onSubmit { focus = .lastName }
                    .appField()
                    .edgesStartTyping { focus = .middleName }
                TextField("Last name", text: $lastName, prompt: appFieldPrompt("Last"))
                    .textContentType(.familyName)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .lastName)
                    .submitLabel(.next)
                    .onSubmit { focus = .email }
                    .appField()
                    .edgesStartTyping { focus = .lastName }
            }
        }
        .padding(12)
        .background(Color(white: 0.1), in: .rect(cornerRadius: appFieldCornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: appFieldCornerRadius)
                .strokeBorder(Color(white: 0.17), lineWidth: 1)
        }
        .padding(.vertical, 4)
    }

    /// Asking for a password reset link by email.
    @ViewBuilder
    private var forgotPassword: some View {
        Text("Enter your account's email and we'll send you a link to choose a new password.")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)

        TextField("Email", text: $email, prompt: appFieldPrompt("Email"))
            .textContentType(.emailAddress)
            .keyboardType(.emailAddress)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($focus, equals: .email)
            .submitLabel(.send)
            .onSubmit(submit)
            .fieldStyle()
            .edgesStartTyping { focus = .email }

        errorBanner

        if let notice {
            Text(notice)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }

        Button(action: submit) {
            Group {
                if isWorking {
                    ProgressView()
                } else {
                    Text(notice == nil ? "Email Me a Link" : "Send Another Link")
                        .bold()
                }
            }
            .frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: appFieldCornerRadius))
        .disabled(isWorking)

        Button("Back to sign in") { switchMode(to: .signIn) }
            .font(.footnote)
    }

    private func switchMode(to newMode: Mode) {
        // Sign-up opens with the keyboard down, so the whole (short) form is in view.
        if newMode == .signUp { focus = nil }
        withAnimation {
            mode = newMode
            errorMessage = nil
            notice = nil
        }
    }

    /// Entering the code that was emailed to `email`, which finishes signing up (or in).
    @ViewBuilder
    private func verification(for email: String) -> some View {
        VStack(spacing: 6) {
            Text("We sent a 6-digit code to")
                .foregroundStyle(.secondary)
            Text(email)
                .bold()
        }
        .font(.subheadline)
        .multilineTextAlignment(.center)

        TextField("Code", text: $code, prompt: appFieldPrompt("6-digit code"))
            .textContentType(.oneTimeCode)
            .keyboardType(.numberPad)
            .font(.title3.monospacedDigit())
            .focused($focus, equals: .code)
            .fieldStyle()
            .edgesStartTyping { focus = .code }
            .onChange(of: code) { _, new in
                let digits = String(new.filter(\.isNumber).prefix(6))
                if digits != new { code = digits }
                // A full code (typed or filled from Mail) goes straight in.
                if digits.count == 6 { verify() }
            }

        errorBanner

        if let notice {
            Text(notice)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }

        Button(action: verify) {
            Group {
                if isWorking {
                    ProgressView()
                } else {
                    Text("Confirm Email")
                        .bold()
                }
            }
            .frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: appFieldCornerRadius))
        .disabled(isWorking)

        VStack(spacing: 12) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let wait = Int((codeSentAt.addingTimeInterval(Self.resendInterval).timeIntervalSince(context.date)).rounded(.up))
                Button(wait > 0 ? "Send a new code in \(wait)s" : "Send a new code") {
                    resend(to: email)
                }
                .disabled(wait > 0 || isWorking)
            }
            Button("Use a different email") {
                withAnimation {
                    verifyingEmail = nil
                    code = ""
                    errorMessage = nil
                    notice = nil
                }
            }
        }
        .font(.footnote)
    }

    @ViewBuilder
    private var errorBanner: some View {
        if let errorMessage {
            AuthErrorBanner(message: errorMessage)
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            VStack(spacing: 10) {
                WravelMark()
                    .frame(width: 72)
                Text("wravel")
                    .font(.subheadline.weight(.medium))
                    .tracking(1)
            }
            .padding(.bottom, 16)
            Text(headline)
                .foregroundStyle(.secondary)
        }
    }

    private var headline: String {
        if verifyingEmail != nil { return "Confirm your email" }
        switch mode {
        case .signIn: return "Where are we going next?"
        case .signUp: return "Create your account"
        case .forgotPassword: return "Reset your password"
        }
    }

    private func submit() {
        // Return can submit again while the first try is still going.
        guard !isWorking else { return }
        focus = nil
        errorMessage = nil
        notice = nil
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                switch mode {
                case .forgotPassword:
                    try await auth.requestPasswordReset(email: email)
                    notice = "If there's a Wravel account for \(email.trimmingCharacters(in: .whitespaces)), "
                        + "we've emailed it a link. It works for 30 minutes; open it on this phone."
                case .signIn: try await auth.signIn(email: email, password: password)
                case .signUp: startVerifying(try await auth.signUp(
                    name: name,
                    legalName: LegalName(first: firstName, middle: middleName, last: lastName),
                    email: email,
                    password: password
                ))
                }
            } catch AuthError.emailUnverified(let email) {
                // Signed up earlier but never confirmed: the server just sent a new code.
                startVerifying(email)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func startVerifying(_ email: String) {
        code = ""
        notice = nil
        codeSentAt = .now
        withAnimation { verifyingEmail = email }
        focus = .code
    }

    private func verify() {
        guard !isWorking, let verifyingEmail else { return }
        errorMessage = nil
        notice = nil
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                // The password from the form, which stays filled in behind this step.
                try await auth.verifyEmail(verifyingEmail, code: code, password: password)
            } catch {
                errorMessage = error.localizedDescription
                code = ""
                focus = .code
            }
        }
    }

    private func resend(to email: String) {
        guard !isWorking else { return }
        errorMessage = nil
        notice = nil
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                try await auth.resendCode(to: email)
                codeSentAt = .now
                code = ""
                notice = "We sent a new code. Any earlier code no longer works."
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

/// An error under the sign-in fields.
struct AuthErrorBanner: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.footnote)
            .foregroundStyle(Color.appError)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Color.appError.opacity(0.15), in: .rect(cornerRadius: appFieldCornerRadius))
            .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .top)))
    }
}

/// The password input: a secure field with an eye on its trailing edge that reveals or
/// hides the text, keeping the keyboard up across the switch.
struct PasswordField: View {
    @Binding var text: String
    @Binding var isRevealed: Bool
    let focus: FocusState<SignInView.Field?>.Binding
    let contentType: UITextContentType

    var body: some View {
        ZStack {
            // A secure field is a touch shorter than a text field, so size the row off a
            // hidden text field: the height then matches the other fields in both states.
            TextField("", text: .constant(""))
                .hidden()
                .disabled(true)
                .accessibilityHidden(true)
            if isRevealed {
                TextField("Password", text: $text, prompt: appFieldPrompt("Password"))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused(focus, equals: .revealedPassword)
            } else {
                SecureField("Password", text: $text, prompt: appFieldPrompt("Password"))
                    .focused(focus, equals: .hiddenPassword)
            }
        }
        .textContentType(contentType)
        .multilineTextAlignment(.center)
        // Keep the text clear of the eye on both sides so it stays centered.
        .padding(.horizontal, 30)
        .appField()
        .edgesStartTyping { focus.wrappedValue = isRevealed ? .revealedPassword : .hiddenPassword }
        .overlay(alignment: .trailing) {
            Button {
                let wasFocused = focus.wrappedValue == .hiddenPassword || focus.wrappedValue == .revealedPassword
                isRevealed.toggle()
                if wasFocused {
                    // The new field exists only after this update, so focus it next pass.
                    Task { @MainActor in focus.wrappedValue = isRevealed ? .revealedPassword : .hiddenPassword }
                }
            } label: {
                Image(systemName: isRevealed ? "eye.slash" : "eye")
                    .foregroundStyle(Color.black.opacity(0.45))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, 2)
            .accessibilityLabel(isRevealed ? "Hide password" : "Show password")
        }
    }
}

/// Text that switches between a fixed set of strings by fading, with every string
/// laid out in the same place. Changing the string of a single `Text` makes SwiftUI
/// draw the new one at its final position straight away, apart from a container
/// that is still animating there; these stay put inside it.
private struct CrossfadeText: View {
    let strings: [String]
    let showing: Int

    init(_ strings: [String], showing: Int) {
        self.strings = strings
        self.showing = showing
    }

    var body: some View {
        ZStack {
            ForEach(strings.indices, id: \.self) { index in
                Text(strings[index])
                    .opacity(index == showing ? 1 : 0)
                    .accessibilityHidden(index != showing)
            }
        }
    }
}

/// Two columns side by side: the first gets `leadingFraction` of the width (less the
/// spacing), the second the rest. Both are top-aligned; the row is as tall as the
/// taller one.
private struct SplitColumns: Layout {
    var leadingFraction: CGFloat
    var spacing: CGFloat

    private func widths(for total: CGFloat) -> (CGFloat, CGFloat) {
        let available = max(total - spacing, 0)
        let leading = (available * leadingFraction).rounded()
        return (leading, available - leading)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        let (leading, trailing) = widths(for: width)
        let columns = zip(subviews, [leading, trailing])
        let height = columns.map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (leading, trailing) = widths(for: bounds.width)
        var x = bounds.minX
        for (subview, width) in zip(subviews, [leading, trailing]) {
            subview.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(width: width, height: nil))
            x += width + spacing
        }
    }
}

private extension View {
    func fieldStyle() -> some View {
        multilineTextAlignment(.center)
            .appField()
    }
}

#Preview {
    SignInView()
        .appTheme()
        .environment(AuthStore())
}
