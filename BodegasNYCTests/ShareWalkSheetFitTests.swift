//
//  ShareWalkSheetFitTests.swift
//  BodegasNYCTests
//
//  The Share a Walk form's width (#292), laid out in a window as wide as a
//  phone and read back from UIKit: the scroll view's content and the two
//  date buttons, which are as wide as their dates are written whatever they
//  are offered. The picked date changes on the live form, as a reader's pick
//  does.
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

    private typealias Category = UIContentSizeCategory
    private static let ax3 = Category.accessibilityExtraLarge
    private static let ax4 = Category.accessibilityExtraExtraLarge
    private static let ax5 = Category.accessibilityExtraExtraExtraLarge

    /// 320 pt is a 375 pt phone with Display Zoom on.
    private static let zoomed = Phone(name: "SE zoomed", size: CGSize(width: 320, height: 568))
    private static let se = Phone(name: "SE", size: CGSize(width: 375, height: 667))
    private static let pro = Phone(name: "17 Pro", size: CGSize(width: 402, height: 874))
    private static let phones = [
        zoomed, se, pro,
        Phone(name: "SE landscape", size: CGSize(width: 667, height: 375)),
        Phone(name: "17 Pro landscape", size: CGSize(width: 874, height: 402))
    ]

    private static let calendar = WalkedDayKey.calendar(in: Region.newYorkCity.timeZone)
    private static func date(_ month: Int, _ day: Int) -> Date {
        WalkedDayKey(value: 20260000 + month * 100 + day).noon(in: Region.newYorkCity.timeZone)
    }

    /// The form in a window, open on January 1, 2026 with today on December 31, so every date of 2026 can be picked.
    /// The estimate line shows.
    @MainActor
    private final class Form {
        let window: UIWindow
        let phone: Phone

        init(_ state: State = .making, on phone: Phone, size: Category, locale: String = "en_US") async throws {
            self.phone = phone
            let first = WalkedDayKey(value: 20260101)
            let today = WalkedDayKey(value: 20261231)
            let blocks: Set<UInt32> = state == .tooManyBlocks ? Set(1 ... 5_001) : [1, 2]
            let viewModel = try MilestoneFixtures.viewModel(
                makeInMemoryModelContainer(), MilestoneBench(now: today.noon(in: .newYork)).engine()
            )
            let region = Region.newYorkCity
            viewModel.regionHistories[region.id] = WalkedHistory(
                days: [WalkedDaySummary(day: first, walkedIDs: blocks, newCount: blocks.count, meters: 400)],
                cumulative: [], estimatedThroughDay: first, version: 1
            )
            let sheet = ShareWalkSheet(
                viewModel: viewModel, region: region, preset: state == .noBlocks ? today : first,
                now: today.noon(in: region.timeZone)
            )
            window = UIWindow(frame: CGRect(origin: .zero, size: phone.size))
            window.traitOverrides.preferredContentSizeCategory = size
            window.rootViewController = UIHostingController(rootView: sheet.environment(\.locale, Locale(identifier: locale)))
            window.isHidden = false
            await settle()
        }

        func close() {
            window.isHidden = true
            window.rootViewController = nil
        }

        /// The bar's measured height moves Share between the bar and the scroll: a few passes to settle. Each sleep
        /// only gives the run loop a turn: after 2 ms ones every form here had the frames it had after ten more
        /// passes of 10 ms (checked once in all these tests, #311).
        func settle() async {
            for _ in 0 ..< 5 {
                window.layoutIfNeeded()
                try? await Task.sleep(for: .milliseconds(2))
            }
        }

        var contentWidth: CGFloat { all(UIScrollView.self, in: window).first?.contentSize.width ?? .infinity }
        /// From, then To.
        var pickers: [UIDatePicker] { all(UIDatePicker.self, in: window).sorted { frame($0).minY < frame($1).minY } }

        /// The button as wide as its own date needs, at its place in the window. (Its bounds can lag its date in a host.)
        func frame(_ picker: UIDatePicker) -> CGRect {
            var frame = picker.convert(picker.bounds, to: window)
            frame.size.width = max(frame.width, picker.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width)
            return frame
        }

        /// Picks `date` as the calendar does.
        func pick(_ date: Date, in picker: UIDatePicker) async {
            picker.date = date
            picker.sendActions(for: .valueChanged)
            await settle()
        }

        private func all<V: UIView>(_ type: V.Type, in view: UIView) -> [V] {
            ((view as? V).map { [$0] } ?? []) + view.subviews.flatMap { all(type, in: $0) }
        }
    }

    /// Nothing wider than the phone, both buttons inside the panel (16 pt from each edge of the page) with at least
    /// 4 pt to spare, on the row's leading inset and the same height.
    private func expectFits(_ form: Form, _ context: String) {
        let width = form.phone.size.width
        #expect(form.contentWidth <= width, "\(context): the form is \(form.contentWidth) pt wide")
        let frames = form.pickers.map(form.frame)
        #expect(frames.count == 2, "\(context): \(frames.count) date buttons")
        for frame in frames {
            #expect(frame.minX >= 32 && frame.maxX <= width - 16 - 4, "\(context): a date button is at \(frame)")
        }
        if frames.count == 2 {
            #expect(abs(frames[0].height - frames[1].height) < 1, "\(context): From and To differ, \(frames)")
        }
    }

    /// protects=#292: in every state the form can open in, at the default text size and the accessibility sizes, the
    /// form is no wider than the phone and both date buttons end inside their panel at one size;
    /// fails_when=anything widens the form past the screen, as the largest size did at 375 pt;
    /// no_claim=the ready and failed pictures (simulator captures), Bold Text, other dates (the tests below).
    @Test(arguments: State.allCases, [
        UIContentSizeCategory.large, .accessibilityMedium, .accessibilityLarge, .accessibilityExtraLarge,
        .accessibilityExtraExtraLarge, .accessibilityExtraExtraExtraLarge
    ])
    func theFormIsNoWiderThanThePhone(state: State, size: UIContentSizeCategory) async throws {
        for phone in Self.phones {
            let form = try await Form(state, on: phone, size: size)
            expectFits(form, "\(state) on \(phone.name) at \(size.rawValue)")
            form.close()
        }
    }

    /// protects=#292 QA: picking dates on the open form, narrow to wide and back, keeps each date button the same view
    /// at the same size, From's equal to To's, with nothing past the row, and the pick is applied (From past To
    /// brings To along); fails_when=the size follows the date (a swapped picker closes its calendar and can lose the
    /// pick); no_claim=the calendar popover itself (`ShareWalkUITests`).
    @Test func pickingDatesNeverChangesTheButtons() async throws {
        // English: July 1 is the narrowest date of 2026 and May 26 the widest; May 20 is wide too.
        let picks = [(1, 20), (5, 1), (5, 20), (7, 1), (5, 26), (7, 1), (11, 25), (5, 26), (1, 1), (12, 31)]
        for phone in [Self.zoomed, Self.se, Self.pro] {
            for size in [Self.ax3, Self.ax4, Self.ax5] {
                let form = try await Form(on: phone, size: size)
                let opened = form.pickers
                let height = try #require(opened.first).bounds.height
                var latest = Self.date(1, 1)
                for (month, day) in picks {
                    let date = Self.date(month, day)
                    latest = max(latest, date)
                    await form.pick(date, in: opened[0])
                    let context = "\(phone.name) at \(size.rawValue), From \(month)/\(day)"
                    let now = form.pickers
                    #expect(now.count == 2 && now[0] === opened[0] && now[1] === opened[1], "\(context): a date button was swapped")
                    #expect(now.allSatisfy { abs($0.bounds.height - height) < 1 }, "\(context): the size changed")
                    #expect(Self.calendar.isDate(opened[0].date, inSameDayAs: date), "\(context): From shows \(opened[0].date)")
                    #expect(Self.calendar.isDate(opened[1].date, inSameDayAs: latest), "\(context): To shows \(opened[1].date)")
                    expectFits(form, context)
                }
                form.close()
            }
        }
    }

    /// protects=#292: the size each phone shows in English, written down here: the reader's own wherever the widest date
    /// fits with up to 12 pt of the trailing inset given up, else the next that does; fails_when=a button is shrunk
    /// where a few points would do (the 17 Pro at the largest size), or further than needed; no_claim=Bold Text.
    @Test func theSizeEachPhoneShows() async throws {
        let ax2 = Category.accessibilityLarge
        let expected: [(phone: Phone, size: Category, shown: Category)] = [
            (Self.zoomed, ax2, ax2), (Self.zoomed, Self.ax3, Self.ax3), (Self.zoomed, Self.ax4, Self.ax3), (Self.zoomed, Self.ax5, Self.ax3),
            (Self.se, Self.ax3, Self.ax3), (Self.se, Self.ax4, Self.ax4), (Self.se, Self.ax5, Self.ax4),
            (Self.pro, Self.ax3, Self.ax3), (Self.pro, Self.ax4, Self.ax4), (Self.pro, Self.ax5, Self.ax5)
        ]
        // A system date button at each size, in a phone wide enough for all: the 17 Pro in landscape.
        var heights: [Category: CGFloat] = [:]
        for size in [ax2, Self.ax3, Self.ax4, Self.ax5] {
            let form = try await Form(on: Self.phones[4], size: size)
            heights[size] = form.pickers.first?.bounds.height
            form.close()
        }
        #expect(Set(heights.values).count == 4, "the sizes are not told apart: \(heights)")
        for row in expected {
            let form = try await Form(on: row.phone, size: row.size)
            let shown = try #require(form.pickers.first).bounds.height
            let height = try #require(heights[row.shown])
            // Within a point: layout rounds to pixels, and the sizes are about 8 pt apart.
            #expect(abs(shown - height) < 1, "\(row.phone.name) at \(row.size.rawValue) is \(shown), not \(height) pt")
            form.close()
        }
    }

    /// protects=#292: in languages with longer dates no date of the year passes the row at 375 and 402 pt, checked
    /// against the live buttons for all 365; fails_when=the widest date is missed or assumed to be English;
    /// no_claim=every language, other years (their digits change the width by a point or so).
    @Test(arguments: ["en_US", "de_DE", "fr_FR", "ru_RU", "es_MX"])
    func noDateOfTheYearPassesTheRow(locale: String) async throws {
        for phone in [Self.se, Self.pro] {
            let form = try await Form(on: phone, size: Self.ax5, locale: locale)
            let picker = try #require(form.pickers.first)
            #expect(picker.locale?.identifier == locale)
            let leading = form.frame(picker).minX
            var widest: (width: CGFloat, day: Date) = (0, .distantPast)
            var narrowest = CGFloat.infinity
            for offset in 0 ..< 365 {
                let day = try #require(Self.calendar.date(byAdding: .day, value: offset, to: Self.date(1, 1)))
                picker.date = day
                picker.setNeedsLayout()
                picker.layoutIfNeeded()
                let width = picker.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width
                if width > widest.width { widest = (width, day) }
                narrowest = min(narrowest, width)
            }
            #expect(widest.width > narrowest + 10, "the measured widths do not follow the date")
            #expect(leading + widest.width <= phone.size.width - 16 - 4, "\(locale) on \(phone.name): \(widest)")
            form.close()
        }
    }
}
