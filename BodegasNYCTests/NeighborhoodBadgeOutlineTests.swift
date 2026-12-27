//
//  NeighborhoodBadgeOutlineTests.swift
//  BodegasNYCTests
//
//  Which pieces of a neighborhood its badge draws, and whether a finished one
//  can be told from its circle (#297 PR 2, DS2 as amended 2026-12-26).
//

import SwiftUI
import Testing
import UIKit

@testable import BodegasNYC

@Suite
@MainActor
struct NeighborhoodBadgeOutlineTests {
    /// A square with `side` degrees to a side, from its south-west corner.
    private static func square(_ latitude: Double, _ longitude: Double, _ side: Double) -> [Coordinate] {
        [(0, 0), (side, 0), (side, side), (0, side)].map {
            Coordinate(latitude: latitude + $0.0, longitude: longitude + $0.1)
        }
    }

    private static func isSame(_ one: CGRect, _ other: CGRect) -> Bool {
        abs(one.minX - other.minX) + abs(one.minY - other.minY) + abs(one.maxX - other.maxX)
            + abs(one.maxY - other.maxY) < 0.01
    }

    /// protects=the badge is fitted to a neighborhood's real pieces: a speck under 2 percent of the largest one's area
    /// is not drawn and shrinks nothing, and one of 2 percent or more is drawn and fitted; fails_when=the speck takes
    /// room, a real second piece goes, or the first piece in the file is taken for the largest; no_claim=how it looks.
    @Test func aSpeckIsLeftOut() {
        let main = Self.square(40.70, -74.00, 0.01)
        // 0.1 of the side is 1 percent of the area; 0.15 is 2.25.
        let speck = Self.square(40.75, -73.90, 0.001)
        let second = Self.square(40.75, -73.90, 0.0015)
        for rings in [[main, speck], [speck, main]] {
            let badge = NeighborhoodBadgeOutline(rings)
            #expect(badge.piecesLeftOut == 1 && Self.isSame(badge.kept.box, ProjectedOutline(rings: [main]).box))
        }
        let both = NeighborhoodBadgeOutline([main, second])
        #expect(both.piecesLeftOut == 0 && Self.isSame(both.kept.box, ProjectedOutline(rings: [main, second]).box))
        #expect(NeighborhoodBadgeOutline([]).kept.path.isEmpty)
    }

    /// protects=a street on a piece that is left out is not drawn, one on the main piece is, even close to the speck or
    /// a little past the edge; fails_when=streets hang in the air where the speck was, or a real one goes with it;
    /// no_claim=a block over the water between two pieces, which goes with the nearer.
    @Test func itsStreetsGoWithIt() {
        let main = Self.square(40.70, -74.00, 0.01)
        let speck = Self.square(40.7105, -73.995, 0.0008)
        let badge = NeighborhoodBadgeOutline([main, speck])
        func street(_ latitude: Double, _ longitude: Double) -> [Coordinate] {
            [0, 0.0002].map { Coordinate(latitude: latitude, longitude: longitude + $0) }
        }
        #expect(badge.leavesOut(street(40.7108, -73.9948)))
        #expect(badge.leavesOut(street(40.7114, -73.9948)), "10 m past the speck's edge")
        #expect(!badge.leavesOut(street(40.705, -73.995)))
        #expect(!badge.leavesOut(street(40.7101, -73.9948)), "10 m past the main piece's edge")
        #expect(!NeighborhoodBadgeOutline([main]).leavesOut(street(40.7108, -73.9948)))
    }

    /// protects=the city's own: Stuyvesant Town and the Upper East Side lose their specks and nothing else, Roosevelt
    /// Island and the Rockaway's pieces stay, no neighborhood loses its last piece, and the borough's map keeps them
    /// all; fails_when=the share or the area is wrong; no_claim=the names printed with the run, for a person to read.
    @Test func theCitysOwn() throws {
        let all = try #require(Region.newYorkCity.neighborhoods)
        func badge(_ code: String) throws -> (left: Int, kept: Int) {
            let outline = try #require(all.neighborhood(code: code)).outline
            let left = NeighborhoodBadgeOutline(outline).piecesLeftOut
            return (left, outline.count - left)
        }
        #expect(try badge("MN0601") == (1, 1))
        #expect(try badge("MN0801") == (2, 2))
        #expect(try badge("QN1403") == (0, 3))
        var lines: [String] = []
        for neighborhood in all.all {
            let badge = NeighborhoodBadgeOutline(neighborhood.outline)
            #expect(!badge.kept.path.isEmpty)
            guard badge.piecesLeftOut > 0 else { continue }
            lines.append("\(neighborhood.code) \(neighborhood.name): \(badge.piecesLeftOut) of \(neighborhood.outline.count)")
        }
        print("BADGE-PIECES \(lines.count) of \(all.all.count) lose a piece\n" + lines.joined(separator: "\n"))
        Attachment.record(lines.joined(separator: "\n"), named: "neighborhoods-pieces-left-out.txt")
        let outlines = NeighborhoodOutlines(all)
        let manhattan = all.all.filter { $0.areaCode == 1 }.flatMap(\.outline)
        #expect(Self.isSame(try #require(outlines[borough: 1]).box, ProjectedOutline(rings: manhattan).box))
    }

    /// protects=DS2 as amended: in light, dark and Increase Contrast, on the card and on the detail's ground, in a sheet
    /// or not, a finished badge's shape is 3 to 1 or better against its circle, which is what its streets are drawn in
    /// too; white only in light mode; fails_when=dark mode goes back to white on the pale cyan; no_claim=a rendered
    /// pixel (the pictures of `NeighborhoodBadgePicturesTests`), or that thin streets are easy to see.
    @Test func aFinishedShapeStandsOutFromItsCircle() {
        for (style, scheme) in [(UIUserInterfaceStyle.light, ColorScheme.light), (.dark, .dark)] {
            for contrast in [UIAccessibilityContrast.normal, .high] {
                for (name, ground) in [
                    ("card", UIColor.secondarySystemGroupedBackground), ("detail", .systemGroupedBackground)
                ] {
                    for level in [UIUserInterfaceLevel.base, .elevated] {
                        let traits = colorTraits(style, contrast).modifyingTraits { $0.userInterfaceLevel = level }
                        let inside = UIColor(NeighborhoodFinishedFace.inside(scheme, ground: Color(ground)))
                        let circle = UIColor(resource: .walked)
                        let ratio = Self.ratio(inside.resolvedColor(with: traits), circle.resolvedColor(with: traits))
                        print("BADGE-CONTRAST \(style == .dark ? "dark" : "light")"
                            + "\(contrast == .high ? " high" : "") \(name) \(level == .base ? "base" : "elevated"): "
                            + "\(hexString(inside, traits)) on \(hexString(circle, traits)) "
                            + String(format: "%.2f", ratio))
                        #expect(ratio >= 3)
                        #expect((hexString(inside, traits) == "FFFFFF") == (style == .light))
                    }
                }
            }
        }
    }

    /// WCAG's.
    private static func ratio(_ one: UIColor, _ other: UIColor) -> Double {
        func luminance(_ color: UIColor) -> Double {
            var (red, green, blue): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
            color.getRed(&red, green: &green, blue: &blue, alpha: nil)
            func linear(_ value: CGFloat) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        }
        let pair = [luminance(one), luminance(other)].sorted()
        return (pair[1] + 0.05) / (pair[0] + 0.05)
    }
}
