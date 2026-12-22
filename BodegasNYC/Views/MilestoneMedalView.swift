import SwiftUI
import UIKit

/// A medal's metal (#280 PR 3): fixed values, the same in light and dark and
/// on the picture, as an object has. The base is the driven gold's dark
/// value or the region's picture colour; dark lettering on it either way.
nonisolated struct MilestoneMetalColors {
    let highlight: UIColor
    let base: UIColor
    let rim: UIColor
    let ink: UIColor

    init(_ metal: MilestoneMedal.Metal) {
        switch metal {
        case .gold:
            highlight = UIColor(red: 0xFF / 255, green: 0xF3 / 255, blue: 0xA8 / 255, alpha: 1)
            base = UIColor(red: 0xFF / 255, green: 0xD6 / 255, blue: 0x0A / 255, alpha: 1)
            rim = UIColor(red: 0x8A / 255, green: 0x65 / 255, blue: 0x00 / 255, alpha: 1)
            ink = UIColor(red: 0x2A / 255, green: 0x1E / 255, blue: 0x00 / 255, alpha: 1)
        case .walked(let palette):
            base = palette.pictureTrailColor
            highlight = Self.mix(base, with: 1, by: 0.6)
            rim = Self.mix(base, with: 0, by: 0.5)
            ink = Self.mix(base, with: 0, by: 0.85)
        }
    }

    /// `color` moved toward white (1) or black (0).
    private static func mix(_ color: UIColor, with white: CGFloat, by part: CGFloat) -> UIColor {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        func move(_ value: CGFloat) -> CGFloat { value + (white - value) * part }
        return UIColor(red: move(red), green: move(green), blue: move(blue), alpha: 1)
    }
}

/// The medal (design DS2): the number in the display register between two
/// lines of small capitals. Everything on it scales with `diameter`, not
/// with the text size: it is a picture, and the name under it says the same.
struct MilestoneMedalView: View {
    let medal: MilestoneMedal
    let diameter: CGFloat

    var body: some View {
        let colors = MilestoneMetalColors(medal.metal)
        let ring = diameter * 0.03
        ZStack {
            Circle().fill(RadialGradient(
                stops: [
                    .init(color: Color(colors.highlight), location: 0),
                    .init(color: Color(colors.base), location: 0.58),
                    .init(color: Color(colors.rim), location: 1)
                ],
                center: UnitPoint(x: 0.32, y: 0.28), startRadius: 0, endRadius: diameter * 0.99
            ))
            Circle().strokeBorder(Color(colors.rim), lineWidth: ring)
            Circle().inset(by: ring).strokeBorder(.white.opacity(0.35), lineWidth: ring)
            VStack(spacing: diameter * 0.01) {
                small(medal.top, lines: 2).frame(width: diameter * 0.62)
                Text(medal.number)
                    .font(.displayArt(size: diameter * 0.34, weight: .black))
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .frame(width: diameter * 0.76)
                small(medal.bottom, lines: 1).frame(width: diameter * 0.6)
            }
            .foregroundStyle(Color(colors.ink))
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }

    private func small(_ text: String, lines: Int) -> some View {
        Text(text.uppercased())
            .font(.system(size: diameter * 0.07, weight: .heavy))
            .tracking(diameter * 0.007)
            .multilineTextAlignment(.center)
            .lineLimit(lines)
            .minimumScaleFactor(0.6)
    }
}

/// The turning rays behind the medal, in its metal.
struct MilestoneRays: View {
    let color: Color

    var body: some View {
        Canvas { context, size in
            let radius = min(size.width, size.height) / 2
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            var wedges = Path()
            for start in stride(from: 0.0, to: 360, by: 20) {
                wedges.move(to: center)
                wedges.addArc(
                    center: center, radius: radius,
                    startAngle: .degrees(start), endAngle: .degrees(start + 9), clockwise: false
                )
                wedges.closeSubpath()
            }
            context.fill(wedges, with: .radialGradient(
                Gradient(colors: [color.opacity(0.7), color.opacity(0)]),
                center: center, startRadius: radius * 0.25, endRadius: radius * 0.9
            ))
        }
        .accessibilityHidden(true)
    }
}
