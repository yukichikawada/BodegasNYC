import MapKit
import SwiftUI
import UIKit

/// The map screen's `Map` content: bodega pins/clusters (`BodegaMapViewModel`)
/// and the opt-in streets-walked heatmap overlay (`StreetsWalkedViewModel`).
/// Owned inside `BrowseView`'s single `NavigationStack`; see that file for
/// the navigation wiring. Reports bodega selection via `onSelectBodega`
/// rather than navigating directly, keeping this view decoupled from
/// `NavigationPath`/the container's routing.
///
/// `viewModel`/`cameraPosition` are received already-built rather than
/// constructed here, unlike a plain single-screen view: `BrowseView` owns
/// them alongside the search view model (#213).
struct MapScreenView: View {
    /// The launch camera (#249 spec PR 3 item 6): the last active region's
    /// centre and span, New York City's on a first run. Read once per
    /// process. It never selects a region by itself (eng A1).
    static let fallbackCamera: MKCoordinateRegion = {
        #if DEBUG
        if let center = UITestFixtures.mapCenter {
            // `-UITestMapSpan` sets the visible height: a narrow longitude span lets latitude decide.
            var camera = fallbackCamera(center: center, span: UITestFixtures.mapSpan)
            if UITestFixtures.setsMapSpan { camera.span.longitudeDelta = UITestFixtures.mapSpan * 0.1 }
            return camera
        }
        #endif
        let region = RegionCatalog.shipped.lastActiveRegion(in: .standard)
        return fallbackCamera(center: region.center, span: region.span)
    }()

