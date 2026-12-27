//
//  NeighborhoodBadgePicturesTests.swift
//  BodegasNYCTests
//
//  The Neighborhoods screen and one neighborhood's, as they are drawn, for the
//  badges that are hardest to draw (#297 task D4): the most blocks (Annadale,
//  1,597), the fewest (Stuyvesant Town, 114), one in four parts (the Upper East
//  Side) and a long name (Breezy Point). The pictures go with the run.
//

import SwiftUI
import Testing
import UIKit

@testable import BodegasNYC

@Suite(.serialized)
@MainActor
struct NeighborhoodBadgePicturesTests {
    private static let annadale = "SI0304"
    private static let underWay = [annadale: 0.6, "MN0601": 0.55, "MN0801": 0.3, "QN1403": 0.4]

    private struct Look {
        let name: String
        var isDark = false
        var isHighContrast = false
        var type: UIContentSizeCategory = .large
        var size = CGSize(width: 402, height: 1_560)
    }

    private static let looks = [
        Look(name: "light"), Look(name: "dark", isDark: true), Look(name: "light-contrast", isHighContrast: true),
        Look(name: "dark-contrast", isDark: true, isHighContrast: true)
    ]

    private static func city(finished: Bool) throws -> NeighborhoodCity {
        try #require(try NeighborhoodCity(share: { code in
            underWay[code].map { finished ? 0.97 : $0 } ?? 0
        }, tiers: { code in
            guard let share = underWay[code] else { return [] }
            return finished ? ["25", "50", "75", "finished"] : [("25", 0.25), ("50", 0.5)].filter { $0.1 <= share }.map(\.0)
        }))
    }

    /// protects=task D4: the four hard badges, under way and finished, come up with their streets on the real screen in
    /// light, dark and Increase Contrast, each finished one mostly walked colour and each other mostly ground;
    /// fails_when=no walked colour is on the screen, or finished ones have less of it than those under way;
    /// no_claim=how they look, which is for eyes on the attached pictures.
    @Test func theHardBadgesAreDrawn() async throws {
        for look in Self.looks {
            var inks: [Double] = []
            for finished in [false, true] {
                let viewModel = try Self.city(finished: finished).viewModel()
                let image = try await Self.picture(look) {
                    NavigationStack { NeighborhoodsScreen(viewModel: viewModel, onOpen: { _ in }, onDone: {}) }
                }
                try Self.record(image, "badges-\(finished ? "finished" : "under-way")-\(look.name)")
                inks.append(try Self.cyan(image))
            }
            #expect(inks[0] > 0.004 && inks[1] > inks[0] * 2, "\(look.name): \(inks)")
        }
    }

    /// protects=DS6 and Dynamic Type: one neighborhood's screen in light and dark with the hairlines of its unwalked
    /// streets, and both screens at the largest accessibility size; fails_when=one comes up without its badge;
    /// no_claim=how they look (the pictures).
    @Test func aNeighborhoodAndLargeType() async throws {
        let viewModel = try Self.city(finished: false).viewModel()
        let tall = CGSize(width: 402, height: 760)
        for look in [Look(name: "light", size: tall), Look(name: "dark", isDark: true, size: tall),
                     Look(name: "light-contrast", isHighContrast: true, size: tall),
                     Look(name: "ax5", type: .accessibilityExtraExtraExtraLarge, size: CGSize(width: 402, height: 1_300))] {
            let image = try await Self.picture(look) {
                NavigationStack { NeighborhoodDetailScreen(viewModel: viewModel, code: Self.annadale, onDone: {}) }
            }
            try Self.record(image, "detail-annadale-\(look.name)")
            #expect(try Self.cyan(image) > 0.004, "\(look.name)")
        }
        for look in [
            Look(name: "ax5", type: .accessibilityExtraExtraExtraLarge, size: CGSize(width: 402, height: 1_560)),
            Look(name: "375pt", size: CGSize(width: 375, height: 1_560)),
            Look(name: "wide", size: CGSize(width: 874, height: 1_300))
        ] {
            let image = try await Self.picture(look) {
                NavigationStack { NeighborhoodsScreen(viewModel: viewModel, onOpen: { _ in }, onDone: {}) }
            }
            try Self.record(image, "badges-\(look.name)")
            #expect(try Self.cyan(image) > 0.002, "\(look.name)")
        }
    }

    private static func picture(_ look: Look, @ViewBuilder _ content: () -> some View) async throws -> UIImage {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: look.size)
        window.overrideUserInterfaceStyle = look.isDark ? .dark : .light
        window.traitOverrides.accessibilityContrast = look.isHighContrast ? .high : .normal
        window.traitOverrides.preferredContentSizeCategory = look.type
        window.rootViewController = UIHostingController(rootView: content())
        window.isHidden = false
        // The streets' pictures come after the outlines, off the main actor.
        try await Task.sleep(for: .milliseconds(900))
        window.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(size: look.size, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        window.isHidden = true
        return image
    }

    private static func record(_ image: UIImage, _ name: String) throws {
        Attachment.record(try #require(image.pngData()), named: "neighborhoods-\(name).png")
    }

    /// How much of `image` is a cyan: much more blue than red.
    private static func cyan(_ image: UIImage) throws -> Double {
        let source = try #require(image.cgImage)
        let (width, height) = (source.width / 2, source.height / 2)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = try #require(CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        let count = stride(from: 0, to: pixels.count, by: 4).count { Int(pixels[$0 + 2]) - Int(pixels[$0]) > 80 }
        return Double(count) / Double(width * height)
    }
}
