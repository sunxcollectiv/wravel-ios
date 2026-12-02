//
//  Keyboard.swift
//  wravel
//

import SwiftUI

/// Puts the keyboard away from wherever it's in the way, whichever field has it.
@MainActor
enum Keyboard {
    static func dismiss() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    /// About how long the keyboard takes to come up or go away.
    static let settlingTime = Duration.milliseconds(350)

    /// Runs `action` once the keyboard has finished coming up or going away, for
    /// scrolling that would otherwise be undone by the system's own as it moves.
    static func afterSettling(_ action: @escaping @MainActor () -> Void) {
        Task {
            try? await Task.sleep(for: settlingTime)
            action()
        }
    }
}

extension View {
    /// For a form's content, inside its scroll view: tapping blank space around it puts
    /// the keyboard away. Behind the content rather than a gesture on it, which would
    /// take the taps from calendars and dismiss when tapping a field's own edges.
    func tapOutsideDismissesKeyboard() -> some View {
        background {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { Keyboard.dismiss() }
                .accessibilityHidden(true)
                // On past the end of content that's shorter than the screen.
                .padding(.bottom, -1000)
        }
    }

    /// For an `appField`: tapping its edges, around the text field itself, starts typing.
    func edgesStartTyping(_ focus: @escaping () -> Void) -> some View {
        contentShape(Rectangle())
            .onTapGesture(perform: focus)
    }

    /// Keeps a tall field, scroll target `id`, above the keyboard while it's typed in:
    /// as the keyboard comes up, and as the field grows with its text.
    func keepsInView(
        _ id: String,
        while isFocused: Bool,
        typing text: String,
        bottomInset: FormBottomInset,
        proxy: ScrollViewProxy
    ) -> some View {
        task(id: [AnyHashable(isFocused), text, bottomInset.isKeyboardUp]) {
            guard isFocused else { return }
            proxy.scrollTo(id, anchor: .bottom)
            // Again once the field has grown to its text, unless it's since been left.
            try? await Task.sleep(for: Keyboard.settlingTime)
            guard !Task.isCancelled else { return }
            proxy.scrollTo(id, anchor: .bottom)
        }
    }
}

extension EnvironmentValues {
    /// Scrolls the form so that a height in its content (see `formContent`) is at the
    /// top, to make room for a list under it; called with nil once the list is gone.
    /// Says which field's list it is, so one going doesn't undo another's coming.
    /// Nil outside a form that scrolls.
    @Entry var makeRoomInForm: ((UUID, CGFloat?) -> Void)?
}

extension CoordinateSpaceProtocol where Self == NamedCoordinateSpace {
    /// A form's whole content, scrolled or not.
    static var formContent: NamedCoordinateSpace { .named("FormContent") }
}
