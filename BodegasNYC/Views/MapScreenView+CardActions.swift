import SwiftUI

// MARK: - Card actions (#57, #213)

extension MapScreenView {
    /// What the bottom cards ask of `BrowseView`, which owns the filter and
    /// the search view model.
    struct CardActions {
        var clearFilters: () -> Void = {}
        var clearSearch: () -> Void = {}
        var retryLoad: () -> Void = {}
    }
}
