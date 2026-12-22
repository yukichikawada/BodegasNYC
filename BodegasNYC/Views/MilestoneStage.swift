import MapKit
import SwiftUI

/// Where things are on the milestone screen, worked out from its size.
struct MilestoneStageLayout: Equatable {
    /// The whole screen, safe areas included.
    let size: CGSize
    /// Landscape on an iPhone: the medal beside the text (design DS12).
    let isCompact: Bool
    let isAccessibilitySize: Bool

    var medalDiameter: CGFloat {
        if isCompact { return size.height * 0.4 }
        return min(size.width * (isAccessibilitySize ? 0.36 : 0.54), size.height * 0.34)
    }

    var medalCenter: CGPoint {
        isCompact
            ? CGPoint(x: size.width * (isAccessibilitySize ? 0.2 : 0.27), y: size.height * 0.5)
            : CGPoint(x: size.width / 2, y: size.height * (isAccessibilitySize ? 0.2 : 0.4))
    }

    /// Beside the medal in landscape; the largest text gets more of the width,
    /// so the buttons stay side by side and leave the name room.
    var compactTextInset: CGFloat { size.width * (isAccessibilitySize ? 0.32 : 0.42) }

    /// The part of the screen the place is fitted to: clear of the counter
    /// above and the name below.
    var mapArea: CGRect {
        isCompact
            ? CGRect(origin: .zero, size: size).insetBy(dx: 24, dy: 24)
            : CGRect(x: size.width * 0.08, y: size.height * 0.21, width: size.width * 0.84, height: size.height * 0.31)
    }
}

/// A scene fitted to a layout: the map to ask for, and the blocks as paths
/// in the screen's own points, grouped by when they light up.
struct MilestoneStageDrawing {
    struct Ring {
        let order: Double
        var walked = Path()
        var driven = Path()
    }

    static let ringCount = 40
    /// Never closer than this across, as the walk maps.
    private static let minimumMeters = 300.0

    let mapRect: MKMapRect
    let rings: [Ring]

    init(_ scene: MilestoneScene, layout: MilestoneStageLayout) {
        let bounds = scene.bounds
        let northWest = MKMapPoint(CLLocationCoordinate2D(latitude: bounds.north, longitude: bounds.west))
        let southEast = MKMapPoint(CLLocationCoordinate2D(latitude: bounds.south, longitude: bounds.east))
        let area = layout.mapArea
        let latitude = (bounds.north + bounds.south) / 2
        // Map points per screen point.
        let scale = max(
            (southEast.x - northWest.x) / area.width, (southEast.y - northWest.y) / area.height,
            Self.minimumMeters * MKMapPointsPerMeterAtLatitude(latitude) / area.height
        )
        let origin = MKMapPoint(
            x: (northWest.x + southEast.x) / 2 - area.midX * scale,
            y: (northWest.y + southEast.y) / 2 - area.midY * scale
        )
        mapRect = MKMapRect(
            origin: origin, size: MKMapSize(width: layout.size.width * scale, height: layout.size.height * scale)
        )
        var rings = (0 ... Self.ringCount).map { Ring(order: Double($0) / Double(Self.ringCount)) }
        for line in scene.lines {
            var path = Path()
            path.addLines(line.coordinates.map {
                let point = MKMapPoint(CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude))
                return CGPoint(x: (point.x - origin.x) / scale, y: (point.y - origin.y) / scale)
            })
            let ring = min(Self.ringCount, max(0, Int(line.order * Double(Self.ringCount))))
            if line.isDriven { rings[ring].driven.addPath(path) } else { rings[ring].walked.addPath(path) }
        }
        self.rings = rings.filter { !$0.walked.isEmpty || !$0.driven.isEmpty }
    }
}

/// The map, its lit blocks, the dim, the rays, the medal, the coins and the
/// counter at one moment. Decorative (design DS11): the name, the lines and
/// the buttons over it say everything.
struct MilestoneStage: View {
    let moment: MilestoneMoment
    let motion: MilestoneMotion
    let time: Double
    let layout: MilestoneStageLayout
    let drawing: MilestoneStageDrawing?
    let map: UIImage?
    @Environment(\.colorScheme) private var colorScheme

    static let medalCoins = MilestoneCoins(count: 130)
    static let lightsCoins = MilestoneCoins(count: 150, seed: 10)

