import Foundation

// MARK: - Your Blocks (#108 PR 2, design D5 to D8, D11)

nonisolated extension AppCopy {
    /// The Your Blocks strings. A nested enum rather than more `AppCopy`
    /// cases because `AppCopy`'s body sits at SwiftLint's type length; it
    /// keeps the same contract: one case per string, an exhaustive `copy`,
    /// and `allCases` in `AppCopyVoiceTests`.
    nonisolated enum YourBlocks: CaseIterable, Hashable, Sendable {
        /// The sheet's title, and the map's Streets Walked button's VoiceOver
        /// label on its progress face (#213).
        case title
        /// The progress face's VoiceOver hint (design D11, #213), the same in
        /// every region (#249 DS4.6).
        case buttonHint
        case newYorkCity, manhattan, brooklyn, queens, bronx, statenIsland
        /// The map button's scope labels (#213 PR 2): one borough, or the
        /// city when the camera shows none or more than one.
        case newYorkCityShort, manhattanShort, brooklynShort, queensShort, bronxShort, statenIslandShort
        /// Region 2 and its Lancaster area (#249). "Los Angeles County" is
        /// the region's name, its total row and its button's place since
        /// #251 PR C (design DS3.2, DS3.3); Lancaster's row and its "AV"
        /// scope (#249 DS1) sit under it.
        case losAngelesCounty, lancaster, lancasterShort
        /// The county's map-button label, "LA" (#251 design DS3.3).
        case losAngelesCountyShort
        /// Region 3 (#252 design DS2, DS3): "The Bay" names the region (its
        /// total row, the share form's place, Clear History's list) and the
        /// blocks outside its two listed cities; "BAY", "SF" and "CV" are
        /// the map button's labels.
        case theBay, theBayShort, sanFrancisco, sanFranciscoShort, castroValley, castroValleyShort
        /// Your Blocks outside every region (#249 design DS3), in the status
        /// section's place for a failure; `.primary`, no symbol, no action.
        case notCountedHere
        /// The map button's symbol face: VoiceOver label is `StreetsWalkedIntro.title`.
        case introButtonHint
        /// Appended to the map button's VoiceOver value while paused.
        case recordingPausedValue
        case footer
        /// Shown with a trailing ellipsis (`withTrailingEllipsis`), 0.5s into
        /// a first count (design D8).
        case countingStatus
        /// The status section's line while recording (#213 PR 3).
        case recordingOn
        case recordingOff
        /// Recording's intent is on but a problem pauses it (#123 DS3).
        case recordingPaused
        /// The street data did not load (eng R5, design D8); `.primary`.
        case streetMapUnavailable
        /// The first count failed twice (#113 item 5); `.primary`, in the
        /// street-map failure's place.
        case countFailed
        case motionDenied
        /// The Motion & Fitness row for people already recording (design D6).
        case allowMotionAccess
        case openSettings

        var copy: CopyString {
            switch self {
            case .title: CopyString(kind: .label, text: "Your Blocks")
            case .buttonHint: CopyString(kind: .body, text: "Shows your block counts.")
            case .newYorkCityShort: CopyString(kind: .value, text: "NYC")
            case .manhattanShort: CopyString(kind: .value, text: "MN")
            case .brooklynShort: CopyString(kind: .value, text: "BK")
            case .queensShort: CopyString(kind: .value, text: "QN")
            case .bronxShort: CopyString(kind: .value, text: "BX")
            case .statenIslandShort: CopyString(kind: .value, text: "SI")
            case .introButtonHint: CopyString(kind: .body, text: "Explains how recording works.")
            case .recordingPausedValue: CopyString(kind: .value, text: "Recording paused")
            case .newYorkCity: CopyString(kind: .value, text: "New York City")
            case .manhattan: CopyString(kind: .value, text: "Manhattan")
            case .brooklyn: CopyString(kind: .value, text: "Brooklyn")
            case .queens: CopyString(kind: .value, text: "Queens")
            case .bronx: CopyString(kind: .value, text: "Bronx")
            case .statenIsland: CopyString(kind: .value, text: "Staten Island")
            case .losAngelesCounty: CopyString(kind: .value, text: "Los Angeles County")
            case .lancaster: CopyString(kind: .value, text: "Lancaster")
            case .lancasterShort: CopyString(kind: .value, text: "AV")
            case .losAngelesCountyShort: CopyString(kind: .value, text: "LA")
            case .theBay: CopyString(kind: .value, text: "The Bay")
            case .theBayShort: CopyString(kind: .value, text: "BAY")
            case .sanFrancisco: CopyString(kind: .value, text: "San Francisco")
            case .sanFranciscoShort: CopyString(kind: .value, text: "SF")
            case .castroValley: CopyString(kind: .value, text: "Castro Valley")
            case .castroValleyShort: CopyString(kind: .value, text: "CV")
            case .notCountedHere:
                CopyString(kind: .body, text: "Blocks aren't counted here yet. Your walks are still saved.")
            case .footer:
                CopyString(
                    kind: .body,
                    text: "A block counts once you've walked most of it. "
                        + "Your walks stay on this phone unless you share one."
                )
            case .countingStatus: CopyString(kind: .value, text: "Counting your blocks")
            case .recordingOn: CopyString(kind: .body, text: "Recording is on.")
            case .recordingOff: CopyString(kind: .body, text: "Recording is off. Your blocks stay.")
            case .recordingPaused: CopyString(kind: .body, text: "Recording is paused. Your blocks stay.")
            case .streetMapUnavailable:
                CopyString(kind: .body, text: "The street map didn't load. Your walks are still saved.")
            case .countFailed:
                CopyString(kind: .body, text: "Your blocks couldn't be counted. Your walks are still saved.")
            case .motionDenied:
                CopyString(kind: .body, text: "Without Motion & Fitness, rides are filtered by speed only.")
            case .allowMotionAccess: CopyString(kind: .label, text: "Allow Motion Access")
            case .openSettings: CopyString(kind: .label, text: "Open Settings")
            }
        }

        /// The text with a trailing "…" (a status still in progress). The
        /// voice rules check it without.
        var withTrailingEllipsis: String {
            copy.text + "\u{2026}"
        }

        /// A place's name in the sheet: the region (`nil`), or one of its
        /// areas. The catalog holds these strings' text (`RegionCatalog`).
        static func place(_ area: Area?, in region: Region) -> String {
            area?.name ?? region.placeName
        }

        /// A scope's label on the map button: MN, BK, QN, BX, SI, or the
        /// region's own (NYC, AV) for `nil`.
        static func shortPlace(_ area: Area?, in region: Region) -> String {
            area?.shortName ?? region.placeShortName
        }
    }
}

