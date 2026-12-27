//
//  RegionUITests.swift
//  BodegasNYCUITests
//
//  The region on screen (#249 PR 3): the map button's label and percentage
//  per region (AC 12, design DS1), Your Blocks' sections (DS4.1, DS4.2), the
//  outside-every-region line (AC 13, DS3), one calendar for every region
//  (DS2) and Rewind holding its day when a fix lands in another region
//  (DS4.4), and the Bay Area's rows and button (#252 PR B). Runs against the DEBUG `-UITestFixtures` seam: `-UITestMapCenter`
//  opens the map on a coordinate as a map the user moved, `-UITestLancasterWalk`
//  seeds one walked Lancaster block, `-UITestEmptyWalks` an empty store, and
//  `-UITestFixOnRewind` hands the app a fix two seconds after Rewind opens.
//  The last active region is pinned with `-streetsWalked.lastActiveRegion`
//  (the fixtures never write it, so no launch moves another's camera).
//

import XCTest

final class RegionUITests: XCTestCase {
    fileprivate static let streetsWalkedID = "map.streetsWalked"
    /// Lancaster city centre, and a point in Kansas, outside every region.
    fileprivate static let lancaster = "34.698,-118.137"
    fileprivate static let outside = "39.0,-95.0"
    /// The Bay Area walk fixture's San Francisco block, in the Richmond.
    private static let sanFrancisco = "37.78628,-122.49056"
    /// As `RecapUITests.pinnedNow`: today's walk day is November 26.
    private static let pinnedNow = ISO8601DateFormatter().date(from: "2026-11-27T02:18:00-05:00")!