    static func fallbackCamera(center: Coordinate, span: Double) -> MKCoordinateRegion {
        MKCoordinateRegion(
            center: center.clLocationCoordinate,
            span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span)
        )
    }
    /// Extra bottom padding that keeps the card 8pt above the map's
    /// attribution row (logo + Legal, ~16pt at every text size), not on it (#58).
    static let attributionClearance: CGFloat = 24

    let viewModel: BodegaMapViewModel
    @Binding var cameraPosition: MapCameraPosition
    /// The tapped pin or cluster. Both are tagged so MapKit's one tap
    /// recognizer decides every tap; a badge tap gesture used to zoom first,
    /// then MapKit's delayed selection opened a member now under the finger.
    @State var selectedItemID: MapDisplayItem.ID?
    @State var lastVisibleRegion: MKCoordinateRegion?
    @State var showingClearConfirmation = false
    @State var historyExport = HistoryExportPresentation() // #180, `MapScreenView+WalkHistoryFile.swift`
    @State var historyImportUI = HistoryImportPresentation() // #180 PR 2, `MapScreenView+WalkHistoryImport.swift`
    /// Pin labels (#67, see `MapScreenView+PinLabels.swift`).
    @State var isCameraMoving = false
    @State var lastSettledCamera: MapCamera?
    /// The pitch-blind measure (#156): the level ratio the last level settle
    /// measured at this map height, and the last settle's frame.
    @State var levelHeightRatio: LevelHeightRatio?
    @State var lastSettledFrame: SettledFrame?
    @State var mapSize: CGSize = .zero
    /// Placement card height (slot chrome included) and the crosshair's
    /// global centre, the space `MapProxy.convert` reads (#23 T3).
    @State private var placementCardHeight: CGFloat = 0
    @State private var crosshairPoint: CGPoint?
    /// Locate Me (#84, `MapScreenView+LocateMe.swift`): the latest tap, the
    /// pulse, and the settles that moved the camera's centre.
    @State var locateRequest: LocateRequest?
    @State var isLocating = false
    /// The coarse-fix fallback's deferred `.userLocation` handover (#156 DS9),
    /// cancelled with the request so it never lands over a newer gesture.
    @State var followHandover: Task<Void, Never>?
    @State var cameraTakeoverCount = 0
    /// Every settle, counted (#246: which settle ends the motion under way at a tap).
    @State var cameraSettleCount = 0
    @State var mapResizedAt: Date?
    /// Walked blocks (#108, `MapScreenView+WalkedBlocks.swift`): what the
    /// map draws, changed only at camera rest (design D10), and its width.
    @State var walkedDisplay = WalkedOverlayDisplay()
    /// Your Blocks (#108 PR 2, design D7) or Your Walks (#170), one at a time,
    /// and the button it opened from, which gets focus back (#213 PR 3).
    @State var streetsSheet: StreetsSheet?
    @State var streetsSheetOrigin: StreetsSheetOrigin?
    @State var milestoneMoment: MilestoneMoment? // #280 PR 3, `MapScreenView+Milestones.swift`
    /// The Streets Walked intro (#126, `MapScreenView+StreetsWalkedIntro.swift`).
    @State var showingStreetsWalkedIntro = false
    @State var introStartsRecording = false
    @Environment(SharedWalkInbox.self) var sharedWalkInbox: SharedWalkInbox? // presents before the intro (#177)
    @AccessibilityFocusState var focusedTopBarButton: TopBarButton? // Your Walks or Settings (#213 PR 3)
    /// The floating buttons (#213 PR 2, `MapScreenView+FloatingButtons.swift`):
    /// the scope, the bottom slot's height and the map's safe size they are
    /// placed from, the rail's frame (a pin-label obstacle), and focus.
    @State var floatingButtonScope = MapButtonScope()
    /// The user moved the map off the launch camera (#249 eng A1).
    @State var hasLeftFallbackCamera = false
    @State var bottomSlotHeight: CGFloat = 0
    @State var floatingAreaFrame: CGRect = .zero // global: its top is the safe area's (#291)
    @State var floatingRailFrame: CGRect?
    @State var floatingRailOpacity: Double = 1 // Reduce Motion's fade on a move
    @AccessibilityFocusState var isStreetsWalkedButtonFocused: Bool
    @State var returnsFocusFromCard = false // #313, `MapScreenView+CardActions.swift`
    /// This window's identity for the view model's scene count (#123 eng R5).
    @State var streetsSceneToken = StreetsWalkedViewModel.SceneToken.make()
    @Environment(\.scenePhase) var scenePhase
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.verticalSizeClass) var verticalSizeClass // compact height lands level (#156 DS8)
    @Environment(\.dynamicTypeSize) var dynamicTypeSize
    @Environment(\.colorSchemeContrast) var colorSchemeContrast // trail track (#154 DS7)
    @Environment(PinMotionState.self) var pinMotion // held pin (#23 T1)
    let locationPermissionClient: LocationPermissionClient
    let userLocation: UserLocationProvider? // the dot, a pin-label obstacle (#67)
    let streetsWalkedViewModel: StreetsWalkedViewModel?
    @Binding var isPlacingBodega: Bool
    private let onConfirmPlacement: (CLLocationCoordinate2D) -> Void
    private let onSelectBodega: (Bodega) -> Void
    /// The cards' Clear Filters, Clear Search and Retry (#57, #213).
    let cardActions: CardActions
    /// Whether the Filters sheet's search could match a bodega anywhere in the
    /// city (`BodegaSearchViewModel.mayHaveMatches`): a search-only filter
    /// that hides every loaded pin shows the search-miss card only when it
    /// cannot (#213 design review, "Map cards").
    private let searchMayHaveMatches: Bool
    /// Whether the tutorial's Add tip may take the bottom slot. `BrowseView`
    /// computes it (the four `shouldOfferAddTip` inputs plus TipKit's own
    /// verdict), so the slot never shows an empty card.
    private let showsAddTip: Bool
    /// Pin drop phases, the first-add card, the settle signal (#25).
    let addCompletion: AddCompletionCoordinator?
    /// A pushed detail is up (live, from `BrowseView`): a pending Locate Me
    /// is cancelled (#84).
    let hasLeftMap: Bool
    /// The map is frontmost in the window (`BrowseView.isMapForeground`):
    /// the Streets Walked intro may present only then (#126).
    let isForeground: Bool
    /// The intro's seen flag; `nil` (previews) presents nothing on its own.
    let firstRunState: FirstRunState?
    let telemetry: Telemetry // `locate_me_tapped` (#147)
    /// The Settings menu's account and app sections from `BrowseView` (#213 R5);
    /// each closed account sheet bumps the count, which focuses the gear again.
    let settingsSections: SettingsAccountSections?
    let settingsFocusRequest: Int

    init(
        viewModel: BodegaMapViewModel,
        cameraPosition: Binding<MapCameraPosition>,
        locationPermissionClient: LocationPermissionClient,
        userLocation: UserLocationProvider? = nil,
        streetsWalkedViewModel: StreetsWalkedViewModel? = nil,
        isPlacingBodega: Binding<Bool>,
        onConfirmPlacement: @escaping (CLLocationCoordinate2D) -> Void,
        onSelectBodega: @escaping (Bodega) -> Void,
        cardActions: CardActions = CardActions(),
        searchMayHaveMatches: Bool = true,
        showsAddTip: Bool = false,
        addCompletion: AddCompletionCoordinator? = nil,
        hasLeftMap: Bool = false,
        isForeground: Bool = false,
        firstRunState: FirstRunState? = nil,
        telemetry: Telemetry,
        settingsSections: SettingsAccountSections? = nil,
        settingsFocusRequest: Int = 0
    ) {
        self.viewModel = viewModel
        _cameraPosition = cameraPosition
        self.locationPermissionClient = locationPermissionClient
        self.userLocation = userLocation
        self.streetsWalkedViewModel = streetsWalkedViewModel
        _isPlacingBodega = isPlacingBodega
        self.onConfirmPlacement = onConfirmPlacement
        self.onSelectBodega = onSelectBodega
        self.cardActions = cardActions
        self.searchMayHaveMatches = searchMayHaveMatches
        self.showsAddTip = showsAddTip
        self.addCompletion = addCompletion
        self.hasLeftMap = hasLeftMap
        self.isForeground = isForeground
        self.firstRunState = firstRunState
        self.telemetry = telemetry
        self.settingsSections = settingsSections
        self.settingsFocusRequest = settingsFocusRequest
    }

    /// The bottom slot's one occupant: the placement card while placing,
    /// else the card `MapBottomCard.select` picks, else nothing.
    var bottomSlot: BrowseMotion.BottomSlot {
        BrowseMotion.BottomSlot.select(isPlacing: isPlacingBodega, isRewindOpen: isRewindOpen, card: bottomCardContent)
    }

    /// The slot without the placement card; precedence in `MapBottomCard.select`.
    private var bottomCardContent: MapBottomCard.Content? {
        MapBottomCard.select(
            isPlacing: isPlacingBodega,
            firstAdd: addCompletion?.firstAddCard.map { MapBottomCard.FirstAdd(hasCat: $0.hasCat) },
            recorder: streetsWalkedViewModel?.cardProblem,
            milestone: streetsWalkedViewModel?.milestoneOffer.offer, // #280 PR 3
            emptyState: MapBottomCard.bodegaEmptyState(
                browseMode: viewModel.browseMode,
                isLoadedEmpty: viewModel.isLoadedEmpty,
                isFilteredEmpty: viewModel.isFilteredEmpty,
                isBlockZoom: viewModel.pinLabels.isBlockZoom,
                isLoadFailed: viewModel.isLoadFailed,
                filter: viewModel.filter,
                searchMayHaveMatches: searchMayHaveMatches
            ),
            addTip: showsAddTip,
            streets: streetsWalkedViewModel.map {
                MapBottomCard.showsStreetsBanner(
                    // Never while paused: walking would fill nothing in (#123 DS3).
                    isTrackingEnabled: $0.recordingState == .recording,
                    hasCounted: $0.hasCounted && $0.countState != .unavailable,
                    // A drive is a counted block too in Los Angeles County (#251 DS3.2).
                    hasWalkedBlocks: $0.countedProgress.contains { $0.walked > 0 },
                    isDismissed: $0.isEmptyBannerDismissed
                )
            } ?? false,
            recapOffer: streetsWalkedViewModel?.recapCardOffer, // #221 PR 3
            isFirstAddActive: addCompletion?.isFirstAddSequenceActive ?? false,
            isRewindOpen: isRewindOpen,
            zoomInForBlocks: showsZoomInForBlocks
        )
    }

    var body: some View {
        MapReader { proxy in
            // Back to front (spec layer order): map, bottom slot, crosshair
            // (never covered by the card). Recorder problems are a bottom
            // card (#123 design DS1).
            walkedBlockTriggers(locateMeEvents(pinLabelTriggers(map(proxy), proxy: proxy)), proxy: proxy)
                .overlay { PinTransitionAnchor(proxy: proxy) }
                // An overlay, not a safe-area inset, so the map doesn't shift
                // when a card or the placement card comes or goes (#58, #23).
                // Lifted clear of the Apple Maps logo and Legal link, which
                // must stay visible; VoiceOver still reads it after the map's
                // content (DD15).
                .overlay(alignment: .bottom) { bottomSlotLayer(proxy) }
                .overlay { milestoneMedalLayer } // #307, `MapScreenView+Milestones.swift`
                // Above the card in VoiceOver order, after the top bar (#213).
                .overlay { floatingButtonsLayer(proxy) }
                .overlay {
                    PlacementCrosshair(
                        isPlacing: isPlacingBodega,
                        cardHeight: placementCardHeight,
                        clearance: Self.attributionClearance,
                        point: $crosshairPoint
                    )
                }
                // The overlays share the Map's frame, so this space is the
                // Map's own `.local` space (the rail's pin-label obstacle).
                .coordinateSpace(.named(Self.mapSpace))
        }
        // No keyboard (the Filters sheet's search, the add form) ever
        // resizes the map under it.
        .ignoresSafeArea(.keyboard)
        .onChange(of: isPlacingBodega) { _, isPlacing in
            guard !isPlacing else { return }
            // Measure afresh next time; VoiceOver restarts at the toolbar.
            placementCardHeight = 0
            crosshairPoint = nil
            UIAccessibility.post(notification: .screenChanged, argument: nil)
        }
        .task {
            viewModel.loadInitialIfNeeded(region: Self.fallbackCamera)
            // The map showing is one of the times matching runs (eng R2).
            await streetsWalkedViewModel?.refreshWalkedBlocks()
        }
        .toolbar { topBarItems } // Your Walks and Settings, before Add (#213 PR 3)
        .onChange(of: streetsWalkedViewModel?.areaMaskKey) { maskDidArrive() }
    }

    private func map(_ proxy: MapProxy) -> some View {
        Map(position: $cameraPosition, selection: $selectedItemID) {
            ForEach(isRewindOpen ? [] : orderedDisplayItems) { item in // no pins in Rewind (#220)
                switch item {
                case .pin(let bodega):
                    // One pin view for all (D10); the tag keeps tap-to-detail.
                    Annotation(bodega.name, coordinate: bodega.coordinate.clLocationCoordinate, anchor: .center) {
                        HeldPinView(
                            bodega: bodega,
                            motion: pinMotion,
                            labels: viewModel.pinLabels,
                            phase: addCompletion?.pinPhase(for: bodega.id) ?? .atRest
                        )
                    }
                    .tag(item.id)
                    .annotationTitles(.hidden)
                case .cluster(let cluster):
                    Annotation(
                        "\(cluster.bodegaIDs.count) bodegas",
                        coordinate: cluster.coordinate.clLocationCoordinate
                    ) {
                        ClusterBadge(count: cluster.bodegaIDs.count)
                    }
                    .tag(item.id)
                    .annotationTitles(.hidden)
                }
            }
            if !isRewindOpen { pinMotion.standInAnnotation(among: viewModel.displayItems) }
            walkedBlockOverlay
            // The standard blue dot + heading cone, same as Apple/Google
            // Maps. Silently renders nothing until When-In-Use is granted
            // and a fix arrives — no separate gating needed here.
            UserAnnotation()
        }
        // The location dot is status, not a control, so it stays system
        // blue rather than taking the app tint (DESIGN.md Colors). Applied
        // to the Map alone, before the overlays, so they keep the tint.
        .tint(.blue)
        // Muted, following the system appearance; ours are the only
        // business names, and at block zoom only wayfinding stays (#154).
        // 3D buildings when pitched, and the compass and pitch toggle (#156).
        .browseMapLook(
            isBlockZoom: viewModel.pinLabels.isBlockZoom,
            showsPitchToggle: BodegaMapViewModel.showsPitchToggle(
                settledDistance: lastSettledCamera?.distance, isPlacing: isPlacingBodega
            )
        )
        .onMapCameraChange(frequency: .onEnd) { cameraDidSettle($0, proxy: proxy) }
        .onChange(of: selectedItemID) { _, newValue in
            guard let newValue else { return }
            // Cleared at once so every tap is a change.
            selectedItemID = nil
            guard !isPlacingBodega else { return }
            if let cluster = pinMotion.tapped(newValue, among: viewModel.displayItems, onPush: onSelectBodega) {
                zoom(into: cluster)
            }
        }
    }

    /// A cluster has no single `Bodega` to show, so a tap zooms in: half the
    /// settled distance, keeping pitch and heading, never under the landing's
    /// 420 m or out (`clusterZoomCamera`, #156). Before the first settle, half
    /// the launch region.
    private func zoom(into cluster: MapDisplayItem.Cluster) {
        guard let settled = lastSettledCamera else {
            let span = Self.fallbackCamera.span
            cameraPosition = .region(MKCoordinateRegion(
                center: cluster.coordinate.clLocationCoordinate,
                span: MKCoordinateSpan(latitudeDelta: span.latitudeDelta / 2, longitudeDelta: span.longitudeDelta / 2)
            ))
            return
        }
        cameraPosition = .camera(BodegaMapViewModel.clusterZoomCamera(from: settled, to: cluster.coordinate))
    }
}

