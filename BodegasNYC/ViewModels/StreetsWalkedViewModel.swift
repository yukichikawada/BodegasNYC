import CoreLocation
import Observation
import SwiftData

/// Streets Walked (`docs/PRD.md` §5, #108): opt-in, off-by-default
/// continuous background location tracking, persisted locally to SwiftData
/// as raw fixes, map-matched into walked street blocks
/// (`BlockMatchingActor`) and drawn as a block overlay (`MapScreenView`).
///
/// Background deliveries do nothing here (eng R2; `MilestoneBackgroundPass`
/// has them, #280): passes run when the scene becomes active, when the map
/// shows, and per delivery only while the scene is active.
///
/// Recording itself is `WalkRecorder`'s (#123): one per process, owned by
/// `AppDelegate` and started at launch, so it runs with no UI scene. This
/// view model is UI only: one shared instance, built by `AppDelegate` on
/// the first UI request (eng R5), that matches, counts and reads the
/// recorder's state. Scene activity is counted across windows.
///
/// Decoupled from `BodegaMapViewModel` on purpose: this feature's data
/// source (background location updates persisted to SwiftData)
/// has an entirely different lifecycle than the bodega pins' async Supabase
/// fetch, so composing two small view models at the view layer is simpler
/// than one shared type trying to own both.
@MainActor
@Observable
final class StreetsWalkedViewModel {
    enum StreetsWalkedError: Error {
        case authorizationNotGranted
    }

    /// Forwards to the recorder: the sessions are held (intent and Always).
    var isTrackingEnabled: Bool { recorder.isRecording }
    /// Each region's counts, by region id (#249 design DS4.3, eng A4): the
    /// walked set, the area counts, the runs and the count state live per
    /// region, and the active region's are what `walkedBlockIDs`,
    /// `areaProgress`, `countState` and the rest read (`+Regions.swift`).
    var regionCounts: [Int: RegionCount] = [:]
    /// The active region, its inputs and its holds (`ActiveRegion`).
    var regionSelection: RegionSelection
    /// Bumped whenever the drawn runs are replaced, the active region's own
    /// or by a switch of region: a cheap change signal for the map, which
    /// redraws only at camera rest (design D10).
    var walkedRunsVersion = 0
    /// Whether any raw fix is stored.
    private(set) var hasHistory = false
    /// Each region's scope lookup for the map button (#213 eng R6), once
    /// its grid has loaded (`+MapButton.swift`).
    var areaMasks: [Int: AreaCellMask] = [:]
    /// Show on Map (eng R11): persisted, on by default, independent of
    /// recording and Clear History.
    var isOverlayVisible: Bool {
        didSet { userDefaults.set(isOverlayVisible, forKey: Self.overlayVisibleDefaultsKey) }
    }
    /// The last match or count failure, or a failed Precise ask. Logged,
    /// never shown as text (design DS1 removed the banner; DESIGN.md: no raw
    /// error strings): Your Blocks shows a failed first count.
    var lastMatchError: String? {
        didSet {
            if let lastMatchError {
                WalkRecorder.logger.error("match: \(lastMatchError, privacy: .public)")
            }
        }
    }
    /// The recorder card closed for this problem (design DS5): hidden until
    /// the problem changes or the next cold launch; the problem itself stays
    /// in the recorder. One view model, so every window shares it.
    var dismissedRecorderProblem: RecorderProblem?
    /// Motion & Fitness as last read: at launch, when the scene comes
    /// forward (back from Settings), when Your Blocks opens and after an
    /// ask (design D6).
    private(set) var motionAuthorization: MotionAuthorization
    /// The map's "No streets yet." card was closed. Deliberately not
    /// persisted: it lives here rather than on `MapScreenView` so it
    /// survives anything that rebuilds that view, and resets on relaunch
    /// (spec #24, eng review).
    var isEmptyBannerDismissed = false
    /// Whether any scene is in the foreground; deliveries match only then.
    var isSceneActive: Bool { !activeScenes.isEmpty }
    /// The windows whose scene is active (eng R5: one view model, many
    /// windows, active while any is).
    private var activeScenes: Set<SceneToken> = []
    /// The map draws walked blocks while history exists and Show on Map is
    /// on, recording or not (eng R11).
    var showsWalkedOverlay: Bool { isOverlayVisible && hasHistory }
    /// Whether a refresh is running or queued.
    var isRefreshing: Bool { refreshTask != nil }

