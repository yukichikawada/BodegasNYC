import CoreGraphics
import Foundation
import SwiftUI

/// Streets as one picture, a template that the view gives its colour, so
/// light, dark and Increase Contrast share one: what `NeighborhoodPicture`
/// (#297) and `PlacePicture` (#323) both draw with.
nonisolated enum StreetPicture {
    nonisolated struct Frame {
        /// In points.
        let size: CGSize
        let scale: CGFloat
        let lineWidth: CGFloat
    }

    /// `lines` fitted as `outline` is, in `frame`; `nil` with nothing to fit.
    /// `clip` is in the projection, as an outline is: nothing is drawn
    /// outside it. Each line is a stroke of its own: as one path, Core
    /// Graphics' time grows with the square of their number (2,000 took
    /// 262 ms, `TrophyCasePerformanceTests`).
    static func draw(
        _ lines: some Sequence<[Coordinate]>, outline: ProjectedOutline, style: NeighborhoodFit.Style,
        on frame: Frame, clip: CGPath? = nil
    ) -> CGImage? {
        let (size, scale) = (frame.size, frame.scale)
        let width = Int((size.width * scale).rounded(.up)), height = Int((size.height * scale).rounded(.up))
        guard let fit = NeighborhoodFit(outline, in: CGRect(origin: .zero, size: size), style: style),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        // Core Graphics counts up from the bottom.
        context.translateBy(x: 0, y: CGFloat(context.height))
        context.scaleBy(x: scale, y: -scale)
        var transform = fit.transform
        if let clip, let fitted = clip.copy(using: &transform) {
            context.addPath(fitted)
            context.clip()
        }
        context.setLineWidth(frame.lineWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setStrokeColor(gray: 0, alpha: 1)
        for line in lines {
            context.addLines(between: line.map { fit($0) })
            context.strokePath()
        }
        return context.makeImage()
    }
}

/// Pictures kept in memory by all they depend on. `NSCache` may be used from
/// any thread.
nonisolated final class StreetPictureCache<Key: Hashable & Sendable>: @unchecked Sendable {
    private final class Name: NSObject {
        let key: Key

        init(_ key: Key) { self.key = key }

        override var hash: Int { key.hashValue }
        override func isEqual(_ object: Any?) -> Bool { (object as? Name)?.key == key }
    }

    private let images = NSCache<Name, CGImage>()

    init(megabytes: Int) { images.totalCostLimit = megabytes * 1_024 * 1_024 }

    subscript(key: Key) -> CGImage? {
        get { images.object(forKey: Name(key)) }
        set {
            guard let newValue else { return images.removeObject(forKey: Name(key)) }
            images.setObject(newValue, forKey: Name(key), cost: newValue.bytesPerRow * newValue.height)
        }
    }
}

/// A picture of streets in `color`, over an outline that is there first. It
/// fades in when it is ready (0.15 s, none with Reduce Motion); the last one
/// stays while a newer one is drawn, and with none the outline is alone.
struct StreetPictureView<Key: Hashable & Sendable>: View {
    /// `nil` with no streets to draw, as after Clear History.
    let key: Key?
    let size: CGSize
    let color: Color
    let cached: (Key) -> CGImage?
    let make: (Key) async -> CGImage?
    @State private var image: CGImage?
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static var fade: Double { 0.15 }

    var body: some View {
        ZStack {
            if let image = image ?? key.flatMap(cached) {
                Image(decorative: image, scale: displayScale)
                    .renderingMode(.template)
                    .resizable()
                    .foregroundStyle(color)
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .task(id: key) {
            guard let key else {
                image = nil
                return
            }
            guard let made = await make(key), !Task.isCancelled else { return }
            withAnimation(reduceMotion || image != nil ? nil : .easeOut(duration: Self.fade)) { image = made }
        }
    }
}
