//
//  RecorderTallyTests.swift
//  BodegasNYCTests
//
//  The counting half of the recorder's journal (#317): why a fix is
//  rejected, what a minute adds up to, and when a `minute` line is due.
//  Values only: no recorder, no file, no clock but the dates passed in.
//

import CoreLocation
import Foundation
import Testing

@testable import BodegasNYC

@Suite
struct RecorderTallyTests {
    private static let start = Date(timeIntervalSince1970: 1_900_000_000)

    private static func minutes(_ count: Double) -> Date { start.addingTimeInterval(count * 60) }

    private static func fix(
        accuracy: CLLocationAccuracy = 10, age: TimeInterval = 0, speed: CLLocationSpeed = 1, now: Date = start
    ) -> CLLocation {
        CLLocation(
            coordinate: WalkFixes.origin, altitude: 0, horizontalAccuracy: accuracy, verticalAccuracy: 10,
            course: 0, speed: speed, timestamp: now.addingTimeInterval(-age)
        )
    }

    // MARK: Why a fix is rejected

    /// protects=each reason for the fix it names, the limits included (50 m, 30 s and 15 m pass);
    /// fails_when=a reason is given to the wrong rule or a boundary fix is rejected; no_claim=what Core Location
    /// delivers.
    @Test func eachRuleHasItsOwnReason() {
        func reason(_ fix: CLLocation, from distance: CLLocationDistance? = nil) -> FixRejection? {
            WalkRecorder.rejection(of: fix, now: Self.start, distanceFromLastSaved: distance)
        }
        #expect(reason(Self.fix(accuracy: 50.1)) == .inaccurate)
        #expect(reason(Self.fix(accuracy: -1)) == .inaccurate)
        #expect(reason(Self.fix(age: 30.5)) == .stale)
        #expect(reason(Self.fix(age: -30.5)) == .stale)
        #expect(reason(Self.fix(), from: 14.99) == .close)
        #expect(reason(Self.fix(accuracy: 50, age: 30), from: 15) == nil)
        #expect(reason(Self.fix()) == nil)
    }

    /// protects=accuracy is judged before age, and both before the spacing, so one fix has one reason;
    /// fails_when=an inaccurate and stale fix reads `stale`, or either reads `close`; no_claim=none beyond protects.
    @Test func inaccurateComesBeforeStaleBeforeClose() {
        let both = Self.fix(accuracy: 80, age: 45)
        let stale = Self.fix(age: 45)
        #expect(WalkRecorder.rejection(of: both, now: Self.start, distanceFromLastSaved: 1) == .inaccurate)
        #expect(WalkRecorder.rejection(of: stale, now: Self.start, distanceFromLastSaved: 1) == .stale)
    }

    /// protects=the spacing's reason follows the fix's own speed, 45 m above 7 m/s; fails_when=`rejection` leaves
    /// the speed out, so a drive keeps a fix every 15 m; no_claim=none beyond protects.
    @Test func closeFollowsTheFixesSpeed() {
        let fast = Self.fix(speed: 20)
        #expect(WalkRecorder.rejection(of: fast, now: Self.start, distanceFromLastSaved: 44.9) == .close)
        #expect(WalkRecorder.rejection(of: fast, now: Self.start, distanceFromLastSaved: 45) == nil)
        #expect(WalkRecorder.rejection(of: Self.fix(speed: 7), now: Self.start, distanceFromLastSaved: 20) == nil)
    }

    /// protects=which fixes are saved: a fix has no reason exactly when the two rules the recorder used before both
    /// pass, over 6 accuracies, 5 ages, 4 speeds and 7 distances (AC 2); fails_when=`rejection` drops a fix the old
    /// guard kept or keeps one it dropped; no_claim=the two rules themselves, which `WalkRecorderTests` and
    /// `RecorderSpacingTests` pin.
    @Test func aReasonIsGivenExactlyWhenTheOldRulesDroppedTheFix() {
        for accuracy in [-1.0, 0, 10, 50, 50.01, 400] {
            for age in [-31.0, -30, 0, 30, 31] {
                for speed in [-1.0, 7, 7.1, 30] {
                    for distance in [nil, 0, 14.99, 15, 44.99, 45, 900] as [Double?] {
                        let fix = Self.fix(accuracy: accuracy, age: age, speed: speed)
                        let isKept = WalkRecorder.isTrustworthy(fix, now: Self.start)
                            && WalkRecorder.keepsFix(distanceFromLastSaved: distance, speed: speed)
                        let reason = WalkRecorder.rejection(of: fix, now: Self.start, distanceFromLastSaved: distance)
                        #expect((reason == nil) == isKept, "\(accuracy) m, \(age) s, \(speed) m/s, \(distance ?? -1) m on")
                    }
                }
            }
        }
    }

    // MARK: Counting