    /// Recording without a prompt; every fix the app asks for reads 1,500 m
    /// accurate, so the distances' fix (the simulator's location, which an
    /// earlier test may have left in New York) never picks the region.
    private static let recordingArguments = ["-UITestLocationAlways", "-UITestLocationAccuracy", "1500"]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(_ extraArguments: [String], recording: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-UITestFixtures",
            "-firstRun.hasCompletedOnboarding", "YES",
            "-firstRun.hasSeenStreetsWalkedIntro", "YES",
            "-streetsWalked.isTrackingEnabled", recording ? "YES" : "NO",
            "-UITestNow", ISO8601DateFormatter().string(from: Self.pinnedNow)
        ] + (recording ? Self.recordingArguments : []) + extraArguments
        app.launchArguments += UITestLaunch.noAnimations
        app.launch()
        return app
    }

    @MainActor
    private func openYourBlocks(_ app: XCUIApplication, value: String) {
        let button = app.buttons[Self.streetsWalkedID]
        XCTAssertTrue(button.waitUntil(value: value, timeout: 30), "the button reads \"\(button.value as? String ?? "")\"")
        button.tapAtRest()
    }

    // MARK: A Lancaster walk

    /// One launch (#328) for one walked Lancaster block with the map on Lancaster, then, moved by a return, outside every
    /// region; recording, which the second needs, and which the first's numbers do not depend on. Its sheet stays open.
    @MainActor
    func testALancasterWalkOnTheMapAndOutsideEveryRegion() throws {
        let app = launch([
            "-UITestLancasterWalk", "-UITestMapCenter", Self.lancaster, "-UITestMapCenterOnReturn", Self.outside,
            "-streetsWalked.lastActiveRegion", "1"
        ], recording: true)
        XCTContext.runActivity(named: "testALancasterWalkReadsOnTheButtonAndInOneRow") { _ in
            aLancasterWalkReadsOnTheButtonAndInOneRow(app)
        }
        leaveAndReturn(app)
        XCTContext.runActivity(named: "testOutsideEveryRegionWhileRecording") { _ in outsideEveryRegionWhileRecording(app) }
    }

    /// protects=AC 12 with a walk in the region (#251 DS3.2, DS3.3): Lancaster's one walked block reads
    /// "Lancaster, less than 0.1 percent" on the button with the map on Lancaster, "Los Angeles County, 1 of
    /// 283,835 blocks, less than 0.1 percent, 1 walked, 0 driven." as region 2's total and "Lancaster, 1 of
    /// 8,112 blocks, less than 0.1 percent, 1 walked, 0 driven." as its area row in Your Blocks, and no New York section (no block
    /// walked there); fails_when=the walk is not counted in Lancaster or the total, or New York City is listed
    /// with nothing walked; no_claim=real GPS on Lancaster blocks (the fixture walks a centreline).
    @MainActor
    private func aLancasterWalkReadsOnTheButtonAndInOneRow(_ app: XCUIApplication) {
        openYourBlocks(app, value: "Lancaster, less than 0.1 percent")
        let row = app.descendants(matching: .any)["yourBlocks.row.2.0"]
        let county = "Los Angeles County, 1 of 283,835 blocks, less than 0.1 percent, 1 walked, 0 driven."
        XCTAssertTrue(row.waitUntil(label: county, timeout: 20), "region 2 reads \"\(row.label)\"")
        let lancaster = app.descendants(matching: .any)["yourBlocks.row.2.1"]
        XCTAssertTrue(
            lancaster.waitUntil(label: "Lancaster, 1 of 8,112 blocks, less than 0.1 percent, 1 walked, 0 driven.", timeout: 20),
            "Lancaster reads \"\(lancaster.label)\""
        )
        XCTAssertTrue(staysFalse(for: 1) { app.descendants(matching: .any)["yourBlocks.row.0"].exists },
                      "New York City is listed with no walked block")
        app.buttons["Done"].tap()
        XCTAssertTrue(row.waitUntilGone(timeout: 5), "Done left Your Blocks up")
    }

    // MARK: The Bay Area (#252 PR B)

    /// One launch (#236) for the Bay Area: one walked San Francisco block and one walked Castro Valley block
    /// (`-UITestBayAreaWalk`), the map on that San Francisco block. The map has to start in San Francisco for
    /// the button to read the city, so this cannot share the Lancaster launches.
    @MainActor
    func testBayAreaWithTheMapOnSanFrancisco() throws {
        let app = launch(["-UITestBayAreaWalk", "-UITestMapCenter", Self.sanFrancisco, "-streetsWalked.lastActiveRegion", "1"])
        XCTContext.runActivity(named: "testBayAreaReadsOnTheButtonAndInTwoCityRows") { _ in
            bayAreaReadsOnTheButtonAndInTwoCityRows(app)
        }
    }

    /// protects=spec AC 12 and 15 (#252 design DS3, DS3.1): with the map on a walked San Francisco block the
    /// button reads "San Francisco, less than 0.1 percent" (VoiceOver's full name for the "SF" face), and
    /// Your Blocks lists region 3 as one total, "The Bay, 2 of 216,837 blocks, less than 0.1 percent, 2
    /// walked, 0 driven.", then exactly two city rows, San Francisco then Castro Valley, each "1 of" its own
    /// street blocks, with no row for the rest of the Bay Area; fails_when=the button reads New York's or the
    /// region's label on San Francisco, a city row is missing or out of order, the rest of the region gets a
    /// row, or a count is wrong; no_claim=the drawn "SF" glyphs and Castro Valley's "CV" (unit test
    /// `RegionCatalogTests.bayAreaEntry`), and real GPS (the fixture walks centrelines).
    @MainActor
    private func bayAreaReadsOnTheButtonAndInTwoCityRows(_ app: XCUIApplication) {
        openYourBlocks(app, value: "San Francisco, less than 0.1 percent")
        let total = app.descendants(matching: .any)["yourBlocks.row.3.0"]
        let sanFrancisco = app.descendants(matching: .any)["yourBlocks.row.3.1"]
        let castroValley = app.descendants(matching: .any)["yourBlocks.row.3.2"]
        XCTAssertTrue(
            total.waitUntil(label: "The Bay, 2 of 216,837 blocks, less than 0.1 percent, 2 walked, 0 driven.", timeout: 20),
            "region 3 reads \"\(total.label)\""
        )
        XCTAssertTrue(
            sanFrancisco.waitUntil(
                label: "San Francisco, 1 of 15,201 blocks, less than 0.1 percent, 1 walked, 0 driven.", timeout: 20
            ),
            "San Francisco reads \"\(sanFrancisco.label)\""
        )
        XCTAssertTrue(
            castroValley.waitUntil(
                label: "Castro Valley, 1 of 2,238 blocks, less than 0.1 percent, 1 walked, 0 driven.", timeout: 20
            ),
            "Castro Valley reads \"\(castroValley.label)\""
        )
        XCTAssertTrue(
            staysFalse(for: 1) { app.descendants(matching: .any)["yourBlocks.row.3.3"].exists },
            "the rest of the Bay Area has a row"
        )
        XCTAssertTrue(listsInOrder(app, first: sanFrancisco, then: castroValley), "Castro Valley is listed first")
        app.buttons["Done"].tap()
        XCTAssertTrue(total.waitUntilGone(timeout: 5), "Done left Your Blocks up")
    }

    // MARK: Outside every region

    /// protects=design DS3 (the review's second new test): recording, with Lancaster history and the map
    /// panned outside every region, Your Blocks opens with "Blocks aren't counted here yet. Your walks are still
    /// saved.", the recording line still reads "Recording is on.", "Walk somewhere." is not shown, and the
    /// button keeps the last active region's label and number; fails_when=the line is missing, the recording
    /// line goes, the zero line shows, or the button changes face; no_claim=fixes delivered while recording
    /// (the fixtures' backend delivers none; "recording in Lancaster" is the history and the intent).
    @MainActor
    private func outsideEveryRegionWhileRecording(_ app: XCUIApplication) {
        // #251 PR B: region 2's whole-region place is "Los Angeles County" (both areas counted).
        openYourBlocks(app, value: "Los Angeles County, less than 0.1 percent")
        let line = app.staticTexts["yourBlocks.notCountedHere"]
        XCTAssertTrue(line.waitUntilExists(timeout: 20), "Your Blocks has no not-counted line")
        XCTAssertEqual(line.label, "Blocks aren't counted here yet. Your walks are still saved.")
        let lancaster = app.descendants(matching: .any)["yourBlocks.row.2.0"]
        XCTAssertTrue(lancaster.waitUntilExists(timeout: 10), "Lancaster's walked block is not listed")
        XCTAssertLessThan(line.frame.minY, lancaster.frame.minY, "the line does not open the sheet")
        XCTAssertTrue(
            staysFalse(for: 1) {
                app.staticTexts["Walk somewhere. This fills in on its own."].exists
                    || app.staticTexts["Walk or drive somewhere. This fills in on its own."].exists
            },
            "the zero line shows"
        )
        // Region 2's rows and Freeways section (#251 PR C) push the status down the sheet: scroll to it.
        let status = app.staticTexts["yourBlocks.status"]
        XCTAssertTrue(scrollSheet(app, to: status), "no status line")
        XCTAssertTrue(status.waitUntil(label: "Recording is on.", timeout: 10), "the status reads \"\(status.label)\"")
    }
}

