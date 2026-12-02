//
//  PlaceSearchField.swift
//  wravel
//

import SwiftUI

/// A text field that doubles as a place search. Typing shows suggestions; picking one
/// fills the field and reports the internal `Place` back through `resolvedPlace` (its
/// `id` is what a trip item references as `place_id`).
///
/// By default it searches Google Places, and a pick registers the place in our DB via
/// `POST /places` (whether or not the surrounding form is ultimately submitted). Given a
/// `searchContext`, the search goes through the server, which ranks places near where
/// the traveller will be that day first; without one it asks Google directly. With
/// the `.airports` source it searches only the airports already in our DB, so a pick
/// is the place itself and needs no registering.
struct PlaceSearchField: View {
    let placeholder: String
    @Binding var text: String
    /// The internal place created from the current selection, or `nil` when none is
    /// selected (e.g. the user typed free text instead of picking a suggestion).
    @Binding var resolvedPlace: Place?
    /// The selected place's IANA time zone, when callers want it (optional so other
    /// uses of this field don't have to supply a binding). Preferred from Google, with
    /// the backend place's zone as a fallback; cleared whenever the selection clears.
    var resolvedTimeZone: Binding<TimeZone?>? = nil
    /// When supplied, the suggestions open with a row for taking the text exactly as
    /// typed, with no place behind it; choosing it sets this to that text. Cleared,
    /// like `resolvedPlace`, as soon as the user types again.
    var typedEntry: Binding<String?>? = nil
    /// When set, the suggestions float over the content below while the field is
    /// focused, instead of pushing it down.
    var floatingResults: FloatingResults? = nil
    /// Where suggestions come from.
    var source: Source = .google
    /// The trip and day a Google search is for, so nearby places rank first.
    var searchContext: PlaceSearchContext? = nil
    /// Told when the suggestions come up and go.
    var onListShowing: ((Bool) -> Void)? = nil

    /// Where the field looks for places.
    enum Source {
        /// A broad Google Places search, registering the pick in our DB.
        case google
        /// Only the airports in our own DB, by IATA code or name.
        case airports
    }

    /// How floating suggestions are laid out.
    struct FloatingResults {
        /// The list's width; nil for the field's own. Wider lets a narrow field (say,
        /// half a row) open a list as wide as its row.
        var width: CGFloat? = nil
        /// The field edge a wider list lines up with.
        var edge: HorizontalEdge = .leading
    }

    @State private var suggestions: [Suggestion] = []
    @State private var isSearching = false
    @State private var searchTask: Task<Void, Never>?
    @State private var selected: Suggestion?
    /// The last search that came back, to tell "no matches" from "not searched yet"
    /// (or a search that failed, which shows its error instead).
    @State private var searchedQuery: String?
    @State private var isResolving = false
    @State private var errorText: String?
    /// Whether the "use as typed" row is up: from typing until a row is chosen.
    @State private var offeringTypedEntry = false
    /// The field's height, to hang floating results just below it.
    @State private var fieldHeight: CGFloat = 0
    /// Set when we fill the text from a suggestion, so the resulting change doesn't
    /// immediately kick off another search.
    @State private var isFillingFromSuggestion = false
    /// One per search, from its first keystroke to its pick, so Google bills the
    /// keystrokes and the pick's details as one session.
    @State private var sessionToken: String?
    /// Tracks whether the user is actively editing the field, so a programmatic change
    /// to `text` (e.g. prefilling an edit form) doesn't trigger a search or clear the
    /// current selection — only typing in the focused field searches.
    @FocusState private var isFocused: Bool
    /// The field's top edge in the form's content, to scroll it to.
    @State private var formY: CGFloat = 0
    /// Tells this field's list from the form's others when asking for room.
    @State private var roomID = UUID()
    @Environment(\.makeRoomInForm) private var makeRoomInForm

