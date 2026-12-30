import SwiftUI

/// The app's own freeway marker (#323 DS3): a plain shape, not the Interstate
/// or US route shield. Drawn on a square of 100 units.
nonisolated struct FreewayMarker: Shape {
    /// Its first and last unit from the top, which the fill runs between.
    static let top: CGFloat = 6
    static let bottom: CGFloat = 94

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 50, y: Self.top))
        path.addCurve(to: CGPoint(x: 88, y: 14), control1: CGPoint(x: 62, y: 12), control2: CGPoint(x: 76, y: 14))
        path.addCurve(
            to: CGPoint(x: 50, y: Self.bottom), control1: CGPoint(x: 90, y: 46), control2: CGPoint(x: 80, y: 76)
        )
        path.addCurve(to: CGPoint(x: 12, y: 14), control1: CGPoint(x: 20, y: 76), control2: CGPoint(x: 10, y: 46))
        path.addCurve(
            to: CGPoint(x: 50, y: Self.top), control1: CGPoint(x: 24, y: 14), control2: CGPoint(x: 38, y: 12)
        )
        path.closeSubpath()
        return path.applying(.badgeUnits(in: rect))
    }
}

/// How much of the marker is filled: from its bottom up, by the share driven.
nonisolated struct FreewayMarkerLevel: Shape {
    let driven: Double

    func path(in rect: CGRect) -> Path {
        let height = (FreewayMarker.bottom - FreewayMarker.top) * min(1, max(0, driven))
        return Path(CGRect(x: 0, y: FreewayMarker.bottom - height, width: 100, height: height))
            .applying(.badgeUnits(in: rect))
    }
}

/// The glyph of each kind of first (#323 DS5): a pin, footprints, a car, a
/// road. What is behind the badge shows through its holes.
nonisolated struct FirstGlyph: Shape {
    let first: TrophyCaseContent.First

    static let size: CGFloat = 0.66

    func path(in rect: CGRect) -> Path {
        let glyph = switch first {
        case .place: Self.pin
        case .walked: Self.footprints
        case .driven: Self.car
        case .freeway: Self.road
        }
        let middle = CGAffineTransform(translationX: 50, y: 50)
            .scaledBy(x: Self.size, y: Self.size)
            .translatedBy(x: -50, y: -50)
        return glyph.applying(middle.concatenating(.badgeUnits(in: rect)))
    }

    private static var pin: Path {
        var path = Path()
        path.move(to: CGPoint(x: 50, y: 80))
        path.addCurve(to: CGPoint(x: 30, y: 43), control1: CGPoint(x: 35, y: 61), control2: CGPoint(x: 30, y: 52))
        path.addArc(
            center: CGPoint(x: 50, y: 43), radius: 20, startAngle: .degrees(180), endAngle: .degrees(360),
            clockwise: false
        )
        path.addCurve(to: CGPoint(x: 50, y: 80), control1: CGPoint(x: 70, y: 52), control2: CGPoint(x: 65, y: 61))
        path.closeSubpath()
        return path.subtracting(circle(CGPoint(x: 50, y: 43), 7))
    }

    private static var footprints: Path {
        foot(CGPoint(x: 41, y: 60)).union(circle(CGPoint(x: 43.5, y: 79), 5.5))
            .union(foot(CGPoint(x: 59, y: 38))).union(circle(CGPoint(x: 61.5, y: 57), 5.5))
    }

    private static var car: Path {
        var body = Path()
        body.move(to: CGPoint(x: 24, y: 56))
        body.addCurve(to: CGPoint(x: 31, y: 48), control1: CGPoint(x: 24, y: 52), control2: CGPoint(x: 27, y: 49))
        body.addLine(to: CGPoint(x: 37, y: 36))
        body.addCurve(to: CGPoint(x: 44, y: 31), control1: CGPoint(x: 38, y: 33), control2: CGPoint(x: 41, y: 31))
        body.addLine(to: CGPoint(x: 56, y: 31))
        body.addCurve(to: CGPoint(x: 63, y: 36), control1: CGPoint(x: 59, y: 31), control2: CGPoint(x: 62, y: 33))
        body.addLine(to: CGPoint(x: 69, y: 48))
        body.addCurve(to: CGPoint(x: 76, y: 56), control1: CGPoint(x: 73, y: 49), control2: CGPoint(x: 76, y: 52))
        body.addLine(to: CGPoint(x: 76, y: 64))
        body.addLine(to: CGPoint(x: 24, y: 64))
        body.closeSubpath()
        var window = Path()
        window.addLines([
            CGPoint(x: 40, y: 47), CGPoint(x: 44, y: 38), CGPoint(x: 56, y: 38), CGPoint(x: 60, y: 47)
        ])
        window.closeSubpath()
        return body.union(circle(CGPoint(x: 36, y: 66), 7)).union(circle(CGPoint(x: 64, y: 66), 7))
            .subtracting(window)
    }

    private static var road: Path {
        var sides = Path()
        sides.move(to: CGPoint(x: 34, y: 78))
        sides.addLine(to: CGPoint(x: 44, y: 24))
        sides.move(to: CGPoint(x: 66, y: 78))
        sides.addLine(to: CGPoint(x: 56, y: 24))
        var middle = Path()
        middle.move(to: CGPoint(x: 50, y: 74))
        middle.addLine(to: CGPoint(x: 50, y: 28))
        return sides.strokedPath(StrokeStyle(lineWidth: 5, lineCap: .round))
            .union(middle.strokedPath(StrokeStyle(lineWidth: 3.5, lineCap: .round, dash: [7, 9])))
    }

    private static func circle(_ center: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
    }

    /// A sole, turned out by 10 degrees.
    private static func foot(_ center: CGPoint) -> Path {
        Path(ellipseIn: CGRect(x: -7.5, y: -13, width: 15, height: 26))
            .applying(CGAffineTransform(translationX: center.x, y: center.y).rotated(by: -10 * .pi / 180))
    }
}

private nonisolated extension CGAffineTransform {
    /// A badge's 100 units in the square in the middle of `rect`.
    static func badgeUnits(in rect: CGRect) -> CGAffineTransform {
        let unit = min(rect.width, rect.height) / 100
        return CGAffineTransform(translationX: rect.midX - 50 * unit, y: rect.midY - 50 * unit)
            .scaledBy(x: unit, y: unit)
    }
}
