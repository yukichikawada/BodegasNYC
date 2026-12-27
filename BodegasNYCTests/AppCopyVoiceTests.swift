//
//  AppCopyVoiceTests.swift
//  BodegasNYCTests
//
//  The spec's eight voice rules, checked mechanically over every shipped
//  `AppCopy` string plus the search-title template. Each rule is a pure
//  predicate over `CopyString` (`VoiceRule.passes`), so the planted-violation
//  tests at the bottom can feed it strings that must fail.
//
//  protects: the voice rules hold for every shipped string.
//  fails_when: any CopyString carries `!`, an emoji, we/our/us, the app's
//  name, an em dash, or breaks its kind's length or ending rule (a `.value`
//  with a period, more than four words, or a leading lowercase letter).
//  no_claim: tone quality; only the mechanical rules.
//

import Foundation
import Testing

@testable import BodegasNYC

enum VoiceRule: CaseIterable, CustomTestStringConvertible {
    case noExclamation
    case noEmoji
    case noFirstPersonPlural
    case noAppName
    case noEmDash
    case titleShape
    case bodyShape
    case labelShape
    case valueShape

    var testDescription: String { "\(self)" }

    // "per" since #188 DS9 ("Blocks per Day").
    private static let minorWords: Set<String> = ["a", "an", "the", "of", "on", "in", "to", "and", "or", "per"]
    private static let sentenceEndings = [".", "?", ".\u{201D}"]

    private static func words(_ text: String) -> [Substring] {
        text.split(whereSeparator: \.isWhitespace)
    }

    private static func endsAsSentence(_ text: String) -> Bool {
        sentenceEndings.contains { text.hasSuffix($0) }
    }

    /// True when `copy` satisfies this rule. Rules 6-9 pass vacuously for
    /// strings of another kind.
    func passes(_ copy: CopyString) -> Bool {
        let text = copy.text
        switch self {
        case .noExclamation:
            return !text.contains("!")
        case .noEmoji:
            return !text.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.value == 0xFE0F }
        case .noFirstPersonPlural:
            return text.firstMatch(of: /\b(we|we're|we've|our|us)\b/.ignoresCase()) == nil
        case .noAppName:
            return !text.localizedCaseInsensitiveContains("BodegasNYC")
                && !text.localizedCaseInsensitiveContains("My Bodegas")
        case .noEmDash:
            return !text.contains("\u{2014}")
        case .titleShape:
            guard copy.kind == .title else { return true }
            return Self.words(text).count <= 8 && Self.endsAsSentence(text)
        case .bodyShape:
            guard copy.kind == .body else { return true }
            return Self.words(text).count <= 30 && Self.endsAsSentence(text)
        case .labelShape:
            guard copy.kind == .label else { return true }
            let words = Self.words(text)
            guard !words.isEmpty, words.count <= 5 else { return false }
            guard let last = text.last, last.isLetter || last.isNumber else { return false }
            return words.enumerated().allSatisfy { index, word in
                if index > 0, Self.minorWords.contains(String(word)) { return true }
                // A numeral has no case: "Retry 2" is Title Case (#107).
                return word.first?.isUppercase == true || word.first?.isNumber == true
            }
        case .valueShape:
            // A data fragment (#68): 1 to 4 words, ends in a letter, a digit
            // or a closing parenthesis ("Version 1.1.0 (4)", #191), so no
            // period, never starts lowercase; no Title Case rule.
            guard copy.kind == .value else { return true }
            let words = Self.words(text)
            guard !words.isEmpty, words.count <= 4 else { return false }
            guard let last = text.last, last.isLetter || last.isNumber || last == ")" else { return false }
            return text.first?.isLowercase != true
        }
    }
}

struct AppCopyVoiceTests {
    static let shippedCopy: [CopyString] =
        AppCopy.allCases.map(\.copy) + [
            AppCopy.noSearchMatchesTitle("Deli"),
            AppCopy.addedAnnouncement(name: "Deli"),
            AppCopy.showOnMapAnnouncement(name: "Deli")
        ] + distanceFixtures.flatMap { [AppCopy.distanceValue($0), AppCopy.distanceFromYou($0)] }
        + photoPositionFixtures.flatMap { index, count in
            [
                AppCopy.photoCounter(index: index, count: count),
                AppCopy.photoPositionLabel(index: index, count: count),
                AppCopy.photoPageAnnouncement(index: index, count: count)
            ]
        }
        + uploadCountFixtures.flatMap { count in
            [
                AppCopy.retryCountLabel(count),
                AppCopy.captionFieldLabel(index: count - 1),
                AppCopy.uploadProgress(index: count - 1, count: 10),
                AppCopy.photosUnloadable(count),
                AppCopy.photosUnloadableTitle(count),
                AppCopy.discardPhotosTitle(count),
                AppCopy.uploadPassFailed(uploaded: count, failed: 1),
                AppCopy.uploadPassFailed(uploaded: 0, failed: count)
            ]
        }
        + [120, 140, 141].map { AppCopy.captionCount($0, limit: 140) }
        + AppCopy.YourBlocks.allCases.map(\.copy)
        + AppCopy.MapButtons.allCases.map(\.copy)
        + AppCopy.Recorder.allCases.map(\.copy)
        + AppCopy.StreetsWalkedIntro.allCases.map(\.copy)
        + AppCopy.Account.allCases.map(\.copy)
        + [AppVersion(version: "1.1.0", build: "4"), AppVersion(infoDictionary: nil)].flatMap {
            [AppCopy.Account.version($0), AppCopy.Account.versionSpoken($0)]
        }
        + AppCopy.Telemetry.allCases.map(\.copy)
        + AppCopy.YourWalks.allCases.map(\.copy)
        + yourWalksCopy
        + walkProgressCopy
        + walkBarsCopy
        + AppCopy.ShareWalk.allCases.map(\.copy)
        + sharedWalkCopy
        + AppCopy.ReceivedWalk.allCases.map(\.copy)
        + receivedWalkCopy
        + AppCopy.HistoryFile.allCases.map(\.copy)
        + [2, 3, 1_204].map(AppCopy.historyFileParts)
        + AppCopy.HistoryImport.allCases.map(\.copy)
        + [1, 2, 84, 1_204].map(AppCopy.historyImportDays)
        + AppCopy.Rewind.allCases.map(\.copy)
        + AppCopy.SoCal.allCases.map(\.copy) // #251 PR C
        + AppCopy.Milestones.allCases.map(\.copy) // #280 PR 2; templates in `MilestonesContentTests`
        + AppCopy.MilestoneNotifications.allCases.map(\.copy) // #280 PR 4; text in `MilestoneNotificationTests`
        + AppCopy.Neighborhoods.allCases.map(\.copy) // #297 PR 2; templates in `NeighborhoodsScreenTests`
        + AppCopy.MilestoneMoment.allCases.map(\.copy) // #280 PR 3; templates in `MilestoneMomentTests`
        + rewindCopy
        + yourBlocksFixtures.flatMap { walked, total in
            [
                AppCopy.boroughBlockCount(walked: walked, total: total),
                AppCopy.citywideBlockCount(walked: walked, total: total)
            ] + yourBlocksPlaces.flatMap { borough in
                [
                    AppCopy.yourBlocksRowLabel(borough, in: .newYorkCity, walked: walked, total: total),
                    AppCopy.yourBlocksRowLabel(borough, in: .newYorkCity, walked: nil, total: nil)
                ]
            }
        }

