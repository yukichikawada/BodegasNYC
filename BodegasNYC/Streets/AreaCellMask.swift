import Foundation
import MapKit

/// Which areas of a region have streets in each `StreetGridCells` cell (#213
/// PR 2, eng R6; areas since #249): one `UInt8` per cell, bit `code - 1` set
/// for each area with at least one street edge in the cell, so a region has
/// at most 8 areas. Built once by `BlockMatchingActor` when the grid loads
/// and handed to `StreetsWalkedViewModel`, so the map's settle callback
/// reads it synchronously on the main actor.
///
/// Cell precision (about 133 m by 135 m) is accepted: a region that only
/// grazes a cell holding another area's streets counts that area.
nonisolated struct AreaCellMask: Sendable, Equatable {
    let originLatitude: Double
    let originLongitude: Double
    let rows: Int
    let columns: Int
    /// The region's areas, in display order; a bit names one by its code.
    let areas: [Area]
    /// Row-major, `rows * columns` long.
    let cells: [UInt8]
    /// Each row's cells OR'd in runs of `chunkWidth` (the last run may be
    /// short), so a wide region reads one byte per run inside it: the scan
    /// over all of Staten Island measured 1.5 ms cell by cell (AC 9).
    let chunks: [UInt8]
    let chunksPerRow: Int
    static let chunkWidth = 16

    init(originLatitude: Double, originLongitude: Double, rows: Int, columns: Int, areas: [Area], cells: [UInt8]) {
        self.originLatitude = originLatitude
        self.originLongitude = originLongitude
        self.rows = rows
        self.columns = columns
        self.areas = areas
        self.cells = cells
        let perRow = (columns + Self.chunkWidth - 1) / Self.chunkWidth
        var chunks = [UInt8](repeating: 0, count: rows * perRow)
        for row in 0 ..< rows {
            for column in 0 ..< columns {
                chunks[row * perRow + column / Self.chunkWidth] |= cells[row * columns + column]
            }
        }
        self.chunks = chunks
        chunksPerRow = perRow
    }

    /// The area code's bit; 0 for a code outside 1 to 8.
    static func bit(for code: UInt8) -> UInt8 {
        guard (1 ... Area.maxCode).contains(code) else { return 0 }
        return 1 << (code - 1)
    }

    /// The areas with streets in the cells `region` covers, edges
    /// included. Scanning stops once two are found: the map button only
    /// tells one area from not one. Empty when the region misses the grid.
    func areas(in region: MKCoordinateRegion) -> Set<Area> {
        let halfLatitude = abs(region.span.latitudeDelta) / 2
        let halfLongitude = abs(region.span.longitudeDelta) / 2
        let south = row(region.center.latitude - halfLatitude)
        let north = row(region.center.latitude + halfLatitude)
        let west = column(region.center.longitude - halfLongitude)
        let east = column(region.center.longitude + halfLongitude)
        // Entirely off one side of the grid: nothing there.
        guard north >= 0, south < rows, east >= 0, west < columns else { return [] }
        let found = scan(
            rows: max(0, south) ... min(rows - 1, north),
            from: max(0, west),
            through: min(columns - 1, east)
        )
        return Set(areas.filter { found & Self.bit(for: $0.code) != 0 })
    }

    /// The OR of the cells in `rows` x `first ... last`, a whole chunk at a
    /// time where one fits, stopping once two areas are in.
    private func scan(rows rowRange: ClosedRange<Int>, from first: Int, through last: Int) -> UInt8 {
        let width = Self.chunkWidth
        var found: UInt8 = 0
        cells.withUnsafeBufferPointer { cells in
            chunks.withUnsafeBufferPointer { chunks in
                var row = rowRange.lowerBound
                while row <= rowRange.upperBound, found.nonzeroBitCount < 2 {
                    let rowStart = row * columns
                    let chunkStart = row * chunksPerRow
                    var column = first
                    while column <= last {
                        if column % width == 0, column + width - 1 <= last {
                            found |= chunks[chunkStart + column / width]
                            column += width
                        } else {
                            found |= cells[rowStart + column]
                            column += 1
                        }
                    }
                    row += 1
                }
            }
        }
        return found
    }

    /// The scope the map button shows for `region` (#213 spec 3): exactly one
    /// area gives that area; none, or more than one, the whole region (`nil`).
    ///
    /// A region with an area that is not listed (Los Angeles County outside
    /// Lancaster, #251 design DS3.3) reads its listed area only when that
    /// area's streets are at the map's centre (its cell or the 8 around):
    /// "AV" while the map is on Lancaster, "LA" otherwise, so a county-wide
    /// view that also takes in Lancaster reads the county.
    func scope(for region: MKCoordinateRegion) -> Area? {
        guard areas.contains(where: { !$0.isListed }) else {
            let found = areas(in: region)
            return found.count == 1 ? found.first : nil
        }
        let centre = Coordinate(latitude: region.center.latitude, longitude: region.center.longitude)
        let bits = bitsNear(centre)
        let listed = areas.filter { $0.isListed && bits & Self.bit(for: $0.code) != 0 }
        return listed.count == 1 ? listed.first : nil
    }

    /// The OR of `coordinate`'s cell and the 8 around it; 0 off the grid.
    private func bitsNear(_ coordinate: Coordinate) -> UInt8 {
        let centreRow = row(coordinate.latitude)
        let centreColumn = column(coordinate.longitude)
        var bits: UInt8 = 0
        for row in (centreRow - 1) ... (centreRow + 1) where (0 ..< rows).contains(row) {
            for column in (centreColumn - 1) ... (centreColumn + 1) where (0 ..< columns).contains(column) {
                bits |= cells[row * columns + column]
            }
        }
        return bits
    }

    /// Whether `coordinate`'s cell, or one of the 8 cells around it, holds
    /// a street of any area (#249 A7): Streets Walked counts blocks there.
    /// A cell is about 133 m by 135 m, more than the 30 m match radius, so
    /// every street a fix there could match is in those 9 cells. False off
    /// the grid; the region's bounds are only the coarse filter before it.
    func hasStreet(near coordinate: Coordinate) -> Bool {
        let centreRow = row(coordinate.latitude)
        let centreColumn = column(coordinate.longitude)
        for row in (centreRow - 1) ... (centreRow + 1) where (0 ..< rows).contains(row) {
            for column in (centreColumn - 1) ... (centreColumn + 1) where (0 ..< columns).contains(column) {
                if cells[row * columns + column] != 0 { return true }
            }
        }
        return false
    }

    /// Unclamped, so a region past an edge can be told apart from one inside.
    private func row(_ latitude: Double) -> Int {
        Int(((latitude - originLatitude) / StreetGrid.cellLatitudeDegrees).rounded(.down))
    }

    private func column(_ longitude: Double) -> Int {
        Int(((longitude - originLongitude) / StreetGrid.cellLongitudeDegrees).rounded(.down))
    }
}

