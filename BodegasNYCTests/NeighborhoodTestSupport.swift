//
//  NeighborhoodTestSupport.swift
//  BodegasNYCTests
//
//  Shared by the neighborhood milestone tests (#297 PR 1): a sidecar over a
//  made-up grid, through the real parser, with the city's own codes, so each
//  neighborhood's name comes from the bundled one.
//

import Foundation
import SwiftUI
import Synchronization

@testable import BodegasNYC

enum NeighborhoodFixtures {
    /// Greenwich Village and the West Village.
    static let village = "MN0202"
    static let westVillage = "MN0203"

    static func subject(_ code: String = village, region: Int = 1) -> MilestoneSubject {
        .neighborhood(region: region, code: code)
    }

    static func id(_ tier: String, _ code: String = village) -> String { "neighborhood.1.\(code).\(tier)" }

    /// Neighborhoods of `region` holding these blocks of `grid`, by code; each a small square.
    static func neighborhoods(
        _ blocks: [String: any Collection<UInt32>], grid: StreetGrid, stamp: UInt32? = nil,
        region: Region = .newYorkCity
    ) -> Neighborhoods {
        var data = Data("MBNH".utf8)
        func append(_ value: some FixedWidthInteger) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        append(UInt16(1))
        append(stamp ?? grid.datasetStamp)
        append(UInt16(region.id))
        append(UInt32(grid.segmentCount))
        append(UInt16(blocks.count))
        var index = [UInt8](repeating: 0, count: grid.segmentCount)
        for (position, code) in blocks.keys.sorted().enumerated() {
            for id in blocks[code] ?? [] {
                guard let segment = grid.index(ofPhysicalID: id) else { fatalError("no block \(id)") }
                index[segment] = UInt8(position + 1)
            }
            data.append(contentsOf: code.utf8)
            append(UInt8(1))
            append(UInt16(code.utf8.count))
            data.append(contentsOf: code.utf8)
            append(UInt32(index.count { $0 == UInt8(position + 1) }))
            append(UInt16(1))
            append(UInt16(square.count))
            for corner in square {
                append(Float(corner.longitude).bitPattern)
                append(Float(corner.latitude).bitPattern)
            }
        }
        data.append(contentsOf: index)
        do {
            return try Neighborhoods(data: data, region: region)
        } catch {
            fatalError("a fixture sidecar was refused: \(error)")
        }
    }

    /// A quarter of a degree each way, on values a `Float` holds exactly.
    static let square = [(-74.25, 40.5), (-74, 40.5), (-74, 40.75), (-74.25, 40.75)].map {
        Coordinate(latitude: $0.1, longitude: $0.0)
    }

    /// The corner grid's 100 and 300 with two more in Greenwich Village: one of them walked is a quarter, both half.
    static let corner: Neighborhoods = neighborhoods([village: [100, 200, 201, 300]], grid: StreetFixtures.cornerGrid())

    static func engine(
        _ bench: MilestoneBench, _ neighborhoods: Neighborhoods? = NeighborhoodFixtures.corner
    ) -> MilestoneEngine {
        var engine = bench.engine()
        engine.neighborhoods = { region, _ in region.id == 1 ? neighborhoods : nil }
        return engine
    }

    /// The shipped catalog with another sidecar for New York City, or none.
    static func catalog(neighborhoodFile: String?) -> RegionCatalog {
        RegionCatalog(regions: RegionCatalog.shipped.regions.map { region in
            var region = region
            if region.id == 1 { region.neighborhoodFile = neighborhoodFile }
            return region
        })
    }

    static func earned(_ id: String, _ day: Int = 20261101, seen: Bool = false, celebrated: Bool = false) -> EarnedMilestone {
        guard let milestone = MilestoneCatalog.milestone(id: id) else { fatalError("no milestone \(id)") }
        return EarnedMilestone(milestone: milestone, entry: MilestoneEntry(
            id: id, earnedDay: day, recordedAt: Date(timeIntervalSince1970: 0), seen: seen, celebrated: celebrated
        ))
    }
}

/// A medal as the app draws it, as a picture.
@MainActor
enum MilestoneMedalPicture {
    static func render(_ medal: MilestoneMedal, diameter: CGFloat, colors: MilestoneMetalColors) -> UIImage? {
        let renderer = ImageRenderer(content: MilestoneMedalView(medal: medal, diameter: diameter, colors: colors))
        renderer.scale = 3
        return renderer.uiImage
    }

    /// Whether SwiftUI cut any of the medal's words short; `nil` when it drew no text.
    static func cutsAWord(_ medal: MilestoneMedal, diameter: CGFloat) -> Bool? {
        let seen = TruncationRecorder.Seen()
        let view = MilestoneMedalView(
            medal: medal, diameter: diameter, colors: MilestoneMetalColors(medal.metal, isDark: false)
        ).textRenderer(TruncationRecorder(seen: seen))
        _ = ImageRenderer(content: view).uiImage
        let layouts = seen.isTruncated.withLock { $0 }
        return layouts.isEmpty ? nil : layouts.contains(true)
    }

    /// How many pixels of the pale ring inside the rim have ink on them. Drawn in dark mode's metal, where only the
    /// words are dark.
    static func inkOnTheRing(_ medal: MilestoneMedal, diameter: CGFloat) -> Int? {
        let colors = MilestoneMetalColors(medal.metal, isDark: true)
        guard let image = render(medal, diameter: diameter, colors: colors)?.cgImage else { return nil }
        let size = image.width
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        guard let context = CGContext(
            data: &pixels, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
        let center = Double(size) / 2
        return (0..<size * size).count { index in
            let radius = hypot(Double(index % size) + 0.5 - center, Double(index / size) + 0.5 - center) / Double(size)
            guard (0.443...0.467).contains(radius) else { return false }
            return pixels[index * 4..<index * 4 + 3].reduce(0) { $0 + Int($1) } < 180
        }
    }
}

/// Draws text as usual and notes whether each layout was cut.
private struct TruncationRecorder: TextRenderer {
    final class Seen: Sendable {
        let isTruncated = Mutex<[Bool]>([])
    }

    let seen: Seen

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        seen.isTruncated.withLock { $0.append(layout.isTruncated) }
        for line in layout { context.draw(line) }
    }
}
