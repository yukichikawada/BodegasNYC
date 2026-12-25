import CoreLocation
import UIKit

/// Finds and announces milestones while the app records in the background
/// (#280 PR 4): after a saved fix, at most once every 5 minutes, one pass
/// over the new fixes, and at most one notification for what it earned.
///
/// Owned by `AppDelegate` and built with the recorder, so it runs in a
/// process iOS relaunched mid-walk, with no scene and no view model. In the
/// foreground it does nothing: the view model's passes and the map's medal
/// are there. Nor does it run until notifications are allowed, since nothing
/// else needs a pass before the next open.
final class MilestoneBackgroundPass {
    private let matcher: BlockMatchingActor
    private let recorder: WalkRecorder
    private let notifications: MilestoneNotifications
    private let motion: any MotionActivityProviding
    private let schedule: Schedule
    private let now: () -> Date
    private let isInBackground: () -> Bool
    private let holdProcess: @MainActor () -> @MainActor () -> Void
    /// The pass under way, for tests to wait on.
    private(set) var running: Task<Void, Never>?

    /// - Parameter holdProcess: keeps iOS from suspending the process, which
    ///   a location delivery woke for a moment, until the closure it returns
    ///   is called.
    init(
        matcher: BlockMatchingActor,
        recorder: WalkRecorder,
        notifications: MilestoneNotifications,
        motion: any MotionActivityProviding,
        userDefaults: UserDefaults = .standard,
        now: @escaping () -> Date = Date.init,
        isInBackground: @escaping () -> Bool = { UIApplication.shared.applicationState == .background },
        holdProcess: @escaping @MainActor () -> @MainActor () -> Void = MilestoneBackgroundPass.backgroundTask
    ) {
        self.matcher = matcher
        self.recorder = recorder
        self.notifications = notifications
        self.motion = motion
        schedule = Schedule(userDefaults: userDefaults)
        self.now = now
        self.isInBackground = isInBackground
        self.holdProcess = holdProcess
    }

    /// The recorder saved a fix.
    func fixSaved() {
        guard running == nil, recorder.isRecording, isInBackground(), schedule.takeTurn(at: now()) else { return }
        let release = holdProcess()
        running = Task {
            await run()
            running = nil
            release()
        }
    }

    private func run() async {
        guard await notifications.refreshAccess() == .allowed else { return }
        let generation = matcher.generation
        guard case .matched(let new, let snapshot) = await matcher.backgroundPass(), !new.isEmpty else { return }
        let isDriving = await isDriving()
        // Clear History since then: they are gone (owner D3).
        guard matcher.generation == generation else { return }
        await notifications.post(new, in: snapshot, isDriving: isDriving)
    }

    private func isDriving() async -> Bool {
        let time = now()
        let activity = await motion.vehicleActivity(from: time.addingTimeInterval(-Self.motionWindow), to: time)
        return Self.isDriving(speed: recorder.lastSavedSpeed, activity: activity, at: time)
    }

    /// How far back Motion & Fitness is asked: an activity counts from its
    /// start, so a long drive has to be inside.
    nonisolated static let motionWindow: TimeInterval = 60 * 60

    /// Whether the phone reports driving at `time` (design DS10): Motion &
    /// Fitness has it in a vehicle then, a stop at a light included, or its
    /// last fix was faster than anyone walks or runs. The speed alone decides
    /// without Motion & Fitness, and counts a train or a fast bike.
    nonisolated static func isDriving(speed: CLLocationSpeed?, activity: VehicleActivity, at time: Date) -> Bool {
        if let speed, speed > WalkRecorder.fastSpeedMetersPerSecond { return true }
        return activity.rides.contains { $0.kind == .automotive && $0.interval.contains(time) }
    }

    /// At most one pass in 5 minutes, over relaunches too.
    struct Schedule {
        nonisolated static let minimumInterval: TimeInterval = 5 * 60
        nonisolated static let lastPassDefaultsKey = "milestones.lastBackgroundPassAt"
        let userDefaults: UserDefaults

        /// Whether a pass may start at `time`, and if so it is the last one.
        /// A clock set back does not hold the next one up.
        func takeTurn(at time: Date) -> Bool {
            if let last = userDefaults.object(forKey: Self.lastPassDefaultsKey) as? Date,
               (0 ..< Self.minimumInterval).contains(time.timeIntervalSince(last)) { return false }
            userDefaults.set(time, forKey: Self.lastPassDefaultsKey)
            return true
        }
    }

    /// UIKit's background task, ended early if iOS asks: what a pass had not
    /// saved by then, the next one finds.
    static func backgroundTask() -> @MainActor () -> Void {
        var id = UIBackgroundTaskIdentifier.invalid
        let end: @MainActor @Sendable () -> Void = {
            guard id != .invalid else { return }
            UIApplication.shared.endBackgroundTask(id)
            id = .invalid
        }
        id = UIApplication.shared.beginBackgroundTask(withName: "milestones", expirationHandler: end)
        return end
    }
}
