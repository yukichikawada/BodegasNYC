import Foundation

/// What the Your Blocks sheet shows (#108 PR 2, design D7, D8, D6), as a
/// pure function of the view model's state, so the precedence and the
/// Motion row are unit-tested without a view.
struct YourBlocksContent: Equatable {
    /// Design D8, in precedence order: failure > counting > zero.
    enum Phase: Equatable {
        /// The street data did not load (eng R5).
        case unavailable
        /// The first count failed twice and no counts exist (#113 item 5).
        case countFailed
        /// The first count since launch is running and no counts exist yet:
        /// values show "—", and "Counting your blocks…" after 0.5s.
        case counting
        /// Counted, and no block is walked anywhere.
        case zero
        case counted
    }

    /// The Motion & Fitness row (design D6, eng R6).
    enum MotionRow: Equatable {
        case hidden
        /// Recording, never asked: the row asks.
        case allowAccess
        /// Recording, denied: the row opens Settings.
        case openSettings
    }

    /// One row: the whole region (`area == nil`) or one area. `walked` and
    /// `total` are nil while counting.
    struct Row: Equatable, Identifiable {
        var area: Area?
        var region: Region
        /// The blocks counted: walked, or in a region with driving walked or
        /// driven, counted once (#251 DS3.2).
        var walked: Int?
        var total: Int?
        /// "212 walked · 1,904 driven" under the count, in a region with
        /// driving once counted (#251 DS3.2); `nil` otherwise.
        var modes: ModeLine?

        var id: Int { Int(area?.code ?? 0) }

        /// "yourBlocks.row.<code>" in New York City, as before regions;
        /// "yourBlocks.row.<region>.<code>" in any other (#249).
        var accessibilityIdentifier: String {
            region.id == RegionCatalog.legacyRegionID ? "yourBlocks.row.\(id)" : "yourBlocks.row.\(region.id).\(id)"
        }

        var name: String { AppCopy.YourBlocks.place(area, in: region) }

        /// "4.4%", "<0.1%", "10%", or "—" while counting (#213 format).
        var percentText: String {
            guard let walked, let total else { return AppCopy.countingPlaceholder }
            return AppCopy.percentText(AreaProgress.percent(walked: walked, total: total))
        }

        var accessibilityLabel: String {
            AppCopy.yourBlocksRowLabel(area, in: region, walked: walked, total: total, modes: modes).text
        }
    }

    /// A row's second line in a region with driving (#251 DS3.2).
    struct ModeLine: Equatable {
        var walked: Int
        var driven: Int
    }

    /// The active region's phase, total and areas (`regions`' first unless
    /// outside every region).
    var phase: Phase
    var citywide: Row
    /// In the region's area order (`Region.areas`).
    var areas: [Row]
    /// What the sheet lists, one section each (#249 design DS4.2): the
    /// active region first, even at zero, then every other region with
    /// walked blocks. Outside every region (DS3) the active region is listed
    /// only when it has walked blocks.
    var regions: [YourBlocksRegion]
    /// "Blocks aren't counted here yet. Your walks are still saved." opens
    /// the sheet (design DS3).
    var isOutside: Bool
    /// Inside a driving region's rectangle but off its streets (#251
    /// DS3.7): "Blocks aren't counted here yet. Your history is still
    /// saved." opens the sheet, the region still listed.
    var isOffStreet: Bool
    var motionRow: MotionRow
    /// "Drives aren't counted without Motion & Fitness." in the Motion row
    /// (#251 DS3.6): the active region drives and the row shows.
    var showsDrivesNeedMotion: Bool
    /// What pauses recording, if anything (#123 design DS3); the status
    /// section reads it (`status`), and it drops the zero line.
    var pausedProblem: RecorderProblem?
    var isMotionDenied: Bool
    var status: YourBlocksStatus

    /// "Walk somewhere. This fills in on its own." under a zero count, but
    /// not while paused (DS3), nor outside every region (#249 DS3): walking
    /// would not fill anything in.
    var showsZeroLine: Bool { phase == .zero && pausedProblem == nil && !isOutside && !isOffStreet }

    /// The active region's voice, for its zero line and footer (#251 DS2).
    var voice: RegionVoice

    /// Whether a listed region drives: the footer adds "A block walked and
    /// driven counts once." (#251 DS3.2).
    var listsDriving: Bool { regions.contains { $0.region.hasDriving } }