    /// Your Walks' templates (#170 PR 1) over zero, one and many, both ends
    /// of a year, today and estimate.
    static let yourWalksCopy: [CopyString] = {
        let days = [WalkedDayKey(value: 20261103), WalkedDayKey(value: 20251231), WalkedDayKey(value: 20270101)]
        let summaries = [
            WalkedDaySummary(day: days[0], walkedIDs: Set(1 ... 14), newCount: 9, meters: 2_253),
            WalkedDaySummary(day: days[1], walkedIDs: [1], newCount: 0, meters: 60),
            WalkedDaySummary(day: days[1], walkedIDs: [1, 2], newCount: 1, meters: 200),
            WalkedDaySummary(day: days[2], walkedIDs: Set(1 ... 1_204), newCount: 1_204, meters: 160_934)
        ]
        let counts = [0, 1, 8, 1_204]
        return days.flatMap { day in
            [
                AppCopy.walkMonthTitle(day), AppCopy.walkDayTitle(day), AppCopy.walkDayDate(day),
                AppCopy.walkPlainDayLabel(day, isToday: false), AppCopy.walkPlainDayLabel(day, isToday: true)
            ]
        }
        + counts.flatMap { count in
            [
                AppCopy.walkMonthDays(count), AppCopy.walkMonthNewBlocks(count),
                AppCopy.walkDayBlocks(count), AppCopy.walkDayNew(count)
            ]
        }
        + summaries.flatMap { summary in
            [
                AppCopy.walkDaySummary(summary),
                AppCopy.walkDayDistance(meters: summary.meters),
                AppCopy.walkDayLabel(summary, isToday: false, isEstimate: false),
                AppCopy.walkDayLabel(summary, isToday: true, isEstimate: true)
            ]
        }
    }()

    /// Rewind's templates (#220): the date line on today, in this year and
    /// in another; the spoken value over zero, one and many, new or not,
    /// estimated or not, today or not; every ruler label. The count line
    /// runs past a value's four words and is checked in `WalkRewindTests`.
    static let rewindCopy: [CopyString] = {
        let today = WalkedDayKey(value: 20261130)
        let days = [today, WalkedDayKey(value: 20261120), WalkedDayKey(value: 20251231)]
        let labels: [WalkRewindTick.Label] = [.today, .month, .year, .dayNumber]
        return days.map { AppCopy.rewindDateLine($0, today: today) }
            + days.flatMap { day in
                [(0, 0, false), (1, 1, true), (1_204, 9, true), (1_204, 0, false)].map { count, new, estimate in
                    AppCopy.rewindSpokenValue(day, today: today, count: count, new: new, isEstimate: estimate)
                }
            }
            + labels.map { AppCopy.rewindTickLabel($0, day: WalkedDayKey(value: 20270101)) }
            + [AppCopy.rewindTickLabel(.dayNumber, day: WalkedDayKey(value: 20261122))]
    }()

    /// Your Walks' Progress templates (#170 PR 2): every range's names,
    /// second line and VoiceOver values over zero, one and many blocks, and
    /// every axis label style.
    static let walkProgressCopy: [CopyString] = {
        let today = WalkedDayKey(value: 20261117)
        let points = [
            WalkedHistory.CumulativePoint(day: today.advanced(by: -40, in: .newYork), count: 1),
            WalkedHistory.CumulativePoint(day: today.advanced(by: -2, in: .newYork), count: 1_204)
        ]
        let history = WalkedHistory(days: [], cumulative: points, estimatedThroughDay: nil, version: 1)
        let progress = WalkProgress(history: history, citywideWalked: 1_204, today: today)
        let styles: [WalkProgressSlice.TickStyle] = [.weekday, .monthDay, .month, .year]
        return WalkProgressRange.allCases.flatMap { range in
            let slice = progress.slice(range)
            return [
                AppCopy.walkRangeShort(range), AppCopy.walkRangeSpoken(range), AppCopy.walkProgressSummary(slice)
            ] + [0, 1, 1_204].map { AppCopy.walkProgressRestValue(headline: $0, slice: slice) }
        }
        + [0, 1, 1_204].map { AppCopy.walkProgressValue(count: $0, day: today) }
        + styles.map { AppCopy.walkChartAxisLabel(today, style: $0) }
    }()

