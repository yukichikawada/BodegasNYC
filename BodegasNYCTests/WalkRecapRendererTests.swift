//
//  WalkRecapRendererTests.swift
//  BodegasNYCTests
//
//  The recap's layers and renderer (#221 eng E1, E2, E4, E7; design DS1,
//  DS2; AC 4, AC 5): one matcher job's layers for a month, and the pixels
//  of the start, a day, the next day and the totals over the flat
//  snapshotter, at the video's 3x.
//

import CoreGraphics
import MapKit
import Testing
import UIKit

@testable import BodegasNYC

@Suite
@MainActor
struct WalkRecapRendererTests {
    private typealias F = StreetFixtures
    private typealias R = WalkRecapTests

    private static var month: WalkRecapMonth {
        WalkRecapMonth(month: R.october, history: R.history(), today: R.nov5)
    }

    private static var layers: WalkRecapLayers {
        WalkRecapLayers.make(month: month, prefix: WalkRewindPrefix(history: R.history()), grid: F.cornerGrid())
    }

    /// Run ids are the lowest block id in each run.
    private static func ids(_ runs: [WalkedRun]) -> Set<UInt32> { Set(runs.map(\.id)) }

    // MARK: Layers (E4, AC 4)

    /// protects=AC 4 and E4: the start draws exactly the blocks first walked
    /// before the month (Sep 28's 100), each day draws only its own new
    /// blocks (Oct 3: 200; Oct 14: 201 and 300; Oct 20's repeat and every
    /// other day: none), so the last step draws exactly the blocks walked
    /// through the month's last day; the frame holds every block walked in
    /// the month, the repeat included (E2); fails_when=the start holds a
    /// day-1 block, a repeat is drawn as new, a day draws another day's
    /// blocks, or a block walked before the month is missing at the end;
    /// no_claim=MapKit's tiles; the matcher's own history read (the job is
    /// given the history, see `theMatcherBuildsTheSameLayers`).
    @Test func theStartIsTheBlocksBeforeTheMonthAndEachDayItsNewBlocks() {
        let layers = Self.layers
        #expect(layers.days.count == 31)
        #expect(Self.ids(layers.before) == [100])
        #expect(Self.ids(layers.days[2]) == [200])
        let october14 = WalkedOverlay.runs(walkedIDs: [201, 300], grid: F.cornerGrid())
        #expect(layers.days[13] == october14)
        for (index, day) in layers.days.enumerated() where ![2, 13].contains(index) {
            #expect(day.isEmpty, "day \(index + 1) draws blocks")
        }
        let drawnAtEnd = WalkedOverlay.runs(walkedIDs: [100, 200, 201, 300], grid: F.cornerGrid())
        let endCoordinates = Set((layers.before + layers.days.flatMap { $0 }).flatMap(\.coordinates).map(\.latitude))
        #expect(endCoordinates == Set(drawnAtEnd.flatMap(\.coordinates).map(\.latitude)))
        #expect(Self.ids(layers.framed) == Self.ids(WalkedOverlay.runs(walkedIDs: Self.month.walkedIDs, grid: F.cornerGrid())))
    }

    /// protects=E4's job returns what the month needs: the matcher's
    /// `recapLayers` gives the same before-the-month runs and the same
    /// per-day runs as building them directly from the given history, with
    /// the history's version, the month and its last day; fails_when=the job
    /// reads another history, drops or shifts a day, or loses the version;
    /// no_claim=how many prefixes or jobs it takes (no seam counts them: one
    /// job and one cached prefix are by reading `recapLayers`), the queue's
    /// ordering with recording passes (BlockMatchingActorTests).
    @Test func theMatcherBuildsTheSameLayers() async throws {
        let matcher = BlockMatchingActor(
            container: try makeInMemoryModelContainer(),
            activityProvider: FakeMotionProvider(),
            loadGrid: { _ in F.cornerGrid() },
            onGridLoadFailure: { _ in }
        )
        let built = try #require(await matcher.recapLayers(month: Self.month, history: R.history()))
        #expect(Self.ids(built.before) == Self.ids(Self.layers.before))
        #expect(built.days.map(Self.ids) == Self.layers.days.map(Self.ids))
        #expect(built.version == 1 && built.month == R.october && built.lastDay == WalkedDayKey(value: 20261031))
    }

    // MARK: Pixels (E1, E7, DS1, DS2, AC 5)

    private static let ground = [0x24, 0x24, 0x26]
    private static let band = [0x1C, 0x1C, 0x1E]
    private static let trail = [0x5A, 0xE3, 0xFF]

