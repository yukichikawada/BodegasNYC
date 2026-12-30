//
//  TrophyCaseScreenTests.swift
//  BodegasNYCTests
//
//  The trophy case in a window (#323 PR 1): where it opens, and that opening
//  it again draws nothing.
//

import SwiftUI
import Testing
import UIKit

@testable import BodegasNYC

@Suite(.serialized)
@MainActor
struct TrophyCaseScreenTests {
    /// Few blocks, so it is quick; all three regions, so it is long.
    private static func city(version: Int) throws -> TrophyCity {
        try #require(try TrophyCity(
            walked: [1: [1: 50], 2: [1: 50], 3: [1: 50]], routes: [2: [405: 48], 3: [80: 30, 280: 96]],
            earned: ["coverage.1.1.1", "coverage.2.1.1", "coverage.3.1.1", "freeway.3.280", "first.walked"],
            version: version
        ))
    }

    /// How far down a screen that has been up for a moment is.
    private func open(_ viewModel: StreetsWalkedViewModel, at row: String?) async throws -> CGFloat {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 700)
        window.rootViewController = UIHostingController(rootView: NavigationStack {
            TrophyCaseScreen(viewModel: viewModel, openingRow: row, onOpenNeighborhoods: {}, onDone: {})
        })
        window.isHidden = false
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(700))
        func scrollViews(in view: UIView) -> [UIScrollView] {
            [view as? UIScrollView].compactMap(\.self) + view.subviews.flatMap(scrollViews)
        }
        return try #require(scrollViews(in: window).max { $0.contentSize.height < $1.contentSize.height }).contentOffset.y
    }

    /// protects=a medal or a notification opens the trophy case at its cell, two regions down, and See All opens it at
    /// the top; fails_when=the cell is not there to scroll to, so the screen stays at the top; no_claim=that the cell
    /// is on screen and VoiceOver on it (`MilestoneMomentUITests` has the first for a nearer one).
    @Test func itOpensAtItsCell() async throws {
        let viewModel = try Self.city(version: 323_100).viewModel()
        #expect(viewModel.trophyCase.panels.map(\.id).contains(3))
        let top = try await open(viewModel, at: nil)
        #expect(top <= 0)
        let bottom = try await open(viewModel, at: "3.freeway.280")
        #expect(bottom > 700)
    }

    /// protects=criterion 7: the first opening draws the pictures of the places on screen, the second at the same count
    /// none; fails_when=what a picture is kept by changes between two openings; no_claim=how soon they show.
    @Test func openingItAgainDrawsNothing() async throws {
        let viewModel = try Self.city(version: 323_200).viewModel()
        let before = PlacePicture.draws
        _ = try await open(viewModel, at: nil)
        let first = PlacePicture.draws
        #expect(first > before)
        _ = try await open(viewModel, at: nil)
        #expect(PlacePicture.draws == first)
    }
}
