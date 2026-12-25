import MapKit
import SwiftUI
import TipKit

/// The browse container: owns the single `NavigationStack` for the whole
/// browse session (previously `MapScreenView` wrapped itself in its own, as
/// a stopgap) and navigation to `BodegaDetailView`.
///
/// Also owns `mapViewModel`/`searchViewModel`/`cameraPosition`, constructing
/// them here, once, and handing them down as `let`/`Binding` rather than
/// letting each child view build its own. The map is the only browse surface
/// since #213 removed the List tab; search lives in the Filters sheet, fed by
/// `searchViewModel`'s fetch of every bodega (eng R1).
struct BrowseView: View {
    @State var path: [Bodega] = []
    @State var cameraPosition: MapCameraPosition = .region(MapScreenView.fallbackCamera)
    @State var mapViewModel: BodegaMapViewModel
    @State var searchViewModel: BodegaSearchViewModel
    @State var showingSignIn = false
    @State var showingAccount = false // the Account sheet (#127)
    /// Bumped as Sign In or the Account sheet closes: the gear takes focus (DS7).
    @State var settingsFocusRequest = 0
    @State var isPlacingBodega = false
    @State var addRoute = TelemetryEvent.AddRoute.Tracker() // `add_started`'s route (#147 E6)
    @State private var addBodegaViewModel: AddBodegaViewModel?
    @State private var existingToOpen: Bodega? // a duplicate-prompt match (#20)
    @State var detailOpenedFromAddFlow: Bodega.ID? // see `zoomsFromPin(to:)`
    @State private var isResolvingCurrentLocation = false
    /// The single source of truth for filter and search, pushed into both
    /// view models via `.onChange` below so pins and result rows agree.
    @State var filter: BodegaFilter = .none
    @State var showingFilters = false
    /// A result row's flight (#213 DS5), sent once the Filters sheet is gone.
    @State var pendingSearchFlight: PinToDetailMotion.Event?

    private let bodegaService: BodegaService
    private let reviewService: ReviewService
    private let photoService: PhotoService
    private let flagService: FlagService
    let accountService: AccountService
    let sessionStore: SessionStore
    let locationPermissionClient: LocationPermissionClient
    let streetsWalkedViewModel: StreetsWalkedViewModel?
    /// Passed in by `RootView`, which owns it (and the onboarding overlay)
    /// rather than putting it on `AppEnvironment`; see `RootView`.
    let firstRunState: FirstRunState
    /// `RootView`'s overlay flag: the Settings menu's "Show Intro Again"
    /// sets it, and it going false is this view's cue to land on the map.
    @Binding var showingOnboarding: Bool
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    /// The tutorial's Add tip: TipKit's display verdict and whether a
    /// detail has been opened (#22).
    @State private var addTipState = AddTipState()
    /// Everything after a successful add (#25); camera bound on appear.
    @State var addCompletion: AddCompletionCoordinator
    @Namespace var detailTransition // pin → detail zoom source (#23)
    @State var pinMotion = PinMotionState()
    @State var userLocation: UserLocationProvider // distances (#68), see BrowseView+Distance.swift
    let telemetry: Telemetry // events and the Settings menu's switch (#147), see BrowseView+Account.swift

    init(
        bodegaService: BodegaService,
        reviewService: ReviewService,
        photoService: PhotoService,
        flagService: FlagService,
        accountService: AccountService,
        sessionStore: SessionStore,
        locationPermissionClient: LocationPermissionClient,
        streetsWalkedViewModel: StreetsWalkedViewModel?,
        firstRunState: FirstRunState,
        showingOnboarding: Binding<Bool>,
        telemetry: Telemetry
    ) {
        self.firstRunState = firstRunState
        self.telemetry = telemetry
        _showingOnboarding = showingOnboarding
        let mapViewModel = BodegaMapViewModel(bodegaService: bodegaService, telemetry: telemetry)
        let searchViewModel = BodegaSearchViewModel(bodegaService: bodegaService, telemetry: telemetry)
        _mapViewModel = State(initialValue: mapViewModel)
        _searchViewModel = State(initialValue: searchViewModel)
        _addCompletion = State(initialValue: .forBrowsing(firstRunState, mapViewModel, searchViewModel, telemetry))
        _userLocation = State(initialValue: UserLocationProvider(client: locationPermissionClient))
        self.bodegaService = bodegaService
        self.reviewService = reviewService
        self.photoService = photoService
        self.flagService = flagService
        self.accountService = accountService
        self.sessionStore = sessionStore
        self.locationPermissionClient = locationPermissionClient
        self.streetsWalkedViewModel = streetsWalkedViewModel
    }

