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
/// optional trailing close, optional action row under the text, max 480pt
/// wide.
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
    /// The close button, shown only for dismissible content (`noStreets`,
    /// every recorder problem, the recap card).
    let onDismiss: () -> Void
    /// The no-streets card's body and the recorder card's needs-Always line
    /// in the active region's voice (#251 DS2, PR D): "Walk or drive
    /// somewhere." and "Your Streets needs…" in Los Angeles County.
    var voice: RegionVoice = .newYork

    var body: some View {
        switch content {
        case .emptyState(let state):
            TextSlotCard(
                title: state.title.text,
                message: state == .noStreets
                    ? AppCopy.voiced(AppCopy.emptyNoStreetsBody.copy, .zeroBody, in: voice).text
                    : state.body?.copy.text,
                action: state.action?.copy.text,
                isDismissible: state.isDismissible,
                onAction: onAction,
                onDismiss: onDismiss
            ) {
                EmptyStateSymbol(state: state)
            }
            .accessibilityIdentifier("map.emptyStateCard")
        case .recorder(let problem):
            // DS1: 28pt `.secondary` symbol, `.headline` title,
            // `.subheadline` `.primary` body, `.bordered` Open Settings when
            // Settings can fix it, and the close.
            TextSlotCard(
                title: problem.title.copy.text,
                message: problem.bodyCopy(in: voice).text,
                action: problem.opensSettings ? AppCopy.YourBlocks.openSettings.copy.text : nil,
                isDismissible: true,
                onAction: onAction,
                onDismiss: onDismiss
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
            .inlineBodegaTipStyle()
            .modifier(MapBottomCardChrome(keepsCloseClear: true))
            .accessibilityIdentifier("map.addTipCard")
        case .milestone: drawnElsewhere
        case .recapOffer(let offer):
            RecapOfferCard(offer: offer, onPlay: onAction, onClose: onDismiss)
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

    /// Only the streets banner can be closed; the bodega banners have an
    /// action instead and go away when the data changes (the load-failed
    /// card on a Retry that succeeds).
    var isDismissible: Bool { self == .noStreets }
}

/// The DD13 card chrome every slot content shares: 16pt padding, material
/// rounded rectangle, 480pt max width centered, 16pt side inset, 8pt above
/// the bottom safe area.
///
/// A card whose content cannot all be on screen (accessibility sizes, mostly
/// in landscape, #291) first leaves out a decorative symbol that has a row to
/// itself (`SpareCardSymbol`), then scrolls inside its own shape from the
/// top, title and close first, its action at the end of the scroll as on the
/// intro sheet, instead of growing past the top of the screen.
/// `BottomCardRoom` says how high a card may reach first,
/// `BottomCardFitLayout` what it needs; until then it is laid out as if
/// there were no other form.
struct MapBottomCardChrome: ViewModifier {
    /// Clips the content to the card's shape, so something entering from
    /// outside (the first-add cat) is cut at the card's edge (DD11).
    var clips = false
    /// 16pt on every side but the Rewind card's (#220 DS4.5: 16 top, 12
    /// bottom, its ruler edge to edge).
    var insets = EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
    /// The card has a close at its top trailing corner, which must not end up
    /// under the top bar's buttons: it scrolls first. Not Rewind's, whose
    /// ruler would then be hidden: its tallest form (AX5, a region with
    /// driving, an iPhone 13 mini in landscape) rises 17 pt further instead,
    /// under the edge of its close.
    var keepsCloseClear = false

    @Environment(\.bottomCardRoom) private var room

    func body(content: Content) -> some View {
        ViewThatFits(in: .vertical) {
            fixed(content)
            fixed(content).environment(\.omitsCardSymbol, true)
            ScrollView {
                content.padding(insets)
            }
            .scrollBounceBehavior(.basedOnSize)
            // The cut can fall between lines, with an action hidden below it.
            .scrollIndicatorsFlash(onAppear: true)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .environment(\.omitsCardSymbol, true)
        }
            // The material and the small card shadow (DESIGN.md Elevation,
            // radius 2 y 1) sit behind the content, so the text casts none
            // and a clipped card still keeps its shadow.
            .background {
                RoundedRectangle(cornerRadius: 16)
                    .fill(.regularMaterial)
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            }
            .accessibilityElement(children: .contain)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
    }

    private func fixed(_ content: Content) -> some View {
        let allowance = room.allowance(topPadding: insets.top, keepsCloseClear: keepsCloseClear)
        return BottomCardFitLayout(room: room.height, allowance: allowance) {
            clipped(content.padding(insets))
        }
    }

    @ViewBuilder
    private func clipped(_ card: some View) -> some View {
        if clips {
            card.clipShape(RoundedRectangle(cornerRadius: 16))
        } else {
            card
        }
    }
}

/// The one close button for map bottom cards and tutorial tips: an
/// `xmark.circle.fill` in `.secondary` with at least a 44pt target.
///
/// Below accessibility sizes the target is pulled 12pt back into the card's
/// 16pt padding so the glyph lines up with the first line of text. From
/// `.accessibility1` up the glyph outgrows the 44pt frame, so the pull would
/// push it past the card edge (and TipView clips there); it sits in place.
struct CardCloseButton: View {
    var label = AppCopy.dismissAction.copy.text
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var inset: CGFloat {
        MapBottomCard.usesStackedLayout(for: dynamicTypeSize) ? 0 : -12
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.secondary)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, inset)
        .padding(.trailing, inset)
        .accessibilityLabel(label)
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