    private let locationPermissionClient: LocationPermissionClient
    /// Held explicitly (not just its `.mainContext`) so the container's
    /// lifetime is unambiguously tied to this view model's, rather than
    /// relying on `ModelContext` retaining its container internally.
    private let modelContainer: ModelContainer
    private let modelContext: ModelContext
    let userDefaults: UserDefaults
    let recorder: WalkRecorder
    /// Posts a VoiceOver announcement (design DS7); injected for tests.
    let announce: @MainActor (String) -> Void
    @ObservationIgnored let telemetry: Telemetry // walk_started/stopped (#147)
    let matcher: BlockMatchingActor
    /// Your Walks (#170, `StreetsWalkedViewModel+YourWalks.swift`): the last
    /// history read per region (#249: `walksHistory` is the active one's,
    /// the calendar reads them all), whether the first read failed, and
    /// whether the sheet is open (history is read after every pass only then).
    var regionHistories: [Int: WalkedHistory] = [:]
    /// The driving days of each region that drives (#251 PR C, DS3.4): the
    /// calendar's dashes and a driven day's lines and map.
    var regionDrivenHistories: [Int: WalkedHistory] = [:]
    var walksHistoryFailed = false
    var isYourWalksOpen = false
    var milestoneRecord = MilestoneRecordState() // Your Blocks' Milestones (#280, `+Milestones.swift`)
    var milestoneOffer = MilestoneOfferState() // the map's milestone medal (#280 PR 3, #307, `+MilestoneMoment.swift`)
    var rewind = RewindState() // Rewind (#220, `StreetsWalkedViewModel+Rewind.swift`)
    var recapOffer = RecapOfferState() // month-end card (#221 PR 3, `+RecapOffer.swift`)
    /// Walk history files (#180, `StreetsWalkedViewModel+WalkHistoryFile.swift`):
    /// the app's one transfer (eng A4), what it is doing, whether an export
    /// has run 0.5 s (the menu's pulse, design D7), and a Clear in progress.
    let historyTransfer: WalkHistoryTransfer
    var historyTransferState = WalkHistoryTransferState.idle
    var showsHistoryExportProgress = false
    private(set) var isClearingHistory = false
    /// The one import in progress, app-wide (#180 PR 2, eng A4, design D13):
    /// which window shows its sheet and what the sheet shows.
    var historyImport: HistoryImportSession?
    @ObservationIgnored var historyImportRequests = 0 // each file read gets the next
    @ObservationIgnored var historyImportTask: Task<Void, Never>?
    let motion: any MotionActivityProviding
    let notifications: MilestoneNotifications? // #280 PR 4, the app's one (`AppDelegate`)
    private var refreshTask: Task<Void, Never>?
    private let firstCountRetryDelay: Duration
    private var refreshQueued = false

    private static let overlayVisibleDefaultsKey = "streetsWalked.isOverlayVisible"
    static let motionAskedDefaultsKey = "streetsWalked.hasAskedForMotion"

    /// - Parameters:
    ///   - recorder: the process's one `WalkRecorder` (`AppDelegate`).
    ///   - matcher: the matching actor, the app's one (`AppDelegate`); by
    ///     default one over `modelContainer` with the bundled street data,
    ///     CoreMotion and no milestones.
    ///   - motion: Motion & Fitness, for the one-time ask (design D6).
    ///   - firstCountRetryDelay: before a failed first count's retry (#113).
    ///   - announce: posts VoiceOver announcements (design DS7).
    ///   - historyTransfer: the app's one (`AppDelegate`); by default one
    ///     over `modelContainer`.
    init(
        locationPermissionClient: LocationPermissionClient,
        modelContainer: ModelContainer,
        recorder: WalkRecorder,
        userDefaults: UserDefaults = .standard,
        motion: any MotionActivityProviding = CoreMotionActivityProvider(),
        matcher: BlockMatchingActor? = nil,
        firstCountRetryDelay: Duration = .milliseconds(500),
        announce: @escaping @MainActor (String) -> Void = StreetsWalkedViewModel.postAnnouncement,
        telemetry: Telemetry = Telemetry(sinks: []),
        historyTransfer: WalkHistoryTransfer? = nil,
        notifications: MilestoneNotifications? = nil
    ) {
        self.announce = announce
        self.telemetry = telemetry
        self.firstCountRetryDelay = firstCountRetryDelay
        self.locationPermissionClient = locationPermissionClient
        self.modelContainer = modelContainer
        self.modelContext = modelContainer.mainContext
        self.userDefaults = userDefaults
        self.recorder = recorder
        self.motion = motion
        self.notifications = notifications
        let matcher = matcher ?? BlockMatchingActor(container: modelContainer, activityProvider: motion)
        self.matcher = matcher
        regionSelection = RegionSelection(
            inputs: ActiveRegion.Inputs(
                lastActiveID: RegionCatalog.lastActiveRegionID(in: userDefaults)
            ),
            catalog: matcher.catalog
        )
        self.historyTransfer = historyTransfer ?? WalkHistoryTransfer(container: modelContainer)
        isOverlayVisible = userDefaults.object(forKey: Self.overlayVisibleDefaultsKey) as? Bool ?? true
        motionAuthorization = motion.authorization
        hasHistory = storedPointCount() > 0
        recorder.onPointsSaved = { [weak self] in self?.pointsSaved() }
        recorder.onTopProblemChanged = { [weak self] old, new in
            self?.recorderProblemChanged(from: old, to: new)
        }
    }

