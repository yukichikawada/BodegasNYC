//
//  BayAreaVoiceTests.swift
//  BodegasNYCTests
//
//  The Bay Area's words and colours (#252 PR B; eng E3, items 3 and 11;
//  design DS1, DS2): its table over `AppCopy.SoCal`, the voiced strings
//  through the paths the screens read, freeway names by voice, and the
//  and Gold palette; plus New York's and Southern California's strings
//  pinned so the Bay Area table cannot move them.
//

import SwiftUI
import Testing
import UIKit

@testable import BodegasNYC

@MainActor
struct BayAreaVoiceTests {
    private static let bay = RegionVoice.bayArea

    /// protects=eng E3 and design DS2: every Southern California string has a Bay Area text, through
    /// `AppCopy.voiced` as the screens read it; the empty state is "Walk or drive somewhere. Hella blocks to
    /// go." and every other string is Los Angeles's word for word ("Your Streets", "Walks and Drives", the
    /// freeways footer "Each direction counts." per DS2.1); each keeps its kind and the voice rules;
    /// fails_when=a Bay Area string drifts from Los Angeles's where DS2 did not choose one, the empty state
    /// reads Los Angeles's, a string changes kind, or a Bay Area string breaks a voice rule;
    /// no_claim=PR C's final word sweep (permission strings, App Store text).
    @Test func theBayAreaTableIsLosAngelesSaveTheEmptyState() {
        for line in AppCopy.SoCal.allCases {
            let voiced = AppCopy.voiced(CopyString(kind: line.copy.kind, text: "New York"), line, in: Self.bay)
            #expect(voiced == line.bayArea, "\(line)")
            #expect(line.bayArea.kind == line.copy.kind, "\(line)")
            if line == .zeroBody {
                #expect(line.bayArea == CopyString(kind: .body, text: "Walk or drive somewhere. Hella blocks to go."))
            } else {
                #expect(line.bayArea == line.copy, "\(line) differs from Los Angeles")
            }
            for rule in VoiceRule.allCases {
                #expect(rule.passes(line.bayArea), "\(rule): \(line.bayArea.text)")
            }
        }
        #expect(AppCopy.SoCal.freewaysFooter.bayArea.text == "Each direction counts.")
        #expect(AppCopy.voiced(AppCopy.YourWalks.title.copy, .calendarTitle, in: Self.bay).text == "Walks and Drives")
        #expect(AppCopy.voiced(.emptyNoStreetsBody, .zeroBody, in: Self.bay).text
            == "Walk or drive somewhere. Hella blocks to go.")
        #expect(AppCopy.voiced(.emptyNoStreetsBody, .zeroBody, in: .southernCalifornia).text
            == "Walk or drive somewhere. This fills in on its own.")
    }

    /// protects=eng item 3: the calendar's loading line, Import, the recorder card and Your Blocks' failure
    /// lines read the Bay Area voice through their own paths, as Los Angeles's words (no two-way test gives
    /// the Bay Area New York's "Finding your walks…" or "Streets Walked needs…"); fails_when=a path tests for
    /// `.southernCalifornia` alone and falls back to New York's words in the Bay Area; no_claim=the drawn
    /// screens.
    @Test func theScreensPathsReadTheBayAreaVoice() {
        var content = YourWalksContent(
            countState: .ready, hasHistory: true, history: nil, historyFailed: false,
            isRecording: false, pausedProblem: nil, now: Date(),
            layout: YourWalksContent.layoutCalendar(in: Region.bayArea.timeZone)
        )
        content.voice = Self.bay
        #expect(content.statusLine == "Finding walks and drives\u{2026}")
        #expect(RecorderProblem.needsAlways.bodyCopy(in: Self.bay).text
            == "Your Streets needs location set to Always. Your blocks stay.")
        #expect(AppCopy.HistoryImport.heading.copy(in: Self.bay).text == "Add walks and drives from this file?")
        #expect(AppCopy.yourBlocksLine(.countFailed, in: Self.bay).text
            == "Your blocks couldn't be counted. Your history is still saved.")
        #expect(RegionCatalog.shipped.region(containing: Coordinate(latitude: 37.7749, longitude: -122.4194))?.voice
            == Self.bay)
    }

    /// protects=design DS2 and spec AC 13: a freeway in the Bay Area is its bare number ("280", "101",
    /// "880"), in its row and its VoiceOver label, while Los Angeles still says "the 405"; fails_when=the Bay Area says "the 280" or Los Angeles loses "the";
    /// no_claim=which routes the file holds (PR A).
    @Test func freewaysAreBareNumbersInTheBayArea() {
        #expect([280, 101, 880].map { AppCopy.freewayName($0, in: Self.bay) } == ["280", "101", "880"])
        #expect(AppCopy.freewayName(405, in: .southernCalifornia) == "the 405")
        #expect(AppCopy.freewayRowLabel(280, drivenMeters: 0, totalMeters: 100, in: Self.bay)
            == "280, 0 of 0.1 miles, 0 percent")
        #expect(AppCopy.freewayRowLabel(405, drivenMeters: 0, totalMeters: 100, in: .southernCalifornia) == "the 405, 0 of 0.1 miles, 0 percent")
        let row = YourBlocksFreeway(routeID: 101, drivenMeters: 0, totalMeters: 100, voice: Self.bay)
        #expect(row.name == "101" && row.accessibilityLabel.hasPrefix("101, "))
        for rule in [VoiceRule.noExclamation, .noEmoji, .noFirstPersonPlural, .noAppName, .noEmDash] {
            #expect(rule.passes(CopyString(kind: .body, text: row.accessibilityLabel)), "\(rule)")
        }
    }

    /// protects=eng item 11: New York's and Southern California's strings are byte-identical to main at
    /// 8904cb1: a digest (FNV-1a over UTF-8, each string's kind and text) of every case of the enums the
    /// region voices touch, without the six names #252 adds to `YourBlocks`, is the value printed there,
    /// and every Southern California string is still its own `copy`; fails_when=any New York or Southern
    /// California string changes by a character or a case is added or removed (other than the Bay Area
    /// names); no_claim=strings built from data (templates, tested where they are made).
    @Test func newYorkAndSouthernCaliforniaStringsAreUnchanged() {
        let bayNames: Set<AppCopy.YourBlocks> = [
            .theBay, .theBayShort, .sanFrancisco, .sanFranciscoShort, .castroValley, .castroValleyShort
        ]
        let strings: [CopyString] = AppCopy.allCases.map(\.copy)
            + AppCopy.YourBlocks.allCases.filter { !bayNames.contains($0) }.map(\.copy)
            + AppCopy.YourWalks.allCases.map(\.copy)
            + AppCopy.Recorder.allCases.map(\.copy)
            + AppCopy.StreetsWalkedIntro.allCases.map(\.copy)
            + AppCopy.HistoryFile.allCases.map(\.copy)
            + AppCopy.HistoryImport.allCases.map(\.copy)
            + AppCopy.Rewind.allCases.map(\.copy)
            + AppCopy.MapButtons.allCases.map(\.copy)
            + AppCopy.SoCal.allCases.map(\.copy)
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for string in strings {
            for byte in "\(string.kind)\u{1F}\(string.text)\u{1E}".utf8 {
                hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01B3
            }
        }
        print("BAY-VOICE digest \(strings.count) strings \(String(hash, radix: 16))")
        #expect(strings.count == Self.pinnedCount && hash == Self.pinnedDigest)
    }

    /// Printed by `newYorkAndSouthernCaliforniaStringsAreUnchanged` on this branch at its first run
    /// (2026-12-06), whose diff against 8904cb1 changes no existing string literal (it only adds the six Bay
    /// Area names and the Bay Area table). Re-pinned for #279 (2026-12-20), whose only string change is
    /// `directionsHint` dropping "in Apple Maps" now that Directions can open Google Maps (was
    /// 0xE435_C9FD_4D6D_999E; same count). Re-pinned for #306 (2026-12-22), which adds one string, the import
    /// sheet's "Close", and changes none (was 279, 0x30BF_BC3C_322B_2D64).
    private static let pinnedCount = 280
    private static let pinnedDigest: UInt64 = 0x9B9E_E0C3_48EA_729F

    /// protects=design DS1 as amended by the owner (2026-12-06), DS1.2: the Bay Area's walked marks take the
    /// `walkedBay` asset (#1D4ED8 light, Los Angeles's blue; #E3E7EC dark, pale iron; #1E3A8A / #FFFFFF under
    /// Increase Contrast), drives the shared `driven` gold, and the
    /// always-dark pictures draw a Bay Area walk in #E3E7EC; a region id 3 link reads the Bay Area palette;
    /// New York's and Los Angeles's colours are unchanged; fails_when=a slot of the asset is wrong, the Bay
    /// Area draws in cyan or in iron by day, or another region's colour moves; no_claim=contrast on real tiles (the
    /// PR's captures, spec AC 14).
    @Test func theBayAreaWalksInBlueByDayIronByNightAndDrivesInGold() {
        func hex(_ color: UIColor, _ style: UIUserInterfaceStyle, contrast: UIAccessibilityContrast = .normal) -> String {
            let traits = UITraitCollection { $0.userInterfaceStyle = style; $0.accessibilityContrast = contrast }
            var (red, green, blue, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
            color.resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            return String(format: "#%02X%02X%02X", Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded()))
        }
        let bay = UIColor(named: "walkedBay")!
        #expect(hex(bay, .light) == "#1D4ED8" && hex(bay, .dark) == "#E3E7EC")
        #expect(hex(bay, .light, contrast: .high) == "#1E3A8A" && hex(bay, .dark, contrast: .high) == "#FFFFFF")
        #expect(RegionPalette.bayArea.walkedColor == Color.walkedBay)
        #expect(RegionPalette.bayArea.drivenColor == Color.driven)
        #expect(hex(RegionPalette.bayArea.pictureTrailColor, .light) == "#E3E7EC")
        #expect(hex(RegionPalette.losAngeles.pictureTrailColor, .light) == "#6EA8FF")
        #expect(RegionPalette.losAngeles.walkedColor == Color.walkedPacific && RegionPalette.newYork.walkedColor == Color.walked)
        #expect(RegionPalette.of(regionID: 3) == .bayArea && RegionPalette.of(regionID: 4) == .newYork)
    }

    /// protects=eng E3 for the screens that show a Southern California string only where the region drives
    /// (Your Blocks' off-street line, Motion line, footer and Freeways header and footer; Rewind's and the
    /// charts' walks-only labels): they read it through `SoCal.copy(in:)` with the region's voice, which gives
    /// the Bay Area table's text in the Bay Area and Los Angeles's text elsewhere, and no file under
    /// `BodegasNYC/` outside the copy files reads a `SoCal` case's `.copy` or `.withTrailingEllipsis`
    /// directly; fails_when=a Bay Area text added to the table would not reach a screen (a view reads
    /// `SoCal.<case>.copy` again, or `copy(in:)` ignores the Bay Area), or Los Angeles's or today's New York
    /// text changes; no_claim=that every view passes the right region's voice (the drawn screens; the full
    /// UI suite).
    @Test func screensReadSouthernCaliforniaStringsThroughTheVoice() throws {
        for line in AppCopy.SoCal.allCases {
            #expect(line.copy(in: Self.bay) == line.bayArea, "\(line)")
            #expect(line.copy(in: .southernCalifornia) == line.copy, "\(line)")
            #expect(line.copy(in: .newYork) == line.copy, "\(line)")
        }
        let app = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "BodegasNYC", directoryHint: .isDirectory)
        let direct = try NSRegularExpression(pattern: #"SoCal\.[A-Za-z]+\.(copy(?!\(in:)|withTrailingEllipsis)\b"#)
        let files = try #require(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
        var scanned = 0
        var offenders: [String] = []
        for case let url as URL in files where url.pathExtension == "swift" {
            guard !url.lastPathComponent.hasPrefix("AppCopy") else { continue }
            scanned += 1
            let text = try String(contentsOf: url, encoding: .utf8)
            for match in direct.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                offenders.append("\(url.lastPathComponent): \((text as NSString).substring(with: match.range))")
            }
        }
        #expect(scanned > 100, "the app's sources were not found at \(app.path)")
        #expect(offenders.isEmpty, "\(offenders)")
    }

    /// protects=the stated tiebreak in `StreetsWalkedViewModel.dayPalettes` (#252 QA): a day walked in Los
    /// Angeles County and in the Bay Area takes the palette of the region latest in the catalog (the Bay
    /// Area's), whichever region's history is read first; a day with a New York walk keeps the cyan (no
    /// entry); a day in one region takes that region's; fails_when=the result depends on dictionary order,
    /// Los Angeles wins a shared day, or New York loses its cyan; no_claim=how the day map draws the two walks.
    @Test func aDayWalkedInLosAngelesAndTheBayAreaTakesTheBayAreasIron() {
        func history(_ days: [Int]) -> WalkedHistory {
            WalkedHistory(
                days: days.map { WalkedDaySummary(day: WalkedDayKey(value: $0), walkedIDs: [1], newCount: 1, meters: 90) },
                cumulative: [], estimatedThroughDay: nil, version: 1
            )
        }
        let histories = [
            1: history([20261203]), 2: history([20261201, 20261202, 20261203]), 3: history([20261202, 20261203])
        ]
        let palettes = StreetsWalkedViewModel.dayPalettes(histories: histories, catalog: .shipped)
        #expect(palettes == [WalkedDayKey(value: 20261201): .losAngeles, WalkedDayKey(value: 20261202): .bayArea])
        let reversed = RegionCatalog(regions: [.newYorkCity, .bayArea, .lancaster])
        #expect(StreetsWalkedViewModel.dayPalettes(histories: histories, catalog: reversed)[WalkedDayKey(value: 20261202)]
            == .losAngeles, "the catalog's order decides")
    }
}
