import MapKit
import SwiftUI
import UIKit

/// Draws one presentation of a month over one map snapshot (#221 eng E1,
/// design DS1, DS2): the one renderer behind both the Recap tab's picture
/// and the video's frames, so what the tab plays is what the video saves.
///
/// The frame is 360 x 640 pt at 3x (1080 x 1920 px), always dark: the map
/// on top, 360 x 424 pt, and under it one fixed opaque #1C1C1E band, 360 x
/// 216 pt, the same height for every month and frame, so the map never
/// changes shape. Band lines from the 16 pt top inset, 16 pt from the sides,
/// in the Shared picture's type (`SharedWalkCard`'s fonts and colours): the
/// running count of the month's new blocks in the display register at 34 pt
/// white; the second line at 17 pt white; the month leading and "My
/// Bodegas" trailing at 17 pt #98989F; and, for an estimated month, the
/// estimate line at 17 pt #98989F. The band's lower part stays empty. The
/// tab shows the map part only (design D1).
///
/// On the map (DS2): blocks first walked before the month and on the
/// month's earlier days as the picture's solid #5AE3FF line, 5 pt when the
/// fitted height is 2 km or less, else 3 pt; the step's own new blocks at
/// double width on top (Rewind's line-band rule: shape, never a second
/// tone), plain from the next step and in the totals. A bodega the owner
/// added appears on its day as the app's pin at its normal size and stays.
/// Trail and pins keep out of the bottom-leading attribution corner.
///
/// Nothing here reads a `WalkMapSnapshot` (eng E7): `WalkRecapScene.make`
/// projects on the main actor, and drawing takes only the bitmap and the
/// projected points, so it runs off the main actor.
nonisolated enum WalkRecapRenderer {
    static let frameSize = CGSize(width: 360, height: 640)
    static let mapSize = CGSize(width: 360, height: 424)
    static var bandHeight: CGFloat { frameSize.height - mapSize.height }
    /// The video's scale: 1080 x 1920 px.
    static let videoScale: CGFloat = 3

    enum Part: Sendable {
        /// The map alone, 360 x 424 pt: the tab's picture.
        case map
        /// The whole frame, map over band: the video's.
        case frame
    }

    /// `presentation` of `scene`, `part` of the frame at `scale`. `text`
    /// fills the band; the map part draws none.
    static func render(
        _ scene: WalkRecapScene,
        _ presentation: WalkRecapPresentation,
        text: WalkRecapText,
        part: Part,
        scale: CGFloat
    ) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        // 8-bit sRGB, as the Share a Walk picture.
        format.preferredRange = .standard
        let size = part == .map ? mapSize : frameSize
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            draw(scene, presentation, text: text, part: part, in: context.cgContext)
        }
    }

    /// Draws `presentation` of `scene` into `context`, which is the current
    /// UIKit context, in points with a top-left origin: the picture's
    /// drawing, and the video's into a pixel buffer (#221 eng E10), so the
    /// two never drift.
    static func draw(
        _ scene: WalkRecapScene,
        _ presentation: WalkRecapPresentation,
        text: WalkRecapText,
        part: Part,
        in context: CGContext
    ) {
        let mapRect = CGRect(origin: .zero, size: mapSize)
        drawMap(scene, presentation, in: mapRect, context: context)
        guard part == .frame else { return }
        let band = CGRect(x: 0, y: mapSize.height, width: frameSize.width, height: bandHeight)
        context.setFillColor(SharedWalkCard.bandColor.cgColor)
        context.fill(band)
        drawBand(text, in: band)
    }

    /// The tab's picture, drawn off the main actor (eng E7) at `scale`.
    @concurrent
    static func renderMap(
        _ scene: WalkRecapScene,
        _ presentation: WalkRecapPresentation,
        text: WalkRecapText,
        scale: CGFloat
    ) async -> UIImage {
        render(scene, presentation, text: text, part: .map, scale: scale)
    }

    /// What one presentation draws.
    struct Drawn {
        /// The plain trail: blocks before the month and on earlier days.
        let plain: [[CGPoint]]
        /// The step's own new blocks, at double width.
        let new: [[CGPoint]]
        /// The owner's bodegas that have appeared.
        let pins: [WalkRecapScene.Pin]
    }

    /// What `presentation` draws (DS2): at step d the blocks before the
    /// month and days 1 to d - 1 plain, day d's new blocks marked, and the
    /// pins from their day on; at the totals everything plain.
    static func layers(of scene: WalkRecapScene, _ presentation: WalkRecapPresentation) -> Drawn {
        switch presentation {
        case .totals:
            return Drawn(plain: scene.before + scene.days.flatMap { $0 }, new: [], pins: scene.pins)
        case .stop(let stop):
            let stop = min(max(stop, 0), scene.days.count)
            let earlier = scene.days.prefix(max(stop - 1, 0)).flatMap { $0 }
            let new = stop > 0 ? scene.days[stop - 1] : []
            return Drawn(plain: scene.before + earlier, new: new, pins: scene.pins.filter { $0.stop <= stop })
        }
    }

    private static func drawMap(
        _ scene: WalkRecapScene,
        _ presentation: WalkRecapPresentation,
        in mapRect: CGRect,
        context: CGContext
    ) {
        scene.map.draw(in: mapRect)
        let drawn = layers(of: scene, presentation)
        SharedWalkCard.strokeTrail(
            drawn.plain, in: mapRect, width: scene.trailWidth, context: context, color: scene.trailColor
        )
        SharedWalkCard.strokeTrail(
            drawn.new, in: mapRect, width: scene.trailWidth * 2, context: context, color: scene.trailColor
        )
        guard !drawn.pins.isEmpty else { return }
        context.saveGState()
        SharedWalkCard.clipToMap(mapRect)
        for pin in drawn.pins {
            let size = pin.image.size
            pin.image.draw(in: CGRect(
                x: pin.center.x - size.width / 2,
                y: pin.center.y - size.height / 2,
                width: size.width,
                height: size.height
            ))
        }
        context.restoreGState()
    }

    /// The band's lines (DS1), stacked from the 16 pt top inset; the month
    /// shares its line with the app's name, trailing.
    private static func drawBand(_ text: WalkRecapText, in band: CGRect) {
        let inset = SharedWalkCard.inset
        let width = band.width - 2 * inset
        let white = UIColor.white
        let muted = SharedWalkCard.mutedTextColor
        let body = SharedWalkCard.bodyFont
        func string(_ value: String, _ font: UIFont, _ color: UIColor) -> NSAttributedString {
            NSAttributedString(string: value, attributes: [.font: font, .foregroundColor: color])
        }
        let count = string(text.bandCount, SharedWalkCard.displayFont, white)
        let second = string(text.bandSecondLine, body, white)
        let month = string(text.bandMonth, body, muted)
        let name = string(SharedWalkCard.appName, body, muted)
        let estimate = text.month.isEstimate ? string(AppCopy.ShareWalk.estimate.copy.text, body, muted) : nil
        let options = SharedWalkCard.textOptions
        let nameWidth = ceil(name.size().width)
        let monthWidth = width - nameWidth - 8
        var top = band.minY + inset
        for line in [count, second] {
            let height = SharedWalkCard.textHeight(line, width: width)
            line.draw(with: CGRect(x: inset, y: top, width: width, height: height), options: options, context: nil)
            top += height
        }
        let monthHeight = max(
            SharedWalkCard.textHeight(month, width: monthWidth),
            SharedWalkCard.textHeight(name, width: nameWidth)
        )
        month.draw(
            with: CGRect(x: inset, y: top, width: monthWidth, height: monthHeight),
            options: options,
            context: nil
        )
        name.draw(
            with: CGRect(x: band.maxX - inset - nameWidth, y: top, width: nameWidth, height: monthHeight),
            options: options,
            context: nil
        )
        top += monthHeight
        if let estimate {
            let height = SharedWalkCard.textHeight(estimate, width: width)
            estimate.draw(with: CGRect(x: inset, y: top, width: width, height: height), options: options, context: nil)
        }
    }
}

