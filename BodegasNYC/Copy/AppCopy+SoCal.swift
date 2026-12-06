import Foundation

// MARK: - The Southern California voice (#251 PR C, design DS2, DS3)

nonisolated extension AppCopy {
    /// Los Angeles County's strings (#251 design DS2): the feature is "Your
    /// Streets", the calendar "Walks and Drives", and the other strings keep
    /// the app's voice and change only what driving makes untrue. Nested
    /// like `YourBlocks`: one case per string, an exhaustive `copy`, and
    /// `allCases` in `AppCopyVoiceTests`. New York City's strings are the
    /// other enums' and never change (`voiced`).
    nonisolated enum SoCal: CaseIterable, Hashable, Sendable {
        /// The feature's name: the intro's title, the map button's intro
        /// face and the Settings menu's section (New York: "Streets Walked").
        case featureTitle
        /// The calendar's name: the top bar's button and the sheet's title
        /// (New York: "Your Walks").
        case calendarTitle
        /// Import's last action (New York: "Show Your Walks").
        case showCalendar
        /// Your Blocks' zero line and the map's no-streets card.
        case zeroBody
        /// Inside the rectangle, off every street (DS3.7).
        case offStreet
        /// The Motion row's line (DS3.6).
        case drivesNeedMotion
        /// Your Blocks' footer (DS3.2).
        case yourBlocksFooter
        /// The Freeways section's header and footer (DS3.1).
        case freewaysHeader
        case freewaysFooter
        /// Rewind's card (DS3.5).
        case walksOnly
        /// Over the Progress chart and the bars (DS3.5).
        case blocksWalked
        /// The intro sheet (DS3.8).
        case introHeadline
        case introBody
        /// Export, Import and Clear History (DS3.8).
        case exportConfirmTitle
        case exportConfirmBody
        case importHeading
        case importOwnHistory
        case importFooter
        case clearHistoryConfirmTitle
        case clearHistoryConfirmTitleEveryRegion
        case clearHistoryConfirmBody

        // PR D: the rest of what driving makes untrue (DS2, DS3.8).

        /// The recorder card's and the intro's needs-Always line (New
        /// York: "Streets Walked needs location set to Always.").
        case needsAlwaysBody
        /// The calendar's footer (New York: "Miles count walking on
        /// streets"). Driven miles include freeways.
        case calendarFooter
        /// Under a month or a day with estimates: an imported ride with no
        /// Motion answer can only ever count as a walk.
        case estimates
        /// Import's no-store line and alert (New York: "Streets Walked
        /// isn't available right now.").
        case storeUnavailable
        /// Failure lines that said "Your walks are still saved.", in the
        /// off-street line's words (DS3.7).
        case streetMapUnavailable
        case countFailed
        case historyFailed
        /// The calendar's first read, with "…" (New York: "Finding your walks").
        case findingDays
        /// A day map's VoiceOver label: a day can hold a walk, a drive or both.
        case dayMapLabel
        /// The Settings menu's hints for the calendar, Export and Import.
        case calendarMenuHint
        case exportMenuHint
        case importMenuHint
        /// The rest of Import, after its heading (DS3.8).
        case importAddAction
        case importSaving
        case importSavingAnnouncement
        case importDone
        case importNothingNew
        case importNoWalks
        case importSaveFailure

        var copy: CopyString {
            switch self {
            case .needsAlwaysBody:
                CopyString(kind: .body, text: "Your Streets needs location set to Always. Your blocks stay.")
            case .calendarFooter:
                CopyString(
                    kind: .body,
                    text: "A block counts once a day. Miles count walking and driving on streets and freeways, "
                        + "repeats included. Days start at 4 a.m."
                )
            case .estimates: CopyString(kind: .body, text: "Some days are estimates. Rides may count as walks.")
            case .storeUnavailable: CopyString(kind: .body, text: "Your Streets isn't available right now.")
            case .streetMapUnavailable:
                CopyString(kind: .body, text: "The street map didn't load. Your history is still saved.")
            case .countFailed:
                CopyString(kind: .body, text: "Your blocks couldn't be counted. Your history is still saved.")
            case .historyFailed:
                CopyString(kind: .body, text: "Your days couldn't be loaded. Your history is still saved.")
            case .findingDays: CopyString(kind: .value, text: "Finding walks and drives")
            case .dayMapLabel: CopyString(kind: .body, text: "Map of this day.")
            case .calendarMenuHint:
                CopyString(kind: .body, text: "Shows the days you walked or drove, and your progress.")
            case .exportMenuHint: CopyString(kind: .body, text: "Saves your walks and drives to a file.")
            case .importMenuHint: CopyString(kind: .body, text: "Adds walks and drives from a file.")
            case .importAddAction: CopyString(kind: .label, text: "Add Walks and Drives")
            case .importSaving: CopyString(kind: .value, text: "Adding walks and drives")
            case .importSavingAnnouncement: CopyString(kind: .body, text: "Adding walks and drives.")
            case .importDone: CopyString(kind: .body, text: "Your walks and drives are in.")
            case .importNothingNew:
                CopyString(kind: .body, text: "Every walk and drive in it is already on this phone.")
            case .importNoWalks: CopyString(kind: .body, text: "This file has no walks or drives in it.")
            case .importSaveFailure: CopyString(kind: .body, text: "Those walks and drives didn't save. Try again.")
            case .featureTitle: CopyString(kind: .label, text: "Your Streets")
            case .calendarTitle: CopyString(kind: .label, text: "Walks and Drives")
            case .showCalendar: CopyString(kind: .label, text: "Show Walks and Drives")
            case .zeroBody: CopyString(kind: .body, text: "Walk or drive somewhere. This fills in on its own.")
            case .offStreet:
                CopyString(kind: .body, text: "Blocks aren't counted here yet. Your history is still saved.")
            case .drivesNeedMotion: CopyString(kind: .body, text: "Drives aren't counted without Motion & Fitness.")
            case .yourBlocksFooter:
                CopyString(
                    kind: .body,
                    text: "A block counts once you've walked or driven most of it. A block walked and driven counts "
                        + "once. Your history stays on this phone unless you share a walk."
                )
            case .freewaysHeader: CopyString(kind: .label, text: "Freeways")
            case .freewaysFooter: CopyString(kind: .body, text: "Each direction counts.")
            case .walksOnly: CopyString(kind: .body, text: "Walks only for now.")
            case .blocksWalked: CopyString(kind: .value, text: "Blocks walked")
            case .introHeadline: CopyString(kind: .title, text: "The blocks you walk and drive, drawn in.")
            case .introBody:
                CopyString(
                    kind: .body,
                    text: "Recording is off by default. Walk or drive most of a block with recording on, and it "
                        + "appears on your map. Nothing leaves this phone unless you share a walk."
                )
            case .exportConfirmTitle: CopyString(kind: .title, text: "Export your walks and drives?")
            case .exportConfirmBody:
                CopyString(
                    kind: .body,
                    text: "The file holds everywhere you walked and drove and when, to the second. It isn't locked. "
                        + "Anyone who gets it can read it."
                )
            case .importHeading: CopyString(kind: .title, text: "Add walks and drives from this file?")
            case .importOwnHistory: CopyString(kind: .body, text: "Only add a file of your own walks and drives.")
            case .importFooter:
                CopyString(kind: .body, text: "Walks and drives recorded on two phones can count distance twice.")
            case .clearHistoryConfirmTitle: CopyString(kind: .title, text: "Delete your walks and drives?")
            case .clearHistoryConfirmTitleEveryRegion:
                CopyString(kind: .title, text: "Delete walks and drives in every region?")
            case .clearHistoryConfirmBody:
                CopyString(kind: .body, text: "Your saved walks, drives and block counts go. This can't be undone.")
            }
        }

        /// The text with a trailing "…" (a status still in progress). The
        /// voice rules check it without.
        var withTrailingEllipsis: String {
            copy.text + "\u{2026}"
        }
    }

    /// `newYork` in the New York voice, `soCal`'s text in the Southern
    /// California one and its Bay Area text (`SoCal.bayArea`, #252 eng E3)
    /// in the Bay Area's: a string driving makes untrue changes only there.
    static func voiced(_ newYork: CopyString, _ soCal: SoCal, in voice: RegionVoice) -> CopyString {
        switch voice {
        case .newYork: newYork
        case .southernCalifornia: soCal.copy
        case .bayArea: soCal.bayArea
        }
    }

    /// Your Blocks' failure lines in a region's voice (#251 PR D): "Your
    /// history is still saved." in Los Angeles County, as the off-street
    /// line says it (DS3.7). Every other line is the same in both.
    static func yourBlocksLine(_ line: YourBlocks, in voice: RegionVoice) -> CopyString {
        switch line {
        case .streetMapUnavailable: voiced(line.copy, .streetMapUnavailable, in: voice)
        case .countFailed: voiced(line.copy, .countFailed, in: voice)
        default: line.copy
        }
    }

    /// `voiced` for one of `AppCopy`'s own cases.
    static func voiced(_ newYork: AppCopy, _ soCal: SoCal, in voice: RegionVoice) -> CopyString {
        voiced(newYork.copy, soCal, in: voice)
    }
}

