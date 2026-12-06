//
//  RegionVoiceTextsTests.swift
//  BodegasNYCTests
//
//  #251 PR D: the texts driving makes untrue. Each string that changes in
//  Los Angeles County is pinned twice, New York's exact words through the
//  same path the screen reads (so a New York string cannot drift by a
//  character) and the Southern California words beside them; plus the
//  permission purpose strings in the built Info.plist, which are one per
//  app and must be true for a New York walker and a Los Angeles driver.
//

import CoreLocation
import Foundation
import Testing

@testable import BodegasNYC

@MainActor
struct RegionVoiceTextsTests {
    private static let ny = RegionVoice.newYork
    private static let la = RegionVoice.southernCalifornia

    // MARK: The three strings PR C left (calendar footer, recorder card, Import)

    /// protects=the recorder card's and the intro's needs-Always line names the feature by the region's
    /// name: "Streets Walked needs…" in New York, "Your Streets needs…" in Los Angeles County, and every
    /// other problem's line is the same in both; fails_when=New York's line changes by a character, Los
    /// Angeles reads "Streets Walked", or another problem's line gains a twin; no_claim=the drawn card and
    /// sheet (the live look), and which region is active (`StreetsWalkedViewModel`'s own tests).
    @Test func theNeedsAlwaysLineNamesTheFeatureByRegion() {
        #expect(RecorderProblem.needsAlways.bodyCopy(in: Self.ny)
            == CopyString(kind: .body, text: "Streets Walked needs location set to Always. Your blocks stay."))
        #expect(RecorderProblem.needsAlways.bodyCopy(in: Self.la)
            == CopyString(kind: .body, text: "Your Streets needs location set to Always. Your blocks stay."))
        for problem in RecorderProblem.allCases where problem != .needsAlways {
            #expect(problem.bodyCopy(in: Self.la) == problem.body.copy, "\(problem)")
            #expect(problem.bodyCopy(in: Self.ny) == problem.body.copy, "\(problem)")
        }
        let paused = StreetsWalkedIntroContent.make(
            recordingState: .paused(.needsAlways), authorizationStatus: .authorizedWhenInUse
        )
        #expect(paused.permission.copy(in: Self.ny).text
            == "Streets Walked needs location set to Always. Your blocks stay.")
        #expect(paused.permission.copy(in: Self.la).text
            == "Your Streets needs location set to Always. Your blocks stay.")
        let off = StreetsWalkedIntroContent.make(recordingState: .off, authorizationStatus: .notDetermined)
        #expect(off.permission.copy(in: Self.la) == off.permission.copy)
    }

    /// protects=the calendar's footer, estimate line, loading line and failure lines read the active
    /// region's voice: New York's exact words by default and with `.newYork`, and in Los Angeles County
    /// miles that count walking and driving on streets and freeways, rides that may count as walks, and
    /// "Your history is still saved."; fails_when=a New York line drifts, Los Angeles still says "Miles
    /// count walking on streets" or "Your walks are still saved.", or a content built without a voice
    /// reads Los Angeles; no_claim=what the miles add up to (PR B's matcher tests) and the drawn sheet.
    @Test func theCalendarTextsFollowTheVoice() {
        func content(
            _ voice: RegionVoice?,
            historyFailed: Bool = false,
            countState: StreetsWalkedViewModel.CountState = .ready,
            history: WalkedHistory? = .empty
        ) -> YourWalksContent {
            var content = YourWalksContent(
                countState: countState, hasHistory: true, history: history, historyFailed: historyFailed,
                isRecording: false, pausedProblem: nil, now: Date(),
                layout: YourWalksContent.layoutCalendar(in: Region.lancaster.timeZone)
            )
            if let voice { content.voice = voice }
            return content
        }
        let newYorkFooter = "A block counts once a day. Miles count walking on streets, repeats included. "
            + "Days start at 4 a.m."
        #expect(content(nil).footer.text == newYorkFooter)
        #expect(content(Self.ny).footer.text == newYorkFooter)
        #expect(content(Self.la).footer.text == "A block counts once a day. Miles count walking and driving on "
            + "streets and freeways, repeats included. Days start at 4 a.m.")
        #expect(content(Self.ny).estimates.text == "Some days are estimates. Rides may be counted.")
        #expect(content(Self.la).estimates.text == "Some days are estimates. Rides may count as walks.")

        #expect(content(Self.ny, historyFailed: true, history: nil).failureLine?.text
            == "Your days couldn't be loaded. Your walks are still saved.")
        #expect(content(Self.la, historyFailed: true, history: nil).failureLine?.text
            == "Your days couldn't be loaded. Your history is still saved.")
        #expect(content(Self.ny, countState: .unavailable).failureLine?.text
            == "The street map didn't load. Your walks are still saved.")
        #expect(content(Self.la, countState: .unavailable).failureLine?.text
            == "The street map didn't load. Your history is still saved.")
        #expect(content(Self.la).failureLine == nil)

        let loadingNY = content(Self.ny, history: nil), loadingLA = content(Self.la, history: nil)
        #expect(loadingNY.phase == .loading && loadingLA.phase == .loading)
        #expect(loadingNY.statusLine == "Finding your walks\u{2026}")
        #expect(loadingLA.statusLine == "Finding walks and drives\u{2026}")
    }

    /// protects=Import in Los Angeles County says walks and drives from the menu hint through the saved
    /// line and its failures, and names "Your Streets" when there is no store; New York's every Import string
    /// is unchanged; the one Import string that still says walk in Los Angeles is "This isn't a walk history
    /// file." (it names the file); fails_when=a New York string drifts, a Los Angeles string still says
    /// walks alone, or a new Import string about walks ships with no twin; no_claim=that an imported drive is
    /// credited as driven (it keeps its automotive mark, `WalkHistoryTransfer+Import.swift`; PR B's tests).
    @Test func importSaysWalksAndDrivesInLosAngeles() {
        typealias Import = AppCopy.HistoryImport
        let table: [(Import, String, String)] = [
            (.menuHint, "Adds walks from a file.", "Adds walks and drives from a file."),
            (.heading, "Add walks from this file?", "Add walks and drives from this file?"),
            (.ownWalks, "Only add a file of your own walks.", "Only add a file of your own walks and drives."),
            (.footer, "Walks recorded on two phones can count distance twice.",
             "Walks and drives recorded on two phones can count distance twice."),
            (.addAction, "Add Walks", "Add Walks and Drives"),
            (.saving, "Adding your walks", "Adding walks and drives"),
            (.savingAnnouncement, "Adding your walks.", "Adding walks and drives."),
            (.done, "Your walks are in.", "Your walks and drives are in."),
            (.showYourWalks, "Show Your Walks", "Show Walks and Drives"),
            (.nothingNewBody, "Every walk in it is already on this phone.",
             "Every walk and drive in it is already on this phone."),
            (.noWalks, "This file has no walks in it.", "This file has no walks or drives in it."),
            (.saveFailure, "Those walks didn't save. Try again.", "Those walks and drives didn't save. Try again."),
            (.storeUnavailable, "Streets Walked isn't available right now.", "Your Streets isn't available right now.")
        ]
        for (copy, newYork, losAngeles) in table {
            #expect(copy.copy(in: Self.ny) == CopyString(kind: copy.copy.kind, text: newYork), "\(copy)")
            #expect(copy.copy(in: Self.la) == CopyString(kind: copy.copy.kind, text: losAngeles), "\(copy)")
        }
        let twinned = Set(table.map(\.0))
        for copy in Import.allCases where !twinned.contains(copy) {
            #expect(copy.copy(in: Self.la) == copy.copy, "\(copy) changed in Los Angeles")
            let saysWalk = copy.copy.text.localizedCaseInsensitiveContains("walk")
            #expect(!saysWalk || copy == .wrongFile, "\(copy) says walk and has no Los Angeles twin")
        }
        #expect(HistoryImportMessage.storeUnavailable.copy(in: Self.la).text
            == "Your Streets isn't available right now.")
        #expect(HistoryImportMessage.noWalks.copy(in: Self.ny).text == "This file has no walks in it.")
        #expect(HistoryImportMessage.countFailed.copy(in: Self.la).text
            == "Your blocks couldn't be counted. Your history is still saved.")
        #expect(HistoryImportMessage.countFailed.copy(in: Self.ny).text
            == "Your blocks couldn't be counted. Your walks are still saved.")
        #expect(HistoryImportMessage.wrongFile.copy(in: Self.la) == HistoryImportMessage.wrongFile.copy)
    }

    // MARK: The rest of the sweep

    /// protects=Your Blocks' two failure lines, the Settings menu's hints for the calendar and Export, and
    /// a day map's VoiceOver label read the region's voice; New York's words are unchanged; fails_when=a
    /// New York string drifts or Los Angeles still says "Your walks are still saved.", "Saves your walks to
    /// a file." or "Map of this day's walk."; no_claim=VoiceOver by ear and the menu as drawn.
    @Test func failureLinesHintsAndTheDayMapFollowTheVoice() {
        #expect(AppCopy.yourBlocksLine(.streetMapUnavailable, in: Self.ny).text
            == "The street map didn't load. Your walks are still saved.")
        #expect(AppCopy.yourBlocksLine(.countFailed, in: Self.la).text
            == "Your blocks couldn't be counted. Your history is still saved.")
        for line in AppCopy.YourBlocks.allCases where line != .streetMapUnavailable && line != .countFailed {
            #expect(AppCopy.yourBlocksLine(line, in: Self.la) == line.copy, "\(line)")
        }
        #expect(AppCopy.voiced(AppCopy.YourWalks.menuHint.copy, .calendarMenuHint, in: Self.ny).text
            == "Shows the days you walked and your progress.")
        #expect(AppCopy.voiced(AppCopy.YourWalks.menuHint.copy, .calendarMenuHint, in: Self.la).text
            == "Shows the days you walked or drove, and your progress.")
        #expect(AppCopy.voiced(AppCopy.HistoryFile.exportMenuHint.copy, .exportMenuHint, in: Self.ny).text
            == "Saves your walks to a file.")
        #expect(AppCopy.voiced(AppCopy.HistoryFile.exportMenuHint.copy, .exportMenuHint, in: Self.la).text
            == "Saves your walks and drives to a file.")
        #expect(AppCopy.voiced(AppCopy.YourWalks.dayMapLabel.copy, .dayMapLabel, in: Self.ny).text
            == "Map of this day's walk.")
        #expect(AppCopy.voiced(AppCopy.YourWalks.dayMapLabel.copy, .dayMapLabel, in: Self.la).text
            == "Map of this day.")
        #expect(Region.newYorkCity.voice == Self.ny && Region.lancaster.voice == Self.la)
    }

    /// protects=the shipped regions' bounds pick the no-store alert's voice the way `unavailableVoice`
    /// reads them: a map centre in Los Angeles County is the Southern California voice, one in New York City
    /// New York's, one outside both none (New York's words); fails_when=a Los Angeles centre falls outside
    /// region 2 or a New York one inside it; no_claim=the alert as drawn (a view, not run here).
    @Test func theNoStoreAlertTakesTheVoiceAtTheMapCentre() {
        let catalog = RegionCatalog.shipped
        #expect(catalog.region(containing: Coordinate(latitude: 34.0522, longitude: -118.2437))?.voice == Self.la)
        #expect(catalog.region(containing: Coordinate(latitude: 34.6868, longitude: -118.1542))?.voice == Self.la)
        #expect(catalog.region(containing: Coordinate(latitude: 40.7128, longitude: -74.0060))?.voice == Self.ny)
        #expect(catalog.region(containing: Coordinate(latitude: 41.8781, longitude: -87.6298)) == nil)
    }

    // MARK: Permission purpose strings

    /// protects=the three purpose strings iOS shows are the ones written for #251 PR D, true for a New York
    /// walker and a Los Angeles driver: Always says walk "and in some places drive" with the sharing
    /// exception, full accuracy says blocks only count with it, Motion says it tells walks, drives and bike
    /// rides apart; When In Use is unchanged; each keeps the five global voice rules (the old Always string
    /// named the app), ends as a sentence, and stays under 40 words (the old Always string was 46; these
    /// are system alert text, not in-app bodies, so the 30-word body limit does not bind them);
    /// fails_when=a string drifts, says driving everywhere, drops the sharing exception, passes 40 words,
    /// or gains "!", an emoji, "we", the app's name or an em dash; no_claim=the system alert as drawn
    /// (fixtures cannot raise it) and App Review's reading.
    @Test func purposeStringsAreTrueEverywhere() throws {
        let info = Bundle.main.infoDictionary ?? [:]
        #expect(info["CFBundleIdentifier"] as? String == "Yukichi.BodegasNYC", "not the app's bundle")
        let always = try #require(info["NSLocationAlwaysAndWhenInUseUsageDescription"] as? String)
        let whenInUse = try #require(info["NSLocationWhenInUseUsageDescription"] as? String)
        let motion = try #require(info["NSMotionUsageDescription"] as? String)
        let temporary = try #require(info["NSLocationTemporaryUsageDescriptionDictionary"] as? [String: String])
        let fullAccuracy = try #require(temporary[LiveWalkLocationBackend.fullAccuracyPurposeKey])
        #expect(always == "Fills in the streets you walk, and in some places drive, on your map, even when the app "
            + "isn't open. Off by default. Your history stays on this phone unless you share a walk.")
        #expect(whenInUse == "To show bodegas near you.")
        #expect(fullAccuracy == "Blocks only count with full accuracy location.")
        #expect(motion == "Tells walks, drives and bike rides apart, so the cab home doesn't count as blocks walked.")
        let rules: [VoiceRule] = [.noExclamation, .noEmoji, .noFirstPersonPlural, .noAppName, .noEmDash]
        for text in [always, whenInUse, fullAccuracy, motion] {
            for rule in rules { #expect(rule.passes(CopyString(kind: .body, text: text)), "\(rule): \(text)") }
            #expect(text.hasSuffix("."), "\(text)")
            #expect(text.split(whereSeparator: \.isWhitespace).count < 40, "\(text) is long")
        }
    }
}
