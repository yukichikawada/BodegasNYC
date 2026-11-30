import SwiftUI

/// The toolbar Filters button's sheet (#213 DS4): Search, then Results
/// (only while the trimmed search text is not empty), then Must Have, one
/// toggle per data point (AND semantics, see `BodegaFilter`), and a Clear
/// Filters action that clears the text and the switches. Edits `filter` live
/// rather than staging changes behind an Apply button, so the pins update as
/// the text changes and toggles flip. The badge rule is unchanged: each
/// switch and a non-blank search count one.
///
/// Search: a text field with a leading `magnifyingglass`, its section header
/// "Search" as its visible label, prompt "Name or address", a clear button,
/// no autocorrection or auto-capitalisation (bodega names are proper nouns
/// and slang, #60). The sheet opens unfocused; focusing the field raises it
/// to `.large`; the keyboard's Search key only drops the keyboard.
///
/// Results are `BodegaRow`s with distance, honouring the whole filter so
/// rows and pins agree (`BodegaSearchViewModel.results(from:)`). A row tap
/// runs `onChoose` (DS5: `BrowseView` clears the text, closes the sheet and
/// flies to the pin). The other states are `BodegaSearchResultsSection`'s.
struct BodegaFilterSheet: View {
    @Binding var filter: BodegaFilter
    var results: BodegaSearchViewModel.Results = .hidden
    var userFix: UserFix?
    var reservesDistanceSlot = false
    var onRetry: () -> Void = {}
    var onChoose: (Bodega) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @FocusState private var isSearchFocused: Bool
    @State private var detent: PresentationDetent = .medium
    /// The loading state's spinner row waits 0.5 s (design review states).
    @State private var showsSpinner = false

    /// UI-test identifiers.
    static let searchFieldID = "filters.search"
    static let resultRowID = "filters.searchResult"
    /// The loading state's delay before its spinner row.
    static let spinnerDelay: Duration = .milliseconds(500)

    var body: some View {
        NavigationStack {
            Form {
                searchSection
                if showsResultsSection {
                    BodegaSearchResultsSection(
                        results: results,
                        userFix: userFix,
                        reservesDistanceSlot: reservesDistanceSlot,
                        onRetry: onRetry,
                        onClearAmenities: { filter = filter.clearingAmenities() },
                        onChoose: onChoose
                    )
                }
                Section("Must Have") {
                    ForEach(BodegaFilter.Amenity.allCases) { amenity in
                        Toggle(isOn: binding(for: amenity)) {
                            Label(amenity.label, systemImage: amenity.systemImage)
                        }
                        .accessibilityLabel(amenity.accessibilityLabel)
                    }
                }
                // iOS switches ignore the AccentColor asset (DESIGN.md Colors).
                .tint(.accentColor)
            }
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(AppCopy.clearFiltersAction.copy.text) { filter = .none }
                        .disabled(!filter.isActive)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        // At accessibility sizes a half sheet shows little more than the
        // title (the DuplicateBodegaSheet precedent, design D5).
        .presentationDetents(
            dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large],
            selection: detentSelection
        )
        .onChange(of: isSearchFocused) { _, isFocused in
            if isFocused { detent = .large }
        }
        .task(id: results == .loading) {
            showsSpinner = false
            guard results == .loading else { return }
            guard (try? await Task.sleep(for: Self.spinnerDelay)) != nil else { return }
            showsSpinner = true
        }
    }

    private var searchSection: some View {
        Section {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Name or address", text: $filter.searchText)
                    .focused($isSearchFocused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    // Return only drops the keyboard (DS4): no other action.
                    .submitLabel(.search)
                    .accessibilityLabel(AppCopy.searchSectionLabel.copy.text)
                    .accessibilityIdentifier(Self.searchFieldID)
                // Always laid out and only hidden while the field is empty,
                // so its 44pt target never changes the row's height (and the
                // Results section never jumps) on the first keystroke.
                let hasText = !filter.searchText.isEmpty
                Button {
                    filter = filter.clearingSearch()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .opacity(hasText ? 1 : 0)
                .disabled(!hasText)
                .accessibilityHidden(!hasText)
                .accessibilityLabel(AppCopy.clearTextAction.copy.text)
            }
        } header: {
            Text(AppCopy.searchSectionLabel.copy.text)
        }
    }

    /// No section for empty text, and none for the loading state's first
    /// 0.5 s, so a fast load never flashes a spinner.
    private var showsResultsSection: Bool {
        switch results {
        case .hidden: false
        case .loading: showsSpinner
        case .rows, .searchMiss, .filterMiss, .failed: true
        }
    }

    /// The live detent, `.large` alone at accessibility sizes.
    private var detentSelection: Binding<PresentationDetent> {
        Binding(
            get: { dynamicTypeSize.isAccessibilitySize ? .large : detent },
            set: { detent = $0 }
        )
    }

    private func binding(for amenity: BodegaFilter.Amenity) -> Binding<Bool> {
        Binding(
            get: { filter.requires(amenity) },
            set: { filter.setRequired(amenity, $0) }
        )
    }
}
