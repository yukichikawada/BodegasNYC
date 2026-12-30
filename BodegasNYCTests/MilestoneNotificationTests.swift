//
//  MilestoneNotificationTests.swift
//  BodegasNYCTests
//
//  Milestone notifications (#280 PR 4, design DS7, DS10, DS13): what they
//  say, the one ask, what a tap marks and opens, and what Clear History
//  takes away. The pass that posts them is in `MilestoneBackgroundPassTests`.
//

import CoreLocation
import Foundation
import SwiftData
import Testing
import UserNotifications

@testable import BodegasNYC

@Suite
@MainActor
struct MilestoneNotificationTests {
    private typealias F = StreetFixtures
    private typealias M = MilestoneFixtures

    private static func earned(_ id: String, isOld: Bool = false) throws -> EarnedMilestone {
        EarnedMilestone(
            milestone: try #require(MilestoneCatalog.milestone(id: id)),
            entry: MilestoneEntry(
                id: id, earnedDay: 20261203, recordedAt: M.noon(0), seen: isOld, celebrated: isOld
            )
        )
    }

    private static func defaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "MilestoneNotificationTests.\(UUID().uuidString)"))
    }

    // MARK: Words

    private static let manhattan: MilestoneSnapshot = {
        var measures = MilestoneMeasures()
        measures.areas[1] = .init(count: 930, total: 9_300)
        return MilestoneSnapshot(regions: [1: .init(measures: measures)])
    }()

    /// protects=DS13 and DS10's words: a share says its place and its blocks, the others their name alone, several
    /// one line, all by the app's voice rules and never "just"; fails_when=a form changes or breaks a rule;
    /// no_claim=how iOS lays the two lines out.
    @Test func whatItSays() throws {
        func text(_ ids: String...) throws -> [String] {
            let text = try #require(
                AppCopy.milestoneNotification(try ids.map { try Self.earned($0) }, in: Self.manhattan)
            )
            let copies = [text.title, text.body].compactMap(\.self)
            for copy in copies {
                #expect(VoiceRule.allCases.allSatisfy { $0.passes(copy) }, "\(copy.text)")
                #expect(!copy.text.localizedCaseInsensitiveContains("just"))
            }
            return copies.map(\.text)
        }
        #expect(try text("coverage.1.1.10") == ["Ten percent of Manhattan.", "930 blocks."])
        #expect(try text("freeway.2.405") == ["All of the 405."])
        #expect(try text("first.counted.1.3") == ["First block in Brooklyn."])
        #expect(try text("blocks.1.1000") == ["1,000 blocks in New York City."])
        #expect(try text("coverage.1.1.10", "blocks.1.1000", "first.walked") == ["Three new milestones."])
        #expect(AppCopy.milestoneNotification([], in: Self.manhattan) == nil)
    }

    /// protects=the request iOS gets: its words, its milestones for the tap, shown at once with no badge, and
    /// passive with no sound while driving; fails_when=a passive one sounds, or a tap cannot name them;
    /// no_claim=that iOS honours the level (device).
    @Test func theRequest() {
        let note = MilestoneNote(milestones: ["b", "a"], title: "T.", body: "B.", isPassive: false)
        let request = LiveMilestoneNotificationCenter.request(note)
        #expect(request.content.title == "T." && request.content.body == "B." && request.trigger == nil)
        #expect(request.content.badge == nil)
        #expect(request.content.sound != nil && request.content.interruptionLevel == .active)
        #expect(LiveMilestoneNotificationCenter.milestones(in: request.content.userInfo) == ["a", "b"])
        #expect(LiveMilestoneNotificationCenter.milestones(in: ["aps": 1]).isEmpty)
        let passive = LiveMilestoneNotificationCenter.request(
            MilestoneNote(milestones: ["a"], title: "T.", body: nil, isPassive: true)
        )
        #expect(passive.content.sound == nil && passive.content.interruptionLevel == .passive)
    }

    // MARK: The ask

    /// protects=DS10 and AC 16: only a new milestone's first opening offers, while the phone was never asked; it
    /// is offered once, over relaunches; offering raises no prompt, Notify Me does; fails_when=an old or already
    /// celebrated one offers, it comes back, or the prompt comes by itself; no_claim=the row's look (UI test).
    @Test func theRowIsOfferedOnceOnANewMilestone() async throws {
        let center = FakeMilestoneNotificationCenter(.notAsked)
        let defaults = try Self.defaults()
        func launch() -> MilestoneNotifications {
            MilestoneNotifications(center: center, ledger: MilestoneBench(now: M.noon(0)).ledger(), userDefaults: defaults)
        }
        let new = try #require(MilestoneMoment(try Self.earned("coverage.1.1.10"), in: Self.manhattan))
        let old = try #require(MilestoneMoment(try Self.earned("coverage.1.1.10", isOld: true), in: Self.manhattan))
        let notifications = launch()
        #expect(await !notifications.offers(on: old))
        #expect(await notifications.offers(on: new))
        #expect(await notifications.offers(on: new), "asking about it is not showing it")
        #expect(!notifications.showsSettingsItem)
        notifications.didOffer()
        #expect(await !notifications.offers(on: new))
        #expect(await !launch().offers(on: new))
        #expect(center.requests == 0)
        await notifications.requestAccess()
        #expect(center.requests == 1 && notifications.access == .allowed)

        center.state = .allowed
        let allowed = MilestoneNotifications(
            center: center, ledger: MilestoneBench(now: M.noon(0)).ledger(), userDefaults: try Self.defaults()
        )
        #expect(await !allowed.offers(on: new))
    }

    /// protects=DS10's way back: the Settings item is there after a no, after the row was passed over, and after
    /// notifications were turned off in Settings, and not before the ask or while they are on; fails_when=a no is
    /// final, or the item shows to someone never asked; no_claim=the page it opens.
    @Test func theSettingsItemComesAfterANo() async throws {
        let center = FakeMilestoneNotificationCenter(.notAsked)
        center.answer = .denied
        let notifications = MilestoneNotifications(
            center: center, ledger: MilestoneBench(now: M.noon(0)).ledger(), userDefaults: try Self.defaults()
        )
        #expect(!notifications.showsSettingsItem)
        await notifications.refreshAccess()
        #expect(!notifications.showsSettingsItem)
        notifications.didOffer()
        #expect(notifications.showsSettingsItem, "passed over")
        await notifications.requestAccess()
        #expect(notifications.showsSettingsItem, "declined")
        center.state = .allowed
        await notifications.refreshAccess()
        #expect(!notifications.showsSettingsItem)
        center.state = .denied
        await notifications.refreshAccess()
        #expect(notifications.showsSettingsItem, "turned off later")
    }

    // MARK: A tap

    /// A view model over `bench` with a launch's notifications, before any pass.
    private func launch(
        _ container: ModelContainer, _ bench: MilestoneBench, _ center: FakeMilestoneNotificationCenter
    ) throws -> StreetsWalkedViewModel {
        let engine = bench.engine()
        let defaults = try Self.defaults()
        return StreetsWalkedViewModel(
            locationPermissionClient: LocationPermissionClient(),
            modelContainer: container,
            recorder: WalkRecorder(
                modelContainer: container, userDefaults: defaults,
                access: { AuthorizationBox(.authorizedAlways).access }, backend: FakeWalkBackend()
            ),
            userDefaults: defaults,
            motion: FakeMotionProvider(),
            matcher: M.actor(container, engine),
            notifications: MilestoneNotifications(center: center, ledger: engine.ledger, userDefaults: defaults)
        )
    }

    /// protects=DS7 and AC 16 from a cold launch: a tap marks its milestone seen and not celebrated, before any
    /// pass has read the record; it opens that milestone's screen, which celebrates and says its count, once; and
    /// the map has no medal for it; fails_when=the tap is lost before the map is there, opens another, or spends the
    /// celebration; no_claim=waiting behind what is on screen (the UI test).
    @Test func aTapOpensItsMilestoneAndMarksItSeen() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(M.walk100(3), in: container.mainContext)
        let bench = MilestoneBench(now: M.noon(3))
        _ = await M.actor(container, bench.engine()).catchUp()

        let center = FakeMilestoneNotificationCenter()
        let viewModel = try launch(container, bench, center)
        let notifications = try #require(viewModel.notifications)
        center.onTap?(["coverage.1.1.10"])
        let tap = try #require(notifications.tapped)
        #expect(viewModel.milestoneRecord.snapshot == nil)
        let refresh = Task { await viewModel.refreshWalkedBlocks() }
        guard case .screen(let earned) = await viewModel.destination(of: tap) else {
            Issue.record("it opened no screen")
            return
        }
        await refresh.value
        #expect(earned.id == "coverage.1.1.10")
        let moment = try #require(viewModel.openMilestone(earned))
        #expect(moment.celebrates && moment.detail?.hasPrefix("1 of 5 blocks") == true, "\(moment.detail ?? "none")")
        #expect(notifications.take(tap) && !notifications.take(tap))
        let entry = try #require(try bench.entries()["coverage.1.1.10"])
        #expect(entry.seen && !entry.celebrated)
        #expect(viewModel.milestoneOffer.offer?.ids.contains("coverage.1.1.10") != true)
    }

    /// protects=the other taps: a small one opens its detail (#323 DS11), several the trophy case at the first one's cell; one that Clear History took
    /// opens nothing; a newer tap replaces one waiting; fails_when=any opens elsewhere; no_claim=the list itself.
    @Test func whatTheOtherTapsOpen() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(M.walk100(3), in: container.mainContext)
        let bench = MilestoneBench(now: M.noon(3))
        let center = FakeMilestoneNotificationCenter()
        let viewModel = try launch(container, bench, center)
        await viewModel.refreshWalkedBlocks()
        let notifications = try #require(viewModel.notifications)
        func opens(_ ids: Set<String>) async throws -> MilestoneOffer.Destination? {
            center.onTap?(ids)
            return await viewModel.destination(of: try #require(notifications.tapped))
        }
        let small = try #require(MilestoneCatalog.milestone(id: "coverage.1.1.5"))
        #expect(try await opens(["coverage.1.1.5"]) == MilestoneLadder(small).map { .milestone($0) })
        #expect(try await opens(["coverage.1.1.10", "coverage.1.1.5"]) == .list(row: MilestoneLadder(small)?.id))
        #expect(try await opens(["coverage.1.1.75"]) == nil)
        #expect(notifications.tapped?.milestones == ["coverage.1.1.75"])
        center.onTap?([])
        #expect(notifications.tapped?.milestones == ["coverage.1.1.75"], "an empty tap took its place")
    }

    /// protects=owner D3 on the phone's own list: Clear History removes the notifications already delivered and
    /// forgets a tap still waiting; fails_when=a cleared milestone is still named; no_claim=iOS removing them.
    @Test func clearHistoryTakesTheNotificationsAway() async throws {
        let container = try makeInMemoryModelContainer()
        try F.seed(M.walk100(3), in: container.mainContext)
        let center = FakeMilestoneNotificationCenter()
        let viewModel = try launch(container, MilestoneBench(now: M.noon(3)), center)
        await viewModel.refreshWalkedBlocks()
        center.onTap?(["coverage.1.1.10"])
        #expect(center.removals == 0)
        try await viewModel.clearHistory(at: M.noon(4))
        #expect(center.removals == 1 && viewModel.notifications?.tapped == nil)
    }
}
