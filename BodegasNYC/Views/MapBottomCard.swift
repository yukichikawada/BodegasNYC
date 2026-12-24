import SwiftUI
import TipKit

/// The one card that sits in the map's bottom slot (eng review R5): empty
/// states (#24), the first-add card (#25), the inline add tip (#22) and
/// Streets Walked's recorder problems (#123 design DS1). `select` owns the
/// precedence so at most one card is ever up, and it's a pure function so
/// the whole table is unit-tested (`MapBottomCardTests`). The placement bar
/// outranks everything and isn't a card; `select` returns nil while placing
/// so `MapScreenView` shows the bar.
///
/// Visual contract (design DD13): 16pt inset, `.regularMaterial` rounded
/// rectangle, 16pt padding, 28pt symbol column, title/body text column,
/// optional action row under the text, max 480pt wide. A card that can be
/// sent away is flicked down and shows a grabber; only one that has to scroll
/// has a close (#313, `MapBottomCardChrome`).
struct MapBottomCard: View {
    /// The empty states the map can show. Up to `loadFailed` they are
    /// bodega banners; `noStreets` and `zoomInForBlocks` are Streets
    /// Walked's, lowest in precedence.
    nonisolated enum EmptyState: Hashable, Sendable {
        case noneNearby
        /// `noneNearby` at block zoom (#84 design D3): the 200 m radius is
        /// the block, so the copy names it and points at the pinch.
        case noneOnBlock
        case noBodegas
        case noFilterMatches
        /// A search alone hides every pin and matches nothing in the whole
        /// city either (#213): the Filters sheet's search-miss copy and Clear
        /// Search.
        case noSearchMatches(query: String)
        /// The map's fetch failed (#213 eng R3): Retry, no close, since
        /// closing would remove the only recovery.
        case loadFailed
        case noStreets
        /// More walked runs are in view than the map draws, so the layer is
        /// hidden (#108 design D3). Title only, not dismissible: zooming in
        /// clears it.
        case zoomInForBlocks
    }

    /// The first-add card (#25): shown once per device, after the first
    /// bodega lands. `hasCat` picks the body line and whether the cat walks
    /// into the symbol column.
    nonisolated struct FirstAdd: Hashable, Sendable {
        let hasCat: Bool
    }

    nonisolated enum Content: Hashable, Sendable {
        case emptyState(EmptyState)
        case firstAdd(FirstAdd)
        /// Why recording is paused, or that a stretch didn't save (#123).
        case recorder(RecorderProblem)
        /// New milestones, or once the old ones (#280 PR 3, design DS6). Here
        /// for its rank only: the map draws a medal for it, not a card (#307).
        case milestone(MilestoneOffer)
        case addTip
        /// The month-end card (#221 PR 3, design DS6).
        case recapOffer(RecapOffer)

        /// Whether the card can be sent away with a flick down (#313 D1), or
        /// with a close in its scrolling form. The one place that decides.
        /// The bodega banners have an action instead and go when the data
        /// changes (the load-failed card on a Retry that succeeds), the
        /// first-add card has Done, and zooming in clears `zoomInForBlocks`.
        var swipesAway: Bool {
            switch self {
            case .recorder, .addTip, .recapOffer, .emptyState(.noStreets): true
            case .emptyState, .firstAdd, .milestone: false
            }
        }
    }

