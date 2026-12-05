import Foundation

/// How far a bodega is from the user, the way a New Yorker says it (#68):
/// "Around the corner", "2 blocks", or miles once it is past twenty blocks.
/// Outside New York City (#249 AC 14, design DS4.5) there are no blocks:
/// "Around the corner" under the same rule, else miles, and "Under 0.1
/// miles" for a distance whose miles round to zero. Pure value; the words live in `AppCopy.distanceValue(_:)` and
/// `AppCopy.distanceFromYou(_:)` so the voice test sees them.
///
/// A block is a Manhattan street block at the "20 blocks to a mile" rule
/// (80.4672 m). Avenue blocks are two to three times longer and are not
/// modelled: the count is direction-blind.
///
/// The distance is straight-line, from the location fix to the pin (eng
/// D12): a folk estimate like every map app's list distance, not blocks
/// walked.
nonisolated enum BlockDistance: Equatable, Sendable {
    case aroundTheCorner
    case blocks(Int)
    case miles(Double)
    /// A miles-style distance that rounds to "0 miles" without earning
    /// "Around the corner" (DS4.5). Never made in the blocks style.
    case underATenthOfAMile

    static let metersPerMile: Double = 1609.344
    static let metersPerBlock: Double = metersPerMile / 20
    /// The last whole block count that still reads as blocks (design D6):
    /// up to 20.49 blocks (1648.8 m); from 20.5 blocks it is miles.
    static let maxBlocks = 20
    /// "Around the corner" is a claim about a fix good enough to make it
    /// (design D3): a count that rounds to zero needs the fix's horizontal
    /// accuracy at or under this; otherwise it reads "1 block".
    static let maxCornerAccuracyMeters: Double = 50

    /// `nil` for a negative, NaN or infinite distance. `horizontalAccuracy`
    /// is the fix's own (`CLLocation.horizontalAccuracy`, metres); `nil` or a
    /// negative value (invalid) means unknown, which never earns "Around the
    /// corner".
    ///
    /// Schoolbook rounding (`.toNearestOrAwayFromZero`) on a `Double`, and
    /// every branch is decided before any `Int` conversion, so a huge
    /// distance cannot overflow.
    ///
    /// `style` is the distance style of the region the fix is in
    /// (`Coordinate.blockDistance(from:)`); `.blocks` is New York City's,
    /// unchanged since #68.
    init?(meters: Double, horizontalAccuracy: Double?, style: DistanceStyle = .blocks) {
        guard meters.isFinite, meters >= 0 else { return nil }
        let rounded = (meters / Self.metersPerBlock).rounded(.toNearestOrAwayFromZero)
        let earnsCorner = horizontalAccuracy.map { $0 >= 0 && $0 <= Self.maxCornerAccuracyMeters } ?? false
        switch style {
        case .blocks:
            if rounded > Double(Self.maxBlocks) {
                self = .miles(meters / Self.metersPerMile)
            } else if rounded == 0 {
                self = earnsCorner ? .aroundTheCorner : .blocks(1)
            } else {
                self = .blocks(Int(rounded))
            }
        case .miles:
            // "Around the corner" under today's rule (DS4.5): what rounds to
            // zero blocks on a fix good enough to claim it.
            if rounded == 0, earnsCorner {
                self = .aroundTheCorner
            } else if Self.roundsToZeroMiles(meters / Self.metersPerMile) {
                self = .underATenthOfAMile
            } else {
                self = .miles(meters / Self.metersPerMile)
            }
        }
    }

    /// Whether `miles` shows as "0" at one decimal with schoolbook rounding
    /// (`AppCopy.distanceValue`'s rule): under 0.05 miles, about 80.5 m.
    static func roundsToZeroMiles(_ miles: Double) -> Bool {
        (miles * 10).rounded(.toNearestOrAwayFromZero) == 0
    }
}