/// Counts are data, so these are templates; the voice test runs them over
/// fixtures covering zero, one (the "<0.1%" band), a decimal, a whole percent and a full borough.
nonisolated extension AppCopy {
    /// A borough row's count (design D7): "412 of 9,300 blocks",
    /// "0 of 9,300 blocks".
    static func boroughBlockCount(walked: Int, total: Int) -> CopyString {
        CopyString(kind: .value, text: "\(grouped(walked)) of \(grouped(total)) blocks")
    }

    /// The citywide row's count (design D7) in two parts, the walked count
    /// and the total, which the sheet sets in `textMuted`: ("412 blocks",
    /// "of 99,360"), ("1 block", "of 99,360").
    static func citywideBlockCountParts(walked: Int, total: Int) -> (walked: String, total: String) {
        (walked == 1 ? "1 block" : "\(grouped(walked)) blocks", "of \(grouped(total))")
    }

    /// Both parts as one string, the form the voice test checks:
    /// "412 blocks of 99,360".
    static func citywideBlockCount(walked: Int, total: Int) -> CopyString {
        let parts = citywideBlockCountParts(walked: walked, total: total)
        return CopyString(kind: .value, text: "\(parts.walked) \(parts.total)")
    }

    /// A row's one VoiceOver element (design D11): "Manhattan, 412 of 9,300
    /// blocks, 4.4 percent.", "Queens, 3 of 37,882 blocks, less than 0.1
    /// percent.", or, while the first count runs, "Manhattan, counting.".
    ///
    /// In a region with driving (#251 DS3.2) the count is blocks walked or
    /// driven, and the second line follows: "Lancaster, 2,116 of 8,112
    /// blocks, 26 percent, 212 walked, 1,904 driven.".
    static func yourBlocksRowLabel(
        _ area: Area?,
        in region: Region,
        walked: Int?,
        total: Int?,
        modes: YourBlocksContent.ModeLine? = nil
    ) -> CopyString {
        let name = YourBlocks.place(area, in: region)
        guard let walked, let total else {
            return CopyString(kind: .body, text: "\(name), \(countingSpoken).")
        }
        let percent = spokenPercent(AreaProgress.percent(walked: walked, total: total))
        let counts = "\(name), \(grouped(walked)) of \(grouped(total)) blocks, \(percent)"
        guard let modes else { return CopyString(kind: .body, text: counts + ".") }
        let parts = modeCountParts(walked: modes.walked, driven: modes.driven)
        return CopyString(kind: .body, text: "\(counts), \(parts.walked.text), \(parts.driven.text).")
    }

    /// The trailing percent (#213, owner decision 2026-11-30): "0%", "<0.1%",
    /// one decimal under 10% ("3.2%"), a whole number from 10% ("10%"), all
    /// rounded down, with a fixed "." like the app's other figures. A numeral
    /// with its sign, not voice: the spoken form is `spokenPercent`.
    static func percentText(_ percent: AreaProgress.Percent) -> String {
        switch percent {
        case .zero: "0%"
        case .lessThanTenth: "<0.1%"
        case .tenths(let tenths): "\(tenths / 10).\(tenths % 10)%"
        case .whole(let whole): "\(whole)%"
        }
    }

    /// What VoiceOver hears for a percent: "0 percent", "less than 0.1
    /// percent", "3.2 percent", "10 percent".
    static func spokenPercent(_ percent: AreaProgress.Percent) -> String {
        switch percent {
        case .lessThanTenth: "less than 0.1 percent"
        default: String(percentText(percent).dropLast()) + " percent"
        }
    }

    /// What a value shows while the first count runs (design D8). A glyph,
    /// not voice: VoiceOver hears `countingSpoken` (`yourBlocksRowLabel`,
    /// `streetsWalkedButtonValue`).
    static let countingPlaceholder = "\u{2014}"

    /// What VoiceOver hears for "—": a fragment inside a template, lowercase
    /// mid-sentence, so not a `CopyString` of its own (the value kind never
    /// starts lowercase).
    static let countingSpoken = "counting"

    /// The map's Streets Walked button's VoiceOver value (#213 design review,
    /// "VoiceOver"): "Brooklyn, 3.2 percent", "New York City, counting" while
    /// the first count runs (`percent` nil), with ", Recording paused" while
    /// paused. A spoken list, not a sentence or a short value, so a plain
    /// template: `AppCopyVoiceTests` holds it to the five global voice rules.
    static func streetsWalkedButtonValue(
        _ area: Area?, in region: Region, percent: AreaProgress.Percent?, isPaused: Bool
    ) -> String {
        let place = YourBlocks.place(area, in: region)
        let amount = percent.map(spokenPercent) ?? countingSpoken
        let paused = YourBlocks.recordingPausedValue.copy.text
        return isPaused ? "\(place), \(amount), \(paused)" : "\(place), \(amount)"
    }

    /// Grouped in a fixed `en_US` locale (the app is English-only): "9,300".
    private static func grouped(_ count: Int) -> String {
        count.formatted(.number.grouping(.automatic).locale(Locale(identifier: "en_US")))
    }
}
