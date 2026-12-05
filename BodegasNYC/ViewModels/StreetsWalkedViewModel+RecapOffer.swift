import Foundation

/// The month-end card's state (#221 PR 3, eng E12, design DS6), the view
/// model's one stored property for it. The only value that outlives the
/// process is the retired month, a `yyyy-MM` string in `UserDefaults`.
struct RecapOfferState {
    /// The last finished month as of the last evaluation (the scene
    /// becoming active, or a history read landing).
    var finishedMonth: RecapMonth?
    /// The finished month as of the last history read that landed. The card
    /// is judged only when it equals `finishedMonth`: a read from before a
    /// month end is stale for the month that just ended.
    var readMonth: RecapMonth?
    /// The finished month the card's own fresh read was last tried for: one
    /// read per month end, whatever its outcome.
    var attemptedMonth: RecapMonth?
    /// The month Play Recap, Close or opening Recap at it retired; `nil`
    /// until loaded from `UserDefaults` or when none was ever stored.
    var retired: RecapMonth?
    var hasLoadedRetired = false
    /// Off under `-UITestFixtures` unless `-UITestRecapCard` asks for it, so
    /// the UI tests that assert on the bottom slot never meet the card.
    var isEnabled = RecapOfferState.isEnabledByDefault
    /// Walk days come from this clock (tests pin it).
    var clock: @MainActor () -> Date = { AppClock.now() }
    /// The fresh read; `nil` uses the matcher. Tests count reads through it.
    var readHistory: (@MainActor () async -> BlockMatchingActor.HistoryOutcome)?
    /// The last offer computed and what it was computed from, so the map's
    /// body reads a kept value and the month is rebuilt only when an input
    /// changes. A reference, so filling it is not a change to observe.
    let cache = RecapOfferCache()

    static let retiredMonthDefaultsKey = "recap.retiredMonth"

    static var isEnabledByDefault: Bool { isEnabled(arguments: CommandLine.arguments) }

    /// On, except under `-UITestFixtures` without `-UITestRecapCard`.
    static func isEnabled(arguments: [String]) -> Bool {
        #if DEBUG
        if arguments.contains(UITestFixtures.launchArgument) {
            return arguments.contains(UITestFixtures.recapCardArgument)
        }
        #endif
        return true
    }
}

/// `RecapOfferState.cache`'s box: the inputs the kept offer was built from.
final class RecapOfferCache {
    struct Key: Equatable {
        let month: RecapMonth
        let historyVersion: Int
    }

    private(set) var key: Key?
    private(set) var offer: RecapOffer?
    /// Months built, for the tests.
    private(set) var builds = 0

    func offer(for key: Key, build: () -> RecapOffer?) -> RecapOffer? {
        if key != self.key {
            self.key = key
            offer = build()
            builds += 1
        }
        return offer
    }
}

#if DEBUG
extension UITestFixtures {
    /// With `-UITestFixtures`, shows the month-end card (#221 PR 3); without
    /// it the card is never evaluated, stored or shown under the fixtures.
    nonisolated static let recapCardArgument = "-UITestRecapCard"
}
#endif

// The month-end card (#221 PR 3): offered for the last finished month when
// it has a new block, judged on a history read made after that month ended,
// until Play Recap, Close or opening Recap at that month retires it.
extension StreetsWalkedViewModel {
    /// What the card offers, or `nil`; the map adds its own gates
    /// (`MapBottomCard.select`). The checks here are comparisons; the
    /// month's counts are built once per finished month and history
    /// version and kept (`RecapOfferCache`).
    var recapCardOffer: RecapOffer? {
        let state = recapOffer
        guard state.isEnabled, let month = state.finishedMonth, state.readMonth == month,
              let walksHistory else { return nil }
        if let retired = state.retired, retired >= month { return nil }
        let key = RecapOfferCache.Key(month: month, historyVersion: walksHistory.version)
        return state.cache.offer(for: key) { RecapOffer(month: month, history: walksHistory) }
    }

