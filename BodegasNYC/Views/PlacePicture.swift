import CoreGraphics
import SwiftUI
import Synchronization

/// A place's walked or driven streets as one picture (#323 eng E5, E10, E12),
/// as `NeighborhoodPicture` is, with a cache of its own.
nonisolated enum PlacePicture {
    /// All a picture depends on. The version moves whenever a block becomes
    /// walked or driven, and with Clear History (`WalkedSummary.runsVersion`).
    nonisolated struct Key: Hashable, Sendable {
        /// With its region.
        let subject: MilestoneSubject
        let runsVersion: Int
        let mode: TravelMode
        let style: NeighborhoodFit.Style
        /// In points, of a square.
        let side: CGFloat
        let lineWidth: CGFloat
        let scale: CGFloat
    }

    @concurrent
    static func make(_ key: Key, outline: PlaceBadgeOutline, streets: PlaceStreets) async -> CGImage? {
        guard !Task.isCancelled else { return nil }
        if let kept = cached(key) { return kept }
        guard let image = draw(key, outline: outline, streets: streets) else { return nil }
        cache[key] = image
        return image
    }

    static func cached(_ key: Key) -> CGImage? { cache[key] }

    static func draw(_ key: Key, outline: PlaceBadgeOutline, streets: PlaceStreets) -> CGImage? {
        drawCount.withLock { $0 += 1 }
        return StreetPicture.draw(
            streets.lines(of: key.subject, key.mode), outline: outline.whole, style: key.style,
            on: .init(size: CGSize(width: key.side, height: key.side), scale: key.scale, lineWidth: key.lineWidth),
            clip: outline.reach
        )
    }

    /// Pictures drawn so far (tests).
    static var draws: Int { drawCount.withLock { $0 } }

    private static let drawCount = Mutex(0)
    /// At 80pt and 3x a picture is about 230 KB (eng E12).
    private static let cache = StreetPictureCache<Key>(megabytes: 24)
}

/// A place's walked streets, and over them its driven ones in gold where the
/// region drives.
struct PlaceStreetLines: View {
    let subject: MilestoneSubject
    let outline: PlaceBadgeOutline
    let style: NeighborhoodFit.Style
    let side: CGFloat
    let lineWidth: CGFloat
    let palette: RegionPalette
    let streets: PlaceStreets?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        ZStack {
            lines(.walking, palette.walkedColor)
            if streets?.hasDriven == true { lines(.driving, palette.drivenColor) }
        }
    }

    private func lines(_ mode: TravelMode, _ color: Color) -> some View {
        let key = streets.map {
            PlacePicture.Key(
                subject: subject, runsVersion: $0.runsVersion, mode: mode, style: style, side: side,
                lineWidth: lineWidth, scale: displayScale
            )
        }
        return StreetPictureView(
            key: key, size: CGSize(width: side, height: side), color: color, cached: PlacePicture.cached
        ) { key in
            guard let streets else { return nil }
            return await PlacePicture.make(key, outline: outline, streets: streets)
        }
    }
}