/// Checks on launches that other classes share (#328), all with New York as the last active region.
@MainActor
enum RegionParts {
    /// For `rewindKeepsItsDayWhenAFixLandsInAnotherRegion`: a `-UITestWalkedDays` launch with the clock at 2:18 am on
    /// November 27, 2026, on which Rewind was not opened before. It leaves Los Angeles County active.
    static let fixOnRewind = ["-UITestFixOnRewind", RegionUITests.lancaster]
    /// For `outsideEveryRegionWithNoHistory`: a recording `-UITestEmptyWalks` launch, after a return. Every fix reads
    /// 1,500 m accurate, as in `RegionUITests.recordingArguments`. It leaves Your Blocks open.
    static let outsideOnReturn = ["-UITestLocationAccuracy", "1500", "-UITestMapCenterOnReturn", RegionUITests.outside]
    /// For `newYorkHistoryWithTheMapOnLancaster`: a `-UITestWalkedDays` launch with the same clock, after a return.
    static let lancasterOnReturn = ["-UITestMapCenterOnReturn", RegionUITests.lancaster]

    /// The design review's first new test (#236): New York history, the map on Lancaster, which has no walk. Ends on the
    /// map.
    static func newYorkHistoryWithTheMapOnLancaster(_ app: XCUIApplication) {
        XCTContext.runActivity(named: "testTheButtonReadsAVOverZero") { _ in buttonReadsAVOverZero(app) }
        XCTContext.runActivity(named: "testYourBlocksListsLancasterThenNewYork") { _ in
            yourBlocksListsLancasterThenNewYork(app)
        }
        XCTContext.runActivity(named: "testYourWalksShowsTheNewYorkDays") { _ in yourWalksShowsTheNewYorkDays(app) }
    }

