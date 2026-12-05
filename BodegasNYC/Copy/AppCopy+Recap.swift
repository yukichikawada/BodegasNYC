import Foundation

// MARK: - Recap (#221 PR 1, design DS3, DS5, DS7, DS8)

nonisolated extension AppCopy {
    /// The Recap tab's fixed strings, nested like `Rewind`. The picture's
    /// making and failure lines, Retry and the estimate line are Share a
    /// Walk's and the app's own (DS8: reused). The video's strings come with
    /// the video (PR 2), the month-end card's with the card (PR 3).
    nonisolated enum Recap: CaseIterable, Hashable, Sendable {
        /// The third segment of Your Walks (spec rule 1).
        case tab
        /// The month row's chevrons (DS3, DS7).
        case previousMonth
        case nextMonth
        /// The play row's button (DS3, DS7): its label flips while playing.
        case play
        case pause
        case playHint
        /// The picture, labels and slider as one adjustable element (DS7).
        case day
        /// Above the bottom bar for a month with walked days and no new
        /// block (design D3, DS5).
        case noNewBlocks

        var copy: CopyString {
            switch self {
            case .tab: CopyString(kind: .label, text: "Recap")
            case .previousMonth: CopyString(kind: .label, text: "Previous Month")
            case .nextMonth: CopyString(kind: .label, text: "Next Month")
            case .play: CopyString(kind: .label, text: "Play")
            case .pause: CopyString(kind: .label, text: "Pause")
            case .playHint: CopyString(kind: .body, text: "Plays the month.")
            case .day: CopyString(kind: .label, text: "Day")
            case .noNewBlocks: CopyString(kind: .body, text: "No new blocks this month. Nothing to play.")
            }
        }
    }
}

// MARK: - Recap video (#221 PR 2, design DS5, DS7, DS8)

nonisolated extension AppCopy {
    /// Share Video's strings: the button and its hint, the making and
    /// failure lines, the one announcement, and the privacy lines above
    /// the button (DS8; the fourth line is Share a Walk's
    /// `consequencePassedOn`, reused, and line 2's second sentence shows
    /// only when the month has a bodega you added). Cancel is the app's
    /// `cancelAction`.
    nonisolated enum RecapVideo: CaseIterable, Hashable, Sendable {
        case shareVideo
        case shareVideoHint
        /// While the video is made, with a trailing ellipsis
        /// (`withTrailingEllipsis`), under the determinate bar.
        case makingVideo
        /// A writer failure, or the app leaving the foreground mid-render.
        case videoFailed
        /// Announced when the video lands with VoiceOver on Cancel (DS7).
        case videoReady
        /// The privacy lines (DS8), `.subheadline` `.primary`.
        case privacyWhatGoes
        case privacyBefore
        case privacyBodegas
        case privacyWhereYouLive

        var copy: CopyString {
            switch self {
            case .shareVideo: CopyString(kind: .label, text: "Share Video")
            case .shareVideoHint: CopyString(kind: .body, text: "Shares the whole month.")
            case .makingVideo: CopyString(kind: .value, text: "Making the video")
            case .videoFailed: CopyString(kind: .body, text: "The video didn't come out. Try again.")
            case .videoReady: CopyString(kind: .body, text: "Video ready.")
            case .privacyWhatGoes:
                CopyString(
                    kind: .body,
                    text: "The video shows the blocks you walked this month and the day each one was new."
                )
            case .privacyBefore:
                CopyString(kind: .body, text: "Blocks you walked before show too, where they're on the map.")
            case .privacyBodegas: CopyString(kind: .body, text: "So do bodegas you added.")
            case .privacyWhereYouLive: CopyString(kind: .body, text: "Where you walk most can show where you live.")
            }
        }

        /// The text with a trailing "…" (a status still in progress).
        var withTrailingEllipsis: String {
            copy.text + "\u{2026}"
        }
    }

    /// The privacy lines above Share Video, in order (DS8): line 2 gains
    /// "So do bodegas you added." when the month has one.
    static func recapVideoPrivacyLines(hasBodegasAdded: Bool) -> [CopyString] {
        var before = RecapVideo.privacyBefore.copy
        if hasBodegasAdded {
            before = CopyString(kind: .body, text: before.text + " " + RecapVideo.privacyBodegas.copy.text)
        }
        return [
            RecapVideo.privacyWhatGoes.copy,
            before,
            RecapVideo.privacyWhereYouLive.copy,
            ShareWalk.consequencePassedOn.copy
        ]
    }

    /// The share sheet's title and the file's name (DS8): "Walks, October
    /// 2026"; the current month by its dates, as the frame's month line,
    /// "Walks, Dec 1–9, 2026".
    static func recapVideoTitle(_ month: WalkRecapMonth) -> CopyString {
        CopyString(kind: .value, text: "Walks, " + month.text(.totals, bodegasAdded: 0).bandMonth)
    }
}

