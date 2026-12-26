import AuthenticationServices
import Auth
import Foundation
import Observation
import OSLog
import PostgREST
import Synchronization

/// The consent flag the SDKs' own callbacks read (Sentry's `beforeSend`
/// runs on its queue). A `Mutex<Bool>` behind a class, so it can be shared
/// with those callbacks under Swift 6; only `Telemetry.setEnabled(_:)`
/// writes it (eng E3).
nonisolated final class TelemetryConsent: Sendable {
    private let flag: Mutex<Bool>

    init(_ isEnabled: Bool) {
        flag = Mutex(isEnabled)
    }

    var isEnabled: Bool { flag.withLock { $0 } }

    fileprivate func set(_ isEnabled: Bool) {
        flag.withLock { $0 = isEnabled }
    }
}

/// The app's one telemetry owner (#147, eng E1): the "Share Usage and
/// Diagnostics" setting, the consent flag, the off/on sequence, identity
/// bookkeeping and the DEBUG gate. Built first in
/// `AppDelegate.didFinishLaunching`; views and view models only ever call
/// `capture`, `record`, `identify`, `reset` and `setEnabled`.
///
/// `Telemetry(sinks: [])` is the no-op: it still persists the setting, so
/// the menu toggle works in DEBUG and in UI tests, but sends nothing.
@MainActor
@Observable
final class Telemetry {
    nonisolated static let isEnabledKey = "telemetry.isEnabled"

    /// The setting, per device; on when never set (D3, design DS7).
    private(set) var isEnabled: Bool
    /// Tracked whether or not sharing is on (eng E2), so turning it back on
    /// re-identifies the right user and a sign-out while off still resets.
    @ObservationIgnored private(set) var currentUserID: UUID?
    @ObservationIgnored let consent: TelemetryConsent
    @ObservationIgnored private let sinks: [any TelemetrySink]
    @ObservationIgnored private let userDefaults: UserDefaults

    nonisolated static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "BodegasNYC",
        category: "Telemetry"
    )

    /// Starts each sink when the stored setting is on, stops it otherwise,
    /// so the SDKs' own persisted state can never disagree with the setting.
    init(sinks: [any TelemetrySink], userDefaults: UserDefaults = .standard, consent: TelemetryConsent? = nil) {
        let isEnabled = Self.storedIsEnabled(in: userDefaults)
        let consent = consent ?? TelemetryConsent(isEnabled)
        consent.set(isEnabled)
        self.isEnabled = isEnabled
        self.consent = consent
        self.sinks = sinks
        self.userDefaults = userDefaults
        for sink in sinks {
            if isEnabled { sink.start() } else { sink.stop() }
        }
    }

    nonisolated static func storedIsEnabled(in userDefaults: UserDefaults) -> Bool {
        userDefaults.object(forKey: isEnabledKey) as? Bool ?? true
    }

    // MARK: Events

    func capture(_ event: TelemetryEvent) {
        guard isEnabled else { return }
        for sink in sinks { sink.capture(event) }
    }

    /// A handled error at one of the catch sites (D4). Cancellations and
    /// offline failures are dropped; everything else reaches the sinks as a
    /// sanitized report.
    func record(_ error: any Error, context: String) {
        guard isEnabled, let report = Self.report(for: error, context: context) else { return }
        for sink in sinks { sink.record(report) }
    }

    // MARK: Identity (eng E2)

    func identify(_ userID: UUID) {
        currentUserID = userID
        guard isEnabled else { return }
        for sink in sinks { sink.identify(userID) }
    }

    /// Forwarded even while sharing is off: both SDKs reset locally, so the
    /// next event after turning it back on is anonymous.
    func reset() {
        currentUserID = nil
        for sink in sinks { sink.reset() }
    }

    // MARK: The switch

    /// The only writer of the setting and the consent flag (eng E3). Off
    /// (design DS3): the consent flag goes false, then PostHog opts out and
    /// Sentry closes; no final event and no flush. On: the consent flag goes
    /// true, PostHog opts in, Sentry starts, and the signed-in user, if any,
    /// is identified again; nothing is captured.
    func setEnabled(_ isEnabled: Bool) {
        guard isEnabled != self.isEnabled else { return }
        userDefaults.set(isEnabled, forKey: Self.isEnabledKey)
        self.isEnabled = isEnabled
        consent.set(isEnabled)
        if isEnabled {
            for sink in sinks { sink.start() }
            if let currentUserID {
                for sink in sinks { sink.identify(currentUserID) }
            }
        } else {
            for sink in sinks { sink.stop() }
        }
    }

    // MARK: Error reports (eng E5)

    /// `nil` for a cancellation, which is the user's doing, and for a phone
    /// with no usable connection (#275): neither is a fault to fix.
    static func report(for error: any Error, context: String) -> TelemetryErrorReport? {
        guard !isCancellation(error), !isOffline(error) else { return nil }
        return TelemetryErrorReport(
            context: context,
            errorType: typeName(of: error),
            code: code(of: error)
        )
    }

    /// The Swift type, module-qualified. A `URLError` arrives bridged as an
    /// `NSError`, so it is named explicitly.
    nonisolated static func typeName(of error: any Error) -> String {
        if error is URLError { return String(reflecting: URLError.self) }
        return String(reflecting: type(of: error))
    }

    /// The error a wrapper kept from the call it caught it on (#276): the
    /// URLSession or session-refresh error inside
    /// `AccountService.Error.transport`. The filters and `code(of:)` judge
    /// it as if it had been thrown bare; the report keeps the wrapper's type.
    static func underlyingError(of error: any Error) -> (any Error)? {
        if case .transport(let underlying)? = error as? AccountService.Error { return underlying }
        return nil
    }

    static func isCancellation(_ error: any Error) -> Bool {
        if let underlying = underlyingError(of: error) { return isCancellation(underlying) }
        if error is CancellationError { return true }
        if let urlError = error as? URLError, urlError.code == .cancelled { return true }
        if let authorizationError = error as? ASAuthorizationError, authorizationError.code == .canceled { return true }
        return false
    }

    /// The `URLError` codes that mean the phone itself had no usable
    /// connection (#275). Codes that can point at the server or its setup
    /// (`timedOut`, `cannotFindHost`, `cannotConnectToHost`, ...) are not
    /// here, so they keep reporting.
    private static let offlineCodes: Set<URLError.Code> = [
        .notConnectedToInternet,
        .networkConnectionLost,
        .dataNotAllowed,
        .internationalRoamingOff,
        .callIsActive
    ]

    /// Also true for an `NSError` in `NSURLErrorDomain`, which is how
    /// URLSession hands these over: it bridges to `URLError`. And for one
    /// kept inside a wrapper (`underlyingError(of:)`, #276).
    static func isOffline(_ error: any Error) -> Bool {
        if let underlying = underlyingError(of: error) { return isOffline(underlying) }
        guard let urlError = error as? URLError else { return false }
        return offlineCodes.contains(urlError.code)
    }

    /// A machine code only: PostgREST's SQLSTATE, Auth's error code, a
    /// `URLError` code, or the delete-account function's code or status
    /// (or, for its transport failure or a refused session refresh, the kept
    /// error's code, #276 and #287).
    /// Never a message, for any error type.
    nonisolated static func code(of error: any Error) -> String? {
        switch error {
        case let error as PostgrestError: error.code
        case let error as AuthError: error.errorCode.rawValue
        case let error as URLError: String(error.code.rawValue)
        case let error as AccountService.Error:
            switch error {
            case .server(let status, let code, _): code ?? String(status)
            case .transport(let underlying): underlying.flatMap(code(of:))
            case .refreshRefused(let refusal): code(of: refusal)
            case .notSignedIn: nil
            }
        default: nil
        }
    }
}

