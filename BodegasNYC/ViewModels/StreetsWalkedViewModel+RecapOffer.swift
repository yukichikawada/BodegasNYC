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

    static let retiredMonthDefaultsKey = "recap.retiredMonth"

    static var isEnabledByDefault: Bool {
        #if DEBUG
        if UITestFixtures.isEnabled { return CommandLine.arguments.contains(UITestFixtures.recapCardArgument) }
        #endif
        return true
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
    /// What the card offers, or `nil`. Recomputed whenever the history,
    /// the evaluation or the retired month changes; the map adds its own
    /// gates (`MapBottomCard.select`).
    var recapCardOffer: RecapOffer? {
        let state = recapOffer
        guard state.isEnabled, let month = state.finishedMonth, state.readMonth == month,
              let walksHistory else { return nil }
        if let retired = state.retired, retired >= month { return nil }
        return RecapOffer(month: month, history: walksHistory)
    }

    /// The scene became active (or a read landed): which month is the last
    /// finished one now. A new one hides the card until a fresh read lands
    /// (`readHistoryForRecapOffer`, after the catch-up pass the scene
    /// coming forward schedules).
    func evaluateRecapOffer() {
        guard recapOffer.isEnabled else { return }
        loadRetiredRecapMonth()
        recapOffer.finishedMonth = RecapOffer.lastFinishedMonth(now: recapOffer.clock())
    }

    /// A history read landed (Your Walks', Rewind's, the availability read
    /// or the card's own): it is fresh for the month that is finished now.
    func recapHistoryLanded() {
        guard recapOffer.isEnabled else { return }
        evaluateRecapOffer()
        recapOffer.readMonth = recapOffer.finishedMonth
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
        let generation = matcher.generation
        let outcome: BlockMatchingActor.HistoryOutcome
        if let read = recapOffer.readHistory {
            outcome = await read()
        } else {
            outcome = await matcher.history()
        }
        guard matcher.generation == generation, case .ready(let history) = outcome else { return true }
        if history.version != walksHistory?.version || walksHistory == nil { walksHistory = history }
        recapHistoryLanded()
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
        guard recapOffer.isEnabled, month == RecapOffer.lastFinishedMonth(now: recapOffer.clock()) else { return }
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