    /// Forwards to the shared `LocationPermissionClient` rather than
    /// tracking a separate copy — `CLLocationManager` has exactly one
    /// authorization status, not distinct slots per feature.
    var alwaysAuthorizationStatus: CLAuthorizationStatus {
        locationPermissionClient.authorizationStatus
    }

    @discardableResult
    func requestTrackingPermission() async -> CLAuthorizationStatus {
        await locationPermissionClient.requestAlwaysAuthorization()
    }

    /// Asks for temporary Precise Location when it is off (eng R4): awaited
    /// in the foreground before the recorder starts, so the Motion ask
    /// that follows never stacks on this sheet. The recorder's service
    /// session carries the same purpose key for relaunches.
    func requestFullAccuracyIfNeeded() async {
        if let error = await locationPermissionClient.requestFullAccuracyIfNeeded(
            purposeKey: LiveWalkLocationBackend.fullAccuracyPurposeKey
        ) {
            lastMatchError = error.localizedDescription
        }
    }

    /// Starts continuous background tracking. Throws rather than silently
    /// no-op-ing if Always authorization isn't actually granted — the
    /// caller (`MapScreenView`) is expected to have already requested it via
    /// `requestTrackingPermission()` and handled a non-`.authorizedAlways`
    /// result (e.g. nudging the user to Settings) before ever calling this.
    func enableTracking() async throws {
        guard alwaysAuthorizationStatus == .authorizedAlways else {
            throw StreetsWalkedError.authorizationNotGranted
        }
        await requestFullAccuracyIfNeeded()
        do {
            try recorder.start()
        } catch {
            telemetry.record(error, context: "streets_walked.enable_tracking")
            throw StreetsWalkedError.authorizationNotGranted
        }
        telemetry.capture(.walkStarted)
        scheduleRefresh()
    }

    /// Pauses collection only — never deletes history. Clearing history is
    /// an explicit, separate, destructive action (`clearHistory()`).
    func disableTracking() {
        recorder.stop()
        telemetry.capture(.walkStopped)
    }

    /// The share sheet finished with a destination picked (#177): one
    /// `walk_shared`, no properties. A cancel records nothing.
    func walkShared() {
        telemetry.capture(.walkShared)
    }

    /// Re-reads Motion & Fitness; writes only on a change. The asks are in
    /// `StreetsWalkedViewModel+YourBlocks.swift`.
    func refreshMotionAuthorization() {
        let current = motion.authorization
        if current != motionAuthorization { motionAuthorization = current }
    }

