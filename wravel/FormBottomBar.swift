//
//  FormBottomBar.swift
//  wravel
//

import SwiftUI

/// The bar pinned under the trip and trip item forms, so it stays in reach however far
/// the form scrolls: an optional notify checkbox, Save, and Delete under it when
/// there's something to delete (after a confirmation, since it can't be undone).
/// Offline, Save and Delete are disabled but the form stays editable, since the
/// connection is often back in a moment; a pill above the bar says why.
struct FormBottomBar: View {
    /// What deleting is called and confirmed with, and what it does.
    struct Delete {
        /// The button, e.g. "Delete Trip".
        let title: String
        /// The confirmation's question, e.g. "Delete this trip?".
        let confirmation: String
        let message: String
        let action: () -> Void
        /// Asks in the caller's own popup instead of the system confirmation, which
        /// `confirmation`, `message` and `action` are then left to.
        var onRequest: (() -> Void)? = nil
    }

    /// The notify checkbox's label; nil hides the checkbox.
    var notifyLabel: String?
    @Binding var notifyMembers: Bool
    let saveTitle: String
    /// Whether the form is complete enough to save, e.g. it has a title.
    let canSave: Bool
    let isSaving: Bool
    let onSave: () -> Void
    /// Puts the keyboard away, as a Done button beside Save; for while typing somewhere
    /// Return starts a new line, which has no other key to finish with.
    var onDoneTyping: (() -> Void)? = nil
    /// Nil hides Delete, e.g. for something not saved yet.
    var delete: Delete?
    let isDeleting: Bool
    /// What's under the bar, measured by the form (see `measuresBottomInset`).
    let bottomInset: FormBottomInset
    let background: Color

    /// Showing the confirmation before deleting.
    @State private var confirmingDelete = false

    /// How far Save sits above the screen's bottom edge when it's last.
    static let saveBottomGap: CGFloat = 50

    var body: some View {
        VStack(spacing: 4) {
            // Only Save stays while typing, so the bar leaves room for the fields.
            if let notifyLabel, !bottomInset.isKeyboardUp {
                notifyMembersCheckbox(notifyLabel)
                    .padding(.bottom, 8)
            }
            HStack(spacing: 8) {
                saveButton
                if let onDoneTyping {
                    doneTypingButton(onDoneTyping)
                }
            }
            if let delete, !bottomInset.isKeyboardUp {
                deleteButton(delete)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, bottomPadding)
        .background(background.ignoresSafeArea())
        // Just above the bar, over the end of the form, and over anything the form
        // opens on top.
        .offlinePillAnchor(spacing: 12, isForm: true)
    }

    /// With Delete last, halfway into the home indicator's strip: closer to the edge,
    /// but nothing tappable reaches the strip the home swipe starts in. With Save last,
    /// a flat 50pt above the screen's bottom edge on every device. Over the keyboard,
    /// just a small gap.
    private var bottomPadding: CGFloat {
        if bottomInset.isKeyboardUp { return 12 }
        return delete != nil ? -bottomInset.homeIndicator / 2 : Self.saveBottomGap - bottomInset.homeIndicator
    }

    private func notifyMembersCheckbox(_ label: String) -> some View {
        Button {
            notifyMembers.toggle()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: notifyMembers ? "checkmark.square.fill" : "square")
                    .font(.title3)
                Text(label)
                    .font(.subheadline)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(notifyMembers ? .isSelected : [])
    }

    private var saveButton: some View {
        Button(action: onSave) {
            Group {
                if isSaving {
                    ProgressView()
                } else {
                    Text(saveTitle)
                        .bold()
                }
            }
            .frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: appFieldCornerRadius))
        .disabled(isSaving || isDeleting || !canSave)
        // Its prominent style already greys out when disabled.
        .requiresConnection(dimmed: false)
    }

    private func doneTypingButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text("Done")
                .bold()
                .frame(minHeight: 32)
                .padding(.horizontal, 8)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.roundedRectangle(radius: appFieldCornerRadius))
        .tint(Color.appForeground)
        .accessibilityHint("Hides the keyboard")
    }

    private func deleteButton(_ delete: Delete) -> some View {
        Button(role: .destructive) {
            if let onRequest = delete.onRequest {
                onRequest()
            } else {
                confirmingDelete = true
            }
        } label: {
            Group {
                if isDeleting {
                    ProgressView().tint(Color.appError)
                } else {
                    Text(delete.title)
                }
            }
            .inlineDeleteText()
        }
        .buttonStyle(.plain)
        .disabled(isSaving || isDeleting)
        .requiresConnection()
        .confirmationDialog(delete.confirmation, isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive, action: delete.action)
        } message: {
            Text(delete.message)
        }
    }
}

/// What takes up the bottom of a form's sheet: the home indicator's strip, and the
/// keyboard while it's up.
struct FormBottomInset: Equatable {
    /// The home indicator's strip alone, so the bar can sit partway into it.
    var homeIndicator: CGFloat = 0
    /// The whole bottom safe area, which the keyboard adds to.
    var total: CGFloat = 0

    /// Whether the on-screen keyboard is up; a hardware keyboard's thin bar doesn't count.
    var isKeyboardUp: Bool { total - homeIndicator > 100 }
}

extension View {
    /// Keeps `inset` up to date with the bottom safe area of this view, which should
    /// fill the sheet.
    func measuresBottomInset(_ inset: Binding<FormBottomInset>) -> some View {
        onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { inset.wrappedValue.total = $0 }
            .background {
                // Left where it is by the keyboard, so it only sees the home indicator.
                Color.clear
                    .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { inset.wrappedValue.homeIndicator = $0 }
                    .ignoresSafeArea(.keyboard)
            }
    }
}
