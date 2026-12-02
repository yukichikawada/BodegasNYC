//
//  WalkRecapFrameTests.swift
//  BodegasNYCTests
//
//  The recap frame's band (#221 design DS1) at the video's 1080 x 1920 px:
//  a finished month's start, a day with a new block and the hold, a month
//  that is an estimate, and the current month, each attached to the test
//  result as a PNG for review (the frames are made in the test only; no
//  writer ships). Over the flat snapshotter, so the map is a stand-in.
//

import CoreGraphics
import Foundation
import Testing
import UIKit

@testable import BodegasNYC

@Suite
@MainActor
struct WalkRecapFrameTests {
    private typealias F = StreetFixtures
    private typealias R = WalkRecapTests

    private static let band = [0x1C, 0x1C, 0x1E]

    /// A history with a December walk, so the current month reads its dates
    /// ("Dec 1–9, 2026") on December 9.
    private static func decemberHistory() -> WalkedHistory {
        WalkedHistory.build(
            dayMasks: [R.oct3: [100: 0x3FF, 200: 0x3FF], WalkedDayKey(value: 20261203): [201: 0x3FF, 300: 0x3FF]],
            dayMeters: [:],
            grid: F.cornerGrid(),
            estimatedThroughDay: nil,
            version: 3
        )
    }

    private struct Case {
        let name: String
        let month: WalkRecapMonth
        let history: WalkedHistory
        let presentation: WalkRecapPresentation
    }

    private static var cases: [Case] {
        let history = R.history()
        let estimated = R.history(estimatedThroughDay: R.oct3)
        let october = WalkRecapMonth(month: R.october, history: history, today: R.nov5)
        let estimatedOctober = WalkRecapMonth(month: R.october, history: estimated, today: R.nov5)
        let december = WalkRecapMonth(
            month: RecapMonth(year: 2026, month: 12),
            history: decemberHistory(),
            today: WalkedDayKey(value: 20261209)
        )
        return [
            Case(name: "1-october-start", month: october, history: history, presentation: .stop(0)),
            Case(name: "2-october-14-new-block", month: october, history: history, presentation: .stop(14)),
            Case(name: "3-october-hold", month: october, history: history, presentation: .totals),
            Case(name: "4-october-estimate-day", month: estimatedOctober, history: estimated, presentation: .stop(14)),
            Case(name: "5-october-estimate-hold", month: estimatedOctober, history: estimated, presentation: .totals),
            Case(name: "6-december-current-day", month: december, history: decemberHistory(), presentation: .stop(3)),
            Case(name: "7-december-current-hold", month: december, history: decemberHistory(), presentation: .totals)
        ]
    }

    /// protects=DS1's band in every presentation: the frame is 1080 x 1920
    /// px, the band is #1C1C1E from 424 pt to the bottom, its text starts
    /// at the 16 pt top inset and 16 pt from the leading side, and without
    /// the estimate line the band's lower part stays empty, at least 100 pt
    /// (DS1: "about 107pt"); with it, the text runs lower; fails_when=the
    /// band changes height or colour, text starts off the inset, or the
    /// lines run into the part left for a platform's controls;
    /// no_claim=the glyphs and their sizes (read off the attached PNGs), the
    /// map (a flat stand-in).
    @Test func theBandKeepsItsInsetsAndItsEmptyLowerPart() async throws {
        for item in Self.cases {
            let layers = WalkRecapLayers.make(
                month: item.month,
                prefix: WalkRewindPrefix(history: item.history),
                grid: F.cornerGrid()
            )
            let snapshot = try await UITestFixtures.FlatWalkSnapshotter().snapshot(
                region: layers.region,
                size: WalkRecapRenderer.mapSize
            )
            let pin = WalkRecapOwnBodega(id: UUID(), coordinate: F.coordinate(x: 50, y: 40), kind: .standard, stop: 3)
            let scene = WalkRecapScene.make(layers: layers, snapshot: snapshot, bodegas: [pin])
            let text = item.month.text(item.presentation, bodegasAdded: 1)
            let image = WalkRecapRenderer.render(scene, item.presentation, text: text, part: .frame, scale: 3)
            let png = try #require(image.pngData())
            Attachment.record(png, named: "\(item.name).png")

            let pixels = try Self.rgba(image)
            #expect(pixels.width == 1_080 && pixels.height == 1_920, "\(item.name)")
            // Rows and columns of the band (from 424 pt) that hold any text.
            var textRows: [Int] = []
            var textColumns: [Int] = []
            for row in (424 * 3) ..< 1_920 {
                for column in 0 ..< 1_080 where !Self.isBand(pixels, column, row) {
                    textRows.append(row)
                    textColumns.append(column)
                }
            }
            let top = Double(textRows.min() ?? 0) / 3 - 424
            let bottom = Double(textRows.max() ?? 0) / 3 - 424
            let leading = Double(textColumns.min() ?? 0) / 3
            let trailing = 360 - Double(textColumns.max() ?? 0) / 3
            print("WalkRecapFrame \(item.name): text from \(top) to \(bottom) pt into the band, "
                + "leading \(leading) pt, trailing \(trailing) pt, empty below \(216 - bottom) pt")
            #expect((16 ... 30).contains(top), "\(item.name): text starts \(top) pt into the band")
            #expect((16 ... 19).contains(leading), "\(item.name): text starts \(leading) pt from the side")
            #expect((16 ... 22).contains(trailing), "\(item.name): \"My Bodegas\" ends \(trailing) pt from the side")
            if item.month.isEstimate {
                #expect(216 - bottom < 100, "\(item.name): the estimate line is not under the others")
            } else {
                #expect(216 - bottom >= 100, "\(item.name): only \(216 - bottom) pt left empty")
            }
        }
    }

    private struct Pixels {
        let width: Int
        let height: Int
        let rgba: [UInt8]
    }

    private static func rgba(_ image: UIImage) throws -> Pixels {
        let cgImage = try #require(image.cgImage)
        var rgba = [UInt8](repeating: 0, count: cgImage.width * cgImage.height * 4)
        let context = try #require(CGContext(
            data: &rgba, width: cgImage.width, height: cgImage.height, bitsPerComponent: 8,
            bytesPerRow: cgImage.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height))
        return Pixels(width: cgImage.width, height: cgImage.height, rgba: rgba)
    }

    private static func isBand(_ pixels: Pixels, _ x: Int, _ y: Int) -> Bool {
        let offset = (y * pixels.width + x) * 4
        return (0 ..< 3).allSatisfy { abs(Int(pixels.rgba[offset + $0]) - band[$0]) <= 2 }
    }
}
