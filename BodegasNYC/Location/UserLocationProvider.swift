import CoreLocation
import Foundation
import Observation

/// One location fix as the distance code needs it (#68, eng D10): where,
/// how sure, and when.
nonisolated struct UserFix: Hashable, Sendable {
    var coordinate: Coordinate
    /// Metres, as `CLLocation.horizontalAccuracy` reports it; negative means
    /// the fix is invalid.
    var horizontalAccuracy: Double
    var timestamp: Date
}

/// The user's position for the Filters sheet's result rows and the detail
/// header's distances (#68, eng D6; #213). Reads a fix only when location is already authorized and
/// never prompts: the map's Locate Me stays the one way in (PRD §4.2).
///
/// `BrowseView` owns it and calls `refresh()` whenever the Filters sheet
/// opens, the navigation path changes, authorization changes, or the app
/// returns to the foreground with the sheet or a detail on screen. A fresh fix
/// on those events is the contract, not continuous tracking, and expiry is
/// evaluated only inside `refresh()`, never by a timer (rows that blank
/// mid-read are worse; design review mechanics).
///
/// No permission, a coarse fix, an expired fix and Precise Location off are
/// all silent: `usableFix` is `nil` and the views show no distance, no error.
@MainActor
@Observable
final class UserLocationProvider {
    /// Coarser fixes are never stored or published (eng D10): with Precise
    /// Location off the fix is kilometres wide, and a block count from it
    /// would be fiction.
    nonisolated static let maxAccuracyMeters: Double = 100
    /// A kept fix is dropped once it is older than this when a refresh fails
    /// to get a new one (eng D11).
    nonisolated static let maxFixAge: TimeInterval = 10 * 60

    /// The last fresh, precise fix received.
    private(set) var latestFix: UserFix?

    /// `latestFix` when its accuracy is good enough to measure blocks from
    /// (`0 <= horizontalAccuracy <= maxAccuracyMeters`), else `nil`. What the
    /// views read: its accuracy also gates "Around the corner" (design D3).
    var usableFix: UserFix? {
        guard let latestFix, Self.isPrecise(latestFix.horizontalAccuracy) else { return nil }
        return latestFix
    }

    /// The published coordinate (eng D6): `usableFix`'s, or `nil`.
    var coordinate: Coordinate? { usableFix?.coordinate }

    /// Whether location is authorized right now.
    var isAuthorized: Bool { checkAuthorized() }

    /// Whether a usable fix is plausible: authorized with full accuracy. The
    /// rows and the header reserve the distance slot only then (design D2, as
    /// refined in review): with Precise Location off every fix is coarse, so
    /// they render exactly as unauthorized instead of keeping a blank line.
    var reservesDistanceSlot: Bool { checkAuthorized() && checkFullAccuracy() }

    @ObservationIgnored private let checkAuthorized: @MainActor () -> Bool
    @ObservationIgnored private let checkFullAccuracy: @MainActor () -> Bool
    @ObservationIgnored private let requestFix: @MainActor () async -> CLLocation?
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private let lastKnownFix: @MainActor () -> CLLocation?
    /// `immediateFix` always answers `nil`: every Locate Me waits for a new
    /// fix (the DEBUG fix delay, #246).
    @ObservationIgnored private let waitsForEveryFix: Bool
    /// The refresh started by `requestRefresh()`, while it runs.
    @ObservationIgnored private var refreshTask: Task<Void, Never>?

    /// - Parameters:
    ///   - lastKnownFix: CoreLocation's last known location, read without a
    ///     round trip (#246); `nil` in tests that do not exercise it.
    ///   - waitsForEveryFix: `immediateFix` never answers (#246, DEBUG).
    init(
        isAuthorized: @escaping @MainActor () -> Bool,
        isFullAccuracy: @escaping @MainActor () -> Bool = { true },
        requestFix: @escaping @MainActor () async -> CLLocation?,
        lastKnownFix: @escaping @MainActor () -> CLLocation? = { nil },
        waitsForEveryFix: Bool = false,
        now: @escaping @MainActor () -> Date = { Date() }
    ) {
        checkAuthorized = isAuthorized
        checkFullAccuracy = isFullAccuracy
        self.requestFix = requestFix
        self.lastKnownFix = lastKnownFix
        self.waitsForEveryFix = waitsForEveryFix
        self.now = now
    }

    /// Production wiring: authorization, accuracy, the one-shot fix and the
    /// last known location all come from the app's single
    /// `LocationPermissionClient`. Reading its observable properties through
    /// these closures keeps SwiftUI tracking them.
    convenience init(client: LocationPermissionClient) {
        #if DEBUG
        let fixDelay = Self.debugFixDelay
        #else
        let fixDelay: Double? = nil
        #endif
        self.init(
            isAuthorized: {
                LocationPermissionClient.canRequestCurrentLocation(authorizationStatus: client.authorizationStatus)
            },
            isFullAccuracy: { client.accuracyAuthorization == .fullAccuracy },
            requestFix: {
                if let fixDelay { try? await Task.sleep(for: .seconds(fixDelay)) }
                return Self.debugAdjusted(await client.requestCurrentFix())
            },
            lastKnownFix: { Self.debugAdjusted(client.lastKnownLocation) },
            waitsForEveryFix: fixDelay != nil
        )
    }

