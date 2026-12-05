import Foundation

/// The one region every Streets Walked screen reads (#249 spec PR 3 item 1,
/// eng A1, A4): one window, so one active region (the app is iPhone only).
///
/// Chosen in this order: the region whose bounds hold the settled map's
/// centre; else the region of the last location fix; else the last active
/// region (persisted); else the catalog's first region, New York City. The
/// fallback camera (the launch camera, before the user moves the map) never
/// selects a region by itself (A1): while it is up, `mapCenter` is `nil`,
/// so the first usable fix supersedes it.
///
/// `isOutside` is design DS3's coverage: the place Your Blocks is about, the
/// settled map's centre once the user moved the map, else the last fix, is
/// in no region's bounds. The region itself stays the order's pick, so the
/// button keeps the last active region's label and number.
nonisolated struct ActiveRegion: Equatable, Sendable {
    /// Which rule of the order picked `region`.
    nonisolated enum Source: Equatable, Sendable {
        case map
        case fix
        case lastActive
        case firstRun
    }

    let region: Region
    let source: Source
    let isOutside: Bool

    /// What the order reads.
    nonisolated struct Inputs: Equatable, Sendable {
        /// The settled map's centre; `nil` while the fallback camera is up.
        var mapCenter: Coordinate?
        /// The last location fix: the recorder's last saved fix, or the
        /// browse distances' fix, whichever came last.
        var lastFix: Coordinate?
        /// The last region picked by the map or a fix (persisted).
        var lastActiveID: Int?
    }

    static func resolve(_ inputs: Inputs, catalog: RegionCatalog = .shipped) -> ActiveRegion {
        let coverage = inputs.mapCenter ?? inputs.lastFix
        let isOutside = coverage.map { catalog.region(containing: $0) == nil } ?? false
        if let center = inputs.mapCenter, let region = catalog.region(containing: center) {
            return ActiveRegion(region: region, source: .map, isOutside: isOutside)
        }
        if let fix = inputs.lastFix, let region = catalog.region(containing: fix) {
            return ActiveRegion(region: region, source: .fix, isOutside: isOutside)
        }
        if let id = inputs.lastActiveID, let region = catalog.region(id: id) {
            return ActiveRegion(region: region, source: .lastActive, isOutside: isOutside)
        }
        return ActiveRegion(region: catalog.firstRun, source: .firstRun, isOutside: isOutside)
    }

    /// Whether this pick is remembered as the last active region: only a
    /// pick by the map or a fix is news.
    var persists: Bool { source == .map || source == .fix }
}

/// The view model's region bookkeeping (#249): the order's inputs, its
/// result, and the holds (design DS4.4). While Rewind, Your Walks (its
/// calendar, a walked day, the recap and Share a Walk all live in it) or a
/// share form is open, the region on screen is held: a late fix or a map
/// settle updates `resolved` but never `held`, so the walk on screen and the
/// walk sent never change. The hold ends when the last holder closes.
nonisolated struct RegionSelection: Sendable {
    nonisolated enum Holder: Hashable, Sendable {
        case rewind
        case yourWalks
    }

    var inputs: ActiveRegion.Inputs
    private(set) var resolved: ActiveRegion
    private(set) var held: ActiveRegion?
    private(set) var holders: Set<Holder> = []
    let catalog: RegionCatalog

    init(inputs: ActiveRegion.Inputs, catalog: RegionCatalog = .shipped) {
        self.inputs = inputs
        self.catalog = catalog
        resolved = ActiveRegion.resolve(inputs, catalog: catalog)
    }

    /// What every screen reads.
    var current: ActiveRegion { held ?? resolved }

    /// Re-runs the order after an input changed.
    mutating func update(_ change: (inout ActiveRegion.Inputs) -> Void) {
        change(&inputs)
        resolved = ActiveRegion.resolve(inputs, catalog: catalog)
    }

    mutating func hold(_ holder: Holder) {
        if holders.isEmpty { held = resolved }
        holders.insert(holder)
    }

    mutating func release(_ holder: Holder) {
        holders.remove(holder)
        if holders.isEmpty { held = nil }
    }
}

nonisolated extension RegionCatalog {
    /// `UserDefaults` key of the last active region's id (spec PR 3 item 1).
    static let lastActiveRegionDefaultsKey = "streetsWalked.lastActiveRegion"

    /// The last active region as persisted, or the first-run region: the
    /// fallback camera's centre (spec PR 3 item 6).
    func lastActiveRegion(in defaults: UserDefaults) -> Region {
        Self.lastActiveRegionID(in: defaults).flatMap { region(id: $0) } ?? firstRun
    }

    /// The persisted id, `nil` when none is saved. Read with
    /// `integer(forKey:)`, which also takes a launch argument's string.
    static func lastActiveRegionID(in defaults: UserDefaults) -> Int? {
        defaults.object(forKey: lastActiveRegionDefaultsKey) == nil
            ? nil : defaults.integer(forKey: lastActiveRegionDefaultsKey)
    }
}
