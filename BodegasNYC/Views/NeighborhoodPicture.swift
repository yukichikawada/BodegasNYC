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
        cache.images.setObject(image, forKey: Name(key), cost: image.bytesPerRow * image.height)
        return image
    }

    static func cached(_ key: Key) -> CGImage? { cache.images.object(forKey: Name(key)) }

    static func draw(
        _ key: Key, outline: ProjectedOutline, leftOut: NeighborhoodBadgeOutline? = nil, streets: NeighborhoodStreets
    ) -> CGImage? {
        let frame = CGRect(origin: .zero, size: key.size)
        guard let fit = NeighborhoodFit(outline, in: frame, style: key.style),
              let context = CGContext(
                data: nil, width: Int((key.size.width * key.scale).rounded(.up)),
                height: Int((key.size.height * key.scale).rounded(.up)), bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        // Core Graphics counts up from the bottom.
        context.translateBy(x: 0, y: CGFloat(context.height))
        context.scaleBy(x: key.scale, y: -key.scale)
        context.setLineWidth(key.lineWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setStrokeColor(gray: 0, alpha: 1)
        // A stroke for each block: 4 ms for the densest badge
        // (`NeighborhoodsScreenPerformanceTests`).
        for line in streets.lines(of: key.codes, walked: key.isWalked) where leftOut?.leavesOut(line) != true {
            context.addLines(between: line.map { fit($0) })
            context.strokePath()
        }
        return context.makeImage()
    }

    private final class Name: NSObject {
        let key: Key

        init(_ key: Key) { self.key = key }

        override var hash: Int { key.hashValue }
        override func isEqual(_ object: Any?) -> Bool { (object as? Name)?.key == key }
    }

    /// `NSCache` may be used from any thread.
    private final class Cache: @unchecked Sendable {
        let images = NSCache<Name, CGImage>()

        init() { images.totalCostLimit = 32 * 1_024 * 1_024 }
    }

    private static let cache = Cache()
}

/// A picture of streets in `color`, over an outline that is there first. It
/// fades in when it is ready (0.15 s, none with Reduce Motion); the last one
/// stays while a newer one is drawn, and with none the outline is alone.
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
    @State private var image: CGImage?
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let fade: Double = 0.15

    var body: some View {
        let key = streets.map { streets in
            NeighborhoodPicture.Key(
                codes: codes, runsVersion: streets.runsVersion, isWalked: isWalked, style: style, size: size,
                lineWidth: lineWidth, scale: displayScale
            )
        }
        ZStack {
            if let image = image ?? key.flatMap(NeighborhoodPicture.cached) {
                Image(decorative: image, scale: displayScale)
                    .renderingMode(.template)
                    .resizable()
                    .foregroundStyle(color)
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .task(id: key) {
            guard let key, let streets,
                  let made = await NeighborhoodPicture.make(
                      key, outline: outline, leftOut: leftOut, streets: streets
                  ),
                  !Task.isCancelled else { return }
            withAnimation(reduceMotion || image != nil ? nil : .easeOut(duration: Self.fade)) { image = made }
        }
    }
}
