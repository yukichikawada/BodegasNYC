import Foundation

// MARK: - The Neighborhoods screen and a neighborhood's own (#297 PR 2, design DS3 to DS6, DS11, DS12)

nonisolated extension AppCopy {
    /// Their fixed strings. Nested like `Milestones`: one case per string, an
    /// exhaustive `copy`, and `allCases` in `AppCopyVoiceTests`.
    nonisolated enum Neighborhoods: CaseIterable, Hashable, Sendable {
        /// Your Blocks' row and the screen's title.
        case title
        /// No block walked in the city.
        case empty
        /// Under the last borough (DS12).
        case footer
        /// A tier's row on a neighborhood's screen (DS6).
        case quarter, half, threeQuarters, finished

        var copy: CopyString {
            switch self {
            case .title: CopyString(kind: .label, text: "Neighborhoods")
            case .empty:
                CopyString(kind: .body, text: "Nothing yet. Walk a block and its neighborhood shows up here.")
            case .footer:
                CopyString(
                    kind: .body,
                    text: "A neighborhood is finished at \(MilestoneTiers.neighborhoodFinishPercent)% of its blocks."
                )
            case .quarter: CopyString(kind: .value, text: "A quarter")
            case .half: CopyString(kind: .value, text: "Half")
            case .threeQuarters: CopyString(kind: .value, text: "Three quarters")
            case .finished: CopyString(kind: .value, text: "Finished")
            }
        }
    }

    /// "9 of 32 started": Your Blocks' row and a borough's header.
    static func neighborhoodsStarted(_ started: Int, of total: Int) -> CopyString {
        CopyString(kind: .value, text: "\(started) of \(total) started")
    }

    /// "1 finished".
    static func neighborhoodsFinished(_ finished: Int) -> CopyString {
        CopyString(kind: .value, text: "\(finished) finished")
    }

    /// The row in Your Blocks: "Neighborhoods, 9 of 197 started."; `nil`
    /// while the first count runs.
    static func neighborhoodsRowLabel(started: Int?, of total: Int) -> CopyString {
        let value = started.map { neighborhoodsStarted($0, of: total).text } ?? countingSpoken
        return CopyString(kind: .body, text: "\(Neighborhoods.title.copy.text), \(value).")
    }

    /// A borough's map: "Manhattan, 9 of 32 neighborhoods started, 1
    /// finished."
    static func boroughLabel(_ name: String, started: Int?, finished: Int, of total: Int) -> CopyString {
        guard let started else { return CopyString(kind: .body, text: "\(name), \(countingSpoken).") }
        let done = finished > 0 ? ", \(neighborhoodsFinished(finished).text)" : ""
        return CopyString(kind: .body, text: "\(name), \(started) of \(total) neighborhoods started\(done).")
    }

    /// A badge under way: "Greenwich Village, 58 percent now, 2 of 4 tiers,
    /// 75 percent next."; `nil` for a number still being counted.
    static func neighborhoodBadgeLabel(
        _ name: String, percent: AreaProgress.Percent?, tiers: [Bool], next: MilestoneGoal?
    ) -> CopyString {
        let now = percent.map { "\(spokenPercent($0)) now" } ?? countingSpoken
        let earned = "\(tiers.count(where: \.self)) of \(tiers.count) tiers"
        let goal = next?.sharePercent.map { "\($0) percent next" }
        return CopyString(
            kind: .body, text: [spokenPlaces(name), now, earned, goal].compactMap(\.self).joined(separator: ", ") + "."
        )
    }

    /// A finished one: "Greenwich Village, finished October 30, 2026, 97
    /// percent now."
    static func finishedBadgeLabel(
        _ name: String, on date: MilestoneLine, percent: AreaProgress.Percent?
    ) -> CopyString {
        let now = percent.map { "\(spokenPercent($0)) now" } ?? countingSpoken
        return CopyString(kind: .body, text: "\(spokenPlaces(name)), finished \(date.spoken), \(now).")
    }

    /// Under a neighborhood's name (DS6): "58% · 155 of 268 blocks". One
    /// finished whose count has dropped since: "Finished · 91% now" (DS11).
    static func neighborhoodShare(_ share: MilestoneMeasures.Share, isFinished: Bool) -> MilestoneLine {
        let percent = AreaProgress.percent(walked: share.count, total: share.total)
        if isFinished, !share.reaches(percent: MilestoneTiers.neighborhoodFinishPercent) {
            return MilestoneLine(parts: [
                value(Neighborhoods.finished.copy.text),
                value("\(percentText(percent)) now", spoken: "\(spokenPercent(percent)) now")
            ])
        }
        let blocks = share.total == 1 ? "block" : "blocks"
        return MilestoneLine(parts: [
            value(percentText(percent), spoken: spokenPercent(percent)),
            value("\(groupedCount(share.count)) of \(groupedCount(share.total)) \(blocks)")
        ])
    }

    /// A tier's name on a neighborhood's screen: "Half".
    static func neighborhoodTier(_ goal: MilestoneGoal) -> CopyString {
        guard case .neighborhoodPercent(let tier) = goal else { return Neighborhoods.finished.copy }
        return switch tier {
        case 25: Neighborhoods.quarter.copy
        case 50: Neighborhoods.half.copy
        case 75: Neighborhoods.threeQuarters.copy
        default: CopyString(kind: .value, text: "\(tier)%")
        }
    }

    /// What is left to the next tier: "46 more blocks".
    static func moreBlocks(_ count: Int) -> CopyString {
        CopyString(kind: .value, text: count == 1 ? "1 more block" : "\(groupedCount(count)) more blocks")
    }

    /// A tier's row to VoiceOver: "Half, November 21, 2026.", "Three
    /// quarters, 46 more blocks.", and for one after that "Finished, not yet.",
    /// since its name alone would say it is.
    static func neighborhoodTierLabel(_ title: CopyString, trailing: String?) -> CopyString {
        CopyString(kind: .body, text: "\(title.text), \(trailing ?? "not yet").")
    }

    private static func value(_ text: String, spoken: String? = nil) -> MilestoneLinePart {
        MilestoneLinePart(shown: CopyString(kind: .value, text: text), spoken: spoken ?? text)
    }
}