    /// protects=every located update lands in one count, so they add up (eng E8), an update with no location is
    /// delivered only, and `fast` and the maxima cover rejected fixes too, rounded up; fails_when=an outcome is
    /// counted twice or not at all, or the maxima are read from kept fixes only; no_claim=which outcome the recorder
    /// gives a fix (`WalkRecorderJournalTests`).
    @Test func everyLocatedUpdateIsCountedOnce() throws {
        var tally = RecorderTally(since: Self.start)
        let outcomes: [(CLLocation, RecorderTally.Outcome)] = [
            (Self.fix(speed: 8), .kept), (Self.fix(speed: 7), .kept), (Self.fix(), .unsaved),
            (Self.fix(accuracy: 50.3, speed: 30), .rejected(.inaccurate)), (Self.fix(age: 44.2), .rejected(.stale)),
            (Self.fix(), .rejected(.close)), (Self.fix(), .rejected(.close)), (Self.fix(), .rejected(.close))
        ]
        for (fix, outcome) in outcomes { tally.count(fix, outcome: outcome, now: Self.start) }
        tally.count(nil, outcome: nil, now: Self.start)

        let minute = tally.take(at: Self.minutes(1), isPartial: false)
        let counts = try #require(minute).counts
        #expect(counts == RecorderTally.Counts(
            delivered: 9, located: 8, kept: 2, inaccurate: 1, stale: 1, close: 3, unsaved: 1, fast: 2,
            largestAccuracy: 51, largestAge: 45
        ))
        #expect(counts.kept + counts.inaccurate + counts.stale + counts.close + counts.unsaved == counts.located)
    }

    /// protects=a minute with deliveries but no location has no maxima, and values no phone should send (NaN,
    /// infinite) are counted rather than trapping; fails_when=a maximum is made up, or converting one crashes the
    /// recorder; no_claim=that Core Location ever sends them.
    @Test func maximaNeedALocationAndSurviveAnyValue() throws {
        var tally = RecorderTally(since: Self.start)
        tally.count(nil, outcome: nil, now: Self.start)
        let minute = tally.take(at: Self.minutes(1), isPartial: false)
        let empty = try #require(minute).counts
        #expect(empty.delivered == 1 && empty.largestAccuracy == nil && empty.largestAge == nil)

        for accuracy in [Double.nan, .infinity] {
            tally.count(Self.fix(accuracy: accuracy), outcome: .rejected(.inaccurate), now: Self.start)
        }
        #expect(tally.counts.located == 2)
        #expect(try #require(tally.counts.largestAccuracy) > 50)
    }

    // MARK: When a line is due

    /// protects=AC 4: of 25 empty ticks after one with deliveries, the 1st and one per 10 minutes are lines (3 in
    /// all), each saying it covered its own minute; fails_when=every empty minute is written, none is, or the 10
    /// minutes run from the last delivery; no_claim=the 60 s timer (`WalkRecorderJournalTests`).
    @Test func emptyMinutesThinToOneInTen() {
        var tally = RecorderTally(since: Self.start)
        tally.count(Self.fix(), outcome: .kept, now: Self.start)
        #expect(tally.take(at: Self.minutes(1), isPartial: false) != nil)

        var written: [Int] = []
        for minute in 2 ... 26 {
            guard let line = tally.take(at: Self.minutes(Double(minute)), isPartial: false) else { continue }
            #expect(line.seconds == 60)
            written.append(minute)
        }
        #expect(written == [2, 12, 22])
    }

    /// protects=a process whose first minute is empty says so once, and a minute with deliveries is always a line,
    /// also right after an empty one; fails_when=an idle launch leaves nothing for 10 minutes, or the first
    /// delivery after a pause waits; no_claim=none beyond protects.
    @Test func theFirstMinuteAndEveryDeliveryAreLines() {
        var tally = RecorderTally(since: Self.start)
        #expect(tally.take(at: Self.minutes(1), isPartial: false)?.counts.delivered == 0)
        #expect(tally.take(at: Self.minutes(2), isPartial: false) == nil)
        tally.count(nil, outcome: nil, now: Self.start)
        #expect(tally.take(at: Self.minutes(3), isPartial: false)?.counts.delivered == 1)
    }

    /// protects=a partial flush takes what was counted and restarts the minute, and with nothing delivered writes
    /// nothing and leaves the minute running, so the next tick's seconds are the ones its counts cover;
    /// fails_when=counts are written twice, an empty flush writes a line, or it shortens the next one;
    /// no_claim=what makes the recorder flush (`WalkRecorderJournalTests`).
    @Test func aPartialFlushTakesOnlyWhatWasCounted() {
        var tally = RecorderTally(since: Self.start)
        #expect(tally.take(at: Self.start.addingTimeInterval(20), isPartial: true) == nil)
        tally.count(Self.fix(), outcome: .kept, now: Self.start)
        let flushed = tally.take(at: Self.start.addingTimeInterval(35), isPartial: true)
        #expect(flushed?.isPartial == true && flushed?.seconds == 35 && flushed?.counts.kept == 1)

        tally.count(Self.fix(), outcome: .rejected(.close), now: Self.start)
        let ticked = tally.take(at: Self.start.addingTimeInterval(60), isPartial: false)
        #expect(ticked?.isPartial == false && ticked?.seconds == 25)
        #expect(ticked?.counts.kept == 0 && ticked?.counts.close == 1)
    }
}