    /// The scene became active (or a read landed): which month is the last
    /// finished one now. A new one hides the card until a fresh read lands
    /// (`readHistoryForRecapOffer`, after the catch-up pass the scene
    /// coming forward schedules).
    func evaluateRecapOffer() {
        guard recapOffer.isEnabled else { return }
        loadRetiredRecapMonth()
        recapOffer.finishedMonth = RecapOffer.lastFinishedMonth(now: recapOffer.clock(), in: region.timeZone)
    }

    /// When a history read starts: the read is fresh for the month that was
    /// finished then, never for one that ends while it runs.
    func recapReadStart() -> Date {
        recapOffer.clock()
    }

    /// A history read that started at `start` landed (Your Walks', Rewind's,
    /// the availability read or the card's own). The month is evaluated
    /// again; the read counts as fresh for the month finished at its start,
    /// so a read begun before 4 a.m. on the 1st that lands after it leaves
    /// the new month unjudged until the next fresh read.
    func recapHistoryLanded(readStart start: Date) {
        guard recapOffer.isEnabled else { return }
        evaluateRecapOffer()
        recapOffer.readMonth = RecapOffer.lastFinishedMonth(now: start, in: region.timeZone)
    }

    /// After a pass with no sheet open: when the last finished month is not
    /// the one the last read was for, one fresh read runs, so a process kept
    /// alive across a month end by background recording is not judged on a
    /// read from before it (eng E12). Returns whether it read; the
    /// availability read then has nothing left to do this pass.
    func readHistoryForRecapOffer() async -> Bool {
        guard recapOffer.isEnabled, hasHistory, let month = recapOffer.finishedMonth,
              recapOffer.readMonth != month, recapOffer.attemptedMonth != month else { return false }
        recapOffer.attemptedMonth = month
        let start = recapReadStart()
        let generation = matcher.generation
        let shown = region.id // the read is that region's, whatever moves meanwhile (A4)
        let outcome: BlockMatchingActor.HistoryOutcome
        if let read = recapOffer.readHistory {
            outcome = await read()
        } else {
            outcome = await matcher.history(regionID: shown)
        }
        guard matcher.generation == generation, case .ready(let history) = outcome else { return true }
        if history.version != regionHistories[shown]?.version || regionHistories[shown] == nil {
            regionHistories[shown] = history
        }
        recapHistoryLanded(readStart: start)
        return true
    }

    /// Play Recap: the month is stored before anything else, then `open`
    /// presents Your Walks on Recap at it.
    func playRecapOffer(_ offer: RecapOffer, open: (RecapMonth) -> Void) {
        retireRecapMonth(offer.month)
        open(offer.month)
    }

    /// The card's close: the month is stored, and the card never returns.
    func closeRecapOffer(_ offer: RecapOffer) {
        retireRecapMonth(offer.month)
    }

    /// The Recap tab showed `month`: opening Recap at the last finished
    /// month yourself retires its card too (design D4).
    func recapMonthShown(_ month: RecapMonth) {
        guard recapOffer.isEnabled,
              month == RecapOffer.lastFinishedMonth(now: recapOffer.clock(), in: region.timeZone) else { return }
        loadRetiredRecapMonth()
        if let retired = recapOffer.retired, retired >= month { return }
        retireRecapMonth(month)
    }

    /// Writes the stored value first, then the in-memory copy the card
    /// reads. The next month's end replaces it.
    private func retireRecapMonth(_ month: RecapMonth) {
        userDefaults.set(month.description, forKey: RecapOfferState.retiredMonthDefaultsKey)
        recapOffer.hasLoadedRetired = true
        if recapOffer.retired.map({ $0 < month }) ?? true { recapOffer.retired = month }
    }

    private func loadRetiredRecapMonth() {
        guard !recapOffer.hasLoadedRetired else { return }
        recapOffer.hasLoadedRetired = true
        recapOffer.retired = userDefaults.string(forKey: RecapOfferState.retiredMonthDefaultsKey)
            .flatMap(RecapMonth.init(storedValue:))
    }
}
