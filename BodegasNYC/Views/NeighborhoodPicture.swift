import CoreGraphics
import Foundation
import SwiftUI

/// The streets of a badge or a borough's map as one picture (#297 eng E6),
/// drawn off the main actor for what is on screen and kept in memory. It is a
/// template: the view gives it its colour, so light, dark and Increase
/// Contrast share one.
nonisolated enum NeighborhoodPicture {
    /// All a picture depends on, so it is drawn again whenever the walked
    /// set changes, even at the same number.
    nonisolated struct Key: Hashable, Sendable {
        let codes: [String]
        let runsVersion: Int
        let isWalked: Bool
        let style: NeighborhoodFit.Style
        /// In points.
        let size: CGSize
        let lineWidth: CGFloat
        let scale: CGFloat
    }

    /// `outline` is what the picture is fitted to; `leftOut`, the pieces of
    /// it whose streets are not drawn.
    @concurrent
    static func make(
        _ key: Key, outline: ProjectedOutline, leftOut: NeighborhoodBadgeOutline? = nil, streets: NeighborhoodStreets
    ) async -> CGImage? {
        guard !Task.isCancelled else { return nil }
        if let kept = cached(key) { return kept }
        guard let image = draw(key, outline: outline, leftOut: leftOut, streets: streets) else { return nil }
        cache[key] = image
        return image
    }

    static func cached(_ key: Key) -> CGImage? { cache[key] }

    static func draw(
        _ key: Key, outline: ProjectedOutline, leftOut: NeighborhoodBadgeOutline? = nil, streets: NeighborhoodStreets
    ) -> CGImage? {
        StreetPicture.draw(
            streets.lines(of: key.codes, walked: key.isWalked).lazy.filter { leftOut?.leavesOut($0) != true },
            outline: outline, style: key.style,
            on: .init(size: key.size, scale: key.scale, lineWidth: key.lineWidth)
        )
    }

    private static let cache = StreetPictureCache<Key>(megabytes: 32)
}

/// The streets of the neighborhoods with `codes`, over their outline
/// (`StreetPictureView`).
struct NeighborhoodStreetLines: View {
    let codes: [String]
    let outline: ProjectedOutline
    var leftOut: NeighborhoodBadgeOutline?
    let isWalked: Bool
    let style: NeighborhoodFit.Style
    let size: CGSize
    let lineWidth: CGFloat
    let color: Color
    let streets: NeighborhoodStreets?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let key = streets.map { streets in
            NeighborhoodPicture.Key(
                codes: codes, runsVersion: streets.runsVersion, isWalked: isWalked, style: style, size: size,
                lineWidth: lineWidth, scale: displayScale
            )
        }
        StreetPictureView(key: key, size: size, color: color, cached: NeighborhoodPicture.cached) { key in
            guard let streets else { return nil }
            return await NeighborhoodPicture.make(key, outline: outline, leftOut: leftOut, streets: streets)
        }
    }
}