/// Months, days and counts are data, so these are templates, built from
/// Your Walks' helpers (`walkMonthTitle`, `walkMonthNewBlocks`,
/// `walksSeparator`, `walkDateStyle`) so the three tabs never drift.
nonisolated extension AppCopy {
    /// The month row (DS3): "October 2026"; the current month "December so
    /// far".
    static func recapMonthTitle(_ month: RecapMonth, isCurrent: Bool) -> CopyString {
        guard isCurrent else { return walkMonthTitle(month.first) }
        let name = month.first.noon(in: walkZone).formatted(walkDateStyle.month(.wide))
        return CopyString(kind: .value, text: "\(name) so far")
    }

    /// The start's title (DS1, DS3): "Before October".
    static func recapBefore(_ month: RecapMonth) -> CopyString {
        CopyString(kind: .value, text: "Before " + month.first.noon(in: walkZone).formatted(walkDateStyle.month(.wide)))
    }

    /// A step's day (DS1, DS3): "Oct 14".
    static func recapDay(_ day: WalkedDayKey) -> CopyString {
        CopyString(kind: .value, text: day.noon(in: walkZone).formatted(walkDateStyle.month(.abbreviated).day()))
    }

    /// A day's new blocks (D7), left out at zero by the callers: "9 that day".
    static func recapThatDay(_ count: Int) -> CopyString {
        CopyString(kind: .value, text: "\(groupedCount(count)) that day")
    }

    /// The totals' walked days (DS3): "22 days walked", "1 day walked".
    static func recapDaysWalked(_ count: Int) -> CopyString {
        CopyString(kind: .value, text: count == 1 ? "1 day walked" : "\(groupedCount(count)) days walked")
    }

    /// The totals' own bodegas (DS3), left out at zero: "1 bodega added",
    /// "2 bodegas added".
    static func recapBodegasAdded(_ count: Int) -> CopyString {
        CopyString(kind: .value, text: count == 1 ? "1 bodega added" : "\(groupedCount(count)) bodegas added")
    }

    /// The Day element's value (DS7): "Before October, 0 new blocks";
    /// "October 14, 212 new blocks, 9 that day"; at the totals "October
    /// 2026, 312 new blocks, 22 days walked, 1 bodega added"; ", estimate"
    /// at the end for an estimated month. Past a value's four words;
    /// `WalkRecapTests` holds it to every other rule.
    static func recapSpokenValue(_ text: WalkRecapText) -> CopyString {
        let month = text.month
        var parts: [String]
        switch text.presentation {
        case .stop(let stop):
            if let day = month.day(at: stop) {
                parts = [day.noon(in: walkZone).formatted(walkDateStyle.month(.wide).day())]
            } else {
                parts = [recapBefore(month.month).text]
            }
            parts.append(walkMonthNewBlocks(month.newBlocks(through: stop)).text)
            if month.day(at: stop) != nil, month.newBlocks(on: stop) > 0 {
                parts.append(recapThatDay(month.newBlocks(on: stop)).text)
            }
        case .totals:
            parts = [
                recapMonthTitle(month.month, isCurrent: month.isCurrent).text,
                walkMonthNewBlocks(month.newBlocks).text,
                recapDaysWalked(month.daysWalked).text
            ]
            if text.bodegasAdded > 0 { parts.append(recapBodegasAdded(text.bodegasAdded).text) }
        }
        if month.isEstimate { parts.append("estimate") }
        if let place = month.place { parts.insert(place, at: 0) } // outside New York City (#249 DS4.4)
        return CopyString(kind: .value, text: parts.joined(separator: ", "))
    }
}

// MARK: - The month-end card (#221 PR 3, design DS6, D6)

nonisolated extension AppCopy {
    /// The month-end card's fixed string.
    nonisolated enum RecapCard: CaseIterable, Hashable, Sendable {
        /// The card's action: opens Your Walks on Recap at the month and
        /// plays it.
        case playRecap

        var copy: CopyString {
            switch self {
            case .playRecap: CopyString(kind: .label, text: "Play Recap")
            }
        }
    }

    /// The card's title (D6): "October is in.".
    static func recapCardTitle(_ month: RecapMonth) -> CopyString {
        CopyString(kind: .title, text: month.first.noon(in: walkZone).formatted(walkDateStyle.month(.wide)) + " is in.")
    }

    /// The card's body with the month's real numbers (DS6): "22 days
    /// walked, 312 new blocks. Watch the month fill in."; "1 day walked, 1
    /// new block.".
    static func recapCardBody(daysWalked: Int, newBlocks: Int) -> CopyString {
        let counts = recapDaysWalked(daysWalked).text + ", " + walkMonthNewBlocks(newBlocks).text
        return CopyString(kind: .body, text: counts + ". Watch the month fill in.")
    }
}