// MARK: - Counts with driving (#251 DS3.1, DS3.2, DS3.4)

/// Counts are data, so these are templates; `AppCopyVoiceTests` runs them
/// over zero, one and many.
nonisolated extension AppCopy {
    /// A row's second line's parts (DS3.2): "212 walked", "1,904 driven",
    /// joined by the Your Walks separator in `textMuted`.
    static func modeCountParts(walked: Int, driven: Int) -> (walked: CopyString, driven: CopyString) {
        (
            CopyString(kind: .value, text: "\(groupedCount(walked)) walked"),
            CopyString(kind: .value, text: "\(groupedCount(driven)) driven")
        )
    }

    /// The second line as shown: "212 walked · 1,904 driven".
    static func modeCountLine(walked: Int, driven: Int) -> String {
        let parts = modeCountParts(walked: walked, driven: driven)
        return parts.walked.text + walksSeparator + parts.driven.text
    }

    /// A freeway in a region's voice: the Southern California way (DS2),
    /// "the 5", "the 405"; in the Bay Area the bare number (#252 design
    /// DS2), "280", "101". New York City has no freeways; it reads the
    /// Southern California form, never shown. Lowercase mid-list by design,
    /// so a plain template held to the five global voice rules, not a value.
    static func freewayName(_ routeID: UInt16, in voice: RegionVoice = .southernCalifornia) -> String {
        switch voice {
        case .newYork, .southernCalifornia: "the \(routeID)"
        case .bayArea: "\(routeID)"
        }
    }

    /// A freeway row's count (DS3.1): "31 of 96 miles", "0 of 96 miles",
    /// "0.3 of 4.2 miles": one decimal under 10, whole from 10, rounded
    /// down for the miles driven so a part never reads as the whole. A
    /// drive that rounds down to zero reads "Under 0.1 of 4.2 miles", as a
    /// distance under a tenth reads "Under 0.1 miles" (#249 DS4.5); nothing
    /// driven stays "0 of 4.2 miles". Past a value's four words, so a plain
    /// template held to the five global voice rules.
    static func freewayMiles(drivenMeters: Double, totalMeters: Double) -> String {
        var driven = freewayMilesText(drivenMeters / BlockDistance.metersPerMile, rule: .down)
        if drivenMeters > 0, driven == "0" { driven = "Under 0.1" }
        let total = freewayMilesText(totalMeters / BlockDistance.metersPerMile, rule: .toNearestOrAwayFromZero)
        return "\(driven) of \(total) miles"
    }

    /// The row's one VoiceOver element (DS3.9): "the 405, 31 of 96 miles,
    /// 32 percent"; "280, 31 of 96 miles, 32 percent" in the Bay Area.
    static func freewayRowLabel(
        _ routeID: UInt16, drivenMeters: Double, totalMeters: Double, in voice: RegionVoice = .southernCalifornia
    ) -> String {
        // Mid-list, so "under 0.1", as "less than 0.1 percent".
        let shown = freewayMiles(drivenMeters: drivenMeters, totalMeters: totalMeters)
        let miles = shown.hasPrefix("Under ") ? "under " + shown.dropFirst(6) : shown
        let percent = AreaProgress.percent(walked: Int(drivenMeters.rounded(.down)), total: Int(totalMeters.rounded()))
        return "\(freewayName(routeID, in: voice)), \(miles), \(spokenPercent(percent))"
    }

    private static func freewayMilesText(_ miles: Double, rule: FloatingPointRoundingRule) -> String {
        let places = miles < 10 ? 10.0 : 1.0
        let value = (miles * places).rounded(rule) / places
        return value.formatted(
            .number.precision(.fractionLength(0 ... 1)).grouping(.automatic).locale(Locale(identifier: "en_US"))
        )
    }

    /// A day's line per mode in a region with driving (DS3.4): "14 blocks
    /// walked, 1.4 miles", "212 blocks driven, 18 miles", "1 block walked,
    /// less than 0.1 miles". A line of data longer than a value's four
    /// words, so a plain template held to the five global voice rules.
    static func walkDayModeLine(_ summary: WalkedDaySummary, mode: TravelMode) -> String {
        let count = summary.walkedIDs.count
        let blocks = count == 1 ? "1 block" : "\(groupedCount(count)) blocks"
        let verb = mode == .walking ? "walked" : "driven"
        var distance = walkDayDistance(meters: summary.meters).text
        if distance == YourWalks.underATenthOfAMile.copy.text { distance = "less than 0.1 miles" }
        return "\(blocks) \(verb), \(distance)"
    }

    /// A day's one VoiceOver element naming both modes (DS3.4): "Tuesday,
    /// November 3, 14 blocks walked, 1.4 miles, 212 blocks driven, 18
    /// miles.", with "today" and "estimate" as `walkDayLabel` places them.
    static func walkDayModesLabel(
        day: WalkedDayKey,
        walked: WalkedDaySummary?,
        driven: WalkedDaySummary?,
        isToday: Bool,
        isEstimate: Bool
    ) -> CopyString {
        var parts = [walkDayDate(day).text]
        if isToday { parts.append("today") }
        for (summary, mode) in [(walked, TravelMode.walking), (driven, .driving)] {
            guard let summary, summary.isWalked else { continue }
            parts.append(walkDayModeLine(summary, mode: mode))
        }
        if isEstimate { parts.append("estimate") }
        return CopyString(kind: .body, text: parts.joined(separator: ", ") + ".")
    }
}

