import SwiftUI
import UIKit

/// The milestone picture (#280 PR 3, design "Share picture"): the Share a
/// Walk picture's size, band, type and always-dark look (#177 DS2, DS3), with
/// the medal on its rays where that one has a map. There is no map, no
/// street and no block on it: only the medal, the name, the count and the
/// date, so it says nothing of where anyone walked beyond the place or
/// freeway the milestone is named for. A neighborhood's has its published
/// boundary in the medal's place, and no walked street in it (#297 E5).
enum MilestonePicture {
    /// Everything on the picture, so what it can say is tested as text.
    nonisolated struct Content: Equatable {
        let medal: MilestoneMedal
        let title: String
        /// "930 of 9,300 blocks." and "Dec 3, 2026", whichever there are.
        let lines: [String]
        /// Drawn in place of the medal, in its metal; a neighborhood's only.
        let outline: [[Coordinate]]?

        init(_ moment: MilestoneMoment) {
            medal = moment.medal
            title = moment.title
            lines = [moment.detail, moment.date.text].compactMap(\.self)
            outline = moment.outline
        }
    }

    static let medalDiameter: CGFloat = 220
    /// The outline's longer side at most: the medal's place is 300pt tall or so.
    private static let outlineSide: CGFloat = 240
    private static let inset = SharedWalkCard.inset
    /// The name takes at most half the picture's height with its lines.
    private static let titleSizes: [CGFloat] = [34, 30, 26, 22]

    static func render(_ content: Content) -> UIImage {
        let size = SharedWalkCard.size
        let texts = texts(content)
        let width = size.width - 2 * inset
        let heights = texts.map { SharedWalkCard.textHeight($0, width: width) }
        let bandHeight = heights.reduce(0, +) + 2 * inset
        let format = UIGraphicsImageRendererFormat()
        format.scale = SharedWalkCard.scale
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let medalArea = CGRect(x: 0, y: 0, width: size.width, height: size.height - bandHeight)
            context.cgContext.saveGState()
            context.cgContext.clip(to: medalArea)
            if let award = award(content) {
                award.draw(at: CGPoint(
                    x: medalArea.midX - award.size.width / 2, y: medalArea.midY - award.size.height / 2
                ))
            }
            context.cgContext.restoreGState()
            SharedWalkCard.bandColor.setFill()
            context.fill(CGRect(x: 0, y: medalArea.maxY, width: size.width, height: bandHeight))
            var top = medalArea.maxY + inset
            for (text, height) in zip(texts, heights) {
                text.draw(
                    with: CGRect(x: inset, y: top, width: width, height: height),
                    options: SharedWalkCard.textOptions, context: nil
                )
                top += height
            }
            let name = NSAttributedString(string: SharedWalkCard.appName, attributes: muted)
            let nameSize = name.size()
            name.draw(at: CGPoint(x: size.width - inset - nameSize.width, y: top - nameSize.height))
        }
    }

    private static var muted: [NSAttributedString.Key: Any] {
        [.font: SharedWalkCard.bodyFont, .foregroundColor: SharedWalkCard.mutedTextColor]
    }

    /// The name in the display register, smaller when it would take more
    /// than two lines, then the lines, the last sharing its line with the
    /// app's name.
    private static func texts(_ content: Content) -> [NSAttributedString] {
        let width = SharedWalkCard.size.width - 2 * inset
        let titles = titleSizes.map { size in
            let font = SharedWalkCard.displayFont.withSize(size)
            return NSAttributedString(string: content.title, attributes: [.font: font, .foregroundColor: UIColor.white])
        }
        let title = titles.first { SharedWalkCard.textHeight($0, width: width) <= $0.size().height * 2 + 1 }
        var white = muted
        white[.foregroundColor] = UIColor.white
        return [title ?? titles[titles.count - 1]] + content.lines.enumerated().map { index, line in
            NSAttributedString(string: line, attributes: index == content.lines.count - 1 ? muted : white)
        }
    }

    /// The app's own medal and rays, at rest, or the outline on them.
    private static func award(_ content: Content) -> UIImage? {
        let medal = content.medal
        let rays = MilestoneMotion().rays(at: MilestoneMotion.atRest)
        let colors = MilestoneMetalColors(medal.metal, isDark: true) // the picture always is
        let renderer = ImageRenderer(content: ZStack {
            MilestoneRays(color: Color(colors.spark))
                .frame(width: medalDiameter * 2.4, height: medalDiameter * 2.4)
                .rotationEffect(.degrees(rays.degrees))
                .opacity(rays.opacity)
            if let outline = content.outline {
                NeighborhoodOutline(rings: outline, color: Color(colors.base))
                    .frame(width: outlineSide, height: outlineSide)
            } else {
                MilestoneMedalView(medal: medal, diameter: medalDiameter, colors: colors)
            }
        })
        renderer.scale = SharedWalkCard.scale
        return renderer.uiImage
    }
}

/// The picture on its way to the share sheet: the image, titled by the
/// milestone's name, and the name as text. No link and no file name.
nonisolated struct MilestoneShareItem: Equatable, FileShareItem {
    let title: String
    let image: UIImage

    @MainActor
    init(_ moment: MilestoneMoment) {
        title = moment.title
        image = MilestonePicture.render(MilestonePicture.Content(moment))
    }

    var activityItems: [Any] { [SharedWalkImageItem(image: image, title: title), title] }
}