    /// The Progress bars' slices (#188): every unit, a cross-month and a
    /// cross-year span, whole and clipped months and years, zero, one and
    /// many blocks, with and without new ones.
    static let walkBarsSamples: [WalkDailyBars] = {
        func bars(_ start: Int, _ days: Int, walked: Int, new: Int) -> WalkDailyBars {
            WalkDailyBars(
                start: WalkedDayKey(value: start),
                walked: (0 ..< days).map { $0 % 3 == 0 ? walked : 0 },
                new: (0 ..< days).map { $0 % 3 == 0 ? new : 0 },
                firstWeekday: 1
            )
        }
        return [
            bars(20261111, 7, walked: 1, new: 1), bars(20261219, 30, walked: 1_204, new: 0),
            bars(20261201, 40, walked: 3, new: 1), bars(20260820, 90, walked: 5, new: 2),
            bars(20251118, 365, walked: 14, new: 9),
            bars(20230601, 1_200, walked: 2, new: 2)
        ]
    }()

    /// Every bar template over `walkBarsSamples`: headings, labels, rest
    /// values over every range (an empty one included), counts and spoken
    /// values; the dates, which can pass four words, are checked apart.
    static let walkBarsCopy: [CopyString] = {
        let units: [WalkDailyBars.Unit] = [.day, .week, .month, .year]
        let empty = WalkProgress(history: .empty, citywideWalked: nil, today: WalkedDayKey(value: 20261117))
        let walked = WalkProgress(
            history: WalkedHistory(
                days: [WalkedDaySummary(day: WalkedDayKey(value: 20261110), walkedIDs: [1, 2], newCount: 1, meters: 50)],
                cumulative: [WalkedHistory.CumulativePoint(day: WalkedDayKey(value: 20261110), count: 1)],
                estimatedThroughDay: nil,
                version: 1
            ),
            citywideWalked: nil,
            today: WalkedDayKey(value: 20261117)
        )
        let slices = WalkProgressRange.allCases.flatMap { [empty.slice($0), walked.slice($0)] }
        return units.flatMap { [AppCopy.walkBarsHeading($0), AppCopy.walkBarsChartLabel($0)] }
            + slices.map(AppCopy.walkBarsRestValue)
            + slices.compactMap(AppCopy.walkBarsEmptyLine)
            + [(0, 0), (1, 0), (1, 1), (1_204, 1_204)].map { AppCopy.walkBarCounts(total: $0, new: $1) }
            + walkBarsSamples.flatMap { bars in bars.buckets.map { AppCopy.walkBarSpokenValue($0, in: bars) } }
    }()

    /// Every bar's dates over `walkBarsSamples`.
    static let walkBarDateCopy: [CopyString] = walkBarsSamples.flatMap { bars in
        bars.buckets.map { AppCopy.walkBarDates($0, in: bars) }
    }

    /// Share a Walk's walks (#177): one day, a week, across a month and
    /// across a year; zero, one and many blocks, new or not, estimated or not.
    static let sharedWalks: [SharedWalk] = [
        (20261103, 20261103, 1, 0, 60, false),
        (20261103, 20261109, 38, 6, 3_380, true),
        (20261128, 20261202, 1_204, 1_204, 160_934, false),
        (20261230, 20270102, 5_000, 1, 1_609, true)
    ].map { first, last, blocks, new, meters, estimate in
        SharedWalk(
            firstDay: WalkedDayKey(value: first),
            lastDay: WalkedDayKey(value: last),
            blockIDs: Set(1 ... UInt32(blocks)),
            meters: meters,
            newCount: new,
            isEstimate: estimate
        )
    }

    /// Share a Walk's templates (#177 DS7) that hold every rule: the text
    /// item and the picture's VoiceOver value over every range shape, and
    /// the one-day and same-month dates and titles (four words or fewer).
    static let sharedWalkCopy: [CopyString] = sharedWalks.flatMap { walk in
        [AppCopy.sharedWalkText(walk), AppCopy.sharedWalkPictureValue(walk)]
    } + sharedWalks.prefix(2).flatMap { walk in
        [AppCopy.sharedWalkDates(first: walk.firstDay, last: walk.lastDay), AppCopy.sharedWalkLinkTitle(walk)]
    }

    /// The Shared Walk sheet's templates (#177 PR 2, DS7) over the same
    /// walks: "6 new to them", the coverage line with one, some and
    /// grouped counts, and the map's VoiceOver value with and without
    /// "some blocks not shown".
    static let receivedWalkCopy: [CopyString] = sharedWalks.flatMap { walk in
        [
            AppCopy.sharedWalkNewToThem(walk.newCount),
            AppCopy.sharedWalkMapValue(walk, someNotShown: false),
            AppCopy.sharedWalkMapValue(walk, someNotShown: true),
            AppCopy.sharedWalkCoverage(shown: max(0, walk.blockCount - 1), of: walk.blockCount)
        ]
    }

    /// The cross-month and cross-year dates and titles ("Nov 28–Dec 2,
    /// 2026", "Walk, Dec 30, 2026–Jan 2, 2027"): data the design review set
    /// as `.value` (DS7) that runs to five or six words, past a value's
    /// four. Held to every other rule, and to the value shape's other
    /// parts, in `sharedWalkDatesPassEveryRuleButLength`.
    static let sharedWalkDateCopy: [CopyString] = sharedWalks.suffix(2).flatMap { walk in
        [AppCopy.sharedWalkDates(first: walk.firstDay, last: walk.lastDay), AppCopy.sharedWalkLinkTitle(walk)]
    }

    /// (walked, total) for Your Blocks (#108 PR 2, #213): zero, one (the
    /// "<0.1%" band), one decimal, a whole percent from 10%, grouped
    /// thousands, a full borough.
    static let yourBlocksFixtures: [(Int, Int)] = [
        (0, 9_300), (1, 9_300), (412, 9_300), (1_000, 9_300), (12_345, 99_360), (9_300, 9_300)
    ]