nonisolated extension StreetGridCells {
    /// The mask over these cells: a cell has an area's bit when one of that
    /// area's street edges is in it. Only `areas` are marked, and only street
    /// blocks (#251 PR A: a county-only or freeway-only cell is empty for a
    /// mask of Lancaster, as it was when the file held Lancaster's streets
    /// alone).
    func areaMask(areas: [Area]) -> AreaCellMask {
        let all = areas.reduce(UInt8(0)) { $0 | AreaCellMask.bit(for: $1.code) }
        let streets = SegmentFilter(areaCodes: areas.map(\.code), roadClasses: [StreetGrid.streetClass])
        var mask = [UInt8](repeating: 0, count: rows * columns)
        for cell in 0 ..< (rows * columns) {
            var bits: UInt8 = 0
            for slot in Int(starts[cell]) ..< Int(starts[cell + 1]) {
                let kind = kinds[Int(vertexSegment[Int(edges[slot])])]
                guard streets.admits(kind: kind) else { continue }
                bits |= UInt8(truncatingIfNeeded: kind)
                if bits == all { break }
            }
            mask[cell] = bits
        }
        return AreaCellMask(
            originLatitude: originLatitude,
            originLongitude: originLongitude,
            rows: rows,
            columns: columns,
            areas: areas,
            cells: mask
        )
    }
}
