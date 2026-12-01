import Foundation

/// Rewind's state (#220), the view model's one stored property for it.
/// Nothing here holds or takes a camera value (eng E5): Rewind changes what
/// the map draws, never where it looks.
struct RewindState {
    var isOpen = false
    var selection: WalkedDayKey?
    /// The range as of the last history read; `nil` while closed.
    var range: WalkRewind?
    /// The last layer the matcher returned. Kept while a newer request is
    /// in flight, so the map shows the previous day until the next lands.
    var layer: WalkRewindLayer?
    /// Each layer request takes the next value (latest wins); never reset,
    /// so a request from before a close can never match one after it.
    var token = 0
    var pending: Task<Void, Never>?
    /// Walk days come from this clock (tests pin it).
    var clock: @MainActor () -> Date = { AppClock.now() }
    /// Builds a layer; `nil` uses the matcher. Tests resolve requests out
    /// of order through it.
    var loadLayer: (@MainActor (WalkedDayKey, Set<UInt32>?) async -> WalkRewindLayer)?
}

// Rewind (#220 PR 1): the day range and card come from the history already
// read (`walksHistory`); a day's blocks come from the matcher, off the main
// actor. The map (PR 2) reads `rewindLayer` while `isRewindOpen`.
extension StreetsWalkedViewModel {
    var isRewindOpen: Bool { rewind.isOpen }
    var rewindSelection: WalkedDayKey? { rewind.isOpen ? rewind.selection : nil }
    var rewindRange: WalkRewind? { rewind.isOpen ? rewind.range : nil }

    /// The button exists only with history whose first day is before today
    /// (eng E3, design DS4.9). An unreadable history is no history.
    var isRewindAvailable: Bool {
        guard hasHistory, let walksHistory else { return false }
        return WalkRewind(history: walksHistory, today: rewindToday)?.isAvailable ?? false
    }

    /// What the map draws for the selected day. On today with no new block
    /// it is the live index itself (same storage); otherwise the matcher's
    /// last result, `nil` until the first one lands.
    var rewindLayer: WalkRewindLayer? {
        guard rewind.isOpen, let day = rewind.selection else { return nil }
        if usesLiveLayer(day) { return WalkRewindLayer(day: day, base: walkedRunIndex, new: []) }
        return rewind.layer
    }

    /// The card for the selected day; today counts Your Blocks' live total
    /// once a count has run (eng E6).
    var rewindCard: WalkRewindCard? {
        guard rewind.isOpen, let day = rewind.selection, let range = rewind.range else { return nil }
        return range.card(for: day, liveTotal: hasCounted ? boroughProgress.reduce(0) { $0 + $1.walked } : nil)
    }

    /// Opens on today and sends `rewind_opened` once per open. Does nothing
    /// when open already or not available. A refresh follows, so the range
    /// catches up with any pass the last history read missed.
    func openRewind() {
        guard !rewind.isOpen, hasHistory, let walksHistory,
              let range = WalkRewind(history: walksHistory, today: rewindToday), range.isAvailable else { return }
        rewind.isOpen = true
        rewind.range = range
        rewind.layer = nil
        rewind.selection = range.today
        telemetry.capture(.rewindOpened)
        requestRewindLayer()
        scheduleRefresh()
    }

    /// Back to the live layer; a request in flight is dropped.
    func closeRewind() {
        guard rewind.isOpen else { return }
        rewind.token += 1
        rewind.isOpen = false
        rewind.selection = nil
        rewind.range = nil
        rewind.layer = nil
        rewind.pending = nil
    }

    /// Selects `day`, clamped to the range. The card follows at once; the
    /// layer when the matcher answers, and only if no newer day was asked.
    func selectRewindDay(_ day: WalkedDayKey) {
        guard rewind.isOpen, let range = rewind.range else { return }
        let day = range.clamped(day)
        guard day != rewind.selection else { return }
        rewind.selection = day
        requestRewindLayer()
    }

    /// Waits for the layer request in flight (tests).
    func waitForRewindLayer() async {
        await rewind.pending?.value
    }

    /// After every history read while open: a new version or a new walk day
    /// (the 4 a.m. rollover) rebuilds the range and the layer. Today stays
    /// on today; another day stays on its day. No longer available closes.
    func rewindHistoryRead() {
        guard rewind.isOpen, let old = rewind.range else { return }
        guard hasHistory, let walksHistory,
              let range = WalkRewind(history: walksHistory, today: rewindToday), range.isAvailable else {
            closeRewind()
            return
        }
        guard range.version != old.version || range.today != old.today else { return }
        let selection = rewind.selection ?? old.today
        rewind.range = range
        rewind.selection = selection == old.today ? range.today : range.clamped(selection)
        requestRewindLayer()
    }

    /// Clear History (eng E3): closes Rewind, then reads the emptied
    /// history when Your Walks is open or a history was read before.
    func historyDidClear() async {
        closeRewind()
        if isYourWalksOpen || walksHistory != nil { await loadWalksHistory() }
    }

    /// The history is read after a pass while Your Walks or Rewind is open,
    /// or until one has been read (the button's availability). Availability
    /// only needs the first day, which a later pass never moves.
    var needsWalksHistory: Bool {
        isYourWalksOpen || rewind.isOpen || (walksHistory == nil && hasHistory)
    }

    private var rewindToday: WalkedDayKey { WalkedDayKey(date: rewind.clock()) }

    /// Today draws the live layer as is when none of today's new blocks is
    /// in it (design DS1: the drawn set is the live set either way).
    private func usesLiveLayer(_ day: WalkedDayKey) -> Bool {
        guard let range = rewind.range, day == range.today else { return false }
        return range.history.summary(for: day)?.newIDs.isDisjoint(with: walkedBlockIDs) ?? true
    }

    private func requestRewindLayer() {
        rewind.token += 1
        let token = rewind.token
        guard let day = rewind.selection, !usesLiveLayer(day) else {
            rewind.pending = nil
            return
        }
        let liveIDs: Set<UInt32>? = day == rewind.range?.today ? walkedBlockIDs : nil
        let load = rewind.loadLayer
        rewind.pending = Task { [weak self, matcher = self.matcher] in
            // A newer day asked before this task started: skip the work.
            guard self?.rewind.token == token else { return }
            let layer: WalkRewindLayer
            if let load {
                layer = await load(day, liveIDs)
            } else {
                layer = await matcher.rewindRuns(through: day, liveIDs: liveIDs)
            }
            guard let self, self.rewind.isOpen, self.rewind.token == token else { return }
            self.rewind.layer = layer
        }
    }
}