    /// protects=AC 12 and design DS1 with no walk in the region: with the map centred on Lancaster the
    /// button is the progress face for region 2 at 0% (VoiceOver "Lancaster, 0 percent": #251 DS3.3 reads
    /// Lancaster while the map is on it; the face draws "AV" over "0%" from the same value), though the
    /// history is all New York's; fails_when=the button keeps
    /// New York's label or percentage on Lancaster, or stays on "counting" because Lancaster's street file
    /// never loads; no_claim=the drawn glyphs (DS4.9 live capture) and New York's own label
    /// (`FloatingButtonsParts`).
    static func buttonReadsAVOverZero(_ app: XCUIApplication) {
        let button = app.buttons[RegionUITests.streetsWalkedID]
        XCTAssertTrue(
            button.waitUntil(value: "Lancaster, 0 percent", timeout: 30),
            "the button reads \"\(button.value as? String ?? "")\""
        )
        XCTAssertEqual(button.label, "Your Blocks")
    }

    /// protects=design DS4.2 and DS4.1 with #251 DS3.2: Your Blocks lists the region on the map first even
    /// at zero, its total "Los Angeles County, 0 of 283,835 blocks, 0 percent, 0 walked, 0 driven." with one
    /// area row, Lancaster ("Lancaster, 0 of 8,112 blocks, 0 percent, 0 walked, 0 driven."), and no second
    /// county row, then New York City with its boroughs; fails_when=region 2 is missing at zero, comes after
    /// New York, loses Lancaster or shows the county twice; no_claim=the rows' layout at large sizes (DS3.9
    /// captures).
    static func yourBlocksListsLancasterThenNewYork(_ app: XCUIApplication) {
        app.buttons[RegionUITests.streetsWalkedID].tapAtRest()
        let total = app.descendants(matching: .any)["yourBlocks.row.2.0"]
        let lancaster = app.descendants(matching: .any)["yourBlocks.row.2.1"]
        let city = app.descendants(matching: .any)["yourBlocks.row.0"]
        XCTAssertTrue(total.waitUntilExists(timeout: 20), "Your Blocks has no region 2 row")
        XCTAssertTrue(
            total.waitUntil(label: "Los Angeles County, 0 of 283,835 blocks, 0 percent, 0 walked, 0 driven.", timeout: 20),
            "region 2 reads \"\(total.label)\""
        )
        XCTAssertTrue(
            lancaster.waitUntil(label: "Lancaster, 0 of 8,112 blocks, 0 percent, 0 walked, 0 driven.", timeout: 20),
            "Lancaster reads \"\(lancaster.label)\""
        )
        XCTAssertTrue(
            staysFalse(for: 1) { app.descendants(matching: .any)["yourBlocks.row.2.2"].exists },
            "the county is listed twice"
        )
        // #251 PR C: region 2's Freeways section lies between it and New York City, so scroll down to it.
        XCTAssertTrue(
            listsInOrder(app, first: total, then: city),
            "New York City is not listed after region 2"
        )
        app.buttons["Done"].tap()
        XCTAssertTrue(total.waitUntilGone(timeout: 5), "Done left Your Blocks up")
    }

