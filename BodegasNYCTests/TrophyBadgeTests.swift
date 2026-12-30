//
//  TrophyBadgeTests.swift
//  BodegasNYCTests
//
//  The trophy case's own shapes and whether they can be told from what they
//  are on (#323 PR 1, design DS3, DS4, DS7, DS8, task D5).
//

import SwiftUI
import Testing
import UIKit

@testable import BodegasNYC

@Suite
@MainActor
struct TrophyBadgeTests {
    private static let frame = CGRect(x: 0, y: 0, width: 80, height: 80)

    /// protects=DS3: the marker's fill comes up from its bottom by the share, nothing at none and all of it at one;
    /// fails_when=it fills from the top, by the frame and not the marker, or past its end; no_claim=how it looks.
    @Test func theMarkerFillsFromItsBottom() {
        let marker = FreewayMarker().path(in: Self.frame).boundingRect
        #expect(abs(marker.minY - 4.8) < 0.01 && abs(marker.maxY - 75.2) < 0.01)
        for share in [0.001, 0.25, 0.48, 1] {
            let level = FreewayMarkerLevel(driven: share).path(in: Self.frame).boundingRect
            #expect(abs(level.maxY - marker.maxY) < 0.01)
            #expect(abs(level.height - marker.height * share) < 0.01, "\(share)")
        }
        #expect(FreewayMarkerLevel(driven: 0).path(in: Self.frame).boundingRect.height == 0)
        #expect(FreewayMarkerLevel(driven: 1.2).path(in: Self.frame) == FreewayMarkerLevel(driven: 1).path(in: Self.frame))
    }

    /// protects=DS5: four kinds of first, four glyphs, each inside its ring with its holes open; fails_when=two share a
    /// glyph, one touches the ring, or the pin's or the car's hole is filled; no_claim=that each reads as what it is.
    @Test func eachFirstHasItsGlyph() {
        typealias First = TrophyCaseContent.First
        let glyphs = First.allCases.map { FirstGlyph(first: $0).path(in: Self.frame) }
        for (index, glyph) in glyphs.enumerated() {
            let box = glyph.boundingRect
            #expect(!glyph.isEmpty && !glyphs[..<index].contains(glyph))
            for corner in [CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.maxY)] {
                #expect(hypot(corner.x - 40, corner.y - 40) < 31, "\(First.allCases[index])")
            }
        }
        // The hole's middle, 7 units over the badge's, and the window's.
        #expect(!FirstGlyph(first: .place).path(in: Self.frame).contains(CGPoint(x: 40, y: 40 - 7 * 0.66 * 0.8)))
        #expect(!FirstGlyph(first: .driven).path(in: Self.frame).contains(CGPoint(x: 40, y: 40 - 7 * 0.66 * 0.8)))
    }

    /// protects=task D5: on the trophy case's panel in light, dark and both Increase Contrast appearances, in a sheet or
    /// not, 3 to 1 or better for the marker's outline and its number, over its fill too, for the number cut out of an
    /// earned one, and for the struck medal earned (number on circle) and not (outline and number on the panel), in
    /// every region's colour; white only in light mode; fails_when=dark mode goes back to white, or the fill swallows
    /// the number; no_claim=a rendered pixel, or that the unit's small letters are easy to read.
    @Test func badgesStandOut() {
        let palettes = Set([Region.newYorkCity, .lancaster, .bayArea].map(\.palette))
        var least = Double.infinity
        for (style, scheme) in [(UIUserInterfaceStyle.light, ColorScheme.light), (.dark, .dark)] {
            for contrast in [UIAccessibilityContrast.normal, .high] {
                for level in [UIUserInterfaceLevel.base, .elevated] {
                    let traits = colorTraits(style, contrast).modifyingTraits { $0.userInterfaceLevel = level }
                    func resolved(_ color: Color) -> UIColor { UIColor(color).resolvedColor(with: traits) }
                    let panel = resolved(BadgePanel.ground)
                    let inside = resolved(NeighborhoodFinishedFace.inside(scheme, ground: BadgePanel.ground))
                    #expect((hexString(inside, traits) == "FFFFFF") == (style == .light))
                    for palette in palettes {
                        let gold = resolved(palette.drivenColor), walked = resolved(palette.walkedColor)
                        let fill = Self.mix(gold, over: panel, FreewayMarkerFace.fillOpacity)
                        for (name, one, other) in [
                            ("marker on panel", gold, panel), ("number on panel", resolved(.primary), panel),
                            ("number on fill", resolved(.primary), fill), ("number in earned marker", inside, gold),
                            ("medal on panel", walked, panel), ("number in medal", inside, walked)
                        ] {
                            let ratio = MilestoneMetalColors.contrast(one, other)
                            print("TROPHY-CONTRAST \(style == .dark ? "dark" : "light")"
                                + "\(contrast == .high ? " high" : "") \(level == .base ? "base" : "elevated") "
                                + "\(palette) \(name): \(hexString(one, traits)) on \(hexString(other, traits)) "
                                + String(format: "%.2f", ratio))
                            least = min(least, ratio)
                            #expect(ratio >= 3, "\(name), \(palette)")
                        }
                    }
                }
            }
        }
        print(String(format: "TROPHY-CONTRAST least %.2f", least))
    }

    /// `color` at `opacity` over `ground`.
    private static func mix(_ color: UIColor, over ground: UIColor, _ opacity: Double) -> UIColor {
        func parts(_ color: UIColor) -> [CGFloat] {
            var (red, green, blue): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
            color.getRed(&red, green: &green, blue: &blue, alpha: nil)
            return [red, green, blue]
        }
        let mixed = zip(parts(color), parts(ground)).map { $0 * opacity + $1 * (1 - opacity) }
        return UIColor(red: mixed[0], green: mixed[1], blue: mixed[2], alpha: 1)
    }
}
