import Foundation

/// What one Recap picture is made for (#221 eng E5): the month, its last
/// step (the 4 a.m. rollover moves it in the current month), the history's
/// version and who is signed in. The request owns its layers, pins and
/// snapshot; a result for any other request is dropped (the
/// `ShareWalkForm.pictureMade` rule). PR 2's video file belongs to it too.
nonisolated struct WalkRecapRequest: Hashable, Sendable {
    let month: RecapMonth
    let lastDay: WalkedDayKey
    let historyVersion: Int
    let userID: UUID?

    init(month: WalkRecapMonth, historyVersion: Int, userID: UUID?) {
        self.month = month.month
        lastDay = month.lastDay
        self.historyVersion = historyVersion
        self.userID = userID
    }

    /// What the snapshot and the blocks depend on. Signing in or out keeps
    /// them and redraws the pins over the kept snapshot, with no making
    /// state (design DS5).
    var map: Map { Map(month: month, lastDay: lastDay, historyVersion: historyVersion) }

    nonisolated struct Map: Hashable, Sendable {
        let month: RecapMonth
        let lastDay: WalkedDayKey
        let historyVersion: Int
    }
}

/// A made picture: the request it was made for, its layers and snapshot
/// (kept, so the pins can be redrawn over them), the projected scene the
/// renderer draws, and how many of the owner's bodegas the month has
/// (outside the frame included, design DS2).
struct WalkRecapPicture {
    /// Bumped for every picture made, so the shown image is redrawn.
    let id: Int
    let request: WalkRecapRequest
    let layers: WalkRecapLayers
    let snapshot: WalkMapSnapshot
    let scene: WalkRecapScene
    let bodegasAdded: Int
}

/// The Recap tab's picture state (design DS5, eng E5), pure so it is tested
/// without a view, as `ShareWalkForm` is. The phase is always judged
/// against the request on show: a month change or a new history version is
/// making until its own picture lands, while the last picture stays to be
/// shown dimmed.
struct WalkRecapState {
    enum Phase: Equatable {
        /// The picture for the request is being made: the last one at 40%
        /// under the spinner, or the bare panel the first time.
        case making
        /// The snapshot failed or took over 5 s: the line and Retry.
        case failed
        /// The request's picture is on show.
        case ready
    }

    enum Result {
        case picture(layers: WalkRecapLayers, snapshot: WalkMapSnapshot, scene: WalkRecapScene, bodegasAdded: Int)
        case failed
    }

    /// The last picture made, for this request or an earlier one.
    private(set) var picture: WalkRecapPicture?
    private var failedMap: WalkRecapRequest.Map?
    /// Bumped by Retry, so the view asks again for the same request.
    private(set) var attempt = 0
    private var made = 0

    func phase(for request: WalkRecapRequest) -> Phase {
        if picture?.request.map == request.map { return .ready }
        if failedMap == request.map { return .failed }
        return .making
    }

    /// The picture on show for `request`; its pins may still be the
    /// previous sign-in's until the new ones land.
    func readyPicture(for request: WalkRecapRequest) -> WalkRecapPicture? {
        phase(for: request) == .ready ? picture : nil
    }

    /// Only who is signed in changed: the pins are fetched and redrawn over
    /// the kept snapshot.
    func needsPinsOnly(for request: WalkRecapRequest) -> Bool {
        guard let picture else { return false }
        return picture.request.map == request.map && picture.request.userID != request.userID
    }

    /// `result` for `made` lands; dropped unless `made` is still `current`.
    mutating func pictureMade(_ result: Result, for made: WalkRecapRequest, current: WalkRecapRequest?) {
        guard made == current else { return }
        switch result {
        case let .picture(layers, snapshot, scene, bodegasAdded):
            self.made += 1
            picture = WalkRecapPicture(
                id: self.made,
                request: made,
                layers: layers,
                snapshot: snapshot,
                scene: scene,
                bodegasAdded: bodegasAdded
            )
            failedMap = nil
        case .failed:
            failedMap = made.map
        }
    }

    /// Retry after a failure: making again (lands paused, DS6).
    mutating func retry() {
        failedMap = nil
        attempt += 1
    }
}