    /// Precedence (#123 design DS2): placement bar (nil) > first-add card >
    /// recorder problem > loadFailed (#307 D5) > milestone (#280 DS6) > the
    /// other bodega empty states (noneNearby, noBodegas, noFilterMatches,
    /// noSearchMatches) > add tip > streets banner > month-end recap card
    /// (#221 eng E12) > zoom in for blocks (#108 design D3, lowest). The
    /// milestone and the recap card are also held back while the first add's
    /// sequence runs (not only its card) and while Rewind is open.
    ///
    /// - Parameters:
    ///   - recorder: the Streets Walked problem to show, if any (already
    ///     without one the person closed).
    ///   - milestone: what the milestone medal stands for, if anything
    ///     (`StreetsWalkedViewModel.milestoneOffer`).
    ///   - emptyState: the bodega banner that applies, if any (see
    ///     `bodegaEmptyState`).
    ///   - streets: whether the "No streets yet." banner applies (see
    ///     `showsStreetsBanner`).
    ///   - recapOffer: the month-end card's offer, if any
    ///     (`StreetsWalkedViewModel.recapCardOffer`).
    ///   - isFirstAddActive: the first add's sequence is under way
    ///     (`AddCompletionCoordinator.isFirstAddSequenceActive`).
    ///   - isRewindOpen: Rewind is open (its card has the slot anyway).
    ///   - zoomInForBlocks: whether the walked layer is hidden over its cap
    ///     (only while Show on Map is on and history exists).
    nonisolated static func select(
        isPlacing: Bool,
        firstAdd: FirstAdd?,
        recorder: RecorderProblem? = nil,
        milestone: MilestoneOffer? = nil,
        emptyState: EmptyState?,
        addTip: Bool,
        streets: Bool,
        recapOffer: RecapOffer? = nil,
        isFirstAddActive: Bool = false,
        isRewindOpen: Bool = false,
        zoomInForBlocks: Bool = false
    ) -> Content? {
        if isPlacing { return nil }
        if let firstAdd { return .firstAdd(firstAdd) }
        if let recorder { return .recorder(recorder) }
        if emptyState == .loadFailed { return .emptyState(.loadFailed) }
        if let milestone, !isFirstAddActive, !isRewindOpen { return .milestone(milestone) }
        if let emptyState { return .emptyState(emptyState) }
        if addTip { return .addTip }
        if streets { return .emptyState(.noStreets) }
        if let recapOffer, !isFirstAddActive, !isRewindOpen { return .recapOffer(recapOffer) }
        if zoomInForBlocks { return .emptyState(.zoomInForBlocks) }
        return nil
    }

    /// Which bodega banner the map's data calls for. A failed fetch is
    /// `loadFailed` (#213 eng R3). Nearby and all-mode banners need a load
    /// that came back with zero rows; an empty nearby load at block zoom is
    /// `noneOnBlock`. When the filter hides every loaded pin: with a Must Have
    /// switch on it is `noFilterMatches`; a search alone (`filter` has text
    /// and no switch) is `noSearchMatches` only when the search matches
    /// nothing anywhere (`searchMayHaveMatches` false), so a match outside
    /// the loaded area never shows a miss card (#213 design review).
    nonisolated static func bodegaEmptyState(
        browseMode: BrowseMode,
        isLoadedEmpty: Bool,
        isFilteredEmpty: Bool,
        isBlockZoom: Bool,
        isLoadFailed: Bool = false,
        filter: BodegaFilter = .none,
        searchMayHaveMatches: Bool = true
    ) -> EmptyState? {
        if isLoadFailed { return .loadFailed }
        if isLoadedEmpty {
            guard browseMode == .nearby else { return .noBodegas }
            return isBlockZoom ? .noneOnBlock : .noneNearby
        }
        guard isFilteredEmpty else { return nil }
        let query = filter.trimmedSearchText
        guard filter.requiredAmenities.isEmpty, !query.isEmpty else { return .noFilterMatches }
        return searchMayHaveMatches ? nil : .noSearchMatches(query: query)
    }

    /// The streets banner shows while tracking is on, a count has finished
    /// with zero walked blocks (it keys on blocks, not raw fixes, #108), and
    /// the user hasn't closed it this launch. Never while the first count
    /// runs (design D8) and never when the street data did not load: "No
    /// streets yet." would be wrong in both.
    nonisolated static func showsStreetsBanner(
        isTrackingEnabled: Bool,
        hasCounted: Bool,
        hasWalkedBlocks: Bool,
        isDismissed: Bool
    ) -> Bool {
        isTrackingEnabled && hasCounted && !hasWalkedBlocks && !isDismissed
    }

    /// From `.accessibility1` up the card stacks vertically (symbol above
    /// the text) instead of using the side-by-side grid, which can't fit
    /// accessibility-size text in one column (DD16).
    nonisolated static func usesStackedLayout(for dynamicTypeSize: DynamicTypeSize) -> Bool {
        dynamicTypeSize >= .accessibility1
    }

    let content: Content
    /// The card's action: the empty state's Add a Bodega, Clear Filters,
    /// Clear Search or Retry, the add tip's Add a Bodega, the first-add
    /// card's Done, the recorder card's Open Settings, or Play Recap.
    let onAction: () -> Void
    /// The card was sent away (`Content.swipesAway`): a flick, its close in
    /// the scrolling form, or VoiceOver's Dismiss or escape.
    let onDismiss: () -> Void
    /// The no-streets card's body and the recorder card's needs-Always line
    /// in the active region's voice (#251 DS2, PR D): "Walk or drive
    /// somewhere." and "Your Streets needs…" in Los Angeles County.
    var voice: RegionVoice = .newYork