    /// Who is signed in and the read of the bodegas they added (#221 eng E6).
    private var recapBodegas: RecapBodegaSource {
        let service = bodegaService
        return RecapBodegaSource(userID: sessionStore.currentUserID) { userID, interval in
            try await service.fetchCreated(by: userID, from: interval.start, to: interval.end)
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            content
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        filterButton
                    }
                    // Your Walks, Settings and Add: see `content`.
                }
                .navigationDestination(for: Bodega.self) { bodega in
                    // `path` is deliberately left holding the pre-edit
                    // `Bodega` after an edit: the detail screen renders
                    // from its own view model (updated in place), and
                    // swapping the path element for a value that hashes
                    // differently would make SwiftUI treat it as a new
                    // destination and rebuild the screen, re-fetching
                    // reviews/photos for nothing.
                    BodegaDetailView(
                        bodega: bodega,
                        bodegaService: bodegaService,
                        reviewService: reviewService,
                        photoService: photoService,
                        flagService: flagService,
                        sessionStore: sessionStore, userLocation: userLocation, telemetry: telemetry,
                        onShowOnMap: showOnMap
                    ) { updatedBodega in
                        mapViewModel.bodegaWasUpdated(updatedBodega)
                        searchViewModel.bodegaWasUpdated(updatedBodega)
                    }
                    .pinToDetailTransition(sourceID: bodega.id, in: detailTransition, fromMap: zoomsFromPin(to: bodega))
                    .task {
                        telemetry.capture(.bodegaOpened(id: bodega.id, fromMap: zoomsFromPin(to: bodega)))
                        await addTipState.donateDidOpenBodegaDetail()
                    }
                }
                .sheet(isPresented: $showingSignIn, onDismiss: accountSheetDidDismiss) {
                    SignInView(sessionStore: sessionStore)
                }
                .sheet(isPresented: $showingFilters, onDismiss: flyToChosenResult) { filterSheet }
                .onChange(of: filter) { _, newFilter in
                    mapViewModel.filter = newFilter
                    searchViewModel.filter = newFilter
                }
                .modifier(BrowseTelemetryEvents(telemetry: telemetry, filter: filter))
                // The add sheet and everything after a successful add (#25).
                .addBodegaFlow($addBodegaViewModel, sessionStore: sessionStore, completion: addCompletion,
                               existingToOpen: $existingToOpen, openExisting: openExisting) {
                    pinMotion.send(.interrupted) // an add clears a Show on Map spotlight (#150 R2)
                }
                .onChange(of: path.isEmpty) {
                    if path.isEmpty { detailOpenedFromAddFlow = nil }
                }
                .modifier(spotlightWiring)
                // Your Walks' Recap tab draws the bodegas you added (#221 eng E6).
                .environment(\.recapBodegas, recapBodegas)
                .onChange(of: showingOnboarding) { _, isShowing in
                    syncTipParameters()
                    guard !isShowing else { return }
                    landAfterOnboarding()
                }
                .onAppear {
                    // The overlay can be gone before this view exists (the
                    // environment was still loading, or failed and was
                    // retried, when the user picked the add path).
                    if firstRunState.pendingTutorialAdd {
                        landAfterOnboarding()
                    }
                    syncTipParameters()
                    // Preloaded so a search's first keystroke finds rows,
                    // not a spinner (#213).
                    searchViewModel.loadInitialIfNeeded()
                }
                .addCompletion(
                    addCompletion,
                    camera: $cameraPosition,
                    motion: pinMotion,
                    hasLeftMap: !path.isEmpty
                )
                .onChange(of: isPlacingBodega) { _, isPlacing in
                    syncTipParameters()
                    if !isPlacing { addRoute.placementEnded() }
                }
                .onChange(of: firstRunState.hasAddedFirstBodega) { syncTipParameters() }
                .task { await addTipState.observe() }
                .modifier(userLocationRefresh)
                .modifier(ActiveRegionFixes(provider: userLocation, streets: streetsWalkedViewModel)) // #249 A1
                // Popover tips (the placement tip) inherit this; the inline
                // tips set their own inline variant.
                .tipViewStyle(BodegaTipStyle())
                .overlay {
                    if isResolvingCurrentLocation {
                        ProgressView()
                    }
                }
        }
        // On the stack, not its root: while a detail covers the root, no
        // task of the root's starts, and these two pop that detail (#280).
        .modifier(HistoryFileLanding(path: $path, onboarding: showingOnboarding))
        .modifier(MilestoneTapLanding(
            path: $path, isOnboardingShowing: showingOnboarding,
            notifications: streetsWalkedViewModel?.notifications
        ))
    }

    /// Add. Declared by `content` after `MapScreenView`, so the map's Your
    /// Walks and Settings come before it (#23, #213 PR 3).
    @ToolbarContentBuilder
    var trailingToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button("Drop a Pin on Map", systemImage: "mappin.and.ellipse") {
                    // Manual placement: pan-under-a-fixed-pin over whatever
                    // the map already shows (see `PlacementBottomBar`) — no
                    // GPS fetch here. That's "Use Current Location" below.
                    requestPlacement()
                }
                Button("Use Current Location", systemImage: "location.fill") {
                    Task { await useCurrentLocationShortcut() }
                }
            } label: {
                Label("Add Bodega", systemImage: "plus")
            }
        }
    }

    /// "Use Current Location" toolbar shortcut: skips placement mode
    /// entirely when a fast GPS fix is available, falling back to manual
    /// placement mode if permission is missing or the fix times out.
    private func useCurrentLocationShortcut() async {
        isResolvingCurrentLocation = true
        defer { isResolvingCurrentLocation = false }
        if let coordinate = await locationPermissionClient.requestCurrentLocation() {
            presentAddBodegaSheet(coordinate: coordinate, fromCurrentLocation: true)
        } else {
            requestPlacement()
        }
    }

    /// The add sheet's single entry, so `add_started` fires once per
    /// presentation on every route (#147 E6).
    func presentAddBodegaSheet(coordinate: CLLocationCoordinate2D, fromCurrentLocation: Bool = false) {
        let route = addRoute.sheetPresented(fromCurrentLocation: fromCurrentLocation)
        isPlacingBodega = false
        telemetry.capture(.addStarted(route: route))
        addBodegaViewModel = AddBodegaViewModel(
            coordinate: Coordinate(coordinate),
            bodegaService: bodegaService,
            sessionStore: sessionStore,
            telemetry: telemetry
        )
    }
}

