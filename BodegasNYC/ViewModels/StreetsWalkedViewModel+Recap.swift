import Foundation

// Recap (#221 PR 1): the months come from the history Your Walks already
// holds (`walksHistory`); a month's blocks come from the matcher, off the
// main actor, in one job (eng E4).
extension StreetsWalkedViewModel {
    /// The Recap tab's months, `nil` without a walked day (the history
    /// states show instead).
    func walkRecap(now: Date = AppClock.now()) -> WalkRecap? {
        guard let walksHistory else { return nil }
        return WalkRecap(history: walksHistory, today: WalkedDayKey(date: now, in: region.timeZone))
    }

    /// `month`'s layers, built from `history`.
    func recapLayers(_ month: WalkRecapMonth, history: WalkedHistory) async -> WalkRecapLayers? {
        await matcher.recapLayers(month: month, history: history)
    }

    /// `recap_played` (eng E15): once per month shown per sheet opening,
    /// when its playback first starts.
    func recapPlayed(fromCard: Bool) {
        telemetry.capture(.recapPlayed(fromCard: fromCard))
    }
}
