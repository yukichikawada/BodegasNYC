//
//  ShareWalkSheetFitTests.swift
//  BodegasNYCTests
//
//  The Share a Walk form's width (#292), laid out in a window as wide as a
//  phone and read back from UIKit: the scroll view's content and the two
//  date buttons, whose width UIKit fixes for the text size whatever it is
//  offered. The pinned test device is 402 pt wide, where the largest size
//  just fits, so a UI test there cannot show the fault.
//

import SwiftUI
import Testing

@testable import BodegasNYC

@MainActor
struct ShareWalkSheetFitTests {
    enum State: CaseIterable {
        case making, noBlocks, tooManyBlocks
    }

    struct Phone {
        let name: String
        let size: CGSize
    }

    /// 320 pt is a 375 pt phone with Display Zoom on.
    private static let phones = [
        Phone(name: "SE zoomed", size: CGSize(width: 320, height: 568)),
        Phone(name: "SE", size: CGSize(width: 375, height: 667)),
        Phone(name: "17 Pro", size: CGSize(width: 402, height: 874)),
        Phone(name: "SE landscape", size: CGSize(width: 667, height: 375)),
        Phone(name: "17 Pro landscape", size: CGSize(width: 874, height: 402))
    ]

    /// What UIKit laid out: the scroll's content width and the From and To buttons in the window.
    private struct Measured {
        let contentWidth: CGFloat
        let pickers: [CGRect]
    }

    /// The form on November 25, 2026 (among the widest dates), with today a day later. The estimate line shows.
    private func measure(_ state: State, on phone: Phone, size: UIContentSizeCategory) async throws -> Measured {
        let day = WalkedDayKey(value: 20261125)
        let today = WalkedDayKey(value: 20261126)
        let blocks: Set<UInt32> = state == .tooManyBlocks ? Set(1 ... 5_001) : [1, 2]
        let viewModel = try MilestoneFixtures.viewModel(
            makeInMemoryModelContainer(), MilestoneBench(now: today.noon(in: .newYork)).engine()
        )
        let region = Region.newYorkCity
        viewModel.regionHistories[region.id] = WalkedHistory(
            days: [WalkedDaySummary(day: day, walkedIDs: blocks, newCount: blocks.count, meters: 400)],
            cumulative: [], estimatedThroughDay: day, version: 1
        )
        let sheet = ShareWalkSheet(
            viewModel: viewModel, region: region, preset: state == .noBlocks ? today : day, now: today.noon(in: region.timeZone)
        )
        let window = UIWindow(frame: CGRect(origin: .zero, size: phone.size))
        window.traitOverrides.preferredContentSizeCategory = size
        window.rootViewController = UIHostingController(rootView: sheet)
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        // The bar's measured height moves Share between the bar and the scroll: a few passes to settle.
        for _ in 0 ..< 5 {
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(10))
        }
        func all<V: UIView>(_ type: V.Type, in view: UIView) -> [V] {
            ((view as? V).map { [$0] } ?? []) + view.subviews.flatMap { all(type, in: $0) }
        }
        let scroll = try #require(all(UIScrollView.self, in: window).first, "\(phone.name): the form has no scroll view")
        return Measured(
            contentWidth: scroll.contentSize.width,
            pickers: all(UIDatePicker.self, in: scroll).map { $0.convert($0.bounds, to: window) }
        )
    }

    /// protects=#292: in every state the form can open in, at the default text size and the accessibility sizes, the
    /// form is no wider than the phone and both date buttons end at the row's inset, 32 pt from the edge;
    /// fails_when=a date button (or anything else) widens the form past the screen, as the largest size did at 375 pt;
    /// no_claim=the ready and failed pictures (simulator captures), Bold Text, dates in other languages.
    @Test(arguments: State.allCases, [
        UIContentSizeCategory.large, .accessibilityMedium, .accessibilityLarge, .accessibilityExtraLarge,
        .accessibilityExtraExtraLarge, .accessibilityExtraExtraExtraLarge
    ])
    func theFormIsNoWiderThanThePhone(state: State, size: UIContentSizeCategory) async throws {
        for phone in Self.phones {
            let form = try await measure(state, on: phone, size: size)
            let context = "\(state) on \(phone.name) at \(size.rawValue)"
            #expect(form.contentWidth <= phone.size.width, "\(context): the form is \(form.contentWidth) pt wide")
            #expect(form.pickers.count == 2, "\(context): \(form.pickers.count) date buttons")
            for picker in form.pickers {
                #expect(picker.minX >= 32 && picker.maxX <= phone.size.width - 32, "\(context): a date button is at \(picker)")
            }
        }
    }

    /// protects=#292: only a date button that does not fit gives up text size, and only as much as it must: at the
    /// largest size it is full size on the 17 Pro, one step down on the SE, and still larger there than two steps down;
    /// fails_when=the buttons are capped where they fit, or shrink further than needed; no_claim=the exact point sizes.
    @Test func aDateButtonKeepsTheLargestSizeThatFits() async throws {
        func height(_ phone: String, _ size: UIContentSizeCategory) async throws -> CGFloat {
            let phone = try #require(Self.phones.first { $0.name == phone })
            return try #require(await measure(.making, on: phone, size: size).pickers.first).height
        }
        let largest = try await height("17 Pro", .accessibilityExtraExtraExtraLarge)
        let oneDown = try await height("17 Pro", .accessibilityExtraExtraLarge)
        let twoDown = try await height("17 Pro", .accessibilityExtraLarge)
        #expect(largest > oneDown + 2 && oneDown > twoDown + 2, "\(largest), \(oneDown), \(twoDown)")
        let expected: [(phone: String, size: UIContentSizeCategory, height: CGFloat)] = [
            ("17 Pro landscape", .accessibilityExtraExtraExtraLarge, largest),
            ("SE landscape", .accessibilityExtraExtraExtraLarge, largest),
            ("SE", .accessibilityExtraExtraExtraLarge, oneDown),
            ("SE", .accessibilityExtraExtraLarge, oneDown)
        ]
        for row in expected {
            // Within a point: the window conversion rounds, and the sizes are 8 pt apart.
            let shown = try await height(row.phone, row.size)
            #expect(abs(shown - row.height) < 1, "\(row.phone) at \(row.size.rawValue) is \(shown), not \(row.height) pt")
        }
    }
}