    private let places = GooglePlacesClient.shared
    private let api = APIClient.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField(placeholder, text: $text, prompt: appFieldPrompt(placeholder))
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused($isFocused)
                LocationPin()
                    .fill(Color.black.opacity(0.4), style: FillStyle(eoFill: true))
                    .frame(width: 14, height: 19)
                    .accessibilityHidden(true)
            }
            .appField()
            // The icon is part of the field: tapping it starts typing too.
            .contentShape(Rectangle())
            .onTapGesture { isFocused = true }
                .onChange(of: text) { _, newValue in onTextChanged(newValue) }
            // A different source makes the open suggestions stale.
            .onChange(of: source) { clearSuggestions() }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fieldHeight = $0 }
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .formContent).minY } action: { formY = $0 }
            // Up top, so the suggestions get the room left above the keyboard.
            .onChange(of: isFocused && showsResults) { _, isListShowing in
                makeRoomInForm?(roomID, isListShowing ? formY : nil)
                onListShowing?(isListShowing)
            }
            // E.g. its transit leg is deleted with the list up.
            .onDisappear { makeRoomInForm?(roomID, nil) }
            // Hung 8pt below the field, so it covers what's below.
            .overlay(alignment: floatingResults?.edge == .trailing ? .topTrailing : .topLeading) {
                if let floatingResults, isFocused {
                    results
                        // Its own height, not the field's that the overlay offers.
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: floatingResults.width)
                        .offset(y: fieldHeight + 8)
                }
            }

            // Only while typing, so leaving the field clears the list out of the way;
            // coming back brings it up again.
            if floatingResults == nil, isFocused {
                results
            }
            status
        }
    }

    /// The autocomplete suggestions list shown beneath the field.
    @ViewBuilder
    private var results: some View {
        if showsResults {
            VStack(spacing: 0) {
                if showsTypedEntryRow {
                    typedEntryRow
                    if isSearching || !suggestions.isEmpty {
                        Divider().overlay(Color.appForeground.opacity(0.15))
                    }
                }

                if isSearching && suggestions.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text(source == .airports ? "Searching airports…" : "Searching places…")
                            .font(.footnote)
                            .foregroundStyle(Color.appForeground.opacity(0.7))
                        Spacer()
                    }
                    .padding(14)
                }

                if showsNoMatches {
                    Text("No airports match \"\(trimmedText)\"")
                        .font(.footnote)
                        .foregroundStyle(Color.appForeground.opacity(0.7))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                }

                ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, suggestion in
                    Button {
                        select(suggestion)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(suggestion.mainText)
                                .font(.subheadline.weight(.medium))
                            if let secondary = suggestion.secondaryText {
                                Text(secondary)
                                    .font(.caption)
                                    .foregroundStyle(Color.appForeground.opacity(0.7))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if index < suggestions.count - 1 {
                        Divider().overlay(Color.appForeground.opacity(0.15))
                    }
                }
            }
            .background(Color.appForeground.opacity(0.08))
            // Opaque when floating, so the form doesn't show through.
            .background(floatingResults == nil ? Color.clear : Color.sheetBackground)
            // Clipped so a row's own background keeps to the rounded corners.
            .clipShape(.rect(cornerRadius: appFieldCornerRadius))
            .shadow(color: .black.opacity(floatingResults == nil ? 0 : 0.35), radius: 16, y: 6)
        }
    }

    private var showsResults: Bool {
        isSearching || !suggestions.isEmpty || showsTypedEntryRow || showsNoMatches
    }

    private var trimmedText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Our airport list is limited, so an airport search that finds nothing says so,
    /// rather than leaving the field looking unresponsive.
    private var showsNoMatches: Bool {
        source == .airports && isFocused && !isSearching && suggestions.isEmpty
            && searchedQuery == trimmedText
    }

    private var showsTypedEntryRow: Bool {
        typedEntry != nil && offeringTypedEntry && !trimmedText.isEmpty
    }

    /// Takes the text as typed instead of a suggestion, e.g. for a place Google
    /// doesn't know or a name that's no place at all.
    private var typedEntryRow: some View {
        Button(action: useTypedEntry) {
            // One wrapping line, with only the typed text at full strength.
            Text("Use \(Text(trimmedText).foregroundStyle(Color.appForeground)) without map location")
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.appForeground.opacity(0.5))
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            // A shade lighter than the suggestions, to set it apart from the places.
            .background(Color.appForeground.opacity(0.06))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func useTypedEntry() {
        searchTask?.cancel()
        let entry = trimmedText
        // Only when trimming changes the text: an unchanged text fires no change to
        // consume the flag, which would then swallow the next keystroke.
        if text != entry {
            isFillingFromSuggestion = true
            text = entry
        }
        typedEntry?.wrappedValue = entry
        // Choosing no place ends the search too.
        sessionToken = nil
        offeringTypedEntry = false
        suggestions = []
        isSearching = false
        isFocused = false
    }

    private func clearSuggestions() {
        searchTask?.cancel()
        suggestions = []
        searchedQuery = nil
        isSearching = false
    }

    /// Small confirmation row reflecting the result of saving the picked place.
    @ViewBuilder
    private var status: some View {
        if typedEntry?.wrappedValue != nil {
            statusLabel("No map location", systemImage: "character.cursor.ibeam", tint: Color.appForeground.opacity(0.8))
        } else if isResolving {
            statusLabel("Saving place…", systemImage: "mappin.and.ellipse", tint: Color.appForeground.opacity(0.7))
        } else if resolvedPlace != nil {
            statusLabel(
                resolvedPlace?.address ?? selected?.secondaryText ?? "Place saved",
                systemImage: "checkmark.circle.fill",
                tint: Color.appForeground.opacity(0.8)
            )
        } else if let errorText {
            statusLabel(errorText, systemImage: "exclamationmark.triangle.fill", tint: .red)
        } else if hasUnchosenText {
            statusLabel("No place selected", systemImage: "mappin.slash", tint: Color.appForeground.opacity(0.7))
        }
    }

    /// Whether something was typed here but the field was left without choosing a row,
    /// so there's no place behind the text.
    private var hasUnchosenText: Bool {
        !isFocused && offeringTypedEntry && !trimmedText.isEmpty
    }

    private func statusLabel(_ text: String, systemImage: String, tint: Color) -> some View {
        Label(text, systemImage: systemImage)
            .font(.caption)
            .foregroundStyle(tint)
            // One line beside a neighboring field, so the two stay level.
            .lineLimit(floatingResults == nil ? nil : 1)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Debounces input changes and runs a place search, unless the change came from
    /// picking a suggestion.
    private func onTextChanged(_ newValue: String) {
        if isFillingFromSuggestion {
            isFillingFromSuggestion = false
            return
        }

        // Ignore programmatic changes (e.g. prefilling an edit form): without focus
        // there's no user typing to autocomplete, and we mustn't clear the selection.
        guard isFocused else { return }

        // Typing invalidates any previously selected/resolved place.
        selected = nil
        resolvedPlace = nil
        resolvedTimeZone?.wrappedValue = nil
        typedEntry?.wrappedValue = nil
        offeringTypedEntry = true
        errorText = nil

        // Earlier suggestions stay up until the new search answers.
        searchTask?.cancel()
        searchedQuery = nil
        let query = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2 else {
            clearSuggestions()
            // An emptied field starts over as a new search.
            if query.isEmpty { sessionToken = nil }
            return
        }

        isSearching = true
        searchTask = Task {
            // Debounce so we don't fire a request on every keystroke.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            do {
                let results = try await search(query)
                guard !Task.isCancelled else { return }
                suggestions = results
                searchedQuery = query
            } catch {
                guard !Task.isCancelled else { return }
                suggestions = []
                // Said rather than swallowed, so a failing search (say, no Google key
                // in Secrets.json) doesn't look like one that found nothing.
                errorText = error.localizedDescription
            }
            isSearching = false
        }
    }

    /// Runs the query against the field's source.
    private func search(_ query: String) async throws -> [Suggestion] {
        switch source {
        case .google:
            guard let searchContext else {
                return try await places.autocomplete(query).map(Suggestion.init)
            }
            let token = currentSessionToken()
            let endpoint = PlacesAPI.search(
                tripId: searchContext.tripId,
                query: query,
                sessionToken: token,
                date: searchContext.date,
                itemId: searchContext.itemId
            )
            return try await api.send(endpoint, as: [PlacesAPI.Prediction].self).map { prediction in
                Suggestion(PlaceSuggestion(
                    placeId: prediction.googlePlaceId,
                    mainText: prediction.name,
                    secondaryText: prediction.secondaryText
                ))
            }
        case .airports:
            return try await api.send(PlacesAPI.searchAirports(query), as: [Place].self).map(Suggestion.init)
        }
    }

    /// The current search's session token, starting one if this is its first query.
    private func currentSessionToken() -> String {
        if let sessionToken { return sessionToken }
        let token = UUID().uuidString.lowercased()
        sessionToken = token
        return token
    }

    /// Fills the text from a chosen suggestion, dismisses the list, and resolves its
    /// internal place.
    private func select(_ suggestion: Suggestion) {
        searchTask?.cancel()
        isFillingFromSuggestion = true
        text = suggestion.mainText
        selected = suggestion
        offeringTypedEntry = false
        suggestions = []
        isSearching = false
        // The search is over, so the keyboard goes too. (A narrow field would also stay
        // scrolled to the name's end while focused.)
        isFocused = false
        resolve(suggestion)
    }

    /// Keeps the internal place behind the chosen suggestion: one from our own DB as is,
    /// or a Google one once it's registered.
    private func resolve(_ suggestion: Suggestion) {
        resolvedPlace = nil
        resolvedTimeZone?.wrappedValue = nil
        errorText = nil

        switch suggestion.origin {
        case .place(let place):
            // Already in our DB, so there's nothing to register.
            resolvedPlace = place
            resolvedTimeZone?.wrappedValue = place.timeZone
        case .google(let prediction):
            register(prediction, pickedAs: suggestion)
        }
    }

    /// Sends a picked Google place to `POST /places` so the backend registers it in our
    /// places DB, and keeps the returned internal place.
    private func register(_ googlePlace: PlaceSuggestion, pickedAs suggestion: Suggestion) {
        isResolving = true
        // The pick ends the search's session; typing again starts a new one.
        let token = sessionToken
        sessionToken = nil
        Task {
            defer { isResolving = false }
            do {
                let endpoint = PlacesAPI.create(googlePlaceId: googlePlace.placeId, sessionToken: token)
                let place = try await api.send(endpoint, as: Place.self)
                // Ignore if the user changed the selection while this was in flight.
                guard selected?.id == suggestion.id else { return }
                resolvedPlace = place

                // Pull the zone straight from Google (reliable immediately), falling
                // back to the backend place's zone if Google doesn't report one.
                if resolvedTimeZone != nil {
                    let googleZone = try? await places.placeTimeZone(placeId: googlePlace.placeId)
                    guard selected?.id == suggestion.id else { return }
                    resolvedTimeZone?.wrappedValue = googleZone ?? place.timeZone
                }
            } catch {
                guard selected?.id == suggestion.id else { return }
                errorText = error.localizedDescription
            }
        }
    }

    /// One row in the suggestions: a Google prediction, or a place from our own DB.
    private struct Suggestion: Identifiable {
        enum Origin {
            case google(PlaceSuggestion)
            case place(Place)
        }

        let id: String
        let mainText: String
        let secondaryText: String?
        let origin: Origin

        init(_ google: PlaceSuggestion) {
            id = "google:\(google.placeId)"
            mainText = google.mainText
            secondaryText = google.secondaryText
            origin = .google(google)
        }

        /// An airport reads as its name over its code and where it is, e.g.
        /// "Los Angeles International Airport" over "LAX · Los Angeles, United States".
        init(_ place: Place) {
            id = "place:\(place.id)"
            mainText = place.name ?? place.code ?? "Unnamed place"
            let detail = [place.code, place.address].compactMap { $0 }.filter { !$0.isEmpty }
            secondaryText = detail.isEmpty ? nil : detail.joined(separator: " · ")
            origin = .place(place)
        }
    }
}

/// What a Google place search is for: the trip, the day being planned, and the item
/// being edited, if any. See `PlacesAPI.search`.
struct PlaceSearchContext: Equatable {
    let tripId: String
    /// The day being planned, as a wall clock on the form's device-zone canvas.
    var date: Date?
    var itemId: String?
}

/// A map marker: a round head tapering to a point at the bottom, with a hole in the
/// middle. Fill it with `eoFill` so the hole stays clear.
struct LocationPin: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = rect.width / 2
        let center = CGPoint(x: rect.midX, y: rect.minY + radius)
        let tip = CGPoint(x: rect.midX, y: rect.maxY)
        // Where the straight sides from the tip meet the head, either side of straight down.
        let spread = Angle(radians: acos(radius / (tip.y - center.y)))

        var path = Path()
        path.move(to: tip)
        path.addArc(center: center, radius: radius,
                    startAngle: .degrees(90) - spread, endAngle: .degrees(90) + spread,
                    clockwise: true)
        path.closeSubpath()
        path.addEllipse(in: CGRect(x: center.x - radius * 0.4, y: center.y - radius * 0.4,
                                   width: radius * 0.8, height: radius * 0.8))
        return path
    }
}