    init(
        countState: StreetsWalkedViewModel.CountState,
        hasCounted: Bool,
        region: Region,
        progress: [AreaProgress],
        isRecording: Bool,
        pausedProblem: RecorderProblem? = nil,
        motion: MotionAuthorization,
        otherRegions: [YourBlocksRegion] = [],
        isOutside: Bool = false,
        modeCounts: [AreaModeCounts] = [],
        routes: [RouteProgress] = [],
        isOffStreet: Bool = false
    ) {
        let active = YourBlocksRegion(
            region: region,
            countState: countState,
            hasCounted: hasCounted,
            progress: progress,
            modeCounts: modeCounts,
            routes: routes
        )
        phase = active.phase
        areas = active.areas
        citywide = active.citywide
        let listsActive = !isOutside || progress.contains { $0.walked > 0 }
            || (region.hasDriving && modeCounts.contains { $0.either > 0 })
        regions = (listsActive ? [active] : []) + otherRegions
        self.isOutside = isOutside
        self.isOffStreet = isOffStreet && !isOutside
        voice = region.voice
        motionRow = Self.motionRow(authorization: motion, isRecording: isRecording)
        showsDrivesNeedMotion = region.hasDriving && motionRow != .hidden
        self.pausedProblem = pausedProblem
        isMotionDenied = motion == .denied
        status = YourBlocksStatus.from(isRecording: isRecording, pausedProblem: pausedProblem)
    }

    /// Failure first (the street data, then a first count that failed),
    /// then a first count with nothing to show yet, then zero. A recount
    /// after a count keeps the last counts (design D8), so it is `.zero` or
    /// `.counted`, never `.counting`.
    static func phase(
        countState: StreetsWalkedViewModel.CountState,
        hasCounted: Bool,
        progress: [AreaProgress]
    ) -> Phase {
        if countState == .unavailable { return .unavailable }
        if countState == .failed, !hasCounted { return .countFailed }
        guard hasCounted, !progress.isEmpty else { return .counting }
        return progress.allSatisfy { $0.walked == 0 } ? .zero : .counted
    }

    /// Asks only someone already recording who was never asked; after a
    /// denial it becomes Open Settings; authorized or unsupported hides it.
    static func motionRow(authorization: MotionAuthorization, isRecording: Bool) -> MotionRow {
        guard isRecording else { return .hidden }
        switch authorization {
        case .notDetermined: return .allowAccess
        case .denied: return .openSettings
        case .authorized, .unavailable: return .hidden
        }
    }
}

/// One region's section of Your Blocks (#249 design DS4.1 to DS4.3): its own
/// phase, so a first count in one region shows "—" while another's numbers
/// stay, and a failure in one does not blank the other. A region with one
/// counted area (Lancaster) is its total row only; New York City adds its
/// boroughs. Areas with no mode are not listed (`Region.countedAreas`).
struct YourBlocksRegion: Equatable, Identifiable {
    var region: Region
    var phase: YourBlocksContent.Phase
    var citywide: YourBlocksContent.Row
    /// In the region's area order: its listed areas (`Region.listedAreas`),
    /// none for a region with one counted area.
    var areas: [YourBlocksContent.Row]
    /// The Freeways section (#251 DS3.1): a driving region's routes once
    /// counted, driven first, each group by number; empty otherwise.
    var freeways: [YourBlocksFreeway] = []

    var id: Int { region.id }

