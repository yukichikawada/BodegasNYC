import Foundation

// MARK: - Rewind (#220, design DS3, DS4.3, DS4.7, DS4.11)

nonisolated extension AppCopy {
    /// Rewind's fixed strings, nested like `YourWalks` (`AppCopy`'s body
    /// sits at SwiftLint's type length).
    nonisolated enum Rewind: CaseIterable, Hashable, Sendable {
        /// The ruler's last tick (DS4.7).
        case today
        /// The rail button's VoiceOver label and large-content title (DS4.10).
        case button
        /// The rail button's VoiceOver hint (DS4.10).
        case buttonHint
        /// The card's close button (DS4.5).
        case close
        /// The chevrons (spec rule 17); hidden from VoiceOver (DS4.11).
        case previousDay
        case nextDay
        /// The card's one adjustable VoiceOver element (DS4.11).
        case day

        var copy: CopyString {
            switch self {
            case .today: CopyString(kind: .value, text: "Today")
            case .button: CopyString(kind: .label, text: "Rewind")
            case .buttonHint: CopyString(kind: .body, text: "Shows your blocks as of a past day.")
            case .close: CopyString(kind: .label, text: "Close Rewind")
            case .previousDay: CopyString(kind: .label, text: "Previous Day")
            case .nextDay: CopyString(kind: .label, text: "Next Day")
            case .day: CopyString(kind: .label, text: "Day")
            }
        }
    }
}

/// Dates and counts are data, so these are templates, built from Your
/// Walks' helpers (`walkDayBlocks`, `walkDayNew`, `walksSeparator`,
/// `walkDateStyle`) so the two never drift.
nonisolated extension AppCopy {
    /// The card's date line (DS4.3): "Fri, Nov 20"; "Fri, Nov 20, 2025" in
    /// a year other than today's; "Today, Nov 30" on today.
    static func rewindDateLine(_ day: WalkedDayKey, today: WalkedDayKey) -> CopyString {
        if day == today {
            let monthDay = day.noon(in: walkZone).formatted(walkDateStyle.month(.abbreviated).day())
            return CopyString(kind: .value, text: "\(Rewind.today.copy.text), \(monthDay)")
        }
        let style = walkDateStyle.weekday(.abbreviated).month(.abbreviated).day()
        let format = day.year == today.year ? style : style.year()
        return CopyString(kind: .value, text: day.noon(in: walkZone).formatted(format))
    }

    /// The card's count line (DS3, DS4.1): "1,204 blocks · 9 new", "1 block",
    /// with " · estimate" on an estimated day (Your Walks' word). Runs past a
    /// value's four words; `WalkRewindTests` holds it to every other rule.
    static func rewindCountLine(count: Int, new: Int, isEstimate: Bool) -> CopyString {
        CopyString(
            kind: .value,
            text: rewindCountParts(count: count, new: new, isEstimate: isEstimate).joined(separator: walksSeparator)
        )
    }

    /// The ruler's VoiceOver value (DS4.11): "Friday, November 20, 1,204
    /// blocks, 9 new, estimate.", with the year in another year and "today"
    /// after the date on today. A sentence like Your Walks' day labels.
    static func rewindSpokenValue(
        _ day: WalkedDayKey,
        today: WalkedDayKey,
        count: Int,
        new: Int,
        isEstimate: Bool
    ) -> CopyString {
        let style = walkDateStyle.weekday(.wide).month(.wide).day()
        var parts = [day.noon(in: walkZone).formatted(day.year == today.year ? style : style.year())]
        if day == today { parts.append("today") }
        parts += rewindCountParts(count: count, new: new, isEstimate: isEstimate)
        return CopyString(kind: .body, text: parts.joined(separator: ", ") + ".")
    }

    /// A ruler label (DS4.7): "Today", "Nov", "2026", "8".
    static func rewindTickLabel(_ label: WalkRewindTick.Label, day: WalkedDayKey) -> CopyString {
        switch label {
        case .today: Rewind.today.copy
        case .month: walkChartAxisLabel(day, style: .month)
        case .year: walkChartAxisLabel(day, style: .year)
        case .dayNumber: CopyString(kind: .value, text: String(day.day))
        }
    }

    /// "1,204 blocks", "9 new" (left out at zero), "estimate".
    private static func rewindCountParts(count: Int, new: Int, isEstimate: Bool) -> [String] {
        var parts = [walkDayBlocks(count).text]
        if new > 0 { parts.append(walkDayNew(new).text) }
        if isEstimate { parts.append("estimate") }
        return parts
    }
}
