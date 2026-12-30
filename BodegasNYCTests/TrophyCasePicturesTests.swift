//
//  TrophyCasePicturesTests.swift
//  BodegasNYCTests
//
//  The trophy case as it is drawn, with every badge there is, for eyes (#323
//  design task D4): a place with 30,000 walked blocks and one with a few
//  hundred, finished places, freeways and medals under way and earned, and the
//  firsts. The pictures go with the run.
//
//  Opt-in (`TEST_RUNNER_BODEGAS_TROPHY_TESTS=1`, or
//  `TEST_RUNNER_BODEGAS_PERF_TESTS=1`), as `NeighborhoodBadgePicturesTests`.
//

import SwiftUI
import Testing
import UIKit

@testable import BodegasNYC

@Suite(.serialized, .enabled(
    if: ["BODEGAS_TROPHY_TESTS", "BODEGAS_PERF_TESTS"].contains { ProcessInfo.processInfo.environment[$0] == "1" },
    "set TEST_RUNNER_BODEGAS_TROPHY_TESTS=1 for the pictures"
))
@MainActor
struct TrophyCasePicturesTests {
    private typealias Pictures = NeighborhoodBadgePicturesTests

    private static func record(_ image: UIImage, _ name: String) throws {
        Attachment.record(try #require(image.pngData()), named: "trophy-\(name).png")
    }

    /// protects=task D4: the whole trophy case comes up in light, dark and both Increase Contrast appearances, at the
    /// largest type, on a narrow phone and in landscape; fails_when=a picture is of one colour; no_claim=how it looks,
    /// which is for eyes on the attached pictures.
    @Test func everyBadgeIsDrawn() async throws {
        let viewModel = try #require(try TrophyCity.everyBadge(version: 323_300)).viewModel()
        let ax5 = UIContentSizeCategory.accessibilityExtraExtraExtraLarge
        // No taller: a window of 3,100pt comes out blank. So three parts of the screen.
        let tall = CGSize(width: 402, height: 1_560)
        for look in [
            Pictures.Look(name: "light", size: tall), .init(name: "dark", isDark: true, size: tall),
            .init(name: "light-contrast", isHighContrast: true, size: tall),
            .init(name: "dark-contrast", isDark: true, isHighContrast: true, size: tall),
            .init(name: "ax5", type: ax5, size: tall), .init(name: "375pt", size: CGSize(width: 375, height: 1_300)),
            .init(name: "wide", size: CGSize(width: 874, height: 1_300))
        ] {
            for (part, row) in [("top", nil), ("middle", "2.freeway.405"), ("end", "first.walked")] {
                let image = try await Pictures.picture(look) {
                    NavigationStack {
                        TrophyCaseScreen(viewModel: viewModel, openingRow: row, onOpen: { _ in }, onDone: {})
                    }
                }
                try Self.record(image, "\(look.name)-\(part)")
                #expect(try #require(image.pngData()).count > 60_000, "\(look.name) \(part)")
            }
        }
    }

    /// protects=PR 2: a detail of each family comes up in light, dark and both Increase Contrast appearances and at the
    /// largest type, with every tier; fails_when=a picture is of one colour; no_claim=how it looks, which is for eyes.
    @Test func everyDetailIsDrawn() async throws {
        let viewModel = try #require(try TrophyCity.everyBadge(version: 323_500)).viewModel()
        viewModel.milestoneRecord.snapshot?.regions[2]?.measures.directions = [
            405: ["north": .init(count: 62, total: 100), "south": .init(count: 34, total: 100)]
        ]
        let details: [(String, MilestoneLadder)] = [
            ("place", .place(.area(region: 2, code: 1))), ("finished", .place(.area(region: 3, code: 2))),
            ("blocks", .distance(region: 1)), ("miles", .distance(region: 2)),
            ("freeway", .freeway(region: 2, route: 405)), ("earned", .freeway(region: 2, route: 14))
        ]
        let size = CGSize(width: 402, height: 780), tall = CGSize(width: 402, height: 1_300)
        for look in [
            Pictures.Look(name: "light", size: size), .init(name: "dark", isDark: true, size: size),
            .init(name: "light-contrast", isHighContrast: true, size: size),
            .init(name: "dark-contrast", isDark: true, isHighContrast: true, size: size),
            .init(name: "ax5", type: .accessibilityExtraExtraExtraLarge, size: tall)
        ] {
            for (name, ladder) in details {
                let image = try await Pictures.picture(look) {
                    NavigationStack { MilestoneDetailScreen(viewModel: viewModel, ladder: ladder, onDone: {}) }
                }
                try Self.record(image, "detail-\(name)-\(look.name)")
                #expect(try #require(image.pngData()).count > 30_000, "\(look.name) \(name)")
            }
        }
    }

    /// protects=task D4's dense place: New York City with 95,000 of its blocks walked, Los Angeles County with a few
    /// hundred and Lancaster, at 80pt, on the panel in all four appearances; fails_when=nothing is drawn;
    /// no_claim=whether the dense one reads as solid, which is for eyes.
    @Test func theHardPlaces() async throws {
        let city = try #require(try TrophyCity(
            walked: [1: [1: 9_300, 2: 13_987, 3: 23_462, 4: 34_000, 5: 14_251], 2: [1: 1_800, 2: 300]],
            driven: [2: [2: 9_000]], earned: [], version: 323_400
        ))
        let places = PlacesRecord(outlines: city.outlines, streets: city.streets)
        let subjects: [(MilestoneSubject, RegionPalette)] = [
            (.region(1), .newYork), (.region(2), .losAngeles), (.area(region: 2, code: 1), .losAngeles)
        ]
        for look in [
            Pictures.Look(name: "light"), .init(name: "dark", isDark: true),
            .init(name: "light-contrast", isHighContrast: true),
            .init(name: "dark-contrast", isDark: true, isHighContrast: true)
        ] {
            var look = look
            look.size = CGSize(width: 402, height: 260)
            let image = try await Pictures.picture(look) {
                HStack(spacing: 24) {
                    ForEach(subjects, id: \.0) { subject, palette in
                        TrophyBadgeView(
                            cell: .init(
                                id: "\(subject)", badge: .place(subject), name: "", caption: "",
                                tiers: Array(repeating: false, count: 7), palette: palette, accessibilityLabel: ""
                            ),
                            places: places
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(BadgePanel.ground)
            }
            try Self.record(image, "hard-places-\(look.name)")
            #expect(try #require(image.pngData()).count > 5_000)
        }
    }
}