    /// - Parameters:
    ///   - progress: walked blocks per counted area.
    ///   - modeCounts: per counted area, walked, driven and either (#251);
    ///     a region with driving counts and lists by them once they are in.
    ///   - routes: per freeway route, metres driven (#251 DS3.1).
    init(
        region: Region,
        countState: StreetsWalkedViewModel.CountState,
        hasCounted: Bool,
        progress: [AreaProgress],
        modeCounts: [AreaModeCounts] = [],
        routes: [RouteProgress] = []
    ) {
        self.region = region
        let drives = region.hasDriving && modeCounts.count == progress.count
        let counted = drives
            ? modeCounts.map { AreaProgress(area: $0.area, walked: $0.either, total: $0.total) }
            : progress
        let phase = YourBlocksContent.phase(countState: countState, hasCounted: hasCounted, progress: counted)
        self.phase = phase
        let byArea = Dictionary(counted.map { ($0.area, $0) }, uniquingKeysWith: { first, _ in first })
        let modesByArea = Dictionary(modeCounts.map { ($0.area, $0) }, uniquingKeysWith: { first, _ in first })
        let showsValues = phase == .zero || phase == .counted
        func modeLine(_ counts: [AreaModeCounts]) -> YourBlocksContent.ModeLine? {
            guard drives, showsValues else { return nil }
            return YourBlocksContent.ModeLine(
                walked: counts.reduce(0) { $0 + $1.walked }, driven: counts.reduce(0) { $0 + $1.driven }
            )
        }
        areas = region.listedAreas.map { area in
            let entry = showsValues ? byArea[area] : nil
            return YourBlocksContent.Row(
                area: area,
                region: region,
                walked: entry?.walked,
                total: entry?.total,
                modes: modeLine(modesByArea[area].map { [$0] } ?? [])
            )
        }
        citywide = showsValues
            ? YourBlocksContent.Row(
                area: nil,
                region: region,
                walked: counted.reduce(0) { $0 + $1.walked },
                total: counted.reduce(0) { $0 + $1.total },
                modes: modeLine(modeCounts)
            )
            : YourBlocksContent.Row(area: nil, region: region)
        if drives, showsValues {
            freeways = RouteProgress.ordered(routes).map { YourBlocksFreeway($0, voice: region.voice) }
        }
    }
}

/// One Freeways row (#251 design DS3.1): "the 405" over "31 of 96 miles",
/// the percent trailing, both directions in each figure ("Each direction
/// counts."). Miles are driven tenths (`RouteProgress.drivenTenthMeters`).
struct YourBlocksFreeway: Equatable, Identifiable {
    var routeID: UInt16
    var drivenMeters: Double
    var totalMeters: Double
    /// The region's voice names the route: "the 405", or "280" in the Bay
    /// Area (#252 design DS2).
    var voice: RegionVoice = .southernCalifornia

    init(_ route: RouteProgress, voice: RegionVoice = .southernCalifornia) {
        routeID = route.routeID
        drivenMeters = route.drivenTenthMeters
        totalMeters = route.totalMeters
        self.voice = voice
    }

    init(routeID: UInt16, drivenMeters: Double, totalMeters: Double, voice: RegionVoice = .southernCalifornia) {
        self.routeID = routeID
        self.drivenMeters = drivenMeters
        self.totalMeters = totalMeters
        self.voice = voice
    }

    var id: UInt16 { routeID }
    var accessibilityIdentifier: String { "yourBlocks.freeway.\(routeID)" }
    var name: String { AppCopy.freewayName(routeID, in: voice) }
    var milesText: String { AppCopy.freewayMiles(drivenMeters: drivenMeters, totalMeters: totalMeters) }

    /// Whole metres, so the percent keeps the app's integer rules.
    var percent: AreaProgress.Percent {
        AreaProgress.percent(walked: Int(drivenMeters.rounded(.down)), total: Int(totalMeters.rounded()))
    }

    var percentText: String { AppCopy.percentText(percent) }

    /// "the 405, 31 of 96 miles, 32 percent"; "280, ..." in the Bay Area.
    var accessibilityLabel: String {
        AppCopy.freewayRowLabel(routeID, drivenMeters: drivenMeters, totalMeters: totalMeters, in: voice)
    }
}

/// The status section at the bottom of the sheet, in every phase (#213
/// design review, "Your Blocks status row"): one `.body` `.primary`
/// line and, under it, the one action that changes it.
struct YourBlocksStatus: Equatable {
    enum Line: Equatable {
        /// "Recording is on."
        case recording
        /// "Recording is off. Your blocks stay."
        case off
        /// "Recording is paused. Your blocks stay."
        case paused
    }

    enum Action: Equatable {
        case stopRecording
        /// Closes the sheet, then runs the Settings menu's Start Recording.
        case startRecording
        /// Paused for something Settings can fix.
        case openSettings
    }

    var line: Line
    /// `nil` while paused for something Settings cannot fix (restricted).
    var action: Action?

    static func from(isRecording: Bool, pausedProblem: RecorderProblem?) -> YourBlocksStatus {
        if let pausedProblem {
            return YourBlocksStatus(line: .paused, action: pausedProblem.opensSettings ? .openSettings : nil)
        }
        return isRecording
            ? YourBlocksStatus(line: .recording, action: .stopRecording)
            : YourBlocksStatus(line: .off, action: .startRecording)
    }
}