    var body: some View {
        let colors = MilestoneMetalColors(moment.medal.metal)
        ZStack {
            ground
            dimColor.opacity(motion.dim(at: time))
            footScrim
            medal(colors)
            coins(colors)
            if let target = moment.countsTo, motion.hasLights { counter(target) }
        }
        .frame(width: layout.size.width, height: layout.size.height)
        .clipped()
        .accessibilityHidden(true)
    }

    /// The board's dims: most of the map goes, so the name reads on it.
    private var dimColor: Color { colorScheme == .dark ? .black.opacity(0.62) : .white.opacity(0.72) }

    private var ground: some View {
        ZStack {
            Color(.secondarySystemBackground)
            if let map {
                Image(uiImage: map).resizable().transition(.opacity)
            }
            if let drawing { lights(drawing) }
        }
        .animation(.easeOut(duration: 0.25), value: map)
        .scaleEffect(
            motion.mapScale(at: time),
            anchor: UnitPoint(x: 0.5, y: layout.mapArea.midY / max(layout.size.height, 1))
        )
    }

    private func lights(_ drawing: MilestoneStageDrawing) -> some View {
        let walked = RegionPalette.of(regionID: moment.milestone.subject.regionID ?? 0).walkedColor
        return Canvas { context, _ in
            for ring in drawing.rings {
                let lit = motion.light(of: ring.order, at: time)
                guard lit > 0 else { continue }
                context.opacity = lit
                let style = StrokeStyle(lineWidth: 12 - 9 * lit, lineCap: .round, lineJoin: .round)
                context.stroke(ring.driven, with: .color(.driven), style: style)
                context.stroke(ring.walked, with: .color(walked), style: style)
            }
        }
    }

    /// The name shows from the first moment, over a map not dimmed yet.
    @ViewBuilder
    private var footScrim: some View {
        if !layout.isCompact {
            let ground = Color(.systemBackground)
            LinearGradient(
                stops: [
                    .init(color: ground.opacity(0), location: 0.46), .init(color: ground.opacity(0.9), location: 0.56),
                    .init(color: ground.opacity(0.9), location: 1)
                ],
                startPoint: .top, endPoint: .bottom
            )
        }
    }

    private func medal(_ colors: MilestoneMetalColors) -> some View {
        let rays = motion.rays(at: time)
        let medal = motion.medal(at: time)
        let width = layout.medalDiameter * 2.8
        return ZStack {
            MilestoneRays(color: Color(colors.base))
                .frame(width: width, height: width)
                .scaleEffect(rays.scale)
                .rotationEffect(.degrees(rays.degrees))
                .opacity(rays.opacity)
            MilestoneMedalView(medal: moment.medal, diameter: layout.medalDiameter)
                .compositingGroup() // the medal casts it, not its lettering
                .shadow(color: .black.opacity(0.35), radius: 12, y: 10)
                .rotation3DEffect(.degrees(medal.degrees), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
                .scaleEffect(medal.scale)
                .opacity(medal.opacity)
        }
        .position(layout.medalCenter)
    }

    private func coins(_ colors: MilestoneMetalColors) -> some View {
        let tints = [Color(colors.base), Color(colors.highlight), .white, Color(colors.rim)]
        return Canvas { context, size in
            var coins = Self.medalCoins.coins(
                at: time - motion.landing, from: layout.medalCenter, width: size.width
            )
            if motion.hasLights {
                let counter = CGPoint(x: size.width / 2, y: counterY)
                coins += Self.lightsCoins.coins(
                    at: time - MilestoneMotion.lightsBurst, from: counter, width: size.width
                )
            }
            for coin in coins {
                context.opacity = coin.opacity
                let frame = CGRect(origin: coin.position, size: .zero)
                    .insetBy(dx: -coin.size.width / 2, dy: -coin.size.height / 2)
                context.fill(
                    Path(ellipseIn: frame),
                    with: .color(tints[coin.tint % tints.count])
                )
            }
        }
    }

    private var counterY: CGFloat { layout.size.height * 0.14 }

    private func counter(_ target: Int) -> some View {
        VStack(spacing: 0) {
            Text(verbatim: "\(motion.count(to: target, at: time))%")
                .font(.displayArt(size: 56, weight: .black))
                .monospacedDigit()
                .scaleEffect(motion.countScale(at: time))
            Text(moment.medal.top)
                .font(.displayArt(size: 22))
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 24)
        .padding(.vertical, 8)
        .background(Color(.systemBackground).opacity(0.85), in: RoundedRectangle(cornerRadius: 16))
        .position(x: layout.size.width / 2, y: counterY)
        .opacity(motion.countOpacity(at: time))
    }
}