/// Everything a month's frames draw, projected onto one snapshot (eng E7):
/// the snapshot's bitmap and immutable point arrays, so the renderer and
/// the video writer can take it off the main actor. `@unchecked Sendable`:
/// its images are never mutated and UIKit draws them from any thread.
nonisolated struct WalkRecapScene: @unchecked Sendable {
    /// One of the owner's bodegas: the step it appears from, its centre on
    /// the map and the pin's image.
    struct Pin {
        let stop: Int
        let center: CGPoint
        let image: UIImage
    }

    /// The snapshot, 360 x 424 pt.
    let map: UIImage
    let trailWidth: CGFloat
    /// The blocks first walked before the month, as projected paths.
    let before: [[CGPoint]]
    /// Each day's new blocks, day 1 first.
    let days: [[[CGPoint]]]
    /// The owner's bodegas inside the map, by the step they appear from.
    let pins: [Pin]
    /// The trail's colour: the region's on the dark picture (#251 DS1).
    var trailColor: UIColor = SharedWalkCard.trailColor

    /// Projects `layers` and `bodegas` onto `snapshot`, on the main actor,
    /// where a snapshot may be read (`WalkMapSnapshot`). A bodega outside
    /// the map is not drawn (design DS2); it still counts as added.
    @MainActor
    static func make(
        layers: WalkRecapLayers,
        snapshot: WalkMapSnapshot,
        bodegas: [WalkRecapOwnBodega],
        palette: RegionPalette = .newYork
    ) -> WalkRecapScene {
        let bounds = CGRect(origin: .zero, size: WalkRecapRenderer.mapSize)
        var images: [String: UIImage] = [:]
        let pins: [Pin] = bodegas.compactMap { bodega in
            let center = snapshot.point(
                CLLocationCoordinate2D(latitude: bodega.coordinate.latitude, longitude: bodega.coordinate.longitude)
            )
            guard bounds.contains(center) else { return nil }
            let image = images[bodega.kind.symbolName] ?? pinImage(bodega.kind)
            images[bodega.kind.symbolName] = image
            return Pin(stop: bodega.stop, center: center, image: image)
        }
        return WalkRecapScene(
            map: snapshot.image,
            // From the fitted region before widening, as the picture's (DS2).
            trailWidth: SharedWalkCard.trailWidth(for: layers.fittedRegion),
            before: SharedWalkCard.projectTrail(layers.before, on: snapshot),
            days: layers.days.map { SharedWalkCard.projectTrail($0, on: snapshot) },
            pins: pins,
            trailColor: palette.pictureTrailColor
        )
    }

    /// The glow's reach past the 28 pt circle, so the rendered image keeps it.
    static let pinMargin: CGFloat = 40

    /// The app's resting pin for `kind` (eng E6: one `ImageRenderer` image
    /// per pin variant), in the dark appearance like the rest of the
    /// picture, at the video's scale.
    @MainActor
    static func pinImage(_ kind: PinKind) -> UIImage {
        let renderer = ImageRenderer(
            content: PinCircle(kind: kind, isSelected: false)
                .padding(pinMargin)
                .environment(\.colorScheme, .dark)
        )
        renderer.scale = WalkRecapRenderer.videoScale
        return renderer.uiImage ?? UIImage()
    }
}
