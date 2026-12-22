import MapKit
import SwiftUI

/// Where things are on the milestone screen, worked out from its size: the
/// map on top, the medal's place on the map's lower edge, the words under
/// it. In an iPhone's landscape the map and medal take the leading side and
/// the words the rest (design DS12). Nothing is drawn behind the words.
struct MilestoneStageLayout: Equatable {
    /// The whole screen, safe areas included.
    let size: CGSize
    /// Landscape on an iPhone.
    let isCompact: Bool
    let isAccessibilitySize: Bool

    /// The map, from the screen's top leading corner.
    var mapFrame: CGRect {
        let width = isCompact ? size.width * (isAccessibilitySize ? 0.34 : 0.44) : size.width
        let height = isCompact ? size.height : size.height * (isAccessibilitySize ? 0.27 : 0.46)
        return CGRect(x: 0, y: 0, width: width.rounded(), height: height.rounded())
    }

    /// The part of the map the place is fitted to: clear of the status bar
    /// and of the medal at rest.
    var mapArea: CGRect {
        let map = mapFrame
        if isCompact {
            return CGRect(
                x: map.width * 0.24, y: size.height * 0.08, width: map.width * 0.68, height: size.height * 0.46
            )
        }
        let top = size.height * 0.085
        let bottom = medalCenter.y - medalDiameter / 2 - 8
        return CGRect(x: map.width * 0.08, y: top, width: map.width * 0.84, height: max(bottom - top, 40))
    }

    /// The medal at rest, and the counter before it.
    var medalDiameter: CGFloat {
        if isCompact { return size.height * 0.34 }
        return min(size.width * (isAccessibilitySize ? 0.22 : 0.38), size.height * 0.17)
    }

    var medalCenter: CGPoint {
        isCompact
            ? CGPoint(x: mapArea.midX, y: size.height * 0.76)
            : CGPoint(x: size.width / 2, y: mapFrame.maxY + medalDiameter * (isAccessibilitySize ? 0 : 0.1))
    }

    /// The medal while it is celebrated, over the map.
    var landingDiameter: CGFloat {
        if isCompact { return size.height * 0.5 }
        return min(size.width * (isAccessibilitySize ? 0.34 : 0.54), size.height * 0.3)
    }

    var landingCenter: CGPoint {
        isCompact
            ? CGPoint(x: mapArea.midX, y: size.height * 0.5)
            : CGPoint(x: size.width / 2, y: size.height * (isAccessibilitySize ? 0.215 : 0.35))
    }

    /// Where the words start, in portrait.
    var wordsTop: CGFloat { medalCenter.y + medalDiameter / 2 + 8 }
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
        let frame = layout.mapFrame.size
        mapRect = MKMapRect(origin: origin, size: MKMapSize(width: frame.width * scale, height: frame.height * scale))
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

/// The map with its lit blocks, and over it the dim, the rays, the medal, the
/// coins and the counter at one moment. Decorative (design DS11): the name,
/// the lines and the buttons beside it say everything.
struct MilestoneStage: View {
    let moment: MilestoneMoment
    let motion: MilestoneMotion
    let time: Double
    let layout: MilestoneStageLayout
    let drawing: MilestoneStageDrawing?
    let map: UIImage?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    static let medalCoins = MilestoneCoins(count: 130)
    static let lightsCoins = MilestoneCoins(count: 150, seed: 10)

    var body: some View {
        let colors = MilestoneMetalColors(
            moment.medal.metal, isDark: colorScheme == .dark, isHighContrast: contrast == .increased
        )
        ZStack(alignment: .topLeading) {
            mapPanel
            medal(colors)
            coins(colors)
            if let target = moment.countsTo, motion.hasLights { counter(target) }
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
        .background(Color(.systemBackground))
        .clipped()
        .accessibilityHidden(true)
    }

    /// The board's dims, while the medal is large.
    private var dimColor: Color { colorScheme == .dark ? .black.opacity(0.62) : .white.opacity(0.72) }

    private var mapPanel: some View {
        let frame = layout.mapFrame
        return ZStack {
            Color(.secondarySystemBackground)
            if let map {
                Image(uiImage: map).resizable().transition(.opacity)
            }
            if let drawing { lights(drawing) }
        }
        .animation(.easeOut(duration: 0.25), value: map)
        .scaleEffect(
            motion.mapScale(at: time),
            anchor: UnitPoint(x: layout.mapArea.midX / frame.width, y: layout.mapArea.midY / frame.height)
        )
        .overlay(dimColor.opacity(motion.dim(at: time)))
        .frame(width: frame.width, height: frame.height)
        .clipped()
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

    private func medal(_ colors: MilestoneMetalColors) -> some View {
        let rays = motion.rays(at: time)
        let medal = motion.medal(at: time)
        let settle = motion.settle(at: time)
        let start = layout.landingCenter, end = layout.medalCenter
        let large = layout.landingDiameter
        let size = 1 + (layout.medalDiameter / large - 1) * settle
        return ZStack {
            MilestoneRays(color: Color(colors.spark))
                .frame(width: large * 2.8, height: large * 2.8)
                .scaleEffect(rays.scale)
                .rotationEffect(.degrees(rays.degrees))
                .opacity(rays.opacity * (1 - 0.6 * settle))
            MilestoneMedalView(medal: moment.medal, diameter: large, colors: colors)
                .compositingGroup() // the medal casts it, not its lettering
                .shadow(color: .black.opacity(0.35), radius: 12, y: 10)
                .rotation3DEffect(.degrees(medal.degrees), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
                .scaleEffect(medal.scale)
                .opacity(medal.opacity)
        }
        .scaleEffect(size)
        .position(x: start.x + (end.x - start.x) * settle, y: start.y + (end.y - start.y) * settle)
    }

    private func coins(_ colors: MilestoneMetalColors) -> some View {
        let tints = [
            Color(colors.spark), Color(colors.highlight), colorScheme == .dark ? .white : Color(colors.base),
            Color(colors.rim)
        ]
        return Canvas { context, size in
            var coins = Self.medalCoins.coins(
                at: time - motion.landing, from: layout.landingCenter, width: size.width
            )
            if motion.hasLights {
                coins += Self.lightsCoins.coins(
                    at: time - MilestoneMotion.lightsBurst, from: layout.medalCenter, width: size.width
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

    /// In the medal's place, before the medal.
    private func counter(_ target: Int) -> some View {
        let part = min(1, layout.medalDiameter / 140)
        return VStack(spacing: 0) {
            Text(verbatim: "\(motion.count(to: target, at: time))%")
                .font(.displayArt(size: 56 * part, weight: .black))
                .monospacedDigit()
                .scaleEffect(motion.countScale(at: time))
            Text(moment.medal.top)
                .font(.displayArt(size: 22 * part))
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 24)
        .padding(.vertical, 8 * part)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 16))
        .position(layout.medalCenter)
        .opacity(motion.countOpacity(at: time))
    }
}