// MARK: - The app's instance

extension Telemetry {
    /// The launch's telemetry: the plan for this build and these launch
    /// arguments, one sink per configured vendor, one log line per skipped
    /// one. In DEBUG with `-TelemetryCrashTest` (and Sentry configured), the
    /// app crashes 2 s after launch so the next launch can upload it.
    static func live(
        bundle: Bundle = .main,
        launchArguments: [String] = CommandLine.arguments,
        userDefaults: UserDefaults = .standard
    ) -> Telemetry {
        #if DEBUG
        let isDebugBuild = true
        #else
        let isDebugBuild = false
        #endif
        let plan = TelemetryPlan.make(
            config: TelemetryConfig(bundle: bundle),
            launchArguments: launchArguments,
            isDebugBuild: isDebugBuild
        )
        for notice in plan.notices {
            logger.notice("\(notice, privacy: .public)")
        }
        let consent = TelemetryConsent(storedIsEnabled(in: userDefaults))
        let release = Self.release(bundle: bundle)
        let sinks: [any TelemetrySink] = plan.vendors.map { vendor in
            switch vendor {
            case .posthog(let apiKey, let host):
                PostHogSink(apiKey: apiKey, host: host, environment: plan.environment, userDefaults: userDefaults)
            case .sentry(let dsn):
                SentrySink(dsn: dsn, environment: plan.environment, release: release, consent: consent)
            }
        }
        let telemetry = Telemetry(sinks: sinks, userDefaults: userDefaults, consent: consent)
        #if DEBUG
        let hasSentry = plan.vendors.contains { if case .sentry = $0 { true } else { false } }
        if shouldCrashForTesting(hasSentry: hasSentry, launchArguments: launchArguments, consent: consent) {
            Task {
                try? await Task.sleep(for: .seconds(2))
                // Sharing may have gone off in the 2 s; off means no crash (#151).
                guard shouldCrashForTesting(hasSentry: hasSentry, launchArguments: launchArguments, consent: consent) else {
                    logger.notice("TelemetryCrashTest skipped: sharing is off")
                    return
                }
                SentrySink.crashForTesting()
            }
        } else if launchArguments.contains(TelemetryPlan.crashTestArgument) {
            logger.notice("TelemetryCrashTest skipped: needs Sentry configured and sharing on")
        }
        #endif
        return telemetry
    }

    #if DEBUG
    /// `-TelemetryCrashTest` crashes only with Sentry configured and sharing
    /// on (#151): checked when the launch schedules it and again when it
    /// fires, so an opted-out launch stays up.
    nonisolated static func shouldCrashForTesting(
        hasSentry: Bool,
        launchArguments: [String],
        consent: TelemetryConsent
    ) -> Bool {
        hasSentry && consent.isEnabled && launchArguments.contains(TelemetryPlan.crashTestArgument)
    }
    #endif

    /// Sentry's `releaseName`: "1.0+1" (`AppVersion.sentryRelease`, #191).
    nonisolated static func release(bundle: Bundle) -> String {
        bundle.appVersion.sentryRelease
    }
}
