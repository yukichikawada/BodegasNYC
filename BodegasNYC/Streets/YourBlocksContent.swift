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
        var walked: Int?
        var total: Int?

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
            AppCopy.yourBlocksRowLabel(area, in: region, walked: walked, total: total).text
        }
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
    var motionRow: MotionRow
    /// What pauses recording, if anything (#123 design DS3); the status
    /// section reads it (`status`), and it drops the zero line.
    var pausedProblem: RecorderProblem?
    var isMotionDenied: Bool
    var status: YourBlocksStatus

    /// "Walk somewhere. This fills in on its own." under a zero count, but
    /// not while paused (DS3), nor outside every region (#249 DS3): walking
    /// would not fill anything in.
    var showsZeroLine: Bool { phase == .zero && pausedProblem == nil && !isOutside }

    init(
        countState: StreetsWalkedViewModel.CountState,
        hasCounted: Bool,
        region: Region,
        progress: [AreaProgress],
        isRecording: Bool,
        pausedProblem: RecorderProblem? = nil,
        motion: MotionAuthorization,
        otherRegions: [YourBlocksRegion] = [],
        isOutside: Bool = false
    ) {
        let active = YourBlocksRegion(
            region: region, countState: countState, hasCounted: hasCounted, progress: progress
        )
        phase = active.phase
        areas = active.areas
        citywide = active.citywide
        let listsActive = !isOutside || progress.contains { $0.walked > 0 }
        regions = (listsActive ? [active] : []) + otherRegions
        self.isOutside = isOutside
        motionRow = Self.motionRow(authorization: motion, isRecording: isRecording)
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
    /// In the region's area order; empty for a region with one counted area.
    var areas: [YourBlocksContent.Row]

    var id: Int { region.id }

    init(
        region: Region,
        countState: StreetsWalkedViewModel.CountState,
        hasCounted: Bool,
        progress: [AreaProgress]
    ) {
        self.region = region
        let phase = YourBlocksContent.phase(countState: countState, hasCounted: hasCounted, progress: progress)
        self.phase = phase
        let byArea = Dictionary(progress.map { ($0.area, $0) }, uniquingKeysWith: { first, _ in first })
        let showsValues = phase == .zero || phase == .counted
        let counted = region.countedAreas
        areas = counted.count < 2 ? [] : counted.map { area in
            let entry = showsValues ? byArea[area] : nil
            return YourBlocksContent.Row(area: area, region: region, walked: entry?.walked, total: entry?.total)
        }
        citywide = showsValues
            ? YourBlocksContent.Row(
                area: nil,
                region: region,
                walked: progress.reduce(0) { $0 + $1.walked },
                total: progress.reduce(0) { $0 + $1.total }
            )
            : YourBlocksContent.Row(area: nil, region: region)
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
