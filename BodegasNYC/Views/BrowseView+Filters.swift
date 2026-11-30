import SwiftUI

// The Filters button and sheet. Kept out of `BrowseView.swift` so that file
// stays within its length budget.

extension BrowseView {
    /// Filled icon plus a count badge whenever any filter (including a
    /// search typed in the sheet) is active: the only on-screen signal on the
    /// map that pins are being hidden. Uses the system `.badge`, which iOS 26
    /// draws on toolbar items (a count of 0 hides it). A hand-drawn overlay
    /// doesn't survive the iOS 26 toolbar: it renders only the label's icon,
    /// dropping the overlay and leaking its text into the button's
    /// accessibility label (#43).
    var filterButton: some View {
        Button {
            showingFilters = true
        } label: {
            Label(
                "Filters",
                systemImage: filter.isActive
                    ? "line.3.horizontal.decrease.circle.fill"
                    : "line.3.horizontal.decrease.circle"
            )
        }
        .badge(filter.activeCount)
        .accessibilityValue(filter.isActive ? "\(filter.activeCount) active" : "None active")
    }

    /// Search, its result rows and Must Have (#213 DS4). The rows come from
    /// `searchViewModel`'s fetch of every bodega (eng R1), with distances
    /// from the same fix the detail header uses (#68).
    var filterSheet: some View {
        BodegaFilterSheet(
            filter: $filter,
            results: searchViewModel.results(from: userLocation.usableFix),
            userFix: userLocation.usableFix,
            reservesDistanceSlot: userLocation.reservesDistanceSlot,
            onRetry: { searchViewModel.retry() },
            onChoose: chooseSearchResult
        )
    }
}