    private struct Pixels {
        let width: Int
        let height: Int
        let rgba: [UInt8]

        init(_ image: UIImage) throws {
            let cgImage = try #require(image.cgImage)
            width = cgImage.width
            height = cgImage.height
            var rgba = [UInt8](repeating: 0, count: width * height * 4)
            let context = try #require(CGContext(
                data: &rgba, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            self.rgba = rgba
        }

        /// The colour at a point of the frame (3 px per point).
        func color(_ point: CGPoint) -> [Int] {
            let offset = (Int(point.y * 3) * width + Int(point.x * 3)) * 4
            return (0 ..< 3).map { Int(rgba[offset + $0]) }
        }
    }

    private static func near(_ actual: [Int], _ expected: [Int], tolerance: Int = 6) -> Bool {
        zip(actual, expected).allSatisfy { abs($0 - $1) <= tolerance }
    }

    /// Where a corner-grid point (metres) falls on the map, as the flat
    /// snapshotter projects it.
    private static func point(_ x: Double, _ y: Double, region: MKCoordinateRegion) -> CGPoint {
        let coordinate = F.coordinate(x: x, y: y)
        return UITestFixtures.FlatWalkSnapshotter.project(
            CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude),
            region: region,
            size: WalkRecapRenderer.mapSize
        )
    }

    /// The scene over the flat snapshot, with one of the owner's bodegas
    /// added on Oct 14 in the middle of the corner's square.
    private static func scene() async throws -> (WalkRecapScene, MKCoordinateRegion) {
        let layers = Self.layers
        let region = layers.region
        let snapshot = try await UITestFixtures.FlatWalkSnapshotter().snapshot(region: region, size: WalkRecapRenderer.mapSize)
        let middle = F.coordinate(x: 50, y: 40)
        let bodega = WalkRecapOwnBodega(id: UUID(), coordinate: middle, kind: .standard, stop: 14)
        return (WalkRecapScene.make(layers: layers, snapshot: snapshot, bodegas: [bodega]), region)
    }

    private static func frame(_ scene: WalkRecapScene, _ presentation: WalkRecapPresentation) throws -> Pixels {
        let text = month.text(presentation, bodegasAdded: 1)
        return try Pixels(WalkRecapRenderer.render(scene, presentation, text: text, part: .frame, scale: 3))
    }

    /// protects=DS1's frame: 1080 x 1920 px, the map the top 424 pt and the
    /// opaque #1C1C1E band the 216 pt under it for every presentation; the
    /// tab's map part is the top 360 x 424 pt alone; fails_when=the band's
    /// height or colour drifts, the map changes shape with the text, or the
    /// tab's part carries the band; no_claim=the band's glyphs (live capture).
    @Test func theFrameIsTheMapOverAFixedBand() async throws {
        let (scene, _) = try await Self.scene()
        for presentation in [WalkRecapPresentation.stop(0), .stop(14), .totals] {
            let pixels = try Self.frame(scene, presentation)
            #expect(pixels.width == 1_080 && pixels.height == 1_920)
            #expect(Self.near(pixels.color(CGPoint(x: 358.5, y: 423)), Self.ground), "map above 424 pt")
            #expect(Self.near(pixels.color(CGPoint(x: 358.5, y: 425)), Self.band), "band from 424 pt")
            #expect(Self.near(pixels.color(CGPoint(x: 358.5, y: 639)), Self.band), "band to the bottom")
        }
        let text = Self.month.text(.totals, bodegasAdded: 1)
        let map = WalkRecapRenderer.render(scene, .totals, text: text, part: .map, scale: 2)
        #expect(map.size == WalkRecapRenderer.mapSize && map.scale == 2)
    }

    /// protects=DS2 and AC 4 in pixels: at the start only the block walked
    /// before the month is drawn (5 pt line) and no pin; on Oct 3 its new
    /// block is drawn at double width beside the old block at single width;
    /// from the next step it is plain; the Oct 14 bodega appears on Oct 14,
    /// not on Oct 13, and stays through the totals, where every block is
    /// plain; fails_when=a day's block shows before its day, the mark is
    /// another colour or missing, the mark outlives its day, the old block
    /// is marked, or the pin shows early or leaves; no_claim=MapKit's tiles
    /// (a flat #242426 stand-in) and the pin's exact glyph.
    @Test func blocksAndPinsAppearOnTheirDay() async throws {
        let (scene, region) = try await Self.scene()
        #expect(scene.trailWidth == 5)
        let old = Self.point(50, 0, region: region)
        let new = Self.point(0, 40, region: region)
        // 3.5 pt off a line: inside the 10 pt mark, outside the 5 pt trail.
        let oldEdge = CGPoint(x: old.x, y: old.y - 3.5)
        let newEdge = CGPoint(x: new.x + 3.5, y: new.y)
        let pin = Self.point(50, 40, region: region)

        let start = try Self.frame(scene, .stop(0))
        #expect(Self.near(start.color(old), Self.trail), "the block from before the month")
        #expect(Self.near(start.color(new), Self.ground), "Oct 3's block at the start")
        #expect(Self.near(start.color(pin), Self.ground), "a pin at the start")

        let october3 = try Self.frame(scene, .stop(3))
        #expect(Self.near(october3.color(new), Self.trail))
        #expect(Self.near(october3.color(newEdge), Self.trail), "the new block's double width")
        #expect(Self.near(october3.color(oldEdge), Self.ground), "the old block stays single width")

        let october4 = try Self.frame(scene, .stop(4))
        #expect(Self.near(october4.color(new), Self.trail))
        #expect(Self.near(october4.color(newEdge), Self.ground), "the mark outlived its day")

        let october13 = try Self.frame(scene, .stop(13))
        #expect(Self.near(october13.color(pin), Self.ground), "the pin before its day")
        let october14 = try Self.frame(scene, .stop(14))
        #expect(!Self.near(october14.color(pin), Self.ground), "no pin on its day")

        let totals = try Self.frame(scene, .totals)
        #expect(!Self.near(totals.color(pin), Self.ground), "the pin left at the totals")
        #expect(Self.near(totals.color(new), Self.trail) && Self.near(totals.color(newEdge), Self.ground))
        #expect(Self.near(totals.color(old), Self.trail))
    }

    /// protects=E7 and E14's "three hundred copies of the end frame must
    /// fail", on the map alone (no band text to tell them apart): the maps
    /// a 31-day month's video would show at frame 0, a middle frame and the
    /// hold differ pairwise, and the `@concurrent` draw off the main actor
    /// gives the same PNG as the draw on it; fails_when=two of those maps
    /// are the same picture (the month does not fill in, or the mark does
    /// not leave in the hold), or the off-main draw differs;
    /// no_claim=the writer and the decoded file (PR 2).
    @Test func framesDifferAcrossTheMonthAndDrawOffTheMainActor() async throws {
        let (scene, _) = try await Self.scene()
        let timeline = Self.month.timeline
        let picks = [0, timeline.firstFrame(of: 14), timeline.totalFrames - 1].map { timeline.presentation(atFrame: $0) }
        #expect(picks == [.stop(0), .stop(14), .totals])
        let text = Self.month.text(.stop(14), bodegasAdded: 1)
        let offMain = await WalkRecapRenderer.renderMap(scene, .stop(14), text: text, scale: 3)
        let onMain = WalkRecapRenderer.render(scene, .stop(14), text: text, part: .map, scale: 3)
        #expect(offMain.pngData() == onMain.pngData())
        let maps = try picks.map { presentation in
            let text = Self.month.text(presentation, bodegasAdded: 1)
            return try Pixels(WalkRecapRenderer.render(scene, presentation, text: text, part: .map, scale: 3)).rgba
        }
        #expect(maps[0] != maps[1], "the start's map is the middle's")
        #expect(maps[1] != maps[2], "the middle's map is the hold's")
        #expect(maps[0] != maps[2], "the start's map is the hold's")
    }

    /// protects=DS2's width rule as the Share a Walk picture applies it
    /// (`SharedWalkCard.make` measures the fitted region before any
    /// widening): a wide, short month (one 3 km east-west block, fitted
    /// 300 m tall, over 4 km tall once widened to 360:424) draws the 5 pt
    /// trail and the 10 pt new-day mark, while the frame itself stays
    /// widened; fails_when=the width is chosen from the widened region (3 pt
    /// and 6 pt), or the frame stops being widened; no_claim=MapKit's own
    /// fit of the region (the flat stand-in projects it as given).
    @Test func theTrailWidthComesFromTheFittedRegionBeforeWidening() async throws {
        let grid = StreetGrid(segments: [F.segment(900, [(0, 0), (3_000, 0)])])
        let day = WalkedDayKey(value: 20261014)
        let history = WalkedHistory.build(
            dayMasks: [day: [900: 0x3FF]], dayMeters: [:], grid: grid, estimatedThroughDay: nil, version: 1
        )
        let month = WalkRecapMonth(month: R.october, history: history, today: R.nov5)
        let layers = WalkRecapLayers.make(month: month, prefix: WalkRewindPrefix(history: history), grid: grid)
        let fittedHeight = layers.fittedRegion.span.latitudeDelta * StreetGrid.metersPerDegreeLatitude
        let widenedHeight = layers.region.span.latitudeDelta * StreetGrid.metersPerDegreeLatitude
        #expect(fittedHeight <= 2_000 && widenedHeight > 2_000, "fitted \(fittedHeight) m, widened \(widenedHeight) m")

        let snapshot = try await UITestFixtures.FlatWalkSnapshotter().snapshot(region: layers.region, size: WalkRecapRenderer.mapSize)
        let scene = WalkRecapScene.make(layers: layers, snapshot: snapshot, bodegas: [])
        #expect(scene.trailWidth == 5)

        // The block's midpoint, and points 3.5 pt and 6 pt off it: inside a
        // 10 pt mark, outside a 5 pt line, and outside both.
        let middle = Self.point(1_500, 0, region: layers.region)
        let inMark = CGPoint(x: middle.x, y: middle.y - 3.5)
        let outside = CGPoint(x: middle.x, y: middle.y - 6)
        let onItsDay = try Pixels(WalkRecapRenderer.render(
            scene, .stop(14), text: month.text(.stop(14), bodegasAdded: 0), part: .map, scale: 3
        ))
        #expect(Self.near(onItsDay.color(middle), Self.trail))
        #expect(Self.near(onItsDay.color(inMark), Self.trail), "the mark is narrower than 10 pt")
        #expect(Self.near(onItsDay.color(outside), Self.ground), "the mark is wider than 10 pt")
        let totals = try Pixels(WalkRecapRenderer.render(
            scene, .totals, text: month.text(.totals, bodegasAdded: 0), part: .map, scale: 3
        ))
        #expect(Self.near(totals.color(middle), Self.trail))
        #expect(Self.near(totals.color(inMark), Self.ground), "the plain line is wider than 5 pt")
    }

    /// protects=DS2's attribution corner for pins: a bodega whose pin
    /// straddles the corner's top edge is drawn above it and nothing of it
    /// inside the bottom-leading 96 x 24 pt, while the map outside the
    /// corner keeps the pin; a pin wholly inside the corner draws nothing;
    /// fails_when=a pin covers MapKit's attribution, or the clip removes
    /// the pin outside the corner; no_claim=the real attribution's size
    /// (96 x 24 pt is the picture's measured clearance).
    @Test func pinsStayOutOfTheAttributionCorner() async throws {
        let layers = Self.layers
        let region = layers.region
        let size = WalkRecapRenderer.mapSize
        let snapshot = try await UITestFixtures.FlatWalkSnapshotter().snapshot(region: region, size: size)
        func coordinate(_ point: CGPoint) -> Coordinate {
            let west = region.center.longitude - region.span.longitudeDelta / 2
            let north = region.center.latitude + region.span.latitudeDelta / 2
            return Coordinate(
                latitude: north - point.y / size.height * region.span.latitudeDelta,
                longitude: west + point.x / size.width * region.span.longitudeDelta
            )
        }
        // The corner is x < 96, y > 400. One pin centred on its top edge,
        // one well inside it.
        let straddling = WalkRecapOwnBodega(id: UUID(), coordinate: coordinate(CGPoint(x: 40, y: 400)), kind: .standard, stop: 1)
        let inside = WalkRecapOwnBodega(id: UUID(), coordinate: coordinate(CGPoint(x: 80, y: 414)), kind: .cat, stop: 1)
        let scene = WalkRecapScene.make(layers: layers, snapshot: snapshot, bodegas: [straddling, inside])
        #expect(scene.pins.count == 2)
        let text = Self.month.text(.totals, bodegasAdded: 2)
        let pixels = try Pixels(WalkRecapRenderer.render(scene, .totals, text: text, part: .map, scale: 3))
        #expect(!Self.near(pixels.color(CGPoint(x: 40, y: 392)), Self.ground), "the pin above the corner is gone")
        for point in [CGPoint(x: 40, y: 404), CGPoint(x: 40, y: 410), CGPoint(x: 80, y: 414), CGPoint(x: 70, y: 420)] {
            #expect(Self.near(pixels.color(point), Self.ground), "a pin drew inside the corner at \(point)")
        }
    }
}