    /// `nil` for a card that stays.
    private var swipeAway: (() -> Void)? { content.swipesAway ? onDismiss : nil }

    var body: some View {
        switch content {
        case .emptyState(let state):
            TextSlotCard(
                title: state.title.text,
                message: state == .noStreets
                    ? AppCopy.voiced(AppCopy.emptyNoStreetsBody.copy, .zeroBody, in: voice).text
                    : state.body?.copy.text,
                action: state.action?.copy.text,
                onAction: onAction,
                onDismiss: swipeAway
            ) {
                EmptyStateSymbol(state: state)
            }
            .accessibilityIdentifier("map.emptyStateCard")
        case .recorder(let problem):
            // DS1: 28pt `.secondary` symbol, `.headline` title,
            // `.subheadline` `.primary` body, `.bordered` Open Settings when
            // Settings can fix it.
            TextSlotCard(
                title: problem.title.copy.text,
                message: problem.bodyCopy(in: voice).text,
                action: problem.opensSettings ? AppCopy.YourBlocks.openSettings.copy.text : nil,
                onAction: onAction,
                onDismiss: swipeAway
            ) {
                Image(systemName: problem.symbolName).foregroundStyle(.secondary)
            }
            .accessibilityIdentifier("map.recorderCard")
        case .firstAdd(let firstAdd):
            FirstAddCard(hasCat: firstAdd.hasCat, onDone: onAction)
        case .addTip:
            // The tutorial's Add tip (#22), inline rather than a toolbar
            // popover (eng review R1). The card supplies the material, so
            // the tip style draws no background (DD13).
            TipView(AddBodegaTip()) { action in
                if action.id == AddBodegaTip.addActionID { onAction() }
            }
            .inlineBodegaTipStyle(onMapCardClose: swipeAway)
            .modifier(MapBottomCardChrome(onSwipeAway: swipeAway))
            .accessibilityIdentifier("map.addTipCard")
        case .milestone: drawnElsewhere
        case .recapOffer(let offer):
            RecapOfferCard(offer: offer, onPlay: onAction, onDismiss: swipeAway)
        }
    }

    /// `BottomSlot.select` makes the milestone a medal (#307), so it never gets here.
    private var drawnElsewhere: EmptyView {
        assertionFailure("the milestone is a medal, not a card")
        return EmptyView()
    }
}

private extension MapBottomCard.EmptyState {
    var title: CopyString {
        switch self {
        case .noneNearby: AppCopy.emptyNoneNearbyTitle.copy
        case .noneOnBlock: AppCopy.emptyNoneOnBlockTitle.copy
        case .noBodegas: AppCopy.emptyNoBodegasTitle.copy
        case .noFilterMatches: AppCopy.emptyNoFilterMatchesTitle.copy
        case .noSearchMatches(let query): AppCopy.noSearchMatchesTitle(query)
        case .loadFailed: AppCopy.emptyLoadFailedTitle.copy
        case .noStreets: AppCopy.emptyNoStreetsTitle.copy
        case .zoomInForBlocks: AppCopy.zoomInForBlocksTitle.copy
        }
    }

    var body: AppCopy? {
        switch self {
        case .noneNearby: .emptyNoneNearbyBody
        case .noneOnBlock: .emptyNoneOnBlockBody
        case .noBodegas: .emptyNoBodegasBody
        case .noFilterMatches: .emptyNoFilterMatchesBody
        case .noSearchMatches: .emptyNoSearchMatchesBody
        case .loadFailed: .emptyLoadFailedBody
        case .noStreets: .emptyNoStreetsBody
        case .zoomInForBlocks: nil
        }
    }

    var action: AppCopy? {
        switch self {
        case .noneNearby, .noneOnBlock, .noBodegas: .addBodegaAction
        case .noFilterMatches: .clearFiltersAction
        case .noSearchMatches: .clearSearchAction
        case .loadFailed: .retryAction
        case .noStreets, .zoomInForBlocks: nil
        }
    }
}

/// The empty-state cat (spec D2/D11, cat use 1 of 2): the `cat` symbol in
/// `.catPin`, breathing three times (design DD14, bounded) and not at all
/// under Reduce Motion. The map's noBodegas card.
struct EmptyStateCatSymbol: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: "cat")
            .foregroundStyle(Color.catPin)
            .symbolEffect(.breathe, options: .repeat(3), isActive: !reduceMotion)
    }
}