// MARK: - Foreground

extension BrowseView {
    /// The map is frontmost: nothing pushed and nothing presented over it
    /// (Filters, Sign In, Add Bodega, the duplicate prompt, the Account
    /// sheet), no location wait and no onboarding. The Streets Walked intro
    /// presents only then (#126). Here, not in `BrowseView+Content.swift`,
    /// because the presentation flags are private.
    var isMapForeground: Bool {
        path.isEmpty && !showingFilters && !showingSignIn && addBodegaViewModel == nil
            && existingToOpen == nil && !showingAccount && !isResolvingCurrentLocation && !showingOnboarding
    }
}

// MARK: - First run (#21)

extension BrowseView {
    /// The single landing rule for every onboarding exit, first run or
    /// replay: the map, in placement mode only when the user chose "Add a
    /// Bodega You Know" (the pending request is consumed here, once), and
    /// out of any placement left over from before a replay otherwise.
    /// `browseMode` and location are left alone. A no-op while the overlay
    /// is still up; the `onChange` in `body` runs it when it closes.
    private func landAfterOnboarding() {
        guard !showingOnboarding else { return }
        if firstRunState.pendingTutorialAdd { addRoute.onboardingStartsPlacement() }
        isPlacingBodega = firstRunState.pendingTutorialAdd
        firstRunState.pendingTutorialAdd = false
    }
}

// MARK: - Tutorial (#22)

extension BrowseView {
    /// The Add tip takes the map's bottom slot only when the pure gating
    /// agrees (no first add yet, onboarding gone, not placing, a detail
    /// opened) and TipKit itself would render it.
    var showsAddTip: Bool {
        TutorialTips.shouldOfferAddTip(
            hasAddedFirstBodega: firstRunState.hasAddedFirstBodega,
            isOnboardingVisible: showingOnboarding,
            isPlacingBodega: isPlacingBodega,
            hasOpenedDetail: addTipState.hasOpenedDetail
        ) && addTipState.isDisplayable
    }

    /// Mirrors the state the tips' rules read into their TipKit parameters.
    func syncTipParameters() {
        TutorialTips.hasAddedFirstBodega = firstRunState.hasAddedFirstBodega
        TutorialTips.isOnboardingVisible = showingOnboarding
        TutorialTips.isPlacingBodega = isPlacingBodega
    }
}