    /// protects=design DS2: Your Walks is one calendar for every region, so with the map on Lancaster the
    /// New York days are there (yesterday's walk is a button); in Los Angeles it is "Walks and Drives"
    /// (#251 DS2); fails_when=the calendar reads the map's region
    /// only and shows no walked day; no_claim=a day walked in two regions (unit test
    /// `RegionWalksTests.aDayWalkedInTwoRegionsShowsBothInTheOrderWalked`).
    static func yourWalksShowsTheNewYorkDays(_ app: XCUIApplication) {
        let yourWalks = app.navigationBars.firstMatch.buttons["Walks and Drives"]
        XCTAssertTrue(yourWalks.waitUntilExists(timeout: 20), "the top bar has no Walks and Drives")
        yourWalks.tap()
        let yesterday = app.buttons["yourWalks.day.20261125"]
        XCTAssertTrue(yesterday.waitUntilExists(timeout: 20), "New York's walked day is not in the calendar")
        app.buttons["Done"].tap()
        XCTAssertTrue(yesterday.waitUntilGone(timeout: 5), "Done left Your Walks up")
    }

    /// protects=AC 13: with the map outside every region, no fix and no history, Your Blocks shows the
    /// not-counted line and the recording control (Stop Recording, since the sheet is reached while
    /// recording: with no history and recording off the button opens the intro), and lists no region;
    /// fails_when=the line is missing, a region at zero is listed, or the control goes; no_claim=a last fix
    /// outside every region (the fixtures deliver none; `RegionScreensTests` covers the fix's coverage).
    static func outsideEveryRegionWithNoHistory(_ app: XCUIApplication) {
        let button = app.buttons[RegionUITests.streetsWalkedID]
        XCTAssertTrue(
            button.waitUntil(value: "New York City, 0 percent", timeout: 30), "the button reads \"\(valueText(button))\""
        )
        button.tapAtRest()
        XCTAssertTrue(app.staticTexts["yourBlocks.notCountedHere"].waitUntilExists(timeout: 20), "no not-counted line")
        XCTAssertTrue(app.buttons["Stop Recording"].waitUntilExists(timeout: 10), "no recording control")
        XCTAssertTrue(
            staysFalse(for: 1) { app.descendants(matching: .any)["yourBlocks.row.0"].exists },
            "a region at zero is listed"
        )
    }

    /// protects=design DS4.4 (the review's third new test): with Rewind open on Wednesday, a fix arriving in
    /// Lancaster does not change the day on screen; once Rewind closes the map follows the fix (the button
    /// reads region 2, "Los Angeles County" since #251 PR B), which shows the fix did arrive;
    /// fails_when=the fix closes Rewind, moves its day or swaps its region, or never lands; no_claim=a fix from the phone (`-UITestFixOnRewind` hands it to the
    /// view model, as the recorder or the distances' fix would), and a map settle (unit test
    /// `RegionWalksTests.rewindHoldsItsRegionAndDay`).
    static func rewindKeepsItsDayWhenAFixLandsInAnotherRegion(_ app: XCUIApplication) {
        let button = app.buttons[RegionUITests.streetsWalkedID]
        XCTAssertTrue(button.waitUntil(value: "New York City, less than 0.1 percent", timeout: 30),
                      "the button reads \"\(button.value as? String ?? "")\"")
        let rewind = app.buttons["map.rewind"]
        XCTAssertTrue(rewind.waitUntilExists(timeout: 30), "no Rewind button with the five walk days")
        rewind.tapAtRest()
        let day = app.descendants(matching: .any)["rewind.day"]
        XCTAssertTrue(day.waitUntilExists(timeout: 5), "the Rewind card did not open")
        // The card slides in (the slot's SwiftUI transition still runs under
        // `-UITestNoAnimations`): the chevron's offset comes from its height
        // at rest, or the tap can land on the map under it (#264).
        XCTAssertTrue(day.waitUntilAtRest(timeout: 5), "the Rewind card never came to rest")
        let chevron = CGVector(dx: 22, dy: day.frame.height - 29)
        day.coordinate(withNormalizedOffset: .zero).withOffset(chevron).tap()
        XCTAssertTrue(
            day.waitUntil("to step to Wednesday", timeout: 5) {
                $0.exists && ($0.value as? String)?.hasPrefix("Wednesday, November 25") == true
            },
            "Previous Day left the value at \"\(day.value as? String ?? "")\""
        )
        XCTAssertTrue(
            staysFalse(for: 3) { !day.exists || (valueText(day)).hasPrefix("Wednesday, November 25") == false },
            "the late fix changed the day on screen to \"\(valueText(day))\""
        )
        app.buttons["Close Rewind"].tap()
        XCTAssertTrue(day.waitUntilGone(timeout: 5), "Close left the Rewind card up")
        XCTAssertTrue(button.waitUntil(value: "Los Angeles County, 0 percent", timeout: 30),
                      "after Rewind the button reads \"\(button.value as? String ?? "")\": the fix never landed")
    }
}

