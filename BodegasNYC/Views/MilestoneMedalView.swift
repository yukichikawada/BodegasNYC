import SwiftUI
import UIKit

/// A medal's metal (#280 PR 3). A walking medal is its region's walked
/// colour in the phone's own appearance, so a Bay Area one is Pacific blue in
/// light and pale iron in dark. Gold is one gold in both, as the object is;
/// in light its rays and coins take the driven line's deeper gold, since the
/// bright one does not show on white.
struct MilestoneMetalColors {
    let highlight: UIColor
    let base: UIColor
    let rim: UIColor
    /// The lettering: dark on a light metal, white on a dark one.
    let ink: UIColor
    /// The rays and most of the coins.
    let spark: UIColor

    init(_ metal: MilestoneMedal.Metal, isDark: Bool, isHighContrast: Bool = false) {
        let traits = UITraitCollection {
            $0.userInterfaceStyle = isDark ? .dark : .light
            $0.accessibilityContrast = isHighContrast ? .high : .normal
        }
        switch metal {
        case .gold:
            highlight = UIColor(red: 0xFF / 255, green: 0xF3 / 255, blue: 0xA8 / 255, alpha: 1)
            base = UIColor(red: 0xFF / 255, green: 0xD6 / 255, blue: 0x0A / 255, alpha: 1)
            rim = UIColor(red: 0x8A / 255, green: 0x65 / 255, blue: 0x00 / 255, alpha: 1)
            ink = UIColor(red: 0x2A / 255, green: 0x1E / 255, blue: 0x00 / 255, alpha: 1)
            spark = isDark ? base : UIColor(resource: .driven).resolvedColor(with: traits)
        case .walked(let palette):
            let walked = UIColor(palette.walkedColor).resolvedColor(with: traits)
            // White letters where they read on it; the highlight then stays
            // dark enough for them.
            let takesWhite = Self.contrast(walked, .white) >= 4.5
            base = walked
            highlight = Self.mix(walked, with: 1, by: takesWhite ? 0.12 : 0.6)
            rim = Self.mix(walked, with: 0, by: 0.5)
            ink = takesWhite ? .white : Self.mix(walked, with: 0, by: 0.85)
            spark = walked
        }
    }

    private static func parts(_ color: UIColor) -> [CGFloat] {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return [red, green, blue]
    }

    /// `color` moved toward white (1) or black (0).
    private static func mix(_ color: UIColor, with white: CGFloat, by part: CGFloat) -> UIColor {
        let moved = parts(color).map { $0 + (white - $0) * part }
        return UIColor(red: moved[0], green: moved[1], blue: moved[2], alpha: 1)
    }

    /// WCAG contrast of two opaque colours.
    static func contrast(_ first: UIColor, _ second: UIColor) -> Double {
        func luminance(_ color: UIColor) -> Double {
            let linear = parts(color).map { part -> Double in
                let value = min(1, max(0, Double(part)))
                return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
        }
        let pair = [luminance(first), luminance(second)].sorted()
        return (pair[1] + 0.05) / (pair[0] + 0.05)
    }
}

/// The medal (design DS2): the number in the display register between two
/// lines of small capitals. Everything on it scales with `diameter`, not
/// with the text size: it is a picture, and the name under it says the same.
struct MilestoneMedalView: View {
    private typealias Words = MilestoneMedalWords

    let medal: MilestoneMedal
    let diameter: CGFloat
    let colors: MilestoneMetalColors
    /// Off on the map (#307 S2), where the rim words are too small to read
    /// and the label says them: the number is larger.
    var showsWords = true

    var body: some View {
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
            VStack(spacing: diameter * (isTight ? -0.02 : 0.01)) {
                if showsWords {
                    small(medal.top, lines: Words.topLines(of: medal.top)).frame(width: diameter * Words.topWidth)
                }
                if let symbol = medal.symbol {
                    Image(systemName: symbol)
                        .resizable()
                        .scaledToFit()
                        .fontWeight(.bold)
                        .frame(width: diameter * symbolSize, height: diameter * symbolSize)
                } else {
                    Text(medal.number)
                        .font(.displayArt(size: diameter * numberSize, weight: .black))
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .frame(width: diameter * 0.76)
                }
                if showsWords { small(medal.bottom, lines: 1).frame(width: diameter * Words.bottomWidth) }
            }
            .foregroundStyle(Color(colors.ink))
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }

    /// Between two lines of words it is about as tall as the number is.
    private var symbolSize: CGFloat { showsWords ? 0.3 : 0.5 }

    private var numberSize: CGFloat { !showsWords ? 0.42 : isTight ? 0.3 : 0.34 }

    /// Three lines over a number: the number gives way, or the line under it lands on the ring.
    private var isTight: Bool { showsWords && medal.symbol == nil && Words.topLines(of: medal.top) > 2 }

    private func small(_ text: String, lines: Int) -> some View {
        Text(text.uppercased())
            .font(.system(size: diameter * Words.fontSize, weight: .heavy))
            .tracking(diameter * Words.tracking)
            .multilineTextAlignment(.center)
            .lineLimit(lines)
            .minimumScaleFactor(Words.minimumScale)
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