// MARK: - Bottom slot, placement and map toolbar (#23)

// In an extension (same file, so the private state stays private) to keep the
// struct body within SwiftLint's type length.
extension MapScreenView {
    /// Placement card or `MapBottomCard`, one at a time, 24pt above the attribution row.
    private func bottomSlotLayer(_ proxy: MapProxy) -> some View {
        VStack(spacing: 0) {
            switch bottomSlot {
            case .placing:
                PlacementBottomBar(
                    onUseThisLocation: { confirmPlacement(proxy) },
                    onCancel: { isPlacingBodega = false },
                    onNearMe: { Task { await locateMe() } }
                )
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { placementCardHeight = $0 }
                .transition(slotTransition)
            case .rewind: rewindCardHost.transition(slotTransition) // #220, `MapScreenView+Rewind.swift`
            case .card(let content):
                // `.id` makes a change of content a remove + insert, so
                // every swap in the slot runs the same transition.
                MapBottomCard(
                    content: content,
                    onAction: { performBottomCardAction(for: content) },
                    onDismiss: { dismissBottomCard(content) },
                    voice: streetsWalkedViewModel?.region.voice ?? .newYork
                )
                .id(content)
                .transition(slotTransition)
            case .medal, .empty: // the medal has a layer of its own (#307)
                EmptyView()
            }
        }
        .environment(\.bottomCardRoom, BottomCardRoom(safeArea: floatingAreaFrame))
        .environment(\.isMapInFront, isMapInFront)
        .onChange(of: bottomSlot) { _, slot in returnFocusFromCard(to: slot) }
        .padding(.bottom, Self.attributionClearance)
        // The floating buttons rise above a card under their column (DS8).
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bottomSlotHeight = $0 }
        .animation(.easeInOut(duration: BrowseMotion.BottomSlot.transitionSeconds), value: bottomSlot)
        // After the floating buttons, before the map's content (#213 design
        // review, VoiceOver).
        .accessibilitySortPriority(1)
    }

    private var slotTransition: AnyTransition {
        BrowseMotion.BottomSlot.style(reduceMotion: reduceMotion).transition
    }

    /// Submits the coordinate under the crosshair's measured point (the
    /// visible centre only if it was never measured).
    private func confirmPlacement(_ proxy: MapProxy) {
        let underCrosshair = crosshairPoint.flatMap { proxy.convert($0, from: .global) }
        onConfirmPlacement(underCrosshair ?? lastVisibleRegion?.center ?? Self.fallbackCamera.center)
        isPlacingBodega = false
    }
}