// MARK: - Import in a region's voice (#251 DS3.8, PR D)

nonisolated extension AppCopy.HistoryImport {
    /// The Los Angeles County twin of a string that says only walks, or
    /// `nil` where the string is true for a driver as it stands. "This
    /// isn't a walk history file." keeps its words: it names the file
    /// Export makes, whose name says walk history in every region.
    var soCal: AppCopy.SoCal? {
        switch self {
        case .menuHint: .importMenuHint
        case .heading: .importHeading
        case .ownWalks: .importOwnHistory
        case .footer: .importFooter
        case .addAction: .importAddAction
        case .saving: .importSaving
        case .savingAnnouncement: .importSavingAnnouncement
        case .done: .importDone
        case .showYourWalks: .showCalendar
        case .nothingNewBody: .importNothingNew
        case .noWalks: .importNoWalks
        case .saveFailure: .importSaveFailure
        case .storeUnavailable: .storeUnavailable
        default: nil
        }
    }

    /// `copy` in a region's voice: New York's text unchanged.
    func copy(in voice: RegionVoice) -> CopyString {
        guard let soCal else { return copy }
        return AppCopy.voiced(copy, soCal, in: voice)
    }
}

nonisolated extension HistoryImportMessage {
    /// `copy` in a region's voice (#251 PR D).
    func copy(in voice: RegionVoice) -> CopyString {
        switch self {
        case .noWalks: AppCopy.HistoryImport.noWalks.copy(in: voice)
        case .storeUnavailable: AppCopy.HistoryImport.storeUnavailable.copy(in: voice)
        case .countFailed: AppCopy.yourBlocksLine(.countFailed, in: voice)
        default: copy
        }
    }
}