    /// The city (`nil`), then every borough.
    static let yourBlocksPlaces: [Area?] = [nil, .manhattan, .brooklyn, .queens, .bronx, .statenIsland]

    /// Counts in the upload sheet (#107 PR 2): one, a few, the 10-photo cap.
    static let uploadCountFixtures = [1, 2, 9, 10]

    /// (zero-based index, count): a lone photo, both ends, and two digits (#107).
    static let photoPositionFixtures: [(Int, Int)] = [(0, 1), (0, 3), (2, 3), (11, 12), (99, 120)]

    /// One per template branch (#68: spec, design D5/D6/D7): the corner,
    /// singular and plural blocks up to the 20-block cap, and miles with and
    /// without a decimal, singular, and grouped.
    static let distanceFixtures: [BlockDistance] = [
        .aroundTheCorner, .blocks(1), .blocks(2), .blocks(10), .blocks(20),
        .miles(0.55), .miles(1.0), .miles(1.0253), .miles(1.25), .miles(1.5), .miles(2.0), .miles(2.75),
        .miles(12.4), .miles(2450), .underATenthOfAMile
    ]

    @Test(arguments: VoiceRule.allCases)
    func everyShippedStringPasses(_ rule: VoiceRule) {
        for copy in Self.shippedCopy {
            #expect(rule.passes(copy), "\(rule) fails for \(copy.kind) \"\(copy.text)\"")
        }
    }

    /// protects=#177 DS7's long date ranges keep the voice rules (no
    /// exclamation, emoji, "we", app name or em dash; no period, no
    /// lowercase start) though they pass a value's four words, and nothing
    /// else gets that allowance; fails_when=a range gains a period, an em
    /// dash or the app's name, or the list grows past the two long shapes;
    /// no_claim=readability at that length (the design review chose it).
    @Test func sharedWalkDatesPassEveryRuleButLength() {
        #expect(Self.sharedWalkDateCopy.count == 4)
        for copy in Self.sharedWalkDateCopy {
            for rule in VoiceRule.allCases where rule != .valueShape {
                #expect(rule.passes(copy), "\(rule) fails for \"\(copy.text)\"")
            }
            #expect(copy.kind == .value)
            #expect(copy.text.last?.isNumber == true && copy.text.first?.isLowercase == false)
            #expect(copy.text.split(whereSeparator: \.isWhitespace).count <= 6)
        }
    }

