import Foundation

/// The month-end card's offer (#221 PR 3, eng E12, design D3, DS6): the
/// last finished month, with its real numbers for the card's body. Pure, so
/// eligibility is tested without a view.
nonisolated struct RecapOffer: Hashable, Sendable {
    let month: RecapMonth
    let daysWalked: Int
    let newBlocks: Int

    /// `month` as a finished month of `history`; `nil` when it has no new
    /// block (design D3: a month with walked days and no new block is a
    /// still and is never offered), which a month with no walked day is too.
    init?(month: RecapMonth, history: WalkedHistory) {
        // Any day after the month makes it finished: every day counts.
        let summary = WalkRecapMonth(month: month, history: history, today: month.next.first)
        guard summary.hasNewBlocks else { return nil }
        self.month = month
        daysWalked = summary.daysWalked
        newBlocks = summary.newBlocks
    }

    /// The month before the one `now`'s walk day is in: walk days turn at
    /// 4 a.m. in the region's zone (`WalkedDayKey`, #249 A13), so 3:59 a.m.
    /// on November 1st still belongs to October and the last finished month
    /// is September.
    static func lastFinishedMonth(
        now: Date,
        in zone: TimeZone = RegionCatalog.shipped.firstRun.timeZone
    ) -> RecapMonth {
        RecapMonth(WalkedDayKey(date: now, in: zone)).previous
    }
}

nonisolated extension RecapMonth {
    /// Parses `description`'s `yyyy-MM`, the card's one stored value; `nil`
    /// for anything else.
    init?(storedValue: String) {
        let parts = storedValue.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 4, parts[1].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), (1 ... 12).contains(month) else { return nil }
        self.init(year: year, month: month)
    }
}
