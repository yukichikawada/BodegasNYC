import SwiftData
import UIKit

/// Owns Streets Walked's process-lifetime pieces (#123): the store, the one
/// `WalkRecorder`, the one `BlockMatchingActor` (#280 eng E6) and the one
/// `StreetsWalkedViewModel`. Recording resumes in `didFinishLaunching`, which
/// also runs on a background relaunch with no UI scene, so the location
/// sessions are re-taken before it returns.
///
/// The view model is built lazily on the first UI request (`RootView`), never
/// at a background launch, and shared by every window (eng R5); it borrows the
/// matcher, so there is one writer of the walked masks whoever asks for a
/// pass. A `nil` store leaves all of them `nil`: a corrupt local store must
/// not take down the bodega-finding core.
///
/// Also owns the one `Telemetry` (#147), built first in `didFinishLaunching`
/// so a crash during a background relaunch is captured too.
final class AppDelegate: NSObject, UIApplicationDelegate {
    /// The no-op until `didFinishLaunching` replaces it (previews never run it).
    private(set) var telemetry = Telemetry(sinks: [])
    private(set) var streetsWalkedContainer: ModelContainer?
    private(set) var walkRecorder: WalkRecorder?
    /// The process's one matcher (#280 eng E6), with its milestones. Building
    /// it reads nothing: each street file loads when a pass first needs it.
    private(set) var blockMatcher: BlockMatchingActor?
    /// Milestone notifications (#280 PR 4): set up with the recorder, before
    /// `didFinishLaunching` returns, so a tap that launched the app is heard.
    private(set) var milestoneNotifications: MilestoneNotifications?
    private(set) var milestoneBackgroundPass: MilestoneBackgroundPass?
    /// Motion & Fitness, for the matcher and the view model's one-time ask.
    private let motion = AppDelegate.makeMotionProvider()
    /// The app's one walk history transfer (#180 eng A4), beside the recorder.
    private(set) var walkHistoryTransfer: WalkHistoryTransfer?
    /// Authorization status, accuracy and Location Services (eng C2).
    private let accessReader = LocationAccessReader()
    private var streetsWalkedViewModel: StreetsWalkedViewModel?
    /// Every opened walk link (#177 PR 2). Independent of the Streets Walked
    /// store: a shared walk opens even when that container failed.
    private(set) lazy var sharedWalkInbox = SharedWalkInbox { [weak self] in self?.telemetry.capture($0) }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        telemetry = Telemetry.live()
        #if DEBUG
        UITestFixtures.openLaunchURL(in: sharedWalkInbox)
        UITestFixtures.openImportFixture(in: sharedWalkInbox)
        #endif
        // Walk history files left in the Inbox by an earlier run (#180 eng
        // A5). A file being delivered now is younger than the grace, and a
        // file already waiting is never swept.
        let waiting = Set([sharedWalkInbox.pendingHistoryFile?.url].compactMap(\.self))
        Task.detached { WalkHistoryTransfer.sweepInbox(keeping: waiting) }
        // Recap videos a completed share left behind (#221 eng E11).
        Task.detached { WalkRecapVideoFiles.sweep() }
        setUpStreetsWalked(
            container: Self.makeStreetsWalkedContainer(telemetry: telemetry),
            backend: Self.makeWalkLocationBackend(),
            notificationCenter: Self.makeNotificationCenter(),
            isBackgroundLaunch: application.applicationState == .background
        )
        return true
    }

    /// Builds the recorder over `container` and resumes it, synchronously.
    /// Split out of `didFinishLaunching` so a test can run it over an
    /// in-memory store, a scripted backend and a scripted notification centre.
    func setUpStreetsWalked(
        container: ModelContainer?,
        backend: any WalkLocationBackend = LiveWalkLocationBackend(),
        access: (@MainActor () -> LocationAccess)? = nil,
        notificationCenter: any MilestoneNotificationCenter = LiveMilestoneNotificationCenter(),
        userDefaults: UserDefaults = .standard,
        isInBackground: @escaping () -> Bool = { UIApplication.shared.applicationState == .background },
        appNotifications: NotificationCenter = .default,
        isBackgroundLaunch: Bool
    ) {
        // Walked blocks and the match state (#108) live beside the raw fixes,
        // so one `save()` can move masks and `isMatched` flips together.
        guard let container else { return }
        streetsWalkedContainer = container
        let accessReader = accessReader
        let recorder = WalkRecorder(
            modelContainer: container,
            userDefaults: userDefaults,
            access: access ?? { accessReader.access },
            backend: backend,
            journal: RecorderJournal.live(besideStoreOf: container, userDefaults: userDefaults)
        )
        walkRecorder = recorder
        startJournal(of: recorder, appNotifications: appNotifications)
        let telemetry = telemetry
        let milestones = MilestoneEngine.live(besideStoreOf: container, telemetry: telemetry)
        #if DEBUG
        UITestFixtures.seedMilestones(at: milestones.ledger.url)
        UITestFixtures.reseedMilestonesOnReturn(in: milestones.ledger)
        #endif
        let matcher = BlockMatchingActor(container: container, activityProvider: motion, milestones: milestones)
        blockMatcher = matcher
        let notifications = MilestoneNotifications(
            center: notificationCenter, ledger: milestones.ledger, userDefaults: userDefaults
        )
        milestoneNotifications = notifications
        let backgroundPass = MilestoneBackgroundPass(
            matcher: matcher, recorder: recorder, notifications: notifications, motion: motion,
            userDefaults: userDefaults, isInBackground: isInBackground
        )
        milestoneBackgroundPass = backgroundPass
        recorder.onPointsSavedForBackgroundPass = { [weak backgroundPass] in backgroundPass?.fixSaved() }
        recorder.onSaveError = { telemetry.record($0, context: "walk_recorder.save") }
        // A change re-reads the problems only; sessions move at activation.
        accessReader.onChange = { [weak recorder] in recorder?.accessDidChange() }
        recorder.resumeIfPreviouslyEnabled(isBackgroundLaunch: isBackgroundLaunch)
        let transfer = WalkHistoryTransfer(container: container)
        walkHistoryTransfer = transfer
        // Export files a finished share left behind (eng A6).
        Task { await transfer.sweepExports() }
    }

    /// The shared view model, built on the first call. `RootView`'s Retry
    /// gets the same instance back, so it never builds a second matcher.
    func streetsWalkedViewModel(locationPermissionClient: LocationPermissionClient) -> StreetsWalkedViewModel? {
        if let streetsWalkedViewModel { return streetsWalkedViewModel }
        guard let streetsWalkedContainer, let walkRecorder, let blockMatcher else { return nil }
        let viewModel = StreetsWalkedViewModel(
            locationPermissionClient: locationPermissionClient,
            modelContainer: streetsWalkedContainer,
            recorder: walkRecorder,
            motion: motion,
            matcher: blockMatcher,
            telemetry: telemetry,
            historyTransfer: walkHistoryTransfer,
            notifications: milestoneNotifications
        )
        streetsWalkedViewModel = viewModel
        return viewModel
    }

    /// CoreMotion, except under `-UITestMotionDenied` (#251 DS3.6), where
    /// Motion & Fitness reads denied.
    private static func makeMotionProvider() -> any MotionActivityProviding {
        #if DEBUG
        if UITestFixtures.deniesMotion { return UITestDeniedMotionProvider() }
        #endif
        return CoreMotionActivityProvider()
    }

    /// The system's, except under `-UITestFixtures` (#280 PR 4), where nothing
    /// may raise its prompt.
    private static func makeNotificationCenter() -> any MilestoneNotificationCenter {
        #if DEBUG
        if UITestFixtures.isEnabled { return FixtureMilestoneNotificationCenter() }
        #endif
        return LiveMilestoneNotificationCenter()
    }

    /// The live backend, except under `-UITestLocationAlways` (#213 PR 3),
    /// where the recorder runs on one that delivers nothing.
    private static func makeWalkLocationBackend() -> any WalkLocationBackend {
        #if DEBUG
        if UITestFixtures.grantsLocationAlways { return SilentWalkLocationBackend() }
        #endif
        return LiveWalkLocationBackend()
    }

    /// The on-disk store, except in a DEBUG build launched with
    /// `-UITestFixtures -UITestWalkedBlocks` (or `-UITestWalkedDays`), where
    /// it is an in-memory store holding the fixture walk (#108 PR 2), or with
    /// `-UITestImportFixture`, an empty in-memory one (#180 PR 2).
    private static func makeStreetsWalkedContainer(telemetry: Telemetry) -> ModelContainer? {
        #if DEBUG
        if UITestFixtures.seedsWalkedBlocks || UITestFixtures.seedsWalkedDays || UITestFixtures.importsFixtureFile
            || UITestFixtures.seedsRegionStore {
            return UITestFixtures.makeWalkedBlocksContainer()
        }
        #endif
        return openStreetsWalkedContainer(telemetry: telemetry) {
            try ModelContainer(for: Schema(StreetsWalkedSchema.models))
        }
    }

    /// The store `open` returns, or `nil` when it throws (#249 E1): Streets
    /// Walked then degrades as it always has, and the failure goes to the
    /// sinks as a sanitized report (type and code only, no user data,
    /// #147), not dropped by `try?`.
    static func openStreetsWalkedContainer(
        telemetry: Telemetry,
        open: () throws -> ModelContainer
    ) -> ModelContainer? {
        do {
            return try open()
        } catch {
            telemetry.record(error, context: "streets_walked.container")
            return nil
        }
    }
}