/// Swipes the open sheet's list up until `element` is on screen (at most 12 times). A swipe moves it about 650 pt, some
/// 200 of them after the lift, so in landscape it can carry a row past the screen: `MilestonesParts` has its own there.
@MainActor
func scrollSheet(_ app: XCUIApplication, to element: XCUIElement) -> Bool {
    for _ in 0 ..< 12 {
        if element.exists, element.isHittable { return true }
        let list = app.collectionViews.firstMatch
        if list.exists { list.swipeUp() } else { app.swipeUp() }
    }
    return element.exists && element.isHittable
}

/// Drags the sheet's list 200pt or so at a time, without a fling, until
/// the middle of `element` is clear of the bar and can be tapped:
/// `scrollSheet` can carry a row from below the screen to under the bar in one
/// swipe, and a row under the glass bar still counts as hittable. `towardsTop`
/// goes back up the list.
@MainActor
func creepSheet(_ app: XCUIApplication, to element: XCUIElement, towardsTop: Bool = false) -> Bool {
    let (low, high) = (CGVector(dx: 0.5, dy: 0.8), CGVector(dx: 0.5, dy: 0.55))
    let clear = app.frame.height * 0.2 ... app.frame.height * 0.92
    func isReady() -> Bool { element.exists && element.isHittable && clear.contains(element.frame.midY) }
    for _ in 0 ..< 24 {
        if isReady() { return true }
        let start = app.coordinate(withNormalizedOffset: towardsTop ? high : low)
        let end = app.coordinate(withNormalizedOffset: towardsTop ? low : high)
        start.press(forDuration: 0.02, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0.1)
    }
    return isReady()
}

/// Whether the sheet's list shows `first` above `then`, whatever is on screen:
/// from the top of the list it scrolls down step by step, noting the step at
/// which each row is first seen, and on the step where both are seen it
/// compares their frames. `first` seen at an earlier step, or above `then` on
/// the same step, is in order; `then` seen first, or never both, is not. The
/// sheet must be at the top of its list when called.
@MainActor
func listsInOrder(_ app: XCUIApplication, first: XCUIElement, then second: XCUIElement) -> Bool {
    var firstSeen: Int?
    var secondSeen: Int?
    for step in 0 ..< 14 {
        let firstHere = first.exists && first.isHittable
        let secondHere = second.exists && second.isHittable
        if firstHere, secondHere, firstSeen == nil, secondSeen == nil {
            return first.frame.minY < second.frame.minY
        }
        if firstHere, firstSeen == nil { firstSeen = step }
        if secondHere, secondSeen == nil { secondSeen = step }
        if let firstSeen, let secondSeen { return firstSeen < secondSeen }
        if secondSeen != nil { return false }
        let list = app.collectionViews.firstMatch
        if list.exists { list.swipeUp() } else { app.swipeUp() }
    }
    return false
}

/// An element's value as a string ("" when it has none).
private func valueText(_ element: XCUIElement) -> String {
    element.value as? String ?? ""
}