    /// Clear History (PRD §5.1, eng R9): empties the milestones (#280 D3),
    /// deletes every fix up to `tapTime` (the confirm tap; later ones stay),
    /// makes passes in flight drop their work (never waiting on one), then
    /// clears the block cache after them: zero walked, real totals (#113).
    func clearHistory(at tapTime: Date = Date()) async throws {
        isClearingHistory = true // Export waits (#180 design D7)
        defer { isClearingHistory = false }
        try await clearingMilestones {
            try modelContext.delete(model: WalkedPoint.self, where: #Predicate { $0.recordedAt <= tapTime })
            try modelContext.save()
        }
        await recorder.clearJournal() // #317; no await between the next two, or a refresh gets in ahead of the clear
        matcher.invalidate()
        let outcome = await matcher.clearCache()
        for id in regionCounts.keys { regionCounts[id]?.clearWalked() } // every region (#249)
        walkedRunsVersion += 1
        let first = matcher.region.id // the cache clear answers for it
        if case .updated(let summary, _) = outcome {
            apply(summary, to: first)
            regionCounts[first, default: RegionCount()].hasCounted = true
            // A refresh still running settles the state itself.
            if regionCounts[first]?.state != .unavailable, !isRefreshing { regionCounts[first]?.state = .ready }
        } else if case .failed(let message) = outcome {
            lastMatchError = message
            regionCounts[first, default: RegionCount()].failIfUncounted()
        }
        hasHistory = storedPointCount() > 0
        await milestonesDidClear()
        await historyDidClear() // closes Rewind (#220 eng E3)
        if hasHistory { scheduleRefresh() }
    }

    /// A window's scene came to the foreground (or left it, or the window
    /// went away). Coming back runs a catch-up pass even when no fix
    /// arrives (eng A2) and reconciles the recorder with the current
    /// authorization (eng R1, R2, O1).
    func sceneActivityChanged(isActive: Bool, scene: SceneToken = .main) {
        if isActive {
            activeScenes.insert(scene)
        } else {
            activeScenes.remove(scene)
        }
        guard isActive else { return }
        recorder.resync()
        refreshMotionAuthorization()
        Task { await notifications?.refreshAccess() } // back from Settings (#280 PR 4)
        scheduleRefresh()
    }

    /// Brings the walked blocks up to date with history and waits for it.
    /// Requests that land while a pass runs are folded into one more pass.
    /// Without history and with recording off it does nothing, so the
    /// street data never loads for people who never opted in.
    func refreshWalkedBlocks() async {
        scheduleRefresh()
        await refreshTask?.value
    }

    /// `evenWithoutHistory`: Your Blocks asked (`yourBlocksDidOpen`).
    func scheduleRefresh(evenWithoutHistory: Bool = false) {
        hasHistory = storedPointCount() > 0
        guard hasHistory || isTrackingEnabled || evenWithoutHistory else { return }
        // None from here while an import saves (#180): it refreshes once its
        // save lands. `MilestoneBackgroundPass` is not held back.
        guard historyTransferState != .committing else { return }
        guard refreshTask == nil else {
            refreshQueued = true
            return
        }
        refreshTask = Task { [weak self] in
            await self?.runRefreshes()
        }
    }

    /// Waits for a refresh already running (an import's save waits so that
    /// none holds the match state it deletes, #180).
    func waitForRunningRefresh() async {
        await refreshTask?.value
    }

    /// An import saved (#180 design D10): the next count is shown as a first
    /// count ("—", "Finding your walks…"), never as the stale one.
    func importDidSave() {
        for id in regionCounts.keys { regionCounts[id]?.hasCounted = false }
        regionHistories = [:]
        regionDrivenHistories = [:]
        walksHistoryFailed = false
        hasHistory = storedPointCount() > 0
    }

    private func runRefreshes() async {
        repeat {
            refreshQueued = false
            await refreshOnce()
        } while refreshQueued
        refreshTask = nil
    }

    /// One pass, read for the active region and every region already
    /// loaded (#249 eng A4). Each outcome lands on its own region's counts:
    /// a first count in one region never blanks another (design DS4.3).
    private func refreshOnce() async {
        let generation = matcher.generation
        let shown = region.id
        if regionCounts[shown]?.state != .unavailable { regionCounts[shown, default: RegionCount()].state = .counting }
        var outcomes = await matcher.catchUp(showing: shown)
        if case .failed = outcomes[shown], regionCounts[shown]?.hasCounted != true,
           matcher.generation == generation { // one retry (#113)
            try? await Task.sleep(for: firstCountRetryDelay)
            if matcher.generation == generation { outcomes = await matcher.catchUp(showing: shown) }
        }
        await collectAreaMasks()
        let milestones = await milestonesAfterPass()
        // A Clear History that landed meanwhile owns the state now.
        guard matcher.generation == generation else {
            regionCounts[shown]?.passDropped()
            return
        }
        for (id, outcome) in outcomes { land(outcome, on: id) }
        if let milestones { land(milestones) }
        if outcomes[shown] == nil { regionCounts[shown]?.passDropped() }
        // The region changed during the pass and its count is not in it.
        if outcomes[region.id] == nil { refreshQueued = true }
        await readWalksHistoryAfterPass() // Your Walks, Rewind (#220)
    }

    private func storedPointCount() -> Int {
        (try? modelContext.fetchCount(FetchDescriptor<WalkedPoint>())) ?? 0
    }

    /// The recorder saved a fix. In the background that is all (eng R2); in
    /// the foreground it also queues a match pass, so the overlay and the
    /// cards update while walking.
    private func pointsSaved() {
        hasHistory = true
        if let fix = recorder.lastSavedCoordinate { locationFixDidArrive(fix) } // #249 active region
        if isSceneActive { scheduleRefresh() }
    }
}

extension StreetsWalkedViewModel {
    /// One window's identity for `sceneActivityChanged` (eng R5).
    struct SceneToken: Hashable {
        let id: UUID
        /// The single-scene default (tests, previews).
        static let main = SceneToken(id: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)))

        static func make() -> SceneToken { SceneToken(id: UUID()) }
    }
}
