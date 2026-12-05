import Foundation

/// Which blocks a nearest-block lookup may return (#251 eng A1): blocks of
/// the listed area codes and road classes. The lookup filters candidates
/// before it picks the nearest, so a block the filter turns away (a county
/// block outside Lancaster, a freeway) never hides an admitted one behind it.
///
/// `all` admits every block, whatever its area code or class: the matcher's
/// default, and what every caller got before regions had more than one kind
/// of block.
nonisolated struct SegmentFilter: Sendable, Equatable {
    /// Bit `code - 1` for each admitted area code (1 to 8).
    let areaBits: UInt8
    /// Bit `class` for each admitted road class (0 to 7).
    let classBits: UInt8
    let admitsAll: Bool

    static let all = SegmentFilter(areaBits: 0xFF, classBits: 0xFF, admitsAll: true)

    private init(areaBits: UInt8, classBits: UInt8, admitsAll: Bool) {
        self.areaBits = areaBits
        self.classBits = classBits
        self.admitsAll = admitsAll
    }

    init(areaCodes: some Sequence<UInt8>, roadClasses: some Sequence<UInt8>) {
        areaBits = areaCodes.reduce(0) { $0 | AreaCellMask.bit(for: $1) }
        classBits = roadClasses.reduce(0) { $0 | Self.classBit($1) }
        admitsAll = false
    }

    /// What walking may credit in `region` (#251 eng A1): street blocks of
    /// the areas whose modes include walking. Never a freeway block.
    static func walking(in region: Region) -> SegmentFilter {
        SegmentFilter(
            areaCodes: region.areas.filter { $0.modes.contains(.walking) }.map(\.code),
            roadClasses: [StreetGrid.streetClass]
        )
    }

    /// What driving may credit in `region` (#251 eng A1, A5): blocks of
    /// either class in the areas whose modes include driving; `nil` when
    /// no area does (New York City), so the region forms no driven leg.
    static func driving(in region: Region) -> SegmentFilter? {
        let codes = region.areas.filter { $0.modes.contains(.driving) }.map(\.code)
        guard !codes.isEmpty else { return nil }
        return SegmentFilter(areaCodes: codes, roadClasses: [StreetGrid.streetClass, StreetGrid.freewayClass])
    }

    /// The freeway blocks of `driving(in:)`: what a fast driven sample
    /// prefers when one is within reach (eng A5). `nil` as `driving(in:)`.
    static func freeways(in region: Region) -> SegmentFilter? {
        let codes = region.areas.filter { $0.modes.contains(.driving) }.map(\.code)
        guard !codes.isEmpty else { return nil }
        return SegmentFilter(areaCodes: codes, roadClasses: [StreetGrid.freewayClass])
    }

    /// One block's area and class in one value, as `StreetGridCells` keeps
    /// them per block: the area's bit low, the class's bit high. A
    /// code outside 1 to 8 or a class above 7 has no bit, so only `all`
    /// admits it.
    static func kind(areaCode: UInt8, roadClass: UInt8) -> UInt16 {
        UInt16(AreaCellMask.bit(for: areaCode)) | UInt16(classBit(roadClass)) << 8
    }

    func admits(kind: UInt16) -> Bool {
        admitsAll || (UInt8(truncatingIfNeeded: kind) & areaBits != 0 && UInt8(kind >> 8) & classBits != 0)
    }

    func admits(areaCode: UInt8, roadClass: UInt8) -> Bool {
        admits(kind: Self.kind(areaCode: areaCode, roadClass: roadClass))
    }

    private static func classBit(_ roadClass: UInt8) -> UInt8 {
        roadClass < 8 ? 1 << roadClass : 0
    }
}