    /// `fix` with the DEBUG accuracy override applied, if one is set.
    private static func debugAdjusted(_ fix: CLLocation?) -> CLLocation? {
        #if DEBUG
        if let accuracy = debugAccuracyOverride, let fix {
            return location(fix, accuracy: accuracy)
        }
        #endif
        return fix
    }

    #if DEBUG
    /// `-UITestLocationFixDelay <seconds>` (DEBUG only, #246): every fix the
    /// app requests arrives this much later, the way a phone's
    /// `requestLocation()` takes seconds where the simulator answers at once.
    /// It also turns `immediateFix` off (`waitsForEveryFix`), so every Locate
    /// Me takes the slow path: no kept fix and no last known location lands
    /// at once, otherwise a test's first landing would leave a fresh kept fix
    /// and the next tap would never wait.
    static let debugFixDelayArgument = "UITestLocationFixDelay"
    static var debugFixDelay: Double? {
        guard UserDefaults.standard.object(forKey: debugFixDelayArgument) != nil else { return nil }
        return UserDefaults.standard.double(forKey: debugFixDelayArgument)
    }

    /// `-UITestLocationAccuracy <metres>` (DEBUG only): every fix the app
    /// receives reports this accuracy, so Locate Me's coarse-fix path (1500)
    /// and invalid-fix path (-1) can be driven on the simulator, whose
    /// `simctl location set` fixes are always precise (#156 DS9).
    static let debugAccuracyOverrideArgument = "UITestLocationAccuracy"
    static var debugAccuracyOverride: Double? {
        guard UserDefaults.standard.object(forKey: debugAccuracyOverrideArgument) != nil else { return nil }
        return UserDefaults.standard.double(forKey: debugAccuracyOverrideArgument)
    }

    private static func location(_ fix: CLLocation, accuracy: Double) -> CLLocation {
        CLLocation(
            coordinate: fix.coordinate,
            altitude: fix.altitude,
            horizontalAccuracy: accuracy,
            verticalAccuracy: fix.verticalAccuracy,
            timestamp: fix.timestamp
        )
    }
    #endif

    /// What the view triggers call: starts `refresh()` unless one is already
    /// in flight, in which case it does nothing (the running one is at most
    /// the fix timeout old and would return the same fix).
    func requestRefresh() {
        guard refreshTask == nil else { return }
        refreshTask = Task {
            await refresh()
            refreshTask = nil
        }
    }

    /// The fix Locate Me can land on without waiting (#246): the kept fix
    /// when `accepts` takes it (with the provider's clock), else
    /// CoreLocation's last known location when `accepts` takes it, which is
    /// then kept as `latestFix`. Locate Me's rule (design D1: precise, at
    /// most 60 s old) is stricter than this provider's storage rule, which
    /// is checked as well, so an old cached fix is never adopted (eng R3).
    /// `nil` when neither passes, when unauthorized, and always under
    /// `waitsForEveryFix`.
    func immediateFix(accepting accepts: (UserFix, Date) -> Bool) -> UserFix? {
        guard !waitsForEveryFix else { return nil }
        let date = now()
        if let latestFix, accepts(latestFix, date) { return latestFix }
        guard checkAuthorized(), let location = lastKnownFix() else { return nil }
        let fix = UserFix(
            coordinate: Coordinate(location.coordinate),
            horizontalAccuracy: location.horizontalAccuracy,
            timestamp: location.timestamp
        )
        guard Self.isPrecise(fix.horizontalAccuracy),
              date.timeIntervalSince(fix.timestamp) <= Self.maxFixAge,
              accepts(fix, date)
        else { return nil }
        latestFix = fix
        return fix
    }

    /// Fetches one fix. Unauthorized before or after the await clears the fix
    /// and discards any result (a revocation must not be undone by a fix that
    /// was already in flight). Only a fresh (at most `maxFixAge` old) and
    /// precise fix is stored: a failed or timed-out fetch, CoreLocation's
    /// stale cached fix, or a coarse fix all keep the previous fix while it is
    /// at most `maxFixAge` old, so one bad fix does not blank or degrade every
    /// distance on screen. Overlapping direct calls are safe: each writes when
    /// it completes, and the last to complete wins.
    func refresh() async {
        guard checkAuthorized() else {
            latestFix = nil
            return
        }
        let location = await requestFix()
        guard checkAuthorized() else {
            latestFix = nil
            return
        }
        if let location,
           now().timeIntervalSince(location.timestamp) <= Self.maxFixAge,
           Self.isPrecise(location.horizontalAccuracy) {
            latestFix = UserFix(
                coordinate: Coordinate(location.coordinate),
                horizontalAccuracy: location.horizontalAccuracy,
                timestamp: location.timestamp
            )
        } else if let kept = latestFix, now().timeIntervalSince(kept.timestamp) > Self.maxFixAge {
            latestFix = nil
        }
    }

    nonisolated static func isPrecise(_ horizontalAccuracy: Double) -> Bool {
        horizontalAccuracy >= 0 && horizontalAccuracy <= maxAccuracyMeters
    }
}