    /// protects=#188 eng E11's bar dates keep the voice rules though a
    /// cross-year span ("Dec 27, 2026 – Jan 2, 2027") passes a value's four
    /// words, and every shorter shape stays within four; fails_when=a date
    /// gains a period, an em dash or a lowercase start, or a shape other
    /// than a cross-month or cross-year span runs long; no_claim=its fit on
    /// one line (the reserve and the AX5 capture).
    @Test func walkBarDatesPassEveryRuleButLength() {
        #expect(Self.walkBarDateCopy.count > 20)
        for copy in Self.walkBarDateCopy {
            for rule in VoiceRule.allCases where rule != .valueShape {
                #expect(rule.passes(copy), "\(rule) fails for \"\(copy.text)\"")
            }
            let words = copy.text.split(whereSeparator: \.isWhitespace).count
            #expect(copy.kind == .value)
            #expect(copy.text.last?.isNumber == true && copy.text.first?.isLowercase == false)
            #expect(words <= 7, "\"\(copy.text)\"")
            if words > 4 { #expect(copy.text.contains(AppCopy.walkSpanDash), "\"\(copy.text)\"") }
        }
        #expect(Self.walkBarDateCopy.contains { $0.text == "Dec 27, 2026 \u{2013} Jan 2, 2027" })
    }

    /// protects=Share a Walk's fixed strings are the design review's copy
    /// table (DS7, PR 2's consequence line, which names the link) with
    /// their kinds; fails_when=a string drifts, PR 1's picture-only wording
    /// returns, or a kind changes; no_claim=where each is shown (the views,
    /// UI tests).
    @Test func shareWalkCopyMatchesTheDesignTable() {
        typealias Share = AppCopy.ShareWalk
        let table: [(Share, CopyString.Kind, String)] = [
            (.title, .label, "Share a Walk"),
            (.entryHint, .body, "Picks days to send."),
            (.fromLabel, .label, "From"),
            (.toLabel, .label, "To"),
            (.shareAction, .label, "Share"),
            (.definition, .body, "Blocks count once across these days. Miles count walking on streets, repeats included."),
            (.consequenceWhatGoes, .body,
             "This sends a picture and a link with the blocks you walked on these days, the dates, counts and "
                + "distance. No times of day."),
            (.consequenceStartAndEnd, .body, "The map can show where your walks start and end."),
            (.consequencePassedOn, .body, "Anyone who gets it can pass it on. It can't be taken back."),
            (.noBlocks, .body, "No blocks counted on these days."),
            (.tooManyBlocks, .body, "Too many blocks to share at once. Pick fewer days."),
            (.makingPicture, .value, "Making the picture"),
            (.pictureFailed, .body, "The picture didn't come out. Try again."),
            (.estimate, .body, "Some of this is an estimate. Rides may be counted."),
            (.pictureLabel, .body, "Map of the walk you're sharing."),
            (.zoomIn, .label, "Zoom In"),
            (.zoomOut, .label, "Zoom Out"),
            (.showWholeWalk, .label, "Show Whole Walk")
        ]
        #expect(table.count == Share.allCases.count)
        for (copy, kind, text) in table {
            #expect(copy.copy == CopyString(kind: kind, text: text))
        }
        #expect(Share.makingPicture.withTrailingEllipsis == "Making the picture\u{2026}")
    }

    /// protects=the Shared Walk sheet's strings are the design review's PR 2
    /// copy table (DS7) with their kinds, and its templates read "6 new to
    /// them", "32 of 38 blocks shown. Update the app to see the rest." and
    /// the map value "November 3 to November 9, 2026, 38 blocks, 6 new to
    /// them, 2.1 miles, estimate, some blocks not shown."; fails_when=a
    /// string or template drifts or a kind changes; no_claim=where each is
    /// shown (SharedWalkInboxTests' states, UI tests).
    @Test func receivedWalkCopyMatchesTheDesignTable() {
        typealias Received = AppCopy.ReceivedWalk
        let table: [(Received, CopyString.Kind, String)] = [
            (.title, .label, "Shared Walk"),
            (.mapLabel, .body, "Map of a shared walk."),
            (.loadingMap, .value, "Loading the map"),
            (.streetMapFailed, .body, "The street map didn't load. Try again."),
            (.zoomIn, .title, "Zoom in to see the blocks."),
            (.notSaved, .body, "This walk isn't saved. Open the link to see it again."),
            (.noneDrawable, .body, "None of these blocks can be shown yet. Update the app, then tap the link again."),
            (.needsUpdate, .body, "This walk needs a newer version of the app. Update, then tap the link again."),
            (.damaged, .body, "This link couldn't be opened. Ask them to send it again."),
            (.update, .label, "Update")
        ]
        #expect(table.count == Received.allCases.count)
        for (copy, kind, text) in table {
            #expect(copy.copy == CopyString(kind: kind, text: text))
        }
        #expect(Received.loadingMap.withTrailingEllipsis == "Loading the map\u{2026}")
        #expect(AppCopy.sharedWalkNewToThem(6).text == "6 new to them")
        #expect(AppCopy.sharedWalkCoverage(shown: 32, of: 38).text
            == "32 of 38 blocks shown. Update the app to see the rest.")
        #expect(AppCopy.sharedWalkCoverage(shown: 1_204, of: 5_000).text
            == "1,204 of 5,000 blocks shown. Update the app to see the rest.")
        let walk = Self.sharedWalks[1]
        #expect(AppCopy.sharedWalkMapValue(walk, someNotShown: true).text
            == "November 3 to November 9, 2026, 38 blocks, 6 new to them, 2.1 miles, estimate, some blocks not shown.")
        let distance = AppCopy.walkDayDistance(meters: 60).text
        #expect(AppCopy.sharedWalkMapValue(Self.sharedWalks[0], someNotShown: false).text
            == "November 3, 2026, 1 block, \(distance).")
    }

    /// protects=#180 PR 1's export strings are the design review's copy
    /// table (DS2, DS3, D7, D11, D12) with their kinds, the menu item shows
    /// with "…", and none names the app (D4); fails_when=a string drifts, a
    /// kind changes, or the spec's superseded draft ("Keep it somewhere
    /// private.") returns; no_claim=where each is shown (views, UI test).
    @Test func historyFileCopyMatchesTheDesignTable() {
        typealias File = AppCopy.HistoryFile
        let table: [(File, CopyString.Kind, String)] = [
            (.exportMenuItem, .label, "Export History"),
            (.exportMenuHint, .body, "Saves your walks to a file."),
            (.exportConfirmTitle, .title, "Export your walked history?"),
            (.exportConfirmBody, .body,
             "The file holds everywhere you walked and when, to the second. It isn't locked. "
                + "Anyone who gets it can read it."),
            (.exportConfirmNextStep, .body,
             "Save it to Files or AirDrop it. On the other phone, open Settings and choose Import History."),
            (.exportAction, .label, "Export History"),
            (.exportAnnouncement, .body, "Making the file."),
            (.exportFailed, .title, "The file didn't come out."),
            (.exportFirstAction, .label, "Export First")
        ]
        #expect(table.count == File.allCases.count)
        for (copy, kind, text) in table {
            #expect(copy.copy == CopyString(kind: kind, text: text))
        }
        #expect(File.exportMenuItem.menuItemWithEllipsis == "Export History\u{2026}")
        #expect(AppCopy.historyFileParts(2).text == "It comes as 2 files. Keep them together and import each one.")
    }

    /// protects=#177 PR 1's privacy wording: Streets Walked's intro and Your
    /// Blocks' footer carry the sharing exception, and the account line is
    /// unchanged; fails_when=either still promises walks never leave, or the
    /// account line changes; no_claim=the docs (PrivacyWordingTests).
    @Test func walksStayUnlessShared() {
        #expect(AppCopy.StreetsWalkedIntro.whatItDoes.copy.text.hasSuffix(
            "Your walks stay on this phone unless you share one."
        ))
        #expect(AppCopy.YourBlocks.footer.copy.text
            == "A block counts once you've walked most of it. Your walks stay on this phone unless you share one.")
        #expect(AppCopy.Account.consequences.copy.text.hasSuffix("Walked blocks stay on this phone."))
    }

    @Test func shippedCopyIsNotEmpty() {
        #expect(AppCopy.allCases.count >= 21)
        #expect(Self.shippedCopy.allSatisfy { !$0.text.isEmpty })
    }

    @Test func searchTitlePutsThePeriodInsideTheCurlyQuote() {
        #expect(AppCopy.noSearchMatchesTitle("Deli").text == "Nothing called \u{201C}Deli.\u{201D}")
    }

    @Test func addedAnnouncementNamesTheBodega() {
        #expect(AppCopy.addedAnnouncement(name: "Deli").text == "Deli is on the map.")
        #expect(AppCopy.addedAnnouncement(name: "Deli").kind == .body)
    }

    /// protects=the detail map and directions copy is design DS6's table
    /// (#150), labels as labels and the rest as sentences; fails_when=a
    /// string or its kind drifts from the table, or the announcement drops
    /// the name; no_claim=where each is shown or spoken (live QA).
    @Test func detailMapCopyMatchesTheDesignTable() {
        let table: [(AppCopy, CopyString.Kind, String)] = [
            (.directionsAction, .label, "Directions"),
            (.showOnMapAction, .label, "Show on Map"),
            (.detailMapLabel, .label, "Map"),
            (.detailMapHint, .body, "Shows this bodega on the map."),
            (.directionsHint, .body, "Opens walking directions."),
            (.mapsDidNotOpenBody, .body, "Maps didn't open.")
        ]
        for (copy, kind, text) in table {
            #expect(copy.copy == CopyString(kind: kind, text: text))
        }
        #expect(AppCopy.showOnMapAnnouncement(name: "Deli") == CopyString(kind: .body, text: "Deli. On the map."))
    }

    @Test func reviewsEmptyStateUsesTheCatLineOnlyWithACat() {
        let cat = AppCopy.noReviews(hasCat: true)
        let plain = AppCopy.noReviews(hasCat: false)
        #expect(cat.body.copy.text == "The cat isn't talking. You go first.")
        #expect(plain.body.copy.text == "Been here? Say so.")
        #expect(cat.title.copy.text == "No reviews yet.")
        #expect(plain.title.copy.text == "No reviews yet.")
    }

    /// protects=the recorder card's copy and symbols are design DS6's table,
    /// with the one voice-rule change (no app name in the denied body), and
    /// which problems offer Open Settings; fails_when=the wording, a symbol
    /// or an action drifts from the table; no_claim=the rendered card (QA).
    @Test func recorderCardCopyMatchesTheDesignTable() {
        let table: [(RecorderProblem, String, String, String, Bool)] = [
            (.needsAlways, "location.slash", "Recording paused.",
             "Streets Walked needs location set to Always. Your blocks stay.", true),
            (.denied, "location.slash", "Recording can't see you.",
             "Location is off for this app. Your blocks stay.", true),
            (.servicesOff, "location.slash", "Recording can't see you.",
             "Location Services is off for the whole phone.", true),
            (.restricted, "location.slash", "Recording isn't allowed here.",
             "Location is restricted on this phone. Your blocks stay.", false),
            (.preciseOff, "scope", "Recording paused.", "Blocks need Precise Location, and it's off.", true),
            (.saveFailed, "exclamationmark.triangle", "That stretch didn't save.",
             "Recording keeps going. Your other blocks are fine.", false)
        ]
        for (problem, symbol, title, body, opensSettings) in table {
            #expect(problem.symbolName == symbol)
            #expect(problem.title.copy == CopyString(kind: .title, text: title))
            #expect(problem.body.copy == CopyString(kind: .body, text: body))
            #expect(problem.opensSettings == opensSettings)
        }
        #expect(AppCopy.Recorder.pausedSection.copy == CopyString(kind: .label, text: "Recording Paused"))
        #expect(AppCopy.Recorder.resumedAnnouncement.copy == CopyString(kind: .body, text: "Recording again."))
        #expect(AppCopy.YourBlocks.recordingPaused.copy.text == "Recording is paused. Your blocks stay.")
    }

    /// protects=the Streets Walked intro's labels and headings are design
    /// D7's words and kinds (the UI test finds the sheet by them, #126), and
    /// the find-it-later line is #213 design DS7's exact words now that the
    /// menu row is gone (the floating button reopens it); fails_when=a label,
    /// the headline, the heading or the find-it-later line drifts or changes
    /// kind; no_claim=the other body paragraphs' wording (the content table in
    /// StreetsWalkedIntroTests) and the rendered sheet.
    @Test func streetsWalkedIntroLabelsMatchTheDesignTable() {
        typealias Intro = AppCopy.StreetsWalkedIntro
        #expect(
            Intro.findItLater.copy == CopyString(
                kind: .body, text: "It lives on the map, bottom corner. Recording is under Settings, the gear."
            )
        )
        #expect(Intro.notNowAction.copy == CopyString(kind: .label, text: "Not Now"))
        #expect(Intro.title.copy == CopyString(kind: .label, text: "Streets Walked"))
        #expect(Intro.headline.copy == CopyString(kind: .title, text: "The blocks you walk, drawn in."))
        #expect(
            Intro.permissionHeading.copy == CopyString(kind: .title, text: "Recording needs location set to Always.")
        )
        #expect(AppCopy.startRecordingAction.copy == CopyString(kind: .label, text: "Start Recording"))
        #expect(Intro.allCases.count == 12)
    }

    /// protects=the map's Streets Walked button's spoken value (#213 PR 2), a list template rather than a
    /// `CopyString`, keeps the five global voice rules for every place, every percent case, counting and paused,
    /// and reads exactly as the design review wrote it; fails_when=a value carries an em dash (the "—" glyph
    /// leaking into speech), an exclamation, "we" or the app's name, or the counting and paused forms drift;
    /// no_claim=the kind-shape rules (a spoken list is neither a sentence nor a short value), VoiceOver's
    /// own pronunciation.
    @Test func streetsWalkedButtonValueKeepsTheGlobalRules() {
        let global: [VoiceRule] = [.noExclamation, .noEmoji, .noFirstPersonPlural, .noAppName, .noEmDash]
        let percents: [AreaProgress.Percent?] = [nil, .zero, .lessThanTenth, .tenths(32), .whole(10)]
        for place in Self.yourBlocksPlaces {
            for percent in percents {
                for isPaused in [false, true] {
                    let text = AppCopy.streetsWalkedButtonValue(place, in: .newYorkCity, percent: percent, isPaused: isPaused)
                    let copy = CopyString(kind: .body, text: text)
                    #expect(global.allSatisfy { $0.passes(copy) }, "\(text)")
                }
            }
        }
        #expect(AppCopy.streetsWalkedButtonValue(.brooklyn, in: .newYorkCity, percent: .tenths(32), isPaused: false)
            == "Brooklyn, 3.2 percent")
        #expect(AppCopy.streetsWalkedButtonValue(nil, in: .newYorkCity, percent: nil, isPaused: true)
            == "New York City, counting, Recording paused")
        #expect(AppCopy.MapButtons.locateMe.copy == CopyString(kind: .label, text: "Locate Me"))
        // #213 PR 3: the gear's label, the toggle's new name (DS6), the status line.
        #expect(AppCopy.MapButtons.settings.copy == CopyString(kind: .label, text: "Settings"))
        #expect(AppCopy.showBlocksToggle.copy == CopyString(kind: .label, text: "Show Blocks"))
        #expect(AppCopy.YourBlocks.recordingOn.copy == CopyString(kind: .body, text: "Recording is on."))
    }

    @Test func placementCardTitleIsAShortSentence() {
        let title = AppCopy.placementCardTitle.copy
        #expect(title.kind == .title)
        #expect(title.text == "Line the marker up with the door.")
        #expect(VoiceRule.allCases.allSatisfy { $0.passes(title) })
    }

    // MARK: Distance (#68)

    /// protects: the exact words a row shows (design D5/D7: "miles" spelled
    /// out, no ".0", singular at 1, grouped thousands).
    /// fails_when: "mi", "1.0 miles", "1 miles", "2450 miles", banker's
    /// rounding ("1.2 miles" for 1.25) or a period.
    /// no_claim: where the row places the value.
    @Test func distanceValueTexts() {
        let expected: [(BlockDistance, String)] = [
            (.aroundTheCorner, "Around the corner"),
            (.blocks(1), "1 block"),
            (.blocks(2), "2 blocks"),
            (.blocks(20), "20 blocks"),
            (.miles(0.55), "0.6 miles"),
            (.miles(1.0), "1 mile"),
            (.miles(1.0253), "1 mile"),
            (.miles(1.5), "1.5 miles"),
            (.miles(2.0), "2 miles"),
            (.miles(12.4), "12.4 miles"),
            (.miles(2450), "2,450 miles"),
            // Schoolbook rounding, as for blocks (exact binary halves).
            (.miles(1.25), "1.3 miles"),
            (.miles(2.75), "2.8 miles")
        ]
        for (distance, text) in expected {
            #expect(AppCopy.distanceValue(distance).text == text)
            #expect(AppCopy.distanceValue(distance).kind == .value)
        }
    }

    /// protects: the detail header's sentence and the row's VoiceOver ending.
    /// fails_when: the corner gains "from you", a count loses its period, or
    /// miles read "mi".
    /// no_claim: VoiceOver's actual speech.
    @Test func distanceFromYouTexts() {
        let expected: [(BlockDistance, String)] = [
            (.aroundTheCorner, "Around the corner."),
            (.blocks(1), "1 block from you."),
            (.blocks(2), "2 blocks from you."),
            (.miles(0.55), "0.6 miles from you."),
            (.miles(1.0), "1 mile from you.")
        ]
        for (distance, text) in expected {
            #expect(AppCopy.distanceFromYou(distance).text == text)
            #expect(AppCopy.distanceFromYou(distance).kind == .body)
        }
    }

    /// protects=the Filters sheet's search copy and its kinds (#213 design review); fails_when=a label,
    /// hint or action drifts from the review or changes kind; no_claim=where the sheet and card place them.
    @Test func filtersSearchCopy() {
        #expect(AppCopy.searchSectionLabel.copy == CopyString(kind: .label, text: "Search"))
        #expect(AppCopy.searchResultsLabel.copy == CopyString(kind: .label, text: "Results"))
        #expect(AppCopy.clearSearchAction.copy == CopyString(kind: .label, text: "Clear Search"))
        #expect(AppCopy.clearTextAction.copy == CopyString(kind: .label, text: "Clear Text"))
        #expect(AppCopy.searchResultHint.copy == CopyString(kind: .body, text: "Shows it on the map."))
    }

    // MARK: Photos (#107)

    /// protects: the viewer's counter, VoiceOver label and announcement text and kinds (design D5, D19).
    /// fails_when: zero-based numbers, a period on a value, or no period on the announcement.
    /// no_claim: where the views place them (UI test).
    @Test func photoPositionTexts() {
        #expect(AppCopy.photoCounter(index: 2, count: 12) == CopyString(kind: .value, text: "3 of 12"))
        #expect(AppCopy.photoPositionLabel(index: 0, count: 3) == CopyString(kind: .value, text: "Photo 1 of 3"))
        #expect(AppCopy.photoPageAnnouncement(index: 3, count: 12) == CopyString(kind: .body, text: "Photo 4 of 12."))
    }

    /// protects: the gallery and viewer strings keep their words and kinds; PR 2 renames the gallery button
    /// "Add Photos" (design D8).
    /// fails_when: the button still says "Add a Photo", or a button text becomes a sentence.
    /// no_claim: that no literal is left in the views (code review).
    @Test func photoGalleryAndViewerCopy() {
        #expect(AppCopy.addPhotoAction.copy == CopyString(kind: .label, text: "Add Photos"))
        #expect(AppCopy.flagPhotoAction.copy == CopyString(kind: .label, text: "Flag Photo"))
        #expect(AppCopy.photoZoomInAction.copy == CopyString(kind: .label, text: "Zoom In"))
        #expect(AppCopy.photoResetZoomAction.copy == CopyString(kind: .label, text: "Reset Zoom"))
        #expect(AppCopy.photoLoadFailedBody.copy.kind == .body)
        #expect(AppCopy.retryAction.copy == CopyString(kind: .label, text: "Retry"))
    }

    /// protects: the upload sheet's words, kinds and plural helpers (design D8-D14): singular at one, the count
    /// in Retry, the "N went up" footer, and a placeholder that never says "optional".
    /// fails_when: "1 photos", "Retry" without its count, a zero-based counter, a caption field label without the
    /// photo number, or "optional" in the placeholder.
    /// no_claim: where the sheet shows them (UI test, live QA).
    @Test func uploadSheetCopy() {
        #expect(AppCopy.retryCountLabel(1) == CopyString(kind: .label, text: "Retry 1"))
        #expect(AppCopy.uploadProgress(index: 2, count: 8) == CopyString(kind: .body, text: "Uploading 3 of 8."))
        #expect(AppCopy.uploadPassFailed(uploaded: 2, failed: 1).text == "2 went up. 1 didn't. Try again.")
        #expect(AppCopy.uploadPassFailed(uploaded: 0, failed: 3).text == "None went up. Try again.")
        #expect(AppCopy.photosUnloadable(1).text == "1 photo couldn't be loaded.")
        #expect(AppCopy.photosUnloadable(3).text == "3 photos couldn't be loaded.")
        #expect(AppCopy.discardPhotosTitle(1) == CopyString(kind: .title, text: "Discard 1 photo?"))
        #expect(AppCopy.discardPhotosTitle(4).text == "Discard 4 photos?")
        #expect(AppCopy.photosUnloadableTitle(1).text == "Couldn't load that photo.")
        #expect(AppCopy.photosUnloadableTitle(2).text == "Couldn't load those photos.")
        #expect(AppCopy.captionCount(128, limit: 140) == CopyString(kind: .value, text: "128/140"))
        #expect(AppCopy.captionFieldLabel(index: 1).text == "Caption for photo 2")
        #expect(!AppCopy.captionPlaceholder.copy.text.localizedCaseInsensitiveContains("optional"))
        #expect(AppCopy.captionsOptionalFooter.copy.text.localizedCaseInsensitiveContains("optional"))
        #expect(AppCopy.photoUploadFailedValue.copy == CopyString(kind: .value, text: "Didn't go through"))
        #expect(AppCopy.addOnePhotoTitle.copy.text == "Add a Photo")
        #expect(AppCopy.captionMoreAction.copy == CopyString(kind: .label, text: "More"))
        #expect(
            [AppCopy.uploadAction, .stopAction, .doneAction, .cancelAction, .removeAction, .discardAction]
                .allSatisfy { $0.copy.kind == .label }
        )
    }

    // MARK: Planted violations: each must fail exactly the rule it targets.

    /// protects: the label rule accepts a numeral word ("Retry 2") but still rejects a lowercase word.
    /// fails_when: numerals fail Title Case, or the numeral allowance lets "retry 2" through.
    /// no_claim: none beyond the rule.
    @Test func plantedLabelNumeralRules() {
        #expect(VoiceRule.labelShape.passes(CopyString(kind: .label, text: "Retry 2")))
        #expect(!VoiceRule.labelShape.passes(CopyString(kind: .label, text: "retry 2")))
        #expect(!VoiceRule.labelShape.passes(CopyString(kind: .label, text: "Retry again 2")))
    }

    @Test func plantedExclamationFailsRuleOne() {
        let planted = CopyString(kind: .body, text: "Put it on the map!")
        #expect(!VoiceRule.noExclamation.passes(planted))
        #expect(VoiceRule.noEmoji.passes(planted))
        #expect(VoiceRule.noFirstPersonPlural.passes(planted))
    }

    @Test func plantedEmojiFailsRuleTwo() {
        let planted = CopyString(kind: .body, text: "Has a cat \u{1F408}.")
        let variationSelector = CopyString(kind: .body, text: "Love this one \u{2764}\u{FE0F}.")
        #expect(!VoiceRule.noEmoji.passes(planted))
        #expect(!VoiceRule.noEmoji.passes(variationSelector))
        #expect(VoiceRule.noExclamation.passes(planted))
    }

    @Test func plantedWeFailsRuleThree() {
        let planted = CopyString(kind: .body, text: "We think you know a spot.")
        let contraction = CopyString(kind: .body, text: "Tell us about it.")
        #expect(!VoiceRule.noFirstPersonPlural.passes(planted))
        #expect(!VoiceRule.noFirstPersonPlural.passes(contraction))
        // Word boundary: "us" inside another word is fine.
        #expect(VoiceRule.noFirstPersonPlural.passes(CopyString(kind: .body, text: "Just a bus stop away.")))
        #expect(VoiceRule.bodyShape.passes(planted))
    }

    @Test func plantedLowercaseLabelFailsRuleEight() {
        let planted = CopyString(kind: .label, text: "add a bodega")
        #expect(!VoiceRule.labelShape.passes(planted))
        #expect(VoiceRule.labelShape.passes(CopyString(kind: .label, text: "Add a Bodega")))
        #expect(!VoiceRule.labelShape.passes(CopyString(kind: .label, text: "Add a Bodega.")))
        #expect(VoiceRule.noExclamation.passes(planted))
    }

    @Test func plantedValueViolationsFailRuleNine() {
        let period = CopyString(kind: .value, text: "2 blocks.")
        let fiveWords = CopyString(kind: .value, text: "Just about two blocks away")
        let lowercase = CopyString(kind: .value, text: "around the corner")
        #expect(!VoiceRule.valueShape.passes(period))
        #expect(!VoiceRule.valueShape.passes(fiveWords))
        #expect(!VoiceRule.valueShape.passes(lowercase))
        #expect(VoiceRule.valueShape.passes(CopyString(kind: .value, text: "Around the corner")))
        #expect(VoiceRule.valueShape.passes(CopyString(kind: .value, text: "Version 1.1.0 (4)")))
        #expect(!VoiceRule.valueShape.passes(CopyString(kind: .value, text: "Version 1.1.0 (4).")))
        // Values are exempt from the other shape rules, and vice versa.
        #expect(VoiceRule.labelShape.passes(lowercase))
        #expect(VoiceRule.valueShape.passes(CopyString(kind: .body, text: "two blocks.")))
    }
}
