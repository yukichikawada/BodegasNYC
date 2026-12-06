import Foundation

/// The Share a Walk form's state (#177 design DS4's state table), pure so
/// it is tested without a view: the dates, the walk they hold, and whether
/// the picture on show is the one for them.
///
/// Dates are the region's walk days from the first walked day through today;
/// moving From past To drags To along. A picture is made for one request
/// (the dates and the history's version) and freezes its `SharedWalk`;
/// Share is enabled only while the picture shown is for the current
/// request, so a date or history change disables it until the new picture
/// is ready, and what is sent is what was shown.
struct ShareWalkForm {
    /// What a picture is made for.
    struct Request: Hashable {
        let first: WalkedDayKey
        let last: WalkedDayKey
        let historyVersion: Int
    }

    enum Phase: Equatable {
        /// The picture for the current dates is being made (first open,
        /// each date change, a history change): the last picture at 40%,
        /// Share disabled.
        case making
        /// The picture is the current dates'; Share enabled.
        case ready
        /// The snapshot failed or took over 5 s: Retry, Share disabled.
        case failed
        /// No walked block in range: no picture, Share disabled.
        case noBlocks
        /// Over `maxBlocks`, or a link over 2,000 characters: no picture,
        /// Share disabled.
        case tooManyBlocks
    }

    /// The most blocks one share holds (#177 eng E5): the largest set
    /// measured on a phone (DESIGN.md decisions log, 2026-10-23).
    static let maxBlocks = 5_000

    private(set) var history: WalkedHistory
    /// The region the history is (#249): held for the form's life (DS4.4).
    let regionID: Int
    /// The region's street file, when it has loaded, to name the area walked
    /// (#251 PR C, `SharedWalk.placed(on:)`); `nil` names the region.
    let grid: StreetGrid?
    let today: WalkedDayKey
    private(set) var start: WalkedDayKey
    private(set) var end: WalkedDayKey
    /// The current dates' walk, recomputed on every change.
    private(set) var walk: SharedWalk
    /// The current walk's link (#177 PR 2), `nil` when it cannot be made.
    private(set) var link: URL?
    /// The last picture made and what it was made for; kept, dimmed, while
    /// the next one is made.
    private(set) var picture: SharedWalkPicture?
    private var pictureRequest: Request?
    private var failedRequest: Request?
    /// Bumped by Retry, so the view asks again for the same request.
    private(set) var attempt = 0

    /// Preset to `day` (a walked day, or Your Walks' most recent one),
    /// clamped into the allowed days. `nil` when the history has no walked
    /// day, so there is nothing to share.
    init?(
        history: WalkedHistory,
        preset day: WalkedDayKey,
        today: WalkedDayKey,
        regionID: Int = RegionCatalog.legacyRegionID,
        grid: StreetGrid? = nil
    ) {
        guard let first = history.walkedDays.first?.day else { return nil }
        self.history = history
        self.regionID = regionID
        self.grid = grid
        self.today = max(today, first)
        let preset = min(max(day, first), self.today)
        start = preset
        end = preset
        walk = Self.placed(history.shareSummary(from: preset, to: preset, regionID: regionID), on: grid)
        link = Self.link(for: walk)
    }

    /// The first walked day: the earliest either date can be.
    var firstDay: WalkedDayKey { history.walkedDays.first?.day ?? today }

    var request: Request {
        Request(first: start, last: end, historyVersion: history.version)
    }

    var phase: Phase {
        if walk.blockIDs.isEmpty { return .noBlocks }
        // Over 5,000 blocks, or a link past 2,000 characters (#177 PR 2).
        if walk.blockCount > Self.maxBlocks || link == nil { return .tooManyBlocks }
        if pictureRequest == request, picture != nil { return .ready }
        if failedRequest == request { return .failed }
        return .making
    }

    var canShare: Bool { phase == .ready }

    /// The picture's panel is on screen while a picture is made, shown or
    /// failed; with no blocks or too many there is no picture and no panel
    /// (DS4: "No picture"), so the dates and the reason line lead.
    var showsPicturePanel: Bool {
        switch phase {
        case .making, .ready, .failed: true
        case .noBlocks, .tooManyBlocks: false
        }
    }

    /// What the form does when the share sheet closes.
    enum ShareFinish: Equatable {
        /// Completed: `walk_shared` was recorded; the form closes and focus
        /// returns to the entry button.
        case closeForm
        /// Cancelled: nothing recorded; the form stays, focus on Share.
        case stayOnShare
    }

    /// The share sheet's completion (DS5, design Accessibility): `record`
    /// (`walk_shared`) runs once when `completed`, never on a cancel.
    static func shareFinished(completed: Bool, record: () -> Void) -> ShareFinish {
        guard completed else { return .stayOnShare }
        record()
        return .closeForm
    }

    /// What Share sends: the picture on show, only while it is current.
    var shareablePicture: SharedWalkPicture? { canShare ? picture : nil }

    /// The line above a disabled Share, also its VoiceOver hint.
    var disabledReason: AppCopy.ShareWalk? {
        switch phase {
        case .noBlocks: .noBlocks
        case .tooManyBlocks: .tooManyBlocks
        case .failed: .pictureFailed
        case .making, .ready: nil
        }
    }

    /// From moves anywhere in the allowed days; past To, To follows.
    mutating func setFrom(_ day: WalkedDayKey) {
        start = clamp(day, lower: firstDay)
        if end < start { end = start }
        recompute()
    }

    /// To moves from From through today.
    mutating func setTo(_ day: WalkedDayKey) {
        end = clamp(day, lower: start)
        recompute()
    }

    /// A newer history (a pass while the form is open): the walk is
    /// recomputed and the picture remade. Returns `false` when there is no
    /// history or it has no walked day left (Clear History), so the form
    /// closes.
    mutating func historyChanged(_ newHistory: WalkedHistory?) -> Bool {
        guard let newHistory, !newHistory.walkedDays.isEmpty else { return false }
        history = newHistory
        start = clamp(start, lower: firstDay)
        end = clamp(end, lower: start)
        recompute()
        return true
    }

    /// The picture for `request` is in; dropped when the dates or history
    /// have moved on since it was asked for.
    mutating func pictureMade(_ result: SharedWalkCard.Result, for made: Request) {
        guard made == request else { return }
        switch result {
        case .picture(let new):
            picture = new
            pictureRequest = made
            failedRequest = nil
        case .failed:
            failedRequest = made
        }
    }

    /// Retry after a failure: making again.
    mutating func retry() {
        failedRequest = nil
        attempt += 1
    }

    private func clamp(_ day: WalkedDayKey, lower: WalkedDayKey) -> WalkedDayKey {
        min(max(day, lower), today)
    }

    private mutating func recompute() {
        walk = Self.placed(history.shareSummary(from: start, to: end, regionID: regionID), on: grid)
        link = Self.link(for: walk)
    }

    /// `walk` named by its area when the grid is here and the region has
    /// more than one (#251 PR C); New York City's walks are unchanged.
    private static func placed(_ walk: SharedWalk, on grid: StreetGrid?) -> SharedWalk {
        guard let grid, walk.regionID != RegionCatalog.legacyRegionID else { return walk }
        return walk.placed(on: grid)
    }

    /// The link for `walk`, `nil` when it has no blocks or encodes
    /// `.tooLong` (#177 PR 2). Outside New York City it is a version 2 link
    /// naming the walk's region (#249).
    static func link(for walk: SharedWalk) -> URL? {
        guard case .url(let url) = SharedWalkLink.encode(walk) else { return nil }
        return url
    }
}
