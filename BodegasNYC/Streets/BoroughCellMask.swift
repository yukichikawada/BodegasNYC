import Foundation
import MapKit

/// Which boroughs have streets in each `StreetGridCells` cell (#213 PR 2, eng
/// R6): one `UInt8` per cell, bit `rawValue - 1` set for each borough with
/// at least one street edge in the cell. Built once by `BlockMatchingActor`
/// when the grid loads and handed to `StreetsWalkedViewModel`, so the map's
/// settle callback reads it synchronously on the main actor.
///
/// Cell precision (about 133 m by 135 m) is accepted: a region that only
/// grazes a cell holding another borough's streets counts that borough.
nonisolated struct BoroughCellMask: Sendable, Equatable {
    let originLatitude: Double
    let originLongitude: Double
    let rows: Int
    let columns: Int
    /// Row-major, `rows * columns` long.
    let cells: [UInt8]
    /// Each row's cells OR'd in runs of `chunkWidth` (the last run may be
    /// short), so a wide region reads one byte per run inside it: the scan
    /// over all of Staten Island measured 1.5 ms cell by cell (AC 9).
    let chunks: [UInt8]
    let chunksPerRow: Int
    static let chunkWidth = 16

    init(originLatitude: Double, originLongitude: Double, rows: Int, columns: Int, cells: [UInt8]) {
        self.originLatitude = originLatitude
        self.originLongitude = originLongitude
        self.rows = rows
        self.columns = columns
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

    static func bit(for borough: Borough) -> UInt8 {
        1 << UInt8(borough.rawValue - 1)
    }

    /// The boroughs with streets in the cells `region` covers, edges
    /// included. Scanning stops once two are found: the map button only
    /// tells one borough from not one. Empty when the region misses the grid.
    func boroughs(in region: MKCoordinateRegion) -> Set<Borough> {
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
        return Set(Borough.allCases.filter { found & Self.bit(for: $0) != 0 })
    }

    /// The OR of the cells in `rows` x `first ... last`, a whole chunk at a
    /// time where one fits, stopping once two boroughs are in.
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
    /// borough gives that borough; none, or more than one, the city (`nil`).
    func scope(for region: MKCoordinateRegion) -> Borough? {
        let found = boroughs(in: region)
        return found.count == 1 ? found.first : nil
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
    /// The mask over these cells, given each record's borough (`boroughOf`
    /// takes an edge record's first vertex).
    func boroughMask(boroughOf: (Int) -> Borough) -> BoroughCellMask {
        var mask = [UInt8](repeating: 0, count: rows * columns)
        for cell in 0 ..< (rows * columns) {
            var bits: UInt8 = 0
            for slot in Int(starts[cell]) ..< Int(starts[cell + 1]) {
                bits |= BoroughCellMask.bit(for: boroughOf(Int(records[Int(edges[slot])].vertex)))
                if bits.nonzeroBitCount == Borough.allCases.count { break }
            }
            mask[cell] = bits
        }
        return BoroughCellMask(
            originLatitude: originLatitude,
            originLongitude: originLongitude,
            rows: rows,
            columns: columns,
            cells: mask
        )
    }
}
