//
//  NameFields.swift
//  wravel
//

import SwiftUI

/// The names being typed into `NameFields`: the display name, and the legal name split
/// the way bookings print it. Blank parts are "" here; `legalName` turns them into nil.
struct NameDraft: Equatable {
    var displayName = ""
    var firstName = ""
    var middleName = ""
    var lastName = ""

    init() {}

    /// What the account has now, to edit.
    init(_ user: User) {
        displayName = user.displayName
        firstName = user.firstName ?? ""
        middleName = user.middleName ?? ""
        lastName = user.lastName ?? ""
    }

    var legalName: LegalName {
        LegalName(first: firstName, middle: middleName, last: lastName)
    }
}

/// The display name field, then the legal name in a box of its own: its label and why
/// it's asked for on the left, first, middle and last on the right. Used by sign-up and
/// the Account page's profile section.
struct NameFields: View {
    /// The fields Return steps through, in order.
    enum Field: Hashable { case displayName, firstName, middleName, lastName }

    @Binding var names: NameDraft
    let focus: FocusState<Field?>.Binding
    /// The Return key on the last name field, and what it does.
    var lastSubmitLabel: SubmitLabel = .next
    var onSubmitLast: () -> Void = {}

    var body: some View {
        VStack(spacing: 12) {
            TextField("Display name", text: $names.displayName, prompt: appFieldPrompt("Display name"))
                .textContentType(.name)
                .textInputAutocapitalization(.words)
                .focused(focus, equals: .displayName)
                .submitLabel(.next)
                .onSubmit { focus.wrappedValue = .firstName }
                .multilineTextAlignment(.center)
                .appField()
                .edgesStartTyping { focus.wrappedValue = .displayName }

            legalNameBox
        }
    }

    /// First, middle and last name as on a passport, which is how bookings print them.
    /// Kept apart from the display name above: they're only for matching forwarded
    /// bookings to this account.
    private var legalNameBox: some View {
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
                legalField("First name", prompt: "First", text: $names.firstName, contentType: .givenName,
                           field: .firstName, next: .middleName)
                legalField("Middle name", prompt: "Middle", text: $names.middleName, contentType: .middleName,
                           field: .middleName, next: .lastName)
                legalField("Last name", prompt: "Last", text: $names.lastName, contentType: .familyName,
                           field: .lastName, next: nil)
            }
        }
        .padding(12)
        // Translucent, so the box sits a step lighter than whatever page it's on.
        .background(Color.white.opacity(0.05), in: .rect(cornerRadius: appFieldCornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: appFieldCornerRadius)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
        }
        .padding(.vertical, 4)
    }

    /// One part of the legal name. `next` is where Return goes; nil for the last one.
    private func legalField(
        _ title: String, prompt: String, text: Binding<String>, contentType: UITextContentType,
        field: Field, next: Field?
    ) -> some View {
        TextField(title, text: text, prompt: appFieldPrompt(prompt))
            .textContentType(contentType)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            .focused(focus, equals: field)
            .submitLabel(next == nil ? lastSubmitLabel : .next)
            .onSubmit {
                if let next { focus.wrappedValue = next } else { onSubmitLast() }
            }
            .appField()
            .edgesStartTyping { focus.wrappedValue = field }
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
